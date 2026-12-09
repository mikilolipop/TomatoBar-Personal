#!/usr/bin/env python3
"""Local stdio MCP proposals and opt-in, narrow ChatGPT focus controls."""

import argparse
from datetime import date, datetime, timezone
import json
import re
import sys
import uuid
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

# The portable plugin may run directly from a checked-out or read-only package.
sys.dont_write_bytecode = True
import focus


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


def tool_list(provider):
    proposal_tools = [{
        "name": name, "description": spec["description"],
        "inputSchema": {
            **STRICT_OBJECT, "properties": spec["properties"], "required": spec["required"]
        },
        "annotations": ANNOTATIONS
    } for name, spec in TOOLS.items()]
    return proposal_tools + (focus.tools() if provider == "chatgpt" else [])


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


def dispatch(request, provider, focus_directory=None):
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
            "serverInfo": {"name": "tomatobar-assistant", "version": "0.2.0"},
            "capabilities": {"tools": {}},
            "instructions": (
                "Proposal tools produce JSON only. The opt-in ChatGPT focus tools act on one local countdown. "
                "Use start only on an explicit request; report success only from a started receipt; "
                "after an unknown result query its round ID before starting again. "
                "A completed countdown is not task completion."
                if provider == "chatgpt" else
                "Return the JSON proposal for review in TomatoBar. Never claim it was applied."
            )
        }
    elif method == "ping":
        result = {}
    elif method == "tools/list":
        result = {"tools": tool_list(provider)}
    elif method == "tools/call":
        name = params.get("name")
        if not isinstance(name, str):
            return error(-32602, "Unknown tool", request_id)
        try:
            if name in TOOLS:
                payload = proposal(name, params.get("arguments", {}), provider)
            elif provider == "chatgpt" and name in focus.OPERATIONS:
                payload = focus.call(name, params.get("arguments", {}), focus_directory)
            else:
                return error(-32602, "Unknown tool", request_id)
            # Text output works across all advertised MCP versions.
            result = {"content": [{"type": "text", "text": json.dumps(payload, ensure_ascii=False)}]}
        except (UnicodeError, ValueError, OverflowError):
            result = tool_error("Invalid arguments. Follow the tool schema.")
    else:
        return error(-32601, "Method not found", request_id)
    return {"jsonrpc": "2.0", "id": request_id, "result": result}


def emit(response):
    sys.stdout.write(json.dumps(response, ensure_ascii=True, allow_nan=False) + "\n")
    sys.stdout.flush()


def read_message(line, provider, focus_directory=None):
    try:
        value = json.loads(line.decode("utf-8"), parse_constant=lambda _: None)
        return dispatch(value, provider, focus_directory)
    except (UnicodeError, json.JSONDecodeError, ValueError, RecursionError):
        return error(-32700, "Parse error")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--provider", required=True, choices=("chatgpt", "gemini"))
    parser.add_argument("--focus-directory", help="Explicit local launch configuration; not a tool argument.")
    args = parser.parse_args()
    if args.provider != "chatgpt" and args.focus_directory is not None:
        parser.error("focus configuration is only available for the ChatGPT provider")
    provider = args.provider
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
        response = read_message(line, provider, args.focus_directory)
        if response is not None:
            try:
                emit(response)
            except BrokenPipeError:
                return


if __name__ == "__main__":
    main()
