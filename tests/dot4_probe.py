#!/usr/bin/env python3
"""Minimal IEEE-1284.4 (DOT4) transport probe for HP DeskJet F2400.

Implements just enough of HPLIP's dot4.c to initialise the transport and
open the HP-SCAN channel.
"""
import struct
import sys
import time
import usb.core
import usb.util

VID, PID = 0x03F0, 0x7611

DOT4_INIT = 0
DOT4_OPEN_CHANNEL = 1
DOT4_CLOSE_CHANNEL = 2
DOT4_CREDIT = 3
DOT4_CREDIT_REQUEST = 4
DOT4_GET_SOCKET = 9
DOT4_EXIT = 8


def hdr(psid, ssid, length, credit=0, control=0):
    return struct.pack(">BBHBB", psid, ssid, length, credit, control)


class Dot4:
    def __init__(self, dev, ep_out, ep_in):
        self.dev = dev
        self.ep_out = ep_out
        self.ep_in = ep_in
        self.sockid = None
        self.h2psize = 0
        self.p2hsize = 0
        self.h2pcredit = 0
        self.p2hcredit = 0

    def write(self, data, timeout=5000):
        return self.dev.write(self.ep_out, data, timeout=timeout)

    def read_exact(self, n, timeout=5000):
        buf = b""
        while len(buf) < n:
            chunk = bytes(self.dev.read(self.ep_in, n - len(buf), timeout=timeout))
            if not chunk:
                raise IOError("short read")
            buf += chunk
        return buf

    def read_packet(self, timeout=5000):
        h = self.read_exact(6, timeout)
        psid, ssid, length, credit, control = struct.unpack(">BBHBB", h)
        payload = self.read_exact(length - 6, timeout) if length > 6 else b""
        return psid, ssid, length, credit, control, payload

    def init(self):
        pkt = hdr(0, 0, 8, credit=1) + bytes([DOT4_INIT, 0x20])
        self.write(pkt)
        psid, ssid, length, credit, control, payload = self.read_packet()
        print(f"  init reply: psid={psid} ssid={ssid} len={length} credit={credit} "
              f"control={control} payload={payload!r}")
        return payload[:2] == bytes([0x80, 0])

    def get_socket(self, service=b"HP-SCAN"):
        pkt = hdr(0, 0, 7 + len(service), credit=1) + bytes([DOT4_GET_SOCKET]) + service
        self.write(pkt)
        psid, ssid, length, credit, control, payload = self.read_packet()
        print(f"  get_socket reply: psid={psid} ssid={ssid} len={length} "
              f"credit={credit} payload={payload!r}")
        if len(payload) >= 3 and payload[0] == 0x80 | DOT4_GET_SOCKET and payload[1] == 0:
            self.sockid = payload[2]
            return True
        return False

    def open_channel(self):
        pkt = hdr(0, 0, 15, credit=1) + bytes([DOT4_OPEN_CHANNEL, self.sockid, self.sockid]) \
              + struct.pack(">HHH", 0x4000, 0x4000, 0xFFFF)
        self.write(pkt)
        psid, ssid, length, credit, control, payload = self.read_packet()
        print(f"  open_channel reply: psid={psid} ssid={ssid} len={length} "
              f"credit={credit} payload={payload!r}")
        if len(payload) >= 9 and payload[0] == 0x80 | DOT4_OPEN_CHANNEL and payload[1] == 0:
            maxp2s, maxs2p, maxcredit, credit = struct.unpack(">HHHH", payload[3:11])
            self.h2psize = maxp2s
            self.p2hsize = maxs2p
            self.h2pcredit = credit
            print(f"  h2psize={self.h2psize} p2hsize={self.p2hsize} h2pcredit={self.h2pcredit}")
            return True
        return False

    def send_data(self, data):
        n = len(data) + 6
        pkt = hdr(self.sockid, self.sockid, n) + data
        self.write(pkt)
        self.h2pcredit -= 1

    def credit(self, n=1):
        pkt = hdr(0, 0, 11, credit=1) + bytes([DOT4_CREDIT, self.sockid, self.sockid]) + struct.pack(">H", n)
        self.write(pkt)
        psid, ssid, length, credit, control, payload = self.read_packet()
        print(f"  credit reply: {payload!r}")
        self.p2hcredit += n


def try_combo(iface, alt, ep_out, ep_in, ecp77):
    print(f"\n=== iface {iface} alt {alt} ep {ep_out:#04x}/{ep_in:#04x} ecp77={ecp77} ===")
    dev = usb.core.find(idVendor=VID, idProduct=PID)
    if dev is None:
        print("  device gone")
        return
    dev.set_configuration()
    try:
        if alt:
            dev.set_interface_altsetting(interface=iface, alternate_setting=alt)
    except usb.core.USBError as e:
        print("  altsetting err", e)
    try:
        usb.util.claim_interface(dev, iface)
    except usb.core.USBError as e:
        print("  claim err", e)
        return
    try:
        if ecp77:
            try:
                b = dev.ctrl_transfer(0xC1, 0, 77, iface, 1, timeout=3000)
                print(f"  ecp77 -> {bytes(b)!r}")
            except usb.core.USBError as e:
                print("  ecp77 err", e)
        d = Dot4(dev, ep_out, ep_in)
        if d.init():
            d.get_socket(b"HP-SCAN")
    except Exception as e:
        print("  error:", type(e).__name__, e)
    finally:
        try:
            usb.util.release_interface(dev, iface)
        except Exception:
            pass
        usb.util.dispose_resources(dev)
        time.sleep(0.5)


if __name__ == "__main__":
    try_combo(1, 0, 0x08, 0x89, True)
    try_combo(2, 0, 0x06, 0x87, False)
    try_combo(2, 1, 0x06, 0x87, False)
