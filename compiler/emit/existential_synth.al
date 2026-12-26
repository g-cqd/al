/// Zero-Vtable `any Protocol` Existential Witness Container Lowering (`proven mod`).
///
/// Lowers explicit `any Protocol` types (`Span<any P>`, `: any P`, `-> any P`, `any P(Concrete(...))`)
/// into flat tagged value witness structs `__AlAny_<P>` with exhaustive `switch self._tag` dispatch:
/// - Zero heap allocation, zero GC, zero indirect function pointers (`CT-6` 100% preserved)
/// - Works identically across ARM64, x86_64, WASM32, and the C11 seed (`al expand` inspectable)
proven mod compiler.emit.existential_synth

use compiler.emit.synth_core

/// Stateless source-to-source lowering for explicit `any Protocol` existential containers.
pub struct ExistentialSynth {
    private static fun isAnyProtoAt(_ src: Span<u8>, at i: usize, off: usize, end: usize) -> bool {
        if src[i] != 'a' || !SynthCore.matchAt(src, at: i, hi: end, b"any ") {
            return false
        }
        let c: u8 = src[i +% 4]
        (i == off || !SynthCore.isIdentByte(src[i -% 1])) && c >= 'A' && c <= 'Z'
    }

    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` contains `any <UpperIdent>` in non-comment code.
    pub static fun containsAnyProtocol(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 5 || off > src.count || len > src.count -% off {
            return false
        }
        let end: usize = off +% len
        var i: usize = off
        while i +% 4 < end limit 262_144 {
            let b: u8 = src[i]
            if b == '/' && src[i +% 1] == '/' {
                i = SynthCore.findByte(src, from: i, hi: end, ch: '\n') +% 1
                continue
            }
            if b == '"' {
                i = SynthCore.findByte(src, from: i +% 1, hi: end, ch: '"') +% 1
                continue
            }
            if ExistentialSynth.isAnyProtoAt(src, at: i, off: off, end: end) {
                return true
            }
            i +%= 1
        }
        false
    }

    private static fun pushU32Dec(_ v: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if v >= 10 {
            SynthCore.pushByte(('0' as usize +% ((v / 10) % 10)) as u8, &out, &pos)
        }
        SynthCore.pushByte(('0' as usize +% (v % 10)) as u8, &out, &pos)
    }

    private static fun stepDepth(_ src: Span<u8>, pos: usize, le: usize, depth: u32) -> u32 {
        var d: u32 = depth
        for k in pos..le {
            if src[k] == '{' {
                d +%= 1
            } else if src[k] == '}' && d > 0 {
                d -%= 1
            }
        }
        d
    }

    private static fun parseFieldDeclLine(
        _ src: Span<u8>, pos: usize, le: usize, idx: usize,
        fLo: inout Span<usize>, fHi: inout Span<usize>, tLo: inout Span<usize>, tHi: inout Span<usize>
    ) -> bool {
        var q: usize = SynthCore.skipHorizWs(src, pos0: pos, hi: le)
        if SynthCore.matchAt(src, at: q, hi: le, b"pub ") {
            q = SynthCore.skipHorizWs(src, pos0: q +% 4, hi: le)
        }
        if !SynthCore.matchAt(src, at: q, hi: le, b"let ") && !SynthCore.matchAt(src, at: q, hi: le, b"var ") {
            return false
        }
        let ns: usize = SynthCore.skipHorizWs(src, pos0: q +% 4, hi: le)
        let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: le)
        let colon: usize = SynthCore.findByte(src, from: ne, hi: le, ch: ':')
        if ne <= ns || colon >= le {
            return false
        }
        let ts: usize = SynthCore.skipHorizWs(src, pos0: colon +% 1, hi: le)
        fLo[idx] = ns
        fHi[idx] = ne
        tLo[idx] = ts
        tHi[idx] = SynthCore.trimEnd(src, lo: ts, hi0: SynthCore.findByte(src, from: ts, hi: le, ch: '='))
        true
    }

    private static fun scanStructFields(
        _ src: Span<u8>, ob: usize,
        fLo: inout Span<usize>, fHi: inout Span<usize>, tLo: inout Span<usize>, tHi: inout Span<usize>
    ) -> usize {
        var count: usize = 0
        var depth: u32 = 1
        var pos: usize = ob +% 1
        while pos < src.count && depth > 0 && count < 4 limit 1024 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            if depth == 1 && ExistentialSynth.parseFieldDeclLine(src, pos: pos, le: le, idx: count, &fLo, &fHi, &tLo, &tHi) {
                count +%= 1
            }
            depth = ExistentialSynth.stepDepth(src, pos: pos, le: le, depth: depth)
            pos = le < src.count ? (le +% 1) : src.count
        }
        count
    }

    private static fun lineContainsProtoName(_ src: Span<u8>, colon: usize, ob: usize, pLo: usize, pHi: usize) -> bool {
        var i: usize = colon +% 1
        while i < ob limit 256 {
            if SynthCore.isIdentByte(src[i]) {
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: i, hi: ob)
                if SynthCore.sliceEq(src, aLo: i, aHi: ne, bLo: pLo, bHi: pHi) {
                    return true
                }
                i = ne
            } else {
                i +%= 1
            }
        }
        false
    }

    private static fun hasSeenIdent(_ src: Span<u8>, _ sLo: Span<usize>, _ sHi: Span<usize>, cnt: usize, ns: usize, ne: usize) -> bool {
        for k in 0..cnt {
            if SynthCore.sliceEq(src, aLo: sLo[k], aHi: sHi[k], bLo: ns, bHi: ne) {
                return true
            }
        }
        false
    }

    private static fun collectConformers(
        _ src: Span<u8>, pLo: usize, pHi: usize,
        sLo: inout Span<usize>, sHi: inout Span<usize>, sOb: inout Span<usize>
    ) -> usize {
        var cnt: usize = 0
        var pos: usize = 0
        while pos < src.count && cnt < 8 limit 262_144 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            var q: usize = SynthCore.skipHorizWs(src, pos0: pos, hi: le)
            if SynthCore.matchAt(src, at: q, hi: le, b"pub ") {
                q = SynthCore.skipHorizWs(src, pos0: q +% 4, hi: le)
            }
            if SynthCore.matchAt(src, at: q, hi: le, b"struct ") {
                let ns: usize = SynthCore.skipHorizWs(src, pos0: q +% 7, hi: le)
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: le)
                let colon: usize = SynthCore.findByte(src, from: ne, hi: le, ch: ':')
                let ob: usize = SynthCore.findByte(src, from: ne, hi: le, ch: '{')
                if ne > ns && colon < ob && ob < le && ExistentialSynth.lineContainsProtoName(src, colon: colon, ob: ob, pLo: pLo, pHi: pHi) && !ExistentialSynth.hasSeenIdent(src, sLo, sHi, cnt: cnt, ns: ns, ne: ne) {
                    sLo[cnt] = ns
                    sHi[cnt] = ne
                    sOb[cnt] = ob
                    cnt +%= 1
                }
            }
            pos = le < src.count ? (le +% 1) : src.count
        }
        cnt
    }

    private static fun emitWrapFactory(
        _ src: Span<u8>, pLo: usize, pHi: usize, sLo: usize, sHi: usize, sOb: usize, tagIdx: usize,
        sBuf: inout Span<u8>, sPos: inout Span<usize>
    ) {
        var fLo = Span<usize>(stack: 4)
        var fHi = Span<usize>(stack: 4)
        var tLo = Span<usize>(stack: 4)
        var tHi = Span<usize>(stack: 4)
        let fCnt: usize = ExistentialSynth.scanStructFields(src, ob: sOb, &fLo, &fHi, &tLo, &tHi)
        SynthCore.pushBytes(b"    pub static fun from", &sBuf, &sPos)
        SynthCore.pushSlice(src, lo: sLo, hi: sHi, &sBuf, &sPos)
        SynthCore.pushBytes(b"(_ v: ", &sBuf, &sPos)
        SynthCore.pushSlice(src, lo: sLo, hi: sHi, &sBuf, &sPos)
        SynthCore.pushBytes(b") -> AlAny", &sBuf, &sPos)
        SynthCore.pushSlice(src, lo: pLo, hi: pHi, &sBuf, &sPos)
        SynthCore.pushBytes(b" {\n        AlAny", &sBuf, &sPos)
        SynthCore.pushSlice(src, lo: pLo, hi: pHi, &sBuf, &sPos)
        SynthCore.pushBytes(b"(tag: ", &sBuf, &sPos)
        ExistentialSynth.pushU32Dec(tagIdx, &sBuf, &sPos)
        for k in 0..4 {
            SynthCore.pushBytes(b", w", &sBuf, &sPos)
            ExistentialSynth.pushU32Dec(k, &sBuf, &sPos)
            SynthCore.pushBytes(b": ", &sBuf, &sPos)
            if k < fCnt {
                SynthCore.pushBytes(b"v.", &sBuf, &sPos)
                SynthCore.pushSlice(src, lo: fLo[k], hi: fHi[k], &sBuf, &sPos)
                SynthCore.pushBytes(b" as u64", &sBuf, &sPos)
            } else {
                SynthCore.pushByte('0', &sBuf, &sPos)
            }
        }
        SynthCore.pushBytes(b")\n    }\n", &sBuf, &sPos)
    }

    private static fun emitForwardArgs(_ src: Span<u8>, lp: usize, rp: usize, sBuf: inout Span<u8>, sPos: inout Span<usize>) {
        var p: usize = lp +% 1
        var idx: usize = 0
        while p < rp limit 16 {
            p = SynthCore.skipHorizWs(src, pos0: p, hi: rp)
            if p >= rp {
                break
            }
            let colon: usize = SynthCore.findByte(src, from: p, hi: rp, ch: ':')
            let comma: usize = SynthCore.findByte(src, from: p, hi: rp, ch: ',')
            if colon < rp && colon < comma {
                if idx > 0 {
                    SynthCore.pushBytes(b", ", &sBuf, &sPos)
                }
                if SynthCore.matchAt(src, at: p, hi: colon, b"_ ") {
                    let ns: usize = SynthCore.skipHorizWs(src, pos0: p +% 2, hi: colon)
                    let ne: usize = SynthCore.trimEnd(src, lo: ns, hi0: colon)
                    SynthCore.pushSlice(src, lo: ns, hi: ne, &sBuf, &sPos)
                } else {
                    let lEnd: usize = SynthCore.scanIdentEnd(src, pos0: p, hi: colon)
                    let rest: usize = SynthCore.skipHorizWs(src, pos0: lEnd, hi: colon)
                    SynthCore.pushSlice(src, lo: p, hi: lEnd, &sBuf, &sPos)
                    SynthCore.pushBytes(b": ", &sBuf, &sPos)
                    if rest < colon {
                        SynthCore.pushSlice(src, lo: rest, hi: SynthCore.trimEnd(src, lo: rest, hi0: colon), &sBuf, &sPos)
                    } else {
                        SynthCore.pushSlice(src, lo: p, hi: lEnd, &sBuf, &sPos)
                    }
                }
                idx +%= 1
            }
            p = comma < rp ? (comma +% 1) : rp
        }
    }

    private static fun emitDispatchCase(
        _ src: Span<u8>, sLo: usize, sHi: usize, sOb: usize, mLo: usize, mHi: usize, lp: usize, rp: usize,
        tagIdx: usize, isLast: bool, sBuf: inout Span<u8>, sPos: inout Span<usize>
    ) {
        var fLo = Span<usize>(stack: 4)
        var fHi = Span<usize>(stack: 4)
        var tLo = Span<usize>(stack: 4)
        var tHi = Span<usize>(stack: 4)
        let fCnt: usize = ExistentialSynth.scanStructFields(src, ob: sOb, &fLo, &fHi, &tLo, &tHi)
        if isLast {
            SynthCore.pushBytes(b"            default { ", &sBuf, &sPos)
        } else {
            SynthCore.pushBytes(b"            case ", &sBuf, &sPos)
            ExistentialSynth.pushU32Dec(tagIdx, &sBuf, &sPos)
            SynthCore.pushBytes(b" { ", &sBuf, &sPos)
        }
        SynthCore.pushSlice(src, lo: sLo, hi: sHi, &sBuf, &sPos)
        SynthCore.pushByte('(', &sBuf, &sPos)
        for k in 0..fCnt {
            if k > 0 {
                SynthCore.pushBytes(b", ", &sBuf, &sPos)
            }
            SynthCore.pushSlice(src, lo: fLo[k], hi: fHi[k], &sBuf, &sPos)
            SynthCore.pushBytes(b": self.w", &sBuf, &sPos)
            ExistentialSynth.pushU32Dec(k, &sBuf, &sPos)
            SynthCore.pushBytes(b" as ", &sBuf, &sPos)
            SynthCore.pushSlice(src, lo: tLo[k], hi: tHi[k], &sBuf, &sPos)
        }
        SynthCore.pushBytes(b").", &sBuf, &sPos)
        SynthCore.pushSlice(src, lo: mLo, hi: mHi, &sBuf, &sPos)
        SynthCore.pushByte('(', &sBuf, &sPos)
        ExistentialSynth.emitForwardArgs(src, lp: lp, rp: rp, &sBuf, &sPos)
        SynthCore.pushBytes(b") }\n", &sBuf, &sPos)
    }

    private static fun emitProtoMethods(
        _ src: Span<u8>, pOb: usize, _ sLo: Span<usize>, _ sHi: Span<usize>, _ sOb: Span<usize>, cCnt: usize,
        sBuf: inout Span<u8>, sPos: inout Span<usize>
    ) {
        var pos: usize = pOb +% 1
        var depth: u32 = 1
        while pos < src.count && depth > 0 limit 1024 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            let q: usize = SynthCore.skipHorizWs(src, pos0: pos, hi: le)
            if depth == 1 && SynthCore.matchAt(src, at: q, hi: le, b"fun ") {
                let mLo: usize = SynthCore.skipHorizWs(src, pos0: q +% 4, hi: le)
                let mHi: usize = SynthCore.scanIdentEnd(src, pos0: mLo, hi: le)
                let lp: usize = SynthCore.findByte(src, from: mHi, hi: le, ch: '(')
                let rp: usize = lp < le ? SynthCore.findMatchingDelim(src, openIdx: lp, hi: le, openCh: '(', closeCh: ')') : le
                if mHi > mLo && rp < le {
                    SynthCore.pushBytes(b"    pub ", &sBuf, &sPos)
                    SynthCore.pushSlice(src, lo: q, hi: SynthCore.trimEnd(src, lo: q, hi0: le), &sBuf, &sPos)
                    SynthCore.pushBytes(b" {\n        switch self.tag {\n", &sBuf, &sPos)
                    for ci in 0..cCnt {
                        ExistentialSynth.emitDispatchCase(src, sLo: sLo[ci], sHi: sHi[ci], sOb: sOb[ci], mLo: mLo, mHi: mHi, lp: lp, rp: rp, tagIdx: ci, isLast: ci +% 1 == cCnt, &sBuf, &sPos)
                    }
                    SynthCore.pushBytes(b"        }\n    }\n", &sBuf, &sPos)
                }
            }
            depth = ExistentialSynth.stepDepth(src, pos: pos, le: le, depth: depth)
            pos = le < src.count ? (le +% 1) : src.count
        }
    }

    private static fun synthesizeProtocolWitness(_ src: Span<u8>, pLo: usize, pHi: usize, pOb: usize, sBuf: inout Span<u8>, sPos: inout Span<usize>) {
        var sLo = Span<usize>(stack: 8)
        var sHi = Span<usize>(stack: 8)
        var sOb = Span<usize>(stack: 8)
        let cCnt: usize = ExistentialSynth.collectConformers(src, pLo: pLo, pHi: pHi, &sLo, &sHi, &sOb)
        if cCnt == 0 {
            return
        }
        SynthCore.pushBytes(b"\npub struct AlAny", &sBuf, &sPos)
        SynthCore.pushSlice(src, lo: pLo, hi: pHi, &sBuf, &sPos)
        SynthCore.pushBytes(b" {\n    pub let tag: u32\n    pub let w0: u64\n    pub let w1: u64\n    pub let w2: u64\n    pub let w3: u64\n    /// Default zero-initialized existential witness for `Span<any P>` / `ObjectPool<any P>` storage.\n    pub static fun zero() -> AlAny", &sBuf, &sPos)
        SynthCore.pushSlice(src, lo: pLo, hi: pHi, &sBuf, &sPos)
        SynthCore.pushBytes(b" {\n        AlAny", &sBuf, &sPos)
        SynthCore.pushSlice(src, lo: pLo, hi: pHi, &sBuf, &sPos)
        SynthCore.pushBytes(b"(tag: 0, w0: 0, w1: 0, w2: 0, w3: 0)\n    }\n", &sBuf, &sPos)
        for ci in 0..cCnt {
            ExistentialSynth.emitWrapFactory(src, pLo: pLo, pHi: pHi, sLo: sLo[ci], sHi: sHi[ci], sOb: sOb[ci], tagIdx: ci, &sBuf, &sPos)
        }
        ExistentialSynth.emitProtoMethods(src, pOb: pOb, sLo, sHi, sOb, cCnt: cCnt, &sBuf, &sPos)
        SynthCore.pushBytes(b"}\n", &sBuf, &sPos)
    }

    private static fun emitOneAnyRewrite(_ src: Span<u8>, pLo: usize, pHi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"AlAny", &out, &pos)
        SynthCore.pushSlice(src, lo: pLo, hi: pHi, &out, &pos)
        if pHi < src.count && src[pHi] == '(' {
            let cLo: usize = SynthCore.skipHorizWs(src, pos0: pHi +% 1, hi: src.count)
            let cHi: usize = SynthCore.scanIdentEnd(src, pos0: cLo, hi: src.count)
            if cHi > cLo && src[cLo] >= 'A' && src[cLo] <= 'Z' {
                SynthCore.pushBytes(b".from", &out, &pos)
                SynthCore.pushSlice(src, lo: cLo, hi: cHi, &out, &pos)
            }
        }
    }

    private static fun rewriteAnyOccurrences(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = 0
        while i < src.count limit 262_144 {
            if i +% 1 < src.count && src[i] == '/' && src[i +% 1] == '/' {
                let le: usize = SynthCore.findByte(src, from: i, hi: src.count, ch: '\n')
                SynthCore.pushSlice(src, lo: i, hi: le, &out, &pos)
                i = le
                continue
            }
            if ExistentialSynth.isAnyProtoAt(src, at: i, off: 0, end: src.count) {
                let pLo: usize = i +% 4
                let pHi: usize = SynthCore.scanIdentEnd(src, pos0: pLo, hi: src.count)
                ExistentialSynth.emitOneAnyRewrite(src, pLo: pLo, pHi: pHi, &out, &pos)
                i = pHi
                continue
            }
            SynthCore.pushByte(src[i], &out, &pos)
            i +%= 1
        }
    }

    /// Lowers `any Protocol` existential types & constructors into zero-vtable `AlAny<P>` structs in `out`,
    /// discovering conforming structs across both `src` and cross-module `universe` (`srcPool`).
    pub static fun expandSourceInUniverse(_ src: Span<u8>, universe: Span<u8>, out: inout Span<u8>) -> usize {
        if !ExistentialSynth.containsAnyProtocol(universe, off: 0, len: universe.count) {
            return 0
        }
        var pos = Span<usize>(stack: 1)
        ExistentialSynth.rewriteAnyOccurrences(src, &out, &pos)
        var seenLo = Span<usize>(stack: 16)
        var seenHi = Span<usize>(stack: 16)
        var seenCnt: usize = 0
        var scanPos: usize = 0
        while scanPos < universe.count limit 262_144 {
            let le: usize = SynthCore.findByte(universe, from: scanPos, hi: universe.count, ch: '\n')
            var q: usize = SynthCore.skipHorizWs(universe, pos0: scanPos, hi: le)
            if SynthCore.matchAt(universe, at: q, hi: le, b"pub ") {
                q = SynthCore.skipHorizWs(universe, pos0: q +% 4, hi: le)
            }
            if SynthCore.matchAt(universe, at: q, hi: le, b"protocol ") {
                let pLo: usize = SynthCore.skipHorizWs(universe, pos0: q +% 9, hi: le)
                let pHi: usize = SynthCore.scanIdentEnd(universe, pos0: pLo, hi: le)
                let ob: usize = SynthCore.findByte(universe, from: pHi, hi: universe.count, ch: '{')
                if pHi > pLo && ob < universe.count && !ExistentialSynth.hasSeenIdent(universe, seenLo, seenHi, cnt: seenCnt, ns: pLo, ne: pHi) && ExistentialSynth.hasLocalProtoDecl(src, universe, pLo: pLo, pHi: pHi) && ExistentialSynth.srcMentionsAnyProto(universe, universe, pLo: pLo, pHi: pHi) {
                    if seenCnt < 16 {
                        seenLo[seenCnt] = pLo
                        seenHi[seenCnt] = pHi
                        seenCnt +%= 1
                    }
                    ExistentialSynth.synthesizeProtocolWitness(universe, pLo: pLo, pHi: pHi, pOb: ob, &out, &pos)
                }
            }
            scanPos = le < universe.count ? (le +% 1) : universe.count
        }
        pos[0]
    }

    private static fun srcMentionsAnyProto(_ src: Span<u8>, _ uni: Span<u8>, pLo: usize, pHi: usize) -> bool {
        let pLen: usize = pHi -% pLo
        var i: usize = 0
        while i +% 4 +% pLen <= src.count limit 262_144 {
            if src[i] == 'a' && SynthCore.matchAt(src, at: i, hi: src.count, b"any ") && (i == 0 || !SynthCore.isIdentByte(src[i -% 1])) {
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: i +% 4, hi: src.count)
                if ne -% (i +% 4) == pLen && ExistentialSynth.bytesEq(src, aLo: i +% 4, aHi: ne, uni, bLo: pLo, bHi: pHi) {
                    return true
                }
            }
            i +%= 1
        }
        false
    }

    private static fun bytesEq(_ a: Span<u8>, aLo: usize, aHi: usize, _ b: Span<u8>, bLo: usize, bHi: usize) -> bool {
        if aHi < aLo || bHi < bLo || (aHi -% aLo) != (bHi -% bLo) || aHi > a.count || bHi > b.count {
            return false
        }
        for k in 0..(aHi -% aLo) {
            if a[aLo +% k] != b[bLo +% k] {
                return false
            }
        }
        true
    }

    private static fun expandOneFileOnly(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        if !ExistentialSynth.containsAnyProtocol(src, off: 0, len: src.count) {
            return 0
        }
        var pos = Span<usize>(stack: 1)
        ExistentialSynth.rewriteAnyOccurrences(src, &out, &pos)
        var scanPos: usize = 0
        while scanPos < src.count limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: scanPos, hi: src.count, ch: '\n')
            var q: usize = SynthCore.skipHorizWs(src, pos0: scanPos, hi: le)
            if SynthCore.matchAt(src, at: q, hi: le, b"pub ") {
                q = SynthCore.skipHorizWs(src, pos0: q +% 4, hi: le)
            }
            if SynthCore.matchAt(src, at: q, hi: le, b"protocol ") {
                let pLo: usize = SynthCore.skipHorizWs(src, pos0: q +% 9, hi: le)
                let pHi: usize = SynthCore.scanIdentEnd(src, pos0: pLo, hi: le)
                let ob: usize = SynthCore.findByte(src, from: pHi, hi: src.count, ch: '{')
                if pHi > pLo && ob < src.count {
                    ExistentialSynth.synthesizeProtocolWitness(src, pLo: pLo, pHi: pHi, pOb: ob, &out, &pos)
                }
            }
            scanPos = le < src.count ? (le +% 1) : src.count
        }
        pos[0]
    }

    /// Single-file wrapper for `expandSourceInUniverse`.
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        ExistentialSynth.expandOneFileOnly(src, &out)
    }

    private static fun hasLocalProtoDecl(_ src: Span<u8>, _ uni: Span<u8>, pLo: usize, pHi: usize) -> bool {
        var pos: usize = 0
        while pos < src.count limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            var q: usize = SynthCore.skipHorizWs(src, pos0: pos, hi: le)
            if SynthCore.matchAt(src, at: q, hi: le, b"pub ") {
                q = SynthCore.skipHorizWs(src, pos0: q +% 4, hi: le)
            }
            if SynthCore.matchAt(src, at: q, hi: le, b"protocol ") {
                let ns: usize = SynthCore.skipHorizWs(src, pos0: q +% 9, hi: le)
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: le)
                if ExistentialSynth.bytesEq(src, aLo: ns, aHi: ne, uni, bLo: pLo, bHi: pHi) {
                    return true
                }
            }
            pos = le < src.count ? (le +% 1) : src.count
        }
        false
    }
}

test "ExistentialSynth lowers any Protocol & concrete wrappers into zero-vtable __AlAny_<P> witness" {
    let src: Span<u8> = b"proven mod m\npub protocol Scorer {\n    fun score(_ x: i64) -> i64\n}\npub struct Mult: Scorer {\n    pub let k: i64\n    pub fun score(_ x: i64) -> i64 { x * self.k }\n}\npub fun useIt(_ s: any Scorer) -> i64 { s.score(5) }\n"
    expect(ExistentialSynth.containsAnyProtocol(src, off: 0, len: src.count))
    var out = Span<u8>(heap: 8192)
    let n: usize = ExistentialSynth.expandSource(src, &out)
    expect(n > src.count)
}
