# `al`

[![CI](https://github.com/g-cqd/al/actions/workflows/ci.yml/badge.svg)](https://github.com/g-cqd/al/actions/workflows/ci.yml)
[![Benchmarks](https://github.com/g-cqd/al/actions/workflows/benchmarks.yml/badge.svg)](https://github.com/g-cqd/al/actions/workflows/benchmarks.yml)
[![Docs](https://github.com/g-cqd/al/actions/workflows/docs.yml/badge.svg)](https://g-cqd.github.io/al/)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

A self-hosted systems language with compile-time contract proofs, value ownership, explicit SIMD, and native codegen for ARM64, x86-64, x86, RISC-V, WebAssembly, and Metal.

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

al new myapp && cd myapp
al verify && al test && al build --release
```

Try a one-liner or single file without a project:

```sh
al -e 'IO.println("6 * 7 = \(6 * 7)")'
al format -i app.al && al lint app.al
al import-c header.h -o bindings.al
```

---

## Highlights

- **Compile-time safety without GC:** Value ownership, linear types, open-world borrowed `&any P` / `inout any P` + `Box<any P>` + `sealed protocol` (CT-6 existential ban), SAT/RUP `spec` + `spec { equiv(scalar) }` + `Faial`/`WarpDRF` GPU proofs, machine-code constant-time certification (`al cert-ct`), and 352-byte FIPS-SHA256 `SafetyManifest` (`--embed-manifest`).
- **Predictable memory & live seams:** Three buffer primitives (`Span<T>`, `OutputSpan<T>`, stack-first `Array<T>`), unified `std/io/stream.al` (`ByteReader`/`ByteWriter`), and first-class `seam mod` + `@seamState` / `@migrate(V1 -> V2)` (`al dev --hot`, 0-cycle `--freeze` release collapse, opt-in `--keep-seams` & signed `al ctl swap` DSU).
- **Portable performance:** First-class 128-bit/256-bit SIMD (`Simd2/4/8/16`), official ARM SME (`@target(sme)`), `--fast` native compiles, LLVM `-O3`/ThinLTO, and ISO C11 emission (`al emit-c`).
- **Batteries-included `std/`:** Verified (`proven mod`) modules covering slice-first `Span<u8>` encodings & text, constant-time cryptography (including FIPS 204/203 post-quantum), HTTP/QUIC/TLS, JSON/Protobuf/TOML/YAML, OS sandboxing, actors, ML inference, and graphics.
- **Cross-platform & Component Model targets:** ARM64 (macOS, iOS, Linux, SME), x86-64 (AVX2/AVX-512/Zen 4/5), x86, RISC-V (`RV64GC` + `RVV 1.0`), WebAssembly Component Model (`@export("wit")`, `import wit`, `al bundle --wasm`), Metal AIR, and `ci-plan/v1` DAG CI (`docs/ci/dag-ci.yml`).

---

## Benchmarks

`al` matches or beats C, C++, Rust, Zig, Swift, and Blood on systems workloads while keeping `spec` proofs active (Apple M2 Pro, `al 0.52.0` @ `4345beae`): **3.05 GiB/s** hardware AES-128-GCM, **2.36 GiB/s** ChaCha20, **2.14 GiB/s** SHA-256, **3.57 GB/s** SIMD JSON scanning, **330 ns** ML-KEM-16 NTT, **95 ms** full 281-file compiler `al verify` (`466` RUP proofs), and **0.22 ms** zero-LLVM `--fast --target wasm32` builds.

See full live tables, hardware energy telemetry, and reproduction commands in [**`docs/BENCHMARKS.md`**](docs/BENCHMARKS.md) and [`Benchmarks/`](Benchmarks/).

---

## Documentation & Contributing

- **Docs:** [The `al` Book](https://g-cqd.github.io/al/book/01-get-started/) · [CLI Reference](https://g-cqd.github.io/al/reference/01-cli-reference/) · [Language Reference](https://g-cqd.github.io/al/reference/02-language-reference/) · [Standard Library](https://g-cqd.github.io/al/api/) · [Style Guide](docs/STYLE_GUIDE.md)
- **Verify locally:** `bash scripts/gate.sh` (bootstraps from `seed/`, runs Wheeler DDC, linter, tests, soundness, sanitizers, and benchmarks)
- **Project:** [`CONTRIBUTING.md`](CONTRIBUTING.md) · [`CHANGELOG.md`](CHANGELOG.md) · [`docs/SOUNDNESS_RECORD.md`](docs/SOUNDNESS_RECORD.md) · [`docs/THREAT_MODEL.md`](docs/THREAT_MODEL.md) · [`SECURITY.md`](SECURITY.md) · [MIT License](LICENSE)
