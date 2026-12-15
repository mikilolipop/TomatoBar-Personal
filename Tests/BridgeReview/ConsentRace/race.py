"""Run against two separately built QA CLI hosts. stdout is a JSONL evidence stream."""
import contextlib, datetime, fcntl, hashlib, json, os, select, subprocess, sys, tempfile
from itertools import count
from pathlib import Path

if not __debug__:
    raise SystemExit("Assertions must be on")
new, old, mode = sys.argv[1:4]
repeat = int(os.environ.get("TRIALS", 20))
owned = {"summary.json", "tasks.json", "reflections_shared.json"}
key = "enabledInCurrentGeneration"

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest() if path.is_file() else None

def disk():
    return json.loads(meta.read_bytes())

def files():
    return {p.name for p in exports.glob("*.json")}

def snapshot():
    return {str(p.relative_to(root)): (p.stat().st_ino, digest(p))
            for p in root.rglob("*") if p.is_file() and not p.name.endswith(".lock")}

def event(**data):
    try:
        cfg = disk()
    except (OSError, ValueError):
        cfg = {}
    print(json.dumps(dict(case=case, trial=i, seq=next(sequence), on=cfg.get(key, cfg.get("bridgeEnabled")),
                          gen=cfg.get("generation"), meta=digest(meta), db=digest(db), files=sorted(files()),
                          summary=digest(exports/"summary.json"), **data), ensure_ascii=False), flush=True)

