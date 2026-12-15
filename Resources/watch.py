"""Read-only SSH watcher. Return only source availability and timestamps."""
from contextlib import closing
import os
import json
from datetime import datetime, timezone
from pathlib import Path
import select
import sqlite3
import sys
import time
import uuid

QUERY = """__COMPLETED_SQL__"""
AG_QUERY = """__ANTIGRAVITY_SQL__"""
FINAL_STEP = """__FINAL_STEP_SQL__"""


def readonly(file, snapshot=False):
    mode = "?immutable=1" if snapshot else "?mode=ro"
    db = sqlite3.connect(file.as_uri() + mode, uri=True, timeout=0.15)
    db.execute("PRAGMA query_only=ON")
    return db


class Source:
    def __init__(self, *files):
        self.files = files
        self.db = self.identity = self.versions = None
        self.last = 0

    def close(self):
        if self.db is not None:
            self.db.close()
        self.db = None

    def poll(self, now):
        try:
            identity = [file.stat().st_ino for file in self.files]
            if self.db is None or self.identity != identity:
                self.close()
                self.db = readonly(self.files[0])
                if len(self.files) == 2:
                    self.db.execute("ATTACH DATABASE ? AS meta", (self.files[1].as_uri() + "?mode=ro",))
                self.identity = identity
                self.last = 0
            baseline = abs(now - self.last) > 6
            schemas = ("main", "meta") if len(self.files) == 2 else ("main",)
            versions = tuple(self.db.execute("PRAGMA " + name + ".data_version").fetchone()[0]
                             for name in schemas)
            self.last = now
            if not baseline and versions == self.versions:
                return 0
            if baseline:
                self.seen = {}
            event, retry = self.check(now, baseline)
            self.versions = None if retry else versions
            return event
        except FileNotFoundError:
            self.close()
            return -1
        except (OSError, sqlite3.Error):
            self.close()
            return -2


class Codex(Source):
    def check(self, now, baseline):
        rows = {(thread, turn): end for thread, turn, end in
                self.db.execute(QUERY, (int(now) - 8,))}
        event = max((end for key, end in rows.items()
                     if not baseline and key not in self.seen and abs(now - end) < 6), default=0)
        self.seen = rows
        return event, False


def stamp(file):
    stat = file.stat()
    wal = Path(str(file) + "-wal")
    if Path(str(file) + "-journal").exists():
        raise sqlite3.OperationalError("pending transaction")
    return stat.st_ino, stat.st_mtime_ns, wal.stat().st_mtime_ns if wal.exists() else None


def rows(file, version, sql):
    with closing(readonly(file, snapshot=version[2] is None)) as db:
        data = db.execute(sql).fetchall()
    if version[2] is None and version != stamp(file):
        raise sqlite3.OperationalError("snapshot changed")
    return data


class Antigravity:
    def __init__(self, file):
        self.file = file
        self.version = None
        self.last = self.last_scan = 0
        self.retry = False

    def poll(self, now):
        try:
            version = stamp(self.file)
            baseline = not self.version or version[0] != self.version[0] or abs(now - self.last) > 6
            self.last = now
            if not baseline and not self.retry and version == self.version and abs(now - self.last_scan) < 3:
                return 0
            data = rows(self.file, version, AG_QUERY)
            if baseline:
                self.seen = {}
            event, self.retry = self.check(now, baseline, data)
            self.version, self.last_scan = version, now
            return event
        except FileNotFoundError:
            self.version = None
            return -1
        except (OSError, sqlite3.Error):
            return -2

    def check(self, now, baseline, data):
        event, retry = 0, False
        for cid, user_time, count, end in data:
            if self.seen.get(cid) == user_time:
                continue
            if baseline or not end or abs(now - end) >= 6:
                self.seen[cid] = user_time
                continue
            try:
                if str(uuid.UUID(cid)) != cid.lower():
                    continue
                path = self.file.parent / "conversations" / (cid + ".db")
                if rows(path, stamp(path), FINAL_STEP) == [(count - 1,)]:
                    self.seen[cid] = user_time
                    event = max(event, end)
                    continue
            except (OSError, sqlite3.Error, ValueError):
                pass
            retry = True  # Wait for the matching steps transaction to commit.
        return event, retry


