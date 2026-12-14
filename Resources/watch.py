"""Read-only monitor run over SSH. Only the clock and completion times leave the host."""
import os
from pathlib import Path
import select
import sqlite3
import sys
import time

QUERY = """__COMPLETED_SQL__"""


def watch(folder, delay=0.35):
    files = [folder / name for name in ("thread_history_1.sqlite", "state_5.sqlite")]
    def identities():
        return [f.stat().st_ino for f in files]
    original = identities()
    db = sqlite3.connect(files[0].as_uri() + "?mode=ro", uri=True, timeout=1)
    db.execute("ATTACH DATABASE ? AS meta", (files[1].as_uri() + "?mode=ro",))
    db.execute("PRAGMA query_only=ON")
    versions = previous = None
    heartbeat = 0
    while True:
        now = time.time()
        current = tuple(db.execute("PRAGMA " + schema + ".data_version").fetchone()[0]
                        for schema in ("main", "meta"))
        event = 0
        if current != versions or now >= heartbeat:
            if identities() != original:
                return
            rows = {(thread, turn): end for thread, turn, end in
                    db.execute(QUERY, (int(now) - 8,))}
            if previous is not None:
                event = max((end for key, end in rows.items()
                             if key not in previous and abs(now - end) < 6), default=0)
            previous, versions = rows, current
        if event or now >= heartbeat:
            print("RB1", now, event, flush=True)
            heartbeat = now + 3
        # The parent holds stdin open. Stop immediately when SSH disconnects.
        if select.select([sys.stdin], [], [], delay)[0]:
            return


if __name__ == "__main__":
    watch(Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex").resolve())
