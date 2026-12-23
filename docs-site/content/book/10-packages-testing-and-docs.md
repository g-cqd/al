---
title: "Packages, Testing & Documentation"
summary: "Module resolution with --auto and al pkg, built-in suite/test assertions (expect, require), /// doc comments with al doc, and al format / al lint."
order: 10
part: "Tooling & Ecosystem"
---

Every `al` project gets automatic module resolution, a native ORC LLJIT test runner, a formal verifier, a documentation extractor, and a pure-`al` formatter and linter out of the box — with zero third-party build plugins to configure.

## Module Resolution & `al pkg`

Pass `--auto` to any `al` command to automatically discover and load transitive `use` module dependencies from your workspace and `std/`:

```sh
al resolve --auto src/app.al     # Print the resolved transitive import graph
al pkg init                      # Scaffold a new package manifest
al pkg tree src/app.al           # Print resolved package dependency tree
al pkg check src/app.al          # Verify package manifest & modules
al pkg build src/app.al          # Build package targets
al pkg sbom src/app.al           # Emit CycloneDX/SPDX package SBOM
al check --auto src/app.al       # Type-check the module and all transitive imports
al build -O3 --auto src/app.al -o build/app
```

## Built-In Testing (`suite`, `test`, `expect`, `require`)

Write tests directly inside your module or in dedicated test files. Tests can return `bool` or use `expect` / `require` assertions in void test bodies:

<!-- al:snippet docs/snippets/book_10_testing.al#testing_suite -->
```al
use al.std.core.error
use al.std.testing.expect

suite "ring buffer invariants" {
    test "verifies range and floating-point tolerance" {
        expect(Expect.inRangeI64(42, from: 0, to: 100))
        require(Expect.nearF32(0.1 + 0.2, 0.3, tolerance: 0.0001))
    }

    throws test "propagates domain errors cleanly" {
        let q: u64 = try CheckedMath.divide(100, by: 4)
        expect(q == 25)
    }
}
```

- **`expect(cond)`** — Records a failure with source diagnostics and continues executing the test.
- **`require(cond)`** — Aborts the current test immediately on failure (while still running `defer` blocks and linear auto-releases cleanly).
- **`expectTrap { ... }`** — Runs a block in an isolated child process and verifies that it traps (e.g., checked overflow or out-of-bounds access).
- **`Confirmation`** (`std/testing/expect.al`) — Verifies exact event counts without sleeps.

Run tests directly via ORC LLJIT:

```sh
al test --auto src/app.al                     # Run every test in src/app.al with transitive imports
al test --auto --filter "ring" src/app.al     # Run only tests whose name matches "ring"
al test --auto --timeout 5000 --check-leaks src/app.al  # Enforce timeout and leak checks
al test --auto std/math/checked.al            # Run a single stdlib module's test suite
al mutate --auto src/app.al                   # Run mutation testing against your test suite
al test --auto --seed 42 src/app.al           # Deterministic seeded PBT execution & replay
```

## Deterministic Property Testing, Profiling & Introspection

Use `al.std.testing.pbt` (`PbtGen`, `PbtShrink`, `PbtReplay`, `PbtBudget`) for zero-allocation, deterministic property-based testing with exact replay tokens and resource budgets:

