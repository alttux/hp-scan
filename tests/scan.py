#!/usr/bin/env python3
"""Scan one page on an HP DeskJet F2400 series via SCL over USB (DOT4/1284.4).

Reimplements the transport used by the device: HP printer-class interface
(7/1/2) switched to IEEE-1284.4 mode, DOT4 channels, SCL commands, JPEG data.
"""
import os
import re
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
DOT4_ERROR = 0x7F

HERE = os.path.dirname(os.path.abspath(__file__))


def hdr(psid, ssid, length, credit=0, control=0):
    return struct.pack(">BBHBB", psid, ssid, length, credit, control)


class Dot4:
    def __init__(self, dev, ep_out=0x06, ep_in=0x87, verbose=True):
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
        self.dev.write(self.ep_out, data, timeout=10000)
        if self.verbose:
            self.log(f"  -> {data[:32]!r}{'...' if len(data) > 32 else ''}")

    def fill(self, timeout=5000):
        try:
            chunk = bytes(self.dev.read(self.ep_in, 262144, timeout=timeout))
        except usb.core.USBTimeoutError:
            return False
        if chunk:
            self.buf += chunk
            return True
        return False

    def packet(self, timeout=5000):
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
        psid, ssid, length, credit, control, payload = p
        if psid != 0 or ssid != 0 or not payload:
            return False
        cmd = payload[0]
        if cmd == DOT4_CREDIT:
            val = struct.unpack(">H", payload[3:5])[0]
            self.h2pcredit += val
            self.log(f"  [credit +{val} -> h2p={self.h2pcredit}]")
            self.send_reply(DOT4_CREDIT, payload[1], payload[2])
            return True
        if cmd == DOT4_CREDIT_REQUEST:
            self.send_reply(DOT4_CREDIT_REQUEST, payload[1], payload[2], struct.pack(">H", 0))
            return True
        if cmd == DOT4_ERROR:
            self.log(f"  [DOT4 ERROR {payload!r}]")
            return True
        self.log(f"  [reverse cmd {payload!r}]")
        self.send_reply(cmd, payload[1] if len(payload) > 1 else 0,
                        payload[2] if len(payload) > 2 else 0)
        return True

    def wait_credit(self, timeout=20000):
        deadline = time.time() + timeout / 1000.0
        while self.h2pcredit <= 0 and time.time() < deadline:
            try:
                p = self.packet(max(200, int((deadline - time.time()) * 1000)))
            except TimeoutError:
                break
            if not self.process_reverse(p):
                # data packet; put it back for the reader
                self.buf = hdr(p[0], p[1], p[2], p[3], p[4]) + p[5] + self.buf
                break
        return self.h2pcredit > 0

    # --- transport commands ---
    def init(self):
        self.write(hdr(0, 0, 8, credit=1) + bytes([DOT4_INIT, 0x20]))
        p = self.packet()
        return p[5][:2] == bytes([0x80, 0])

    def get_socket(self, service=b"HP-SCAN"):
        self.write(hdr(0, 0, 7 + len(service), credit=1) + bytes([DOT4_GET_SOCKET]) + service)
        p = self.packet()
        if p[5] and p[5][0] == 0x80 | DOT4_GET_SOCKET and p[5][1] == 0:
            self.sockid = p[5][2]
            return True
        return False

    def open_channel(self):
        self.write(hdr(0, 0, 15, credit=1) + bytes([DOT4_OPEN_CHANNEL, self.sockid, self.sockid])
                   + struct.pack(">HHH", 0x4000, 0x4000, 0xFFFF))
        p = self.packet()
        pl = p[5]
        if len(pl) >= 12 and pl[0] == 0x80 | DOT4_OPEN_CHANNEL and pl[1] == 0:
            self.h2psize = struct.unpack(">H", pl[4:6])[0]
            self.p2hsize = struct.unpack(">H", pl[6:8])[0]
            return True
        return False

    def send_data(self, data, timeout=20000):
        chunk = self.h2psize - 6
        for i in range(0, len(data), chunk):
            part = data[i:i + chunk]
            if not self.wait_credit(timeout):
                raise TimeoutError("no host->device credit")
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
                self.p2hcredit += n
                return True
            self.process_reverse(p)
        return False

    def read_data(self, timeout=5000):
        if self.p2hcredit <= 0:
            if not self.grant_credit(1, timeout):
                return None
        deadline = time.time() + timeout / 1000.0
        while time.time() < deadline:
            try:
                p = self.packet(max(200, int((deadline - time.time()) * 1000)))
            except TimeoutError:
                return None
            psid, ssid, length, credit, control, payload = p
            if psid == self.sockid and ssid == self.sockid:
                self.p2hcredit -= 1
                if credit:
                    self.h2pcredit += credit
                return p
            self.process_reverse(p)
        return None

    @staticmethod
    def _scl_complete(data, param):
        """Return (complete, reply) for an SCL inquiry reply to *s<param>E."""
        prefix = b"\x1b*s%d" % param
        if not data.startswith(prefix):
            return False, None
        i = len(prefix)
        if i >= len(data) or data[i:i + 1] != b"d":
            return False, None
        i += 1
        if i >= len(data):
            return False, None
        if data[i:i + 1] == b"N":            # null / unsupported
            return True, data[:i + 1]
        j = i
        while j < len(data) and 0x30 <= data[j] <= 0x39:
            j += 1
        if j == i or j >= len(data):
            return False, None
        value = int(data[i:j])
        term = data[j:j + 1]
        if term == b"V":                     # integer response
            return True, data[:j + 1]
        if term == b"W":                     # binary response of `value` bytes
            end = j + 1 + value
            if len(data) >= end:
                return True, data[:end]
            return False, None
        return False, None

    def read_scl_reply(self, param, timeout=8000):
        """Read DOT4 packets until a complete SCL reply has arrived."""
        data = bytearray()
        deadline = time.time() + timeout / 1000.0
        while time.time() < deadline:
            p = self.read_data(max(200, int((deadline - time.time()) * 1000)))
            if p is None:
                continue
            data += p[5]
            complete, reply = self._scl_complete(bytes(data), param)
            if complete:
                return reply
        raise TimeoutError(f"incomplete reply to *s{param}E: {bytes(data)!r}")


