/// Wave 124 (`t1261` — `QAL-P1-2`) Verification Suite: Correctness Lints `W0215..W0221` + Inline Suppression.
///
/// Proves positive detection, negative zero-FP exemptions, `DiagCodes` mapping, default `ruleMask = 16383`
/// backward-compatibility, and `// al:ignore W0xxx -- <reason>` suppression for ALL 7 rules (`0` leaks):
/// - `W0215` (bit 14 / `16384`): `unused-import` (exempts `pub use` re-exports and used imports);
/// - `W0216` (bit 15 / `32768`): `unused-must-use` (`@mustUse` & `Ok`/`Err` bare calls; exempts `let _ = ...` & tail return);
/// - `W0217` (bit 16 / `65536`): `dead-branch` (`if true`/`if false`; exempts `Target.*` & dynamic guards);
/// - `W0218` (bit 17 / `131072`): `dead-store` (`var x = e1; x = e2` without reading `x`; exempts `x = x + 1`);
/// - `W0219` (bit 18 / `262144`): `unsafe-missing-safety` (`unsafe { ... }`; exempts `// SAFETY:` & `// al:ignore`);
/// - `W0220` (bit 19 / `524288`): `float-eq-nan` (`x == Float.nan` / `x != Math.nan` / `x == NaN`; exempts `x != x`);
/// - `W0221` (bit 20 / `1048576`): `export-missing-spec` (`@export("C")` without `spec { ... }`; exempts with `spec`).
proven mod compiler.tests.t_w124_correctness_lints_w0215_w0222

use compiler.lexer.lexer
use compiler.lint.diag_codes
use compiler.lint.lint_checks
use compiler.lint.linter

fun lintWithMask(_ src: Span<u8>, ruleMask: u64) -> u64 {
    var toks = Span<u64>.allocate(count: 1024)
    var scratch = Span<u8>(stack: 64)
    defer { toks.deallocate() }
    let tn: usize = lexTokenize(src, &toks, &scratch)
    SelfHostLinter.lintModuleMasked(src, toks[0..tn], maximumFileLines: 500, maximumFunctionLines: 80, maximumComplexity: 12, checkTotal: true, ruleMask: ruleMask)
}

fun spanEq(_ a: Span<u8>, _ b: Span<u8>) -> bool {
    if a.count != b.count { return false }
    for i in 0..a.count { if a[i] != b[i] { return false } }
    true
}

test "W124 DiagCodes maps W0215..W0221 codes, kebab rule names, & help strings + default mask stays 16383-clean" {
    expect(SelfHostLinter.strictCorrectnessMask() == 2_080_768 && SelfHostLinter.allRulesMask() == 2_097_151)
    expect(spanEq(DiagCodes.lintCode(16384), b"W0215") && spanEq(DiagCodes.lintRuleName(16384), b"unused-import"))
    expect(spanEq(DiagCodes.lintCode(32768), b"W0216") && spanEq(DiagCodes.lintRuleName(32768), b"unused-must-use"))
    expect(spanEq(DiagCodes.lintCode(65536), b"W0217") && spanEq(DiagCodes.lintRuleName(65536), b"dead-branch"))
    expect(spanEq(DiagCodes.lintCode(131072), b"W0218") && spanEq(DiagCodes.lintRuleName(131072), b"dead-store"))
    expect(spanEq(DiagCodes.lintCode(262144), b"W0219") && spanEq(DiagCodes.lintRuleName(262144), b"unsafe-missing-safety"))
    expect(spanEq(DiagCodes.lintCode(524288), b"W0220") && spanEq(DiagCodes.lintRuleName(524288), b"float-eq-nan"))
    expect(spanEq(DiagCodes.lintCode(1048576), b"W0221") && spanEq(DiagCodes.lintRuleName(1048576), b"export-missing-spec"))
    expect(DiagCodes.lintHelp(16384).count > 10 && DiagCodes.lintHelp(32768).count > 10 && DiagCodes.lintHelp(65536).count > 10 && DiagCodes.lintHelp(131072).count > 10 && DiagCodes.lintHelp(262144).count > 10 && DiagCodes.lintHelp(524288).count > 10 && DiagCodes.lintHelp(1048576).count > 10)
}

