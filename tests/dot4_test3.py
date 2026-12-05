#!/usr/bin/env python3
"""DOT4 SCL test with proper credit accounting."""
import struct
import time
import usb.core
import usb.util

VID, PID = 0x03F0, 0x7611
DOT4_INIT, DOT4_OPEN_CHANNEL, DOT4_CLOSE_CHANNEL = 0, 1, 2
DOT4_CREDIT, DOT4_CREDIT_REQUEST, DOT4_GET_SOCKET, DOT4_EXIT = 3, 4, 9, 8


def hdr(psid, ssid, length, credit=0, control=0):
    return struct.pack(">BBHBB", psid, ssid, length, credit, control)


class Dot4:
    def __init__(self, dev, ep_out, ep_in):
        self.dev, self.ep_out, self.ep_in = dev, ep_out, ep_in
        self.buf = b""
        self.sockid = None
        self.h2psize = 262
        self.p2hsize = 16384
        self.h2pcredit = 0
        self.p2hcredit = 0

    def write(self, data):
        self.dev.write(self.ep_out, data, timeout=5000)
        print(f"  -> {data[:24]!r}{'...' if len(data) > 24 else ''}")

    def fill(self, timeout=3000):
        try:
            chunk = bytes(self.dev.read(self.ep_in, 65536, timeout=timeout))
        except usb.core.USBTimeoutError:
            return False
        if chunk:
            print(f"  <- {chunk[:40]!r}{'...' if len(chunk) > 40 else ''}")
            self.buf += chunk
            return True
        return False

    def packet(self, timeout=3000):
        deadline = time.time() + timeout / 1000.0
        while len(self.buf) < 6:
            if time.time() > deadline:
                raise TimeoutError("header timeout")
            self.fill(max(100, int((deadline - time.time()) * 1000)))
        psid, ssid, length, credit, control = struct.unpack(">BBHBB", self.buf[:6])
        while len(self.buf) < length:
            if time.time() > deadline:
                raise TimeoutError(f"payload timeout {len(self.buf)}/{length}")
            self.fill(max(100, int((deadline - time.time()) * 1000)))
        payload = self.buf[6:length]
        self.buf = self.buf[length:]
        return psid, ssid, length, credit, control, payload

    def handle(self, p):
        psid, ssid, length, credit, control, payload = p
        if not payload:
            return
        cmd = payload[0]
        if cmd == 0x03:  # credit grant
            val = struct.unpack(">H", payload[3:5])[0]
            self.h2pcredit += val
            print(f"  credit +{val} (h2p={self.h2pcredit})")
        elif cmd == 0x7f:
            print(f"  DOT4 error {payload!r}")

    def wait_credit(self, timeout=4000):
        deadline = time.time() + timeout / 1000.0
        while self.h2pcredit <= 0 and time.time() < deadline:
            try:
                self.handle(self.packet(max(200, int((deadline - time.time()) * 1000))))
            except TimeoutError:
                break
        return self.h2pcredit > 0

    def init(self):
        self.write(hdr(0, 0, 8, credit=1) + bytes([DOT4_INIT, 0x20]))
        p = self.packet()
        print("  init:", p)
        return p[5][:2] == bytes([0x80, 0])

    def get_socket(self, service=b"HP-SCAN"):
        self.write(hdr(0, 0, 7 + len(service), credit=1) + bytes([DOT4_GET_SOCKET]) + service)
        p = self.packet()
        print("  get_socket:", p)
        if p[5] and p[5][0] == 0x80 | DOT4_GET_SOCKET and p[5][1] == 0:
            self.sockid = p[5][2]
            return True
        return False

    def open_channel(self):
        self.write(hdr(0, 0, 15, credit=1) + bytes([DOT4_OPEN_CHANNEL, self.sockid, self.sockid])
                   + struct.pack(">HHH", 0x4000, 0x4000, 0xFFFF))
        p = self.packet()
        print("  open_channel:", p)
        pl = p[5]
        if len(pl) >= 12 and pl[0] == 0x80 | DOT4_OPEN_CHANNEL and pl[1] == 0:
            self.h2psize = struct.unpack(">H", pl[4:6])[0]
            self.p2hsize = struct.unpack(">H", pl[6:8])[0]
            print(f"  sizes h2p={self.h2psize} p2h={self.p2hsize}")
            return True
        return False

    def send_data(self, data, timeout=5000):
        chunk = self.h2psize - 6
        for i in range(0, len(data), chunk):
            part = data[i:i + chunk]
            if not self.wait_credit(timeout):
                raise TimeoutError("no host-to-peripheral credit")
            self.write(hdr(self.sockid, self.sockid, len(part) + 6) + part)
            self.h2pcredit -= 1
            print(f"  h2p credit now {self.h2pcredit}")

    def credit(self, n=1):
        self.write(hdr(0, 0, 11, credit=1) + bytes([DOT4_CREDIT, self.sockid, self.sockid])
                   + struct.pack(">H", n))
        p = self.packet()
        print("  credit reply:", p)
        self.p2hcredit += n


def main():
    dev = usb.core.find(idVendor=VID, idProduct=PID)
    dev.reset()
    time.sleep(2)
    dev = usb.core.find(idVendor=VID, idProduct=PID)
    dev.set_configuration()
    usb.util.claim_interface(dev, 2)
    try:
        d = Dot4(dev, 0x06, 0x87)
        if not d.init() or not d.get_socket() or not d.open_channel():
            return
        print("drain after open:")
        try:
            while True:
                d.handle(d.packet(500))
        except TimeoutError:
            pass
        print(f"credits h2p={d.h2pcredit}")
        print("send SCL reset")
        d.send_data(b"\x1bE")
        time.sleep(0.5)
        try:
            while True:
                p = d.packet(500)
                print("  post-reset packet:", p)
                d.handle(p)
        except TimeoutError:
            pass
        print("send *s505E")
        d.send_data(b"\x1b*s505E")
        print("wait response:")
        try:
            while True:
                p = d.packet(3000)
                print("  packet:", p)
                d.handle(p)
        except TimeoutError:
            print("  (no more packets)")
    finally:
        usb.util.release_interface(dev, 2)
        usb.util.dispose_resources(dev)


if __name__ == "__main__":
    main()
