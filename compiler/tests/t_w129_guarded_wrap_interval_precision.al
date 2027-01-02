/// Wave 129 (`t1336` — `W129-F`) Verification Suite: Guarded Non-Wrapping `+%`/`-%` Interval Precision
/// & Ternary Branch Narrowing in `SpecEval` / `SpecMathAlg`.
///
/// Proves via live `SpecVerifier.verifyModuleSpecs` (default) AND `SpecVerifier.verifyModuleStrict` (`--strict-specs`):
/// 1. Exact `LuceCoreAL` `drawerTargetDetent` reproducer PROVES (`rep[3] >= 2`, `0` errors) under BOTH modes,
///    while a liar `ensures result <= 1` on `drawerTargetDetent` is REJECTED fail-closed under BOTH modes;
/// 2. Two-step `i64` clamp & ReLU (`x < 0 ? 0 : x`) PROVE cleanly via one-sided ternary join;
/// 3. Guarded `u8` `if x < 255 { return x +% 1 }` (`ensures result <= 255`), `requires x < 255` (`result > x`),
///    and signed `i64` `requires x >= 0 && x <= 2` (`x -% 1`, `ensures result >= -1 && result <= 1`) PROVE cleanly;
/// 4. Unguarded wrap liars (`u8` `x +% 1` claiming `result > x`, `i64` `x >= 0; x +% 1` claiming `result >= 0`,
///    `u64` `x <= 10; x -% 5` claiming `result <= 10`, and `abs(i64.min)` `x < 0 ? (0 -% x) : x`) STAY REJECTED.
proven mod compiler.tests.t_w129_guarded_wrap_interval_precision

use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.verify.spec_verify

private fun verifySpecs(_ src: Span<u8>, strict: bool, repOut: inout Span<u32>) -> u32 {
    var toks = Span<u64>.allocate(count: 2048)
    var scratch = Span<u8>(stack: 64)
    var ast = Span<u32>.allocate(count: 4096)
    var extra = Span<u32>.allocate(count: 4096)
    var st = Span<u32>(stack: 16)
    defer { toks.deallocate() }
    defer { ast.deallocate() }
    defer { extra.deallocate() }
    let tn: usize = lexTokenize(src, &toks, &scratch)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    if root == 0 || st[3] != 0 { return 999 }
    for i in 0..12 { repOut[i] = 0 }
    strict ? SpecVerifier.verifyModuleStrict(src, toks[0..tn], ast, extra, moduleRoot: root, &repOut) : SpecVerifier.verifyModuleSpecs(src, toks[0..tn], ast, extra, moduleRoot: root, &repOut)
}

test "W129 LuceCoreAL drawerTargetDetent PROVES under default and --strict-specs; liar <= 1 REJECTED" {
    var rep = Span<u32>(stack: 12)
    let drawerOk: Span<u8> = b"proven mod luce_drawer\npub fun drawerTargetDetent(_ start: i64, _ flickDir: i64) -> i64\nspec { ensures result >= 0 && result <= 2 } {\n    let clampedStart: i64 = start < 0 ? 0 : (start > 2 ? 2 : start)\n    if flickDir > 0 && clampedStart < 2 { return clampedStart +% 1 }\n    if flickDir < 0 && clampedStart > 0 { return clampedStart -% 1 }\n    clampedStart\n}\n"
    expect(verifySpecs(drawerOk, strict: false, &rep) == 0 && rep[3] >= 2)
    expect(verifySpecs(drawerOk, strict: true, &rep) == 0 && rep[3] >= 2)

    let drawerLiar: Span<u8> = b"proven mod luce_drawer_bad\npub fun drawerBad(_ start: i64, _ flickDir: i64) -> i64\nspec { ensures result >= 0 && result <= 1 } {\n    let clampedStart: i64 = start < 0 ? 0 : (start > 2 ? 2 : start)\n    if flickDir > 0 && clampedStart < 2 { return clampedStart +% 1 }\n    if flickDir < 0 && clampedStart > 0 { return clampedStart -% 1 }\n    clampedStart\n}\n"
    expect(verifySpecs(drawerLiar, strict: false, &rep) > 0)
    expect(verifySpecs(drawerLiar, strict: true, &rep) > 0)

    let twoStepAndRelu: Span<u8> = b"proven mod luce_clamp2\npub fun clamp2(_ s: i64) -> i64\nspec { ensures result >= 0 && result <= 2 } {\n    let a: i64 = s < 0 ? 0 : s\n    a > 2 ? 2 : a\n}\npub fun relu(_ x: i64) -> i64\nspec { ensures result >= 0 } {\n    x < 0 ? 0 : x\n}\n"
    expect(verifySpecs(twoStepAndRelu, strict: true, &rep) == 0 && rep[3] >= 3)
}

