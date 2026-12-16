/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * Standalone test, no camera needed. From native/ run
 * mkdir -p build
 * c++ -std=c++20 -Isrc src/video_sink.cpp test/raw_file_sink_test.cpp -o build/raw_file_sink_test
 * ./build/raw_file_sink_test
 */
#include "video_sink.hpp"

#undef NDEBUG
#include <cassert>

int main()
{
	const uint8_t headers[] = { 0, 0, 0, 1, 0x67, 0x42, 0, 0, 1, 0x68, 0xce };
	const uint8_t later_slice[] = { 0, 0, 1, 0x65, 0x40 };
	const uint8_t first_slice[] = { 0, 0, 0, 1, 0x65, 0x80 };
	picam::RawFileSink sink;

	assert(sink.open("/dev/null"));
	assert(sink.write(headers, sizeof(headers), 0, false));
	assert(!sink.hasPicture());
	assert(!sink.finish());
	assert(sink.error() == "no video data was recorded");

	assert(sink.open("/dev/null"));
	assert(sink.write(headers, sizeof(headers), 0, false));
	assert(sink.write(first_slice, sizeof(first_slice), 0, true));
	assert(sink.hasPicture());
	assert(sink.finish());

	assert(sink.open("/dev/null"));
	assert(sink.write(later_slice, sizeof(later_slice), 0, true));
	assert(!sink.hasPicture());
	assert(!sink.finish());
}
