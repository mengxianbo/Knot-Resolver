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
        for expected_ip, referral_zone, ns_name, glue_ip in [
            ("198.41.0.4", b"org", b"ns1.org", "192.0.2.2"),
            ("192.0.2.2", b"iana.org", b"ns.iana.org", "192.0.2.3"),
        ]:
            packet, peer = udp.recvfrom(4096)
            assert packet[:4] == b"\\x00\\x00\\x00\\x01"
            target = ".".join(str(x) for x in packet[4:8])
            assert target == expected_ip, (target, expected_ip)
            query = packet[10:]
            qd_end = 12
            while query[qd_end] != 0:
                qd_end += query[qd_end] + 1
            qd_end += 5
            question = query[12:qd_end]
            def rr_name(name):
                return b"".join(bytes([len(label)]) + label for label in name.split(b".")) + b"\\x00"
            ns_wire = rr_name(ns_name)
            ns_rr = rr_name(referral_zone) + struct.pack("!HHIH", 2, 1, 3600, len(ns_wire)) + ns_wire
            glue_rr = rr_name(ns_name) + struct.pack("!HHIH", 1, 1, 3600, 4) + bytes(int(x) for x in glue_ip.split("."))
            header = query[:2] + b"\\x81\\x80" + query[4:6] + b"\\x00\\x00\\x00\\x01\\x00\\x01"
            dns = header + question + ns_rr + glue_rr
            udp.sendto(b"\\x00\\x00\\x00\\x01\\xc6\\x29\\x00\\x04\\x00\\x35" + dns, peer)

        packet, peer = udp.recvfrom(4096)
        target = ".".join(str(x) for x in packet[4:8])
        assert target == "192.0.2.3", target
        query = packet[10:]
        qd_end = 12
        while query[qd_end] != 0:
            qd_end += query[qd_end] + 1
        qd_end += 5
        question = query[12:qd_end]
        header = query[:2] + b"\\x81\\x80" + query[4:6] + b"\\x00\\x01\\x00\\x00\\x00\\x00"
        answer = b"\\xc0\\x0c\\x00\\x01\\x00\\x01\\x00\\x00\\x00\\x3c\\x00\\x04\\xc0\\x00\\x02\\x01"
        dns = header + question + answer
        udp.sendto(b"\\x00\\x00\\x00\\x01\\xc6\\x29\\x00\\x04\\x00\\x35" + dns, peer)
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
