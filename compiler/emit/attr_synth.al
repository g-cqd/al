/// Pure `@derive(CaseIterable)` & `@derive(OptionSet)` Auto-Synthesizer (`proven mod`).
///
/// Synthesizes zero-reflection `extend` methods during `PureDerive` auto-expansion:
/// - `@derive(...CaseIterable...)` on enums -> `pub static fun caseCount() -> usize` and `caseAt(_ index: usize) -> E`
/// - `@derive(...OptionSet...)` on bitflag structs -> `isEmpty`, `contains`, `union`, `intersection`
proven mod compiler.emit.attr_synth

use compiler.emit.synth_core

/// Stateless source-level `@derive(CaseIterable, OptionSet)` synthesizer.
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

    /// Fast pre-scan returning `true` iff `src[off..off+len]` contains `@derive(...CaseIterable...)` or `@derive(...OptionSet...)`.
    pub static fun containsSynthAttr(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 16 || off > src.count || len > src.count -% off {
            return false
        }
        let end: usize = off +% len
        let lim: usize = end -% 8
        for i in off..lim {
            if src[i] == '@' && SynthCore.isAtLineStart(src, idx: i, off: off)
                && SynthCore.matchAt(src, at: i, hi: end, b"@derive(") {
                let le: usize = SynthCore.findByte(src, from: i +% 8, hi: end, ch: '\n')
                if AttrSynth.deriveListHasTrait(src, lp: i +% 7, hi: le, b"CaseIterable")
                    || AttrSynth.deriveListHasTrait(src, lp: i +% 7, hi: le, b"OptionSet") {
                    return true
                }
            }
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

    private static fun emitCaseIterableForEnum(
        _ src: Span<u8>, enumStart: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        let nStart: usize = SynthCore.skipWs(src, pos0: enumStart, hi: src.count)
        let nEnd: usize = SynthCore.scanIdentEnd(src, pos0: nStart, hi: src.count)
        let ob: usize = SynthCore.findByte(src, from: nEnd, hi: src.count, ch: '{')
        if nEnd <= nStart || ob >= src.count {
            return ob
        }
        var cOffs = Span<u32>(stack: 64)
        var cLens = Span<u32>(stack: 64)
        var endBox = Span<usize>(stack: 1)
        let nCases: usize = AttrSynth.collectEnumCases(src, openBrace: ob, &cOffs, &cLens, &endBox)
        if nCases == 0 {
            return endBox[0]
        }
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
        endBox[0]
    }

    private static fun emitOptionSetForStruct(
        _ src: Span<u8>, stStart: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        let nStart: usize = SynthCore.skipWs(src, pos0: stStart, hi: src.count)
        let nEnd: usize = SynthCore.scanIdentEnd(src, pos0: nStart, hi: src.count)
        if nEnd <= nStart {
            return nEnd
        }
        SynthCore.pushBytes(b"\nextend ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b" {\n    pub fun isEmpty() -> bool { self.rawValue == 0 }\n    pub fun contains(_ other: ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b") -> bool { (self.rawValue & other.rawValue) == other.rawValue }\n    pub fun union(_ other: ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b") -> ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b" { ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b"(rawValue: self.rawValue | other.rawValue) }\n    pub fun intersection(_ other: ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b") -> ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b" { ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b"(rawValue: self.rawValue & other.rawValue) }\n}\n", &out, &pos)
        nEnd
    }

    private static fun findKeywordAfter(_ src: Span<u8>, start: usize, _ kw: Span<u8>) -> usize {
        var j: usize = start
        for j +% kw.count < src.count limit 96 {
            if SynthCore.matchAt(src, at: j, hi: src.count, kw) {
                return j +% kw.count
            }
            j +%= 1
        }
        0
    }

    /// Synthesizes `@derive(CaseIterable)` and `@derive(OptionSet)` extensions into `out[pos[0]...]`.
    pub static fun synthesizeModule(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        if !AttrSynth.containsSynthAttr(src, off: 0, len: src.count) {
            return
        }
        var i: usize = 0
        for i < src.count limit 65_536 {
            if src[i] == '@' && SynthCore.isAtLineStart(src, idx: i, off: 0)
                && SynthCore.matchAt(src, at: i, hi: src.count, b"@derive(") {
                let le: usize = SynthCore.findByte(src, from: i +% 8, hi: src.count, ch: '\n')
                var nextI: usize = le
                if AttrSynth.deriveListHasTrait(src, lp: i +% 7, hi: le, b"CaseIterable") {
                    let k: usize = AttrSynth.findKeywordAfter(src, start: le, b"enum ")
                    if k > 0 {
                        nextI = AttrSynth.emitCaseIterableForEnum(src, enumStart: k, &out, &pos)
                    }
                }
                if AttrSynth.deriveListHasTrait(src, lp: i +% 7, hi: le, b"OptionSet") {
                    let k: usize = AttrSynth.findKeywordAfter(src, start: le, b"struct ")
                    if k > 0 {
                        nextI = AttrSynth.emitOptionSetForStruct(src, stStart: k, &out, &pos)
                    }
                }
                i = nextI > i ? nextI : (i +% 8)
            } else {
                i +%= 1
            }
        }
    }
}

test "AttrSynth synthesizes @derive(CaseIterable) and @derive(OptionSet) extensions cleanly" {
    let src: Span<u8> = b"mod m\n@derive(CaseIterable)\npub enum Dir { case n\n case s }\n@derive(OptionSet)\npub struct Perms { pub let rawValue: u64 }\n"
    expect(AttrSynth.containsSynthAttr(src, off: 0, len: src.count))
    var out = Span<u8>(stack: 4096)
    var pos = Span<usize>(stack: 1)
    AttrSynth.synthesizeModule(src, &out, &pos)
    expect(pos[0] > 200)
}
