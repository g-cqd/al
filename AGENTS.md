# `al` Engineering Rules, Agent Guidelines & Live Documentation Contract

This file defines the mandatory project rules for all human and AI contributors working in `g-cqd/al`.

## 1. Safety, Proof & Code Discipline
- **Swift 6.4 strict mode:** `ExistentialAny`, `InternalImportsByDefault`, `MemberImportVisibility`, `-warnings-as-errors`, zero `!`/`try!`/`as!`, files `<= 300` lines, 1 primary top-level type per file.
- **No semicolons in `.al`:** Separate statements and declarations with line breaks (`AlParse` and `bootstrap/ast/parse_stmt.al` reject `;`).
- **Explicit trust boundaries:** All raw primitives (`UnsafeRawBuffer`, `native fun`) must live inside `unsafe { }` or `effects unsafe` (enforced across `std/` and `bootstrap/`).
- **Elaborator-free kernel isolation:** `AlAuditKernel` / `al-audit` must NEVER depend on `AlParse`, `AlCheck`, `AlVerify`, `AlEmitLLVM`, or `ProofCache`.
- **Threat model & soundness ledger:** Whenever a soundness defect or security gap is discovered or fixed, update `docs/SOUNDNESS_RECORD.md` (and `docs/THREAT_MODEL.md` if trust boundaries change) with a red-first regression test.

## 2. Live Journaling, Roadmap & Research Evidence Contract
The `al` documentation website (`docs-site/`) automatically constructs `/journal` live from repository files on every build. Contributors MUST keep these artifacts accurate and machine-verified:

1. **Journal entries (`docs/journal/entries/YYYY-MM-DD-NN-slug.md`):**
   - Add an entry per [`docs/journal/GUIDELINES.md`](docs/journal/GUIDELINES.md) whenever a language/ABI decision, major milestone, soundness remediation round, newly adopted paper/study, or measured release-mode benchmark change lands on `main`.
   - Every entry MUST cite real git commit SHAs (`commits:`), verified study IDs (`studies:`), and concrete measurements/evidence (zero unverified speculation or diary chatter).
2. **Roadmap (`docs/journal/ROADMAP.json`):**
   - Advance a phase's `status` (`planned` → `in_progress` → `shipped`) ONLY after its `exit_criteria` pass and land on `main`.
3. **Research & Evidence Registry (`docs/research/EVIDENCE_REGISTRY.json` + `EVIDENCE_MATRIX.md`):**
   - Every paper, language audit, or 4-pass study adopted into `al` MUST have an entry with its exact `reason` of usage (or rejection) and at least one existing repo file path + commit SHA in `evidence`.
   - Never leave orphan studies without repo evidence.
4. **Automated Gate:** Run `python3 scripts/verify_journal.py` (also enforced in `scripts/gate.sh journal` and `.github/workflows/docs.yml`) before committing or merging.

## 3. Verification Gates Before Landing on `main`
- **Local CI mirror:** `scripts/gate.sh` (workflows, journal, build, swift-format, swiftlint, `swift test`, `al lint`, `al test std/`, `al doc --check`, `al coverage --no-proof-cache`, seed drift, Wheeler DDC `selfhost_verify.sh`, `al pkg check`).
- **6-Axis SOTA Harness:** `./scripts/harness.sh --profile=fast` (`<= 30 s` pre-push across axes A–F: BiDi/reproducible IR, RUP + MutDafny + seeded differential oracle, 4 draft safety probes + unsafe allowlist, dual-arch CT+DMP + Welch `t`-test + 16 hostile fuzz cases, interleaved 256K/4K/parser tails + `--opt-notes`, KLOC/s + reproducible `.o` + RSS + FDs).
- **Docs site preview & audit:**
  ```sh
  al doc std -o docs-site/api-index.json --check
  python3 scripts/verify_journal.py
  (cd docs-site && swift run Site check && swift run Site build -o ../_site)
  ```

## 4. Porting the Aemi Family into `std`
Scope: `AemiHTTP` -> `std/http`, `AemiJSON` -> `std/text/json*`, `AemiProtobuf` -> `std/serialization/protobuf*`, `AemiSerialization` -> `std/serialization`, `Aemi` -> the matching `std` modules. Sources live in `$AEMI_FAMILY_ROOT` (`~/Developer/family`).

1. **Latest first.** Read the newest `main` of the family package, repinned (`swift-ci family repin --cache-path "$AEMI_SPM_CACHE"`). Never port from a stale pin or the stale `al-http` repo.
2. **Bring the proofs, invariants and internals.** Port the algorithm and its Lean/TLA+ model together: each ported function gets the equivalent `spec`/`invariant`, and cites the upstream theorem (`Proofs/...`) in its doc comment. Keep the upstream shape (tape slots, state machine rounds) so the two stay line-comparable.
3. **A bug found in either side is fixed in both.** Fix the original (Swift, in `family/<Repo>`, via `swift package edit` first, then tag and repin) and the `al` port in the same change set, each with a red-first regression test and a `spec` when it is a `∀`-input property.
4. **Benchmark the two against each other.** Same inputs, same harness, release builds, A/B interleaved, N and spread reported, p50/p99/p99.9/max, server CPU and RSS beside throughput, `vm.loadavg` recorded. Compare tails only when load is below the core count; otherwise report "inconclusive".
5. **Promotion to `std`.** A module is added to `std` only when `al verify` is clean (no `failed`), `al test` passes, `al lint` and `al doc --check` pass, `selfhost_verify.sh` passes, and a differential test against the upstream implementation exists.
6. **No new FFI surface in `std` without need.** `native fun` is for libc/SQLite-style system calls only; port algorithms, do not bind the Swift libraries.

## 5. Real-Guest (VM) Runs
Tooling is `vmr guest` (`family/VMRunner`, built with `swift build --product vmr`); run from inside that package with `--directory /tmp/<name>` (never `~/Library`).
- Cap each guest at 2 CPUs / 2 GiB with `--max-seconds`, boot signed Alpine netboot images (`vmr guest fetch alpine-netboot`), and stop guests + switch + delete `/tmp/vmr-*` scratch dirs when done.
- Bind any temporary host file server to the NAT bridge IP only and verify SHA-256 in the guest. Report only observed guest command output.
