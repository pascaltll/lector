"""WebDAV mínimo para probar la sincronización. uso: servidor.py PUERTO CARPETA [FALLA_EN_PUT_N]"""
import os, sys, hashlib, urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
PORT, ROOT = int(sys.argv[1]), sys.argv[2]
FAIL = int(sys.argv[3]) if len(sys.argv) > 3 else 0
NOETAG = os.environ.get("SIN_ETAG") == "1"  # simula un WebDAV sin ETag ni If-Match
stats = {"PUT": 0, "GET": 0, "PROPFIND": 0, "MKCOL": 0}
class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def path_(self): return os.path.join(ROOT, urllib.parse.unquote(self.path.split("?")[0]).lstrip("/"))
    def send(self, code, body=b"", ctype="text/plain", etag=None):
        self.send_response(code); self.send_header("Content-Length", str(len(body))); self.send_header("Content-Type", ctype)
        if etag and not NOETAG: self.send_header("ETag", etag)
        self.end_headers(); self.wfile.write(body)
    def do_MKCOL(self):
        stats["MKCOL"] += 1; p = self.path_()
        if os.path.exists(p): return self.send(405)
        os.makedirs(p); self.send(201)
    def do_PUT(self):
        stats["PUT"] += 1
        n = int(self.headers.get("Content-Length", 0)); data = self.rfile.read(n)
        if FAIL and stats["PUT"] == FAIL: return self.send(500)
        p = self.path_()
        want = self.headers.get("If-Match")
        if want and not NOETAG:
            have = '"' + hashlib.md5(open(p, "rb").read()).hexdigest() + '"' if os.path.isfile(p) else None
            if want != have: return self.send(412)
        os.makedirs(os.path.dirname(p), exist_ok=True); open(p, "wb").write(data); self.send(201)
    def do_GET(self):
        stats["GET"] += 1; p = self.path_()
        if not os.path.isfile(p): return self.send(404)
        data = open(p, "rb").read()
        self.send(200, data, "application/octet-stream", '"' + hashlib.md5(data).hexdigest() + '"')
    def do_PROPFIND(self):
        stats["PROPFIND"] += 1
        n = int(self.headers.get("Content-Length", 0)); self.rfile.read(n)
        p = self.path_()
        if not os.path.isdir(p): return self.send(404)
        base = urllib.parse.quote(urllib.parse.unquote(self.path.split("?")[0]))
        out = ['<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">']
        out.append(f'<d:response><d:href>{base}</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>')
        for name in sorted(os.listdir(p)):
            fp = os.path.join(p, name); href = base.rstrip("/") + "/" + urllib.parse.quote(name)
            if os.path.isdir(fp): out.append(f'<d:response><d:href>{href}/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>')
            else: out.append(f'<d:response><d:href>{href}</d:href><d:propstat><d:prop><d:resourcetype/><d:getcontentlength>{os.path.getsize(fp)}</d:getcontentlength></d:prop></d:propstat></d:response>')
        out.append("</d:multistatus>"); self.send(207, "".join(out).encode(), "application/xml")
ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
