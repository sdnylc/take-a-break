"""Exercise the same SSH payload locally without touching Codex or Douyin."""
import os
from pathlib import Path
import select
import sqlite3
import subprocess
import sys
import tempfile
import time

root = Path(__file__).resolve().parents[1] / "Resources"
code = (root / "watch.py").read_text().replace("__COMPLETED_SQL__", (root / "completed.sql").read_text())
alias = "11111111-2222-3333-4444-555555555555"


def start():
    return subprocess.Popen([sys.executable, "-u", "-c", code],
                            env=dict(os.environ, CODEX_HOME=str(folder)),
                            stdin=subprocess.PIPE, stdout=subprocess.PIPE)


def packet(proc):
    assert select.select([proc.stdout], [], [], 5)[0], "no heartbeat"
    tag, _, end = proc.stdout.readline().split()
    assert tag == b"RB1"
    return int(end)


def stop(proc):
    proc.stdin.close()
    assert proc.wait(timeout=3) == 0


with tempfile.TemporaryDirectory() as tmp:
    folder = Path(tmp)
    db = sqlite3.connect(folder / "thread_history_1.sqlite")
    db.execute("ATTACH ? AS meta", (str(folder / "state_5.sqlite"),))
    db.executescript("""
        CREATE TABLE meta.threads(id TEXT PRIMARY KEY,thread_source TEXT,source TEXT,
                                   agent_path TEXT,rollout_path TEXT);
        CREATE TABLE thread_turns(thread_id TEXT,turn_id TEXT,status TEXT,completed_at INTEGER);
    """)
    db.execute("INSERT INTO meta.threads VALUES ('a','user','vscode',NULL,?)",
               ("rollout-2026-01-01-" + alias + ".jsonl",))
    db.execute("INSERT INTO meta.threads VALUES ('s','user','vscode','sub',NULL)")
    db.execute("INSERT INTO meta.threads VALUES ('b','automation','vscode',NULL,NULL)")
    now = int(time.time())
    db.executemany("INSERT INTO thread_turns VALUES (?,?,?,?)", [
        (alias,"1","completed",now), (alias,"2","inProgress",None)])
    db.commit()
    with start() as proc:
        assert packet(proc) == 0
        db.executemany("INSERT INTO thread_turns VALUES (?,?,?,?)", [
            ("s","3","completed",now), ("b","4","completed",now),
            (alias,"5","failed",now), (alias,"6","interrupted",now),
            (alias,"7","completed",now - 60)])
        db.commit()
        assert packet(proc) == 0
        end = int(time.time())
        db.execute("UPDATE thread_turns SET status='completed', completed_at=? WHERE turn_id='2'", (end,))
        db.commit()
        assert packet(proc) == end
        db.execute("INSERT INTO thread_turns VALUES (?,?,?,?)", (alias,"8","completed",end))
        db.commit()
        assert packet(proc) == end
        stop(proc)
    with start() as proc:
        assert packet(proc) == 0
        db.execute("UPDATE thread_turns SET status='completed' WHERE turn_id='8'")
        db.commit()
        assert packet(proc) == 0
        stop(proc)
    db.close()
    print("remote completion, same-second turns, filters, disconnect, reconnect baseline and dedup passed")
