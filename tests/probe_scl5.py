#!/usr/bin/env python3
"""Try SCSI-CDB-style framing observed in the USB log."""
import time
import usb.core
import usb.util

VID, PID = 0x03F0, 0x7611
dev = usb.core.find(idVendor=VID, idProduct=PID)
if dev is None:
    raise SystemExit("device not found")
dev.set_configuration()
usb.util.claim_interface(dev, 1)

EP_OUT, EP_IN = 0x08, 0x89

def wr(data, label=""):
    try:
        n = dev.write(EP_OUT, data, timeout=3000)
        print(f"  W {label} {data[:16]!r}... -> {n}")
    except usb.core.USBError as e:
        print(f"  W {label} err {e}")

def rd(size=512, timeout=1500):
    try:
        data = bytes(dev.read(EP_IN, size, timeout=timeout))
        print(f"  R {len(data)}b {data[:80]!r}")
        return data
    except usb.core.USBTimeoutError:
        print("  R timeout")
        return None
    except usb.core.USBError as e:
        print("  R err", e)
        return None

def cdb_write(payload):
    return bytes([0x0a, 0, 0, (len(payload) >> 8) & 0xff, len(payload) & 0xff, 0])

def cdb_read(n, chan=0x0a):
    return bytes([0x08, 0, 0, (n >> 8) & 0xff, n & 0xff, chan])

payload = b"\x1b*s505E"

print("=== variant 1: combined CDB+payload, then read CDB, then IN ===")
wr(cdb_write(payload) + payload, "cdb+data")
wr(cdb_read(64), "read-cdb")
rd()
time.sleep(0.5)

print("=== variant 2: separate CDB and payload, then read CDB, then IN ===")
wr(cdb_write(payload), "cdb")
wr(payload, "data")
wr(cdb_read(64), "read-cdb")
rd()
time.sleep(0.5)

print("=== variant 3: separate CDB and payload, then IN only ===")
wr(cdb_write(payload), "cdb")
wr(payload, "data")
rd()
time.sleep(0.5)

print("=== variant 4: combined CDB+payload, IN only ===")
wr(cdb_write(payload) + payload, "cdb+data")
rd()
time.sleep(0.5)

print("=== variant 5: little-endian len cdb, combined, read cdb, IN ===")
c = bytes([0x0a, 0, 0, len(payload) & 0xff, 0, 0])
wr(c + payload, "cdb+data-le")
wr(bytes([0x08, 0, 0, 64, 0, 0x0a]), "read-cdb")
rd()

usb.util.release_interface(dev, 1)
usb.util.dispose_resources(dev)
