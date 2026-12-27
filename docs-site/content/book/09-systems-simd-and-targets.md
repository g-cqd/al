---
title: "Systems, SIMD, Constant-Time Crypto & Targets"
summary: "Hardware PMULL/NEON SIMD, post-RA constant-time MACs, @export(C) + al bindgen, Target compile-time facts, and multi-target emission in VeriGate."
order: 13
part: "Concurrency & Systems"
---

When `VeriGate` drops down to the hardware layer, every low-level primitive stays typed, explicit, and auditable.

## Hardware SIMD, Constant-Time MACs, `@export("C")` & `Target` Facts

`al.std.intrinsics.simd` exposes portable hardware vectors (`Simd4<f32>`, `Simd4<u32>`, `Simd16<u8>`) and hardware carry-less multiplication (`Simd.clmul64` → ARM64 `pmull.1q`), all inside `proven mod`. Functions marked `effects constant_time` are audited post-register-allocation by `al cert-ct`, and `@export("C")` publishes a clean C ABI for `al build --shared` and `al bindgen`:

<!-- al:snippet docs/snippets/verigate_09_systems.al#systems_simd_ct -->
```al
proven mod verigate.systems

use al.std.intrinsics.simd

/// Hardware PMULL polynomial tag fold + NEON FMA EWMA latency blend.
pub fun foldHeaderTag(_ a: u64, _ b: u64) -> u64 {
    Bits.clmul64(a, b)
}

pub fun blendMetrics(_ prev: Simd4<f32>, _ sample: Simd4<f32>, alpha: f32) -> Simd4<f32> {
    let t: Simd4<f32> = Simd4<f32>.splat(alpha)
    let inv: Simd4<f32> = Simd4<f32>.splat(1.0 - alpha)
    sample.fma(t, prev.mul(inv))
}

/// Constant-time 64-bit authentication tag comparison (audited by `al cert-ct`).
pub fun constantTimeTagEqual(_ expected: u64, _ actual: u64) -> bool
spec {
    effects constant_time, no_alloc, no_recursion
} {
    (expected ^ actual) == 0
}

@export("C")
pub fun verigateProtocolVersion() -> u32 {
    1
}

pub struct PlatformCaps {
    pub static let isApple: bool = Target.os != .linux

    pub static fun rtldDefault() -> u64 {
        switch Target.os {
            case .macOS { 0xFFFF_FFFF_FFFF_FFFE }
            case .iOS { 0xFFFF_FFFF_FFFF_FFFE }
            case .linux { 0 }
        }
    }
}

test "VeriGate SIMD, constant-time tag, @export(C) & Target facts execute cleanly" {
    expect(foldHeaderTag(3, 3) == 5)
    let mid: Simd4<f32> = blendMetrics(Simd4<f32>.splat(2.0), Simd4<f32>.splat(6.0), alpha: 0.5)
    expect(mid.lane(0) == 4.0)
    expect(constantTimeTagEqual(0xDEAD_BEEF, 0xDEAD_BEEF))
    expect(!constantTimeTagEqual(0xDEAD_BEEF, 0xDEAD_BEEE))
    expect(verigateProtocolVersion() == 1)
    expect(PlatformCaps.rtldDefault() == 0xFFFF_FFFF_FFFF_FFFE || PlatformCaps.rtldDefault() == 0)
}
```

## 256-Bit `Simd8<f32>` & `Simd8<u32>` (AVX2, RVV 1.0, 2×NEON, `wasm32`)

`Simd8<f32>` (`<8 x float>`) and `Simd8<u32>` (`<8 x i32>`) lower directly to 256-bit AVX2 `%ymm` registers on `x86_64`, RVV 1.0 vector instructions (`vfmacc.vv`/`vfadd.vv`/`vadd.vv`) on `riscv64-rvv`, paired 128-bit NEON registers on `arm64`, and portable SIMD on `wasm32`:

```al
proven mod verigate.simd8

/// Fused 8-wide AXPY + horizontal sum portable across AVX2, RVV 1.0, ARM64 NEON, and wasm32.
pub fun axpySum8(_ a: Span<f32>, _ b: Span<f32>, scale: f32) -> f32
spec { effects no_alloc, no_recursion } {
    if a.count < 8 || b.count < 8 { return 0.0 }
    let va: Simd8<f32> = Simd8<f32>.load(a, 0)
    let vb: Simd8<f32> = Simd8<f32>.load(b, 0)
    let s: Simd8<f32> = Simd8<f32>.splat(scale)
    va.fma(s, vb).reduceAdd()
}

test "256-bit Simd8<f32> and Simd8<u32> operators and reductions work cleanly" {
    var a = Span<f32>(stack: 8)
    var b = Span<f32>(stack: 8)
    for i in 0..8 {
        a[i] = (i +% 1) as f32
        b[i] = 1.0
    }
    // sum(2 * (1..8) + 1) = 2*36 + 8 = 80.0
    expect(axpySum8(a, b, scale: 2.0) == 80.0)
    let u: Simd8<u32> = Simd8<u32>.make(1, 2, 3, 4, 5, 6, 7, 8)
    let v: Simd8<u32> = (u +% Simd8<u32>.splat(10)) ^ (u << 1)
    expect(v[0] == 9 && v[7] == 2)
}
```