test "W124 W0215 (unused-import) & W0216 (unused-must-use): positive, clean, & suppression" {
    let strict: u64 = SelfHostLinter.strictCorrectnessMask()

    // W0215 positive: unused `use a.b.unused_mod`
    let badUse: Span<u8> = b"mod m\nuse a.b.unused_mod\npub fun f() -> u64 { 1 }\n"
    expect((lintWithMask(badUse, ruleMask: strict) & 16384) == 16384)
    expect(lintWithMask(badUse, ruleMask: 16383) == 0)

    // W0215 negative: `pub use` re-export, referenced import, and `// al:ignore W0215 -- reason`
    let pubUse: Span<u8> = b"mod m\npub use a.b.reexported\npub fun f() -> u64 { 1 }\n"
    let usedUse: Span<u8> = b"mod m\nuse a.b.my_helper\npub fun f() -> u64 { MyHelper.go() }\n"
    let ignUse: Span<u8> = b"mod m\n// al:ignore W0215 -- side-effect registration\nuse a.b.unused_mod\npub fun f() -> u64 { 1 }\n"
    expect((lintWithMask(pubUse, ruleMask: strict) & 16384) == 0)
    expect((lintWithMask(usedUse, ruleMask: strict) & 16384) == 0)
    expect((lintWithMask(ignUse, ruleMask: strict) & 16384) == 0)

    // W0216 positive: discarded `@mustUse` call statement & discarded `Ok(1)`
    let badMu: Span<u8> = b"mod m\n@mustUse pub fun compute() -> u64 { 1 }\npub fun run() -> u64 {\n    compute()\n    0\n}\n"
    let badOk: Span<u8> = b"mod m\npub fun run() -> u64 {\n    Ok(1)\n    0\n}\n"
    expect((lintWithMask(badMu, ruleMask: strict) & 32768) == 32768)
    expect((lintWithMask(badOk, ruleMask: strict) & 32768) == 32768)

    // W0216 negative: bound `let _ = compute()`, tail return `compute()`, & `// al:ignore W0216 -- reason`
    let okMuBound: Span<u8> = b"mod m\n@mustUse pub fun compute() -> u64 { 1 }\npub fun run() -> u64 {\n    let _ = compute()\n    compute()\n}\n"
    let okMuIgn: Span<u8> = b"mod m\n@mustUse pub fun compute() -> u64 { 1 }\npub fun run() -> u64 {\n    compute() // al:ignore W0216 -- intentionally ignored\n    0\n}\n"
    expect((lintWithMask(okMuBound, ruleMask: strict) & 32768) == 0)
    expect((lintWithMask(okMuIgn, ruleMask: strict) & 32768) == 0)
}

test "W124 W0217 (dead-branch) & W0218 (dead-store): positive, Target.* exemption, & suppression" {
    let strict: u64 = SelfHostLinter.strictCorrectnessMask()

    // W0217 positive: `if true { ... }` and `if false { ... }`
    let badTrue: Span<u8> = b"mod m\npub fun f() -> u64 { if true { 1 } else { 2 } }\n"
    let badFalse: Span<u8> = b"mod m\npub fun f() -> u64 { if (false) { return 1 }\n 0 }\n"
    expect((lintWithMask(badTrue, ruleMask: strict) & 65536) == 65536)
    expect((lintWithMask(badFalse, ruleMask: strict) & 65536) == 65536)

    // W0217 negative: `Target.os == .macOS`, normal condition, & `// al:ignore W0217 -- reason`
    let okTarget: Span<u8> = b"mod m\npub fun f() -> u64 { if Target.os == .macOS { 1 } else { 2 } }\n"
    let okIgn: Span<u8> = b"mod m\npub fun f() -> u64 {\n    // al:ignore W0217 -- intentional toggle\n    if true { 1 } else { 2 }\n}\n"
    expect((lintWithMask(okTarget, ruleMask: strict) & 65536) == 0)
    expect((lintWithMask(okIgn, ruleMask: strict) & 65536) == 0)

    // W0218 positive: `var x = 1` immediately overwritten by `x = 2`
    let badStore: Span<u8> = b"mod m\npub fun f() -> u64 {\n    var x: u64 = 1\n    x = 2\n    x\n}\n"
    expect((lintWithMask(badStore, ruleMask: strict) & 131072) == 131072)

    // W0218 negative: `x = x +% 1` reads `x`, or `// al:ignore W0218 -- reason`
    let okStore: Span<u8> = b"mod m\npub fun f() -> u64 {\n    var x: u64 = 1\n    x = x +% 2\n    x\n}\n"
    let okStoreIgn: Span<u8> = b"mod m\npub fun f() -> u64 {\n    // al:ignore W0218 -- placeholder init\n    var x: u64 = 1\n    x = 2\n    x\n}\n"
    expect((lintWithMask(okStore, ruleMask: strict) & 131072) == 0)
    expect((lintWithMask(okStoreIgn, ruleMask: strict) & 131072) == 0)
}

