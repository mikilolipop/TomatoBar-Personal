#!/usr/bin/env python3
"""Local stdio MCP proposal factory. No file paths, network, or database tools."""

import argparse
from datetime import date, datetime, timezone
import json
import re
import sys
import uuid
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError


VERSIONS = ("2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05")
MAX_LINE_BYTES = 65536
SCOPE = "daily_study_plan"
STRICT_OBJECT = {"type": "object", "additionalProperties": False}
DATE = {"type": "string", "format": "date"}
NAME = {"type": "string", "minLength": 1, "maxLength": 200}
SHORT = {"type": "string", "minLength": 1, "maxLength": 128}
LONG = {"type": "string", "minLength": 1, "maxLength": 2000}
TAGS = {"type": "array", "maxItems": 12, "items": SHORT}
ANNOTATIONS = {
    "readOnlyHint": True, "destructiveHint": False,
    "idempotentHint": False, "openWorldHint": False
}

TOOLS = {
    "prepare_task": {
        "op": "upsert_task",
        "description": "Prepare one task proposal as JSON for the user to paste into TomatoBar. Does not apply it.",
        "required": ["external_id", "title"],
        "properties": {"external_id": SHORT, "title": NAME, "tags": TAGS}
    },
    "prepare_session": {
        "op": "propose_manual_session",
        "description": "Prepare a duration-only proposal from a user-provided duration. Does not start a timer or save a session.",
        "required": ["title", "occurred_day", "time_zone", "recorded_minutes", "is_estimated"],
        "properties": {
            "title": NAME, "occurred_day": DATE, "time_zone": SHORT,
            "recorded_minutes": {"type": "integer", "minimum": 1, "maximum": 600},
            "is_estimated": {"type": "boolean"}, "tags": TAGS, "todo_external_id": SHORT
        }
    },
    "prepare_reflection": {
        "op": "propose_reflection",
        "description": "Prepare a local-only reflection proposal. Does not save or share the note.",
        "required": ["day_key", "takeaway"],
        "properties": {
            "day_key": DATE, "takeaway": LONG, "blocker": LONG,
            "mood_tag": SHORT, "todo_external_id": SHORT
        }
    }
}


def tool_list():
    return [{
        "name": name, "description": spec["description"],
        "inputSchema": {
            **STRICT_OBJECT, "properties": spec["properties"], "required": spec["required"]
        },
        "annotations": ANNOTATIONS
    } for name, spec in TOOLS.items()]


def clean_argument(value, schema):
    kind = schema["type"]
    if kind == "string":
        if not isinstance(value, str):
            raise ValueError("expected a string")
        value = value.strip()
        if not schema.get("minLength", 1) <= len(value) <= schema.get("maxLength", 200):
            raise ValueError("string length out of range")
        if schema.get("format") == "date":
            if date.fromisoformat(value).isoformat() != value:
                raise ValueError("use YYYY-MM-DD")
        return value
    if kind == "array":
        if not isinstance(value, list) or len(value) > schema["maxItems"]:
            raise ValueError("invalid tags")
        return [clean_argument(item, schema["items"]) for item in value]
    if kind == "integer":
        if type(value) is not int or not schema["minimum"] <= value <= schema["maximum"]:
            raise ValueError("integer out of range")
        return value
    if kind == "boolean":
        if type(value) is not bool:
            raise ValueError("expected a boolean")
        return value
    raise ValueError("unsupported argument")


def valid_timezone(value):
    # ZoneInfo only reads standard system time-zone data, not caller-provided paths.
    if not re.fullmatch(r"[A-Za-z0-9_+\-]+(?:/[A-Za-z0-9_+\-]+)*", value):
        return False
    try:
        ZoneInfo(value)
    except (ZoneInfoNotFoundError, ValueError):
        return False
    return True


def proposal(name, arguments, provider):
    spec = TOOLS[name]
    properties = spec["properties"]
    if not isinstance(arguments, dict) or not set(spec["required"]) <= arguments.keys() <= properties.keys():
        raise ValueError("missing required field or unexpected field")
    fields = {key: clean_argument(value, properties[key]) for key, value in arguments.items()}
    if "time_zone" in fields and not valid_timezone(fields["time_zone"]):
        raise ValueError("unknown IANA time zone")
    result = {
        "schema_version": 1, "source": provider, "op": spec["op"],
        "created_at": datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z"),
        "idempotency_key": str(uuid.uuid4()), **fields
    }
    if name == "prepare_task" or "todo_external_id" in fields:
        result["scope"] = SCOPE
    return result


def error(code, message, request_id=None):
    return {"jsonrpc": "2.0", "id": request_id, "error": {"code": code, "message": message}}


def tool_error(message):
    return {"content": [{"type": "text", "text": message}], "isError": True}


def dispatch(request, provider):
    if not isinstance(request, dict) or request.get("jsonrpc") != "2.0" or not isinstance(request.get("method"), str):
        return error(-32600, "Invalid Request")
    method = request["method"]
    if "id" not in request:
        return None  # notifications get no response
    request_id = request["id"]
    if type(request_id) not in (str, int):
        return error(-32600, "Invalid Request")
    params = request.get("params", {})
    if not isinstance(params, dict):
        return error(-32602, "Invalid params", request_id)
    if method == "initialize":
        offered = params.get("protocolVersion")
        if not isinstance(offered, str):
            return error(-32602, "Missing protocolVersion", request_id)
        result = {
            "protocolVersion": offered if offered in VERSIONS else VERSIONS[0],
            "serverInfo": {"name": "tomatobar-assistant", "version": "0.1.0"},
            "capabilities": {"tools": {}},
            "instructions": "Return the JSON proposal for review in TomatoBar. Never claim it was applied."
        }
    elif method == "ping":
        result = {}
    elif method == "tools/list":
        result = {"tools": tool_list()}
    elif method == "tools/call":
        name = params.get("name")
        if not isinstance(name, str) or name not in TOOLS:
            return error(-32602, "Unknown tool", request_id)
        try:
            envelope = proposal(name, params.get("arguments", {}), provider)
            # Text output works across all advertised MCP versions.
            result = {"content": [{"type": "text", "text": json.dumps(envelope, ensure_ascii=False)}]}
        except (UnicodeError, ValueError, OverflowError):
            result = tool_error("Invalid proposal arguments. Follow the tool schema and use a valid date and time zone.")
    else:
        return error(-32601, "Method not found", request_id)
    return {"jsonrpc": "2.0", "id": request_id, "result": result}


def emit(response):
    sys.stdout.write(json.dumps(response, ensure_ascii=True, allow_nan=False) + "\n")
    sys.stdout.flush()


def read_message(line, provider):
    try:
        value = json.loads(line.decode("utf-8"), parse_constant=lambda _: None)
        return dispatch(value, provider)
    except (UnicodeError, json.JSONDecodeError, ValueError, RecursionError):
        return error(-32700, "Parse error")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--provider", required=True, choices=("chatgpt", "gemini"))
    provider = parser.parse_args().provider
    stream = sys.stdin.buffer
    while True:
        line = stream.readline(MAX_LINE_BYTES + 1)
        if not line:
            return
        if len(line) > MAX_LINE_BYTES:
            while line and not line.endswith(b"\n"):
                line = stream.readline(MAX_LINE_BYTES + 1)
            emit(error(-32600, "Request too large"))
            continue
        response = read_message(line, provider)
        if response is not None:
            try:
                emit(response)
            except BrokenPipeError:
                return


if __name__ == "__main__":
    main()
