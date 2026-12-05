#!/usr/bin/env python3
"""DOT4 transport test for the HP DeskJet F2400 scanner interface."""
import struct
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
    def __init__(self, dev, ep_out, ep_in, iface):
        self.dev = dev
        self.ep_out = ep_out
        self.ep_in = ep_in
        self.iface = iface
        self.buf = b""
        self.sockid = None
        self.h2psize = 0
        self.p2hsize = 0
        self.h2pcredit = 0
        self.p2hcredit = 0

    def write(self, data):
        n = self.dev.write(self.ep_out, data, timeout=5000)
        print(f"  -> {len(data)}b {data[:24]!r}{'...' if len(data) > 24 else ''} ({n})")

    def fill(self, timeout=5000):
        try:
            chunk = bytes(self.dev.read(self.ep_in, 65536, timeout=timeout))
        except usb.core.USBTimeoutError:
            return False
        except usb.core.USBError as e:
            print("  read err", e)
            return False
        if chunk:
            print(f"  <- {len(chunk)}b {chunk[:32]!r}{'...' if len(chunk) > 32 else ''}")
            self.buf += chunk
            return True
        return False

    def packet(self, timeout=5000):
        deadline = time.time() + timeout / 1000.0
        while len(self.buf) < 6:
            if time.time() > deadline:
                raise TimeoutError("header timeout")
            if not self.fill(max(200, int((deadline - time.time()) * 1000))):
                continue
        psid, ssid, length, credit, control = struct.unpack(">BBHBB", self.buf[:6])
        while len(self.buf) < length:
            if time.time() > deadline:
                raise TimeoutError(f"payload timeout ({len(self.buf)}/{length})")
            if not self.fill(max(200, int((deadline - time.time()) * 1000))):
                continue
        payload = self.buf[6:length]
        self.buf = self.buf[length:]
        return psid, ssid, length, credit, control, payload

    def init(self):
        self.write(hdr(0, 0, 8, credit=1) + bytes([DOT4_INIT, 0x20]))
        p = self.packet()
        print(f"  init: {p}")
        return p[5][:2] == bytes([0x80, 0])

    def get_socket(self, service=b"HP-SCAN"):
        self.write(hdr(0, 0, 7 + len(service), credit=1) + bytes([DOT4_GET_SOCKET]) + service)
        p = self.packet()
        print(f"  get_socket: {p}")
        if p[5] and p[5][0] == 0x80 | DOT4_GET_SOCKET and p[5][1] == 0:
            self.sockid = p[5][2]
            return True
        return False

    def open_channel(self):
        self.write(hdr(0, 0, 15, credit=1) + bytes([DOT4_OPEN_CHANNEL, self.sockid, self.sockid])
                   + struct.pack(">HHH", 0x4000, 0x4000, 0xFFFF))
        p = self.packet()
        print(f"  open_channel: {p}")
        pl = p[5]
        if len(pl) >= 11 and pl[0] == 0x80 | DOT4_OPEN_CHANNEL and pl[1] == 0:
            self.h2psize, self.p2hsize, self.h2pcredit = struct.unpack(">HHH", pl[3:9])
            print(f"  sizes: h2p={self.h2psize} p2h={self.p2hsize} credit={self.h2pcredit}")
            return True
        return False

    def send_data(self, data):
        self.write(hdr(self.sockid, self.sockid, len(data) + 6) + data)

    def grant_credit(self, n=1):
        self.write(hdr(0, 0, 11, credit=1) + bytes([DOT4_CREDIT, self.sockid, self.sockid])
                   + struct.pack(">H", n))
        p = self.packet()
        print(f"  credit: {p}")
        self.p2hcredit += n


def main():
    dev = usb.core.find(idVendor=VID, idProduct=PID)
    if dev is None:
        raise SystemExit("device not found")
    print("reset")
    try:
        dev.reset()
    except Exception as e:
        print(" reset err", e)
    time.sleep(2)
    dev = usb.core.find(idVendor=VID, idProduct=PID)
    dev.set_configuration()
    usb.util.claim_interface(dev, 2)
    print("claimed iface 2 alt 0")
    try:
        d = Dot4(dev, 0x06, 0x87, 2)
        if d.init():
            if d.get_socket():
                if d.open_channel():
                    print("sending SCL reset")
                    d.send_data(b"\x1bE")
                    time.sleep(0.2)
                    print("sending *s505E")
                    d.send_data(b"\x1b*s505E")
                    try:
                        p = d.packet(4000)
                        print("SCL response:", p)
                    except Exception as e:
                        print("no SCL response:", e)
    finally:
        usb.util.release_interface(dev, 2)
        usb.util.dispose_resources(dev)


if __name__ == "__main__":
    main()
