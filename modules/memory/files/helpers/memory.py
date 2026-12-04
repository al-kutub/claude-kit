#!/usr/bin/env python3
"""
Two-tier memory store — SQLite FTS5 (keyword) + Ollama vectors (semantic).

DB resolution:
  project: <cwd walk-up to .git>/.claude/memory.db
  global:  ~/.claude/memory/memory.db

Commands:
  init [--db]
  write  --type <type> --text <text> [--db]
  search --query <text> [--limit N] [--db] [--mode keyword|semantic|hybrid]
  list   [--type] [--db]
  embed  --text <text>                       # test embedding
  index-project [--db] [--source codesight|scan|both]
  project-db
"""

import argparse, fcntl, json, math, os, re, signal, sqlite3, sys, urllib.request
from datetime import datetime
from pathlib import Path

GLOBAL_DB  = Path.home() / ".claude" / "memory" / "memory.db"
OLLAMA_URL = "http://localhost:11434/api/embed"
OLLAMA_CHAT_URL = "http://localhost:11434/api/chat"
EMBED_MODEL = "nomic-embed-text"
RERANK_MODEL = "ExpedientFalcon/qwen3-reranker:0.6b-q4_k_m"

MIN_SCORE = 0.45  # below this, semantic result is noise — skip
RERANK_POOL_MULT = 4   # widen candidate pool this much before reranking
RERANK_POOL_CAP  = 20  # ...but never fetch more than this many candidates

TYPES = [
    "coding_style", "arch_decision", "naming_convention",
    "enum", "api_format", "bug_fix", "lib_pref", "deployment",
    "entity", "endpoint", "module", "schema",
    "decision_rationale",  # "why we chose X" — replaces episodic-memory
    "feedback",   # how the user wants me to work — corrections/confirmations
    "reference",  # pointer to an external system (Linear, dashboards, etc.)
    "project",    # ongoing project/initiative context
]


# ── DB ──────────────────────────────────────────────────────────────────────

def find_project_db():
    dotfiles = Path.home() / ".claude"
    for parent in [Path.cwd(), *Path.cwd().parents]:
        if parent == dotfiles:
            return None
        if (parent / ".git").exists():
            return parent / ".claude" / "memory.db"
    return None

def resolve_db(db_arg=None):
    if db_arg:
        return Path(db_arg)
    proj = find_project_db()
    return proj if proj else GLOBAL_DB

def open_db(path: Path) -> sqlite3.Connection:
    path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(path)
    conn.execute("PRAGMA journal_mode=WAL")
    # keyword table
    conn.execute("""
        CREATE VIRTUAL TABLE IF NOT EXISTS mem USING fts5(
            chunk, type, created_at UNINDEXED,
            tokenize = 'porter ascii'
        )
    """)
    # vector table
    conn.execute("""
        CREATE TABLE IF NOT EXISTS mem_vec (
            id INTEGER PRIMARY KEY,
            chunk TEXT NOT NULL,
            type TEXT NOT NULL,
            embedding TEXT NOT NULL,
            created_at TEXT NOT NULL
        )
    """)
    # meta table (last_indexed etc.)
    conn.execute("""
        CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT)
    """)
    conn.commit()
    return conn


# ── Embedding ────────────────────────────────────────────────────────────────

def embed(text: str):
    try:
        body = json.dumps({"model": EMBED_MODEL, "input": text}).encode()
        req  = urllib.request.Request(
            OLLAMA_URL, data=body,
            headers={"Content-Type": "application/json"}, method="POST"
        )
        with urllib.request.urlopen(req, timeout=10) as r:
            data = json.loads(r.read())
            return data["embeddings"][0]
    except Exception:
        return None

def cosine(a: list, b: list) -> float:
    dot  = sum(x * y for x, y in zip(a, b))
    na   = math.sqrt(sum(x * x for x in a))
    nb   = math.sqrt(sum(x * x for x in b))
    return dot / (na * nb) if na and nb else 0.0


# ── Reranking ────────────────────────────────────────────────────────────────