class Scanner:
    def __init__(self):
        self.dev = None
        self.d = None

    def open(self):
        dev = usb.core.find(idVendor=VID, idProduct=PID)
        if dev is None:
            raise SystemExit("scanner not found on USB")
        try:
            dev.reset()
        except Exception:
            pass
        time.sleep(2)
        self.dev = usb.core.find(idVendor=VID, idProduct=PID)
        self.dev.set_configuration()
        usb.util.claim_interface(self.dev, 2)
        self.d = Dot4(self.dev, verbose=False)
        if not self.d.init():
            raise SystemExit("DOT4 init failed")
        if not self.d.get_socket(b"HP-SCAN"):
            raise SystemExit("cannot get HP-SCAN socket")
        if not self.d.open_channel():
            raise SystemExit("cannot open HP-SCAN channel")
        # drain initial credit
        try:
            while True:
                p = self.d.packet(500)
                self.d.process_reverse(p)
        except TimeoutError:
            pass

    def close(self):
        try:
            if self.dev is not None:
                usb.util.release_interface(self.dev, 2)
                usb.util.dispose_resources(self.dev)
        except Exception:
            pass

    def cmd(self, text, expect_reply=False, timeout=8000):
        self.d.send_data(b"\x1b" + text.encode("ascii"))
        if expect_reply:
            m = re.match(r"\*s(\d+)", text)
            if not m:
                raise ValueError(f"not an inquiry: {text}")
            return self.d.read_scl_reply(int(m.group(1)), timeout)
        return None

    def scan(self):
        d = self.d
        print("reset", flush=True)
        self.cmd("E")
        time.sleep(1)
        print("lock", flush=True)
        self.cmd("*f1H")
        self.cmd("*f0I")
        r = self.cmd("*s505E", True)
        print("session:", r, flush=True)

        for c in ("*m0S", "*oE", "*a2C"):
            self.cmd(c)
        r = self.cmd("*s259E", True)
        print("s259:", r, flush=True)
        for c in ("*m0Q", "*u0E", "*a5T", "*a24G", "*a0I", "*a0M",
                  "*a300R", "*a300S", "*f0X", "*f0Y", "*f2480P", "*f3507Q"):
            self.cmd(c)
        r = self.cmd("*s1025E", True)
        print("bytes/line:", r, flush=True)
        r = self.cmd("*s1026E", True)
        print("lines:", r, flush=True)
        self.cmd("*oE")
        print("start scan", flush=True)
        self.cmd("*f0S")

        # read JPEG stream
        data = bytearray()
        start = time.time()
        last = time.time()
        while True:
            if time.time() - start > 180:
                print("scan timeout", flush=True)
                break
            p = d.read_data(5000)
            if p is None:
                if data and time.time() - last > 8:
                    break
                if not data and time.time() - start > 30:
                    break
                continue
            last = time.time()
            payload = p[5]
            data += payload
            if len(data) % (64 * 1024) < len(payload):
                print(f"  {len(data)} bytes", flush=True)
            soi = data.find(b"\xff\xd8")
            if soi >= 0:
                eoi = data.find(b"\xff\xd9", soi + 2)
                if eoi >= 0:
                    data = data[soi:eoi + 2]
                    break
        print(f"received {len(data)} bytes", flush=True)

        try:
            self.cmd("E")
            self.cmd("*f0H")
        except Exception as e:
            print("cleanup:", e, flush=True)
        return bytes(data)


def main():
    out = os.path.join(HERE, "scan.jpg")
    s = Scanner()
    s.open()
    try:
        data = s.scan()
    finally:
        s.close()
    if not data.startswith(b"\xff\xd8"):
        print("not a JPEG, first bytes:", data[:32].hex(), flush=True)
    with open(out, "wb") as f:
        f.write(data)
    print("saved", out, len(data), flush=True)


if __name__ == "__main__":
    main()
