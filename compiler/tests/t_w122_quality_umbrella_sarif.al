/// Wave 122 (`t1258` / `W122-D` / `QAL-P0-1` + `QAL-P0-3`) — `@target(...)` Sibling Clone Exemption,
/// `// al:allow clones -- <reason>` Suppression, and Multi-File Clone Filtering (`proven mod`, `0` leaks).
proven mod compiler.tests.t_w122_quality_umbrella_sarif

use compiler.analyze.clones
use compiler.lexer.lexer

suite "W122-D — @target Sibling Clone Exemption & // al:allow clones -- <reason> Suppression" {
    test "1. Identical-name @target(neon) vs @target(scalar) siblings are exempt while distinct functions are still caught" {
        let src: Span<u8> = b"mod isa\npub @target(neon) fun mix(_ a: u64, _ b: u64) -> u64 {\n    var x: u64 = a *% 3 +% b\n    if x > 100 {\n        x = (x ^ 0x55) +% 17\n    } else {\n        x = (x +% 9) *% 5\n    }\n    x +% a +% b\n}\npub fun sep1(_ p: u32) -> u32 { p *% 11 +% 7 }\npub @target(scalar) fun mix(_ a: u64, _ b: u64) -> u64 {\n    var y: u64 = a *% 7 +% b\n    if y > 200 {\n        y = (y ^ 0xAA) +% 31\n    } else {\n        y = (y +% 4) *% 11\n    }\n    y +% a +% b\n}\npub fun sep2(_ q: u32) -> u32 { q ^ 0xFF }\npub @target(scalar) fun otherMix(_ a: u64, _ b: u64) -> u64 {\n    var z: u64 = a *% 9 +% b\n    if z > 300 {\n        z = (z ^ 0x33) +% 13\n    } else {\n        z = (z +% 2) *% 7\n    }\n    z +% a +% b\n}\n"
        var toks = Span<u64>(stack: 512)
        var scratch = Span<u8>(stack: 1024)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        var ids = Span<u32>(stack: 512)
        var tf = Span<u32>(stack: 512)
        var to = Span<u32>(stack: 512)
        let cur: usize = CloneKernel.appendFileStream(src, toks[0..tn], fileIdx: 0, sentinel: CloneKernel.sentinelBase(), &ids, &tf, &to, curPos: 0)
        var sa = Span<u32>(stack: 512)
        var rank = Span<u32>(stack: 512)
        var tmp = Span<u32>(stack: 512)
        var lcp = Span<u32>(stack: 512)
        var triples = Span<u32>(stack: 128)
        let pairs: usize = CloneKernel.findClonePairs(ids, n: cur, minimumTokens: 20, &sa, &rank, &tmp, &lcp, &triples)
        expect(pairs >= 2)
        var exemptCnt: usize = 0
        var keptCnt: usize = 0
        for p in 0..pairs {
            let offA = to[triples[p *% 3] as usize] as usize
            let offB = to[triples[p *% 3 +% 1] as usize] as usize
            if CloneKernel.isClonePairExempt(src, toks[0..tn], offA: offA, src, toks[0..tn], offB: offB) { exemptCnt +%= 1 }
            else { keptCnt +%= 1 }
        }
        // @target(neon) mix <-> @target(scalar) mix is exempt; mix <-> otherMix is kept!
        expect(exemptCnt >= 1 && keptCnt >= 1)
    }

    test "2. // al:allow clones -- <reason> suppresses clones while bare // al:allow clones without reason is rejected" {
        let withReason: Span<u8> = b"mod ok\n// al:allow clones -- intentional wire symmetry\npub fun f(_ x: u64) -> u64 { x +% 1 }\n"
        expect(CloneKernel.hasAllowClonesComment(withReason, atByteOff: 60))

        let noReason: Span<u8> = b"mod bad\n// al:allow clones\npub fun f(_ x: u64) -> u64 { x +% 1 }\n"
        expect(!CloneKernel.hasAllowClonesComment(noReason, atByteOff: 32))

        let emptyDash: Span<u8> = b"mod bad2\n// al:allow clones --   \npub fun f(_ x: u64) -> u64 { x +% 1 }\n"
        expect(!CloneKernel.hasAllowClonesComment(emptyDash, atByteOff: 40))

        let plain: Span<u8> = b"mod plain\npub fun f(_ x: u64) -> u64 { x +% 1 }\n"
        expect(!CloneKernel.hasAllowClonesComment(plain, atByteOff: 15))
    }
}
