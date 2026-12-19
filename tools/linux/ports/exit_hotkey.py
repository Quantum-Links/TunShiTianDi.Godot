#!/usr/bin/env python3
"""Exit the game when a muOS hardware exit combo is pressed on the physical pad.

Also listens on muOS-Keys if present. Started by TunShiTianDi.sh only on
muOS-like systems, so the port still exits when the built-in Force Quit
(muOS proc_die.sh with foreground_process=external) cannot find the game.
"""
import glob
import os
import select
import signal
import struct
import sys
import time

DEV_NAMES = ("muOS-Input-Source", "muOS-Keys")
GAME = sys.argv[1] if len(sys.argv) > 1 else "tunshitiandi.aarch64"
EV_KEY = 1
EVENT_FMT = "<qqHHi"
EVENT_SIZE = struct.calcsize(EVENT_FMT)

# Linux input key codes on muOS-Input-Source / muOS-Keys.
COMBOS = (
    {0x13A, 0x13B},               # SELECT + START
    {0x13C, 0x13B},               # MENU + START
    {0x139, 0x13A, 0x131},        # R2 + SELECT + B (muOS Force Quit)
)


def find_devices():
    devs = []
    # muOS 2606 exposes the physical pad here (same 13:65 as sysfs event1,
    # whose /dev/input/event1 node is usually not created).
    for path in sorted(glob.glob("/dev/muinput/*-source")):
        if os.access(path, os.R_OK) and path not in devs:
            devs.append(path)
    for path in sorted(glob.glob("/sys/class/input/event*/device/name")):
        try:
            with open(path, "r", encoding="utf-8", errors="ignore") as fh:
                if fh.read().strip() in DEV_NAMES:
                    dev = "/dev/input/" + path.split("/")[4]
                    if os.path.exists(dev) and dev not in devs:
                        devs.append(dev)
        except OSError:
            pass
    return devs


def find_game_pids():
    pids = []
    target = GAME.encode()
    for path in glob.glob("/proc/[0-9]*/cmdline"):
        try:
            with open(path, "rb") as fh:
                exe = fh.read().split(b"\0", 1)[0]
        except OSError:
            continue
        if exe == target or exe.endswith(b"/" + target):
            try:
                pids.append(int(path.split("/")[2]))
            except ValueError:
                pass
    return pids


def close_game():
    pids = find_game_pids()
    if not pids:
        return False
    for pid in pids:
        try:
            os.kill(pid, signal.SIGTERM)
        except OSError:
            pass
    return True


def close_all(fds):
    for fd in list(fds):
        try:
            os.close(fd)
        except OSError:
            pass
        fds.remove(fd)


def main():
    parent = os.getppid()
    fds = []
    down = set()

    while os.getppid() == parent:
        if not fds:
            for dev in find_devices():
                try:
                    fds.append(os.open(dev, os.O_RDONLY | os.O_NONBLOCK))
                except OSError:
                    pass
            if not fds:
                time.sleep(0.5)
                continue
            down.clear()

        try:
            ready, _, _ = select.select(fds, [], [], 0.5)
        except (OSError, ValueError):
            close_all(fds)
            continue

        for fd in ready:
            try:
                data = os.read(fd, EVENT_SIZE * 64)
            except (BlockingIOError, InterruptedError):
                continue
            except OSError:
                try:
                    os.close(fd)
                except OSError:
                    pass
                if fd in fds:
                    fds.remove(fd)
                continue

            for off in range(0, len(data) - EVENT_SIZE + 1, EVENT_SIZE):
                _, _, ev_type, code, value = struct.unpack_from(EVENT_FMT, data, off)
                if ev_type != EV_KEY:
                    continue
                if value == 1:
                    down.add(code)
                elif value == 0:
                    down.discard(code)

            for combo in COMBOS:
                if combo.issubset(down):
                    if close_game():
                        close_all(fds)
                        return 0
                    break
    close_all(fds)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
