#!/usr/bin/env bash
# SessionStart: auto-index project semantics into .claude/memory.db if stale (>24h).
# Runs in background — non-blocking.

set -u

PROJECT_DB=$(python3 ~/.claude/helpers/memory.py project-db 2>/dev/null)
[[ -z "$PROJECT_DB" ]] && exit 0  # not in a git project

# Check last_indexed timestamp
if [[ -f "$PROJECT_DB" ]]; then
    LAST=$(python3 - "$PROJECT_DB" <<'PY'
import sqlite3, sys
from datetime import datetime, timedelta
db = sys.argv[1]
try:
    conn = sqlite3.connect(db)
    row = conn.execute("SELECT value FROM meta WHERE key='last_indexed'").fetchone()
    conn.close()
    if row:
        last = datetime.fromisoformat(row[0])
        age = (datetime.now() - last).total_seconds()
        print("fresh" if age < 86400 else "stale")
    else:
        print("stale")
except Exception:
    print("stale")
PY
)
    [[ "$LAST" == "fresh" ]] && exit 0
fi

# Run index in background — don't block session startup
nohup python3 ~/.claude/helpers/memory.py index-project \
    --db "$PROJECT_DB" --source both \
    > /tmp/memory-index.log 2>&1 &

exit 0
