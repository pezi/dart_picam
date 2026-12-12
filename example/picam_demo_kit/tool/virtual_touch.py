#!/usr/bin/env python3
# A virtual touch screen for the self tests of the example apps.
#
# With PICAM_DEMO_SELFTEST_TOUCH set, a self test does not send its touch
# events itself. It prints where to tap and waits:
#
#   SELFTEST: touch: tap "clear" now, at 1202,299 of 1280x720; waiting ...
#
# This script creates a multi-touch device with the kernel (uinput), follows
# the log of the app and taps at these places. The events reach the app the
# way those of a real touch screen do: through libinput, flutter-pi and the
# Flutter engine.
#
# Run it on the Raspberry Pi before the app; /dev/uinput needs root:
#
#   : > /tmp/app.log
#   sudo python3 virtual_touch.py /tmp/app.log &
#   PICAM_DEMO_SELFTEST=/tmp/shot.png PICAM_DEMO_SELFTEST_TOUCH=20 \
#       ./flutter-pi --release . > /tmp/app.log 2>&1
#
# It ends when the self test has ended, or after the seconds given as the
# second argument (default 600), and removes its device.
import fcntl
import os
import re
import struct
import sys
import time

EV_SYN, EV_KEY, EV_ABS = 0, 1, 3
BTN_TOUCH = 0x14A
ABS_X, ABS_Y = 0x00, 0x01
ABS_MT_SLOT, ABS_MT_POSITION_X, ABS_MT_POSITION_Y = 0x2F, 0x35, 0x36
ABS_MT_TRACKING_ID = 0x39
INPUT_PROP_DIRECT = 0x01
BUS_VIRTUAL = 0x06
# from linux/uinput.h
UI_SET_EVBIT, UI_SET_KEYBIT = 0x40045564, 0x40045565
UI_SET_ABSBIT, UI_SET_PROPBIT = 0x40045567, 0x4004556E
UI_DEV_SETUP, UI_ABS_SETUP = 0x405C5503, 0x401C5504
UI_DEV_CREATE, UI_DEV_DESTROY = 0x5501, 0x5502

# what the device reports for its right and its lower edge
RANGE = 4095
WANTED = re.compile(r'SELFTEST: touch: tap .* at (\d+),(\d+) of (\d+)x(\d+)')
ENDED = re.compile(r'^SELFTEST: (PASSED|FAILED)$')


def create_device():
    fd = os.open('/dev/uinput', os.O_WRONLY | os.O_NONBLOCK)
    fcntl.ioctl(fd, UI_SET_EVBIT, EV_KEY)
    fcntl.ioctl(fd, UI_SET_EVBIT, EV_ABS)
    fcntl.ioctl(fd, UI_SET_KEYBIT, BTN_TOUCH)
    fcntl.ioctl(fd, UI_SET_PROPBIT, INPUT_PROP_DIRECT)
    for code, top in (
        (ABS_X, RANGE),
        (ABS_Y, RANGE),
        (ABS_MT_SLOT, 4),
        (ABS_MT_POSITION_X, RANGE),
        (ABS_MT_POSITION_Y, RANGE),
        (ABS_MT_TRACKING_ID, 65535),
    ):
        fcntl.ioctl(fd, UI_SET_ABSBIT, code)
        # code, padding, then value, minimum, maximum, fuzz, flat, resolution
        fcntl.ioctl(fd, UI_ABS_SETUP,
                    struct.pack('<HHiiiiii', code, 0, 0, 0, top, 0, 0, 0))
    # bus, vendor, product, version, name, force feedback effects
    fcntl.ioctl(fd, UI_DEV_SETUP,
                struct.pack('<HHHH80sI', BUS_VIRTUAL, 0x1209, 0x0001, 1,
                            b'picam self test touch screen', 0))
    fcntl.ioctl(fd, UI_DEV_CREATE)
    return fd


def emit(fd, kind, code, value):
    # struct input_event: time (two 64-bit numbers), type, code, value
    os.write(fd, struct.pack('<qqHHi', 0, 0, kind, code, value))


def tap(fd, x, y, number):
    emit(fd, EV_ABS, ABS_MT_SLOT, 0)
    emit(fd, EV_ABS, ABS_MT_TRACKING_ID, number)
    emit(fd, EV_ABS, ABS_MT_POSITION_X, x)
    emit(fd, EV_ABS, ABS_MT_POSITION_Y, y)
    emit(fd, EV_KEY, BTN_TOUCH, 1)
    emit(fd, EV_ABS, ABS_X, x)
    emit(fd, EV_ABS, ABS_Y, y)
    emit(fd, EV_SYN, 0, 0)
    time.sleep(0.09)
    emit(fd, EV_ABS, ABS_MT_TRACKING_ID, -1)
    emit(fd, EV_KEY, BTN_TOUCH, 0)
    emit(fd, EV_SYN, 0, 0)


def main():
    if len(sys.argv) < 2:
        sys.exit('usage: virtual_touch.py <log file of the app> [seconds]')
    log_path = sys.argv[1]
    limit = float(sys.argv[2]) if len(sys.argv) > 2 else 600
    fd = create_device()
    print('ready', flush=True)
    start = time.monotonic()
    taps = 0
    seen = 0
    ended = False
    try:
        while not ended and time.monotonic() - start < limit:
            time.sleep(0.1)
            try:
                with open(log_path, errors='replace') as log:
                    text = log.read()
            except FileNotFoundError:
                continue
            # complete lines only
            lines = text[:text.rfind('\n') + 1].splitlines()
            for line in lines[seen:]:
                match = WANTED.search(line)
                if match:
                    x, y, width, height = (int(n) for n in match.groups())
                    time.sleep(0.3)
                    taps += 1
                    tap(fd, round(x * RANGE / (width - 1)),
                        round(y * RANGE / (height - 1)), taps)
                    print(f'tap {taps} at {x},{y} of {width}x{height}',
                          flush=True)
                ended = ended or ENDED.match(line) is not None
            seen = len(lines)
    finally:
        fcntl.ioctl(fd, UI_DEV_DESTROY)
        os.close(fd)
        print(f'{taps} taps, device removed', flush=True)


main()
