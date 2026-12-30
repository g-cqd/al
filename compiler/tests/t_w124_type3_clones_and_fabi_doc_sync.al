/// Wave 124 (`t1268` — `QAL-P1-3`) End-to-End Verification Suite:
/// 1. SourcererCC Type-3 Near-Miss Structural Clone Detection (`compiler.analyze.clones_structural`):
///    - Catches Type-3 near-miss clones (1–2 statements inserted/modified + renamed vars, Jaccard >= 800 permille),
///    - Rejects unrelated functions (Jaccard < 500 permille) and sub-threshold tiny functions (< 20 tokens),
///    - Exempts `@target(neon)` vs `@target(scalar)` sibling overloads of the same function name!
/// 2. `FABI` Doc-Parameter Drift Verification (`DriverDocVerify.checkDocParamSync`):
///    - Catches stale/renamed `- Parameter`, `- Parameters:` bullets, `@param`, and prose ``parameter `<name>` ``,
///    - Accepts synced parameter names, external labels, `_` bindings, and fenced doc-test code blocks,
///    - Proves `0` false positives across real `std/` modules!
mod compiler.tests.t_w124_type3_clones_and_fabi_doc_sync

use compiler.analyze.clones_structural
use compiler.driver.al_docverify
use compiler.driver.al_fs
use compiler.lexer.lexer

private fun lexSrc(_ src: Span<u8>, toks: inout Span<u64>) -> usize {
    var scr = Span<u8>(stack: 32)
    lexTokenize(src, &toks, &scr)
}

