"""Offline bridge test. The short-lived synthetic pairing key comes only from stdin."""
import base64
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "plugins/tomatobar-assistant/server"))
import focus

request, round_id = sys.argv[1:]
key, wire = map(base64.b64decode, json.load(sys.stdin))
result = focus.parse_receipt(wire, key, request, round_id)
if result != {"status": "paused", "round_id": round_id, "remaining_seconds": 7200}:
    raise AssertionError(result)
body = json.loads(base64.b64decode(json.loads(wire)["body"]))
body["remaining_seconds"] = 7500
payload = focus.json_bytes(body)
for mac, reason in [(bytes(32), "wrong receipt signature"),
                    (focus.signature(key, b"response", payload), "invalid remaining duration")]:
    invalid = focus.json_bytes(dict(body=focus.b64(payload), mac=focus.b64(mac)))
    try:
        focus.parse_receipt(invalid, key, request, round_id)
    except ValueError as error:
        if str(error) != reason:
            raise
    else:
        raise AssertionError("unexpected acceptance")
print("PASS: Swift signed paused/7200 parsed by focus.py, tampered and signed 7500 receipts rejected")
