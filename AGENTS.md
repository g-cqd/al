# `al` Engineering Standards, Agent Guidelines, and Documentation Contract

This file defines the mandatory engineering rules for all human and automated contributors working in `g-cqd/al`.

## 1. Architecture, Design, and Code Discipline

- **Self-Hosted Compiler & Stdlib:** All compiler (`compiler/`), standard library (`std/`), example (`examples/`), and test (`al_tests/`) code is written in `al`. `seed/al_seed.c.gz` is the sole reproducible ANSI C11 bootstrap seed.
- **SOLID, KISS, YAGNI, and Law of Demeter:**
  - **Single Responsibility:** Keep each file and struct focused on one cohesive concern. When a module grows complex or approaches the line ceiling, split it into clear collaborating modules rather than compressing syntax.
  - **KISS & YAGNI:** Prefer direct, readable control flow and concrete types over speculative abstractions or unused extension points.
  - **Law of Demeter:** Expose cohesive methods on owning types instead of reaching across nested internal fields from distant callers.
- **Strict 500-Line Ceiling:** Every `.al` file across `compiler/`, `std/`, `examples/`, `Benchmarks/`, and `al_tests/` must be `<= 500` physical lines (`0` exceptions, `0` `file_length` suppressions). Prefer `<= 350` lines for new modules so code stays readable without dense packing.
- **Idiomatic Vertical Formatting:** Do not pack multi-statement or compound `if`/`else`/`for`/`guard` bodies onto single lines to save line count. Use 4-space indentation, one statement per line, clear line breaks, and single blank lines between logical sections. See [`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md).
- **No Semicolons in `.al`:** Separate statements and declarations with line breaks (`compiler/ast/parse_stmt.al` rejects `;`).
- **Explicit Trust Boundaries:** Keep all raw memory and FFI primitives (`UnsafeRawBuffer`, `native fun`) inside `unsafe { }` or `effects unsafe`.
- **Soundness & Security Ledger:** Whenever a soundness defect or security gap is discovered or fixed, add a regression test and update [`docs/SOUNDNESS_RECORD.md`](docs/SOUNDNESS_RECORD.md) (and [`docs/THREAT_MODEL.md`](docs/THREAT_MODEL.md) if trust boundaries change).

## 2. Factual Documentation & Comment Standards

Documentation comments (`///`) feed the documentation site directly and must follow the factual clarity of MDN, Swift DocC, Rustdoc, and Go Doc:

- **Factual, Calm Tone:** Write objective, precise prose in present tense. Avoid exclamation marks (`!`), hype, or promotional phrasing in both public (`///`) and internal (`//`) comments.
- **Public API Comments (`///`):**
  - Open with a concise one-sentence summary stating what the type, method, field, or constant does.
  - Document preconditions, postconditions, complexity, ownership/linearity, and failure behavior whenever non-obvious.
  - Avoid leaking internal compiler milestone codes (e.g., internal ticket or round IDs) into public standard library docs.
- **Internal Comments (`//`):** Explain invariants, ABI/bit-layout assumptions, aliasing guarantees, and non-obvious trade-offs ("why"), not mechanical restatements of the code ("what").

## 3. Live Journal, Roadmap, and Research Evidence Contract

The documentation site (`docs-site/`) builds `/journal` directly from repository artifacts. Contributors must keep them accurate and machine-verified:

1. **Journal Entries (`docs/journal/entries/YYYY-MM-DD-NN-slug.md`):** Add an entry per [`docs/journal/GUIDELINES.md`](docs/journal/GUIDELINES.md) for major milestones, language/ABI decisions, soundness fixes, adopted papers, or measured performance changes. Cite real commit SHAs (`commits:`), study IDs (`studies:`), and concrete measurements.
2. **Roadmap (`docs/journal/ROADMAP.json`):** Advance a phase's `status` (`planned` -> `in_progress` -> `shipped`) only after its `exit_criteria` pass on `main`.
3. **Research Registry (`docs/research/EVIDENCE_REGISTRY.json` + `EVIDENCE_MATRIX.md`):** Record every adopted or rejected study with its rationale and verified file/commit evidence.
4. **Automated Verification:** Run `python3 scripts/verify_journal.py` before committing.

## 4. Required Verification Gates Before Pushing to `main`

- **Full local CI mirror (11 steps):**
  ```sh
  bash scripts/gate.sh
  ```
  Runs workflow YAML validation, journal verification, zero-Swift bootstrap (`seed/bootstrap.sh`), 3-compiler Wheeler DDC (`seed/verify_ddc.sh`), repo-wide lint and 500-line ceiling, `compiler/selfhost_verify.sh`, `al_tests/run_all.sh`, `conformance/run-all.sh`, incremental cache soundness, examples smoke build, and DevTools/CT/soundness E2E.
- **Quick targeted checks:**
  ```sh
  bash seed/bootstrap.sh build/al
  bash al_tests/run_all.sh build/al
  bash conformance/run-all.sh
  ```
- **Installing the Stage-2 compiler on macOS ARM64:** Always unlink before copying (`rm -f ~/.local/bin/al && cp build/al ~/.local/bin/al`) to avoid AMFI code-signature cache invalidation on in-place overwrite.
