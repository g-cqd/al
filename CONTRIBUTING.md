# Contributing to `al`

Thanks for your interest in contributing to `al` — whether you are building libraries in `std/`, hardening the self-hosted compiler in `compiler/`, closing formal verification gaps, or improving documentation and benchmarks.

## Prerequisites

- **macOS (Apple Silicon):** Xcode Command Line Tools (`cc`/`clang`), `gzip`, and Homebrew LLVM 23 (`brew install llvm@23`).
- **Linux (`x86_64`):** `clang`, `gzip`, `llvm-18`, `llvm-18-dev`, `libllvm18`, `lld-18`.
- **Zero Swift required** for bootstrapping, developing, testing, or verifying `al`.

## Bootstrap & Development Loop

```sh
# 1. Bootstrap the pure-al Stage-2 compiler from seed/al_seed.c.gz
bash seed/bootstrap.sh build/al

# 2. Fast targeted feedback while editing
./build/al format -i path/to/file.al
./build/al lint path/to/file.al
./build/al verify --auto path/to/file.al
./build/al test --auto path/to/file.al

# 3. Full local CI mirror (11 steps) before opening a PR
bash scripts/gate.sh
```

## Non-Negotiable Engineering Rules

1. **500-line hard ceiling:** Every `.al` file in `compiler/`, `std/`, `examples/`, `Benchmarks/`, and `al_tests/` must be `<= 500` lines (`0` exceptions, `0` `file_length` suppressions). Split cohesive responsibilities into collaborating modules instead of packing code onto single lines.
2. **Zero lint violations & canonical formatting:** Run `./build/al format` and `./build/al lint`. Follow [`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md) and [`AGENTS.md`](AGENTS.md) (4-space indentation, no semicolons, `lowerCamelCase`, calm factual `///` docs).
3. **Explicit trust boundaries:** Keep raw memory (`UnsafeRawBuffer.*`) and C/OS FFI (`native fun`) confined to `unsafe { }` or `effects unsafe`.
4. **Soundness regressions & ledger:** Any bug fix in `compiler/verify/` or `compiler/emit/` must include a regression test and update [`docs/SOUNDNESS_RECORD.md`](docs/SOUNDNESS_RECORD.md) (and [`docs/IMPLEMENTATION_GAPS.md`](docs/IMPLEMENTATION_GAPS.md) if a tracked gap closes).
5. **Journal & evidence contract:** Major milestones, ABI decisions, or measured performance changes should follow [`docs/journal/GUIDELINES.md`](docs/journal/GUIDELINES.md) and pass `python3 scripts/verify_journal.py`.
6. **Seed updates:** If you change `compiler/` in a way that updates the bootstrap seed, regenerate `seed/al_seed.c.gz` + `seed/al_seed.sha256` and confirm `bash seed/verify_ddc.sh` produces bit-identical Stage-2 object code across compilers.

## Good Places to Start

- Open compiler, verifier, and CLI parity items: [`docs/IMPLEMENTATION_GAPS.md`](docs/IMPLEMENTATION_GAPS.md)
- Open verifier soundness gaps (`fixtures/verify/xfail_gaps/`): [`docs/SOUNDNESS_RECORD.md`](docs/SOUNDNESS_RECORD.md)
- Cross-language benchmarks: [`Benchmarks/cross_lang/README.md`](Benchmarks/cross_lang/README.md)