class Host:
    def __init__(self, binary, seed=False):
        home = tempfile.TemporaryDirectory()
        stack.callback(home.cleanup)
        env = dict(os.environ, TOMATOBAR_QA_ROOT=str(root), HOME=home.name,
                   CFFIXED_USER_HOME=home.name, TMPDIR=home.name+"/")
        self.p = subprocess.Popen([binary] + (["--seed"] if seed else []), env=env,
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        stack.callback(self.close)
        self.ready = self.read("start")
        assert self.ready["pid"] == self.p.pid and self.ready["result"] == "ready"
    def read(self, op):
        assert select.select([self.p.stdout], [], [], 12)[0], ("timeout", op)
        row = json.loads(self.p.stdout.readline())
        event(pid=self.p.pid, op=op, response=row)
        if "at" in row:
            with Path(str(meta)+".lock").open("r") as fd:
                try:
                    fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                except BlockingIOError:
                    event(pid=self.p.pid, locked=True)
                else:
                    raise AssertionError("barrier outside transaction")
        return row
    def send(self, op):
        event(pid=self.p.pid, send=op)
        print(op, file=self.p.stdin, flush=True)
    def __call__(self, op):
        self.send(op)
        return self.read(op)
    def close(self, crash=False):
        if self.p.stdin.closed:
            return
        if crash:
            self.p.kill()
        self.p.stdin.close()
        try:
            code = self.p.wait(timeout=8)
        except subprocess.TimeoutExpired:
            self.p.kill()
            self.p.wait()
            raise
        self.p.stdout.close()
        event(pid=self.p.pid, exit=code)
        assert code == (-9 if crash else 0)

def stop(a):
    row = a("stop")
    assert row["result"] == "clean" and not row["on"] and not row["error"]
    assert not files() and disk().get(key, disk().get("bridgeEnabled")) is False

def preview(b):
    payload = dict(schema_version=1, source="muse", created_at=datetime.datetime.utcnow().strftime("%Y-%m-%dT%H:%M:%SZ"),
                   idempotency_key="qa-task", op="sync_tasks", scope="daily_study_plan",
                   snapshot_version=1, is_complete_snapshot=True, tasks=[dict(external_id="qa", title="Synthetic")])
    (folder/"inbox/qa.req.json").write_text(json.dumps(payload))
    assert b("scan")["pending"] == 1

def denied(b, op="refresh"):
    before = snapshot()
    row = b(op)
    assert not row["on"] and row["error"] and not row["pending"] and not row["ledger"]
    if op in ("confirm", "reject"):
        assert row["result"] == "denied"
    assert snapshot() == before

def run(a):
    assert a("grant")["on"] and files() == owned
    marker.write_text("keep")
    if case == "new-first":
        b = Host(old)
        assert b.ready["bad"] and not b.ready["on"]
        before = snapshot()
        b("refresh")
        assert before == snapshot()
        stop(a)
        a.close()
        b.close()
        for binary in (old, new):
            fresh = Host(binary)
            assert not fresh.ready["on"]
            fresh("refresh")
            assert not files() and not disk()[key]
        return
    if case.startswith("old-"):
        b = Host(new)
        assert b.ready["bad"] and not b.ready["on"]
        before = snapshot()
        b("refresh")
        failed = b("stop")
        assert failed["result"] == "not-saved" and failed["error"] and snapshot() == before
        assert b("grant")["on"] and disk()[key]
        if case == "old-in-flight":
            b("before-delete")
            assert b("stop") == {"at": "before-delete"} and not disk()[key]
            a("refresh")
            assert disk()["bridgeEnabled"]
            lost = b("continue")
            assert lost["result"] == "not-saved" and lost["error"] and not lost["notice"], "stop superseded"
            return
        stop(b)
        a(case[4:])
        assert disk()["bridgeEnabled"] and key not in disk() and files() == owned
        a.close()
        b.close()
        fresh, older = Host(new), Host(old)
        assert older.ready["on"] and fresh.ready["bad"] and not fresh.ready["on"]
        before = snapshot()
        fresh("refresh")
        assert before == snapshot()
        return
    b = Host(new)
    assert b.ready["on"] and a.p.pid != b.p.pid
    if case == "revoke-first":
        stop(a)
        before = snapshot()
        b("refresh")
        assert snapshot() == before and disk().get(key, disk().get("bridgeEnabled")) is False and not files(), "stale write"
        b("scan")
        assert snapshot() == before
        a.close()
        b.close()
        for restarted in (Host(new), Host(new)):
            assert not restarted.ready["on"] and not restarted.ready["error"]
            restarted("manual")
            assert snapshot() == before
    elif case == "confirm-first":
        preview(b)
        b("commit")
        assert b("confirm") == {"at": "commit"}
        assert a("stop")["result"] == "not-saved" and disk()[key]
        assert b("continue")["result"] == "applied" and Host(new).ready["ledger"] == 1
        stop(a)
    elif case == "refresh-first":
        b("publish")
        assert b("refresh") == {"at": "publish"}
        busy = a("stop")
        assert busy["result"] == "not-saved" and busy["error"] and disk()[key]
        assert b("continue")["on"]
        stop(a)
        denied(b)
    elif case == "settings":
        prev = disk()
        a.send("narrow")
        b.send("peer")
        answers = [a.read("narrow"), b.read("peer")]
        assert sum(not r["error"] for r in answers) == 1
        winner = "peer" if answers[0]["error"] else "narrow"
        assert disk()["authorizedScopes"] == [winner] and disk()["generation"] != prev["generation"]
        assert disk()["authorizationID"] == prev["authorizationID"]
    elif case in ("during-export", "during-confirm", "during-reject"):
        op = case[7:].replace("export", "refresh")
        if op != "refresh":
            preview(b)
        a("before-delete")
        assert a("stop") == {"at": "before-delete"} and not disk()[key] and files() == owned
        before = snapshot()
        row = b(op)
        assert row["error"] and not row["ledger"] and snapshot() == before
        assert op == "refresh" or row["result"] == "denied"
        assert a("continue")["result"] == "clean" and not files()
        denied(b)
    elif case in ("narrow", "switch", "regrant", "stale-confirm", "stale-scan"):
        preview(b)
        exporter = Host(new)
        prev = disk()
        if case == "regrant":
            stop(a)
            assert a("enable")["on"]
        elif case.startswith("stale"):
            stop(a)
        elif case == "switch":
            a("switch")
            a("refresh")
            assert (root/"other/exports/summary.json").exists()
        else:
            a("narrow")
            assert disk()["authorizedScopes"] == ["narrow"]
        assert disk()["generation"] != prev["generation"]
        denied(exporter)
        denied(b, "scan" if case == "stale-scan" else "confirm")
        denied(b)
    elif case == "valid-confirm":
        preview(b)
        assert b("confirm")["result"] == "applied" and digest(db) != initial
        assert Host(new).ready["ledger"] == 1
        stop(a)
    elif case == "pause":
        a("pause")
        denied(b)
        peer = Host(new)
        assert not peer.ready["error"] and not peer.ready["on"] and files() == owned
    elif case == "finish-fail":
        a("after-delete")
        assert a("stop") == {"at": "after-delete"} and not disk()[key]
        meta.parent.chmod(0o555)
        try:
            row = a("continue")
            assert not files() and row["result"] == "residual" and row["error"] and not row["notice"]
        finally:
            meta.parent.chmod(0o700)
        c = Host(new)
        assert not c.ready["on"] and c.ready["error"]
        stop(c)
    elif case == "write-fail":
        prior = digest(meta)
        meta.parent.chmod(0o555)
        try:
            row = a("stop")
            assert row["result"] == "not-saved" and row["error"] and not row["notice"]
            assert digest(meta) == prior and disk()[key] and not files()
        finally:
            meta.parent.chmod(0o700)
        stop(a)
        denied(b)
    elif case in ("before-delete", "after-delete", "delete-fail"):
        a("recent")
        if case == "delete-fail":
            exports.chmod(0o555)
            try:
                row = a("stop")
                assert row["result"] == "residual" and row["error"] and not row["notice"]
            finally:
                exports.chmod(0o700)
            a.close()
        else:
            a(case)
            assert a("stop") == {"at": case}
            a.close(crash=True)
        assert not disk()[key] and len(files()) == (3 if case == "after-delete" else 4)
        denied(b)
        before = snapshot()
        c = Host(new)
        c("manual")
        assert not c.ready["on"] and snapshot() == before
        assert "清理" in c.ready["error"] and "残留" in c.ready["error"], "silent residual after restart"
        stop(c)
        assert not Host(new).ready["error"]
    elif case == "prior-w1":
        data = disk()
        data.pop("schemaVersion", None)
        meta.write_text(json.dumps(data))
        c = Host(new)
        assert c.ready["on"] and not c.ready["error"]
        stop(c)
    elif case in ("corrupt", "future", "contradiction"):
        meta.write_text("{" if case == "corrupt" else json.dumps(
            dict(disk(), schemaVersion=999) if case == "future" else dict(disk(), cleanupPending=True)))
        denied(b)
        c = Host(new)
        before = snapshot()
        c("refresh")
        assert c.ready["bad"] and not c.ready["on"] and snapshot() == before, "unrecognized format enabled"
    elif case in ("replace", "missing"):
        folder.rename(root/"original")
        if case == "replace":
            exports.mkdir(parents=True)
            (exports/"summary.json").write_text("unrelated")
        before = snapshot()
        assert b("refresh")["error"] and snapshot() == before
        result = a("stop")
        assert result["result"] == "residual" and result["error"] and not disk()[key]
        assert all(digest(root/p) == h for p, (_, h) in before.items() if not p.startswith("local/"))

    else:
        raise ValueError(case)

cases = {
    "baseline": "revoke-first",
    "race": "revoke-first refresh-first confirm-first settings during-export during-confirm during-reject narrow switch regrant stale-confirm stale-scan valid-confirm pause",
    # These tests expect the non-cooperative old writer to revive legacy consent.
    "mix": "old-refresh old-manual new-first old-in-flight",
    "fault": "write-fail before-delete after-delete delete-fail finish-fail corrupt future contradiction replace missing prior-w1"
}
failures = 0
for case in cases.get(mode, mode).split():
    failed = 0
    for i in range(1, repeat + 1):
        sequence = count()
        with tempfile.TemporaryDirectory(prefix="muse-race-") as tmp:
            root = Path(tmp)
            folder, meta, db = root/"shared", root/"local/consent.json", root/"synthetic.json"
            exports = folder/"exports"
            marker = exports/"user.txt"
            for d in (folder, root/"other", meta.parent):
                d.mkdir()
            try:
                with contextlib.ExitStack() as stack:
                    a = Host(old if case.startswith("old-") else new, True)
                    initial = digest(db)
                    run(a)
                assert digest(db) and (case in ("valid-confirm", "confirm-first") or digest(db) == initial)
                assert (marker if marker.exists() else root/"original/exports/user.txt").read_text() == "keep"
                event(verdict="PASS")
            except AssertionError as error:
                event(verdict="FAIL", error=str(error))
                if not failed:
                    import traceback
                    traceback.print_exc()
                failed += 1
    print(f"{case} trials={repeat} passed={repeat-failed} failed={failed}", file=sys.stderr, flush=True)
    failures += failed
sys.exit(bool(failures))