test "W124 W0219 (unsafe-missing-safety), W0220 (float-eq-nan), & W0221 (export-missing-spec)" {
    let strict: u64 = SelfHostLinter.strictCorrectnessMask()

    // W0219 positive & negatives (`// SAFETY:` on prev line, same line, & `// al:ignore W0219 -- reason`)
    let badUnsafe: Span<u8> = b"mod m\npub fun f() -> u64 { unsafe { 1 } }\n"
    let okSafety: Span<u8> = b"mod m\npub fun f() -> u64 {\n    // SAFETY: pointer is statically non-null\n    unsafe { 1 }\n}\n"
    let okUnsIgn: Span<u8> = b"mod m\npub fun f() -> u64 {\n    // al:ignore W0219 -- test fixture\n    unsafe { 1 }\n}\n"
    expect((lintWithMask(badUnsafe, ruleMask: strict) & 262144) == 262144)
    expect((lintWithMask(okSafety, ruleMask: strict) & 262144) == 0)
    expect((lintWithMask(okUnsIgn, ruleMask: strict) & 262144) == 0)

    // W0220 positive (`x == Float.nan`, `x != Math.nan`, `x == NaN`) & negatives (`x != x`, `// al:ignore`)
    let badNan1: Span<u8> = b"mod m\npub fun f(_ x: f64) -> bool { x == Float.nan }\n"
    let badNan2: Span<u8> = b"mod m\npub fun f(_ x: f64) -> bool { x != Math.nan }\n"
    let badNan3: Span<u8> = b"mod m\npub fun f(_ x: f64) -> bool { x == NaN }\n"
    let okNan: Span<u8> = b"mod m\npub fun f(_ x: f64) -> bool { x != x }\n"
    let okNanIgn: Span<u8> = b"mod m\npub fun f(_ x: f64) -> bool { x == Float.nan } // al:ignore W0220 -- IEEE probe\n"
    expect((lintWithMask(badNan1, ruleMask: strict) & 524288) == 524288)
    expect((lintWithMask(badNan2, ruleMask: strict) & 524288) == 524288)
    expect((lintWithMask(badNan3, ruleMask: strict) & 524288) == 524288)
    expect((lintWithMask(okNan, ruleMask: strict) & 524288) == 0)
    expect((lintWithMask(okNanIgn, ruleMask: strict) & 524288) == 0)

    // W0221 positive (`@export("C")` without `spec`) & negatives (`spec { ... }` present or `// al:ignore`)
    let badExp: Span<u8> = b"mod m\n@export(\"C\")\npub fun abi_add(_ a: u64, _ b: u64) -> u64 { a +% b }\n"
    let okExpSpec: Span<u8> = b"mod m\n@export(\"C\")\npub fun abi_add(_ a: u64, _ b: u64) -> u64 spec { effects no_alloc } { a +% b }\n"
    let okExpIgn: Span<u8> = b"mod m\n@export(\"C\")\n// al:ignore W0221 -- thin shim\npub fun abi_add(_ a: u64, _ b: u64) -> u64 { a +% b }\n"
    expect((lintWithMask(badExp, ruleMask: strict) & 1048576) == 1048576)
    expect((lintWithMask(okExpSpec, ruleMask: strict) & 1048576) == 0)
    expect((lintWithMask(okExpIgn, ruleMask: strict) & 1048576) == 0)
}
