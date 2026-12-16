/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * From native/ run
 * c++ -std=c++20 -Isrc test/recording_controls_test.cpp $(pkg-config --cflags --libs libcamera) -o build/controls_test
 * ./build/controls_test
 */
#include "audio.hpp"
#include "focus_window.hpp"

#undef NDEBUG
#include <cassert>

int main()
{
	picam::RecordingClock clock;
	clock.setPaused(true, 10);
	clock.setPaused(false, 20);
	assert(clock.origin == -1 && clock.resumed_at == 20);
	clock.origin = 30;
	clock.setPaused(true, 40);
	clock.setPaused(true, 42);
	assert(clock.paused() && clock.paused_at == 40);
	clock.setPaused(false, 100);
	clock.setPaused(false, 105);
	assert(!clock.paused() && clock.origin == 90 && clock.resumed_at == 100);
	clock.setPaused(true, 110);
	clock.setPaused(false, 300);
	assert(310 - clock.origin == 30);

	using libcamera::Rectangle;
	using picam::focus_window;
	const Rectangle crop(200, 300, 1000, 500);
	assert(focus_window(crop, .5, .5, false, false) == Rectangle(600, 500, 200, 100));
	assert(focus_window(crop, 0, 1, false, false) == Rectangle(200, 700, 200, 100));
	assert(focus_window(crop, 0, 1, true, true) == Rectangle(1000, 300, 200, 100));
	assert(focus_window(crop, .25, .75, true, false) == Rectangle(850, 625, 200, 100));
	assert(focus_window(crop, .25, .75, false, true) == Rectangle(350, 375, 200, 100));
}
