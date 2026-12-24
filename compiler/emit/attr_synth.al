/// Swift-Idiomatic Protocol Auto-Synthesizer for `CaseIterable`, `RawRepresentable`, and `OptionSet` (`proven mod`).
///
/// Synthesizes zero-reflection extensions during `DriverDerive` strictly from Swift-style protocol conformances:
/// - `enum E: CaseIterable` -> zero-allocation `EAllCases` collection (`count`, `isEmpty`, `startIndex`,
///   `endIndex`, `subscript`, `first()`, `last()`, `for c in E.allCases`) + `static var allCases: EAllCases`
/// - `enum E: RawRepresentable` -> computed `var rawValue: u32` + failable `init?(rawValue: u32)` returning `nil` on invalid wire values
/// - `struct F: OptionSet` -> Beyond-SOTA Boolean-lattice `SetAlgebra` + hardware `popcount`/`tzcnt`/BLSR + CT-6 branchless predicates (`OptionSetSynth`)
proven mod compiler.emit.attr_synth

use compiler.emit.optionset_synth
use compiler.emit.synth_core

/// Stateless source-level `CaseIterable`, `RawRepresentable`, and `OptionSet` synthesizer.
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

    private static fun parseDigitForBase(_ b: u8, base: u64) -> i64 {
        if b >= '0' && b <= '9' {
            let d = (b -% '0') as u64
            return d < base ? (d as i64) : -1
        }
        if base == 16 && b >= 'a' && b <= 'f' {
            return (10 +% (b -% 'a')) as i64
        }
        if base == 16 && b >= 'A' && b <= 'F' {
            return (10 +% (b -% 'A')) as i64
        }
        -1
    }

    private static fun rawValueBase(_ src: Span<u8>, p: usize, hi: usize) -> u64 {
        if src[p] != '0' || p +% 1 >= hi { return 10 }
        let nx: u8 = src[p +% 1]
        if nx == 'x' || nx == 'X' { return 16 }
        if nx == 'b' || nx == 'B' { return 2 }
        (nx == 'o' || nx == 'O') ? 8 : 10
    }

    private static fun isRawValueDelim(_ b: u8) -> bool {
        b == ' ' || b == '\t' || b == '\r' || b == '/' || b == ',' || b == '}'
    }

    private static fun parseCaseRawValue(_ src: Span<u8>, from after: usize, hi: usize, fallback: u32, err: inout Span<u32>) -> u32 {
        if after >= hi || src[after] != '=' { return fallback }
        var p: usize = SynthCore.skipHorizWs(src, pos0: after +% 1, hi: hi)
        if p >= hi || src[p] == '-' {
            err[0] = 1
            return 0
        }
        let base: u64 = AttrSynth.rawValueBase(src, p: p, hi: hi)
        if base != 10 { p +%= 2 }
        var acc: u64 = 0
        var saw = false
        for p < hi limit 64 {
            let b: u8 = src[p]
            if b == '_' {
                p +%= 1
                continue
            }
            if AttrSynth.isRawValueDelim(b) { break }
            let d: i64 = AttrSynth.parseDigitForBase(b, base: base)
            if d < 0 {
                err[0] = 1
                return 0
            }
            acc = (acc *% base) +% (d as u64)
            if acc > 0xFFFF_FFFF {
                err[0] = 1
                return 0
            }
            saw = true
            p +%= 1
        }
        if !saw {
            err[0] = 1
            return 0
        }
        acc as u32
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

    private static fun tryParseCaseLine(
        _ src: Span<u8>, p: usize, le: usize, cOffs: inout Span<u32>, cLens: inout Span<u32>, cVals: inout Span<u32>,
        st: inout Span<u32>, err: inout Span<u32>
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
        if ce > cs {
            if n >= cOffs.count {
                err[0] = 2
                return -2
            }
            let v: u32 = AttrSynth.parseCaseRawValue(src, from: after, hi: le, fallback: st[3], &err)
            if err[0] != 0 {
                return -2
            }
            for prev in 0..n {
                if cVals[prev] == v {
                    err[0] = 3
                    return -2
                }
            }
            cOffs[n] = cs as u32
            cLens[n] = (ce -% cs) as u32
            cVals[n] = v
            st[3] = v +% 1
            st[2] = (n +% 1) as u32
        }
        0
    }

    private static fun collectEnumCases(
        _ src: Span<u8>, openBrace: usize, cOffs: inout Span<u32>, cLens: inout Span<u32>, cVals: inout Span<u32>,
        outEnd: inout Span<usize>, err: inout Span<u32>
    ) -> usize {
        var st = Span<u32>(stack: 4)
        st[0] = 1
        var lineStart: usize = openBrace +% 1
        for lineStart < src.count && st[0] > 0 limit 4096 {
            let le: usize = SynthCore.findByte(src, from: lineStart, hi: src.count, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(src, pos0: lineStart, hi: le)
            if AttrSynth.tryParseCaseLine(src, p: p, le: le, &cOffs, &cLens, &cVals, &st, &err) < 0 {
                outEnd[0] = le
                return 0
            }
            AttrSynth.stepEnumLineState(src, lo: lineStart, hi: le, &st)
            lineStart = le < src.count ? (le +% 1) : src.count
        }
        outEnd[0] = lineStart
        st[2] as usize
    }

    private static fun emitAllCasesCollection(
        _ src: Span<u8>, nStart: usize, nEnd: usize, _ cOffs: Span<u32>, _ cLens: Span<u32>, nCases: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        SynthCore.pushBytes(b"\npub struct ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b"AllCases: Sendable {\n    pub let _tag: u8\n    pub var count: usize { ", &out, &pos)
        SynthCore.pushUsize(nCases, &out, &pos)
        SynthCore.pushBytes(b" }\n    pub var isEmpty: bool { false }\n    pub var startIndex: usize { 0 }\n    pub var endIndex: usize { ", &out, &pos)
        SynthCore.pushUsize(nCases, &out, &pos)
        SynthCore.pushBytes(b" }\n    pub subscript(self, _ index: usize) -> ", &out, &pos)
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
        let c0 = cOffs[0] as usize
        let cLast = cOffs[nCases -% 1] as usize
        SynthCore.pushBytes(b"            default {\n                unsafe { UnsafeRawBuffer.trap() }\n                ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushByte('.', &out, &pos)
        SynthCore.pushSlice(src, lo: c0, hi: c0 +% (cLens[0] as usize), &out, &pos)
        SynthCore.pushBytes(b" }\n        }\n    }\n    pub fun first() -> ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b"? { ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushByte('.', &out, &pos)
        SynthCore.pushSlice(src, lo: c0, hi: c0 +% (cLens[0] as usize), &out, &pos)
        SynthCore.pushBytes(b" }\n    pub fun last() -> ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b"? { ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushByte('.', &out, &pos)
        SynthCore.pushSlice(src, lo: cLast, hi: cLast +% (cLens[nCases -% 1] as usize), &out, &pos)
        SynthCore.pushBytes(b" }\n}\nextend ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b" {\n    pub static var allCases: ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b"AllCases { ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b"AllCases(_tag: 0) }\n}\n", &out, &pos)
    }

    private static fun emitRawRepMembers(
        _ src: Span<u8>, nStart: usize, nEnd: usize, _ cOffs: Span<u32>, _ cLens: Span<u32>, _ cVals: Span<u32>, nCases: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        SynthCore.pushBytes(b"\nextend ", &out, &pos)
        SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
        SynthCore.pushBytes(b" {\n    pub var rawValue: u32 {\n        switch self {\n", &out, &pos)
        for k in 0..nCases {
            SynthCore.pushBytes(b"            case .", &out, &pos)
            let cLo = cOffs[k] as usize
            SynthCore.pushSlice(src, lo: cLo, hi: cLo +% (cLens[k] as usize), &out, &pos)
            SynthCore.pushBytes(b" { ", &out, &pos)
            SynthCore.pushUsize(cVals[k] as usize, &out, &pos)
            SynthCore.pushBytes(b" }\n", &out, &pos)
        }
        SynthCore.pushBytes(b"        }\n    }\n    pub init?(rawValue: u32) {\n", &out, &pos)
        for k in 0..nCases {
            SynthCore.pushBytes(b"        if rawValue == ", &out, &pos)
            SynthCore.pushUsize(cVals[k] as usize, &out, &pos)
            SynthCore.pushBytes(b" { return ", &out, &pos)
            SynthCore.pushSlice(src, lo: nStart, hi: nEnd, &out, &pos)
            SynthCore.pushByte('.', &out, &pos)
            let cLo = cOffs[k] as usize
            SynthCore.pushSlice(src, lo: cLo, hi: cLo +% (cLens[k] as usize), &out, &pos)
            SynthCore.pushBytes(b" }\n", &out, &pos)
        }
        SynthCore.pushBytes(b"        nil\n    }\n}\n", &out, &pos)
    }

    private static fun emitEnumSynths(
        _ src: Span<u8>, _ spanInfo: Span<usize>,
        wantFlags: u32, _ cOffs: Span<u32>, _ cLens: Span<u32>, _ cVals: Span<u32>, nCases: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if (wantFlags & 1) != 0 && !AttrSynth.bodyContains(src, openBrace: spanInfo[2], closeBrace: spanInfo[3], b"var allCases:") {
            AttrSynth.emitAllCasesCollection(src, nStart: spanInfo[0], nEnd: spanInfo[1], cOffs, cLens, nCases: nCases, &out, &pos)
        }
        if (wantFlags & 2) != 0 && !AttrSynth.bodyContains(src, openBrace: spanInfo[2], closeBrace: spanInfo[3], b"var rawValue:") {
            AttrSynth.emitRawRepMembers(src, nStart: spanInfo[0], nEnd: spanInfo[1], cOffs, cLens, cVals, nCases: nCases, &out, &pos)
        }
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
        var cOffs = Span<u32>(stack: 256)
        var cLens = Span<u32>(stack: 256)
        var cVals = Span<u32>(stack: 256)
        var endBox = Span<usize>(stack: 1)
        var errBox = Span<u32>(stack: 1)
        let nCases: usize = AttrSynth.collectEnumCases(src, openBrace: ob, &cOffs, &cLens, &cVals, &endBox, &errBox)
        if errBox[0] != 0 {
            SynthCore.pushBytes(b"\nfun __al_invalid_enum_synth() -> u32 { __al_invalid_raw_value_or_duplicate_or_case_limit }\n", &out, &pos)
            return endBox[0]
        }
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
        if colon < ob && AttrSynth.protoListHasTrait(src, colon: colon, ob: ob, b"OptionSet") {
            OptionSetSynth.emitForStruct(src, nStart: nStart, nEnd: nEnd, ob: ob, &out, &pos)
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

    /// Synthesizes Swift-idiomatic `CaseIterable`, `RawRepresentable`, and Beyond-SOTA `OptionSet` extensions.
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

test "AttrSynth synthesizes Swift allCases collection, var rawValue + init?(rawValue:) & Beyond-SOTA OptionSet" {
    let src: Span<u8> = b"pub enum Dir: CaseIterable, RawRepresentable {\n    case n = 10\n    case s = 20\n}\npub struct Flags: OptionSet {\n    pub let rawValue: u64\n}\n"
    var out = Span<u8>(stack: 8192)
    var pos = Span<usize>(stack: 1)
    AttrSynth.synthesizeModule(src, &out, &pos)
    expect(pos[0] > 600)
}
