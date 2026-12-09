"""Purpose-limited TomatoBar chat-to-timer exchange over a private local directory."""

import base64
import ctypes
import errno
import hashlib
import hmac
import json
import os
from pathlib import Path
import re
import stat
import sys
import time
import unicodedata
import uuid


DIRECTORY_NAME = "TomatoBar-ChatGPT-Focus"
MAX_FILE = 4096
START_WAIT_SECONDS = 10
LABEL_MAX_BYTES = 240
NOTE_MAX_BYTES = 800
ID = re.compile(r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\Z")
STATUSES = {
    "started", "running", "paused", "completed", "busy", "invalid", "recorded",
    "storage_unavailable", "ended_without_completion", "unknown_round",
    "not_completed", "already_recorded", "expired", "capacity_reached", "outcome_unavailable",
}


def text_schema(byte_limit):
    # JSON Schema maxLength counts characters; describe the actual byte limit.
    return {
        "type": "string", "minLength": 1, "maxLength": byte_limit,
        "description": f"Non-empty after trimming; maximum {byte_limit} UTF-8 bytes, not characters."
    }


OPERATIONS = {
    "start_focus": {
        "description": (
            "Start one real 1–120 minute TomatoBar countdown only when the user explicitly asks to start it now. "
            "Requires local opt-in and an idle TomatoBar. Do not retry an uncertain start; query its round_id. "
            "The timer does not complete tasks for the user."
        ),
        "required": ["minutes"],
        "properties": {
            "minutes": {"type": "integer", "minimum": 1, "maximum": 120},
            "label": text_schema(LABEL_MAX_BYTES)
        },
    },
    "focus_status": {
        "description": (
            "Read the actual state of an opaque round_id issued by this local tool. "
            "Completed means the timer finished, not that any task was done."
        ),
        "required": ["round_id"],
        "properties": {"round_id": {"type": "string", "pattern": ID.pattern.replace(r"\Z", "$")}},
    },
    "record_progress": {
        "description": (
            "Save one local progress note for a normally completed round, only when the user explicitly "
            "provides the note and asks to record it. Do not invent progress or mark tasks complete."
        ),
        "required": ["round_id", "note"],
        "properties": {
            "round_id": {"type": "string", "pattern": ID.pattern.replace(r"\Z", "$")},
            "note": text_schema(NOTE_MAX_BYTES)
        },
    },
}


def tools():
    return [{
        "name": name, "description": spec["description"],
        "inputSchema": {"type": "object", "additionalProperties": False,
                        "properties": spec["properties"], "required": spec["required"]},
        "annotations": {"readOnlyHint": name == "focus_status", "destructiveHint": False,
                        "idempotentHint": name == "focus_status", "openWorldHint": False},
    } for name, spec in OPERATIONS.items()]


def clean_text(text, byte_limit):
    if not isinstance(text, str):
        raise ValueError("expected text")
    text = text.strip()
    if not text or len(text.encode("utf-8")) > byte_limit or any(
            unicodedata.category(char) in {"Cc", "Cf"} for char in text):
        raise ValueError("invalid text")
    return text


def fields_for(name, args):
    spec = OPERATIONS[name]
    if not isinstance(args, dict) or not set(spec["required"]) <= args.keys() <= spec["properties"].keys():
        raise ValueError("missing or unexpected argument")
    if name == "start_focus":
        minutes = args["minutes"]
        if type(minutes) is not int or not 1 <= minutes <= 120:
            raise ValueError("invalid minutes")
        return {"minutes": minutes, "label": clean_text(args.get("label", "助手专注"), LABEL_MAX_BYTES)}
    round_id = args["round_id"]
    if not isinstance(round_id, str) or not ID.fullmatch(round_id):
        raise ValueError("invalid round ID")
    fields = {"round_id": round_id}
    if name == "record_progress":
        fields["note"] = clean_text(args["note"], NOTE_MAX_BYTES)
    return fields


def storage_path(override):
    return Path(override).expanduser() if override is not None else Path.home() / DIRECTORY_NAME


def load_acl_api():
    if sys.platform != "darwin":
        return None
    try:
        api = ctypes.CDLL("libSystem.B.dylib", use_errno=True)
        api.acl_get_fd_np.argtypes = (ctypes.c_int, ctypes.c_int)
        api.acl_get_fd_np.restype = ctypes.c_void_p
        api.acl_free.argtypes = (ctypes.c_void_p,)
        api.acl_free.restype = ctypes.c_int
        return api
    except (OSError, AttributeError):
        return None


ACL_API = load_acl_api()
ACL_TYPE_EXTENDED = 0x00000100  # macOS sys/acl.h.


def has_no_extended_acl(fd):
    if ACL_API is None:
        return False
    ctypes.set_errno(0)
    acl = ACL_API.acl_get_fd_np(fd, ACL_TYPE_EXTENDED)
    if acl:
        ACL_API.acl_free(acl)
        return False
    return ctypes.get_errno() == errno.ENOENT


def open_directory(path):
    if not path.is_absolute() or path.name != DIRECTORY_NAME:
        raise ValueError("invalid configured directory")
    fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC)
    try:
        info = os.fstat(fd)
        if info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) != 0o700 or not has_no_extended_acl(fd):
            raise ValueError("directory must be owner only")
        return fd
    except BaseException:
        os.close(fd)
        raise


def private_file(info):
    return (stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid()
            and stat.S_IMODE(info.st_mode) == 0o600 and info.st_nlink == 1)


