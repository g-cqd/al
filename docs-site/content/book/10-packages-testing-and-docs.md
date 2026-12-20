---
title: "Packages, Testing & Documentation"
summary: "al.toml packages, al pkg workflows, suite/test assertions (expect, require, expectTrap), runnable /// doc examples, al doc --check, and al style."
order: 10
part: "Tooling & Ecosystem"
---

Every `al` project gets a unified package manager, test runner, formal verifier, documentation generator, and pure-`al` style checker out of the box — with zero third-party build plugins to configure.

## Package Manifest (`al.toml`) & `al pkg`

Create a package with `al pkg init .` and configure dependencies and targets in `al.toml`:

```toml
[package]
name = "acme-net"
version = "0.2.0"
edition = "2026"
entry = "src/lib.al"

[dependencies]
# Local or pinned package dependencies
```

Common package commands:

```sh
al pkg init .              # Scaffold al.toml + src/lib.al
al pkg check .             # Type-check all modules in the package
al pkg build . --target llvm
al pkg tree .              # Print resolved dependency graph
al pkg sbom .              # Emit a Software Bill of Materials (SBOM)
```

## Built-In Testing (`suite`, `test`, `expect`, `require`, `expectTrap`)

Write tests directly inside your module or in dedicated test files. Tests can return `bool` or use `expect` / `require` / `expectTrap` assertions in void test bodies:

```al
use al.std.core.error
use al.std.testing.expect

suite "ring buffer invariants" {
    test "wraps indices cleanly and rejects out-of-range traps" {
        expect(Expect.inRangeI64(42, from: 0, to: 100))
        require(Expect.nearF32(0.1 + 0.2, 0.3, tolerance: 0.0001))
    }

    throws test "propagates domain errors cleanly" {
        let q: u64 = try CheckedMath.divide(100, by: 4)
        expect(q == 25)
    }
}
```

- **`expect(cond)`** — Records a failure with source file/line diagnostics and continues executing the test.
- **`require(cond)`** — Aborts the current test immediately on failure (while still running all `defer` blocks and linear auto-releases cleanly!).
- **`expectTrap { ... }`** — Asserts that an expression triggers a deterministic runtime trap (such as checked overflow or bounds failure).
- **`Confirmation`** (`std/testing/expect.al`) — Verifies exact event counts without sleeps.

Run and filter tests:

```sh
al test std/                         # Run every suite under std/
al test std/ui/ --filter "ColorMorph"
al test --check-leaks src/app.al     # Fail on any leaked heap allocation
al test --sanitize=thread std/net/   # Compile & run under ThreadSanitizer
al test --timeout 10000 src/app.al   # Per-test timeout in milliseconds
```

## Single-Source Documentation & Runnable Doc Examples (`al doc`)

Documentation lives in `///` doc comments right above declarations and is audited directly by the compiler:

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

- **Wiki-links (`[[Symbol]]`) & `@see`:** Cross-link any type, method, constant, field, or enum case. `al doc <dir> --check` fails on broken references!
- **Runnable ` ```al ` blocks:** Type-checked and executed natively during `al test` and `al doc --check`. Use ` ```al no-run ` for I/O/GPU snippets (type-checked only) or ` ```al ignore ` for pseudocode.

```sh
al doc std -o api-index.json --check   # Enforce 100% public summaries, valid links, & passing doc examples
```

## Formatting & Style Enforcement (`al style` & `.al-style.toml`)

`al` ships a pure-`al`, formally verified formatter and linter (`al style` / `al format`) driven by `.al-style.toml`:

```sh
al style format -i src/           # Format in-place (4 spaces, sorted imports, no semicolons)
al style check --strict src/      # CI gate: formatting + complexity/length/doc rules
al style fix src/                 # Auto-format, then report remaining lint findings
```

See the full [Official Style Guide](/style-guide/) and [CLI Reference](/reference/01-cli-reference/) for every rule and inline directive.
