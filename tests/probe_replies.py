#!/usr/bin/env python3
"""Inspect how SCL replies are packetised over the DOT4 channel."""
import time

import usb.core
import usb.util

from scan import Dot4, VID, PID


def open_dot4():
    dev = usb.core.find(idVendor=VID, idProduct=PID)
    if dev is None:
        raise SystemExit("scanner not found")
    try:
        dev.reset()
    except Exception:
        pass
    time.sleep(2)
    dev = usb.core.find(idVendor=VID, idProduct=PID)
    dev.set_configuration()
    usb.util.claim_interface(dev, 2)
    d = Dot4(dev, verbose=False)
    assert d.init(), "init"
    assert d.get_socket(b"HP-SCAN"), "socket"
    assert d.open_channel(), "channel"
    try:
        while True:
            p = d.packet(500)
            d.process_reverse(p)
    except TimeoutError:
        pass
    return dev, d


def send(d, text):
    d.send_data(b"\x1b" + text.encode("ascii"))


def drain(d, ms=1200):
    out = []
    deadline = time.time() + ms / 1000.0
    while time.time() < deadline:
        p = d.read_data(400)
        if p is None:
            break
        out.append(p[5])
    return out


def main():
    dev, d = open_dot4()
    try:
        send(d, "E")
        time.sleep(1)
        send(d, "*f1H")
        send(d, "*f0I")
        for q in ("*s505E", "*s259E", "*s1025E", "*s1026E"):
            send(d, q)
            replies = drain(d)
            print(f"{q:10s} -> {[r for r in replies]}", flush=True)
        send(d, "E")
        send(d, "*f0H")
    finally:
        usb.util.release_interface(dev, 2)
        usb.util.dispose_resources(dev)


if __name__ == "__main__":
    main()
