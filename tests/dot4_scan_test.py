#!/usr/bin/env python3
"""DOT4 SCL client with host->device and device->host credit handling."""
import struct
import time
import usb.core
import usb.util

VID, PID = 0x03F0, 0x7611
DOT4_INIT, DOT4_OPEN_CHANNEL, DOT4_CLOSE_CHANNEL = 0, 1, 2
DOT4_CREDIT, DOT4_CREDIT_REQUEST, DOT4_GET_SOCKET, DOT4_EXIT = 3, 4, 9, 8
DOT4_ERROR = 0x7F


def hdr(psid, ssid, length, credit=0, control=0):
    return struct.pack(">BBHBB", psid, ssid, length, credit, control)


class Dot4:
    def __init__(self, dev, ep_out, ep_in, verbose=True):
        self.dev, self.ep_out, self.ep_in = dev, ep_out, ep_in
        self.buf = b""
        self.sockid = None
        self.h2psize = 262
        self.p2hsize = 16384
        self.h2pcredit = 0
        self.p2hcredit = 0
        self.verbose = verbose

    def log(self, *a):
        if self.verbose:
            print(*a, flush=True)

    def write(self, data):
        self.dev.write(self.ep_out, data, timeout=5000)
        self.log(f"  -> {data[:28]!r}")

    def fill(self, timeout=3000):
        try:
            chunk = bytes(self.dev.read(self.ep_in, 65536, timeout=timeout))
        except usb.core.USBTimeoutError:
            return False
        if chunk:
            self.log(f"  <- {chunk[:56]!r}{'...' if len(chunk) > 56 else ''}")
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

    def send_reply(self, cmd, psocket, ssocket, extra=b""):
        body = bytes([cmd | 0x80, 0, psocket, ssocket]) + extra
        self.write(hdr(0, 0, 6 + len(body), credit=1) + body)

    def process_reverse(self, p):
        """Handle command packets from device. Returns True if consumed."""
        psid, ssid, length, credit, control, payload = p
        if psid != 0 or ssid != 0 or not payload:
            return False
        cmd = payload[0]
        if cmd == DOT4_CREDIT:
            val = struct.unpack(">H", payload[3:5])[0]
            self.h2pcredit += val
            self.log(f"  [credit grant +{val}, h2p={self.h2pcredit}]")
            self.send_reply(DOT4_CREDIT, payload[1], payload[2])
            return True
        if cmd == DOT4_CREDIT_REQUEST:
            self.log("  [credit request]")
            self.send_reply(DOT4_CREDIT_REQUEST, payload[1], payload[2], struct.pack(">H", 0))
            return True
        if cmd == DOT4_ERROR:
            self.log(f"  [DOT4 ERROR {payload!r}]")
            return True
        self.log(f"  [reverse cmd {payload!r}]")
        self.send_reply(cmd, payload[1] if len(payload) > 1 else 0,
                        payload[2] if len(payload) > 2 else 0)
        return True

    def wait_credit(self, timeout=15000):
        deadline = time.time() + timeout / 1000.0
        while self.h2pcredit <= 0 and time.time() < deadline:
            try:
                p = self.packet(max(200, int((deadline - time.time()) * 1000)))
            except TimeoutError:
                break
            if not self.process_reverse(p):
                # a data packet arrived while we were waiting for credit
                self.buf = b""  # drop it; shouldn't happen
        return self.h2pcredit > 0

    def init(self):
        self.write(hdr(0, 0, 8, credit=1) + bytes([DOT4_INIT, 0x20]))
        p = self.packet()
        self.log("  init:", p)
        return p[5][:2] == bytes([0x80, 0])

    def get_socket(self, service=b"HP-SCAN"):
        self.write(hdr(0, 0, 7 + len(service), credit=1) + bytes([DOT4_GET_SOCKET]) + service)
        p = self.packet()
        self.log("  get_socket:", p)
        if p[5] and p[5][0] == 0x80 | DOT4_GET_SOCKET and p[5][1] == 0:
            self.sockid = p[5][2]
            return True
        return False

    def open_channel(self):
        self.write(hdr(0, 0, 15, credit=1) + bytes([DOT4_OPEN_CHANNEL, self.sockid, self.sockid])
                   + struct.pack(">HHH", 0x4000, 0x4000, 0xFFFF))
        p = self.packet()
        self.log("  open_channel:", p)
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

    def grant_credit(self, n=1, timeout=5000):
        self.write(hdr(0, 0, 11, credit=1) + bytes([DOT4_CREDIT, self.sockid, self.sockid])
                   + struct.pack(">H", n))
        deadline = time.time() + timeout / 1000.0
        while time.time() < deadline:
            p = self.packet(max(200, int((deadline - time.time()) * 1000)))
            psid, ssid, length, credit, control, payload = p
            if psid == 0 and ssid == 0 and payload and payload[0] == 0x80 | DOT4_CREDIT:
                self.log("  [credit granted to device]")
                self.p2hcredit += n
                return True
            self.process_reverse(p)
        return False

    def read_data(self, timeout=5000):
        """Grant one credit and read one data packet for our socket."""
        if self.p2hcredit <= 0:
            if not self.grant_credit(1, timeout):
                return None
        deadline = time.time() + timeout / 1000.0
        while time.time() < deadline:
            p = self.packet(max(200, int((deadline - time.time()) * 1000)))
            psid, ssid, length, credit, control, payload = p
            if psid == self.sockid and ssid == self.sockid:
                self.p2hcredit -= 1
                if credit:
                    self.h2pcredit += credit
                return p
            self.process_reverse(p)
        return None


def main():
    dev = usb.core.find(idVendor=VID, idProduct=PID)
    if dev is None:
        raise SystemExit("no device")
    try:
        dev.reset()
    except Exception as e:
        print("reset:", e)
    time.sleep(2)
    dev = usb.core.find(idVendor=VID, idProduct=PID)
    dev.set_configuration()
    usb.util.claim_interface(dev, 2)
    try:
        d = Dot4(dev, 0x06, 0x87)
        assert d.init()
        assert d.get_socket()
        assert d.open_channel()
        # drain initial credit grant
        try:
            while True:
                p = d.packet(500)
                d.process_reverse(p)
        except TimeoutError:
            pass
        print(f"sock={d.sockid} h2p={d.h2pcredit}")

        print("SCL reset")
        d.send_data(b"\x1bE")
        time.sleep(1)
        print("lock")
        d.send_data(b"\x1b*f1H")
        d.send_data(b"\x1b*f0I")
        print("session query")
        d.send_data(b"\x1b*s505E")
        resp = d.read_data(6000)
        print("RESPONSE:", resp)
    finally:
        usb.util.release_interface(dev, 2)
        usb.util.dispose_resources(dev)


if __name__ == "__main__":
    main()
