---
title: "Systems, SIMD & Multi-Target"
summary: "Unsafe effect boundaries, UnsafeRawBuffer, hardware SIMD (Simd2/4/16), constant-time crypto, Target facts, --all-targets, and LLVM/Metal/WASM/C11 backends."
order: 9
part: "Systems & Multi-Target"
---

`al` gives you direct control over hardware memory layout, SIMD vector lanes, OS frameworks, and multi-target compilation — while isolating low-level primitives behind explicit effect contracts so safe application code stays auditable.

## Isolating `unsafe` with `spec { effects unsafe }`

Raw memory operations (`UnsafeRawBuffer.alloc`, `UnsafeRawBuffer.load`, `UnsafeRawBuffer.store`, `UnsafeRawBuffer.free`), C/POSIX FFI (`native fun`), and arbitrary Objective-C selector dispatch require `spec { effects unsafe }`:

```al
pub linear struct ByteSlab {
    let base: u64
    pub let size: usize

    pub init(size: usize) spec { effects unsafe } {
        let cap: usize = size == 0 ? 64 : size
        Self(base: UnsafeRawBuffer.alloc(bytes: cap as u64), size: cap)
    }

    pub fun readU8(self, at index: usize) -> u8 spec { effects unsafe } {
        if self.base == 0 || index >= self.size { return 0 }
        UnsafeRawBuffer.load<u8>(self.base, at: index as u64)
    }

    pub fun release(move self) spec { effects unsafe } {
        if self.base != 0 { UnsafeRawBuffer.free(self.base) }
    }
}
```

Safe callers cannot accidentally invoke `effects unsafe` functions; the compiler enforces the boundary statically and lets you wrap verified unsafe kernels inside clean, safe `linear struct` abstractions.

## Hardware SIMD (`Simd2`, `Simd4`, `Simd16`)

`al` includes portable SIMD types (`al.std.intrinsics.simd` and `al.std.math.simd`) that lower directly to ARM64 NEON, x86_64 SSE/AVX, and WASM SIMD instructions:

- **`Simd16<u8>`** — 16-lane byte scanning (used in `ByteScan`, UTF-8 validation, Base64, and HTTP header parsing).
- **`Simd4<f32>`** / **`Simd2<f64>`** — 4-lane single-precision and 2-lane double-precision vector math for graphics, SDF rendering, and physics.

```al
use al.std.intrinsics.simd

pub fun blendRGBA(_ a: Simd4<f32>, _ b: Simd4<f32>, alpha: f32) -> Simd4<f32> {
    let t: Simd4<f32> = Simd4<f32>.splat(alpha)
    let inv: Simd4<f32> = Simd4<f32>.splat(1.0 - alpha)
    a * inv + b * t
}
```

## Constant-Time Cryptography (`effects constant_time`)

Cryptographic modules (`std/crypto/`) declare `effects constant_time` and use `ConstantTime` primitives (`ConstantTime.equals`, `ConstantTime.select`, `ConstantTime.barrier`) so secret comparisons and key zeroization resist timing side channels and dead-store elimination. Verify strict compliance with:

```sh
al audit std/crypto/ --strict-ct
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

```al
pub struct PlatformCaps {
    pub static let isApple: bool = Target.os != .linux
    pub static let isMacOS: bool = Target.os == .macOS

    pub fun rtldDefault() -> u64 {
        switch Target.os {
            case .macOS { 0xFFFF_FFFF_FFFF_FFFE }
            case .iOS { 0xFFFF_FFFF_FFFF_FFFE }
            case .linux { 0 }
        }
    }
}
```

Check all four primary targets (`macos/arm64`, `ios/arm64`, `ios/arm64-simulator`, `linux/x86_64`) in a single command:

```sh
al check --all-targets std/ui/dsl/kit_bridge.al
```

## Multi-Backend Compilation

| `--target` | Output | Primary Use Case |
| --- | --- | --- |
| `llvm` / `llvm-linux` / `llvm-ios` / `llvm-ios-sim` | LLVM IR (`.ll`) | Maximum optimization, link with `clang`, TSan, Apple/Linux frameworks |
| `macho` / `elf` | Native object / executable | Direct native codegen without LLVM |
| `arm64` / `x86_64` | Native assembly / machine code | Low-level inspection and kernel targets |
| `wasm` | WebAssembly (`.wasm`) | Browser, edge workers, sandboxed plugins |
| `c` | Portable C11 (`.c`) | Bootstrapping, embedded toolchains, C interop |
| `metal-air` / `metallib` / `agx2` / `agx3` | Apple GPU shaders | Metal compute and graphics pipelines |
| `ane-mil` / `ane-hwx` | Apple Neural Engine MIL | Hardware ML acceleration on Apple Silicon |

Pin minimum deployment OS versions on Darwin/Linux builds with `--min-os`:

```sh
al build src/app.al --target llvm --min-os macos=15.0 -o build/app.ll
al build src/app.al --target llvm-linux --min-os linux=6.0 -o build/app_linux.ll
```

Next: [Packages, Testing & Documentation](/book/10-packages-testing-and-docs).
