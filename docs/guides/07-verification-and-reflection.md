# Contracts, Proofs & Reflection · al

> Verify bounds, overflow, 32-bit-portable usize, module policies (draft/safe/proven/sealed), and compile/runtime reflect.* manifests.

[Back](https://g-cqd.github.io/al/guides)

[Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

Navigation

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

On this page

1. [Your First spec Block](https://g-cqd.github.io/al/guides/07-verification-and-reflection#your-first-spec-block)
2. [Portable usize Verification (arm64 + wasm32)](https://g-cqd.github.io/al/guides/07-verification-and-reflection#portable-usize-verification-arm64-wasm32)
3. [Module Safety Policies](https://g-cqd.github.io/al/guides/07-verification-and-reflection#module-safety-policies)
4. [Safety Reflection (reflect.\*)](https://g-cqd.github.io/al/guides/07-verification-and-reflection#safety-reflection-reflect)

1. [Home](https://g-cqd.github.io/al/)
2. [Guides](https://g-cqd.github.io/al/guides)
3. Contracts, Proofs & Reflection

Assurance · 3 min read

## Contracts, Proofs & Reflection

Verify bounds, overflow, 32-bit-portable usize, module policies (draft/safe/proven/sealed), and compile/runtime reflect.\* manifests.

In most languages, you write comments like `// index must be < len` and hope every caller remembers. In `al`, you write those rules inside `spec { ... }` and **the compiler proves them before your program ever runs**.

## Your First `spec` Block

A `spec { ... }` block sits right before a function's `{ ... }` body:

- `effects`: what the function is allowed to do (`total` = pure, fast, never traps, never allocates).
- `requires`: what the caller must guarantee before calling.
- `ensures`: what the function promises to return (`result` names the return value).
- `invariant` & `limit`: what stays true on every loop step and why the loop must finish.

```al
proven mod app.search

/// Verified binary search: proven never to overflow `(lo + hi) / 2`,
/// never to read out of bounds, and always to terminate — on both 64-bit native & wasm32!
pub fun binary_search(_ sorted: Span<i32>, for target: i32) -> usize?
spec {
    effects  total
    requires forall i in 1..sorted.len: sorted[i - 1] <= sorted[i]
    ensures  switch result {
        case .some(let idx) { idx < sorted.len && sorted[idx] == target }
        case .none          { forall k in 0..sorted.len: sorted[k] != target }
    }
} {
    var lo: usize = 0
    var hi: usize = sorted.len

    for lo < hi
        invariant lo <= hi && hi <= sorted.len
        limit hi - lo
    {
        let mid = lo + ((hi - lo) >> 1) // overflow-free midpoint
        if sorted[mid] < target {
            lo = mid + 1
        } else if sorted[mid] > target {
            hi = mid
        } else {
            return .some(mid)
        }
    }
    .none
}
```

### Who checks a `requires`

A function proven under its `requires` may drop the bounds checks that precondition makes redundant, so every
call must satisfy it. Who checks that depends on where the call is:

| Call site | What happens |
|---|---|
| in a verified function | the verifier proves the `requires` at the call |
| in an unverified function of a `safe` or `draft` module | the compiler checks the `requires` at the call and traps if it fails |
| in an unverified function of a `proven` module | `al verify` fails: `unverified precondition: the call to 'f' ...` |
| in an `effects unsafe` function, outside `unsafe { }` | same as an unverified function: trapped below `proven`, a verify error in `proven` |
| inside an `unsafe { }` block | trapped at run time (also in `proven` modules); the verifier does not look inside |
| in a `constant_time` function | not checked (a run-time check would branch on the data) |
| C or other foreign code calling the function directly | not checked: no al call site exists |

The run-time check is a comparison and a branch at each call whose result the compiler cannot already prove.
Calls with constant arguments (for example `BigEndian.fits(offset, 2, length)` against `requires count <= 8`)
cost nothing. No call site is exempt from it except `constant_time` code.

Likewise, a function the verifier cannot model (for example, one whose receiver has a nested-struct field) that
declares an `ensures` fails `al verify` in `safe` and `proven` modules ("unverified contract"), because nothing
would check the `ensures`.

### Portable `usize` Verification (`arm64` + `wasm32`)

Because `al` targets 32-bit WebAssembly (`wasm32`) and 64-bit native CPUs equally, portable modules verify every `usize` calculation against **32-bit worst-case bounds (`0 ..< 2^32`)** — so a proof that passes on macOS can never overflow on `wasm32`. Use `u64` explicitly for >4 GB file sizes or counters.

## Module Safety Policies

Normal modules need no prefix at all — `safe` is always on by default, and any `spec` block you write is always checked:

| Module Header | What the Compiler Enforces | Typical Use |
| --- | --- | --- |
| `draft mod ...` | Fast prototyping: runtime checks instead of compile-time proofs | Sketches, experiments |
| `mod ...` *(default = `safe`)* | No out-of-bounds reads, no overflows, no div-by-zero, bounded loops, linear cleanup, plus every `spec` you write | Everyday apps & libraries |
| `proven mod ...` | Requires every `pub fun` to carry a verified `spec` & proof kernel receipt | Parsers, kernels, filesystems |
| `sealed mod ...` | `proven` + zero `unsafe` allowed + `constant_time` verified | Cryptography, proof kernels |

## Safety Reflection (`reflect.*`)

Every compiled module embeds a signed `SafetyManifest` recording its policy, effects, layout bits, proof receipt, and constant-time guarantee (`.speculative_native` on ARM64/x86-64 vs `.sequential_wasm` on WebAssembly).

Note that `reflect.declassify(...)` is **strictly spec/proof-only** (erased at runtime) so runtime code can never bypass `secret` protection silently.

```al
pub packed struct Http2FrameHeader {
    let length:    u24
    let kind:      u8
    let flags:     u8
    let reserved:  u1
    let stream_id: u31
}

pub enum PatchErr {
    case invalid_image
    case insufficient_proof
    case unauthorized_effect
    case invalid_signature
}

// 1. Post-verify compile-time release gate (read-only Phase 2 `#` block):
#{
    assert(reflect.policy(aemi.crypto.ct.ct_eq) == .sealed)
    assert(!reflect.effects(app.search.binary_search).contains(.unsafe))
    assert(reflect.layout(Http2FrameHeader).bits == 72)
}

// 2. Runtime admission gate before loading a live seam patch or plugin:
pub fun admit_patch(
    _ img: RawSeamImage,
    cap: HotPatchCap,
) -> SeamHandle
spec {
    effects io<HotPatchCap>, throws(PatchErr)
} {
    let manifest = reflect.manifest(img) catch _ { return .err(.invalid_image) }
    if manifest.policy < .proven { return .err(.insufficient_proof) }
    if manifest.effects.contains(.unsafe) { return .err(.unauthorized_effect) }
    if !manifest.verify_kernel_receipt() { return .err(.invalid_signature) }
    runtime.swap_seam_epoch(img, cap: cap)
}
```

[← Previous KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls) [Next → SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [Your First spec Block](https://g-cqd.github.io/al/guides/07-verification-and-reflection#your-first-spec-block)
2. [Portable usize Verification (arm64 + wasm32)](https://g-cqd.github.io/al/guides/07-verification-and-reflection#portable-usize-verification-arm64-wasm32)
3. [Module Safety Policies](https://g-cqd.github.io/al/guides/07-verification-and-reflection#module-safety-policies)
4. [Safety Reflection (reflect.\*)](https://g-cqd.github.io/al/guides/07-verification-and-reflection#safety-reflection-reflect)
