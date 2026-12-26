/// Verification suite for Wave 47 (`t823`, BSOTA-21): Monomorphic `effects(f)` Effect-Polymorphism Forwarding.
///
/// Proves:
/// 1. `spec { effects(fn) }` and `spec { effects no_alloc, effects(f), effects(g) }` parse cleanly
///    with zero new hard keywords via `AstModParser` & `AstParseExt.scanSpecForwardedParams`;
/// 2. `EffectCaps.forwardedEffectParamsForFn` resolves each forwarded parameter to its exact 0-based index;
/// 3. `EffectCaps.resolveHigherOrderCall` + `SemEffectCheck.resolveForwardedEffects`:
///    - Pure higher-order forwarding inside `effects no_alloc` -> PASS (`0`),
///    - Allocating or `io.*` closure passed into `effects no_alloc` -> REJECT (`diagNoAllocViolated` / `diagUndeclaredIo`),
///    - Non-CT or CT-forbidden closure passed into `effects constant_time` -> REJECT (`diagNonConstantTimeCall` / `diagCtForbiddenInScope`),
///    - Unforwarded higher-order callee (no `effects(fn)`) -> conservative REJECT (`diagNoAllocViolated`).
mod compiler.tests.t_effects_poly

use compiler.ast.arena
use compiler.ast.parse_ext
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.semir.check_effects
use compiler.verify.effect_caps

