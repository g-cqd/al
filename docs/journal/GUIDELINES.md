# Live Engineering Journal & Documentation Guidelines

This repository maintains a **live, structured engineering journal** under `docs/journal/` and a **cited research registry** under `docs/research/EVIDENCE_REGISTRY.json`. Both are compiled directly into the `al` documentation website at `/journal` on every site build.

---

## 1. Core Principles (Precision Over Noise)

1. **No Diary Logs, No Speculation:** Record only durable engineering milestones, architectural decisions (ADR-style), verified measurements, and soundness findings. Never log unverified hypotheses, transient WIP notes, or commit-by-commit chatter.
2. **Evidence Is Mandatory:** Every journal entry MUST list real commit SHAs, file paths, or executed verification measurements (`scripts/gate.sh`, `al-harness`, `swift test`, benchmarks). Any unmeasured performance claim is forbidden.
3. **Every Study Needs a Repo Reason & Proof:** Any paper, language audit, or 4-pass study added to `docs/research/EVIDENCE_REGISTRY.json` MUST specify:
   - `reason`: the concrete engineering problem in `al` it solved (or why a technique was rejected), and
   - `evidence`: at least one repository file path and commit SHA implementing or tracking it.
4. **Roadmap Precision:** `docs/journal/ROADMAP.json` tracks **exact phases and waves** with explicit status (`shipped`, `in_progress`, `planned`), target exit criteria, and linked entry/study IDs. Update status only when the exit criterion has been executed and committed.

---

## 2. File Layout & Naming Convention

```text
docs/
├── research/
│   ├── README.md                       # Research catalog index
│   ├── 01-foundational-language-survey.md
│   ├── 02-rattle-3-pass-audit.md
│   ├── EVIDENCE_REGISTRY.json          # Machine-readable citation -> repo evidence registry
│   └── EVIDENCE_MATRIX.md              # Human-readable matrix mirrored from JSON
└── journal/
    ├── GUIDELINES.md                   # This document
    ├── ROADMAP.json                    # Structured timeline & wave/milestone status
    └── entries/
        └── YYYY-MM-DD-NN-slug.md       # Chronological journal entries (sorted lexically)
```

---

## 3. Journal Entry Schema (`docs/journal/entries/YYYY-MM-DD-NN-slug.md`)

Every entry begins with strict YAML-subset frontmatter parsed directly by `docs-site` (no hand-maintained index list needed — adding a file automatically updates `/journal`!).

```markdown
---
id: J-007
date: 2026-12-20
title: Six-Axis SOTA Harness & Wave 1-4 Verification Architecture
kind: milestone
phase: Wave 1-4
status: shipped
commits: 65b6850, baf3dcc, eb0517a, a9ea7fa, fa26706, 9ff9b9d, 3b2835e, e7b3de0, dbd88ac
studies: S-06, S-07, S-08, S-09, S-10, S-11, S-12, S-13, S-14, S-15, S-16, S-17, S-18, S-19, S-20, S-21
summary: Shipped al-audit, ProofCache build-stamp hardening, MutDafny spec mutation, Apple Silicon SplittingSecrets DMP defense, GenMC, StarMalloc RegionSlab, AlEmitWasm, Faial/FloatLib, TPDE ARM64 MAP_JIT, and 6-axis al-harness.
---

## Context & Decision
One concise paragraph stating the problem, chosen design, and rejected alternatives.

## Evidence & Measurements
- Executable proof, test counts, benchmark tails (`p50/p99/max`), and file links.
```

### Allowed Frontmatter Values
- **`id`:** Sequential `J-NNN` (`J-001`, `J-002`, ...).
- **`date`:** ISO 8601 `YYYY-MM-DD` matching the filename prefix.
- **`kind`:** One of:
  - `milestone` — major capability or phase shipped and verified.
  - `decision` — durable language/ABI/architecture decision (ADR).
  - `audit` — formal security, red-team, or soundness audit & remediation.
  - `research` — multi-pass SOTA study that directly shaped implementation.
  - `performance` — measured release-mode optimization or benchmark baseline.
- **`phase`:** Matches a phase `id` or `name` in `ROADMAP.json` (e.g., `Phase 0`, `Phase 1`, `Family 1`, `Wave 1–4`).
- **`status`:** `shipped` | `in_progress` | `superseded`.
- **`commits`:** Comma-separated short SHAs (7 hex chars) present in `git log`.
- **`studies`:** Comma-separated study IDs (`S-01`, `S-02`, ...) present in `docs/research/EVIDENCE_REGISTRY.json` (leave empty if purely operational).
- **`summary`:** Single-sentence factual takeaway (≤ 220 characters) rendered on the `/journal` timeline card.

---

## 4. When to Add a Journal Entry

Add a journal entry in the **same commit or immediately after** when any of these occur:
1. A language surface or ABI breaking change lands (e.g., Family 1 cutover, semicolon removal).
2. A new verification, security, or compiler backend milestone passes its exit criteria (`al-audit`, `AlEmitWasm`, `TPDE`, `al-harness`).
3. A red-team round closes a class of soundness bugs (cross-reference `docs/SOUNDNESS_RECORD.md`).
4. A new peer-reviewed paper or multi-pass study is adopted into code (add to `EVIDENCE_REGISTRY.json` + link via `studies:`).
5. A release-mode benchmark changes a core performance envelope (record `p50/p99/max` + hardware + `loadavg`).

---

## 5. Website Integration Rules (`docs-site`)

- `docs-site` reads `../docs/journal/entries/*.md`, `../docs/journal/ROADMAP.json`, and `../docs/research/EVIDENCE_REGISTRY.json` live at build time.
- Interactive filtering on `/journal` (by kind, domain, search query, and study cross-highlighting) is delivered via a single route-scoped, SRI-fingerprinted external script (`journal.js`) attached **only** to `/journal` so every other page on the site remains strictly `script-src 'none'`.
- All entries render complete semantic HTML server-side (SSG) so `/journal` remains 100% readable, searchable, and accessible with JavaScript disabled.