def rerank_score(query: str, chunk: str) -> float:
    """0-1 relevance score via prompt-scored Qwen3-Reranker over Ollama chat.
    think:false + tiny num_predict is required — left default, this reasoning
    model burns 1000+ tokens spiraling in <think> and never emits a score."""
    prompt = (
        f"Query: {query}\nDocument: {chunk}\n\n"
        "Rate the relevance of the Document to the Query on a scale of 0 to 10. "
        "Respond with only the number, nothing else."
    )
    try:
        body = json.dumps({
            "model": RERANK_MODEL,
            "messages": [{"role": "user", "content": prompt}],
            "stream": False,
            "think": False,
            "options": {"temperature": 0, "num_predict": 8},
        }).encode()
        req = urllib.request.Request(
            OLLAMA_CHAT_URL, data=body,
            headers={"Content-Type": "application/json"}, method="POST"
        )
        with urllib.request.urlopen(req, timeout=15) as r:
            data = json.loads(r.read())
            content = data["message"]["content"]
            m = re.search(r"\d+(\.\d+)?", content)
            if not m:
                return 0.5
            return max(0.0, min(10.0, float(m.group()))) / 10.0
    except Exception:
        return 0.5  # neutral — rerank is a quality layer, never a hard dependency


def rerank_candidates(query: str, candidates: list, top_k: int) -> list:
    scored = []
    for c in candidates:
        score = rerank_score(query, c["chunk"])
        scored.append({**c, "rerank_score": round(score, 3)})
    scored.sort(key=lambda r: r["rerank_score"], reverse=True)
    return scored[:top_k]


# ── FTS helpers ──────────────────────────────────────────────────────────────

def fts_query(text: str):
    words = re.findall(r"[a-zA-Z]{3,}", text)[:12]
    return " OR ".join(words) if words else None


# ── Write ────────────────────────────────────────────────────────────────────

def write_entry(conn, chunk: str, type_: str, with_embed: bool = True) -> bool:
    """Returns False (no-op) if an identical (chunk, type) entry already exists."""
    chunk = chunk.strip()
    exists = conn.execute(
        "SELECT 1 FROM mem WHERE chunk = ? AND type = ? LIMIT 1", [chunk, type_]
    ).fetchone()
    if exists:
        return False

    now = datetime.now().isoformat()
    conn.execute(
        "INSERT INTO mem(chunk, type, created_at) VALUES (?,?,?)",
        [chunk, type_, now]
    )
    if with_embed:
        vec = embed(chunk)
        if vec:
            conn.execute(
                "INSERT INTO mem_vec(chunk, type, embedding, created_at) VALUES (?,?,?,?)",
                [chunk, type_, json.dumps(vec), now]
            )
    conn.commit()
    return True


# ── Search ───────────────────────────────────────────────────────────────────

def keyword_search(conn, q_str: str, limit: int) -> list:
    if not q_str:
        return []
    rows = conn.execute(
        "SELECT chunk, type FROM mem WHERE mem MATCH ? ORDER BY rank LIMIT ?",
        [q_str, limit]
    ).fetchall()
    return [{"chunk": r[0], "type": r[1], "method": "keyword"} for r in rows]

def semantic_search(conn, query_vec: list, limit: int) -> list:
    rows = conn.execute("SELECT chunk, type, embedding FROM mem_vec").fetchall()
    scored = []
    for chunk, type_, emb_json in rows:
        try:
            vec = json.loads(emb_json)
            score = cosine(query_vec, vec)
            if score >= MIN_SCORE:
                scored.append((score, chunk, type_))
        except Exception:
            pass
    scored.sort(reverse=True)
    return [
        {"chunk": c, "type": t, "method": "semantic", "score": round(s, 3)}
        for s, c, t in scored[:limit]
    ]

_UNSET = object()

def hybrid_search(conn, query: str, limit: int, rerank: bool = False, vec=_UNSET) -> list:
    fetch_limit = min(limit * RERANK_POOL_MULT, RERANK_POOL_CAP) if rerank else limit

    results = []
    seen    = set()

    # semantic first; callers searching several DBs pass the vec they already computed
    # (None = embed failed) so one slow/down Ollama isn't paid for once per DB
    if vec is _UNSET:
        vec = embed(query)
    if vec:
        for r in semantic_search(conn, vec, fetch_limit):
            key = r["chunk"].strip()
            if key not in seen:
                seen.add(key)
                results.append(r)

    # fill remaining with keyword
    remaining = fetch_limit - len(results)
    if remaining > 0:
        q = fts_query(query)
        if q:
            for r in keyword_search(conn, q, remaining * 2):
                key = r["chunk"].strip()
                if key not in seen:
                    seen.add(key)
                    results.append(r)
                    if len(results) >= fetch_limit:
                        break

    results = results[:fetch_limit]
    if rerank and results:
        return rerank_candidates(query, results, limit)
    return results[:limit]


# ── Multi-DB search (project + global) ───────────────────────────────────────