suite "Monomorphic effects(f) Effect-Polymorphism Forwarding (BSOTA-21 t823)" {
    test "parses spec { effects(fn) } and spec { effects no_alloc, effects(f), effects(g) } cleanly" {
        let src: Span<u8> = b"proven mod poly\npub fun apply(_ x: i64, _ fn: i64) -> i64 spec { effects(fn) } { x }\npub fun combine(_ f: i64, _ g: i64) -> i64 spec { effects no_alloc, effects(f), effects(g) } { f +% g }\npub fun opaque(_ x: i64, _ fn: i64) -> i64 { x }\n"
        var toks = Span<u64>(stack: 256)
        var scratch = Span<u8>(stack: 32)
        var ast = Span<u32>(stack: 512)
        var extra = Span<u32>(stack: 512)
        var st = Span<u32>(stack: 16)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        expect(root != 0 && st[3] == 0)

        let dOff = AstArena.nodeA(ast, root) as usize
        let applyFn: u32 = extra[dOff]
        let combineFn: u32 = extra[dOff +% 1]
        let opaqueFn: u32 = extra[dOff +% 2]

        var fwd1 = Span<u32>(stack: 4)
        let n1: usize = EffectCaps.forwardedEffectParamsForFn(src, toks[0..tn], ast, extra, fnNode: applyFn, &fwd1)
        expect(n1 == 1 && fwd1[0] == 1)

        var fwd2 = Span<u32>(stack: 4)
        let n2: usize = EffectCaps.forwardedEffectParamsForFn(src, toks[0..tn], ast, extra, fnNode: combineFn, &fwd2)
        expect(n2 == 2 && fwd2[0] == 0 && fwd2[1] == 1)

        var fwd3 = Span<u32>(stack: 4)
        let n3: usize = EffectCaps.forwardedEffectParamsForFn(src, toks[0..tn], ast, extra, fnNode: opaqueFn, &fwd3)
        expect(n3 == 0)

        // AstParseExt direct spec scanner detects bit 1024 (`effects(param)`) + 256 (`no_alloc`)
        let specSrc: Span<u8> = b"{ effects no_alloc, effects(fn) }"
        var sToks = Span<u64>(stack: 32)
        let stn: usize = lexTokenize(specSrc, &sToks, &scratch)
        var sst = Span<u32>(stack: 8)
        let sFlags: u32 = AstParseExt.skipSpecAndScanDiv(specSrc, sToks[0..stn], &sst)
        expect((sFlags & (256 | 1024)) == (256 | 1024))
        sst[0] = 0
        var pToks = Span<u32>(stack: 4)
        let pCnt: usize = AstParseExt.scanSpecForwardedParams(specSrc, sToks[0..stn], &sst, &pToks)
        expect(pCnt == 1 && AstArena.tokenMatches(specSrc, sToks[pToks[0] as usize], b"fn"))
    }

    test "pure higher-order forwarding passes no_alloc, while allocating/IO/non-CT closures are rejected" {
        let src: Span<u8> = b"proven mod poly\npub fun apply(_ x: i64, _ fn: i64) -> i64 spec { effects(fn) } { x }\npub fun opaque(_ x: i64, _ fn: i64) -> i64 { x }\n"
        var toks = Span<u64>(stack: 128)
        var scratch = Span<u8>(stack: 32)
        var ast = Span<u32>(stack: 256)
        var extra = Span<u32>(stack: 256)
        var st = Span<u32>(stack: 16)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        expect(root != 0 && st[3] == 0)
        let dOff = AstArena.nodeA(ast, root) as usize
        let applyFn: u32 = extra[dOff]
        let opaqueFn: u32 = extra[dOff +% 1]

        let noAlloc: u64 = SemEffectCheck.effNoAlloc()
        let ct: u64 = SemEffectCheck.effConstantTime()

        // Pure closure forwarded through `apply` into `no_alloc` caller -> PASS (0)
        expect(EffectCaps.resolveHigherOrderCall(src, toks[0..tn], ast, extra, callerDeclMask: noAlloc, calleeFnNode: applyFn, calleeBaseMask: 0, argClosureEffectMask: 0) == 0)

        // Allocating closure forwarded through `apply` into `no_alloc` caller -> REJECT diagNoAllocViolated (1)
        expect(EffectCaps.resolveHigherOrderCall(src, toks[0..tn], ast, extra, callerDeclMask: noAlloc, calleeFnNode: applyFn, calleeBaseMask: 0, argClosureEffectMask: SemEffectCheck.effAlloc()) == SemEffectCheck.diagNoAllocViolated)

        // `io.fs` closure forwarded through `apply` into `no_alloc` caller -> REJECT diagUndeclaredIo (4)
        expect(EffectCaps.resolveHigherOrderCall(src, toks[0..tn], ast, extra, callerDeclMask: noAlloc, calleeFnNode: applyFn, calleeBaseMask: 0, argClosureEffectMask: SemEffectCheck.effIoCap(1)) == SemEffectCheck.diagUndeclaredIo)

        // Pure CT closure forwarded through `apply` into `constant_time` caller -> PASS (0)
        expect(EffectCaps.resolveHigherOrderCall(src, toks[0..tn], ast, extra, callerDeclMask: ct, calleeFnNode: applyFn, calleeBaseMask: 0, argClosureEffectMask: ct) == 0)

        // Non-CT closure forwarded through `apply` into `constant_time` caller -> REJECT diagNonConstantTimeCall (5)
        expect(EffectCaps.resolveHigherOrderCall(src, toks[0..tn], ast, extra, callerDeclMask: ct, calleeFnNode: applyFn, calleeBaseMask: 0, argClosureEffectMask: 0) == SemEffectCheck.diagNonConstantTimeCall)

        // CT-forbidden closure forwarded through `apply` into `constant_time` caller -> REJECT diagCtForbiddenInScope (6)
        expect(EffectCaps.resolveHigherOrderCall(src, toks[0..tn], ast, extra, callerDeclMask: ct, calleeFnNode: applyFn, calleeBaseMask: 0, argClosureEffectMask: ct | SemEffectCheck.effCtForbidden()) == SemEffectCheck.diagCtForbiddenInScope)

        // Unforwarded `opaque` callee (no `effects(fn)`) falls back conservatively -> REJECT diagNoAllocViolated (1)
        expect(EffectCaps.resolveHigherOrderCall(src, toks[0..tn], ast, extra, callerDeclMask: noAlloc, calleeFnNode: opaqueFn, calleeBaseMask: 0, argClosureEffectMask: 0) == SemEffectCheck.diagNoAllocViolated)
    }
}
