"""Offline synthetic MCP contract checks; no clients, network or account configuration."""

import json
from datetime import datetime
from pathlib import Path
import subprocess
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
    def probe(self, provider, requests):
        with tempfile.TemporaryDirectory() as workdir:
            payload = "".join(json.dumps(r) + "\n" for r in requests)
            proc = subprocess.run(
                [sys.executable, str(SERVER), "--provider", provider],
                input=payload, text=True, capture_output=True, cwd=workdir, timeout=5, check=True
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
                self.assertEqual({t["name"] for t in tools}, {"prepare_task", "prepare_session", "prepare_reflection"})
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


if __name__ == "__main__":
    unittest.main()