def _search_db(db_path: Path, query: str, vec, q_str, limit: int, mode: str, rerank: bool = False) -> list:
    conn = open_db(db_path)
    if mode == "semantic" and vec:
        rows = semantic_search(conn, vec, limit)
    elif mode == "keyword" and q_str:
        rows = keyword_search(conn, q_str, limit)
    else:
        rows = hybrid_search(conn, query, limit, rerank=rerank, vec=vec)
    conn.close()
    return rows

def multi_search(query: str, limit: int, mode: str, project_only: bool = False, rerank: bool = False) -> dict:
    """Returns {"project": [...], "global": [...]} — project results always first, each bucket
    gets its own independent `limit` so global never starves project slots."""
    vec   = embed(query) if mode in ("semantic", "hybrid") else None
    q_str = fts_query(query) if mode in ("keyword", "hybrid") else None

    proj_results  = []
    proj_seen     = set()
    proj_path = find_project_db()
    if proj_path and proj_path.exists():
        for r in _search_db(proj_path, query, vec, q_str, limit, mode, rerank=rerank):
            key = r["chunk"].strip()
            if key not in proj_seen:
                proj_seen.add(key)
                proj_results.append({**r, "scope": "project"})

    global_results = []
    if not project_only and GLOBAL_DB.exists():
        global_seen = set(proj_seen)  # dedup against project hits
        for r in _search_db(GLOBAL_DB, query, vec, q_str, limit, mode, rerank=rerank):
            key = r["chunk"].strip()
            if key not in global_seen:
                global_seen.add(key)
                global_results.append({**r, "scope": "global"})

    return {"project": proj_results, "global": global_results}


# ── Project indexing ─────────────────────────────────────────────────────────

def _chunks_from_codesight(root: Path) -> list:
    chunks = []
    wiki = root / ".codesight" / "wiki"
    if wiki.exists():
        for f in wiki.glob("*.md"):
            text = f.read_text(errors="ignore").strip()
            if text:
                chunks.append(("module", f.stem + ": " + text[:800]))
    return chunks

def _chunks_from_scan(root: Path) -> list:
    chunks = []
    sig_exts = {".cs", ".ts", ".tsx", ".py", ".go"}
    raw_exts = {".scss", ".html"}
    skip = {"node_modules", "bin", "obj", ".git", "dist", ".worktrees"}

    for f in root.rglob("*"):
        if f.suffix not in sig_exts and f.suffix not in raw_exts:
            continue
        if any(p in f.parts for p in skip):
            continue
        try:
            text = f.read_text(errors="ignore")
        except Exception:
            continue
        rel = f.relative_to(root)

        if f.suffix in raw_exts:
            # no signatures to extract (markup/styles) — chunk raw content like .md
            if not text.strip():
                continue
            summary = str(rel) + ":\n" + text
        else:
            # extract class/interface/function signatures + first docstring (≤400 chars)
            lines = text.splitlines()
            sig_lines = [
                l.strip() for l in lines
                if re.match(r"^\s*(public|private|protected|class|interface|def |func |export (default |const |function ))", l)
            ]
            if not sig_lines:
                continue
            summary = str(rel) + ":\n" + "\n".join(sig_lines[:20])

        chunks.append(("module", summary[:800]))

    return chunks

def index_project(db_path: Path, source: str):
    root = db_path.parent.parent  # <project>/.claude/memory.db → <project>
    conn = open_db(db_path)

    chunks = []
    if source in ("codesight", "both"):
        chunks += _chunks_from_codesight(root)
    if source in ("scan", "both"):
        chunks += _chunks_from_scan(root)

    if not chunks:
        print("no chunks found — nothing indexed", file=sys.stderr)
        conn.close()
        return

    indexed = 0
    for type_, text in chunks:
        # skip if already indexed (exact match)
        exists = conn.execute(
            "SELECT 1 FROM mem_vec WHERE chunk = ? LIMIT 1", [text.strip()]
        ).fetchone()
        if exists:
            continue
        write_entry(conn, text, type_, with_embed=True)
        indexed += 1

    # record index timestamp
    conn.execute(
        "INSERT OR REPLACE INTO meta(key,value) VALUES ('last_indexed',?)",
        [datetime.now().isoformat()]
    )
    conn.commit()
    conn.close()
    print(f"indexed {indexed} chunks from {root}")


# ── Index lock ───────────────────────────────────────────────────────────────

def _acquire_index_lock(db_path: Path):
    """Non-blocking exclusive lock. Returns open fd or None if already held."""
    lock_path = db_path.parent / "index.lock"
    fd = open(lock_path, "w")
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        fd.write(str(os.getpid()))
        fd.flush()
        return fd
    except OSError:
        fd.close()
        return None


