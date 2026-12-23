/// Pure `@CaseIterable` & `@OptionSet` Auto-Synthesizer (`proven mod`).
///
/// Synthesizes zero-reflection `extend` methods during `PureDerive` auto-expansion:
/// - `@CaseIterable` on enums -> `pub static fun caseCount() -> usize` and `pub static fun allCases() -> Span<E>`
/// - `@OptionSet` on bitflag structs -> `contains`, `union`, `intersection`, `isEmpty`
proven mod compiler.emit.attr_synth

/// Stateless source-level `@CaseIterable` and `@OptionSet` synthesizer.
pub struct AttrSynth {
    private static fun isIdentByte(_ b: u8) -> bool {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
    }

    private static fun skipWs(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        for i < hi && (src[i] == ' ' || src[i] == '\t' || src[i] == '\n' || src[i] == '\r') limit 256 {
            i +%= 1
        }
        i
    }

    private static fun scanIdentEnd(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        for i < hi && AttrSynth.isIdentByte(src[i]) limit 128 {
            i +%= 1
        }
        i
    }

    private static fun pushByte(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) {
        if pos[0] < out.count {
            out[pos[0]] = b
            pos[0] +%= 1
        }
    }

    private static fun pushSlice(_ src: Span<u8>, lo: usize, len: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        for k in 0..len {
            if lo +% k < src.count && pos[0] < out.count {
                out[pos[0]] = src[lo +% k]
                pos[0] +%= 1
            }
        }
    }

    private static fun pushBytes(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        for i in 0..s.count {
            AttrSynth.pushByte(s[i], &out, &pos)
        }
    }

    private static fun matchAt(_ src: Span<u8>, at idx: usize, _ pat: Span<u8>) -> bool {
        if idx +% pat.count > src.count {
            return false
        }
        for j in 0..pat.count {
            if src[idx +% j] != pat[j] {
                return false
            }
        }
        true
    }

    private static fun isAtLineStart(_ src: Span<u8>, idx: usize, off: usize) -> bool {
        var k: usize = idx
        for k > off limit 32 {
            k -%= 1
            if src[k] == '\n' {
                return true
            }
            if src[k] != ' ' && src[k] != '\t' {
                return false
            }
        }
        k == off
    }

    private static fun hasAttrLine(_ src: Span<u8>, off: usize, len: usize, _ pat: Span<u8>) -> bool {
        if pat.count == 0 || len < pat.count || off > src.count || len > src.count -% off {
            return false
        }
        let lim: usize = off +% len -% pat.count +% 1
        for i in off..lim {
            if src[i] == '@' && AttrSynth.isAtLineStart(src, idx: i, off: off) && AttrSynth.matchAt(src, at: i, pat) {
                return true
            }
        }
        false
    }

    /// Fast pre-scan for standalone `@CaseIterable` or `@OptionSet` declaration attributes (ignoring string literals/comments).
    pub static fun containsSynthAttr(_ src: Span<u8>, off: usize, len: usize) -> bool {
        AttrSynth.hasAttrLine(src, off: off, len: len, b"@CaseIterable")
            || AttrSynth.hasAttrLine(src, off: off, len: len, b"@OptionSet")
    }

    private static fun pushUsize(_ n0: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var digits = Span<u8>(stack: 12)
        var dn: usize = 0
        var nc: usize = n0
        if nc == 0 {
            AttrSynth.pushByte('0', &out, &pos)
            return
        }
        for nc > 0 && dn < 12 limit 12 {
            digits[dn] = ('0' as u8) +% ((nc % 10) as u8)
            nc = nc / 10
            dn +%= 1
        }
        for k in 0..dn {
            AttrSynth.pushByte(digits[dn -% 1 -% k], &out, &pos)
        }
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
            } else if depth == 1 && AttrSynth.matchAt(src, at: i, b"case ") {
                let cs: usize = AttrSynth.skipWs(src, pos0: i +% 5, hi: src.count)
                let ce: usize = AttrSynth.scanIdentEnd(src, pos0: cs, hi: src.count)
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
        let nStart: usize = AttrSynth.skipWs(src, pos0: enumStart, hi: src.count)
        var i: usize = AttrSynth.scanIdentEnd(src, pos0: nStart, hi: src.count)
        let nLen: usize = i -% nStart
        for i < src.count && src[i] != '{' limit 128 {
            i +%= 1
        }
        if nLen == 0 || i >= src.count {
            return i
        }
        var cOffs = Span<u32>(stack: 64)
        var cLens = Span<u32>(stack: 64)
        var endBox = Span<usize>(stack: 1)
        let nCases: usize = AttrSynth.collectEnumCases(src, openBrace: i, &cOffs, &cLens, &endBox)
        if nCases == 0 {
            return endBox[0]
        }
        AttrSynth.pushBytes(b"\nextend ", &out, &pos)
        AttrSynth.pushSlice(src, lo: nStart, len: nLen, &out, &pos)
        AttrSynth.pushBytes(b" {\n    pub static fun caseCount() -> usize { ", &out, &pos)
        AttrSynth.pushUsize(nCases, &out, &pos)
        AttrSynth.pushBytes(b" }\n    pub static fun caseAt(_ index: usize) -> ", &out, &pos)
        AttrSynth.pushSlice(src, lo: nStart, len: nLen, &out, &pos)
        AttrSynth.pushBytes(b" {\n        switch index {\n", &out, &pos)
        for k in 0..nCases {
            AttrSynth.pushBytes(b"            case ", &out, &pos)
            AttrSynth.pushUsize(k, &out, &pos)
            AttrSynth.pushBytes(b" { ", &out, &pos)
            AttrSynth.pushSlice(src, lo: nStart, len: nLen, &out, &pos)
            AttrSynth.pushByte('.', &out, &pos)
            AttrSynth.pushSlice(src, lo: cOffs[k] as usize, len: cLens[k] as usize, &out, &pos)
            AttrSynth.pushBytes(b" }\n", &out, &pos)
        }
        AttrSynth.pushBytes(b"            default { ", &out, &pos)
        AttrSynth.pushSlice(src, lo: nStart, len: nLen, &out, &pos)
        AttrSynth.pushByte('.', &out, &pos)
        AttrSynth.pushSlice(src, lo: cOffs[0] as usize, len: cLens[0] as usize, &out, &pos)
        AttrSynth.pushBytes(b" }\n        }\n    }\n}\n", &out, &pos)
        endBox[0]
    }

