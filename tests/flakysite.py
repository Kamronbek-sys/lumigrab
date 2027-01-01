"""A site whose first answer for a big file breaks off in the middle, for tests/SetupTest.swift. Usage: flakysite.py <port> <folder>"""
import http.server, os, sys
folder, broken = sys.argv[2], set()

class Site(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def do_GET(self):
        name = os.path.basename(self.path)
        path = os.path.join(folder, name)
        if not os.path.isfile(path):
            self.send_response(404); self.send_header("Content-Length", "0"); self.end_headers(); return
        data, start = open(path, "rb").read(), 0
        if (r := self.headers.get("Range", "")).startswith("bytes="): start = int(r[6:].split("-")[0])
        print(name, start, flush=True)
        self.send_response(206 if start else 200)
        if start: self.send_header("Content-Range", f"bytes {start}-{len(data) - 1}/{len(data)}")
        for k, v in {"Content-Length": len(data) - start, "Accept-Ranges": "bytes", "ETag": f'"{len(data)}"', "Content-Type": "application/zip"}.items(): self.send_header(k, str(v))
        self.end_headers()
        if name.startswith("engine") and name not in broken:
            broken.add(name); self.wfile.write(data[:len(data) // 2]); self.wfile.flush(); self.connection.close(); return
        self.wfile.write(data[start:])

http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Site).serve_forever()
