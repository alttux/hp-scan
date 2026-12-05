#!/usr/bin/env python3
"""Try raw SCL on both candidate interfaces/endpoint pairs."""
import time
import usb.core
import usb.util

VID, PID = 0x03F0, 0x7611
dev = usb.core.find(idVendor=VID, idProduct=PID)
if dev is None:
    raise SystemExit("device not found")
dev.set_configuration()

def try_iface(num, ep_out, ep_in):
    print(f"\n=== interface {num} ep {ep_out:#04x}/{ep_in:#04x} ===")
    try:
        usb.util.claim_interface(dev, num)
    except usb.core.USBError as e:
        print("claim failed:", e)
        return
    try:
        for text in (b"\x1bE", b"\x1b*f1H", b"\x1b*f0I", b"\x1b*s505E"):
            try:
                n = dev.write(ep_out, text, timeout=3000)
                print(f"W {text!r} -> {n}")
            except usb.core.USBError as e:
                print("W err", e)
            time.sleep(0.1)
        for i in range(8):
            try:
                data = bytes(dev.read(ep_in, 512, timeout=1000))
                print(f"R{i} {len(data)}b {data[:64]!r}")
                if data:
                    break
            except usb.core.USBTimeoutError:
                print(f"R{i} timeout")
                break
            except usb.core.USBError as e:
                print(f"R{i} err {e}")
                break
    finally:
        usb.util.release_interface(dev, num)
        time.sleep(0.2)

try_iface(0, 0x01, 0x82)
try_iface(1, 0x08, 0x89)
usb.util.dispose_resources(dev)
