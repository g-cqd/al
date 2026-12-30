# `al`

[![CI](https://github.com/g-cqd/al/actions/workflows/ci.yml/badge.svg)](https://github.com/g-cqd/al/actions/workflows/ci.yml)
[![Benchmarks](https://github.com/g-cqd/al/actions/workflows/benchmarks.yml/badge.svg)](https://github.com/g-cqd/al/actions/workflows/benchmarks.yml)
[![Docs](https://github.com/g-cqd/al/actions/workflows/docs.yml/badge.svg)](https://g-cqd.github.io/al/)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

A self-hosted systems language (**`al 0.110.0+w110`**, 20 hard keywords) with compile-time contract proofs, value ownership, explicit SIMD, Apple-native GPU Metal UI, and native codegen for ARM64, x86-64, x86, RISC-V, WebAssembly, and Metal.

[Get Started](https://g-cqd.github.io/al/book/01-get-started/) · [Playground](https://g-cqd.github.io/al/playground/) · [Stdlib API](https://g-cqd.github.io/al/api/) · [Benchmarks](docs/BENCHMARKS.md)

<!-- al:snippet docs/snippets/hero_score.al#clamp_score -->
```al
proven mod app.score

/// Keeps `value` within `0...max`, checked against its `spec` contract at compile time.
pub fun clampScore(_ value: i64, max: i64) -> i64
spec {
    requires max >= 0
    ensures  result >= 0 && result <= max
} {
    if value < 0 {
        0
    } else if value > max {
        max
    } else {
        value
    }
}

test "clampScore enforces bounds" {
    expect(clampScore(-5, max: 100) == 0)
    expect(clampScore(42, max: 100) == 42)
    expect(clampScore(150, max: 100) == 100)
}
```

```sh
al verify score.al          # Prove contracts at compile time
al test score.al            # Run inline tests
al build -O3 score.al       # Build a native binary
```

---

## Install & First Project

Requires a C11 compiler (`cc` or `clang`), `gzip`, and LLVM (`llvm@23` on macOS; `llvm-18` on Ubuntu 24.04).

```sh
git clone https://github.com/g-cqd/al.git && cd al
bash install.sh             # Bootstraps from C11 seed into ~/.local (or PREFIX=/path)

al doctor --json            # Verify toolchain, stdlib, libLLVM, linker & al.toml [link]
al version --json           # Print machine-readable version, OS & arch
al init --list              # Show 5 verified templates: --bin, --lib, --ui, --cli, --wasm
al init myapp && cd myapp   # Or: al init myapp --lib | --ui | --cli | --wasm
al verify && al test && al build --release
```

Try a one-liner, format/lint, or link native C/OS libraries declaratively via `al.toml` (`[link]`, `[link.macos]`, `[link.linux]`) or CLI flags:

```sh
al -e 'IO.println("6 * 7 = \(6 * 7)")'
al format -i app.al && al lint app.al
al build --auto -L /opt/homebrew/lib -l z -framework CoreFoundation app.al
al import-c header.h -o bindings.al
```

---

## Highlights

- **Compile-time safety without GC:** Value ownership, linear types, static `some P` + borrowed `&any P` / `inout any P` + `Box<any P>` + `sealed protocol` (CT-6 existential ban), SAT/RUP `spec` + `spec { equiv(scalar) }` + `Faial`/`WarpDRF` GPU proofs, machine-code constant-time certification (`al cert-ct`), and 352-byte FIPS-SHA256 `SafetyManifest` (`--embed-manifest`).
- **Scratch-free `TextOutputStream` stdlib & live seams:** Three buffer primitives (`Span<T>`, `OutputSpan<T>`, stack-first `Array<T>`), protocol-first zero-alloc `ByteReader`/`ByteWriter` (`Stream.copyAll`) + `TextOutputStream`/`TextOutputStreamable` across core, math, crypto, encoding, HTTP/QUIC/TLS, data, ML, vector SVG, and testing, plus `seam mod` + `@seamState` / `@migrate(V1 -> V2)` (`al dev --hot`, 0-cycle `--freeze` release collapse, opt-in `--keep-seams` & signed `al ctl swap` DSU).
- **Apple-native GPU Metal UI (`BSOTA-57`):** `.system` Light/Dark appearance, live `NSColor.controlAccentColor` WCAG 2.2 AA/AAA + APCA W3 auto-boosting, exact macOS 26 `13 pt` `ControlSize` & `UIStyleEnv` (`.controlSize`, `.buttonStyle`, `.toggleStyle`, `.busy`), 120 Hz Metal `CraftKit` primitives, and `0`-violation `A11yAuditor` / VoiceOver integration.
- **Portable performance:** First-class 128-bit/256-bit SIMD (`Simd2/4/8/16`), official ARM SME (`@target(sme)`), `--fast` native compiles, LLVM `-O3`/ThinLTO, declarative `al.toml` `[link]`/`[link.macos]`/`[link.linux]` native linking, and ISO C11 emission (`al emit-c`).
- **Cross-platform & Component Model targets:** ARM64 (macOS, iOS, Linux, SME), x86-64 (AVX2/AVX-512/Zen 4/5), x86, RISC-V (`RV64GC` + `RVV 1.0`), WebAssembly Component Model (`@export("wit")`, `import wit`, `al bundle --wasm`), Metal AIR, and `ci-plan/v1` DAG CI (`docs/ci/dag-ci.yml`).

---

## Compiler Status & Benchmarks

- **Self-Hosted Compiler (`al 0.110.0+w110`, Apple Silicon M2 Pro):** **`313`** compiler files, **`736`** RUP-certified proofs (`293/293` soundness PASS), **`345/345` (`100.0%`)** direct-test coverage (`12/12` P0 structural files, `0` lint violations), **`4×–32×`** high-capacity compiler ceilings across Waves 100–110, **`~153 ms`** full `al check`, **`~161 ms`** full `al verify`, **`3.69 s`** full 313-file `-O2`/`-O3` parallel codegen (`32` shards), **`20 s`** 3-way bootstrap, and **`~2.7 ms`** warm Merkle seal.
- **Systems Microbenchmarks (Apple M2 Pro, `al 0.52.0` @ `4345beae`, `spec` proofs active):** **3.05 GiB/s** hardware AES-128-GCM, **2.36 GiB/s** ChaCha20, **2.14 GiB/s** SHA-256, **3.57 GB/s** SIMD JSON scanning, **330 ns** ML-KEM-16 NTT, and **0.22 ms** zero-LLVM `--fast --target wasm32` builds.

See full live tables, hardware energy telemetry, and reproduction commands in [**`docs/BENCHMARKS.md`**](docs/BENCHMARKS.md) and [`Benchmarks/`](Benchmarks/).

---

## Documentation & Contributing

- **Docs:** [The `al` Book](https://g-cqd.github.io/al/book/01-get-started/) · [CLI Reference](https://g-cqd.github.io/al/reference/01-cli-reference/) · [Language Reference](https://g-cqd.github.io/al/reference/02-language-reference/) · [Standard Library](https://g-cqd.github.io/al/api/) · [Style Guide](docs/STYLE_GUIDE.md)
- **Verify locally:** `bash scripts/gate.sh` (bootstraps from `seed/`, runs Wheeler DDC, linter, tests, soundness, sanitizers, and benchmarks)
- **Project:** [`CONTRIBUTING.md`](CONTRIBUTING.md) · [`CHANGELOG.md`](CHANGELOG.md) · [`docs/SOUNDNESS_RECORD.md`](docs/SOUNDNESS_RECORD.md) · [`docs/THREAT_MODEL.md`](docs/THREAT_MODEL.md) · [`SECURITY.md`](SECURITY.md) · [MIT License](LICENSE)
