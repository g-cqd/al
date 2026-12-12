# SIMD, Constant-Time & WebAssembly · al

> Write one scalar reference and specialize NEON, AVX2, and WASM SIMD128 with proven equivalence, honest constant-time, and WIT components.

[Retour](https://g-cqd.github.io/al/fr/guides)

[Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Navigation

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Sur cette page

1. [One Scalar Reference + Proven neon, avx2 & wasm128](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm#one-scalar-reference-proven-neon-avx2-wasm128)
2. [Constant-Time Secrets & Honest WASM Guarantees](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm#constant-time-secrets-honest-wasm-guarantees)
3. [Wire Layouts & WebAssembly Components (wit)](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm#wire-layouts-webassembly-components-wit)
4. [First-Class 128-bit SIMD (Simd2, Simd4, Simd16) & Apple Silicon Metal GPU](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm#first-class-128-bit-simd-simd2-simd4-simd16-apple-silicon-metal-gpu)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [Guides](https://g-cqd.github.io/al/fr/guides)
3. SIMD, Constant-Time & WebAssembly

Performance & Security · 5 min de lecture

## SIMD, Constant-Time & WebAssembly

Write one scalar reference and specialize NEON, AVX2, and WASM SIMD128 with proven equivalence, honest constant-time, and WIT components.

Normal code handles one byte at a time. **SIMD** (Single Instruction, Multiple Data) processes **16 or 32 bytes in a single CPU or WebAssembly instruction**.

`al` includes two built-in namespaces:
- **`simd.*`** — portable vector operations (`Vec<N, T>`, `simd.splat`, `simd.any`, `simd.reduce_or`).
- **`isa.<arch>.*`** — direct, bounds-safe hardware intrinsics for `neon`, `avx2`, `avx512`, `amx`, `metal`, and `wasm128`.

## One Scalar Reference + Proven `neon`, `avx2` & `wasm128`

Write `target(scalar)` once, then attach hardware specializations with `proves equiv(self, find_stop@scalar)`. The compiler generates automatic CPUID/IFUNC dispatch on native targets and proves every vector load stays strictly inside `[0, buf.len)`:

```al
proven mod aemi.kernels.scan

// 1. Simple portable reference (1 byte per iteration)
target(scalar)
pub fun find_stop(
    _ buf: Span<u8>,
    matching pred: #fun(u8) -> bool,
) -> usize
spec {
    effects total
    ensures result <= buf.len
    ensures forall k in 0..result: !pred(buf[k])
    ensures result == buf.len || pred(buf[result])
} {
    for i in 0..buf.len
        invariant forall k in 0..i: !pred(buf[k])
        limit buf.len - i
    {
        if pred(buf[i]) { return i }
    }
    buf.len
}

// 2. ARM64 / Apple Silicon NEON (16 bytes/step, narrowing 4-bit movemask)
target(neon)
pub fun find_stop(
    _ buf: Span<u8>,
    matching pred: #fun(u8) -> bool,
    using classify: #fun(Vec<16, u8>) -> Vec<16, u8>,
) -> usize
spec {
    effects  total
    proves   equiv(self, find_stop@scalar)
    requires forall v: Vec<16, u8>, k in 0..16: (classify(v)[k] == 0xFF) == pred(v[k])
} {
    if buf.len < 16 { return find_stop@scalar(buf, matching: pred) }

    let head = isa.neon.vshrn4(classify(buf.load_vec<16>(at: 0)))
    if head != 0 { return (head.trailing_zeros() >> 2) as usize }

    var i: usize = 16
    for i + 16 <= buf.len
        invariant forall k in 0..i: !pred(buf[k])
        limit buf.len - i
    {
        let bits = isa.neon.vshrn4(classify(buf.load_vec<16>(at: i)))
        if bits != 0 { return i + ((bits.trailing_zeros() >> 2) as usize) }
        i += 16
    }

    let tail = buf.len - 16
    let bits = isa.neon.vshrn4(classify(buf.load_vec<16>(at: tail)))
    if bits != 0 { tail + ((bits.trailing_zeros() >> 2) as usize) } else { buf.len }
}

// 3. x86-64 AVX2 (32 bytes/step, native `pmovmskb`)
target(avx2)
pub fun find_stop(
    _ buf: Span<u8>,
    matching pred: #fun(u8) -> bool,
    using classify: #fun(Vec<32, u8>) -> Vec<32, u8>,
) -> usize
spec {
    effects  total
    proves   equiv(self, find_stop@scalar)
    requires forall v: Vec<32, u8>, k in 0..32: (classify(v)[k] == 0xFF) == pred(v[k])
} {
    if buf.len < 32 { return find_stop@scalar(buf, matching: pred) }

    var i: usize = 0
    for i + 32 <= buf.len
        invariant forall k in 0..i: !pred(buf[k])
        limit buf.len - i
    {
        let mask = isa.avx2.movemask_epi8(classify(buf.load_vec<32>(at: i)))
        if mask != 0 { return i + (mask.trailing_zeros() as usize) }
        i += 32
    }

    let tail = buf.len - 32
    let mask = isa.avx2.movemask_epi8(classify(buf.load_vec<32>(at: tail)))
    if mask != 0 { tail + (mask.trailing_zeros() as usize) } else { buf.len }
}

// 4. WebAssembly SIMD128 (16 bytes/step, native `i8x16.bitmask`)
target(wasm128)
pub fun find_stop(
    _ buf: Span<u8>,
    matching pred: #fun(u8) -> bool,
    using classify: #fun(Vec<16, u8>) -> Vec<16, u8>,
) -> usize
spec {
    effects  total
    proves   equiv(self, find_stop@scalar)
    requires forall v: Vec<16, u8>, k in 0..16: (classify(v)[k] == 0xFF) == pred(v[k])
} {
    if buf.len < 16 { return find_stop@scalar(buf, matching: pred) }

    var i: usize = 0
    for i + 16 <= buf.len
        invariant forall k in 0..i: !pred(buf[k])
        limit buf.len - i
    {
        let mask = isa.wasm128.i8x16_bitmask(classify(buf.load_vec<16>(at: i)))
        if mask != 0 { return i + (mask.trailing_zeros() as usize) }
        i += 16
    }

    let tail = buf.len - 16
    let mask = isa.wasm128.i8x16_bitmask(classify(buf.load_vec<16>(at: tail)))
    if mask != 0 { tail + (mask.trailing_zeros() as usize) } else { buf.len }
}
```

## Constant-Time Secrets & Honest WASM Guarantees

If comparing two secret tokens stops at the first mismatch, timing differences leak secret bytes. `secret` types + `effects constant_time` forbid secret branches, secret indexing, and variable-time division:

- On **native ARM64 / x86-64**, `sealed` modules emit **`.speculative_native`** code (branchless `csel`/`cmov` + Spectre Load Hardening + verified instruction selection).
- On **WebAssembly**, because the host JIT (V8, JSC, Wasmtime) controls native lowering, `sealed` honestly reports **`.sequential_wasm`** (branchless, index-free `.wasm` bytecode). Release gates can inspect `manifest.ct_guarantee` directly.

```al
sealed mod aemi.crypto.ct

pub fun ct_eq(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool
spec {
    effects  total, constant_time
    requires a.len == b.len
    // `reflect.declassify` is spec-only (erased at runtime)
    ensures  reflect.declassify(result) == (forall i in 0..a.len: a[i] == b[i])
} {
    var acc: secret Vec<16, u8> = simd.splat(0)
    var i: usize = 0
    for i + 16 <= a.len limit a.len - i {
        acc |= a.load_vec<16>(at: i) ^ b.load_vec<16>(at: i)
        i += 16
    }
    var diff: secret u8 = simd.reduce_or(acc)
    for i < a.len limit a.len - i {
        diff |= a[i] ^ b[i]
        i += 1
    }
    diff == 0
}
```

## Wire Layouts & WebAssembly Components (`wit`)

Zero-GC memory and explicit capability effects compile straight into tiny kilobyte `.wasm` components (WASI Preview 2):

```al
pub packed struct Http2FrameHeader {
    let length:    u24
    let kind:      u8
    let flags:     u8
    let reserved:  u1
    let stream_id: u31
}

pub export wit "aemi:json/scanner@0.1.0" {
    fun scan_structural(_ input: Span<u8>, mut out: Span<u32>) -> usize
    spec { effects total }
}
```

## First-Class 128-bit SIMD (`Simd2`, `Simd4`, `Simd16`) & Apple Silicon Metal GPU

- **Hardware SIMD (`stdlib/simd/simd.al`):** `Simd2<u64>` (NEON `UMULL.2D` + ARMv8.2 SHA3 `XAR` / `EOR3` + `EXT.16B`), `Simd4<u32>`, `Simd4<f32>` (`fma(b, c)` lowering to `@llvm.fma.v4f32` → NEON `FMLA.4S` / AVX2 `VFMADD231PS`), and `Simd16<u8>` (`all_zero` ASCII fast-path in `Utf8`).
- **Typed Linear Metal GPU Wrappers (`stdlib/gpu/device.al` & `stdlib/gpu/metal.al`):** `MetalDevice`, `MetalQueue`, `MetalPipeline`, `MetalBuffer` (`write_u32`/`read_u32`/`write_f32`/`read_f32`), and `MetalEncoder` (`dispatch_1d`/`dispatch_2d`) run live 1D vector addition (`1,048,576` elements), 2D tiled matrix addition, and 2D shared-memory tiled `f32` FMA GEMM directly on Apple Silicon `storageModeShared` Unified Memory via `objc_msgSend` with zero Swift bridge and typed `throws(MetalError)`.

[← Précédent Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection) [Suivant → Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [One Scalar Reference + Proven neon, avx2 & wasm128](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm#one-scalar-reference-proven-neon-avx2-wasm128)
2. [Constant-Time Secrets & Honest WASM Guarantees](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm#constant-time-secrets-honest-wasm-guarantees)
3. [Wire Layouts & WebAssembly Components (wit)](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm#wire-layouts-webassembly-components-wit)
4. [First-Class 128-bit SIMD (Simd2, Simd4, Simd16) & Apple Silicon Metal GPU](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm#first-class-128-bit-simd-simd2-simd4-simd16-apple-silicon-metal-gpu)
