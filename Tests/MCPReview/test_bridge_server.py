"""Offline synthetic MCP contract checks; no clients, network or account configuration."""

import base64
import hashlib
import hmac
import json
from datetime import datetime
from pathlib import Path
import subprocess
import threading
import time
import sys
import tempfile
import unittest
import uuid


ROOT = Path(__file__).resolve().parents[2]
PLUGIN = ROOT / "plugins" / "tomatobar-assistant"
SERVER = PLUGIN / "server" / "bridge.py"


def rpc(request_id, method, params=None):
    result = {"jsonrpc": "2.0", "id": request_id, "method": method}
    if params is not None:
        result["params"] = params
    return result


class MCPAdapterTests(unittest.TestCase):
    def probe(self, provider, requests, directory=None):
        with tempfile.TemporaryDirectory() as workdir:
            payload = "".join(json.dumps(r) + "\n" for r in requests)
            argv = [sys.executable, str(SERVER), "--provider", provider]
            if provider == "chatgpt":
                isolated = Path(workdir) / "TomatoBar-ChatGPT-Focus"
                argv += ["--focus-directory", str(directory or isolated)]
            proc = subprocess.run(
                argv, input=payload, text=True, capture_output=True, cwd=workdir, timeout=14, check=True
            )
            self.assertEqual(proc.stderr, "")
            self.assertEqual(list(Path(workdir).iterdir()), [])
            return {item["id"]: item for item in map(json.loads, proc.stdout.splitlines())}

    def test_plugin_entry_paths(self):
        plugin = json.loads((PLUGIN / "plugin.json").read_text())
        self.assertEqual(plugin["name"], "tomatobar-assistant")
        mcp = json.loads((PLUGIN / "mcp.json").read_text())["mcpServers"]["tomatobar"]
        self.assertEqual(mcp["type"], "stdio")
        self.assertEqual(mcp["command"], "python3")
        self.assertEqual(mcp["cwd"], "${PLUGIN_ROOT}")
        self.assertEqual(mcp["args"], ["${PLUGIN_ROOT}/server/bridge.py", "--provider", "chatgpt"])
        self.assertTrue(SERVER.is_file())

    def test_handshake_and_three_proposals_for_both_providers(self):
        for provider, version in (("chatgpt", "2025-11-25"), ("gemini", "2024-11-05")):
            with self.subTest(provider=provider):
                replies = self.probe(provider, [
                    rpc(1, "initialize", {"protocolVersion": version, "capabilities": {},
                                          "clientInfo": {"name": "qa", "version": "1"}}),
                    {"jsonrpc": "2.0", "method": "notifications/initialized"},
                    rpc(2, "ping"),
                    rpc(3, "tools/list"),
                    rpc(4, "tools/call", {"name": "prepare_task", "arguments": {
                        "external_id": "sample", "title": "Sample task", "tags": ["QA"]
                    }}),
                    rpc(5, "tools/call", {"name": "prepare_session", "arguments": {
                        "title": "Sample session", "occurred_day": "2026-12-09", "time_zone": "Etc/UTC",
                        "recorded_minutes": 10, "is_estimated": False
                    }}),
                    rpc(6, "tools/call", {"name": "prepare_reflection", "arguments": {
                        "day_key": "2026-12-09", "takeaway": "Sample note", "todo_external_id": "sample"
                    }})
                ])
                self.assertEqual(set(replies), {1, 2, 3, 4, 5, 6})
                self.assertEqual(replies[1]["result"]["protocolVersion"], version)
                self.assertEqual(replies[1]["result"]["capabilities"], {"tools": {}})
                self.assertEqual(replies[2]["result"], {})
                tools = replies[3]["result"]["tools"]
                names = {"prepare_task", "prepare_session", "prepare_reflection"}
                if provider == "chatgpt":
                    names |= {"start_focus", "focus_status", "record_progress"}
                self.assertEqual({t["name"] for t in tools}, names)
                if provider == "chatgpt":
                    self.assertEqual({t["name"] for t in tools if not t["annotations"]["readOnlyHint"]},
                                     {"start_focus", "record_progress"})
                for tool in tools:
                    self.assertFalse(tool["inputSchema"]["additionalProperties"])
                    self.assertNotIn("source", tool["inputSchema"]["properties"])
                ops = {4: "upsert_task", 5: "propose_manual_session", 6: "propose_reflection"}
                for key, op in ops.items():
                    env = json.loads(replies[key]["result"]["content"][0]["text"])
                    self.assertEqual((env["schema_version"], env["source"], env["op"]), (1, provider, op))
                    self.assertEqual(str(uuid.UUID(env["idempotency_key"])), env["idempotency_key"])
                    datetime.fromisoformat(env["created_at"].replace("Z", "+00:00"))
                    if key != 5:
                        self.assertEqual(env["scope"], "daily_study_plan")

    def test_bad_argument_and_unavailable_method(self):
        replies = self.probe("chatgpt", [
            rpc(1, "tools/call", {"name": "prepare_task", "arguments": {
                "title": "Example", "external_id": "example", "source": "muse"
            }}),
            rpc(2, "tools/call", {"name": "prepare_session", "arguments": {
                "title": "Example", "occurred_day": "2026-02-30", "time_zone": "Etc/UTC",
                "recorded_minutes": 10, "is_estimated": False
            }}),
            rpc(3, "resources/list"),
            rpc(4, "tools/call", {"name": "not_a_tool"})
        ])
        self.assertTrue(replies[1]["result"]["isError"])
        self.assertTrue(replies[2]["result"]["isError"])
        self.assertEqual(replies[3]["error"]["code"], -32601)
        self.assertEqual(replies[4]["error"]["code"], -32602)

    def test_focus_is_disabled_without_pairing_and_gemini_has_no_control(self):
        invocation = rpc(1, "tools/call", {"name": "start_focus", "arguments": {"minutes": 1}})
        reply = self.probe("chatgpt", [invocation])[1]
        self.assertEqual(json.loads(reply["result"]["content"][0]["text"])["status"], "unavailable")
        self.assertEqual(self.probe("gemini", [invocation])[1]["error"]["code"], -32602)
        invalid = rpc(2, "tools/call", {"name": "start_focus", "arguments": {"minutes": 121}})
        forbidden = rpc(3, "tools/call", {"name": "start_focus", "arguments": {"minutes": 1, "path": "/ignored"}})
        replies = self.probe("chatgpt", [invalid, forbidden])
        self.assertTrue(replies[2]["result"]["isError"])
        self.assertTrue(replies[3]["result"]["isError"])

    def test_focus_text_limit_is_utf8_bytes_after_trimming(self):
        # With no pairing, valid arguments reach "unavailable"; over-limit
        # arguments are rejected before any filesystem exchange.
        round_id = str(uuid.UUID(int=1))
        cases = (
            ("start_focus", "label", {"minutes": 1}, "学" * 80, 240),
            ("record_progress", "note", {"round_id": round_id}, "学" * 266 + "ab", 800),
        )
        for name, field, base, exact, limit in cases:
            with self.subTest(tool=name):
                too_long = exact + "a"
                self.assertEqual(len(exact.encode("utf-8")), limit)
                self.assertEqual(len(too_long.encode("utf-8")), limit + 1)
                replies = self.probe("chatgpt", [
                    rpc(1, "tools/list"),
                    rpc(2, "tools/call", {"name": name, "arguments": {**base, field: f" {exact} "}}),
                    rpc(3, "tools/call", {"name": name, "arguments": {**base, field: too_long}}),
                ])
                schema = next(t for t in replies[1]["result"]["tools"] if t["name"] == name)
                prop = schema["inputSchema"]["properties"][field]
                self.assertLessEqual(len(too_long), prop["maxLength"])
                self.assertIn(f"{limit} UTF-8 bytes", prop["description"])
                accepted = json.loads(replies[2]["result"]["content"][0]["text"])
                self.assertEqual(accepted["status"], "unavailable")
                self.assertTrue(replies[3]["result"]["isError"])

    @unittest.skipUnless(sys.platform == "darwin", "Native focus pairing is macOS-only")
    def test_focus_stdio_returns_only_authenticated_app_result(self):
        with tempfile.TemporaryDirectory() as workdir:
            path = Path(workdir) / "TomatoBar-ChatGPT-Focus"
            path.mkdir(mode=0o700)
            key = bytes(range(32))
            pairing = path / "pairing.json"
            pairing.write_text(json.dumps({"version": 1, "key": base64.b64encode(key).decode(),
                                           "expires_at": int(time.time()) + 30}))
            pairing.chmod(0o600)
            seen = []
            def legitimate_synthetic_app():
                deadline = time.monotonic() + 4
                while time.monotonic() < deadline:
                    found = list(path.glob("request-*.json"))
                    if not found:
                        time.sleep(0.03)
                        continue
                    wire = json.loads(found[0].read_bytes())
                    body = base64.b64decode(wire["body"])
                    correct = hmac.new(key, b"tomatobar-focus-v1:request\n" + body,
                                       hashlib.sha256).digest()
                    if not hmac.compare_digest(base64.b64decode(wire["mac"]), correct):
                        return
                    request = json.loads(body)
                    seen.append(request)
                    new_id = request["request_id"]
                    content = json.dumps({"version": 1, "request_id": new_id, "status": "started",
                                          "round_id": new_id, "remaining_seconds": 60}).encode()
                    fixture = path / ".synthetic-response"
                    fixture.write_text(json.dumps({"body": base64.b64encode(content).decode(),
                        "mac": base64.b64encode(hmac.new(key, b"tomatobar-focus-v1:response\n" + content,
                                                         hashlib.sha256).digest()).decode()}))
                    fixture.chmod(0o600)
                    fixture.rename(path / ("receipt-" + new_id + ".json"))
                    return
            fake_app = threading.Thread(target=legitimate_synthetic_app, daemon=True)
            fake_app.start()
            replies = self.probe("chatgpt", [
                rpc(1, "tools/call", {"name": "start_focus", "arguments": {"minutes": 1, "label": "Synthetic QA"}})
            ], directory=path)
            fake_app.join(timeout=5)
            self.assertEqual(len(seen), 1)
            self.assertEqual(seen[0]["label"], "Synthetic QA")
            self.assertEqual(seen[0]["minutes"], 1)
            self.assertEqual(json.loads(replies[1]["result"]["content"][0]["text"]),
                             {"status": "started", "round_id": seen[0]["request_id"], "remaining_seconds": 60})
            self.assertEqual(list(path.iterdir()), [pairing])


if __name__ == "__main__":
    unittest.main()
