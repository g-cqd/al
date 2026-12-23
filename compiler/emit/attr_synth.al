/// Protocol-Driven & `@derive` Auto-Synthesizer for `CaseIterable`, `OptionSet`, and `RawRepresentable` (`proven mod`).
///
/// Synthesizes zero-reflection `extend` methods during `PureDerive` auto-expansion directly from
/// Swift-style protocol conformances (no `@derive` required!) as well as backward-compatible `@derive(...)`:
/// - `enum E: CaseIterable` / `@derive(CaseIterable)` -> `caseCount() -> usize`, `caseAt(_ index: usize) -> E`
/// - `enum E: RawRepresentable` -> `rawValue() -> u32`, `fromRawValue(_ raw: u32) -> E` (unit enums)
/// - `struct F: OptionSet` / `@derive(OptionSet)` -> `isEmpty()`, `contains`, `union`, `intersection`
proven mod compiler.emit.attr_synth

use compiler.emit.synth_core

/// Stateless source-level `CaseIterable`, `OptionSet`, and `RawRepresentable` synthesizer.
pub struct AttrSynth {
    private static fun deriveListHasTrait(_ src: Span<u8>, lp: usize, hi: usize, _ traitName: Span<u8>) -> bool {
        let rp: usize = SynthCore.findByte(src, from: lp +% 1, hi: hi, ch: ')')
        if rp >= hi {
            return false
        }
        var p: usize = lp +% 1
        for p < rp limit 16 {
            p = SynthCore.skipHorizWs(src, pos0: p, hi: rp)
            let e: usize = SynthCore.scanIdentEnd(src, pos0: p, hi: rp)
            if e > p && SynthCore.eqWord(src, lo: p, hi: e, traitName) {
                return true
            }
            p = SynthCore.skipHorizWs(src, pos0: e, hi: rp)
            if p < rp && src[p] == ',' {
                p +%= 1
            } else {
                break
            }
        }
        false
    }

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

    private static fun hasDeriveSynthAt(_ src: Span<u8>, at i: usize, off: usize, end: usize) -> bool {
        if src[i] != '@' || !SynthCore.isAtLineStart(src, idx: i, off: off) || !SynthCore.matchAt(src, at: i, hi: end, b"@derive(") {
            return false
        }
        let le: usize = SynthCore.findByte(src, from: i +% 8, hi: end, ch: '\n')
        AttrSynth.deriveListHasTrait(src, lp: i +% 7, hi: le, b"CaseIterable")
            || AttrSynth.deriveListHasTrait(src, lp: i +% 7, hi: le, b"OptionSet")
    }

