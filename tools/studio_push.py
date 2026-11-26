"""Überträgt Luau-Dateien über das lokale Roblox-Studio-MCP (stdio) in Studio.

Nutzung:
  python tools/studio_push.py dist/chunks/*.luau        # führt jede Datei nacheinander im Edit-DataModel aus
  python tools/studio_push.py --code "return 1+1"
Optionen: --studio <id> (Standard: einziges verbundenes Studio), --datamodel Edit|Server|Client

Spricht JSON-RPC (MCP) mit %LOCALAPPDATA%\\Roblox\\mcp.bat – demselben Server, den Claude/Codex nutzen.
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import threading
import queue
from pathlib import Path


class McpClient:
    def __init__(self) -> None:
        # StudioMCP.exe direkt starten: über cmd.exe/mcp.bat kommen die stdio-Antworten nicht zuverlässig an.
        versions = Path(os.environ["LOCALAPPDATA"]) / "Roblox" / "Versions"
        candidates = sorted(versions.glob("*/StudioMCP.exe"), key=lambda p: p.stat().st_mtime, reverse=True)
        if not candidates:
            raise SystemExit(f"StudioMCP.exe nicht gefunden unter {versions}")
        self.proc = subprocess.Popen(
            [str(candidates[0])],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        )
        self._id = 0
        self._lines: queue.Queue[bytes] = queue.Queue()
        threading.Thread(target=self._reader, daemon=True).start()
        self.request("initialize", {
            "protocolVersion": "2025-06-18", "capabilities": {},
            "clientInfo": {"name": "headcraft-studio-push", "version": "1.0"},
        })
        self.notify("notifications/initialized")

    def _reader(self) -> None:
        assert self.proc.stdout
        for line in self.proc.stdout:
            self._lines.put(line)

    def _send(self, msg: dict) -> None:
        assert self.proc.stdin
        self.proc.stdin.write((json.dumps(msg) + "\n").encode("utf-8"))
        self.proc.stdin.flush()

    def notify(self, method: str, params: dict | None = None) -> None:
        self._send({"jsonrpc": "2.0", "method": method, **({"params": params} if params else {})})

    def request(self, method: str, params: dict, timeout: float = 300) -> dict:
        self._id += 1
        my_id = self._id
        self._send({"jsonrpc": "2.0", "id": my_id, "method": method, "params": params})
        while True:
            line = self._lines.get(timeout=timeout)
            try:
                msg = json.loads(line)
            except json.JSONDecodeError:
                continue
            if msg.get("id") == my_id:
                if "error" in msg:
                    raise RuntimeError(f"MCP-Fehler: {msg['error']}")
                return msg["result"]

    def call(self, tool: str, args: dict) -> str:
        result = self.request("tools/call", {"name": tool, "arguments": args})
        text = "\n".join(c.get("text", "") for c in result.get("content", []) if c.get("type") == "text")
        if result.get("isError"):
            raise RuntimeError(text)
        return text

    def close(self) -> None:
        self.proc.kill()


def main() -> int:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # Windows-Konsole: Umlaute/Pfeile im Bericht
    ap = argparse.ArgumentParser()
    ap.add_argument("files", nargs="*")
    ap.add_argument("--code")
    ap.add_argument("--studio")
    ap.add_argument("--datamodel", default="Edit")
    ap.add_argument("--tool", help="beliebiges MCP-Tool aufrufen, z. B. start_stop_play")
    ap.add_argument("--args", default="{}", help="JSON-Argumente für --tool (studio_id wird ergänzt)")
    args = ap.parse_args()

    client = McpClient()
    try:
        studio = args.studio
        if not studio:
            studios = json.loads(client.call("list_roblox_studios", {}))["studios"]
            if len(studios) != 1:
                print("Mehrere/keine Studios verbunden – bitte --studio angeben:", file=sys.stderr)
                for s in studios:
                    print(f"  {s['id']}  {s['name']}", file=sys.stderr)
                return 2
            studio = studios[0]["id"]
        if args.tool:
            tool_args = json.loads(args.args)
            tool_args.setdefault("studio_id", studio)
            print(client.call(args.tool, tool_args), flush=True)
            return 0
        sources = [("--code", args.code)] if args.code else [(f, Path(f).read_text(encoding="utf-8")) for f in args.files]
        for name, code in sources:
            out = client.call("execute_luau", {"code": code, "datamodel_type": args.datamodel, "studio_id": studio})
            print(f"== {name}\n{out}", flush=True)
            if "error" in out.lower() and "abgebrochen" in out.lower():
                return 1
        return 0
    finally:
        client.close()


if __name__ == "__main__":
    sys.exit(main())
