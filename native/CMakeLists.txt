cmake_minimum_required(VERSION 3.16)
project(picam VERSION 0.2.0 LANGUAGES CXX)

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

add_library(picam SHARED
  src/picam_api.cpp
  src/manager.cpp
  src/session.cpp
  src/yuv_convert.cpp
  src/soft_frame.cpp
  src/jpeg_encoder.cpp
  src/h264_encoder.cpp
  src/video_sink.cpp
)
target_include_directories(picam PUBLIC include PRIVATE src)
target_compile_options(picam PRIVATE -Wall -Wextra -Wno-unused-parameter)
target_link_libraries(picam PRIVATE PkgConfig::LIBCAMERA JPEG::JPEG Threads::Threads)

add_executable(picam_cli tools/picam_cli.cpp)
target_link_libraries(picam_cli PRIVATE picam)

install(TARGETS picam LIBRARY DESTINATION lib)
install(FILES include/picam.h DESTINATION include)
