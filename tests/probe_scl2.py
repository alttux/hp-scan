#!/usr/bin/env python3
"""Deeper SCL probe with delays and repeated reads."""
import time
import usb.core
import usb.util

VID, PID = 0x03F0, 0x7611
EP_OUT, EP_IN = 0x08, 0x89

dev = usb.core.find(idVendor=VID, idProduct=PID)
if dev is None:
    raise SystemExit("device not found")
dev.set_configuration()
usb.util.claim_interface(dev, 1)
print("claimed iface 1")

def cmd(text, delay=0.15):
    data = text.encode("ascii") + b"\x00"
    try:
        n = dev.write(EP_OUT, data, timeout=3000)
        print(f"W {text!r} ({len(data)}b) -> {n}")
    except usb.core.USBError as e:
        print(f"W {text!r} error: {e}")
    time.sleep(delay)

def drain(label, tries=6):
    for i in range(tries):
        try:
            data = bytes(dev.read(EP_IN, 512, timeout=800))
            print(f"R[{label}#{i}] {len(data)}b {data[:80]!r}")
            if data:
                return data
        except usb.core.USBTimeoutError:
            print(f"R[{label}#{i}] timeout")
            return b""
        except usb.core.USBError as e:
            print(f"R[{label}#{i}] error: {e}")
            return b""
    return b""

cmd("\x1bE", 0.3)
cmd("*f1H")
cmd("*f0I")
cmd("*s505E")
drain("505")

cmd("*f0I")
drain("f0I")

cmd("*s259E")
drain("259")

usb.util.release_interface(dev, 1)
usb.util.dispose_resources(dev)
