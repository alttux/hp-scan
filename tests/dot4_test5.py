#!/usr/bin/env python3
"""DOT4 SCL full initialization sequence from the USB trace."""
import struct
import time
import usb.core
import usb.util

VID, PID = 0x03F0, 0x7611
DOT4_INIT, DOT4_OPEN_CHANNEL, DOT4_CREDIT, DOT4_GET_SOCKET = 0, 1, 3, 9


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
        print(f"  -> {data[:28]!r}")

    def fill(self, timeout=3000):
        try:
            chunk = bytes(self.dev.read(self.ep_in, 65536, timeout=timeout))
        except usb.core.USBTimeoutError:
            return False
        if chunk:
            print(f"  <- {chunk[:56]!r}{'...' if len(chunk) > 56 else ''}")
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
                raise TimeoutError("payload timeout")
            self.fill(max(100, int((deadline - time.time()) * 1000)))
        payload = self.buf[6:length]
        self.buf = self.buf[length:]
        return psid, ssid, length, credit, control, payload

    def handle(self, p):
        psid, ssid, length, credit, control, payload = p
        if credit:
            self.h2pcredit += credit
            print(f"  header credit +{credit} (h2p={self.h2pcredit})")
        if not payload:
            return
        if payload[0] == 0x03:
            val = struct.unpack(">H", payload[3:5])[0]
            self.h2pcredit += val
            print(f"  credit cmd +{val} (h2p={self.h2pcredit})")
        elif payload[0] == 0x7f:
            print(f"  DOT4 ERROR {payload!r}")

    def pump(self, timeout=2000):
        got = []
        try:
            while True:
                p = self.packet(timeout)
                got.append(p)
                print("  packet:", p)
                self.handle(p)
        except TimeoutError:
            pass
        return got

    def wait_credit(self, timeout=15000):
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
            return True
        return False

    def send_data(self, data, timeout=15000):
        chunk = self.h2psize - 6
        for i in range(0, len(data), chunk):
            part = data[i:i + chunk]
            if not self.wait_credit(timeout):
                raise TimeoutError("no credit")
            self.write(hdr(self.sockid, self.sockid, len(part) + 6) + part)
            self.h2pcredit -= 1
            print(f"  sent, h2p={self.h2pcredit}")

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
        d.pump(800)
        print(f"start credits h2p={d.h2pcredit} sock={d.sockid}")
        for text in (b"\x1bE", b"\x1b*f1H", b"\x1b*f0I", b"\x1b*s505E"):
            print(f"send {text!r}")
            d.send_data(text, timeout=20000)
            d.pump(2500)
        print("final pump")
        d.pump(6000)
        print(f"end credits h2p={d.h2pcredit}")
    finally:
        usb.util.release_interface(dev, 2)
        usb.util.dispose_resources(dev)


if __name__ == "__main__":
    main()