<!-- al:snippet docs/snippets/phase30_blood_features.al#pbt_budget -->
```al
use al.std.testing.pbt
use al.std.testing.property

/// Lower-bound binary search verified by DiffGraph for zero bounds traps in both loop and clamp.
pub fun lowerBound(_ sorted: Span<u64>, target: u64) -> usize
spec {
    effects no_alloc, no_recursion
    requires sorted.count > 0
    ensures  result < sorted.count
} {
    let n: usize = sorted.count
    var lo: usize = 0
    var hi: usize = n
    while lo < hi limit 64 {
        let mid: usize = lo +% ((hi -% lo) >> 1)
        if sorted[mid] < target {
            lo = mid +% 1
        } else {
            hi = mid
        }
    }
    lo < n ? lo : (n -% 1)
}

test "deterministic seeded property test with zero-alloc budget and shrinking" {
    var rng = SplitMix64(seed: 0xC0DE_2026)
    var budget = PbtBudget(maxHeapAllocs: 0, maxSteps: 64)
    let sorted: Span<u64> = [10, 20, 30, 40, 50, 60, 70, 80]

    for trial in 0..32 {
        let q: u64 = PbtGen.u64InRange(&rng, trial: trial as u32, lo: 0, hi: 100)
        let idx: usize = lowerBound(sorted, target: q)
        expect(idx < sorted.count)
        budget.recordSteps(1)
    }

    let token: u64 = PbtReplay.encode(seed32: 42, trial: 7, shrinks: 3)
    expect(PbtReplay.seedOf(token) == 42 && PbtReplay.trialOf(token) == 7)
    expect(PbtShrink.stepTowardU64(cur: 100, target: 0) == 50)
    expect(budget.withinBudget())
}
```

Inspect proof discharge, static binary costs, symbol callers, compiler-phase latency, and manifest capabilities directly from the CLI:

```sh
al profile --prove --auto src/app.al          # Report per-function bounds proofs vs remaining checks
al profile --static build/app                 # Static size, trap density & cost report
al map --sig --deps --auto src/app.al         # Compact codebase outline & dependency graph
al show --callers --auto lowerBound src/app.al # Inspect symbol signature and call sites
al guide overview                             # Concise built-in language & workflow guide
al check --self-profile --auto src/app.al     # Per-phase compiler timing breakdown
al audit --caps al.toml --auto src/app.al     # Enforce al.toml [capabilities] & ffi_symbols allowlist
```

## Single-Source Documentation (`al doc`)

Documentation lives in `///` doc comments right above declarations and is extracted directly by `al doc`:

```al
/// Adjusts `foregroundRGBA` in OKLCH lightness until WCAG 2.1 contrast reaches `minRatio`.
///
/// ```al
/// let boosted: u32 = ContrastAdaptiveColor.ensureWCAG(
///     foregroundRGBA: 0x8080_80FF, backgroundRGBA: 0x8080_80FF, minRatio: 4.5
/// )
/// ColorContrast.wcagRatio(ColorRGB.fromRGBA8(boosted), ColorRGB.fromRGBA8(0x8080_80FF)) >= 4.5
/// ```
///
/// @param foregroundRGBA Packed `0xRRGGBBAA` foreground color.
/// @param backgroundRGBA Packed `0xRRGGBBAA` background color.
/// @param minRatio Target WCAG contrast ratio (`4.5` AA, `7.0` AAA).
/// @returns Adjusted `0xRRGGBBAA` color preserving perceptual hue and alpha.
/// @see [[ColorMorph]]
pub fun ensureWCAG(foregroundRGBA: u32, backgroundRGBA: u32, minRatio: f32 = 4.5) -> u32
```

Extract, sync, and verify documentation from any module, Markdown book, or rendered HTML site:

```sh
al doc --auto src/app.al -o docs/app-api.md   # Emit public API Markdown documentation
al doc --check --auto src/app.al              # Verify doc coverage & [[Symbol]] cross-links
al doc --sync docs-site/content/              # Refresh <!-- al:snippet ... --> blocks from real .al files
al doc --sync-check docs-site/content/        # CI gate: fail if any synced doc snippet drifted
al doc --verify docs-site/content/            # Compile, verify, and execute every ```al snippet
al test --doc --auto src/app.al               # Run unit tests AND executable ```al doc examples
```

## Formatting & Style Enforcement (`al format`, `al lint` & `.al-style.toml`)

`al` ships a `proven` pure-`al` formatter and linter driven by `.al-style.toml`:

```sh
al format -i src/                 # Format in-place (4 spaces, sorted imports, no semicolons)
al format --check src/            # CI gate: exit non-zero if any file needs formatting
al lint src/                      # CI gate: 500-line ceiling, complexity, nesting, naming
```

See the full [Official Style Guide](/style-guide/) and [CLI Reference](/reference/01-cli-reference/) for every rule and inline directive.
