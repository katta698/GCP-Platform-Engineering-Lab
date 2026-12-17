"""Run on a lab VM with python3 - <stage> <side> via IAP."""
import ipaddress
import secrets
import socket
import struct
import sys
import time

SERVER = "10.217.1.10"
RESOLVER = "169.254.169.254"


def read_name(data, pos):
    while data[pos]:
        if data[pos] & 192 == 192:
            return pos + 2
        pos += 1 + data[pos]
    return pos + 1


def query(host, resolver=RESOLVER):
    ident = secrets.token_bytes(2)
    qname = b"".join(bytes([len(part)]) + part.encode() for part in host.split("."))
    request = ident + struct.pack("!5H", 256, 1, 0, 0, 0) + qname + b"\0\0\1\0\1"
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.settimeout(12)
        sock.connect((resolver, 53))
        sock.send(request)
        packet = sock.recv(4096)
    if packet[:2] != ident or not packet[2] & 128 or packet[2] & 2:
        raise ValueError("Invalid or truncated reply")
    code = packet[3] & 15
    pos = read_name(packet, 12) + 4
    addresses = []
    for _ in range(int.from_bytes(packet[6:8], "big")):
        pos = read_name(packet, pos)
        kind, _, _, size = struct.unpack_from("!HHIH", packet, pos)
        pos += 10
        if kind == 1:
            addresses.append(socket.inet_ntoa(packet[pos:pos+size]))
        pos += size
    return {0: "NOERROR", 2: "SERVFAIL", 3: "NXDOMAIN"}.get(code, str(code)), addresses


def measure(host, expected, resolver=RESOLVER):
    status, addresses = query(host, resolver)
    print(time.strftime("%H:%M:%S UTC", time.gmtime()), resolver, host, status, *addresses, flush=True)
    if expected == "public":
        return status == "NOERROR" and bool(addresses) and all(ipaddress.ip_address(ip).is_global for ip in addresses)
    if expected == "private":
        return status == "NOERROR" and addresses == [SERVER]
    return status == expected and not addresses


if __name__ == "__main__":
    stage, side = int(sys.argv[1]), sys.argv[2]
    if stage not in range(1, 8) or side not in ("producer", "consumer"):
        sys.exit("Invalid stage or side")
    print("stage", stage, side)
    private = stage >= (2 if side == "producer" else 4)
    expected = "private" if private else "public"
    results = [measure("example.com", expected),
               measure("www.example.com", "NXDOMAIN" if private and stage == 2 else expected)]
    if stage == 4:
        # Test the same listening socket from both locations, independent of DNS.
        with socket.socket() as client:
            client.settimeout(4)
            rc = client.connect_ex((SERVER, 53))
            print("TCP", SERVER, 53, "connected" if rc == 0 else "failed", rc)
            results.append((rc == 0) == (side == "producer"))
    if stage >= 5 and side == "producer":
        name = {5: "before", 6: "blocked", 7: "after"}[stage] + ".corp.test"
        results.append(measure(name, "private", SERVER))
        results.append(measure(name, "SERVFAIL" if stage == 6 else "private"))
    sys.exit(0 if all(results) else 1)
