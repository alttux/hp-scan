#!/usr/bin/env python3
"""Minimal SCL probe: claim the printer-class interface and query a parameter."""
import sys
import usb.core
import usb.util

VID, PID = 0x03F0, 0x7611
EP_OUT, EP_IN = 0x08, 0x89

dev = usb.core.find(idVendor=VID, idProduct=PID)
if dev is None:
    raise SystemExit("device not found")

try:
    dev.set_configuration()
except usb.core.USBError as e:
    print("set_configuration:", e)

usb.util.claim_interface(dev, 1)
print("interface 1 claimed")

def cmd(text):
    data = text.encode("ascii") + b"\x00"
    n = dev.write(EP_OUT, data, timeout=3000)
    print(f"W {text!r} -> {n} bytes")

def rd(size=64, timeout=3000):
    try:
        data = bytes(dev.read(EP_IN, size, timeout=timeout))
        print("R", data)
        return data
    except usb.core.USBTimeoutError:
        print("R <timeout>")
        return b""

cmd("\x1bE")
cmd("*f1H")
cmd("*f0I")
cmd("*s505E")
rd()

usb.util.release_interface(dev, 1)
usb.util.dispose_resources(dev)
print("done")
