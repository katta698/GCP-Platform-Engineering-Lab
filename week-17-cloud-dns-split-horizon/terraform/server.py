#!/usr/bin/python3
"""Minimal lab responder. No recursion, arbitrary names or external packages."""
import socketserver
import struct
import threading

IP = "10.217.1.10"
NAMES = {bytes([len(label)]) + label + b"\x04corp\x04test\x00"
         for label in (b"before", b"blocked", b"after")}


def answer(packet):
    if len(packet) < 17 or packet[4:6] != b"\x00\x01" or packet[2] & 0xf8:
        return b""
    end = packet.find(b"\x00", 12)
    if end < 0 or len(packet) < end + 5:
        return b""
    name = packet[12:end+1].lower()
    if name not in NAMES:
        return b""
    is_a = packet[end+1:end+5] == b"\x00\x01\x00\x01"
    header = packet[:2] + struct.pack("!5H", 0x8400 | ((packet[2] & 1) << 8), 1, int(is_a), 0, 0)
    record = struct.pack("!HHHIH4B", 0xc00c, 1, 1, 5, 4, 10, 217, 1, 10)
    return header + packet[12:end+5] + (record if is_a else b"")


class UDP(socketserver.BaseRequestHandler):
    def handle(self):
        data, sock = self.request
        result = answer(data)
        if result:
            sock.sendto(result, self.client_address)


class TCP(socketserver.StreamRequestHandler):
    def handle(self):
        self.request.settimeout(4)
        prefix = self.rfile.read(2)
        if len(prefix) == 2:
            result = answer(self.rfile.read(int.from_bytes(prefix, "big")))
            if result:
                self.wfile.write(len(result).to_bytes(2, "big") + result)


if __name__ == "__main__":
    # Run under systemd so the guest agent can finish the startup script.
    import os
    import sys
    if "--serve" not in sys.argv:
        import shutil
        path = "/run/wk17-dns.py"
        shutil.copyfile(__file__, path)
        os.execlp("systemd-run", "systemd-run", "--unit=wk17-dns",
                   "--property=Restart=on-failure", sys.executable, path, "--serve")
    with socketserver.ThreadingUDPServer((IP, 53), UDP) as udp, socketserver.ThreadingTCPServer((IP, 53), TCP) as tcp:
        threading.Thread(target=tcp.serve_forever, daemon=True).start()
        udp.serve_forever()
