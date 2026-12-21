#!/usr/bin/env python3
"""Verify referential integrity of docs/journal/ and docs/research/EVIDENCE_REGISTRY.json."""
from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REGISTRY_PATH = ROOT / "docs/research/EVIDENCE_REGISTRY.json"
ROADMAP_PATH = ROOT / "docs/journal/ROADMAP.json"
ENTRIES_DIR = ROOT / "docs/journal/entries"

ALLOWED_KINDS = {"milestone", "decision", "audit", "research", "performance"}
ALLOWED_STATUS = {"shipped", "in_progress", "planned", "superseded"}
SHA_RE = re.compile(r"^[0-9a-f]{7,40}$")


def parse_frontmatter(path: Path) -> dict[str, str]:
    text = path.read_text(encoding="utf-8")
    if not text.startswith("---\n"):
        raise ValueError(f"{path}: missing YAML frontmatter opener '---'")
    end = text.find("\n---\n", 4)
    if end == -1:
        raise ValueError(f"{path}: missing YAML frontmatter terminator '---'")
    fm: dict[str, str] = {}
    for line in text[4:end].splitlines():
        if not line.strip():
            continue
        if ":" not in line:
            raise ValueError(f"{path}: malformed frontmatter line: {line!r}")
        k, v = line.split(":", 1)
        fm[k.strip()] = v.strip()
    return fm


def git_commit_exists(sha: str) -> bool:
    res = subprocess.run(
        ["git", "-C", str(ROOT), "cat-file", "-e", f"{sha}^{{commit}}"],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    return res.returncode == 0


def git_path_exists(sha: str, rel: str) -> bool:
    clean = rel.rstrip("/")
    res = subprocess.run(
        ["git", "-C", str(ROOT), "cat-file", "-e", f"{sha}:{clean}"],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    return res.returncode == 0


def main() -> int:
    errors: list[str] = []
    registry = json.loads(REGISTRY_PATH.read_text(encoding="utf-8"))
    roadmap = json.loads(ROADMAP_PATH.read_text(encoding="utf-8"))

    study_ids: set[str] = set()
    for s in registry.get("studies", []):
        sid = s["id"]
        if sid in study_ids:
            errors.append(f"duplicate study id: {sid}")
        study_ids.add(sid)
        if not s.get("reason", "").strip():
            errors.append(f"study {sid}: missing non-empty reason")
        ev_list = s.get("evidence", [])
        if not ev_list:
            errors.append(f"study {sid}: must list at least one repo evidence item")
        for ev in ev_list:
            rel = ev["path"]
            sha = ev["commit"]
            if not SHA_RE.match(sha) or not git_commit_exists(sha):
                errors.append(f"study {sid}: evidence commit not found in git: {sha}")
            elif not (ROOT / rel).exists() and not git_path_exists(sha, rel):
                errors.append(f"study {sid}: evidence path does not exist in tree or at {sha}: {rel}")

    phase_ids = {p["id"] for p in roadmap.get("phases", [])}
    entry_ids: set[str] = set()

    for entry_path in sorted(ENTRIES_DIR.glob("*.md")):
        try:
            fm = parse_frontmatter(entry_path)
        except ValueError as exc:
            errors.append(str(exc))
            continue
        eid = fm.get("id", "")
        if not eid:
            errors.append(f"{entry_path.name}: missing id")
        elif eid in entry_ids:
            errors.append(f"{entry_path.name}: duplicate entry id {eid}")
        entry_ids.add(eid)

        if fm.get("kind") not in ALLOWED_KINDS:
            errors.append(f"{entry_path.name}: invalid kind {fm.get('kind')!r}")
        if fm.get("status") not in ALLOWED_STATUS:
            errors.append(f"{entry_path.name}: invalid status {fm.get('status')!r}")
        if fm.get("phase") not in phase_ids:
            errors.append(f"{entry_path.name}: unknown phase {fm.get('phase')!r}")
        if len(fm.get("summary", "")) > 240:
            errors.append(f"{entry_path.name}: summary exceeds 240 chars")

        commits = [c.strip() for c in fm.get("commits", "").split(",") if c.strip()]
        if not commits:
            errors.append(f"{entry_path.name}: must cite at least one verified commit SHA")
        for sha in commits:
            if not SHA_RE.match(sha) or not git_commit_exists(sha):
                errors.append(f"{entry_path.name}: commit not found in git: {sha}")

        for sid in [x.strip() for x in fm.get("studies", "").split(",") if x.strip()]:
            if sid not in study_ids:
                errors.append(f"{entry_path.name}: references unknown study id {sid}")

    for p in roadmap.get("phases", []):
        for eid in p.get("entries", []):
            if eid not in entry_ids:
                errors.append(f"ROADMAP phase {p['id']}: unknown entry {eid}")
        for sid in p.get("studies", []):
            if sid not in study_ids:
                errors.append(f"ROADMAP phase {p['id']}: unknown study {sid}")

    if errors:
        for e in errors:
            print(f"FAIL: {e}", file=sys.stderr)
        return 1
    print(f"OK: {len(entry_ids)} journal entries, {len(phase_ids)} roadmap phases, {len(study_ids)} evidence-linked studies verified.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
