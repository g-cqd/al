---
title: "Get Started"
summary: "Bootstrap the al compiler from its C11 seed, scaffold projects with al init templates, verify your first VeriGate gateway module, and run tests natively."
order: 1
part: "Getting Started"
---

Welcome to **The `al` Book**. Across all ten chapters, you will build **`VeriGate`** — a zero-trust, formally verified packet and telemetry gateway — starting from a single packet header check and finishing with SIMD header folding, constant-time authentication tags, actor-isolated rate limiters, and deterministic property-based tests.

`al` is a compiled, self-hosted systems programming language (20 hard keywords) that combines Swift-like readability, zero-cost LLVM native code generation, linear ownership without a garbage collector, and built-in formal verification (`al verify`).

## Prerequisites

Bootstrapping `al` requires **zero Swift and zero external build plugins** — only a POSIX C11 compiler (`cc` / `clang`), `gzip`, and LLVM:

- **macOS (Apple Silicon / ARM64):** Xcode Command Line Tools (`clang`) + Homebrew `llvm@23` (`brew install llvm`)
- **Linux (Ubuntu 24.04 x86-64):** `clang`, `llvm-18-dev`, `lld-18`

## Build & Verify Your Toolchain

Bootstrap the 100% `al` Stage-2 compiler directly from the verified ANSI C11 seed (`seed/al_seed.c.gz`) or install into `~/.local`:

```sh
git clone https://github.com/g-cqd/al.git
cd al
bash seed/bootstrap.sh build/al
./build/al version --json
./build/al doctor --json
```

The bootstrap compiles `seed/al_seed.c.gz` into a Stage-1 compiler, rebuilds the `al` compiler from `compiler/` into Stage-2 (`build/al`), and verifies fixed-point stability. `al doctor --json` checks the stdlib root, `libLLVM`, native linker, platform SDK, and any active `al.toml` `[link]` settings. To run the 3-compiler Wheeler Diverse Double-Compiling verification (`Apple Clang == LLVM Clang == GCC == Stage-2`), run `bash seed/verify_ddc.sh`.

## Scaffold a Project with `al init`

`al` ships 5 verified starter templates out of the box (`--bin`, `--lib`, `--ui`, `--cli`, and `--wasm`):

```sh
al init --list                 # Inspect all 5 built-in starter templates
al init my-app                 # Verified binary entry point (--bin default)
al init my-lib --lib           # Verified library module with RUP-proven spec
al init my-ui --ui             # Apple-native .system GPU Metal UI app
al init my-cli --cli           # Zero-dependency CLI tool with CommandHelp
al init my-wasm --wasm         # Zero-alloc WebAssembly32 module (--target wasm32)
```

## Your First `VeriGate` Program

Create `src/start.al` with `PacketHeader` and a `main()` entry point:

<!-- al:snippet docs/snippets/verigate_01_start.al#packet_header -->
```al
mod verigate.start

pub struct PacketHeader {
    pub let version: u8
    pub let payloadBytes: i32
}

/// Returns the larger of two payload sizes.
pub fun largerPayload(_ a: i32, _ b: i32) -> i32 {
    a >= b ? a : b
}

pub fun main() -> i32 {
    let hdr = PacketHeader(version: 1, payloadBytes: largerPayload(256, 1024))
    hdr.payloadBytes == 1024 ? 0 : 1
}
```

Check, build, and run it directly:

```sh
al check src/start.al
al build src/start.al -o verigate-start && ./verigate-start
```

## Run Built-in Tests

`al` has first-class `test` and `suite` blocks compiled and executed natively via ORC LLJIT:

<!-- al:snippet docs/snippets/verigate_01_start.al#packet_test -->
```al
pub fun maxBurst(_ a: i32, _ b: i32) -> i32 {
    a >= b ? a : b
}

test "VeriGate picks the greater burst size" {
    expect(maxBurst(256, 1024) == 1024)
    expect(maxBurst(4096, 512) == 4096)
}
```

```sh
al test src/start.al
```

## Add Your First Formal Proof

Upgrade the module policy to `proven mod` and attach a `spec` contract to `VeriGate`'s payload budget clamp:

<!-- al:snippet docs/snippets/verigate_01_budget.al#clamp_budget -->
```al
proven mod verigate.budget

/// Clamps `bytes` to `0...max`; verified against its `spec` contract at compile time.
pub fun clampBudget(_ bytes: i64, max: i64) -> i64
spec {
    requires max >= 0
    ensures  result >= 0 && result <= max
} {
    if bytes < 0 {
        0
    } else if bytes > max {
        max
    } else {
        bytes
    }
}

test "VeriGate clampBudget enforces bounds" {
    expect(clampBudget(-16, max: 1500) == 0)
    expect(clampBudget(512, max: 1500) == 512)
    expect(clampBudget(9000, max: 1500) == 1500)
}
```

Verify the contract mathematically and run its tests:

```sh
al verify --certify-rup src/budget.al
al test src/budget.al
```

## Interactive REPL & One-Liners

Test expressions interactively without creating a file:

```sh
al -e 'IO.println("6 * 7 = \(6 * 7)")'
al repl
```

## Project Layout

Create a package with `al init verigate` (or choose `--lib`, `--ui`, `--cli`, or `--wasm`):

```text
verigate/
  al.toml           # package manifest, [capabilities], and [link] / [link.macos] / [link.linux]
  src/
    main.al         # executable entry point (`pub fun main() -> i32`)
  tests/
    main_test.al    # native `suite` / `test` blocks
```

Use `--auto` on any multi-file command (`al check --auto`, `al build --auto`, `al verify --auto`, `al test --auto`) to automatically discover and resolve imported modules across your workspace and the standard library.
