"""Backend laboratorium. Tylko lokalne pliki mogą przełączyć sondę na 503."""

import json
import os
import signal
import socket
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from tempfile import gettempdir

REVISION = Path(__file__).with_name("REVISION")
FLAGS = Path(gettempdir())  # /tmp w kontenerze


class Handler(BaseHTTPRequestHandler):
    def reply(self, status, body, content_type="text/plain; charset=utf-8"):
        data = (body + "\n").encode()
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        path = self.path.partition("?")[0]
        if path == "/healthz":
            if (FLAGS / "fail-healthz").exists():
                return self.reply(503, "unhealthy")
            return self.reply(200, "ok")
        if path not in ("/readyz", "/version"):
            return self.reply(404, "not found")

        try:
            sha = REVISION.read_text(encoding="utf-8").strip()
        except (OSError, UnicodeError):
            sha = ""
        if not sha:
            return self.reply(503, "REVISION unavailable")
        if path == "/readyz":
            if (FLAGS / "fail-readyz").exists():
                return self.reply(503, "not ready")
            return self.reply(200, "ready")

        version = {"component": "backend", "git_sha": sha, "hostname": socket.gethostname()}
        if message := os.environ.get("MESSAGE"):
            version["message"] = message
        self.reply(200, json.dumps(version), "application/json")


def main(host="0.0.0.0", port=8080):
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))  # również jako PID 1
    (FLAGS / "fail-healthz").unlink(missing_ok=True)
    delay = float(os.environ.get("STARTUP_DELAY_SECONDS", "0"))
    print(f"Starting HTTP after {delay:g}s", flush=True)
    time.sleep(delay)  # przed bind(): w tym czasie startupProbe nie uzyska HTTP 200
    with ThreadingHTTPServer((host, port), Handler) as server:
        server.serve_forever()


if __name__ == "__main__":
    main()