# ── CLI ──────────────────────────────────────────────────────────────────────

def main():
    p   = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="cmd")

    sub.add_parser("init").add_argument("--db")

    w = sub.add_parser("write")
    w.add_argument("--type", required=True, choices=TYPES)
    w.add_argument("--text", required=True)
    w.add_argument("--db")
    w.add_argument("--no-embed", action="store_true")

    s = sub.add_parser("search")
    s.add_argument("--query", required=True)
    s.add_argument("--limit", type=int, default=5)
    s.add_argument("--db")
    s.add_argument("--mode", choices=["keyword", "semantic", "hybrid"], default="hybrid")
    s.add_argument("--project-only", action="store_true")
    s.add_argument("--rerank", choices=["on", "off"], default="off")

    l = sub.add_parser("list")
    l.add_argument("--type", choices=TYPES)
    l.add_argument("--db")

    e = sub.add_parser("embed")
    e.add_argument("--text", required=True)

    ix = sub.add_parser("index-project")
    ix.add_argument("--db")
    ix.add_argument("--source", choices=["codesight", "scan", "both"], default="both")

    sub.add_parser("project-db")

    args = p.parse_args()

    if args.cmd == "init":
        db = resolve_db(getattr(args, "db", None))
        open_db(db).close()
        print(f"ready: {db}")

    elif args.cmd == "write":
        db   = resolve_db(args.db)
        conn = open_db(db)
        saved = write_entry(conn, args.text, args.type, with_embed=not args.no_embed)
        conn.close()
        if saved:
            print(f"saved [{args.type}] to {db}")
        else:
            print(f"duplicate — skipped [{args.type}] in {db}")

    elif args.cmd == "search":
        project_only = getattr(args, "project_only", False)
        rerank = getattr(args, "rerank", "off") == "on"
        buckets = multi_search(args.query, args.limit, args.mode, project_only=project_only, rerank=rerank)
        proj    = buckets["project"]
        glob    = buckets["global"]
        if proj:
            print(f"\n=== PROJECT ({len(proj)}) ===")
            for r in proj:
                score = f"  score={r['score']}" if "score" in r else ""
                rscore = f"  rerank={r['rerank_score']}" if "rerank_score" in r else ""
                print(f"  [{r['type']}]{score}{rscore}  {r['chunk']}")
        if glob:
            print(f"\n=== GLOBAL ({len(glob)}) ===")
            for r in glob:
                score = f"  score={r['score']}" if "score" in r else ""
                rscore = f"  rerank={r['rerank_score']}" if "rerank_score" in r else ""
                print(f"  [{r['type']}]{score}{rscore}  {r['chunk']}")
        if not proj and not glob:
            print("no results")

    elif args.cmd == "list":
        db   = resolve_db(getattr(args, "db", None))
        conn = open_db(db)
        sql  = "SELECT chunk, type, created_at FROM mem"
        params = []
        if args.type:
            sql += " WHERE type = ?"
            params.append(args.type)
        sql += " ORDER BY created_at DESC"
        rows = conn.execute(sql, params).fetchall()
        conn.close()
        print(json.dumps([{"chunk": r[0], "type": r[1], "created_at": r[2]} for r in rows]))

    elif args.cmd == "embed":
        vec = embed(args.text)
        if vec:
            print(f"dim={len(vec)} sample={vec[:4]}")
        else:
            print("ollama unavailable", file=sys.stderr)
            sys.exit(1)

    elif args.cmd == "index-project":
        db = resolve_db(getattr(args, "db", None))
        if not find_project_db():
            print("not in a git project", file=sys.stderr)
            sys.exit(1)

        lock_fd = _acquire_index_lock(db)
        if lock_fd is None:
            print("index-project already running — skipping", file=sys.stderr)
            sys.exit(0)

        def _on_timeout(sig, frame):
            print("index-project timed out after 5m", file=sys.stderr)
            sys.exit(1)

        signal.signal(signal.SIGALRM, _on_timeout)
        signal.alarm(300)  # 5-minute hard cap

        try:
            index_project(db, args.source)
        finally:
            signal.alarm(0)
            fcntl.flock(lock_fd, fcntl.LOCK_UN)
            lock_fd.close()

    elif args.cmd == "project-db":
        p2 = find_project_db()
        print(str(p2) if p2 else "")

    else:
        p.print_help()
        sys.exit(1)


if __name__ == "__main__":
    main()
