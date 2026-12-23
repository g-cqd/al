# `al` Research & Evidence Catalog

Every architectural decision in `al` is grounded in empirical codebase audits, comparative language evaluations, or peer-reviewed computer science. **No study sits on a shelf:** every citation in this catalog is indexed in [`EVIDENCE_REGISTRY.json`](EVIDENCE_REGISTRY.json) with its exact **reason for adoption (or partial rejection)** and **live evidence in the repository** (source paths, tests, and commit SHAs).

## 1. Foundational Language & Comparative Studies (`docs/research/`)

| Document | Scope | Primary Impact on `al` |
|---|---|---|
| [`01-foundational-language-survey.md`](01-foundational-language-survey.md) | Empirical AemiFamily audit (45 repos, 1.75M LOC, 112k C SIMD, 4,742 unsafe sites), Core-5 audit (Go, Swift 6.4, Rust, Zig, Erlang), 8 complementary SOTA languages (Lean 4, F\*/Low\*, Ada/SPARK, Verus, Koka, Hylo, Pony/Austral, Unison/Exo/Jasmin), and 4-pass foundational SOTA survey | Established `al`'s 4-tier policy model (`draft`/`safe`/`proven`/`sealed`), value+`Span`+`Region`+`linear` memory model, unified `spec { }` verification, first-class SIMD/WASM/Metal, and `seam` hot reload |
| [`02-rattle-3-pass-audit.md`](02-rattle-3-pass-audit.md) | 3-pass adversarial audit of `anthropics/rattle` (`rattle/` + `AnTT` + `x86-model/`, 59,151 files): verified O3/quick/baseline backends, `AnTT` soundness record (591 wrong yeses, 31 `⊥`), TCB holes | Validated `al`'s single-language `spec { }`, tiny stateless kernel (`al-audit`), safe non-proved builds, and drove `ProofCache` hardening, atomic demotion, and `--opt-notes` |
| [`03-io-uring-safe-servers-3-pass-research.md`](03-io-uring-safe-servers-3-pass-research.md) | 3-pass adversarial SOTA study across completion `io_uring`, cancellation-safe DMA ownership, SIMD/fixed-layout parsing, embedded OLTP, `WAFFLED`/`Blind Spots` security, and `uringscope` observability | Drives hybrid completion `io_uring` (`SINGLE_ISSUER`+`DEFER_TASKRUN`+`PBUF_RING`), `proven` `BufferPool`, SIMD JSON Stage-1, and widened conformance/proof gates |
| [`29-proof-carrying-optimizations-bsota-5pass.md`](29-proof-carrying-optimizations-bsota-5pass.md) · [`30-*`](30-frontier-performance-architecture-bsota.md) · [`31-*`](31-universal-binary-acceleration-bsota-5pass.md) · [`32-*`](32-pco-rollout-scorecard.md) | 5-pass bSOTA proof-carrying optimizations (`PCO-1..10`), frontier perf mechanisms (`2×–16×`), universal ARM64 binary acceleration, and live 18-wave rollout scorecard (`W1–W18 --strict`) | Shipped all `18/18` optimization waves, `-50.1%` `__text`, `5/5` Beat-CompCert + `4/4` CLI `--strict`, 10 GiB streaming LRAT+RAT (`37.3×` faster than C `lrat-check`) |
| [`35-al-vs-blood-benchmark-and-architecture.md`](35-al-vs-blood-benchmark-and-architecture.md) | Head-to-head empirical Apple M2 Pro benchmark & architecture study (`al` vs. `anomalyco/blood v0.0.19` + 8-language parity harness) | Drove Phase 30 (`8de5b6c8`, `6/6` Blood-parity `--strict`: `TS` `98.84 ms` beating Blood `+7.9%`, `7.6×` parallel self-host revival, `al profile`/`map`/`show`/`guide`, `al.toml` caps, `std.testing.pbt`, `DiffGraph` `41/41` Z3) |
| [`36-beyond-bsota-7-fields.md`](36-beyond-bsota-7-fields.md) | Cross-field synthesis of the 7 `docs/architecture/bsota-field-{1..7}-*.md` deep dives into a unified **Proof-Carrying Supply Chain** + 6 cross-field soundness/perf catches & Phase 31 scorecard | Coordinates Phase 31 (`Octagon`, Pre-`dlopen` Merkle Seal, post-link binary cap & `svc` audit, `profile --asm`, `al context --budget-tokens`, `PbtTape`, `PMULL`/`vqtbl1q`/Shar SIMD) |
| [`EVIDENCE_MATRIX.md`](EVIDENCE_MATRIX.md) | Human-readable traceability table of all **26 studies & papers** linked directly to repo code & commits | Auditability & live website rendering |
| [`EVIDENCE_REGISTRY.json`](EVIDENCE_REGISTRY.json) | Machine-readable JSON source of truth consumed live by `docs-site` (`/journal`) and `al-harness` | Single source of truth for citations & evidence |

