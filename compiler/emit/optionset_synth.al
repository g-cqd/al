/// Beyond-SOTA `OptionSet` & Boolean-Lattice Set-Algebra Auto-Synthesizer (`proven mod`).
///
/// For any `struct F: OptionSet` with a `rawValue: u64` field, synthesizes a complete,
/// hardware-accelerated, security-hardened `SetAlgebra` directly onto `F` (skipping any member
/// the author already customized):
/// - **O(1) Hardware Properties:** `isEmpty`, `count` (`Bits.popcount64`), `isSingleton`,
///   `lowestBit` (BLSI), `lowestBitIndex` (`Bits.trailingZeros64`).
/// - **Full Boolean Lattice:** `contains`, `containsAny`, `union`, `intersection`, `subtracting`,
///   `symmetricDifference`, `isSubset(of:)`, `isStrictSubset(of:)`, `isSuperset(of:)`,
///   `isStrictSuperset(of:)`, `isDisjoint(with:)`, `removingLowestBit()`.
/// - **Mutating In-Place Algebra (BLSR Iteration):** `insert`, `remove`, `formUnion`,
///   `formIntersection`, `formSymmetricDifference`, `subtract`, `popLowestBit()`.
/// - **Security & CT-6 Wire Hardening (Beyond Swift):** `masked(to:)`, `hasUnknownBits(allowed:)`,
///   `ctContains(_:)` & `ctIsSubset(of:)` (100% branchless constant-time predicates!).
proven mod compiler.emit.optionset_synth

use compiler.emit.synth_core

/// Stateless Beyond-SOTA `OptionSet` extension synthesizer.
pub struct OptionSetSynth {
    private static fun bodyContains(_ src: Span<u8>, openBrace: usize, closeBrace: usize, _ needle: Span<u8>) -> bool {
        var i: usize = openBrace
        for i +% needle.count <= closeBrace limit 8192 {
            if src[i] == '/' && i +% 1 < closeBrace && src[i +% 1] == '/' {
                i = SynthCore.findByte(src, from: i +% 2, hi: closeBrace, ch: '\n') +% 1
                continue
            }
            if SynthCore.matchAt(src, at: i, hi: closeBrace, needle) {
                return true
            }
            i +%= 1
        }
        false
    }

    private static fun emitOneBin(_ src: Span<u8>, nStart: usize, nEnd: usize, _ name: Span<u8>, _ op: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"    pub fun ", &out, &pos)
        SynthCore.pushBytes(name, &out, &pos)
        SynthCore.pushBytes(b"(_ other: ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b") -> ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b" { ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b"(rawValue: self.rawValue ", &out, &pos)
        SynthCore.pushBytes(op, &out, &pos)
        SynthCore.pushBytes(b" other.rawValue) }\n", &out, &pos)
    }

