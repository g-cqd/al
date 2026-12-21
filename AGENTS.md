# `al` Engineering Rules, Agent Guidelines & Live Documentation Contract

This file defines the mandatory project rules for all human and AI contributors working in `g-cqd/al`.

## 1. Safety, Proof & Code Discipline
- **100% Pure-`al` Self-Hosted Repository:** All compiler (`compiler/`), standard library (`std/`), and test (`al_tests/`) code is written in `al` with **ZERO Swift compiler sources** (`seed/al_seed.c.gz` is the sole minimal reproducible ANSI C11 bootstrap seed).
- **Strict 500-Line Hard Ceiling:** Every `.al` file across `compiler/`, `std/`, `examples/`, and `al_tests/` MUST be strictly `<= 500` physical lines (`0` exceptions, `0` `file_length` suppressions). Prefer `<= 350` lines for new `std/` modules.
- **No semicolons in `.al`:** Separate statements and declarations with line breaks (`compiler/ast/parse_stmt.al` rejects `;`).
- **Explicit trust boundaries:** All raw primitives (`UnsafeRawBuffer`, `native fun`) must live inside `unsafe { }` or `effects unsafe` (enforced across `std/` and `compiler/`).
- **Threat model & soundness ledger:** Whenever a soundness defect or security gap is discovered or fixed, update `docs/SOUNDNESS_RECORD.md` (and `docs/THREAT_MODEL.md` if trust boundaries change) with a red-first regression test.

## 2. Live Journaling, Roadmap & Research Evidence Contract
The `al` documentation website (`docs-site/`) automatically constructs `/journal` live from repository files on every build. Contributors MUST keep these artifacts accurate and machine-verified:

1. **Journal entries (`docs/journal/entries/YYYY-MM-DD-NN-slug.md`):**
   - Add an entry per [`docs/journal/GUIDELINES.md`](docs/journal/GUIDELINES.md) whenever a language/ABI decision, major milestone, soundness remediation round, newly adopted paper/study, or measured release-mode benchmark change lands on `main`.
   - Every entry MUST cite real git commit SHAs (`commits:`), verified study IDs (`studies:`), and concrete measurements/evidence (zero unverified speculation or diary chatter).
2. **Roadmap (`docs/journal/ROADMAP.json`):**
   - Advance a phase's `status` (`planned` → `in_progress` → `shipped`) ONLY after its `exit_criteria` pass and land on `main`.
3. **Research & Evidence Registry (`docs/research/EVIDENCE_REGISTRY.json` + `EVIDENCE_MATRIX.md`):**
   - Every paper, language audit, or 4-pass study adopted into `al` MUST have an entry with its exact `reason` of usage (or rejection) and at least one verified repo file path + commit SHA in `evidence`.
4. **Automated Gate:** Run `python3 scripts/verify_journal.py` (also enforced in `scripts/gate.sh journal` and `.github/workflows/docs.yml`) before committing or merging.

## 3. Verification Gates Before Landing on `main`
- **Local CI mirror:** `bash scripts/gate.sh` (workflows, journal, zero-Swift bootstrap `seed/bootstrap.sh`, 3-compiler Wheeler DDC `seed/verify_ddc.sh`, pure-`al` lint + 500-line ceiling, `compiler/selfhost_verify.sh`, and `al_tests/run_all.sh`).
- **Quick pure-`al` bootstrap & test:**
  ```sh
  bash seed/bootstrap.sh build/al
  bash al_tests/run_all.sh build/al
  ```
- **Docs site preview & audit:**
  ```sh
  python3 scripts/verify_journal.py
  (cd docs-site && swift run Site check && swift run Site build -o ../_site)
  ```
