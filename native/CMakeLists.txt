cmake_minimum_required(VERSION 3.16)
project(picam VERSION 0.5.1 LANGUAGES CXX)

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