test "W129 guarded non-wrapping u8 +% and signed i64 -% crossing zero PROVE under default and --strict-specs" {
    var rep = Span<u32>(stack: 12)
    let guardedU8: Span<u8> = b"proven mod w129_u8_ok\npub fun safeIncU8(_ x: u8) -> u8\nspec { ensures result <= 255 } {\n    if x < 255 { return x +% 1 }\n    x\n}\npub fun safeIncU8Rel(_ x: u8) -> u8\nspec { requires x < 255; ensures result >= 1 && result <= 255 && result > x } {\n    x +% 1\n}\npub fun safeDecU8(_ x: u8) -> u8\nspec { requires x > 0; ensures result <= 254 } {\n    x -% 1\n}\n"
    expect(verifySpecs(guardedU8, strict: false, &rep) == 0 && rep[3] >= 5)
    expect(verifySpecs(guardedU8, strict: true, &rep) == 0 && rep[3] >= 5)

    let signedSubZero: Span<u8> = b"proven mod w129_i64_sub\npub fun decSignedFromZero(_ x: i64) -> i64\nspec { requires x >= 0 && x <= 2; ensures result >= -1 && result <= 1 } {\n    x -% 1\n}\n"
    expect(verifySpecs(signedSubZero, strict: false, &rep) == 0 && rep[3] >= 2)
    expect(verifySpecs(signedSubZero, strict: true, &rep) == 0 && rep[3] >= 2)
}

test "W129 unguarded u8/u64/i64/i8 wrap liars and abs(i64.min) STAY REJECTED fail-closed" {
    var rep = Span<u32>(stack: 12)
    // 1. Unguarded u8 `x +% 1` claiming `result > x` -> MUST REJECT!
    let u8Liar: Span<u8> = b"proven mod w129_u8_liar\npub fun badIncU8(_ x: u8) -> u8\nspec { ensures result > x } {\n    x +% 1\n}\n"
    expect(verifySpecs(u8Liar, strict: false, &rep) > 0)
    expect(verifySpecs(u8Liar, strict: true, &rep) > 0)

    // 2. Unguarded i64 `requires x >= 0; x +% 1` claiming `result >= 0` -> MUST REJECT!
    let i64Liar: Span<u8> = b"proven mod w129_i64_liar\npub fun badIncI64(_ x: i64) -> i64\nspec { requires x >= 0; ensures result >= 0 } {\n    x +% 1\n}\n"
    expect(verifySpecs(i64Liar, strict: false, &rep) > 0)

    // 3. Unguarded u64 `requires x <= 10; x -% 5` claiming `result <= 10` -> MUST REJECT!
    let u64SubLiar: Span<u8> = b"proven mod w129_u64_sub\npub fun badSubU64(_ x: u64) -> u64\nspec { requires x <= 10; ensures result <= 10 } {\n    x -% 5\n}\n"
    expect(verifySpecs(u64SubLiar, strict: false, &rep) > 0)

    // 4. Classic `abs(i64.min)` overflow `x < 0 ? (0 -% x) : x` -> MUST REJECT!
    let absLiar: Span<u8> = b"proven mod w129_abs_liar\npub fun badAbs(_ x: i64) -> i64\nspec { ensures result >= 0 } {\n    x < 0 ? (0 -% x) : x\n}\n"
    expect(verifySpecs(absLiar, strict: false, &rep) > 0)

    // 5. Narrow signed i8 subtraction underflow wrapping positive (`-100 -% 50 == +106 > 0`) -> MUST REJECT!
    let i8SubLiar: Span<u8> = b"proven mod w129_i8_sub\npub fun badSubI8(_ a: i8, _ b: i8) -> i8\nspec { requires a <= -100 && b >= 50; ensures result <= 0 } {\n    a -% b\n}\n"
    expect(verifySpecs(i8SubLiar, strict: false, &rep) > 0)
}
