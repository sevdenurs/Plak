"""th-ch/youtube-music API Server eklentisini taklit eden küçük sunucu (sadece test için, 127.0.0.1)."""
import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TOKEN = "eyJhbGciOiJIUzI1NiJ9.eyJpZCI6InBsYWsifQ.c2lnbmF0dXJl"
STATE = {"mode": "song", "log": []}
SONG = {
    "title": "Test Şarkı", "artist": "Test Sanatçı", "views": 1, "album": "Test Albüm",
    "imageSrc": "https://lh3.googleusercontent.com/abc", "isPaused": False,
    "songDuration": 215, "elapsedSeconds": 42, "videoId": "vid123", "mediaType": "AUDIO",
}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def _send(self, code, body=None):
        data = json.dumps(body).encode() if body is not None else b""
        self.send_response(code)
        if body is not None:
            self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def _record(self):
        STATE["log"].append({"method": self.command, "path": self.path,
                             "auth": self.headers.get("Authorization"),
                             "headers": list(self.headers.keys())})

    def _authorized(self):
        return self.headers.get("Authorization") == f"Bearer {TOKEN}"

    def do_GET(self):
        if self.path == "/_log":
            return self._send(200, STATE["log"])
        self._record()
        if self.path == "/api/v1/song":
            if not self._authorized():
                return self._send(401)
            return self._send(204) if STATE["mode"] == "none" else self._send(200, SONG)
        self._send(404)

    def do_POST(self):
        if self.path.startswith("/_mode/"):
            STATE["mode"] = self.path.rsplit("/", 1)[1]
            return self._send(200, {"ok": True})
        self._record()
        if self.path == "/auth/plak":
            return self._send(200, {"accessToken": TOKEN})
        if self.path.startswith("/api/v1/"):
            return self._send(204) if self._authorized() else self._send(401)
        self._send(404)


if __name__ == "__main__":
    port = int(sys.argv[1])
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
