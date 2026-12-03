#!/usr/bin/env python3
"""app/server.py — tiny demo service behind the deploy/rollback drill.

Serves from the version directory the node's `current` symlink points at:
  - GET /       -> 200 + {"service","version"}
  - GET /readyz -> version.json healthy: 200 {"status":"ok"} else 500
  - GET /sha    -> 200 {"sha256"} of version.json (smoke/debug aid)

Fictional demo data only; no external calls; stdlib only.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

BASE = Path(os.environ.get("VERSION_DIR", Path(__file__).resolve().parent / "current")).resolve()
VERSION_FILE = BASE / "version.json"


def load_version() -> dict:
    try:
        return json.loads(VERSION_FILE.read_text(encoding="utf-8"))
    except Exception:
        return {"tag": "unknown", "healthy": False}


class Handler(BaseHTTPRequestHandler):
    server_version = "RollbackDrill/1.0"

    def _json(self, code: int, payload: dict) -> None:
        body = json.dumps(payload).encode("utf-8")
        self.send_response(code)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self) -> None:  # noqa: N802 (stdlib naming)
        info = load_version()
        if self.path == "/readyz":
            if info.get("healthy"):
                self._json(200, {"status": "ok", "version": info.get("tag")})
            else:
                self._json(500, {"status": "broken", "version": info.get("tag")})
        elif self.path == "/":
            self._json(200, {"service": "member-space-demo", "version": info.get("tag")})
        elif self.path == "/sha":
            try:
                digest = hashlib.sha256(VERSION_FILE.read_bytes()).hexdigest()
            except Exception:
                digest = "unavailable"
            self._json(200, {"sha256": digest})
        else:
            self._json(404, {"error": "not found"})

    def log_message(self, fmt: str, *args) -> None:
        sys.stderr.write("server %s - %s\n" % (self.address_string(), fmt % args))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, required=True)
    args = ap.parse_args()
    httpd = HTTPServer(("127.0.0.1", args.port), Handler)
    sys.stderr.write(f"listening on 127.0.0.1:{args.port} serving {BASE}\n")
    httpd.serve_forever()


if __name__ == "__main__":
    main()
