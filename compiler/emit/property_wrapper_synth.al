/// Pure `@propertyWrapper` Lowering Pass (`proven mod`).
///
/// Lowers structs marked `@propertyWrapper` (exposing `wrappedValue` and optional `projectedValue`)
/// so any local or struct field annotated `@Wrapper` / `@Wrapper(args...)`:
/// - Generates backing storage `_prop: Wrapper` (initialized via `Wrapper(wrappedValue: init, ...)`),
/// - Rewrites `prop` reads/writes to `_prop.wrappedValue` and `$prop` to `_prop.projectedValue`,
/// - Marks synthesized struct backing storage `@ignored` for clean `@derive(Observable)` composition.
proven mod compiler.emit.property_wrapper_synth

use compiler.emit.synth_core

/// Stateless `@propertyWrapper` source-level synthesizer.
pub struct PropertyWrapperSynth {
    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` contains a line-leading `@propertyWrapper`.
    pub static fun containsPropertyWrapper(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 16 || off > src.count || len > src.count -% off {
            return false
        }
        let end: usize = off +% len
        let lim: usize = end -% 15
        for i in off..lim {
            if src[i] == '@' && SynthCore.isAtLineStart(src, idx: i, off: off)
                && SynthCore.matchAt(src, at: i, hi: end, b"@propertyWrapper") {
                return true
            }
        }
        false
    }

    private static fun collectWrappers(_ src: Span<u8>, wOffs: inout Span<u32>, wLens: inout Span<u32>) -> usize {
        var nW: usize = 0
        var pos: usize = 0
        for pos < src.count && nW < wOffs.count limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(src, pos0: pos, hi: le)
            if p < le && SynthCore.matchAt(src, at: p, hi: le, b"@propertyWrapper") {
                var j: usize = le
                for j +% 7 < src.count limit 128 {
                    if SynthCore.matchAt(src, at: j, hi: src.count, b"struct ") {
                        let ns: usize = SynthCore.skipWs(src, pos0: j +% 7, hi: src.count)
                        let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: src.count)
                        if ne > ns {
                            wOffs[nW] = ns as u32
                            wLens[nW] = (ne -% ns) as u32
                            nW +%= 1
                        }
                        break
                    }
                    j +%= 1
                }
            }
            pos = le < src.count ? (le +% 1) : src.count
        }
        nW
    }

    private static fun findWrapperIdx(_ src: Span<u8>, lo: usize, hi: usize, _ wOffs: Span<u32>, _ wLens: Span<u32>, nW: usize) -> usize {
        for k in 0..nW {
            let wLo = wOffs[k] as usize
            if SynthCore.sliceEq(src, aLo: lo, aHi: hi, bLo: wLo, bHi: wLo +% (wLens[k] as usize)) {
                return k
            }
        }
        nW
    }

    private static fun findFieldName(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<usize>) -> bool {
        var p: usize = SynthCore.skipHorizWs(src, pos0: lo, hi: hi)
        if SynthCore.matchAt(src, at: p, hi: hi, b"pub ") {
            p = SynthCore.skipHorizWs(src, pos0: p +% 4, hi: hi)
        }
        if SynthCore.matchAt(src, at: p, hi: hi, b"var ") || SynthCore.matchAt(src, at: p, hi: hi, b"let ") {
            p = SynthCore.skipHorizWs(src, pos0: p +% 4, hi: hi)
        } else {
            return false
        }
        let ne: usize = SynthCore.scanIdentEnd(src, pos0: p, hi: hi)
        if ne <= p {
            return false
        }
        out[0] = p
        out[1] = ne
        true
    }

    private static fun emitWrapperInit(
        _ src: Span<u8>, _ wInfo: Span<usize>, initLo: usize, initHi: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        SynthCore.pushSlice(src, lo: wInfo[0], hi: wInfo[1], &out, &pos)
        SynthCore.pushByte('(', &out, &pos)
        if initHi > initLo {
            SynthCore.pushBytes(b"wrappedValue: ", &out, &pos)
            SynthCore.pushSlice(src, lo: initLo, hi: initHi, &out, &pos)
            if wInfo[3] > wInfo[2] {
                SynthCore.pushBytes(b", ", &out, &pos)
                SynthCore.pushSlice(src, lo: wInfo[2], hi: wInfo[3], &out, &pos)
            }
        } else if wInfo[3] > wInfo[2] {
            SynthCore.pushSlice(src, lo: wInfo[2], hi: wInfo[3], &out, &pos)
        }
        SynthCore.pushByte(')', &out, &pos)
    }

    private static fun emitStructFieldAccessors(
        _ src: Span<u8>, fLo: usize, fHi: usize, tLo: usize, tHi: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        SynthCore.pushBytes(b"    pub var ", &out, &pos)
        SynthCore.pushSlice(src, lo: fLo, hi: fHi, &out, &pos)
        SynthCore.pushBytes(b": ", &out, &pos)
        SynthCore.pushSlice(src, lo: tLo, hi: tHi, &out, &pos)
        SynthCore.pushBytes(b" {\n        get { self._", &out, &pos)
        SynthCore.pushSlice(src, lo: fLo, hi: fHi, &out, &pos)
        SynthCore.pushBytes(b".wrappedValue }\n        set { self._", &out, &pos)
        SynthCore.pushSlice(src, lo: fLo, hi: fHi, &out, &pos)
        SynthCore.pushBytes(b".wrappedValue = newValue }\n    }\n", &out, &pos)
    }

    // `tab[0..32]`=lOffs, `[32..64]`=lLens, `[64..96]`=pOffs, `[96..128]`=pLens, `[128]`=nL, `[129]`=nP.
    private static fun recordName(isStruct: bool, fLo: usize, fHi: usize, tab: inout Span<u32>) {
        let cntIdx: usize = isStruct ? 129 : 128
        let baseOff: usize = isStruct ? 64 : 0
        let k = tab[cntIdx] as usize
        if k < 32 {
            tab[baseOff +% k] = fLo as u32
            tab[baseOff +% 32 +% k] = (fHi -% fLo) as u32
            tab[cntIdx] = (k +% 1) as u32
        }
    }

    private static fun matchesTable(_ src: Span<u8>, lo: usize, hi: usize, _ tab: Span<u32>, isStruct: bool) -> bool {
        let cnt = tab[isStruct ? 129 : 128] as usize
        let baseOff: usize = isStruct ? 64 : 0
        for k in 0..cnt {
            let nLo = tab[baseOff +% k] as usize
            if SynthCore.sliceEq(src, aLo: lo, aHi: hi, bLo: nLo, bHi: nLo +% (tab[baseOff +% 32 +% k] as usize)) {
                return true
            }
        }
        false
    }

    private static fun rewriteStructField(
        _ src: Span<u8>, _ wInfo: Span<usize>, declHi: usize, _ fnRng: Span<usize>,
        out: inout Span<u8>, pos: inout Span<usize>, tab: inout Span<u32>
    ) {
        let fLo: usize = fnRng[0]
        let fHi: usize = fnRng[1]
        let col: usize = SynthCore.findByte(src, from: fHi, hi: declHi, ch: ':')
        let eq: usize = SynthCore.findByte(src, from: fHi, hi: declHi, ch: '=')
        let tLo: usize = col < declHi ? SynthCore.skipHorizWs(src, pos0: col +% 1, hi: eq < declHi ? eq : declHi) : declHi
        let tHi: usize = col < declHi ? SynthCore.trimEnd(src, lo: tLo, hi0: eq < declHi ? eq : declHi) : declHi
        SynthCore.pushBytes(b"    @ignored pub var _", &out, &pos)
        SynthCore.pushSlice(src, lo: fLo, hi: fHi, &out, &pos)
        SynthCore.pushBytes(b": ", &out, &pos)
        SynthCore.pushSlice(src, lo: wInfo[0], hi: wInfo[1], &out, &pos)
        SynthCore.pushByte('\n', &out, &pos)
        if tHi > tLo {
            PropertyWrapperSynth.emitStructFieldAccessors(src, fLo: fLo, fHi: fHi, tLo: tLo, tHi: tHi, &out, &pos)
        }
        PropertyWrapperSynth.recordName(isStruct: true, fLo: fLo, fHi: fHi, &tab)
    }

    private static fun rewriteLocalWrappedVar(
        _ src: Span<u8>, _ wInfo: Span<usize>, declHi: usize, _ fnRng: Span<usize>,
        out: inout Span<u8>, pos: inout Span<usize>, tab: inout Span<u32>
    ) {
        let fLo: usize = fnRng[0]
        let fHi: usize = fnRng[1]
        let eq: usize = SynthCore.findByte(src, from: fHi, hi: declHi, ch: '=')
        let initLo: usize = eq < declHi ? SynthCore.skipHorizWs(src, pos0: eq +% 1, hi: declHi) : declHi
        let initHi: usize = eq < declHi ? SynthCore.trimEnd(src, lo: initLo, hi0: declHi) : declHi
        SynthCore.pushBytes(b"    var _", &out, &pos)
        SynthCore.pushSlice(src, lo: fLo, hi: fHi, &out, &pos)
        SynthCore.pushBytes(b" = ", &out, &pos)
        PropertyWrapperSynth.emitWrapperInit(src, wInfo, initLo: initLo, initHi: initHi, &out, &pos)
        SynthCore.pushByte('\n', &out, &pos)
        PropertyWrapperSynth.recordName(isStruct: false, fLo: fLo, fHi: fHi, &tab)
    }

    private static fun emitRewrittenToken(
        _ src: Span<u8>, at i: usize, lineLo: usize, lineHi: usize, _ tab: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        let b: u8 = src[i]
        if b == '$' && i +% 1 < lineHi && SynthCore.isIdentStart(src[i +% 1]) {
            let ne: usize = SynthCore.scanIdentEnd(src, pos0: i +% 1, hi: lineHi)
            if PropertyWrapperSynth.matchesTable(src, lo: i +% 1, hi: ne, tab, isStruct: false)
                || PropertyWrapperSynth.matchesTable(src, lo: i +% 1, hi: ne, tab, isStruct: true) {
                SynthCore.pushByte('_', &out, &pos)
                SynthCore.pushSlice(src, lo: i +% 1, hi: ne, &out, &pos)
                SynthCore.pushBytes(b".projectedValue", &out, &pos)
                return ne
            }
        }
        if SynthCore.isIdentStart(b) && (i == lineLo || src[i -% 1] != '.') {
            let ne: usize = SynthCore.scanIdentEnd(src, pos0: i, hi: lineHi)
            let nextWs: usize = SynthCore.skipHorizWs(src, pos0: ne, hi: lineHi)
            let isLabel: bool = nextWs < lineHi && src[nextWs] == ':'
            if !isLabel && PropertyWrapperSynth.matchesTable(src, lo: i, hi: ne, tab, isStruct: false) {
                SynthCore.pushByte('_', &out, &pos)
                SynthCore.pushSlice(src, lo: i, hi: ne, &out, &pos)
                SynthCore.pushBytes(b".wrappedValue", &out, &pos)
                return ne
            }
            SynthCore.pushSlice(src, lo: i, hi: ne, &out, &pos)
            return ne
        }
        SynthCore.pushByte(b, &out, &pos)
        i +% 1
    }

    private static fun emitRewrittenLine(
        _ src: Span<u8>, lineLo: usize, lineHi: usize, _ tab: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var i: usize = lineLo
        var inStr = false
        for i < lineHi limit 8192 {
            let b: u8 = src[i]
            if b == '"' && (i == lineLo || src[i -% 1] != '\\') {
                inStr = !inStr
                SynthCore.pushByte(b, &out, &pos)
                i +%= 1
            } else if inStr {
                SynthCore.pushByte(b, &out, &pos)
                i +%= 1
            } else if b == '/' && i +% 1 < lineHi && src[i +% 1] == '/' {
                SynthCore.pushSlice(src, lo: i, hi: lineHi, &out, &pos)
                return
            } else {
                i = PropertyWrapperSynth.emitRewrittenToken(src, at: i, lineLo: lineLo, lineHi: lineHi, tab, &out, &pos)
            }
        }
    }

    private static fun parseWrapperAttrOnLine(
        _ src: Span<u8>, p: usize, le: usize, _ wOffs: Span<u32>, _ wLens: Span<u32>, nW: usize, info: inout Span<usize>
    ) -> bool {
        if p >= le || src[p] != '@' {
            return false
        }
        let ne: usize = SynthCore.scanIdentEnd(src, pos0: p +% 1, hi: le)
        let wi: usize = PropertyWrapperSynth.findWrapperIdx(src, lo: p +% 1, hi: ne, wOffs, wLens, nW: nW)
        if wi >= nW {
            return false
        }
        var argsLo: usize = 0
        var argsHi: usize = 0
        var afterA: usize = ne
        if ne < le && src[ne] == '(' {
            let rp: usize = SynthCore.findMatchingDelim(src, openIdx: ne, hi: le, openCh: '(', closeCh: ')')
            if rp < le {
                argsLo = ne +% 1
                argsHi = rp
                afterA = rp +% 1
            }
        }
        info[0] = wOffs[wi] as usize
        info[1] = (wOffs[wi] as usize) +% (wLens[wi] as usize)
        info[2] = argsLo
        info[3] = argsHi
        info[4] = SynthCore.skipHorizWs(src, pos0: afterA, hi: le)
        true
    }

    private static fun updateBraceAndBlockKind(_ src: Span<u8>, p: usize, le: usize, st: inout Span<u32>) {
        if st[0] == 0 {
            if SynthCore.matchAt(src, at: p, hi: le, b"pub struct ") || SynthCore.matchAt(src, at: p, hi: le, b"struct ") {
                st[1] = 1
            } else if SynthCore.matchAt(src, at: p, hi: le, b"pub fun ") || SynthCore.matchAt(src, at: p, hi: le, b"fun ") || SynthCore.matchAt(src, at: p, hi: le, b"test ") {
                st[1] = 2
            }
        }
        for i in p..le {
            if src[i] == '{' {
                st[0] +%= 1
            } else if src[i] == '}' && st[0] > 0 {
                st[0] -%= 1
                if st[0] == 0 {
                    st[1] = 0
                }
            }
        }
    }

    private static fun expandWrappedDecl(
        _ src: Span<u8>, _ wInfo: Span<usize>, _ lm: Span<usize>, _ st: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>, tab: inout Span<u32>
    ) -> usize {
        var declLo: usize = wInfo[4]
        var declHi: usize = lm[0]
        var advanceTo: usize = lm[1]
        if declLo >= lm[0] && lm[1] < src.count {
            let le2: usize = SynthCore.findByte(src, from: lm[1], hi: src.count, ch: '\n')
            declLo = lm[1]
            declHi = le2
            advanceTo = le2 < src.count ? (le2 +% 1) : src.count
        }
        var fnRng = Span<usize>(stack: 2)
        if !PropertyWrapperSynth.findFieldName(src, lo: declLo, hi: declHi, &fnRng) {
            return 0
        }
        if st[1] == 1 && st[0] == 1 {
            PropertyWrapperSynth.rewriteStructField(src, wInfo, declHi: declHi, fnRng, &out, &pos, &tab)
        } else {
            PropertyWrapperSynth.rewriteLocalWrappedVar(src, wInfo, declHi: declHi, fnRng, &out, &pos, &tab)
        }
        advanceTo
    }

    private static fun expandSourceLoop(
        _ src: Span<u8>, _ wOffs: Span<u32>, _ wLens: Span<u32>, nW: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var tab = Span<u32>(stack: 132)
        var wInfo = Span<usize>(stack: 5)
        var lm = Span<usize>(stack: 2)
        var st = Span<u32>(stack: 2)
        var lineStart: usize = 0
        for lineStart < src.count limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: lineStart, hi: src.count, ch: '\n')
            let nextLine: usize = le < src.count ? (le +% 1) : src.count
            let p: usize = SynthCore.skipHorizWs(src, pos0: lineStart, hi: le)
            if p < le && SynthCore.matchAt(src, at: p, hi: le, b"@propertyWrapper") {
                lineStart = nextLine
                continue
            }
            if st[0] == 0 {
                tab[128] = 0
            }
            lm[0] = le
            lm[1] = nextLine
            let adv: usize = PropertyWrapperSynth.parseWrapperAttrOnLine(src, p: p, le: le, wOffs, wLens, nW: nW, &wInfo)
            ? PropertyWrapperSynth.expandWrappedDecl(src, wInfo, lm, st, &out, &pos, &tab)
            : 0
            if adv > 0 {
                lineStart = adv
                continue
            }
            PropertyWrapperSynth.emitRewrittenLine(src, lineLo: lineStart, lineHi: le, tab, &out, &pos)
            SynthCore.pushByte('\n', &out, &pos)
            PropertyWrapperSynth.updateBraceAndBlockKind(src, p: p, le: le, &st)
            lineStart = nextLine
        }
    }

    /// Expands all `@propertyWrapper` definitions and `@Wrapper` local/struct properties in `src` into `out`.
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        if !PropertyWrapperSynth.containsPropertyWrapper(src, off: 0, len: src.count) {
            return 0
        }
        var wOffs = Span<u32>(stack: 16)
        var wLens = Span<u32>(stack: 16)
        let nW: usize = PropertyWrapperSynth.collectWrappers(src, &wOffs, &wLens)
        if nW == 0 {
            return 0
        }
        var pos = Span<usize>(stack: 1)
        PropertyWrapperSynth.expandSourceLoop(src, wOffs, wLens, nW: nW, &out, &pos)
        pos[0]
    }
}

test "PropertyWrapperSynth lowers @propertyWrapper local vars, struct fields, and $projectedValue" {
    let src: Span<u8> = b"mod m\n@propertyWrapper\npub struct Clamped {\n    pub var value: i64\n    pub var wrappedValue: i64 {\n        get { self.value }\n        set { self.value = newValue }\n    }\n    pub var projectedValue: i64 { self.value *% 2 }\n}\ntest \"pw\" {\n    @Clamped var x: i64 = 10\n    x = 20\n    expect(x == 20 && $x == 40)\n}\n"
    expect(PropertyWrapperSynth.containsPropertyWrapper(src, off: 0, len: src.count))
    var out = Span<u8>(stack: 8192)
    let n: usize = PropertyWrapperSynth.expandSource(src, &out)
    expect(n > 150)
    expect(!PropertyWrapperSynth.containsPropertyWrapper(out, off: 0, len: n))
}
