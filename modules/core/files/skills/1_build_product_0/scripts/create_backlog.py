#!/usr/bin/env python3
"""
create_backlog.py — mechanical GitHub setup for /1_build_product_0.

Takes one JSON file (the self-critiqued, Gate-1-approved draft) and creates,
idempotently and in the right order: labels, milestones, a project board with
a Status field, and every backlog issue as a full mini-spec — dependency
ordering resolved, rate-limit backoff, resumable if interrupted.

The LLM's job is to produce the JSON, not to hand-write ~10 gh CLI calls per
issue. This script exists because that hand-written path is exactly where the
quoting bugs and rate-limit failures were previously found.

Usage:
    python3 create_backlog.py <backlog.json>

Run from inside the already-cloned repo (cwd = repo root) — the skill handles
`gh repo create/clone` itself, since that changes the caller's working
directory in a way a subprocess can't.

Input JSON schema:
{
  "repo": "my-org/uber-clone",
  "product_name": "Uber Clone",
  "milestones": [ {"title": "Foundation", "description": "..."} ],
  "issues": [
    {
      "temp_id": "story-1",
      "title": "...",
      "component": "frontend|backend|architecture|qa|devops",
      "size": "S|M|L",
      "depends_on": ["story-0"],
      "files_likely_touched": ["path/a.ts"],
      "milestone": "Foundation",
      "description": "...",
      "technical_notes": "...",
      "out_of_scope": ["..."],
      "test_scenarios": {"happy_path": "...", "edge_case": "...", "error_state": "..."},
      "acceptance_criteria": ["...", "..."]
    }
  ]
}

Output: a JSON summary on stdout (counts by component/size, dependency chain
count, temp_id -> real issue number map) — the skill reads this for its
Step 7 summary and Gate 2 handoff, instead of re-deriving counts itself.
"""

import json
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

STATE_FILE = ".backlog_state.json"

DEFAULT_LABELS = [
    ("persona:product", "5319E7"),
    ("persona:architecture", "5319E7"),
    ("persona:frontend", "1D76DB"),
    ("persona:backend", "1D76DB"),
    ("persona:qa", "FBCA04"),
    ("persona:devops", "0E8A16"),
    ("type:feature", "BFD4F2"),
    ("type:infra", "C5DEF5"),
    ("type:chore", "EEEEEE"),
    ("size:S", "C2E0C6"),
    ("size:M", "FEF2C0"),
    ("size:L", "F9D0C4"),
    ("blocked", "D93F0B"),
    ("needs-human-decision", "B60205"),
]

STATUS_OPTIONS = ["Backlog", "In Progress", "In Review", "Done"]


def log(msg):
    print(f"[create_backlog] {msg}", file=sys.stderr)


def run_gh(args, input_text=None, retries=4, allow_fail=False):
    """Run a gh CLI command, retrying on secondary rate limits (403)."""
    delay = 2
    for attempt in range(retries):
        result = subprocess.run(
            ["gh"] + args,
            input=input_text,
            capture_output=True,
            text=True,
        )
        if result.returncode == 0:
            return result.stdout.strip()
        stderr = result.stderr.strip()
        rate_limited = "403" in stderr or "rate limit" in stderr.lower() or "abuse" in stderr.lower()
        if rate_limited and attempt < retries - 1:
            log(f"rate-limited, backing off {delay}s (attempt {attempt + 1}/{retries}): {stderr[:200]}")
            time.sleep(delay)
            delay *= 3
            continue
        if allow_fail:
            return None
        log(f"gh command failed: gh {' '.join(args)}\n{stderr}")
        raise RuntimeError(f"gh command failed: {stderr}")
    if allow_fail:
        return None
    raise RuntimeError(f"gh command exhausted retries: gh {' '.join(args)}")


def load_state():
    p = Path(STATE_FILE)
    if p.exists():
        return json.loads(p.read_text())
    return {"issues": {}, "labels_done": False, "milestones": {}, "project": {}}


def save_state(state):
    Path(STATE_FILE).write_text(json.dumps(state, indent=2))


def ensure_labels(repo, state):
    if state.get("labels_done"):
        log("labels: already done, skipping")
        return
    existing_raw = run_gh(["label", "list", "--repo", repo, "--json", "name"])
    existing = {item["name"] for item in json.loads(existing_raw)}
    for name, color in DEFAULT_LABELS:
        if name in existing:
            continue
        run_gh(["label", "create", name, "--color", color, "--repo", repo], allow_fail=True)
    state["labels_done"] = True
    save_state(state)
    log(f"labels: ensured {len(DEFAULT_LABELS)} labels")


