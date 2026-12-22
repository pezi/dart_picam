cmake_minimum_required(VERSION 3.16)
project(picam VERSION 0.5.2 LANGUAGES CXX)

# libcamera's public headers need C++20 (std::span).
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)
set(CMAKE_VISIBILITY_INLINES_HIDDEN ON)

if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(PkgConfig REQUIRED)
pkg_check_modules(LIBCAMERA REQUIRED IMPORTED_TARGET libcamera)
find_package(JPEG REQUIRED)
find_package(Threads REQUIRED)

# AArch64 already has NEON. On 32-bit ARM it is optional, even on ARMv7.
# Only add a flag to the two conversion units, including in preview_test.
set(PICAM_ARM_NEON "AUTO" CACHE STRING "Add ARM32 NEON compiler flags: AUTO, ON or OFF")
set_property(CACHE PICAM_ARM_NEON PROPERTY STRINGS AUTO ON OFF)
if(NOT PICAM_ARM_NEON MATCHES "^(AUTO|ON|OFF)$")
  message(FATAL_ERROR "PICAM_ARM_NEON must be AUTO, ON or OFF")
endif()

if(CMAKE_SIZEOF_VOID_P EQUAL 4 AND CMAKE_SYSTEM_PROCESSOR MATCHES "^(arm|ARM|aarch64)")
  include(CheckCXXSourceCompiles)
  check_cxx_source_compiles("
    #ifndef __ARM_NEON
    #error NEON is not enabled
    #endif
    int main() { return 0; }" PICAM_COMPILER_NEON)

  set(picam_add_neon OFF)
  if(PICAM_COMPILER_NEON)
    message(STATUS "picam: ARM32 NEON enabled by toolchain")
  elseif(PICAM_ARM_NEON STREQUAL "ON")
    set(picam_add_neon ON)
  elseif(PICAM_ARM_NEON STREQUAL "AUTO" AND NOT CMAKE_CROSSCOMPILING
         AND CMAKE_SYSTEM_NAME STREQUAL "Linux")
    include(CheckCXXSourceRuns)
    check_cxx_source_runs("
      #include <sys/auxv.h>
      #include <asm/hwcap.h>
      int main() { return (getauxval(AT_HWCAP) & HWCAP_NEON) ? 0 : 1; }"
      PICAM_HOST_NEON)
    if(PICAM_HOST_NEON STREQUAL "1")
      set(picam_add_neon ON)
    endif()
  endif()

  if(picam_add_neon)
    include(CMakePushCheckState)
    cmake_push_check_state()
    string(APPEND CMAKE_REQUIRED_FLAGS " -mfpu=neon")
    check_cxx_source_compiles("
      #include <arm_neon.h>
      int main() { return vgetq_lane_u8(vdupq_n_u8(0), 0); }"
      PICAM_CAN_ENABLE_NEON)
    cmake_pop_check_state()
    if(PICAM_CAN_ENABLE_NEON)
      set_property(SOURCE src/yuv_convert.cpp src/soft_frame.cpp
                   APPEND PROPERTY COMPILE_OPTIONS -mfpu=neon)
      message(STATUS "picam: enabling ARM32 NEON for pixel conversion")
    elseif(PICAM_ARM_NEON STREQUAL "ON")
      message(FATAL_ERROR "The compiler cannot build ARM32 NEON intrinsics with -mfpu=neon")
    endif()
  endif()
endif()

# Sound for recordings needs ALSA and Opus. AUTO builds without it when the
# development packages (libasound2-dev, libopus-dev) are missing.
set(PICAM_AUDIO "AUTO" CACHE STRING "Sound for recordings: AUTO, ON or OFF")
set(PICAM_HAVE_AUDIO OFF)
if(NOT PICAM_AUDIO STREQUAL "OFF")
  pkg_check_modules(ALSA IMPORTED_TARGET alsa)
  pkg_check_modules(OPUS IMPORTED_TARGET opus)
  if(ALSA_FOUND AND OPUS_FOUND)
    set(PICAM_HAVE_AUDIO ON)
  elseif(PICAM_AUDIO STREQUAL "ON")
    message(FATAL_ERROR "PICAM_AUDIO=ON needs libasound2-dev and libopus-dev")
  endif()
endif()
message(STATUS "picam: sound for recordings: ${PICAM_HAVE_AUDIO}")

# The software H.264 encoder (OpenH264) records where there is no hardware
# encoder, as on the Raspberry Pi 5. AUTO builds without it when libopenh264-dev
# is missing.
set(PICAM_OPENH264 "AUTO" CACHE STRING "Software H.264 encoder: AUTO, ON or OFF")
set(PICAM_HAVE_OPENH264 OFF)
if(NOT PICAM_OPENH264 STREQUAL "OFF")
  pkg_check_modules(OPENH264 IMPORTED_TARGET openh264)
  if(OPENH264_FOUND)
    set(PICAM_HAVE_OPENH264 ON)
  elseif(PICAM_OPENH264 STREQUAL "ON")
    message(FATAL_ERROR "PICAM_OPENH264=ON needs libopenh264-dev")
  endif()
endif()
message(STATUS "picam: software H.264 encoder: ${PICAM_HAVE_OPENH264}")

add_library(picam SHARED
  src/picam_api.cpp
  src/manager.cpp
  src/session.cpp
  src/yuv_convert.cpp
  src/soft_frame.cpp
  src/jpeg_encoder.cpp
  src/h264_encoder.cpp
  src/soft_h264_encoder.cpp
  src/video_sink.cpp
  src/audio.cpp
)
target_include_directories(picam PUBLIC include PRIVATE src)
target_compile_options(picam PRIVATE -Wall -Wextra -Wno-unused-parameter)
target_link_libraries(picam PRIVATE PkgConfig::LIBCAMERA JPEG::JPEG Threads::Threads)

if(PICAM_HAVE_AUDIO)
  target_compile_definitions(picam PRIVATE PICAM_HAVE_AUDIO)
  target_link_libraries(picam PRIVATE PkgConfig::ALSA PkgConfig::OPUS)
endif()

if(PICAM_HAVE_OPENH264)
  target_compile_definitions(picam PRIVATE PICAM_HAVE_OPENH264)
  target_link_libraries(picam PRIVATE PkgConfig::OPENH264)
endif()

add_executable(picam_cli tools/picam_cli.cpp)
target_link_libraries(picam_cli PRIVATE picam)

install(TARGETS picam LIBRARY DESTINATION lib)
install(FILES include/picam.h DESTINATION include)

# Optional flutter-pi OpenGL preview. The embedder supplies the registry at runtime.
target_sources(picam PRIVATE src/texture.cpp)
option(PICAM_TEXTURE "Build flutter-pi GPU preview when EGL/GLES2/libdrm are available" ON)
if(PICAM_TEXTURE)
  pkg_check_modules(GRAPHICS IMPORTED_TARGET egl glesv2 libdrm)
  if(GRAPHICS_FOUND)
    target_compile_definitions(picam PRIVATE PICAM_TEXTURE)
    target_link_libraries(picam PRIVATE PkgConfig::GRAPHICS ${CMAKE_DL_LIBS})
  endif()
endif()

# Keep the normal package build small. Enable with -DBUILD_TESTING=ON.
option(BUILD_TESTING "Build native regression tests" OFF)
include(CTest)
if(BUILD_TESTING)
  add_executable(preview_test test/preview_test.cpp src/soft_frame.cpp src/yuv_convert.cpp)
  target_link_libraries(preview_test PRIVATE JPEG::JPEG Threads::Threads)
  add_executable(recording_controls_test test/recording_controls_test.cpp)
  target_link_libraries(recording_controls_test PRIVATE PkgConfig::LIBCAMERA)
  add_executable(raw_file_sink_test test/raw_file_sink_test.cpp src/video_sink.cpp)
  add_executable(mp4_sink_test test/mp4_sink_test.cpp src/video_sink.cpp)
  foreach(test preview_test recording_controls_test raw_file_sink_test mp4_sink_test)
    target_include_directories(${test} PRIVATE src include)
    add_test(NAME ${test} COMMAND ${test})
    set_tests_properties(${test} PROPERTIES TIMEOUT 30)
  endforeach()
endif()
