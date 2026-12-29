---
title: "Packages, Testing, Profiling & Executable Docs"
summary: "Project templates, manifest capability sandboxing and declarative [link] in al.toml, deterministic seeded PBT, proof-to-silicon profiling, post-link binary auditing, and synced executable docs for VeriGate."
order: 14
part: "Tooling & Production"
---

Every tool needed to scaffold, build, link, verify, sandbox, profile, benchmark, package, and document `VeriGate` ships inside the single relocatable `al` binary.

## Project Templates, Capabilities & Declarative Native Linking (`al.toml`)

Scaffold a verified starter project with `al init` (`--bin`, `--lib`, `--ui`, `--cli`, `--wasm`; inspect with `al init --list`) and configure `[package]`, `[capabilities]`, `[link]` / `[link.macos]` / `[link.linux]`, `[format]`, and `[lint]` in one unified `al.toml`:

```toml
[package]
name = "verigate"
version = "0.1.0"
edition = "2026"
entry = "src/main.al"

[capabilities]
allow = ["io.net", "io.stdio"]
ffi_symbols = ["_write"]

[link]
libs = ["z"]
lib_dirs = ["/opt/homebrew/lib"]

[link.macos]
frameworks = ["CoreFoundation", "Security"]

[link.linux]
libs = ["dl"]

[format]
indent_width = 4
line_length = 120

[lint]
file_length = 500
```

You can also pass `-l <lib>`, `-L <dir>`, and macOS `-framework <Name>` directly on the CLI (`al build`, `al test`, `al run`); they merge cleanly with `al.toml`'s `[link]` sections with zero shell interpolation.

```sh
al init --list                                # List all 5 built-in project templates
al init my-app --cli                          # Scaffold --bin (default), --lib, --ui, --cli, or --wasm
al version --json                             # Machine-readable version, OS & arch JSON
al doctor --json                              # JSON check of exe-dir, stdlib, libLLVM, linker, SDK & al.toml [link]
al verify                                     # Verify entry from al.toml (--auto)
al test                                       # Run tests via ORC LLJIT
al build --release                            # Build build/verigate at -O3 (honoring al.toml [link])
al build --auto -L /opt/homebrew/lib -l z -framework CoreFoundation src/main.al
al bundle --xcframework -o dist               # Package macOS + iOS + iOS Simulator XCFramework
al release --tarball                          # Run lint -> verify -> test -> bundle
al clean                                      # Remove build/, .al-cache/, dist/
al audit --caps al.toml --auto src/main.al    # Static capability & FFI allowlist check
al audit --boundaries --binary build/verigate # Post-link Mach-O/ELF nm -u + raw SVC syscall audit
```

## Suites, DiffGraph Routing Lookup & Deterministic PBT

Combine `suite` / `test` / `throws test` with `al.std.testing.pbt` (`SplitMix64`, `PbtGen`, `PbtShrink`, `PbtReplay`, `PbtBudget`) for zero-allocation, deterministic property-based testing with exact replay tokens:

<!-- al:snippet docs/snippets/verigate_10_ops.al#routing_pbt -->
```al
proven mod verigate.ops

use al.std.core.error
use al.std.testing.expect
use al.std.testing.pbt
use al.std.testing.property

/// Lower-bound routing table lookup verified by DiffGraph for zero bounds traps.
pub fun routeLowerBound(_ table: Span<u64>, key: u64) -> usize
spec {
    effects no_alloc, no_recursion
    requires table.count > 0
    ensures  result < table.count
} {
    let n: usize = table.count
    var lo: usize = 0
    var hi: usize = n
    while lo < hi limit 64 {
        let mid: usize = lo +% ((hi -% lo) >> 1)
        if table[mid] < key {
            lo = mid +% 1
        } else {
            hi = mid
        }
    }
    lo < n ? lo : (n -% 1)
}

suite "VeriGate routing invariants" {
    test "verifies range and floating-point tolerance" {
        expect(Expect.inRangeI64(42, from: 0, to: 100))
        require(Expect.nearF32(0.1 + 0.2, 0.3, tolerance: 0.0001))
    }

    throws test "propagates checked math errors cleanly" {
        let q: u64 = try CheckedMath.divide(100, by: 4)
        expect(q == 25)
    }

    test "deterministic seeded PBT with zero-alloc budget and shrinking" {
        var rng = SplitMix64(seed: 0xC0DE_2026)
        var budget = PbtBudget(maxHeapAllocs: 0, maxSteps: 64)
        let table: Span<u64> = [10, 20, 30, 40, 50, 60, 70, 80]

        for trial in 0..32 {
            let key: u64 = PbtGen.u64InRange(&rng, trial: trial as u32, lo: 0, hi: 100)
            let idx: usize = routeLowerBound(table, key: key)
            expect(idx < table.count)
            budget.recordSteps(1)
        }

        let token: u64 = PbtReplay.encode(seed32: 42, trial: 7, shrinks: 3)
        expect(PbtReplay.seedOf(token) == 42 && PbtReplay.trialOf(token) == 7)
        expect(PbtShrink.stepTowardU64(cur: 100, target: 0) == 50)
        expect(budget.withinBudget())
    }
}
```

```sh
al test --auto --seed 42 --check-leaks src/ops.al   # Seeded PBT + leak detection
al test --auto --shrink-witness src/ops.al          # Minimize failing verify witnesses
al test --auto --filter "routing" --timeout 5000 .  # Targeted filtered test run
al coverage --auto src/ops.al                       # Line & branch coverage report
al mutate --auto src/ops.al                         # Mutation testing
```

## Proof-to-Silicon Profiling & Agent Introspection

Inspect proof discharge, silicon trap counts, call graphs, compiler-phase timing, and token-budgeted proof context directly from the CLI:

```sh
al profile --prove --asm --json --auto src/ops.al   # Per-function DiffGraph/Octagon proofs + ARM64 brk/udiv census
al profile --static build/verigate                  # Static binary size, trap density & cost report
al map --sig --deps --auto src/                     # Compact module/signature outline & dependency graph
al show --callers --auto routeLowerBound src/       # Symbol signature and workspace callers
al context routeLowerBound --budget-tokens 800 src/ # Proof-aware token-budgeted slice for humans & agents
al guide overview                                   # Offline language, proof, perf, FFI & caps guide
al check --self-profile --trace trace.json src/     # Per-phase compiler latency & Chrome Trace JSON
```

## Single-Source Executable Documentation (`al doc`)

Keep API references, books, and rendered HTML sites permanently compiled, verified, and zero-drift:

```sh
al doc --auto src/ops.al -o docs/ops-api.md   # Emit public API Markdown documentation
al doc --check --auto src/ops.al              # Verify doc coverage & [[Symbol]] cross-links
al doc --sync docs-site/content/              # Refresh <!-- al:snippet ... --> blocks from real .al files
al doc --sync-check docs-site/content/        # CI gate: fail if any synced doc snippet drifted
al doc --verify docs-site/content/            # Compile, verify, and execute every ```al snippet
al test --doc --auto src/ops.al               # Run unit tests AND executable ```al doc examples
```

## Formatting, Linting & Editor LSP

```sh
al format -i src/        # Canonical formatter (4-space indent, 120-char line width)
al lint src/             # Zero-warning linter (<= 500 lines/file, naming, safety rules)
al style src/            # Full style-guide conformance check
al lsp                   # Built-in Language Server Protocol (VS Code & Zed extensions in editors/)
```