On the cryptography side, `std/crypto/sha256.al` dispatches natively to ARMv8 SHA2 (`2.14 GiB/s` / `2.25 GB/s`) and x86-64 SHA-NI (`sha256rnds2`/`sha256msg1`/`sha256msg2`), `std/crypto/sha512.al` hits `1.46 GiB/s` on ARMv8.2 SHA-512, `std/crypto/chacha20.al` reaches `2.36 GiB/s` on ARM64 NEON while `std/crypto/chacha20_avx2.al` runs 256-bit `Simd8<u32>` 8-block (512 B SOA) ChaCha20 and `std/crypto/ml_dsa_ntt.al` / `std/crypto/ml_kem_ntt16.al` run 8-wide Montgomery NTT on AVX2 `%ymm` & RVV 1.0 (`330 ns` ML-KEM-16 NTT / `702 ns` ML-DSA NTT on Apple Silicon), and `std/crypto/aes_gcm.al` hits `3.05 GiB/s` on ARMv8 AES+PMULL while falling back automatically to constant-time zero-table **`AES128GCMScalar`** (`std/crypto/aes_gcm_scalar.al`) on `wasm32`, `riscv64`, and 32-bit `x86` so all **`100.0%`** of `std/` modules verify under both `al verify --auto` and `al check --target all --auto`.

## Controlled `unsafe`, Typed `*T` Pointers, `@target(...)` FFI Gating, Existential Streams & OS Sandboxing

