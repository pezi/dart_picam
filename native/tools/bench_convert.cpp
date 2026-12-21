// Run with bench_convert.sh. Synthetic inputs keep camera and display I/O
// out of the timings. Use a compiler barrier even when linking with LTO.
#include "soft_frame.hpp"
#include "yuv_convert.hpp"

#include <chrono>
#include <cstdio>
#include <vector>

using namespace picam;

static void measure(unsigned w, unsigned h)
{
	using Clock = std::chrono::steady_clock;
	const unsigned n = w * h;
	std::vector<uint8_t> input(2 * n), planar(n * 3 / 2), rgba(4 * n);
	unsigned seed = 42;
	for (auto &b : input) {
		seed = seed * 1664525u + 1013904223u;
		b = seed >> 24;
	}
	I420Buffer frame{planar.data(), planar.size(), -1, w, h, w};
	auto time = [&](const char *name, auto convert, const auto &output) {
		convert();
		auto start = Clock::now();
		unsigned count = 0;
		do {
			convert();
			asm volatile("" ::: "memory");
			++count;
		} while (Clock::now() - start < std::chrono::milliseconds(150));
		std::chrono::duration<double, std::milli> elapsed = Clock::now() - start;
		unsigned hash = 2166136261u;
		for (auto b : output)
			hash = (hash ^ b) * 16777619u;
		std::printf("%s-%u %.4f %08x\n", name, h, elapsed.count() / count, hash);
	};
	time("YUYV", [&] { yuyv_to_i420(input.data(), 2 * w, frame, true); }, planar);
	time("RGBA", [&] {
		yuv420_to_rgba(frame.y(), w, frame.u(), frame.v(), w / 2, w, h,
			       rgba.data(), w * 4, YuvMatrix::Limited709);
	}, rgba);
}

int main()
{
	measure(1280, 720);
	measure(1920, 1080);
}