def read_private(dir_fd, name):
    fd = os.open(name, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW | os.O_CLOEXEC, dir_fd=dir_fd)
    try:
        info = os.fstat(fd)
        if not private_file(info) or not has_no_extended_acl(fd) or not 0 < info.st_size <= MAX_FILE:
            raise ValueError("invalid exchange file")
        with os.fdopen(fd, "rb", closefd=False) as stream:
            body = stream.read(MAX_FILE + 1)
        if len(body) != info.st_size:
            raise ValueError("inconsistent exchange file")
        return body, (info.st_dev, info.st_ino)
    finally:
        os.close(fd)


def remove_owned(dir_fd, name, identity):
    try:
        found = os.stat(name, dir_fd=dir_fd, follow_symlinks=False)
        if (found.st_dev, found.st_ino) == identity:
            os.unlink(name, dir_fd=dir_fd)
    except OSError:
        pass


def publish(dir_fd, name, body):
    temp = ".client-" + uuid.uuid4().hex + ".tmp"
    output = os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC,
                     0o600, dir_fd=dir_fd)
    try:
        os.fchmod(output, 0o600)
        info = os.fstat(output)
        if not has_no_extended_acl(output):
            raise OSError("unexpected permissions on exchange file")
        with os.fdopen(output, "wb", closefd=False) as stream:
            stream.write(body)
        os.link(temp, name, src_dir_fd=dir_fd, dst_dir_fd=dir_fd, follow_symlinks=False)
        return info.st_dev, info.st_ino
    finally:
        os.close(output)
        os.unlink(temp, dir_fd=dir_fd)


def json_bytes(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"), allow_nan=False).encode("utf-8")


def b64(data):
    return base64.b64encode(data).decode("ascii")


def signature(key, direction, body):
    return hmac.new(key, b"tomatobar-focus-v1:" + direction + b"\n" + body, hashlib.sha256).digest()


def read_pairing(fd):
    raw, _ = read_private(fd, "pairing.json")
    obj = json.loads(raw)
    if not isinstance(obj, dict) or set(obj) != {"version", "expires_at", "key"}:
        raise ValueError("invalid pairing")
    if type(obj["version"]) is not int or obj["version"] != 1 or type(obj["expires_at"]) is not int:
        raise ValueError("invalid pairing")
    if obj["expires_at"] <= int(time.time()) or not isinstance(obj["key"], str):
        raise ValueError("pairing expired")
    key = base64.b64decode(obj["key"], validate=True)
    if len(key) != 32:
        raise ValueError("invalid pairing")
    return key


def parse_receipt(raw, key, request_id, known_round):
    wire = json.loads(raw)
    if not isinstance(wire, dict) or set(wire) != {"body", "mac"}:
        raise ValueError("invalid receipt")
    if not isinstance(wire["body"], str) or not isinstance(wire["mac"], str):
        raise ValueError("invalid receipt")
    body = base64.b64decode(wire["body"], validate=True)
    mac = base64.b64decode(wire["mac"], validate=True)
    if not hmac.compare_digest(mac, signature(key, b"response", body)):
        raise ValueError("wrong receipt signature")
    receipt = json.loads(body)
    if not isinstance(receipt, dict) or not {"version", "request_id", "status"} <= receipt.keys():
        raise ValueError("invalid receipt")
    status = receipt["status"]
    if (type(receipt["version"]) is not int or receipt["version"] != 1 or
            receipt["request_id"] != request_id or not isinstance(status, str) or status not in STATUSES):
        raise ValueError("wrong receipt")
    result = {"status": status}
    round_id = receipt.get("round_id")
    # Successful starts must be backed by an App-issued acknowledgement for this exact round.
    if status == "started" and round_id != request_id:
        raise ValueError("wrong start round")
    if round_id is not None:
        if round_id != known_round:
            raise ValueError("wrong round")
        result["round_id"] = round_id
    remaining = receipt.get("remaining_seconds")
    if remaining is not None:
        if type(remaining) is not int or not 0 <= remaining <= 120 * 60:
            raise ValueError("invalid remaining duration")
        result["remaining_seconds"] = remaining
    if status == "completed":
        result["completion_means"] = "countdown_only"
    return result


def call(name, args, configured_dir=None):
    fields = fields_for(name, args)
    request_id = str(uuid.uuid4())
    round_id = fields.get("round_id", request_id)
    request_name = "request-" + request_id + ".json"
    response_name = "receipt-" + request_id + ".json"
    try:
        fd = open_directory(storage_path(configured_dir))
    except (OSError, ValueError):
        return {"status": "unavailable", "hint": "Open TomatoBar and enable the dedicated local pairing."}
    try:
        try:
            key = read_pairing(fd)
        except (OSError, ValueError, UnicodeError, TypeError):
            return {"status": "unavailable", "hint": "Open TomatoBar and enable the dedicated local pairing."}
        body = json_bytes({"version": 1, "request_id": request_id, "issued_at": int(time.time()),
                           "op": name, **fields})
        wire = json_bytes({"body": b64(body), "mac": b64(signature(key, b"request", body))})
        try:
            identity = publish(fd, request_name, wire)
        except OSError:
            # A local I/O error does not prove whether the command was already picked up.
            return {"status": "outcome_unknown", "round_id": round_id,
                    "hint": "Check this round before trying again; do not retry automatically."}
        try:
            deadline = time.monotonic() + START_WAIT_SECONDS
            while time.monotonic() < deadline:
                try:
                    reply, reply_identity = read_private(fd, response_name)
                    result = parse_receipt(reply, key, request_id, round_id)
                except (OSError, ValueError, UnicodeError, TypeError, RecursionError):
                    time.sleep(0.10)
                    continue
                remove_owned(fd, response_name, reply_identity)
                return result
            return {"status": "outcome_unknown", "round_id": round_id,
                    "hint": "No authenticated TomatoBar receipt. Check this round before trying again."}
        finally:
            remove_owned(fd, request_name, identity)
    finally:
        os.close(fd)
