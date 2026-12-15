#!/usr/bin/env python3
"""Press Space once a second through a virtual uinput keyboard until killed.

ingame.sh runs it from the game launch until the main menu, so the intro movies are skipped. The key goes to the
focused window of the seat (works on Wayland and X11); /dev/uinput must be writable (group `users` on the dev machine)
and the uinput module loaded. `--check` only opens /dev/uinput: ingame.sh runs it before the launch.
Standard library only.
"""
import fcntl
import os
import signal
import struct
import sys
import time

UI_SET_EVBIT = 0x40045564  # _IOW('U', 100, int)
UI_SET_KEYBIT = 0x40045565  # _IOW('U', 101, int)
UI_DEV_SETUP = 0x405C5503  # _IOW('U', 3, struct uinput_setup), 92 bytes
UI_DEV_CREATE = 0x5501
UI_DEV_DESTROY = 0x5502
EV_SYN, EV_KEY, SYN_REPORT, KEY_SPACE, BUS_VIRTUAL = 0, 1, 0, 57, 6


def emit(fd, etype, code, value):
    os.write(fd, struct.pack("qqHHi", 0, 0, etype, code, value))  # struct input_event, x86_64


def main():
    if sys.argv[1:] == ["--check"]:  # ingame.sh, before the launch: fails if the module is not loaded or not writable
        os.close(os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK))
        return
    interval = float(sys.argv[1]) if len(sys.argv) > 1 else 1.0
    fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
    fcntl.ioctl(fd, UI_SET_EVBIT, EV_KEY)
    fcntl.ioctl(fd, UI_SET_KEYBIT, KEY_SPACE)
    fcntl.ioctl(fd, UI_DEV_SETUP, struct.pack("HHHH80sI", BUS_VIRTUAL, 0x1, 0x1, 1, b"w3c-test-space", 0))
    fcntl.ioctl(fd, UI_DEV_CREATE)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    try:
        time.sleep(1.0)  # the compositor picks up a new device asynchronously
        while True:
            emit(fd, EV_KEY, KEY_SPACE, 1)
            emit(fd, EV_SYN, SYN_REPORT, 0)
            time.sleep(0.05)
            emit(fd, EV_KEY, KEY_SPACE, 0)
            emit(fd, EV_SYN, SYN_REPORT, 0)
            time.sleep(interval)
    finally:
        emit(fd, EV_KEY, KEY_SPACE, 0)  # never leave the key held when killed between down and up
        emit(fd, EV_SYN, SYN_REPORT, 0)
        fcntl.ioctl(fd, UI_DEV_DESTROY)
        os.close(fd)


if __name__ == "__main__":
    main()