suite "Wave 124 (t1268 / QAL-P1-3): SourcererCC Type-3 Clones & FABI Doc-Parameter Drift" {
    test "CloneStructuralKernel detects Type-3 near-miss clones (1-2 stmt edits) & ignores unrelated fns" {
        let src: Span<u8> = b"mod demo\npub fun scoreAlpha(_ xs: Span<u64>, limitN: usize) -> u64 {\n    var acc: u64 = 0\n    var step: usize = 0\n    while step < limitN {\n        let v: u64 = xs[step]\n        if v > 10 && v < 900 {\n            acc = acc +% (v *% 3 +% 7)\n        } else {\n            acc = acc ^ (v >> 2)\n        }\n        step = step +% 1\n    }\n    acc\n}\npub fun scoreBeta(_ vals: Span<u64>, count: usize) -> u64 {\n    var total: u64 = 0\n    var idx: usize = 0\n    var bonus: u64 = 1\n    while idx < count {\n        let item: u64 = vals[idx]\n        if item > 10 && item < 900 {\n            total = total +% (item *% 3 +% 7)\n        } else {\n            total = total ^ (item >> 2)\n        }\n        idx = idx +% 1\n    }\n    total +% bonus\n}\npub fun unrelatedSwitch(_ k: u32) -> u32 {\n    switch k {\n        case 1 { 11 }\n        case 2 { 22 }\n        case 3 { 33 }\n        case 4 { 44 }\n        case 5 { 55 }\n        case 6 { 66 }\n        default { 99 }\n    }\n}\npub fun tinyHelper(_ x: u64) -> u64 { x +% 1 }\n"
        var toks = Span<u64>(stack: 1024)
        let tn: usize = lexSrc(src, &toks)
        var pairs = Span<u32>(stack: 64)
        let nPairs: usize = CloneStructuralKernel.findType3Clones(
            src, toks, tokenCount: tn,
            minTokens: CloneStructuralKernel.defaultMinTokens(),
            thresholdPermille: CloneStructuralKernel.defaultThresholdPermille(),
            &pairs, maxPairs: 12
        )
        // Exactly 1 Type-3 clone pair: (scoreAlpha=0, scoreBeta=1), sim >= 800 & < 1000!
        expect(nPairs == 1)
        expect(pairs[0] == 0 && pairs[1] == 1)
        expect(pairs[2] >= 800 && pairs[2] < 1000)
    }

    test "CloneStructuralKernel exempts @target(neon) vs @target(scalar) sibling overloads of the same name" {
        let src: Span<u8> = b"mod targets\n@target(neon)\npub fun mixBlock(_ buf: Span<u64>, n: usize) -> u64 {\n    var acc: u64 = 0\n    var i: usize = 0\n    while i < n {\n        let w: u64 = buf[i]\n        if w > 5 && w < 500 {\n            acc = acc +% (w *% 5 +% 9)\n        } else {\n            acc = acc ^ (w >> 3)\n        }\n        i = i +% 1\n    }\n    acc\n}\n@target(scalar)\npub fun mixBlock(_ buf: Span<u64>, n: usize) -> u64 {\n    var acc: u64 = 0\n    var i: usize = 0\n    while i < n {\n        let w: u64 = buf[i]\n        if w > 5 && w < 500 {\n            acc = acc +% (w *% 5 +% 9)\n        } else {\n            acc = acc ^ (w >> 3)\n        }\n        i = i +% 1\n    }\n    acc\n}\n"
        var toks = Span<u64>(stack: 1024)
        let tn: usize = lexSrc(src, &toks)
        var pairs = Span<u32>(stack: 32)
        let nPairs: usize = CloneStructuralKernel.findType3Clones(
            src, toks, tokenCount: tn,
            minTokens: 20, thresholdPermille: 800,
            &pairs, maxPairs: 6
        )
        expect(nPairs == 0)
    }

    test "DriverDocVerify.checkDocParamSync catches stale/renamed params and accepts synced docs" {
        let goodSrc: Span<u8> = b"mod good_docs\n/// Computes weighted blend using parameter `weight` and argument `base`.\n/// - Parameter base: starting value\n/// - Parameter `weight`: multiplier\n/// - Parameters:\n///   - clampMax: upper bound\n///   - out: output span\n/// ```al\n/// // Inside code fence: parameter `notAParam` must be ignored!\n/// let _ = blend(1, weight: 2, clampMax: 10, &buf)\n/// ```\npub fun blend(_ base: u64, weight w: u64, clampMax: u64, out: inout Span<u64>) -> u64 { base +% w }\n"
        var toks = Span<u64>(stack: 512)
        let gN: usize = lexSrc(goodSrc, &toks)
        var gDrift: u32 = 0
        let gRes: u32 = DriverDocVerify.checkDocParamSync(goodSrc, toks[0..gN], &gDrift)
        expect(gRes == 0 && gDrift == 0)

        let badSrc: Span<u8> = b"mod stale_docs\n/// Blends values using parameter `oldWeight`.\n/// - Parameter renamedBase: stale name\n/// - Parameters:\n///   - missingLimit: stale bullet\n/// @param ghostOut\n@inline(always)\npub fun blend(_ base: u64, weight: u64, clampMax: u64) -> u64 { base +% weight }\n"
        let bN: usize = lexSrc(badSrc, &toks)
        var bDrift: u32 = 0
        let bRes: u32 = DriverDocVerify.checkDocParamSync(badSrc, toks[0..bN], &bDrift)
        // All 4 stale doc-parameter references (`oldWeight`, `renamedBase`, `missingLimit`, `ghostOut`) caught!
        expect(bRes == 4 && bDrift == 4)
    }

    test "DriverDocVerify.checkDocParamSync reports ZERO false positives on real std/ modules" {
        let paths: Span<Str> = [
            "std/crypto/sha256.al",
            "std/crypto/hmac.al",
            "std/crypto/hkdf.al",
            "std/crypto/ml_kem.al",
            "std/math/stats.al",
            "std/core/error.al"
        ]
        var buf = Span<u8>(heap: 131_072)
        var toks = Span<u64>(heap: 32_768)
        defer { buf.deallocate()
            toks.deallocate() }
        var totalDrift: u32 = 0
        for idx in 0..paths.count {
            let n: usize = DriverFS.readFileInto(paths[idx], &buf, at: 0)
            if n != 0xFFFF_FFFF && n > 0 {
                let tn: usize = lexSrc(buf[0..n], &toks)
                let _d: u32 = DriverDocVerify.checkDocParamSync(buf[0..n], toks[0..tn], &totalDrift)
            }
        }
        expect(totalDrift == 0)
    }
}
