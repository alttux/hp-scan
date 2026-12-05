#!/usr/bin/env python3
"""Send properly ESC-prefixed SCL commands and read the reply."""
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

def scl(text):
    """text is the part after ESC, e.g. '*s505E'."""
    data = b"\x1b" + text.encode("ascii")
    n = dev.write(EP_OUT, data, timeout=3000)
    print(f"W {data!r} -> {n}")

def rd(size=64, timeout=3000):
    try:
        data = bytes(dev.read(EP_IN, size, timeout=timeout))
        print(f"R {len(data)}b {data!r}")
        return data
    except usb.core.USBTimeoutError:
        print("R timeout")
        return None
    except usb.core.USBError as e:
        print("R error", e)
        return None

scl("E")          # reset
time.sleep(0.3)
scl("*f1H")
time.sleep(0.1)
scl("*f0I")
time.sleep(0.1)
scl("*s505E")
rd()

usb.util.release_interface(dev, 1)
usb.util.dispose_resources(dev)
