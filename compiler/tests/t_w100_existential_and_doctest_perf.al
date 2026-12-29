/// Wave 100 (`t1145` / `W100-A`): Hoisted Single-Pass `ExistentialSynth`, Raised 64-Field/64-Proto
/// Capacities, Quote/Char-Safe Scanning, & Target-Only `DocTestExtract` (`proven mod`, `0` leaks).
proven mod compiler.tests.t_w100_existential_and_doctest_perf

use compiler.driver.al_derive
use compiler.emit.existential_synth
use compiler.emit.synth_core

/// Protocol used with a 20-field (> old 16-field limit) struct behind `inout any WideAccum`.
pub protocol WideAccum {
    mutating fun bumpLast(_ delta: u64) -> u64 spec { effects no_alloc, no_recursion }
}

/// 20-field struct proving the raised 64-field `ExistentialSynth` capacity end-to-end at runtime.
pub struct TwentyFields: WideAccum {
    pub var f0: u64
    pub var f1: u64
    pub var f2: u64
    pub var f3: u64
    pub var f4: u64
    pub var f5: u64
    pub var f6: u64
    pub var f7: u64
    pub var f8: u64
    pub var f9: u64
    pub var f10: u64
    pub var f11: u64
    pub var f12: u64
    pub var f13: u64
    pub var f14: u64
    pub var f15: u64
    pub var f16: u64
    pub var f17: u64
    pub var f18: u64
    pub var f19: u64

    pub mutating fun bumpLast(_ delta: u64) -> u64 spec { effects no_alloc, no_recursion } {
        self.f19 = self.f19 +% delta
        self.f0 +% self.f19
    }
}

private fun invokeWide(_ acc: inout any WideAccum, _ d: u64) -> u64 { acc.bumpLast(d) }

private fun hasSlice(_ buf: Span<u8>, len: usize, _ pat: Span<u8>) -> bool {
    if pat.count == 0 || len < pat.count { return false }
    let lim: usize = len -% pat.count +% 1
    for i in 0..lim { if SynthCore.matchAt(buf, at: i, hi: len, pat) { return true } }
    false
}

suite "W100-A: Hoisted ExistentialSynth, 64-Field Capacity & Target-Only DocTest Extraction" {
    test "hoisted collectUniverseAnyInfo skips untouched & unreferenced-protocol files (0 bloat) and survives escaped quotes/char literals" {
        let f0: Span<u8> = b"mod a\npub fun q() -> u8 { let _s: Span<u8> = b\"\\\"any Fake\\\"\"; '\"' }\n"
        let f1: Span<u8> = b"mod b\npub protocol UnusedProto { fun x() -> u64 }\n"
        let f2: Span<u8> = b"mod c\npub protocol LiveProto { fun ping() -> u64 }\npub struct LiveImpl: LiveProto { pub let v: u64\n pub fun ping() -> u64 { self.v } }\n"
        let f3: Span<u8> = b"mod d\npub fun run(_ p: inout any LiveProto) -> u64 { p.ping() }\n"

        var uni = Span<u8>(heap: 1024)
        defer { uni.deallocate() }
        var pos = Span<usize>(stack: 1)
        SynthCore.pushSlice(f0, lo: 0, hi: f0.count, &uni, &pos)
        SynthCore.pushSlice(f1, lo: 0, hi: f1.count, &uni, &pos)
        SynthCore.pushSlice(f2, lo: 0, hi: f2.count, &uni, &pos)
        SynthCore.pushSlice(f3, lo: 0, hi: f3.count, &uni, &pos)
        let uniLen: usize = pos[0]

        var anySpan = Span<usize>(stack: 128)
        var refMask = Span<u64>(stack: 1)
        let anyCnt: usize = ExistentialSynth.collectUniverseAnyInfo(uni[0..uniLen], &anySpan, &refMask)
        // Only LiveProto is referenced (NOT Fake inside string, NOT UnusedProto); bit 0 set in refMask!
        expect(anyCnt == 1 && (refMask[0] & 1) != 0)

        var out = Span<u8>(heap: 8192)
        defer { out.deallocate() }
        // Fast-path: untouched file f0 & unreferenced-protocol file f1 both return 0 (zero bloat!)
        expect(ExistentialSynth.expandSourceWithRefs(f0, universe: uni[0..uniLen], anySpan, anyCnt: anyCnt, refMask: refMask[0], &out) == 0)
        expect(ExistentialSynth.expandSourceWithRefs(f1, universe: uni[0..uniLen], anySpan, anyCnt: anyCnt, refMask: refMask[0], &out) == 0)
        // Protocol-declaring file f2 synthesizes AlRefAnyLiveProto; caller file f3 rewrites inout any LiveProto
        let n2: usize = ExistentialSynth.expandSourceWithRefs(f2, universe: uni[0..uniLen], anySpan, anyCnt: anyCnt, refMask: refMask[0], &out)
        expect(n2 > f2.count && hasSlice(out, len: n2, b"local struct AlRefAnyLiveProto"))
        let n3: usize = ExistentialSynth.expandSourceWithRefs(f3, universe: uni[0..uniLen], anySpan, anyCnt: anyCnt, refMask: refMask[0], &out)
        expect(n3 > f3.count && hasSlice(out, len: n3, b"inout AlRefAnyLiveProto"))
    }

    test "20-field struct (> old 16-field cap) works end-to-end behind inout any WideAccum with 0 leaks" {
        var tf = TwentyFields(
            f0: 10, f1: 1, f2: 2, f3: 3, f4: 4, f5: 5, f6: 6, f7: 7, f8: 8, f9: 9,
            f10: 10, f11: 11, f12: 12, f13: 13, f14: 14, f15: 15, f16: 16, f17: 17, f18: 18, f19: 32
        )
        var refAcc: any WideAccum = any WideAccum(&tf)
        let s1: u64 = invokeWide(&refAcc, 5)
        let s2: u64 = invokeWide(&refAcc, 3)
        expect(s1 == 47 && s2 == 50 && tf.f19 == 40 && tf.f0 == 10)
    }

    test "DriverDerive modeCode 108 (--doc) extracts doctests ONLY for the target file, skipping imported dependencies" {
        let dep: Span<u8> = b"/// ```al\n/// expect(1 == 1)\n/// ```\nmod dep\npub fun helper() -> u64 { 1 }\n"
        let tgt: Span<u8> = b"/// ```al\n/// expect(2 == 2)\n/// ```\nmod tgt\npub fun main() -> i32 { 0 }\n"
        var pool = Span<u8>(heap: 8192)
        defer { pool.deallocate() }
        for i in 0..dep.count { pool[i] = dep[i] }
        let tgtOff: usize = dep.count +% 1
        for i in 0..tgt.count { pool[tgtOff +% i] = tgt[i] }
        var meta = Span<u32>(stack: 4)
        meta[0] = 0
        meta[1] = dep.count as u32
        meta[2] = tgtOff as u32
        meta[3] = tgt.count as u32
        var order = Span<u32>(stack: 2)
        order[0] = 0
        order[1] = 1
        var errOut = Span<u32>(stack: 4)
        expect(DriverDerive.expandEligibleInPool(modeCode: 108, fileCount: 2, order, &pool, &meta, &errOut))
        // Imported dep (idx 0) was NOT expanded for doctests; target file (idx 1) WAS expanded!
        expect((meta[1] as usize) == dep.count && (meta[3] as usize) > tgt.count)
    }
}
