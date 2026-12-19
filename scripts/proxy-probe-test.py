import socket
import subprocess


def check(kind, expected, exchanges):
    with socket.socket() as server:
        server.bind(("127.0.0.1", 0))
        server.listen()
        server.settimeout(8)
        port = str(server.getsockname()[1])
        with subprocess.Popen(["build/proxy-test", kind, port, expected]) as process:
            conn, _ = server.accept()
            with conn, conn.makefile("rb") as stream:
                conn.settimeout(5)
                for request, response in exchanges:
                    assert stream.read(len(request)) == request
                    conn.sendall(response)
            assert process.wait(timeout=18) == 0


connect = (b"CONNECT animelib.org:443 HTTP/1.1\r\nHost: animelib.org:443\r\n"
           b"Proxy-Authorization: Basic dTpw\r\n\r\n")
check("http", "animelib.org:443", [(connect, b"HTTP/1.1 200 OK\r\n\r\n")])
check("http", "авторизацию", [(connect, b"HTTP/1.1 407 Unauthorized\r\n\r\n")])
check("http", "Некорректный", [(connect, b"HTTP/1.1 invalid\r\n\r\n")])
hello = (b"\x05\x01\x02", b"\x05\x02")
auth = b"\x01\x01u\x01p"
check("socks5", "логин или пароль", [hello, (auth, b"\x01\x01")])
tunnel = b"\x05\x01\x00\x03\x0canimelib.org\x01\xbb"
for size, expected in [(10, "animelib.org:443"), (4, "закрыл")]:
    reply = b"\x05\x00\x00\x01" + bytes(6)
    check("socks5", expected, [hello, (auth, b"\x01\x00"), (tunnel, reply[:size])])
for address in (b"\x04" + bytes(16), b"\x03\x03abc"):
    reply = b"\x05\x00\x00" + address + bytes(2)
    check("socks5", "animelib.org:443", [hello, (auth, b"\x01\x00"), (tunnel, reply)])