def ensure_milestones(repo, milestones, state):
    existing_raw = run_gh(["api", f"repos/{repo}/milestones", "--paginate", "-q", ".[] | \"\\(.number)\\t\\(.title)\""])
    title_to_number = {}
    for line in existing_raw.splitlines():
        if not line.strip():
            continue
        number, title = line.split("\t", 1)
        title_to_number[title] = int(number)

    for m in milestones:
        title = m["title"]
        if title in title_to_number:
            continue
        out = run_gh([
            "api", f"repos/{repo}/milestones",
            "-f", f"title={title}",
            "-f", f"description={m.get('description', '')}",
            "-q", ".number",
        ])
        title_to_number[title] = int(out)
        log(f"milestone created: {title} (#{title_to_number[title]})")

    state["milestones"] = title_to_number
    save_state(state)
    return title_to_number


def ensure_project(owner, product_name, state):
    if state.get("project", {}).get("number"):
        log("project: already set up, reusing cached IDs")
        return state["project"]

    title = f"{product_name} Roadmap"
    existing_raw = run_gh(["project", "list", "--owner", owner, "--format", "json"])
    existing = json.loads(existing_raw).get("projects", [])
    match = next((p for p in existing if p["title"] == title), None)

    if match:
        number = match["number"]
        project_node_id = match["id"]
        log(f"project: found existing '{title}' (#{number})")
    else:
        out = json.loads(run_gh(["project", "create", "--owner", owner, "--title", title, "--format", "json"]))
        number = out["number"]
        project_node_id = out["id"]
        log(f"project: created '{title}' (#{number})")

    fields_raw = run_gh(["project", "field-list", str(number), "--owner", owner, "--format", "json"])
    fields = json.loads(fields_raw).get("fields", [])
    status_field = next((f for f in fields if f.get("name") == "Status"), None)

    if not status_field:
        run_gh([
            "project", "field-create", str(number), "--owner", owner,
            "--name", "Status", "--data-type", "SINGLE_SELECT",
            "--single-select-options", ",".join(STATUS_OPTIONS),
        ])
        fields_raw = run_gh(["project", "field-list", str(number), "--owner", owner, "--format", "json"])
        fields = json.loads(fields_raw).get("fields", [])
        status_field = next((f for f in fields if f.get("name") == "Status"), None)

    option_ids = {}
    if status_field:
        for opt in status_field.get("options", []):
            option_ids[opt["name"]] = opt["id"]

    project_info = {
        "number": number,
        "node_id": project_node_id,
        "status_field_id": status_field["id"] if status_field else None,
        "status_options": option_ids,
        "url": match["url"] if match else out.get("url"),
    }
    state["project"] = project_info
    save_state(state)
    log(f"project: Status field ready with options {list(option_ids.keys())}")
    return project_info


def topo_sort(issues):
    by_temp_id = {i["temp_id"]: i for i in issues}
    visited, in_progress, ordered = set(), set(), []

    def visit(temp_id, chain):
        if temp_id in visited:
            return
        if temp_id in in_progress:
            raise RuntimeError(f"dependency cycle detected: {' -> '.join(chain + [temp_id])}")
        if temp_id not in by_temp_id:
            raise RuntimeError(f"dangling depends_on reference: {temp_id} (referenced by {chain[-1] if chain else '?'})")
        in_progress.add(temp_id)
        for dep in by_temp_id[temp_id].get("depends_on", []):
            visit(dep, chain + [temp_id])
        in_progress.discard(temp_id)
        visited.add(temp_id)
        ordered.append(by_temp_id[temp_id])

    for i in issues:
        visit(i["temp_id"], [])
    return ordered


def build_body(issue, resolved_deps):
    ac = "\n".join(f"- [ ] {c}" for c in issue["acceptance_criteria"])
    out_of_scope = "\n".join(f"- {c}" for c in issue.get("out_of_scope", []))
    files = "\n".join(f"  - {f}" for f in issue.get("files_likely_touched", []))
    ts = issue.get("test_scenarios", {})

    return f"""```meta
component: {issue['component']}
size: {issue['size']}
depends_on: {json.dumps(resolved_deps)}
files_likely_touched:
{files if files else "  - (none specified)"}
```

## Description
{issue['description']}

## Technical Notes
{issue['technical_notes']}

## Out of Scope
{out_of_scope if out_of_scope else "- (none)"}

## Test Scenarios
- Happy path: {ts.get('happy_path', '(not specified)')}
- Edge case: {ts.get('edge_case', '(not specified)')}
- Error state: {ts.get('error_state', '(not specified)')}

## Acceptance Criteria
{ac}

## Definition of Done
- [ ] Implementation matches Technical Notes approach (or documented deviation + why)
- [ ] All Acceptance Criteria verified, not assumed
- [ ] Quality gates pass (build/lint/test — auto-detected from repo)
"""


