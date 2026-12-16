#!/usr/bin/env python3
"""Local test client for hbbr: open two relay requests with the same uuid and
check whether bytes flow between them.

Speaks the real wire format: hbb_common BytesCodec framing on the TCP port,
WebSocket binary messages on the WebSocket port (TCP port + 2), and the
protobuf RendezvousMessage{request_relay: RequestRelay{uuid, licence_key}}.

Side spec: "tcp@<src_ip>" or "ws@<src_ip>" or "ws@<src_ip>+xrealip=<ip>".
Exit code 0 when the observed result matches --expect.
"""

import argparse
import base64
import os
import socket
import struct
import sys
import time
import uuid as uuidlib


def varint(n):
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def pb_bytes(field, data):
    return varint((field << 3) | 2) + varint(len(data)) + data


def request_relay(uuid, key):
    # RequestRelay: uuid = 2, licence_key = 6; RendezvousMessage.request_relay = 18
    inner = pb_bytes(2, uuid.encode()) + pb_bytes(6, key.encode())
    return pb_bytes(18, inner)


def frame(data):
    # hbb_common::bytes_codec::BytesCodec::encode
    n = len(data)
    if n <= 0x3F:
        head = struct.pack("<B", n << 2)
    elif n <= 0x3FFF:
        head = struct.pack("<H", (n << 2) | 1)
    elif n <= 0x3FFFFF:
        h = (n << 2) | 2
        head = struct.pack("<HB", h & 0xFFFF, h >> 16)
    else:
        head = struct.pack("<I", (n << 2) | 3)
    return head + data


def recv_exact(sock, n):
    buf = b""
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise EOFError("closed")
        buf += chunk
    return buf


class TcpSide:
    def __init__(self, src, port):
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.sock.bind((src, 0))
        self.sock.settimeout(5)
        self.sock.connect(("127.0.0.1", port))
        self.raw = False

    def send_msg(self, data):
        # The relay request is always framed; payload is framed until raw mode
        self.sock.sendall(data if self.raw else frame(data))

    def recv_msg(self, n):
        if self.raw:
            return recv_exact(self.sock, n)
        first = recv_exact(self.sock, 1)
        head_len = (first[0] & 0x3) + 1
        head = first + recv_exact(self.sock, head_len - 1)
        size = int.from_bytes(head, "little") >> 2
        return recv_exact(self.sock, size)

    def close(self):
        self.sock.close()


class WsSide:
    def __init__(self, src, port, xrealip=None):
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.sock.bind((src, 0))
        self.sock.settimeout(5)
        self.sock.connect(("127.0.0.1", port + 2))
        key = base64.b64encode(os.urandom(16)).decode()
        req = (
            "GET / HTTP/1.1\r\n"
            f"Host: 127.0.0.1:{port + 2}\r\n"
            "Upgrade: websocket\r\nConnection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n"
        )
        if xrealip:
            req += f"X-Real-IP: {xrealip}\r\n"
        self.sock.sendall((req + "\r\n").encode())
        resp = b""
        while b"\r\n\r\n" not in resp:
            chunk = self.sock.recv(1024)
            if not chunk:
                raise EOFError("closed during handshake")
            resp += chunk
        if not resp.startswith(b"HTTP/1.1 101"):
            raise RuntimeError(f"bad handshake: {resp[:80]!r}")

    def send_msg(self, data):
        mask = os.urandom(4)
        n = len(data)
        if n < 126:
            head = struct.pack("!BB", 0x82, 0x80 | n)
        elif n < 65536:
            head = struct.pack("!BBH", 0x82, 0x80 | 126, n)
        else:
            head = struct.pack("!BBQ", 0x82, 0x80 | 127, n)
        body = bytes(b ^ mask[i % 4] for i, b in enumerate(data))
        self.sock.sendall(head + mask + body)

    def recv_msg(self, n):
        while True:
            b0, b1 = recv_exact(self.sock, 2)
            size = b1 & 0x7F
            if size == 126:
                size = struct.unpack("!H", recv_exact(self.sock, 2))[0]
            elif size == 127:
                size = struct.unpack("!Q", recv_exact(self.sock, 8))[0]
            if b1 & 0x80:
                recv_exact(self.sock, 4)
            payload = recv_exact(self.sock, size)
            opcode = b0 & 0x0F
            if opcode == 0x8:
                raise EOFError("close frame")
            if opcode == 0x2:
                return payload

    def close(self):
        self.sock.close()


def make_side(spec, port):
    kind, rest = spec.split("@", 1)
    xrealip = None
    if "+xrealip=" in rest:
        rest, xrealip = rest.split("+xrealip=", 1)
    if kind == "tcp":
        return TcpSide(rest, port)
    if kind == "ws":
        return WsSide(rest, port, xrealip)
    raise ValueError(spec)


def is_closed(side, wait):
    side.sock.settimeout(wait)
    try:
        data = side.sock.recv(4096)
        return data == b"", data
    except (ConnectionResetError, BrokenPipeError):
        return True, b""
    except socket.timeout:
        return False, b""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, required=True)
    ap.add_argument("--key", default="testkey")
    ap.add_argument("--a", required=True)
    ap.add_argument("--b", required=True)
    ap.add_argument("--expect", choices=["pair", "refuse"], required=True)
    args = ap.parse_args()

    uuid = str(uuidlib.uuid4())
    print(f"uuid={uuid} a={args.a} b={args.b} expect={args.expect}")
    a = make_side(args.a, args.port)
    a.send_msg(request_relay(uuid, args.key))
    time.sleep(0.5)
    b = make_side(args.b, args.port)
    b.send_msg(request_relay(uuid, args.key))
    time.sleep(0.5)
    if isinstance(a, TcpSide) and isinstance(b, TcpSide):
        # hbbr switches both FramedStreams to raw when neither side is ws
        a.raw = b.raw = True

    ok = True
    if args.expect == "pair":
        for src, dst, name in ((a, b, "a->b"), (b, a, "b->a")):
            payload = os.urandom(1000)
            src.send_msg(payload)
            try:
                got = dst.recv_msg(len(payload))
            except Exception as e:  # noqa: BLE001
                print(f"{name}: FAIL, no data ({e!r})")
                ok = False
                continue
            same = got == payload
            print(f"{name}: {len(got)} bytes received, identical={same}")
            ok = ok and same
    else:
        # Try to push bytes both ways; none of them may arrive on the other side
        for side in (a, b):
            try:
                side.send_msg(os.urandom(1000))
            except OSError:
                pass
        for side, name in ((a, "a"), (b, "b")):
            closed, data = is_closed(side, 3)
            print(f"{name}: closed={closed} unexpected_bytes={len(data)}")
            ok = ok and closed and not data
    a.close()
    b.close()
    print("RESULT:", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