    /// Fast pre-scan returning `true` iff `src[off..off+len]` contains `@derive(CaseIterable|OptionSet)`
    /// or a protocol conformance `: CaseIterable` / `: OptionSet` / `: RawRepresentable` in non-comment code.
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
            if ((b == ':' || b == ',') && src[i +% 1] == ' ' && AttrSynth.hasAnyTargetTraitAt(src, at: i +% 2, end: end))
                || AttrSynth.hasDeriveSynthAt(src, at: i, off: off, end: end) {
                return true
            }
            i +%= 1
        }
        false
    }

    private static fun collectEnumCases(
        _ src: Span<u8>, openBrace: usize, cOffs: inout Span<u32>, cLens: inout Span<u32>, outEnd: inout Span<usize>
    ) -> usize {
        var nCases: usize = 0
        var depth: u32 = 1
        var i: usize = openBrace +% 1
        for i < src.count && depth > 0 limit 4096 {
            let b: u8 = src[i]
            if b == '{' || b == '}' {
                depth = b == '{' ? (depth +% 1) : (depth -% 1)
            } else if depth == 1 && SynthCore.matchAt(src, at: i, hi: src.count, b"case ") {
                let cs: usize = SynthCore.skipWs(src, pos0: i +% 5, hi: src.count)
                let ce: usize = SynthCore.scanIdentEnd(src, pos0: cs, hi: src.count)
                if ce > cs && nCases < cOffs.count {
                    cOffs[nCases] = cs as u32
                    cLens[nCases] = (ce -% cs) as u32
                    nCases +%= 1
                }
                i = ce
                continue
            }
            i +%= 1
        }
        outEnd[0] = i
        nCases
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
        _ src: Span<u8>, nStart: usize, nEnd: usize, _ cOffs: Span<u32>, _ cLens: Span<u32>, nCases: usize,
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
            SynthCore.pushUsize(k, &out, &pos)
            SynthCore.pushBytes(b" }\n", &out, &pos)
        }
        SynthCore.pushBytes(b"        }\n    }\n    pub static fun fromRawValue(_ raw: u32) -> ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b" {\n        switch raw {\n", &out, &pos)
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

    private static fun emitEnumSynths(
        _ src: Span<u8>, nStart: usize, nEnd: usize, ob: usize, endPos: usize,
        wantCI: bool, wantRR: bool, _ cOffs: Span<u32>, _ cLens: Span<u32>, nCases: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if wantCI && !AttrSynth.bodyContainsMethod(src, openBrace: ob, closeBrace: endPos, b"fun caseCount(") {
            AttrSynth.emitCaseIterableMethods(src, nStart: nStart, nEnd: nEnd, cOffs, cLens, nCases: nCases, &out, &pos)
        }
        if wantRR && !AttrSynth.bodyContainsMethod(src, openBrace: ob, closeBrace: endPos, b"fun rawValue(") {
            AttrSynth.emitRawRepMethods(src, nStart: nStart, nEnd: nEnd, cOffs, cLens, nCases: nCases, &out, &pos)
        }
    }

    private static fun processEnumHeader(
        _ src: Span<u8>, kwEnd: usize, le: usize, deriveMask: u32, out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        let nStart: usize = SynthCore.skipHorizWs(src, pos0: kwEnd, hi: le)
        let nEnd: usize = SynthCore.scanIdentEnd(src, pos0: nStart, hi: le)
        let ob: usize = SynthCore.findByte(src, from: nEnd, hi: src.count, ch: '{')
        if nEnd <= nStart || ob >= src.count {
            return le
        }
        let colon: usize = SynthCore.findByte(src, from: nEnd, hi: ob, ch: ':')
        let wantCI: bool = (deriveMask & 1) != 0 || (colon < ob && AttrSynth.protoListHasTrait(src, colon: colon, ob: ob, b"CaseIterable"))
        let wantRR: bool = colon < ob && AttrSynth.protoListHasTrait(src, colon: colon, ob: ob, b"RawRepresentable")
        if !wantCI && !wantRR {
            return le
        }
        var cOffs = Span<u32>(stack: 64)
        var cLens = Span<u32>(stack: 64)
        var endBox = Span<usize>(stack: 1)
        let nCases: usize = AttrSynth.collectEnumCases(src, openBrace: ob, &cOffs, &cLens, &endBox)
        if nCases > 0 {
            AttrSynth.emitEnumSynths(src, nStart: nStart, nEnd: nEnd, ob: ob, endPos: endBox[0], wantCI: wantCI, wantRR: wantRR, cOffs, cLens, nCases: nCases, &out, &pos)
        }
        endBox[0]
    }

    private static fun processStructHeader(
        _ src: Span<u8>, kwEnd: usize, le: usize, deriveMask: u32, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let nStart: usize = SynthCore.skipHorizWs(src, pos0: kwEnd, hi: le)
        let nEnd: usize = SynthCore.scanIdentEnd(src, pos0: nStart, hi: le)
        let ob: usize = SynthCore.findByte(src, from: nEnd, hi: src.count, ch: '{')
        if nEnd <= nStart || ob >= src.count {
            return
        }
        let colon: usize = SynthCore.findByte(src, from: nEnd, hi: ob, ch: ':')
        let wantOS: bool = (deriveMask & 2) != 0 || (colon < ob && AttrSynth.protoListHasTrait(src, colon: colon, ob: ob, b"OptionSet"))
        if wantOS && AttrSynth.bodyContainsMethod(src, openBrace: ob, closeBrace: SynthCore.findMatchingDelim(src, openIdx: ob, hi: src.count, openCh: '{', closeCh: '}'), b"rawValue:") {
            AttrSynth.emitOptionSetForStruct(src, nStart: nStart, nEnd: nEnd, ob: ob, &out, &pos)
        }
    }

    private static fun parseDeriveMask(_ src: Span<u8>, p: usize, le: usize) -> u32 {
        if !SynthCore.matchAt(src, at: p, hi: le, b"@derive(") {
            return 0
        }
        (AttrSynth.deriveListHasTrait(src, lp: p +% 7, hi: le, b"CaseIterable") ? 1 : 0)
        | (AttrSynth.deriveListHasTrait(src, lp: p +% 7, hi: le, b"OptionSet") ? 2 : 0)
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

    /// Synthesizes `CaseIterable`, `RawRepresentable`, and `OptionSet` extensions from protocol conformances & `@derive(...)`.
    pub static fun synthesizeModule(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        if !AttrSynth.containsSynthAttr(src, off: 0, len: src.count) {
            return
        }
        var lineStart: usize = 0
        var pendingMask: u32 = 0
        for lineStart < src.count limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: lineStart, hi: src.count, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(src, pos0: lineStart, hi: le)
            if p < le && src[p] == '@' {
                pendingMask |= AttrSynth.parseDeriveMask(src, p: p, le: le)
            } else {
                let q: usize = AttrSynth.skipTypeModifiers(src, p0: p, le: le)
                if SynthCore.matchAt(src, at: q, hi: le, b"enum ") {
                    let _end: usize = AttrSynth.processEnumHeader(src, kwEnd: q +% 5, le: le, deriveMask: pendingMask, &out, &pos)
                    pendingMask = 0
                } else if SynthCore.matchAt(src, at: q, hi: le, b"struct ") {
                    AttrSynth.processStructHeader(src, kwEnd: q +% 7, le: le, deriveMask: pendingMask, &out, &pos)
                    pendingMask = 0
                } else if p < le && !(src[p] == '/' && p +% 1 < le && src[p +% 1] == '/') {
                    pendingMask = 0
                }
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