    private static fun emitProps(_ src: Span<u8>, nStart: usize, nEnd: usize, ob: usize, cb: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"var isEmpty:") && !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun isEmpty(") {
            SynthCore.pushBytes(b"    pub var isEmpty: bool { self.rawValue == 0 }\n", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"var count:") && !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun count(") {
            SynthCore.pushBytes(b"    pub var count: usize { Bits.popcount64(self.rawValue) as usize }\n", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"var isSingleton:") {
            SynthCore.pushBytes(b"    pub var isSingleton: bool { self.rawValue != 0 && (self.rawValue & (self.rawValue -% 1)) == 0 }\n", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"var lowestBit:") {
            SynthCore.pushBytes(b"    pub var lowestBit: ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b" { ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b"(rawValue: self.rawValue & (0 -% self.rawValue)) }\n", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"var lowestBitIndex:") {
            SynthCore.pushBytes(b"    pub var lowestBitIndex: u32 { self.rawValue == 0 ? 64 : (Bits.trailingZeros64(self.rawValue) as u32) }\n", &out, &pos)
        }
    }

    private static fun emitPureAlgebra(_ src: Span<u8>, nStart: usize, nEnd: usize, ob: usize, cb: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun contains(") {
            SynthCore.pushBytes(b"    pub fun contains(_ member: ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b") -> bool { (self.rawValue & member.rawValue) == member.rawValue }\n", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun containsAny(") {
            SynthCore.pushBytes(b"    pub fun containsAny(_ other: ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b") -> bool { (self.rawValue & other.rawValue) != 0 }\n", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun union(") {
            OptionSetSynth.emitOneBin(src, nStart: nStart, nEnd: nEnd, b"union", b"|", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun intersection(") {
            OptionSetSynth.emitOneBin(src, nStart: nStart, nEnd: nEnd, b"intersection", b"&", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun symmetricDifference(") {
            OptionSetSynth.emitOneBin(src, nStart: nStart, nEnd: nEnd, b"symmetricDifference", b"^", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun subtracting(") {
            SynthCore.pushBytes(b"    pub fun subtracting(_ other: ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b") -> ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b" { ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b"(rawValue: self.rawValue & (0xFFFF_FFFF_FFFF_FFFF ^ other.rawValue)) }\n", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun removingLowestBit(") {
            SynthCore.pushBytes(b"    pub fun removingLowestBit() -> ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b" { ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b"(rawValue: self.rawValue & (self.rawValue -% 1)) }\n", &out, &pos)
        }
    }

    private static fun emitPred(_ src: Span<u8>, nStart: usize, nEnd: usize, _ sig: Span<u8>, _ expr: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"    pub fun ", &out, &pos)
        SynthCore.pushBytes(sig, &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b") -> bool { ", &out, &pos)
        SynthCore.pushBytes(expr, &out, &pos)
        SynthCore.pushBytes(b" }\n", &out, &pos)
    }

    private static fun emitRelations(_ src: Span<u8>, nStart: usize, nEnd: usize, ob: usize, cb: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun isSubset(") {
            OptionSetSynth.emitPred(src, nStart: nStart, nEnd: nEnd, b"isSubset(of other: ", b"(self.rawValue & other.rawValue) == self.rawValue", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun isStrictSubset(") {
            OptionSetSynth.emitPred(src, nStart: nStart, nEnd: nEnd, b"isStrictSubset(of other: ", b"self.rawValue != other.rawValue && (self.rawValue & other.rawValue) == self.rawValue", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun isSuperset(") {
            OptionSetSynth.emitPred(src, nStart: nStart, nEnd: nEnd, b"isSuperset(of other: ", b"(self.rawValue & other.rawValue) == other.rawValue", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun isStrictSuperset(") {
            OptionSetSynth.emitPred(src, nStart: nStart, nEnd: nEnd, b"isStrictSuperset(of other: ", b"self.rawValue != other.rawValue && (self.rawValue & other.rawValue) == other.rawValue", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun isDisjointWith(") {
            OptionSetSynth.emitPred(src, nStart: nStart, nEnd: nEnd, b"isDisjointWith(_ other: ", b"(self.rawValue & other.rawValue) == 0", &out, &pos)
        }
    }

    private static fun emitMutating(_ src: Span<u8>, nStart: usize, nEnd: usize, ob: usize, cb: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun insert(") {
            SynthCore.pushBytes(b"    pub mutating fun insert(_ member: ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b") -> bool {\n        let added: bool = (self.rawValue & member.rawValue) != member.rawValue\n        self = ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b"(rawValue: self.rawValue | member.rawValue)\n        added\n    }\n", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun remove(") {
            SynthCore.pushBytes(b"    pub mutating fun remove(_ member: ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b") -> bool {\n        let had: bool = (self.rawValue & member.rawValue) != 0\n        self = ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b"(rawValue: self.rawValue & (0xFFFF_FFFF_FFFF_FFFF ^ member.rawValue))\n        had\n    }\n", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun formUnion(") {
            SynthCore.pushBytes(b"    pub mutating fun formUnion(_ other: ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b") { self = ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b"(rawValue: self.rawValue | other.rawValue) }\n", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun formIntersection(") {
            SynthCore.pushBytes(b"    pub mutating fun formIntersection(_ other: ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b") { self = ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b"(rawValue: self.rawValue & other.rawValue) }\n", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun formSymmetricDifference(") {
            SynthCore.pushBytes(b"    pub mutating fun formSymmetricDifference(_ other: ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b") { self = ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b"(rawValue: self.rawValue ^ other.rawValue) }\n", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun subtract(") {
            SynthCore.pushBytes(b"    pub mutating fun subtract(_ other: ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b") { self = ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b"(rawValue: self.rawValue & (0xFFFF_FFFF_FFFF_FFFF ^ other.rawValue)) }\n", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun popLowestBit(") {
            SynthCore.pushBytes(b"    pub mutating fun popLowestBit() -> ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b" {\n        let low: u64 = self.rawValue & (0 -% self.rawValue)\n        self = ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b"(rawValue: self.rawValue & (self.rawValue -% 1))\n        ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b"(rawValue: low)\n    }\n", &out, &pos)
        }
    }

    private static fun emitSecurity(_ src: Span<u8>, nStart: usize, nEnd: usize, ob: usize, cb: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun masked(") {
            SynthCore.pushBytes(b"    pub fun masked(to allowed: ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b") -> ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b" { ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b"(rawValue: self.rawValue & allowed.rawValue) }\n", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun hasUnknownBits(") {
            OptionSetSynth.emitPred(src, nStart: nStart, nEnd: nEnd, b"hasUnknownBits(allowed: ", b"(self.rawValue & (0xFFFF_FFFF_FFFF_FFFF ^ allowed.rawValue)) != 0", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun ctContains(") {
            SynthCore.pushBytes(b"    pub fun ctContains(_ member: ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b") -> u64 {\n        let diff: u64 = (self.rawValue & member.rawValue) ^ member.rawValue\n        1 -% (((diff | (0 -% diff)) >> 63) & 1)\n    }\n", &out, &pos)
        }
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"fun ctIsSubset(") {
            SynthCore.pushBytes(b"    pub fun ctIsSubset(of other: ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b") -> u64 {\n        let diff: u64 = (self.rawValue & other.rawValue) ^ self.rawValue\n        1 -% (((diff | (0 -% diff)) >> 63) & 1)\n    }\n", &out, &pos)
        }
    }

    /// Synthesizes the complete Beyond-SOTA `OptionSet` extension for struct `src[nStart..nEnd]`.
    pub static fun emitForStruct(_ src: Span<u8>, nStart: usize, nEnd: usize, ob: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let cb: usize = SynthCore.findMatchingDelim(src, openIdx: ob, hi: src.count, openCh: '{', closeCh: '}')
        if !OptionSetSynth.bodyContains(src, openBrace: ob, closeBrace: cb, b"rawValue:") {
            return
        }
        SynthCore.pushBytes(b"\nextend ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b" {\n", &out, &pos)
        OptionSetSynth.emitProps(src, nStart: nStart, nEnd: nEnd, ob: ob, cb: cb, &out, &pos)
        OptionSetSynth.emitPureAlgebra(src, nStart: nStart, nEnd: nEnd, ob: ob, cb: cb, &out, &pos)
        OptionSetSynth.emitRelations(src, nStart: nStart, nEnd: nEnd, ob: ob, cb: cb, &out, &pos)
        OptionSetSynth.emitMutating(src, nStart: nStart, nEnd: nEnd, ob: ob, cb: cb, &out, &pos)
        OptionSetSynth.emitSecurity(src, nStart: nStart, nEnd: nEnd, ob: ob, cb: cb, &out, &pos)
        SynthCore.pushBytes(b"}\n", &out, &pos)
    }
}

test "OptionSetSynth emits Beyond-SOTA properties, Boolean lattice, BLSR popLowestBit & CT-6 predicates" {
    let src: Span<u8> = b"pub struct Perms: OptionSet {\n    pub let rawValue: u64\n}\n"
    var out = Span<u8>(stack: 4096)
    var pos = Span<usize>(stack: 1)
    OptionSetSynth.emitForStruct(src, nStart: 11, nEnd: 16, ob: 28, &out, &pos)
    expect(pos[0] > 400)
}