class Claude:
    """Follow only top-level Claude Code sessions, never subagents or symlinks."""
    def __init__(self, config):
        self.projects = config / "projects"
        self.last = self.since = 0
        self.state = -3
        self.cursors, self.seen = {}, {}

    def completion(self, raw, session, now):
        if b'end_turn' not in raw:
            return 0
        try:
            row = json.loads(raw)
            msg = row["message"]
            if (row["type"] != "assistant" or msg["role"] != "assistant"
                    or msg.get("stop_reason") != "end_turn" or msg.get("model") == "<synthetic>"
                    or row.get("sessionId", session) != session or row.get("agentId") is not None
                    or any(row.get(k) for k in ("isSidechain", "isApiErrorMessage", "isMeta", "isSynthetic"))):
                return 0
            key = (session, msg.get("id") or row.get("uuid"))
            stamp = row["timestamp"]
            if not isinstance(stamp, str) or not stamp.endswith("Z"):
                return 0
            fmt = "%Y-%m-%dT%H:%M:%S" + (".%f" if "." in stamp else "") + "Z"
            end = datetime.strptime(stamp, fmt).replace(tzinfo=timezone.utc).timestamp()
            if not key[1] or key in self.seen or end < self.since or abs(now - end) >= 6:
                return 0
            self.seen[key] = end
            return int(end)
        except (ValueError, KeyError, TypeError, AttributeError, OverflowError, RecursionError):
            return 0

    def poll(self, now):
        baseline = abs(now - self.last) > 6
        if baseline:
            self.since = now
            self.cursors.clear()
        if not baseline and 0 <= now - self.last < 0.6:
            return self.state
        self.last = now
        self.seen = {key: t for key, t in self.seen.items() if now - t < 8}
        self.state = -2
        event, fresh = 0, {}
        try:
            if not self.projects.is_dir():
                self.state = -3
                self.cursors.clear()
                return self.state
            for folder in os.scandir(self.projects):
                if not folder.is_dir(follow_symlinks=False):
                    continue
                for file in os.scandir(folder.path):
                    if not file.name.endswith(".jsonl") or not file.is_file(follow_symlinks=False):
                        continue
                    session = file.name[:-6]
                    try:
                        if str(uuid.UUID(session)) != session.lower():
                            continue
                    except ValueError:
                        continue
                    stat = file.stat(follow_symlinks=False)
                    size = stat.st_size
                    inode, offset = self.cursors.get(file.path, (None, 0))
                    if inode != stat.st_ino or offset > size:
                        offset = 0
                    fresh[file.path] = (stat.st_ino, size)
                    if baseline or size == offset:
                        continue
                    start = max(offset, size - 4 * 1024 * 1024)
                    with open(file.path, 'rb') as stream:
                        stream.seek(start)
                        data = stream.read(size - start)
                    cut = data.rfind(b'\n') + 1
                    fresh[file.path] = (stat.st_ino, start + cut)
                    for raw in data[:cut].splitlines():
                        event = max(event, self.completion(raw, session, now))
            self.cursors = fresh
            self.state = 0
            return event
        except OSError:
            return self.state


def watch(folder, delay=0.35):
    sources = (Codex(folder / "thread_history_1.sqlite", folder / "state_5.sqlite"),
               Antigravity(Path.home() / ".gemini/antigravity/conversation_summaries.db"),
               Claude(Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude").expanduser()))
    heartbeat, last_status = 0, None
    while True:
        now = time.time()
        events = [source.poll(now) for source in sources]
        status = [min(0, end) for end in events]
        if max(events) > 0 or status != last_status or now >= heartbeat:
            print("RB3", now, *events, flush=True)
            heartbeat, last_status = now + 3, status
        if select.select([sys.stdin], [], [], delay)[0]:
            return


if __name__ == "__main__":
    watch(Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex").resolve())
