#!/usr/bin/env python3
import socket
import struct
import subprocess
import threading
import time

def read_exact(conn, size):
    data = b""
    while len(data) < size:
        chunk = conn.recv(size - len(data))
        if not chunk:
            raise RuntimeError("unexpected EOF")
        data += chunk
    return data

udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
udp.bind(("127.0.0.1", 0))
udp_port = udp.getsockname()[1]
tcp = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
tcp.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
tcp.bind(("127.0.0.1", 0))
tcp.listen(1)
tcp_port = tcp.getsockname()[1]
errors = []

def udp_relay():
    try:
        packet, peer = udp.recvfrom(4096)
        assert packet[:4] == b"\x00\x00\x00\x01"
        assert packet[4:10] == b"\xc6\x29\x00\x04\x00\x35"
        query = packet[10:]
        # Echo question and return one A record (192.0.2.1).
        qd_end = 12
        while query[qd_end] != 0:
            qd_end += query[qd_end] + 1
        qd_end += 5
        question = query[12:qd_end]
        header = query[:2] + b"\x81\x80" + query[4:6] + b"\x00\x01\x00\x00\x00\x00"
        answer = b"\xc0\x0c\x00\x01\x00\x01\x00\x00\x00\x3c\x00\x04\xc0\x00\x02\x01"
        dns = header + question + answer
        udp.sendto(b"\x00\x00\x00\x01\xc6\x29\x00\x04\x00\x35" + dns, peer)
    except Exception as exc:
        errors.append(exc)

def socks_server():
    try:
        conn, _ = tcp.accept()
        with conn:
            version, nmethods = read_exact(conn, 2)
            methods = read_exact(conn, nmethods)
            assert version == 5 and b"\x00" in methods
            conn.sendall(b"\x05\x00")
            req = read_exact(conn, 10)
            assert req == b"\x05\x03\x00\x01\x00\x00\x00\x00\x00\x00"
            conn.sendall(b"\x05\x00\x00\x01\x7f\x00\x00\x01" + struct.pack("!H", udp_port))
            time.sleep(1)
    except Exception as exc:
        errors.append(exc)

threading.Thread(target=udp_relay, daemon=True).start()
threading.Thread(target=socks_server, daemon=True).start()
run = subprocess.run(
    ["lua5.1", "package/luci-app-knot-resolver/root/usr/libexec/knot-resolver/socks5-udp-probe",
     "127.0.0.1", str(tcp_port), "www.iana.org", "3"],
    text=True, capture_output=True, timeout=8
)
tcp.close()
udp.close()
assert run.returncode == 0, (run.stdout, run.stderr)
assert "udp_associate=true root_dns_udp=true recursive_dns=not_proven" in run.stdout, run.stdout
assert not errors, errors
print("SOCKS5 UDP ASSOCIATE probe test: PASS")