def find_existing_issue(repo, title, cache):
    if "_all" not in cache:
        raw = run_gh(["issue", "list", "--repo", repo, "--state", "all", "--json", "number,title", "-L", "1000"])
        cache["_all"] = {item["title"]: item["number"] for item in json.loads(raw)}
    return cache["_all"].get(title)


def ensure_issues(repo, owner, issues, milestone_numbers, project_info, state):
    ordered = topo_sort(issues)
    temp_to_number = dict(state.get("issues", {}))
    title_cache = {}

    for idx, issue in enumerate(ordered):
        temp_id = issue["temp_id"]
        if temp_id in temp_to_number:
            log(f"issue {idx + 1}/{len(ordered)}: '{issue['title']}' already created (#{temp_to_number[temp_id]}), skipping")
            continue

        existing_number = find_existing_issue(repo, issue["title"], title_cache)
        if existing_number:
            log(f"issue {idx + 1}/{len(ordered)}: '{issue['title']}' found on GitHub (#{existing_number}), resuming")
            temp_to_number[temp_id] = existing_number
            state["issues"] = temp_to_number
            save_state(state)
            continue

        resolved_deps = [temp_to_number[d] for d in issue.get("depends_on", []) if d in temp_to_number]
        body = build_body(issue, resolved_deps)

        with tempfile.NamedTemporaryFile(mode="w", suffix=".md", delete=False) as f:
            f.write(body)
            body_path = f.name

        labels = [f"persona:{issue['component']}", "type:feature", f"size:{issue['size']}"]
        if resolved_deps:
            labels.append("blocked")

        args = [
            "issue", "create", "--repo", repo,
            "--title", issue["title"],
            "--body-file", body_path,
            "--label", ",".join(labels),
        ]
        if issue.get("milestone") in milestone_numbers:
            args += ["--milestone", issue["milestone"]]

        issue_url = run_gh(args)
        Path(body_path).unlink(missing_ok=True)

        match = re.search(r"/issues/(\d+)", issue_url)
        if not match:
            raise RuntimeError(f"couldn't parse issue number from: {issue_url}")
        issue_number = int(match.group(1))

        temp_to_number[temp_id] = issue_number
        state["issues"] = temp_to_number
        save_state(state)
        log(f"issue {idx + 1}/{len(ordered)}: created #{issue_number} — {issue['title']}")

        if project_info.get("number"):
            item_id = run_gh([
                "project", "item-add", str(project_info["number"]), "--owner", owner,
                "--url", issue_url, "--format", "json", "-q", ".id",
            ], allow_fail=True)
            backlog_option = project_info.get("status_options", {}).get("Backlog")
            if item_id and project_info.get("status_field_id") and backlog_option:
                run_gh([
                    "project", "item-edit",
                    "--project-id", project_info["node_id"],
                    "--id", item_id,
                    "--field-id", project_info["status_field_id"],
                    "--single-select-option-id", backlog_option,
                ], allow_fail=True)

        time.sleep(1.5)  # stay under GitHub's abuse-detection rate limiter

    return temp_to_number


def summarize(issues, temp_to_number):
    by_component, by_size, dep_chains = {}, {}, 0
    for i in issues:
        by_component[i["component"]] = by_component.get(i["component"], 0) + 1
        by_size[i["size"]] = by_size.get(i["size"], 0) + 1
        if i.get("depends_on"):
            dep_chains += 1
    return {
        "total_issues": len(issues),
        "by_component": by_component,
        "by_size": by_size,
        "dependency_chains": dep_chains,
        "issue_numbers": temp_to_number,
    }


def main():
    if len(sys.argv) != 2:
        print("usage: create_backlog.py <backlog.json>", file=sys.stderr)
        sys.exit(1)

    data = json.loads(Path(sys.argv[1]).read_text())
    repo = data["repo"]
    owner = repo.split("/")[0]
    product_name = data.get("product_name", repo.split("/")[1])

    state = load_state()

    ensure_labels(repo, state)
    milestone_numbers = ensure_milestones(repo, data.get("milestones", []), state)
    project_info = ensure_project(owner, product_name, state)
    temp_to_number = ensure_issues(repo, owner, data["issues"], milestone_numbers, project_info, state)

    summary = summarize(data["issues"], temp_to_number)
    summary["project_url"] = project_info.get("url")
    summary["milestones"] = milestone_numbers
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
