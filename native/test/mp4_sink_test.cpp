/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * Standalone test, no camera needed. From native/ run
 * mkdir -p build
 * c++ -std=c++20 -Isrc src/video_sink.cpp test/mp4_sink_test.cpp -o build/mp4_sink_test
 * ./build/mp4_sink_test
 */
#include "video_sink.hpp"

#undef NDEBUG
#include <cassert>
#include <cstdio>
#include <cstring>
#include <string>

namespace {

std::string record(int frames, int64_t step_us)
{
	const char *path = "mp4_sink_test.mp4";
	const uint8_t key[] = { 0, 0, 0, 1, 0x67, 0x42, 0xc0, 0x28, 0, 0, 0, 1, 0x68, 0xce,
				0, 0, 0, 1, 0x65, 0x80 };
	picam::Mp4Sink sink(640, 480, 30);
	assert(sink.open(path));
	for (int i = 0; i < frames; i++)
		assert(sink.write(key, sizeof(key), i * step_us, true));
	assert(sink.finish());
	std::string data;
	FILE *f = fopen(path, "rb");
	assert(f);
	char buf[4096];
	for (size_t n; (n = fread(buf, 1, sizeof(buf), f)) > 0;)
		data.append(buf, n);
	fclose(f);
	remove(path);
	return data;
}

uint64_t number(const std::string &data, size_t pos, int bytes)
{
	uint64_t v = 0;
	for (int i = 0; i < bytes; i++)
		v = v << 8 | static_cast<uint8_t>(data.at(pos + i));
	return v;
}

/* Version and duration of a box with a version 0 or 1 time header. */
void check(const std::string &data, const char *type, int version, uint64_t duration, bool track_header)
{
	size_t box = data.find(type);
	assert(box != std::string::npos);
	size_t pos = box + 4;
	assert(data[pos] == version);
	/* flags, two times, then time scale, or track id and reserved */
	pos += 4 + (version ? 16 : 8) + (track_header ? 8 : 4);
	assert(number(data, pos, version ? 8 : 4) == duration);
}

} /* namespace */

int main()
{
	/* the last frame lasts as long as the one before it */
	const std::string brief = record(30, 1000000);
	const std::string lasting = record(20, 3600000000LL);
	for (const char *type : { "mvhd", "tkhd", "mdhd" }) {
		const bool track_header = !strcmp(type, "tkhd");
		check(brief, type, 0, 30ULL * 90000, track_header);
		check(lasting, type, 1, 20ULL * 3600 * 90000, track_header);
	}
}