## 2. In-Repo 4-Pass Engineering & SOTA Studies (`docs/architecture/`)

| Document | Domain | Primary Impact on `al` |
|---|---|---|
| [`axiomatic-programming-4-pass-research.md`](../architecture/axiomatic-programming-4-pass-research.md) | Axioms, `invariant { ... }`, self-hosted verification & LLVM IR opt | Shipped `AX-1`..`AX-3` (`113795f`, `d37ae02`, `787999b`, `cc55c3e`) |
| [`concurrency-checking-4-pass-research.md`](../architecture/concurrency-checking-4-pass-research.md) | Safe static state, `Sendable`, actor isolation & concurrency checking | Shipped `Sendable` / `unsafe Sendable` & actor isolation (`02b91bb`, `013ca1d`, `a7a9699`) |
| [`static-config-docs-4-pass-research.md`](../architecture/static-config-docs-4-pass-research.md) | Static properties, `Target.*` conditions & doc generation from source | Shipped `Target.*`, `al doc --check`, and Esperluette `docs-site` (`36f7595`, `2d51cf6`) |
| [`ui-pipeline-4-pass-research.md`](../architecture/ui-pipeline-4-pass-research.md) | macOS/Linux UI rendering pipelines (AppKit, Wayland, GPUI, Vello, Impeller) | Shipped pure-`al` `std/ui` + live Metal window (`e300191`) |
| [`platform-kits-swiftui-dsl-4-pass-research.md`](../architecture/platform-kits-swiftui-dsl-4-pass-research.md) | Platform Kits (AppKit/UIKit/NSKit) & SwiftUI-like declarative DSL | Informed `std/platform` & `std/ui` declarative syntax |
| [`sf-symbols-research.md`](../architecture/sf-symbols-research.md) | SF Symbols, variable fonts & SVG symbol sources on macOS | Informed `std/graphics/font` and `std/ui` symbol rendering |
| [`rattle-premises-and-practices.md`](../architecture/rattle-premises-and-practices.md) | 10 core premises & 12-step verified-performance playbook distilled from Rattle | Shaped Wave 1–4 execution & `THREAT_MODEL.md` / `SOUNDNESS_RECORD.md` (`65b6850`) |
| [`sota-2026-corroboration-and-refined-plan.md`](../architecture/sota-2026-corroboration-and-refined-plan.md) | 28-paper 2024–2026 SOTA corroboration (`TPDE`, `SplittingSecrets`, `MutDafny`, `StarMalloc`, `GenMC`, `RichWasm`, `Faial`, `FloatLib`, `egglog`) | Drove Wave 1–4 implementation (`baf3dcc`..`dbd88ac`) |
| [`harness-sota-requirements.md`](../architecture/harness-sota-requirements.md) | 18-paper SOTA exigences for 6-axis compiler/security/perf evaluation | Implemented in `AlHarness` / `al-harness` (`3b2835e`, `e7b3de0`) |

## 3. Living Security & Engineering Journal

- **Threat Model & Soundness Record:** [`../THREAT_MODEL.md`](../THREAT_MODEL.md) · [`../SOUNDNESS_RECORD.md`](../SOUNDNESS_RECORD.md)
- **Live Project Journal & Guidelines:** [`../journal/GUIDELINES.md`](../journal/GUIDELINES.md) · [`../journal/ROADMAP.json`](../journal/ROADMAP.json) · [`../journal/entries/`](../journal/entries/)
