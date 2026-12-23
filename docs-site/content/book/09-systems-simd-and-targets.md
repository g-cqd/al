---
title: "Systems, SIMD & Multi-Target"
summary: "Unsafe effect boundaries, UnsafeRawBuffer, hardware SIMD (Simd2/4/16), constant-time crypto, Target facts, and ARM64/x86-64/WASM32/C11 backends."
order: 9
part: "Systems & Multi-Target"
---

`al` gives you direct control over hardware memory layout, SIMD vector lanes, OS frameworks, and multi-target compilation — while isolating low-level primitives behind explicit effect contracts so safe application code stays auditable.

## Isolating `unsafe` with `spec { effects unsafe }`

Raw memory operations (`UnsafeRawBuffer.alloc`, `UnsafeRawBuffer.load`, `UnsafeRawBuffer.store`, `UnsafeRawBuffer.free`), C/POSIX FFI (`native fun`), and arbitrary Objective-C selector dispatch require `spec { effects unsafe }`:

<!-- al:snippet docs/snippets/book_09_systems.al#byte_slab -->
```al
pub linear struct ByteSlab {
    let base: u64
    pub let size: usize

    pub init(size: usize) spec { effects unsafe } {
        let cap: usize = size == 0 ? 64 : size
        Self(base: UnsafeRawBuffer.alloc(bytes: cap as u64), size: cap)
    }

    pub fun readU8(at index: usize) -> u8 spec { effects unsafe } {
        if self.base == 0 || index >= self.size { return 0 }
        UnsafeRawBuffer.load<u8>(self.base, at: index as u64)
    }

    pub consuming fun release() spec { effects unsafe } {
        if self.base != 0 { UnsafeRawBuffer.free(self.base) }
    }
}
```

Safe callers cannot accidentally invoke `effects unsafe` functions; the compiler enforces the boundary statically and lets you wrap verified unsafe kernels inside clean, safe `linear struct` abstractions.

## Hardware SIMD (`Simd2`, `Simd4`, `Simd16`)

`al` includes portable SIMD types (`al.std.intrinsics.simd` and `al.std.math.simd`) that lower directly to ARM64 NEON, x86_64 SSE/AVX, and WASM SIMD instructions:

- **`Simd16<u8>`** — 16-lane byte scanning (used in `ByteScan`, UTF-8 validation, Base64, and HTTP header parsing).
- **`Simd4<f32>`** / **`Simd2<f64>`** — 4-lane single-precision and 2-lane double-precision vector math for graphics, SDF rendering, and physics.

<!-- al:snippet docs/snippets/book_09_systems.al#simd_blend -->
```al
use al.std.intrinsics.simd

pub fun blendRGBA(_ a: Simd4<f32>, _ b: Simd4<f32>, alpha: f32) -> Simd4<f32> {
    let t: Simd4<f32> = Simd4<f32>.splat(alpha)
    let inv: Simd4<f32> = Simd4<f32>.splat(1.0 - alpha)
    b.fma(t, a.mul(inv))
}
```

## Constant-Time Cryptography (`effects constant_time`)

Cryptographic modules (`std/crypto/`) declare `effects constant_time` and use `ConstantTime` primitives (`ConstantTime.equals`, `ConstantTime.select`, `ConstantTime.wipe`, `ConstantTime.barrier`) so secret comparisons and key zeroization resist timing side channels and dead-store elimination. Verify emitted machine code after LLVM register allocation with:

```sh
al build-obj -O3 --cert-ct --split-secrets-dmp --auto std/crypto/sha256.al -o build/sha256.o
al cert-ct build/sha256.o
```

## Compile-Time Platform Selection (`Target` Facts)

Instead of a C preprocessor, `al` exposes compile-time target facts that are type-checked on every branch and folded away before code generation — guaranteeing OS-specific calls (like AppKit/Metal on macOS) emit **zero** unresolved symbols on Linux:

| Fact | Values | Example |
| --- | --- | --- |
| `Target.os` | `.macOS`, `.iOS`, `.linux` | `switch Target.os { case .macOS { ... } case .iOS { ... } case .linux { ... } }` |
| `Target.arch` | `.arm64`, `.x86_64`, `.wasm32` | `if Target.arch == .arm64 { ... }` |
| `Target.pointerBits` | `64`, `32` | `Target.pointerBits == 64` |
| `Target.isDebug` | `true`, `false` | `if Target.isDebug { ... }` |

Define reusable capability flags with `static let` boolean constants — the compiler folds `if isApple { ... }` at compile time just like direct `Target.os` checks:

<!-- al:snippet docs/snippets/book_09_systems.al#platform_caps -->
```al
pub struct PlatformCaps {
    pub static let isApple: bool = Target.os != .linux
    pub static let isMacOS: bool = Target.os == .macOS

    pub static fun rtldDefault() -> u64 {
        switch Target.os {
            case .macOS { 0xFFFF_FFFF_FFFF_FFFE }
            case .iOS { 0xFFFF_FFFF_FFFF_FFFE }
            case .linux { 0 }
        }
    }
}
```

## Multi-Backend Compilation

| Command / `--target` | Output | Primary Use Case |
| --- | --- | --- |
| `al build -O3 <file.al> -o <bin>` | Native host ARM64 executable | Zero-text `LLVMBuild*` + `ld_prime` release builds |
| `al build-obj --target x86_64 <file.al> -o <out.o>` | Linux `x86_64` ELF object | Cross-target `x86-64-v3` server/Linux builds |
| `al build-obj --target wasm32 <file.al> -o <out.o>` | WebAssembly object | Portable WASM32 (`+simd128`) targets |
| `al build-obj --target metal-air <file.al> -o <out.air>` | Metal AIR 2.6 IR | Apple GPU compute shaders (`std/compiler/metal_emit.al`) |
| `al build --shared <file.al> -o <lib.dylib\|.so>` | Dynamic shared library | C / Python `ctypes` FFI consumers |
| `al emit-llvm <file.al> -o <out.ll>` | Textual LLVM IR (`.ll`) | IR inspection and custom LLVM toolchains |
| `al emit-c <file.al> -o <out.c>` | Portable ANSI C11 (`.c`) | Bootstrapping, Wheeler DDC, and C interop |
