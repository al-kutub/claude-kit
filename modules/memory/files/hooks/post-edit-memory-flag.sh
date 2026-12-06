#!/usr/bin/env bash
# PostToolUse(Write|Edit): flag that files were changed this turn + re-index changed file.

set -u

INPUT=$(cat)
FILE=$(echo "$INPUT" | jq -r '.tool_input.file_path // empty' 2>/dev/null)

# Set flags so Stop hooks know to extract memory / refresh the project index
touch /tmp/claude-wrote-files
touch /tmp/claude-index-pending

[[ -z "$FILE" || ! -f "$FILE" ]] && exit 0

# Re-index the changed file into project memory DB (background, non-blocking)
PROJECT_DB=$(python3 ~/.claude/helpers/memory.py project-db 2>/dev/null)
[[ -z "$PROJECT_DB" ]] && exit 0

nohup python3 - "$FILE" "$PROJECT_DB" > /tmp/memory-reindex.log 2>&1 &
cat << 'PY' > /tmp/memory-reindex-runner.py
import sys, re
import os; sys.path.insert(0, os.path.expanduser("~/.claude/helpers"))
from memory import open_db, write_entry

file_path, db_path = sys.argv[1], sys.argv[2]

from pathlib import Path
f = Path(file_path)
if f.suffix not in {".cs", ".ts", ".tsx", ".py", ".go", ".md", ".scss", ".html"}:
    sys.exit(0)

try:
    text = f.read_text(errors="ignore")
except Exception:
    sys.exit(0)

# Extract signatures for source files, full text for markdown/scss/html (capped)
if f.suffix in {".md", ".scss", ".html"}:
    if not text.strip():
        sys.exit(0)
    chunk = str(f) + ":\n" + text[:800]
    type_ = "module"
else:
    lines = text.splitlines()
    sigs = [l.strip() for l in lines if re.match(
        r"^\s*(public|private|protected|class|interface|def |func |export (default |const |function ))", l
    )]
    if not sigs:
        sys.exit(0)
    chunk = str(f) + ":\n" + "\n".join(sigs[:20])
    type_ = "module"

from pathlib import Path as P
conn = open_db(P(db_path))
# Remove old entry for this file before re-indexing
conn.execute("DELETE FROM mem WHERE chunk LIKE ?", [str(f) + ":%"])
conn.execute("DELETE FROM mem_vec WHERE chunk LIKE ?", [str(f) + ":%"])
conn.commit()
write_entry(conn, chunk, type_, with_embed=True)
conn.close()
print(f"re-indexed {f.name}")
PY
python3 /tmp/memory-reindex-runner.py "$FILE" "$PROJECT_DB" >> /tmp/memory-reindex.log 2>&1 &

exit 0
