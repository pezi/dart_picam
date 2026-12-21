// Copyright (c) 2026, the dart_picam authors. BSD-style license, see LICENSE.
// From native/ run
// c++ -O3 -std=c++20 -pthread -Isrc test/preview_test.cpp src/soft_frame.cpp src/yuv_convert.cpp -ljpeg -o build/preview_test
#include "preview.hpp"
#include "soft_frame.hpp"

#undef NDEBUG
#include <cassert>
#include <vector>

using namespace picam;

static void fill(std::vector<uint8_t> &data)
{
	unsigned seed = 42;
	for (auto &value : data) {
		seed = seed * 1664525u + 1013904223u;
		value = seed >> 24;
	}
}

static void checkScale(unsigned width, unsigned height, unsigned factor)
{
	const unsigned stride = width + 14;
	const unsigned sw = width * factor, sh = height * factor;
	const unsigned ss = sw + 32;
	std::vector<uint8_t> input(ss * sh * 3 / 2), output(stride * height * 3 / 2, 0xAB);
	fill(input);
	// A centre crop removes four pixels from either side for the 3x path.
	I420Buffer src{ input.data(), input.size(), -1, sw + (factor == 3 ? 8u : 0u), sh, ss };
	I420Buffer dst{ output.data(), output.size(), -1, width, height, stride };
	if (factor == 3)
		scale_i420(src, dst);
	else
		halve_i420(src.y(), src.u(), src.v(), ss, dst);
	auto check = [&](const uint8_t *in, const uint8_t *out, unsigned div) {
		for (unsigned r = 0; r < height / div; ++r) {
			for (unsigned x = 0; x < stride / div; ++x) {
				unsigned sum = 0;
				for (unsigned j = 0; j < factor && x < width / div; ++j)
					for (unsigned i = 0; i < factor; ++i)
						sum += in[(r * factor + j) * (ss / div) + x * factor + i];
				const unsigned n = factor * factor;
				assert(out[r * (stride / div) + x] == (x < width / div ? (sum + n / 2) / n : 0xAB));
			}
		}
	};
	const unsigned crop = factor == 3 ? 4 : 0;
	check(src.y() + crop, dst.y(), 1);
	check(src.u() + crop / 2, dst.u(), 2);
	check(src.v() + crop / 2, dst.v(), 2);
}

int main()
{
	checkScale(426, 240, 3);
	checkScale(640, 360, 3);
	checkScale(640, 360, 2);
	PreviewPressure pressure;
	for (int i = 0; i < 15; ++i)
		pressure.observe(i == 0 ? 50 : 0);
	assert(!pressure.reduced());
	for (int i = 0; i < 15; ++i)
		pressure.observe(i < 4);
	assert(pressure.reduced());
	for (int i = 0; i < 29; ++i)
		pressure.observe(0);
	assert(pressure.reduced());
	pressure.observe(0);
	assert(!pressure.reduced());

	PreviewWorker worker;
	for (unsigned w : { 1280, 641, 1281, 1920 }) {
		const unsigned h = w == 1920 ? 1080 : 721;
		const unsigned stride = w + 32 - w % 32;
		std::vector<uint8_t> input(stride * (h + (h + 1) / 2)), expected(w * h * 4), actual(expected.size());
		fill(input);
		I420Buffer src{ input.data(), input.size(), -1, w, h, stride };
		for (auto matrix : { YuvMatrix::Full601, YuvMatrix::Limited601, YuvMatrix::Limited709 }) {
			yuv420_to_rgba(src.y(), stride, src.u(), src.v(), stride / 2, w, h, expected.data(), w * 4, matrix);
			worker.convert(src.y(), stride, src.u(), src.v(), w, h, actual.data(), matrix);
			assert(expected == actual);
		}
	}
}