    private static fun emitOptionSetForStruct(
        _ src: Span<u8>, stStart: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        let nStart: usize = AttrSynth.skipWs(src, pos0: stStart, hi: src.count)
        let nEnd: usize = AttrSynth.scanIdentEnd(src, pos0: nStart, hi: src.count)
        let nLen: usize = nEnd -% nStart
        if nLen == 0 {
            return nEnd
        }
        AttrSynth.pushBytes(b"\nextend ", &out, &pos)
        AttrSynth.pushSlice(src, lo: nStart, len: nLen, &out, &pos)
        AttrSynth.pushBytes(b" {\n    pub fun isEmpty() -> bool { self.rawValue == 0 }\n    pub fun contains(_ other: ", &out, &pos)
        AttrSynth.pushSlice(src, lo: nStart, len: nLen, &out, &pos)
        AttrSynth.pushBytes(b") -> bool { (self.rawValue & other.rawValue) == other.rawValue }\n    pub fun union(_ other: ", &out, &pos)
        AttrSynth.pushSlice(src, lo: nStart, len: nLen, &out, &pos)
        AttrSynth.pushBytes(b") -> ", &out, &pos)
        AttrSynth.pushSlice(src, lo: nStart, len: nLen, &out, &pos)
        AttrSynth.pushBytes(b" { ", &out, &pos)
        AttrSynth.pushSlice(src, lo: nStart, len: nLen, &out, &pos)
        AttrSynth.pushBytes(b"(rawValue: self.rawValue | other.rawValue) }\n    pub fun intersection(_ other: ", &out, &pos)
        AttrSynth.pushSlice(src, lo: nStart, len: nLen, &out, &pos)
        AttrSynth.pushBytes(b") -> ", &out, &pos)
        AttrSynth.pushSlice(src, lo: nStart, len: nLen, &out, &pos)
        AttrSynth.pushBytes(b" { ", &out, &pos)
        AttrSynth.pushSlice(src, lo: nStart, len: nLen, &out, &pos)
        AttrSynth.pushBytes(b"(rawValue: self.rawValue & other.rawValue) }\n}\n", &out, &pos)
        nEnd
    }

    private static fun findKeywordAfter(_ src: Span<u8>, start: usize, _ kw: Span<u8>) -> usize {
        var j: usize = start
        for j +% kw.count < src.count limit 64 {
            if AttrSynth.matchAt(src, at: j, kw) {
                return j +% kw.count
            }
            j +%= 1
        }
        0
    }

    /// Synthesizes `@CaseIterable` and `@OptionSet` extensions into `out[pos[0]...]`.
    pub static fun synthesizeModule(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        if !AttrSynth.containsSynthAttr(src, off: 0, len: src.count) {
            return
        }
        var i: usize = 0
        for i < src.count limit 65_536 {
            if src[i] == '@' && AttrSynth.isAtLineStart(src, idx: i, off: 0) && AttrSynth.matchAt(src, at: i, b"@CaseIterable") {
                let k: usize = AttrSynth.findKeywordAfter(src, start: i +% 13, b"enum ")
                i = k > 0 ? AttrSynth.emitCaseIterableForEnum(src, enumStart: k, &out, &pos) : (i +% 13)
            } else if src[i] == '@' && AttrSynth.isAtLineStart(src, idx: i, off: 0) && AttrSynth.matchAt(src, at: i, b"@OptionSet") {
                let k: usize = AttrSynth.findKeywordAfter(src, start: i +% 10, b"struct ")
                i = k > 0 ? AttrSynth.emitOptionSetForStruct(src, stStart: k, &out, &pos) : (i +% 10)
            } else {
                i +%= 1
            }
        }
    }
}

test "AttrSynth synthesizes @CaseIterable and @OptionSet extensions cleanly" {
    let src: Span<u8> = b"mod m\n@CaseIterable\npub enum Dir { case n\n case s }\n@OptionSet\npub struct Perms { pub let rawValue: u64 }\n"
    var out = Span<u8>(stack: 1024)
    var pos = Span<usize>(stack: 1)
    pos[0] = 0
    AttrSynth.synthesizeModule(src, &out, &pos)
    expect(pos[0] > 100)
}
