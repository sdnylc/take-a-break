"""Exercise the same SSH payload locally without touching Codex or Douyin."""
import os
import json
from pathlib import Path
import select
import sqlite3
import subprocess
import sys
import tempfile
import time

root = Path(__file__).resolve().parents[1] / "Resources"
code = (root / "watch.py").read_text().replace("__COMPLETED_SQL__", (root / "completed.sql").read_text())
code = code.replace("__ANTIGRAVITY_SQL__", (root / "antigravity.sql").read_text())
code = code.replace("__FINAL_STEP_SQL__", (root / "final-step.sql").read_text())
alias = "11111111-2222-3333-4444-555555555555"


def start():
    return subprocess.Popen([sys.executable, "-u", "-c", code],
                            env=dict(os.environ, HOME=str(folder), CODEX_HOME=str(folder), CLAUDE_CONFIG_DIR=str(folder / ".claude")),
                            stdin=subprocess.PIPE, stdout=subprocess.PIPE)


def packet(proc):
    assert select.select([proc.stdout], [], [], 5)[0], "no heartbeat"
    tag, _, end, ag, cc = proc.stdout.readline().split()
    assert tag == b"RB3"
    return int(end), int(ag), int(cc)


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
        assert packet(proc) == (0,-1,-3)
        db.executemany("INSERT INTO thread_turns VALUES (?,?,?,?)", [
            ("s","3","completed",now), ("b","4","completed",now),
            (alias,"5","failed",now), (alias,"6","interrupted",now),
            (alias,"7","completed",now - 60)])
        db.commit()
        assert packet(proc) == (0,-1,-3)
        end = int(time.time())
        db.execute("UPDATE thread_turns SET status='completed', completed_at=? WHERE turn_id='2'", (end,))
        db.commit()
        assert packet(proc) == (end,-1,-3)
        db.execute("INSERT INTO thread_turns VALUES (?,?,?,?)", (alias,"8","completed",end))
        db.commit()
        assert packet(proc) == (end,-1,-3)
        stop(proc)
    with start() as proc:
        assert packet(proc) == (0,-1,-3)
        db.execute("UPDATE thread_turns SET status='completed' WHERE turn_id='8'")
        db.commit()
        assert packet(proc) == (0,-1,-3)
        stop(proc)
    db.close()
    print("remote completion, same-second turns, filters, disconnect, reconnect baseline and dedup passed")

    ag = folder / ".gemini" / "antigravity"
    (ag / "conversations").mkdir(parents=True)
    index = sqlite3.connect(ag / "conversation_summaries.db")
    index.executescript("""
        PRAGMA journal_mode=WAL;
        CREATE TABLE conversation_summaries(conversation_id TEXT,status TEXT,not_fully_idle INTEGER,
            killed INTEGER,nesting_depth INTEGER,parent_conversation_id TEXT,source TEXT,
            last_user_input_time TEXT,step_count INTEGER,last_modified_time TEXT);
    """)
    index.execute("INSERT INTO conversation_summaries VALUES (?, 'CASCADE_RUN_STATUS_RUNNING',0,0,0,'','','2026-01-01',4,datetime('now'))", (alias,))
    index.commit()
    detail = sqlite3.connect(ag / "conversations" / (alias + ".db"))
    detail.executescript("PRAGMA journal_mode=WAL; CREATE TABLE steps(idx INTEGER PRIMARY KEY, step_type INTEGER, status INTEGER, error_details BLOB); INSERT INTO steps VALUES (3,15,3,NULL);")
    with start() as proc:
        assert packet(proc) == (0,0,-3)
        end = int(time.time())
        index.execute("UPDATE conversation_summaries SET status='CASCADE_RUN_STATUS_IDLE',last_modified_time=datetime(?,'unixepoch')", (end,))
        index.commit()
        assert packet(proc) == (0,end,-3)
        stop(proc)
    index.close()
    detail.close()
    (folder / "state_5.sqlite").unlink()
    with start() as proc:
        assert packet(proc) == (-1,0,-3)
        index = sqlite3.connect(ag / "conversation_summaries.db")
        end = int(time.time())
        index.execute("UPDATE conversation_summaries SET last_user_input_time='2026-02-01',last_modified_time=datetime(?,'unixepoch')", (end,))
        index.commit()
        index.close()
        assert packet(proc) == (-1,end,-3)
        stop(proc)
    print("remote Antigravity WAL, reconnect, standalone and checkpointed snapshot passed")

    project = folder / ".claude" / "projects" / "demo"
    logfile = project / (alias + ".jsonl")

    def record(key, reason="end_turn", **extra):
        return json.dumps(dict(type="assistant",timestamp=time.strftime("%Y-%m-%dT%H:%M:%S",time.gmtime(end))+".500Z",
                               sessionId=alias,message=dict(id=key,role="assistant",stop_reason=reason), **extra)) + "\n"

    with start() as proc:
        assert packet(proc) == (-1,0,-3)
        project.mkdir(parents=True)
        end = int(time.time()) + 1
        logfile.write_text(record("tool","tool_use") + record("side",isSidechain=True)
                           + record("err",isApiErrorMessage=True) + record("done")[:-2])
        assert packet(proc) == (-1,0,0)
        with logfile.open("a") as out:
            out.write(record("done")[-2:])
        assert packet(proc) == (-1,0,end)
        with logfile.open("a") as out:
            out.write(record("done"))
        assert packet(proc) == (-1,0,0)
        stop(proc)
    with start() as proc:
        assert packet(proc) == (-1,0,0)
        stop(proc)
    print("remote Claude Code first session, exclusions, split writes, dedup and reconnect passed")
