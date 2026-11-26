"""Lokaler Entwicklungs-Server: liefert dist/bundle.json an Roblox Studio (nur 127.0.0.1).

Start:  python tools/dev_server.py [port]
Danach in Studio dist/dev_sync.luau in der Befehlsleiste ausführen.
"""
from __future__ import annotations

import http.server
import sys
from pathlib import Path

DIST = Path(__file__).resolve().parent.parent / "dist"
ALLOWED = {"/bundle.json", "/manifest.json"}


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self) -> None:  # noqa: N802 (Name von BaseHTTPRequestHandler vorgegeben)
        path = self.path.split("?", 1)[0]
        if path not in ALLOWED:
            self.send_error(404)
            return
        data = (DIST / path.lstrip("/")).read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, fmt: str, *args) -> None:
        sys.stdout.write("dev_server: " + (fmt % args) + "\n")
        sys.stdout.flush()


def main() -> None:
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 34873
    server = http.server.ThreadingHTTPServer(("127.0.0.1", port), Handler)
    print(f"dev_server: http://127.0.0.1:{port}/bundle.json", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
