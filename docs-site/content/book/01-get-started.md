---
title: "Get Started"
summary: "Install al, initialize a package, run tests, prove your first function with FormalSAT, and compile a native or WebAssembly binary."
order: 1
part: "Welcome to al"
---

`al` is a compiled systems programming language where **memory safety, deterministic resource cleanup, and formal verification** are built directly into the compiler. You can write a quick script in seconds, tighten a module to `proven`, and ship native ARM64/x86_64 binaries, Metal shaders, or WebAssembly from a single toolchain.

## 1. Install the `al` Toolchain

Build the `al` CLI from source with Swift 6.4+ on macOS or Linux:

```sh
git clone https://github.com/g-cqd/al.git
cd al
swift build -c release --product al
.build/release/al --help
```

Add `.build/release` to your `PATH` (or symlink `.build/release/al` into `~/.local/bin/al`) so `al` is available everywhere.

## 2. Create and Run Your First Project

Initialize a package scaffold with `al pkg init`, or start from a single `.al` file:

```sh
mkdir hello-al && cd hello-al
al pkg init .
```

Create `src/main.al`:

```al
mod app.main

/// Computes the inclusive midpoint without signed or unsigned overflow.
pub fun midpoint(_ low: u64, _ high: u64) -> u64
spec {
    requires low <= high
    ensures  result >= low && result <= high
} {
    low + ((high - low) / 2)
}

pub fun main() -> i32 {
    let mid: u64 = midpoint(10, 42)
    mid == 26 ? 0 : 1
}
```

Run it directly (compiles via LLVM and executes natively):

```sh
al run src/main.al
```

## 3. Prove Your First Function with `al verify`

Every `al` binary ships with the **FormalSAT / IC3** formal verifier. It checks overflow, division-by-zero, bounds safety, and every `requires` / `ensures` / `invariant` clause at compile time.

Watch what happens when you **remove** `requires low <= high` from `midpoint`:

```al
pub fun buggyMidpoint(_ low: u64, _ high: u64) -> u64 {
    low + ((high - low) / 2)
}
```

Running `al verify` immediately produces a concrete counterexample:

```sh
al verify src/main.al
# verify failed [buggyMidpoint]: counterexample found for 'unsigned_sub_no_underflow'
#   low = 1, high = 0
```

Restore `requires low <= high` and re-run `al verify`:

```sh
al verify src/main.al
# proven: midpoint (3 obligations, FormalSAT)
```

For auditable builds, emit a machine-checkable RUP proof certificate:

```sh
al verify --certify-rup src/main.al
```

## 4. Write and Run Tests

Tests live right alongside your code in `suite` / `test` blocks — no external test runner required:

```al
suite "midpoint arithmetic" {
    test "handles boundaries without overflowing u64.max" {
        let top: u64 = 0xFFFF_FFFF_FFFF_FFFE
        expect(midpoint(top, 0xFFFF_FFFF_FFFF_FFFF) == top)
        expect(midpoint(0, 0) == 0)
    }
}
```

Run tests with automatic leak detection or ThreadSanitizer:

```sh
al test src/main.al
al test --check-leaks src/main.al
al test --sanitize=thread src/main.al
```

## 5. Build Native, Cross-Platform & WebAssembly Artifacts

Emit LLVM IR, native Mach-O/ELF binaries, C11, or WebAssembly from the same source file:

```sh
al check --all-targets src/main.al                  # Type-check macOS, iOS, iOS Sim & Linux at once
al build src/main.al --target llvm -o build/app.ll  # Native LLVM IR
al build src/main.al --target wasm -o build/app.wasm
al build src/main.al --target c -o build/app.c
```

## Next Steps

- Take [A Tour of al](/book/02-a-tour-of-al) for a 10-minute end-to-end walkthrough of every core feature.
- Explore the [Standard Library API Reference](/api/) across all 16 domains.
- Bookmark the [CLI Reference](/reference/01-cli-reference) and [Official Style Guide](/style-guide).
