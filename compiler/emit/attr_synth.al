/// Protocol-Driven Auto-Synthesizer for `CaseIterable`, `OptionSet`, and `RawRepresentable` (`proven mod`).
///
/// Synthesizes zero-reflection `extend` methods during `PureDerive` auto-expansion strictly from
/// Swift-style protocol conformances (zero `@derive` boilerplate):
/// - `enum E: CaseIterable` -> `caseCount() -> usize`, `caseAt(_ index: usize) -> E`
/// - `enum E: RawRepresentable` -> `rawValue() -> u32`, `fromRawValue(_ raw: u32) -> E` (unit enums)
/// - `struct F: OptionSet` -> `isEmpty()`, `contains`, `union`, `intersection`
proven mod compiler.emit.attr_synth

use compiler.emit.synth_core

/// Stateless source-level `CaseIterable`, `OptionSet`, and `RawRepresentable` synthesizer.
pub struct AttrSynth {
    private static fun protoListHasTrait(_ src: Span<u8>, colon: usize, ob: usize, _ traitName: Span<u8>) -> bool {
        var i: usize = colon +% 1
        for i < ob limit 128 {
            if SynthCore.isIdentByte(src[i]) {
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: i, hi: ob)
                if SynthCore.eqWord(src, lo: i, hi: ne, traitName) {
                    return true
                }
                i = ne
            } else {
                i +%= 1
            }
        }
        false
    }

    private static fun hasAnyTargetTraitAt(_ src: Span<u8>, at i: usize, end: usize) -> bool {
        SynthCore.matchAt(src, at: i, hi: end, b"CaseIterable")
            || SynthCore.matchAt(src, at: i, hi: end, b"OptionSet")
            || SynthCore.matchAt(src, at: i, hi: end, b"RawRepresentable")
    }

    /// Fast pre-scan returning `true` iff `src[off..off+len]` contains a protocol conformance
    /// `: CaseIterable`, `: OptionSet`, or `: RawRepresentable` in non-comment code.
    pub static fun containsSynthAttr(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 11 || off > src.count || len > src.count -% off {
            return false
        }
        let end: usize = off +% len
        var i: usize = off
        for i +% 10 < end limit 262_144 {
            let b: u8 = src[i]
            if b == '/' && src[i +% 1] == '/' {
                i = SynthCore.findByte(src, from: i, hi: end, ch: '\n') +% 1
                continue
            }
            if b == ':' || b == ',' {
                let ts: usize = SynthCore.skipHorizWs(src, pos0: i +% 1, hi: end)
                if AttrSynth.hasAnyTargetTraitAt(src, at: ts, end: end) {
                    return true
                }
            }
            i +%= 1
        }
        false
    }

    private static fun parseCaseRawValue(_ src: Span<u8>, from after: usize, hi: usize, fallback: u32) -> u32 {
        if after >= hi || src[after] != '=' {
            return fallback
        }
        var p: usize = SynthCore.skipHorizWs(src, pos0: after +% 1, hi: hi)
        var acc: u32 = 0
        var saw = false
        for p < hi limit 16 {
            let b: u8 = src[p]
            if b >= '0' && b <= '9' {
                acc = (acc *% 10) +% ((b -% '0') as u32)
                saw = true
            } else if b != '_' {
                break
            }
            p +%= 1
        }
        saw ? acc : fallback
    }

    private static fun stepEnumChar(_ b: u8, _ nxt: u8, st: inout Span<u32>) -> usize {
        if st[1] != 0 {
            if b == '*' && nxt == '/' {
                st[1] = 0
                return 2
            }
            return 1
        }
        if b == '/' && nxt == '/' {
            return 0
        }
        if b == '/' && nxt == '*' {
            st[1] = 1
            return 2
        }
        if b == '{' {
            st[0] +%= 1
        } else if b == '}' && st[0] > 0 {
            st[0] -%= 1
        }
        1
    }

    private static fun stepEnumLineState(_ src: Span<u8>, lo: usize, hi: usize, st: inout Span<u32>) {
        var k: usize = lo
        for k < hi limit 2048 {
            let step: usize = AttrSynth.stepEnumChar(src[k], k +% 1 < hi ? src[k +% 1] : 0, &st)
            if step == 0 {
                return
            }
            k +%= step
        }
    }

    private static fun emitEnumSynths(
        _ src: Span<u8>, _ spanInfo: Span<usize>,
        wantFlags: u32, _ cOffs: Span<u32>, _ cLens: Span<u32>, _ cVals: Span<u32>, nCases: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if (wantFlags & 1) != 0 && !AttrSynth.bodyContainsMethod(src, openBrace: spanInfo[2], closeBrace: spanInfo[3], b"fun caseCount(") {
            AttrSynth.emitCaseIterableMethods(src, nStart: spanInfo[0], nEnd: spanInfo[1], cOffs, cLens, nCases: nCases, &out, &pos)
        }
        if (wantFlags & 2) != 0 && !AttrSynth.bodyContainsMethod(src, openBrace: spanInfo[2], closeBrace: spanInfo[3], b"fun rawValue(") {
            AttrSynth.emitRawRepMethods(src, nStart: spanInfo[0], nEnd: spanInfo[1], cOffs, cLens, cVals, nCases: nCases, &out, &pos)
        }
    }

    private static fun tryParseCaseLine(
        _ src: Span<u8>, p: usize, le: usize, cOffs: inout Span<u32>, cLens: inout Span<u32>, cVals: inout Span<u32>,
        st: inout Span<u32>
    ) -> i32 {
        if st[1] != 0 || st[0] != 1 || SynthCore.matchAt(src, at: p, hi: le, b"//") || !SynthCore.matchAt(src, at: p, hi: le, b"case ") {
            return 0
        }
        let cs: usize = SynthCore.skipHorizWs(src, pos0: p +% 5, hi: le)
        let ce: usize = SynthCore.scanIdentEnd(src, pos0: cs, hi: le)
        let after: usize = SynthCore.skipHorizWs(src, pos0: ce, hi: le)
        if after < le && src[after] == '(' {
            return -1
        }
        let n = st[2] as usize
        if ce > cs && n < cOffs.count {
            let v: u32 = AttrSynth.parseCaseRawValue(src, from: after, hi: le, fallback: st[3])
            cOffs[n] = cs as u32
            cLens[n] = (ce -% cs) as u32
            cVals[n] = v
            st[3] = v +% 1
            st[2] = (n +% 1) as u32
        }
        0
    }

    private static fun collectEnumCases(
        _ src: Span<u8>, openBrace: usize, cOffs: inout Span<u32>, cLens: inout Span<u32>, cVals: inout Span<u32>, outEnd: inout Span<usize>
    ) -> usize {
        var st = Span<u32>(stack: 4)
        st[0] = 1
        var lineStart: usize = openBrace +% 1
        for lineStart < src.count && st[0] > 0 limit 4096 {
            let le: usize = SynthCore.findByte(src, from: lineStart, hi: src.count, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(src, pos0: lineStart, hi: le)
            if AttrSynth.tryParseCaseLine(src, p: p, le: le, &cOffs, &cLens, &cVals, &st) < 0 {
                outEnd[0] = le
                return 0
            }
            AttrSynth.stepEnumLineState(src, lo: lineStart, hi: le, &st)
            lineStart = le < src.count ? (le +% 1) : src.count
        }
        outEnd[0] = lineStart
        st[2] as usize
    }

    private static fun bodyContainsMethod(_ src: Span<u8>, openBrace: usize, closeBrace: usize, _ needle: Span<u8>) -> bool {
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

    private static fun emitCaseIterableMethods(
        _ src: Span<u8>, nStart: usize, nEnd: usize, _ cOffs: Span<u32>, _ cLens: Span<u32>, nCases: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        SynthCore.pushBytes(b"\nextend ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b" {\n    pub static fun caseCount() -> usize { ", &out, &pos)
        SynthCore.pushUsize(nCases, &out, &pos)
        SynthCore.pushBytes(b" }\n    pub static fun caseAt(_ index: usize) -> ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b" {\n        switch index {\n", &out, &pos)
        for k in 0..nCases {
            SynthCore.pushBytes(b"            case ", &out, &pos)
            SynthCore.pushUsize(k, &out, &pos)
            SynthCore.pushBytes(b" { ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushByte('.', &out, &pos)
            let cLo = cOffs[k] as usize
            SynthCore.pushSlice(src, lo: cLo, hi: cLo +% (cLens[k] as usize), &out, &pos)
            SynthCore.pushBytes(b" }\n", &out, &pos)
        }
        SynthCore.pushBytes(b"            default { ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushByte('.', &out, &pos)
        let c0 = cOffs[0] as usize
        SynthCore.pushSlice(src, lo: c0, hi: c0 +% (cLens[0] as usize), &out, &pos)
        SynthCore.pushBytes(b" }\n        }\n    }\n}\n", &out, &pos)
    }

    private static fun emitRawRepMethods(
        _ src: Span<u8>, nStart: usize, nEnd: usize, _ cOffs: Span<u32>, _ cLens: Span<u32>, _ cVals: Span<u32>, nCases: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        SynthCore.pushBytes(b"\nextend ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b" {\n    pub fun rawValue() -> u32 {\n        switch self {\n", &out, &pos)
        for k in 0..nCases {
            SynthCore.pushBytes(b"            case .", &out, &pos)
            let cLo = cOffs[k] as usize
            SynthCore.pushSlice(src, lo: cLo, hi: cLo +% (cLens[k] as usize), &out, &pos)
            SynthCore.pushBytes(b" { ", &out, &pos)
            SynthCore.pushUsize(cVals[k] as usize, &out, &pos)
            SynthCore.pushBytes(b" }\n", &out, &pos)
        }
        SynthCore.pushBytes(b"        }\n    }\n    pub static fun fromRawValue(_ raw: u32) -> ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b" {\n        switch raw {\n", &out, &pos)
        for k in 0..nCases {
            SynthCore.pushBytes(b"            case ", &out, &pos)
            SynthCore.pushUsize(cVals[k] as usize, &out, &pos)
            SynthCore.pushBytes(b" { ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushByte('.', &out, &pos)
            let cLo = cOffs[k] as usize
            SynthCore.pushSlice(src, lo: cLo, hi: cLo +% (cLens[k] as usize), &out, &pos)
            SynthCore.pushBytes(b" }\n", &out, &pos)
        }
        SynthCore.pushBytes(b"            default { ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushByte('.', &out, &pos)
        let c0 = cOffs[0] as usize
        SynthCore.pushSlice(src, lo: c0, hi: c0 +% (cLens[0] as usize), &out, &pos)
        SynthCore.pushBytes(b" }\n        }\n    }\n}\n", &out, &pos)
    }

    private static fun emitOptionSetUnionOrInter(
        _ src: Span<u8>, nStart: usize, nEnd: usize, isUnion: bool, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        SynthCore.pushBytes(isUnion ? b"    pub fun union(_ other: " : b"    pub fun intersection(_ other: ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b") -> ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b" { ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(isUnion ? b"(rawValue: self.rawValue | other.rawValue) }\n" : b"(rawValue: self.rawValue & other.rawValue) }\n", &out, &pos)
    }

    private static fun emitOptionSetForStruct(
        _ src: Span<u8>, nStart: usize, nEnd: usize, ob: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if nEnd <= nStart || ob >= src.count {
            return
        }
        let cb: usize = SynthCore.findMatchingDelim(src, openIdx: ob, hi: src.count, openCh: '{', closeCh: '}')
        let hasIsEmpty: bool = AttrSynth.bodyContainsMethod(src, openBrace: ob, closeBrace: cb, b"fun isEmpty(")
            || AttrSynth.bodyContainsMethod(src, openBrace: ob, closeBrace: cb, b"var isEmpty:")
        let hasContains: bool = AttrSynth.bodyContainsMethod(src, openBrace: ob, closeBrace: cb, b"fun contains(")
        let hasUnion: bool = AttrSynth.bodyContainsMethod(src, openBrace: ob, closeBrace: cb, b"fun union(")
        let hasInter: bool = AttrSynth.bodyContainsMethod(src, openBrace: ob, closeBrace: cb, b"fun intersection(")
        if hasIsEmpty && hasContains && hasUnion && hasInter {
            return
        }
        SynthCore.pushBytes(b"\nextend ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b" {\n", &out, &pos)
        if !hasIsEmpty {
            SynthCore.pushBytes(b"    pub fun isEmpty() -> bool { self.rawValue == 0 }\n", &out, &pos)
        }
        if !hasContains {
            SynthCore.pushBytes(b"    pub fun contains(_ other: ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushBytes(b") -> bool { (self.rawValue & other.rawValue) == other.rawValue }\n", &out, &pos)
        }
        if !hasUnion {
            AttrSynth.emitOptionSetUnionOrInter(src, nStart: nStart, nEnd: nEnd, isUnion: true, &out, &pos)
        }
        if !hasInter {
            AttrSynth.emitOptionSetUnionOrInter(src, nStart: nStart, nEnd: nEnd, isUnion: false, &out, &pos)
        }
        SynthCore.pushBytes(b"}\n", &out, &pos)
    }

    private static fun processEnumHeader(
        _ src: Span<u8>, kwEnd: usize, le: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        let nStart: usize = SynthCore.skipHorizWs(src, pos0: kwEnd, hi: le)
        let nEnd: usize = SynthCore.scanIdentEnd(src, pos0: nStart, hi: le)
        let ob: usize = SynthCore.findByte(src, from: nEnd, hi: src.count, ch: '{')
        if nEnd <= nStart || ob >= src.count {
            return le
        }
        let colon: usize = SynthCore.findByte(src, from: nEnd, hi: ob, ch: ':')
        let wantCI: bool = colon < ob && AttrSynth.protoListHasTrait(src, colon: colon, ob: ob, b"CaseIterable")
        let wantRR: bool = colon < ob && AttrSynth.protoListHasTrait(src, colon: colon, ob: ob, b"RawRepresentable")
        if !wantCI && !wantRR {
            return le
        }
        var cOffs = Span<u32>(stack: 64)
        var cLens = Span<u32>(stack: 64)
        var cVals = Span<u32>(stack: 64)
        var endBox = Span<usize>(stack: 1)
        let nCases: usize = AttrSynth.collectEnumCases(src, openBrace: ob, &cOffs, &cLens, &cVals, &endBox)
        if nCases > 0 {
            var spanInfo = Span<usize>(stack: 4)
            spanInfo[0] = nStart
            spanInfo[1] = nEnd
            spanInfo[2] = ob
            spanInfo[3] = endBox[0]
            AttrSynth.emitEnumSynths(src, spanInfo, wantFlags: (wantCI ? 1 : 0) | (wantRR ? 2 : 0), cOffs, cLens, cVals, nCases: nCases, &out, &pos)
        }
        endBox[0]
    }

    private static fun processStructHeader(
        _ src: Span<u8>, kwEnd: usize, le: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let nStart: usize = SynthCore.skipHorizWs(src, pos0: kwEnd, hi: le)
        let nEnd: usize = SynthCore.scanIdentEnd(src, pos0: nStart, hi: le)
        let ob: usize = SynthCore.findByte(src, from: nEnd, hi: src.count, ch: '{')
        if nEnd <= nStart || ob >= src.count {
            return
        }
        let colon: usize = SynthCore.findByte(src, from: nEnd, hi: ob, ch: ':')
        let wantOS: bool = colon < ob && AttrSynth.protoListHasTrait(src, colon: colon, ob: ob, b"OptionSet")
        if wantOS && AttrSynth.bodyContainsMethod(src, openBrace: ob, closeBrace: SynthCore.findMatchingDelim(src, openIdx: ob, hi: src.count, openCh: '{', closeCh: '}'), b"rawValue:") {
            AttrSynth.emitOptionSetForStruct(src, nStart: nStart, nEnd: nEnd, ob: ob, &out, &pos)
        }
    }

    private static fun skipTypeModifiers(_ src: Span<u8>, p0: usize, le: usize) -> usize {
        var q: usize = p0
        if SynthCore.matchAt(src, at: q, hi: le, b"pub ") {
            q = SynthCore.skipHorizWs(src, pos0: q +% 4, hi: le)
        }
        if SynthCore.matchAt(src, at: q, hi: le, b"packed ") || SynthCore.matchAt(src, at: q, hi: le, b"linear ") {
            q = SynthCore.skipHorizWs(src, pos0: q +% 7, hi: le)
        } else if SynthCore.matchAt(src, at: q, hi: le, b"local ") {
            q = SynthCore.skipHorizWs(src, pos0: q +% 6, hi: le)
        }
        q
    }

    /// Synthesizes `CaseIterable`, `RawRepresentable`, and `OptionSet` extensions from protocol conformances.
    pub static fun synthesizeModule(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        if !AttrSynth.containsSynthAttr(src, off: 0, len: src.count) {
            return
        }
        var lineStart: usize = 0
        for lineStart < src.count limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: lineStart, hi: src.count, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(src, pos0: lineStart, hi: le)
            let q: usize = AttrSynth.skipTypeModifiers(src, p0: p, le: le)
            if SynthCore.matchAt(src, at: q, hi: le, b"enum ") {
                let _end: usize = AttrSynth.processEnumHeader(src, kwEnd: q +% 5, le: le, &out, &pos)
            } else if SynthCore.matchAt(src, at: q, hi: le, b"struct ") {
                AttrSynth.processStructHeader(src, kwEnd: q +% 7, le: le, &out, &pos)
            }
            lineStart = le < src.count ? (le +% 1) : src.count
        }
    }
}

test "AttrSynth auto-synthesizes CaseIterable, RawRepresentable & OptionSet from protocol conformances without @derive" {
    let src: Span<u8> = b"pub enum Mode: CaseIterable, RawRepresentable {\n    case fast\n    case safe\n}\npub struct Flags: OptionSet {\n    pub let rawValue: u64\n}\n"
    expect(AttrSynth.containsSynthAttr(src, off: 0, len: src.count))
    var out = Span<u8>(stack: 2048)
    var pos = Span<usize>(stack: 1)
    AttrSynth.synthesizeModule(src, &out, &pos)
    expect(pos[0] > 200)
}
