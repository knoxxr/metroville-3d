#!/usr/bin/env python3
"""Metroville 3D MCP stdio bridge.

Some MCP clients (e.g. Claude Desktop) start MCP servers as a command and talk JSON-RPC over
stdin/stdout. The game itself serves MCP over HTTP on this computer (Streamable HTTP,
default http://127.0.0.1:8770/mcp). This bridge forwards between the two.

Usage (start the game first and enable "MCP 서버 켜기" in the AI window settings):
    python metroville_mcp_bridge.py [--url http://127.0.0.1:8770/mcp] [--token TOKEN]

Claude Desktop (claude_desktop_config.json):
    {"mcpServers": {"metroville": {"command": "python",
        "args": ["C:\\\\Program Files\\\\Metroville3D\\\\metroville_mcp_bridge.py"]}}}

Only the Python standard library is used (Python 3.8+).
"""
import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.request

DEFAULT_URL = "http://127.0.0.1:8770/mcp"


def log(*args):
    print("[metroville-mcp]", *args, file=sys.stderr, flush=True)


class Bridge:
    def __init__(self, url, token):
        self.url = url
        self.token = token
        self.session = None
        self.protocol = None
        # the game listens on this computer: never route through a system HTTP proxy
        self.opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))

    def post(self, payload):
        """POST one JSON-RPC message (or batch). Returns the decoded reply or None (202)."""
        data = json.dumps(payload).encode("utf-8")
        req = urllib.request.Request(self.url, data=data, method="POST")
        req.add_header("Content-Type", "application/json")
        req.add_header("Accept", "application/json, text/event-stream")
        if self.session:
            req.add_header("Mcp-Session-Id", self.session)
        if self.protocol:
            req.add_header("MCP-Protocol-Version", self.protocol)
        if self.token:
            req.add_header("Authorization", "Bearer " + self.token)
        with self.opener.open(req, timeout=120) as resp:
            sid = resp.headers.get("Mcp-Session-Id")
            if sid:
                self.session = sid
            body = resp.read().decode("utf-8")
            if resp.status == 202 or not body.strip():
                return None
            ctype = resp.headers.get("Content-Type", "")
            if ctype.startswith("text/event-stream"):
                # take the last data: line (the game answers with plain JSON, this is just defensive)
                lines = [l[5:].strip() for l in body.splitlines() if l.startswith("data:")]
                return json.loads(lines[-1]) if lines else None
            return json.loads(body)

    def error_for(self, msg, text):
        if isinstance(msg, dict) and "id" in msg and "method" in msg:
            return {"jsonrpc": "2.0", "id": msg["id"], "error": {"code": -32000, "message": text}}
        return None

    def handle(self, msg):
        is_init = isinstance(msg, dict) and msg.get("method") == "initialize"
        deadline = time.time() + (20 if is_init else 3)
        while True:
            try:
                reply = self.post(msg)
                if is_init and isinstance(reply, dict):
                    self.protocol = (reply.get("result") or {}).get("protocolVersion")
                return reply
            except urllib.error.HTTPError as e:
                text = e.read().decode("utf-8", "replace")[:300]
                if e.code == 401:
                    return self.error_for(msg, "토큰이 맞지 않습니다 (--token 또는 METROVILLE_MCP_TOKEN 확인)")
                try:
                    return json.loads(text)
                except ValueError:
                    return self.error_for(msg, "게임 MCP 서버 오류 HTTP %d: %s" % (e.code, text))
            except (urllib.error.URLError, ConnectionError, OSError) as e:
                if time.time() < deadline:
                    time.sleep(1.0)
                    continue
                return self.error_for(msg, "Metroville 3D에 연결할 수 없습니다 (%s). 게임을 실행하고 AI 창 설정에서 "
                                           "'MCP 서버 켜기'를 적용했는지 확인하세요. 주소: %s" % (e, self.url))


def main():
    ap = argparse.ArgumentParser(description="Metroville 3D MCP stdio bridge")
    ap.add_argument("--url", default=os.environ.get("METROVILLE_MCP_URL", DEFAULT_URL))
    ap.add_argument("--token", default=os.environ.get("METROVILLE_MCP_TOKEN", ""))
    a = ap.parse_args()
    bridge = Bridge(a.url, a.token)
    log("forwarding stdio to", a.url)
    stdin = sys.stdin.buffer if hasattr(sys.stdin, "buffer") else sys.stdin
    for raw in stdin:
        line = raw.decode("utf-8", "replace").strip() if isinstance(raw, bytes) else raw.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except ValueError:
            out = {"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": "Parse error"}}
        else:
            out = bridge.handle(msg)
        if out is not None:
            sys.stdout.write(json.dumps(out, ensure_ascii=False) + "\n")
            sys.stdout.flush()


if __name__ == "__main__":
    main()
