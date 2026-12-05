#!/usr/bin/env python3
"""DOT4 SCL with correct reverse-command (credit) handling."""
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

    def reply(self, cmd, psocket, ssocket, extra=b""):
        body = bytes([cmd | 0x80, 0]) + bytes([psocket, ssocket]) + extra
        self.write(hdr(0, 0, 6 + len(body), credit=1) + body)

    def handle(self, p):
        """Handle a packet from the device; return True if it was a data/response packet."""
        psid, ssid, length, credit, control, payload = p
        if psid == 0 and ssid == 0 and payload:
            cmd = payload[0]
            if cmd == DOT4_CREDIT:
                val = struct.unpack(">H", payload[3:5])[0]
                self.h2pcredit += val
                print(f"  credit +{val} (h2p={self.h2pcredit})")
                self.reply(DOT4_CREDIT, payload[1], payload[2])
            elif cmd == DOT4_CREDIT_REQUEST:
                print(f"  credit request {payload!r}")
                self.reply(DOT4_CREDIT_REQUEST, payload[1], payload[2], struct.pack(">H", 0))
            elif cmd == 0x7F:
                print(f"  DOT4 ERROR {payload!r}")
            else:
                print(f"  reverse cmd {payload!r}")
                self.reply(cmd, payload[1] if len(payload) > 1 else 0,
                           payload[2] if len(payload) > 2 else 0)
            return False
        # data packet for our channel
        if credit:
            self.h2pcredit += credit
            print(f"  piggyback credit +{credit} (h2p={self.h2pcredit})")
        return True

    def pump(self, timeout=1000, collect_data=True):
        out = []
        try:
            while True:
                p = self.packet(timeout)
                print("  packet:", p)
                if self.handle(p) and collect_data:
                    out.append(p)
        except TimeoutError:
            pass
        return out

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
        print(f"start h2p={d.h2pcredit} sock={d.sockid}")
        for text in (b"\x1bE", b"\x1b*f1H", b"\x1b*f0I", b"\x1b*s505E"):
            print(f"send {text!r}")
            d.send_data(text)
            time.sleep(0.3)
            data = d.pump(2000)
            for p in data:
                print("  DATA:", p)
        print("final pump")
        for p in d.pump(4000):
            print("  DATA:", p)
    finally:
        usb.util.release_interface(dev, 2)
        usb.util.dispose_resources(dev)


if __name__ == "__main__":
    main()
