#!/usr/bin/env python3
"""Probe the transport with a standard SCSI INQUIRY."""
import time
import usb.core
import usb.util

VID, PID = 0x03F0, 0x7611

def get_dev():
    d = usb.core.find(idVendor=VID, idProduct=PID)
    if d is None:
        raise SystemExit("device not found")
    return d

def rd(dev, ep, size, timeout=4000):
    try:
        data = bytes(dev.read(ep, size, timeout=timeout))
        print(f"    R {len(data)}b {data[:64]!r}")
        return data
    except usb.core.USBTimeoutError:
        print("    R timeout")
        return None
    except usb.core.USBError as e:
        print("    R err", e)
        return None

def wr(dev, ep, data):
    try:
        n = dev.write(ep, data, timeout=3000)
        print(f"    W {data!r} -> {n}")
    except usb.core.USBError as e:
        print("    W err", e)

dev = get_dev()
print("reset device...")
try:
    dev.reset()
except usb.core.USBError as e:
    print("reset err", e)
time.sleep(2)
dev = get_dev()
dev.set_configuration()

inquiry = bytes([0x12, 0, 0, 0, 0x24, 0])

for intf, ep_out, ep_in in ((1, 0x08, 0x89), (0, 0x01, 0x82)):
    print(f"\n=== iface {intf} ===")
    try:
        usb.util.claim_interface(dev, intf)
    except usb.core.USBError as e:
        print("  claim err", e)
        continue
    for ep in (ep_out, ep_in):
        try:
            dev.clear_halt(ep)
        except Exception as e:
            pass
    wr(dev, ep_out, inquiry)
    time.sleep(0.2)
    rd(dev, ep_in, 64)
    usb.util.release_interface(dev, intf)
    time.sleep(0.2)

usb.util.dispose_resources(dev)