Low-level memory allocations and C FFI are confined strictly to `unsafe { ... }` blocks or functions declaring `effects unsafe`. Prefer typed `*T` pointers (`.rawPtr`, `*p`, `p[i]`, `Span(ptr, count:)`, `unsafe { ptr[lo..hi] }`) over raw `u64` addresses, gate OS-specific bindings cleanly with composable `@target(posix)` / `@target(darwin)` / `@target(linux)` / `@target(sme)` / `@target(posix, ptr64)` modifiers on `extern "C" { ... }` blocks (used across `std/net/`, `std/io/`, and `std/crypto/csprng.al` so freestanding `wasm32` `.o` objects have **`0` POSIX undefined imports**, and checked by default via `al check` & `al verify`'s `--target all` single-pass TypeChef engine, with explicit `--target host` opt-in, CSV `--target a,b`, or `al.toml` `[package] targets`), emit matching headers with `--emit-header <out.h>`, and wrap allocations inside a `linear struct` (like `PacketLease` in Chapter 5) so callers remain safe. Build and test invocations can be confined under OS-enforced sandboxing (`--sandbox=strict|auto|off|loopback`) backed by `std/sandbox/` (macOS Seatbelt SBPL via `std/lisp/` and Linux Landlock LSM + seccomp-bpf).

For zero-allocation polymorphism across I/O and codecs, `al` provides **open-world 2-word borrowed fat pointers (`&any P` / `inout any P`)**, explicit heap-owning **`Box<any P>`**, and closed-world **`sealed protocol`** dispatch — paired with a fail-closed **CT-6 existential ban** rejecting dynamic `any P` dispatch inside `effects constant_time` functions. `std/io/stream.al` builds unified `ByteReader` / `ByteWriter` streaming (`SpanReader`, `OutputSpanWriter`, `StreamOps.copy`) directly on borrowed `inout any` protocols, alongside slice-first `Span<u8>` overloads across `std/encoding/` & `std/text/` and standardized `while` loops.

## Hybrid SIMD Equivalence, GPU Warp Verification, Live `seam mod` Hot Reload & WebAssembly Components

- **SIMD & GPU Proofs + `SafetyManifest`:** Vector kernels can carry **`spec { equiv(scalar) }`** verified by `al`'s hybrid 3-tier equivalence prover (Tier-1 lane algebraic, Tier-2 RUP `QF_BV`, Tier-3 differential), ARMv9 streaming matrix kernels gate cleanly under **`@target(sme)`**, Metal compute kernels undergo **`Faial`/`WarpDRF`** `simdgroup` data-race and collective uniformity verification, and `--embed-manifest` stamps a fixed **352-byte FIPS-SHA256 `SafetyManifest`** header (`AlCertBundle`) directly into release binaries.
- **First-Class `seam mod` Live Reload & Signed Production DSU:** Mark reloadable module boundaries with **`seam mod`** (and **`@seamState`** / **`@migrate(V1 -> V2)`** for schema-evolving state). Run `al dev --hot` for live `.dylib`/`.so` + `TpdeSeam` `MAP_JIT` hot-swapping with contract verification and automatic rollback, collapse seams to **0-cycle direct calls** in release via **`--freeze`**, or opt into **`--keep-seams`** + Ed25519-signed **`al ctl swap`** for audited production Dynamic Software Updating.
- **WebAssembly Component Model & WASI Preview 2:** Mark exports with **`@export("wit")`**, import host interfaces via bidirectional **`import wit`**, generate WIT/JS bindings with **`al ffi bindgen --wit|--js`**, and package native zero-dependency Component Model binaries (`wasm-tools` validated) via **`al bundle --wasm`**.

## Multi-Target, Shared Library Emission & Live Multi-Arch CI

| Command | Output | Use Case |
| --- | --- | --- |
| `al check --auto src/main.al` | Default `--target all` diagnostics (`--target host` opt-in) | Single-pass multi-target & `E0419`/`E0420` FFI/arch verification (incl. `@target(sme)`) |
| `al ci plan --format ci-plan-v1` / `al ci --emit-matrix` | `ci-plan/v1` JSON (`docs/ci/dag-ci.yml`) & 9-target matrix JSON | Live execution CI across **macOS ARM64**, **Linux x86-64**, **Linux ARM64**, **`i686` 32-bit `x86`**, **`RISC-V 64/RVV 1.0`**, and **`wasm32` (Node, Deno, Bun)** |
| `al pipeline [name] [--manifest al.toml] [--dry-run] [--json] [--no-cache]` | Wave-scheduled DAG execution with SHA-256 step cache (`[CACHED]` `< 1 ms`) | Declarative `[pipeline.*]` / `[step.*]` (`cache = true`, `inputs = [...]`) CI & release workflows |
| `al dev --hot src/seam.al` / `al ctl swap <target> <patch.dylib> --sig <alcert>` | Live hot-reloadable `.dylib`/`.so` or signed production DSU swap | `seam mod` + `@seamState`/`@migrate(V1 -> V2)` hot-reload (`--freeze` = 0-cycle release; `--keep-seams` = signed DSU) |
| `al build --auto -O3 --embed-manifest src/main.al -o verigate` | Native executable + 352B FIPS-SHA256 `SafetyManifest` | Production gateway binary with embedded proof manifest |
| `al build --fast --auto src/main.al -o verigate` | Native executable via multi-arch zero-LLVM TPDE | Sub-50 ms edit-compile dev builds (`arm64`/`x86_64`/`riscv64`) |
| `al build --lto=thin --auto -O3 src/main.al -o verigate` | ThinLTO compact executable | `-50%` smaller `__text` footprint |
| `al build-obj --emit-bc -O3 src/lib.al -o lib.bc` | LLVM ThinLTO bitcode | Cross-language zero-call-overhead C++↔`al` ThinLTO inlining |
| `al build --shared --auto -O3 src/lib.al -o libverigate.dylib` | Dynamic shared library (`.dylib` / `.so`) | C & Python `ctypes` FFI consumers (up to 24 `@export("C")` params) |
| `al ffi bindgen --c-header --swift --python --wit --js src/lib.al` | `.h`, Swift 6, Python, WIT & JS host glue | Auto-generated wrappers for `@export("C")` & `@export("wit")` |
| `al bundle --wasm src/lib.al -o dist` | Native zero-dep WebAssembly Component Model package | `wasm-tools`-validated WASI Preview 2 component (`@export("wit")` & `import wit`) |
| `al build-obj --target x86_64 src/main.al -o verigate.o` | Linux x86-64 ELF (`x86_64`, `x86_64-avx512`, `x86_64-zen4`, `x86_64-zen5`) | Cross-compilation for Intel/AMD AVX2 & AVX-512 |
| `al build-obj --target x86 src/main.al -o verigate.o` | Linux 32-bit `i686` ELF object | 32-bit x86 (`pointerBits = 32`) cross-compilation |
| `al build-obj --target riscv64-rvv src/main.al -o verigate.o` | Linux RISC-V 64 ELF (`riscv64`, `riscv64-rvv`) | RV64GC + `Zbb`/`Zbc`/`Zicond` + RVV vector emission |
| `al build-obj --target wasm32 src/main.al -o verigate.o` | WebAssembly (`+simd128`) object | Browser & edge sandboxes (`0` POSIX imports) |
| `al build-obj --target metal-air src/kernel.al -o kernel.air` | Metal AIR 2.6 IR (`Faial`/`WarpDRF` verified) | Apple GPU compute kernels |
| `al emit-c src/main.al -o verigate.c` | Portable ANSI C11 (`7/7` differential parity with LLVM `-O2`: `while`/`while let`, nested lvalues, hygienic macros, `_Generic` primitive properties) | Bootstrapping & Wheeler DDC |
