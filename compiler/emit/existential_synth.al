/// Open-World 2-Word Borrowed `any P` / `inout any P` + Closed-World `sealed protocol` Existential Lowering (`proven mod`).
///
/// Supports BOTH existential tiers with zero hidden heap allocations (BSOTA-21 & BSOTA-30):
/// 1. Closed-world `AlAny<P>` (`sealed protocol P` & small value `any P`): flat tagged struct `(tag, w0..w3)`.
/// 2. Open-world 2-word borrowed fat pointer `AlRefAny<P>` (`any P`, `inout any P`, `any P(&x)`):
///    16-byte `local struct { dataPtr: u64, vtablePtr: u64 }` (up to 16 fields, `Span<T>`, `mutating fun`, `fromBoxAddr`).
/// 3. Propagates protocol `spec { effects ... }` bounds while stripping `constant_time` from open-world vtable dispatch.
proven mod compiler.emit.existential_synth

use compiler.emit.synth_core

/// Stateless source-to-source lowering for open-world 2-word `any P`/`inout any P` and closed-world `sealed protocol` `any P`.
pub struct ExistentialSynth {
    private static fun putB(_ b: Span<u8>, o: inout Span<u8>, p: inout Span<usize>) { SynthCore.pushBytes(b, &o, &p) }
    private static fun putS(_ s: Span<u8>, _ lo: usize, _ hi: usize, o: inout Span<u8>, p: inout Span<usize>) { SynthCore.pushSlice(s, lo: lo, hi: hi, &o, &p) }
    private static fun putBS(_ b: Span<u8>, _ s: Span<u8>, _ lo: usize, _ hi: usize, o: inout Span<u8>, p: inout Span<usize>) { SynthCore.pushBytes(b, &o, &p)
        SynthCore.pushSlice(s, lo: lo, hi: hi, &o, &p) }
    private static fun putBU(_ b: Span<u8>, _ v: usize, o: inout Span<u8>, p: inout Span<usize>) { SynthCore.pushBytes(b, &o, &p)
        SynthCore.pushUsize(v, &o, &p) }
    private static fun isAnyProtoAt(_ src: Span<u8>, at i: usize, off: usize, end: usize) -> bool { src[i] == 'a' && SynthCore.matchAt(src, at: i, hi: end, b"any ") && (i == off || !SynthCore.isIdentByte(src[i -% 1])) && src[i +% 4] >= 'A' && src[i +% 4] <= 'Z' }
    private static fun isSealedProtoAt(_ src: Span<u8>, at i: usize, off: usize, end: usize) -> bool { src[i] == 's' && (i == off || !SynthCore.isIdentByte(src[i -% 1])) && SynthCore.matchAt(src, at: i, hi: end, b"sealed protocol ") }
    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` contains `any <UpperIdent>` or `sealed protocol`.
    pub static fun containsAnyProtocol(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 5 || off > src.count || len > src.count -% off { return false }
        let end: usize = off +% len
        var i: usize = off
        while i +% 4 < end limit 262_144 {
            let b: u8 = src[i]
            if b == '/' && src[i +% 1] == '/' { i = SynthCore.findByte(src, from: i, hi: end, ch: '\n') +% 1 }
            else if b == '"' { i = SynthCore.findByte(src, from: i +% 1, hi: end, ch: '"') +% 1 }
            else if ExistentialSynth.isAnyProtoAt(src, at: i, off: off, end: end) || ExistentialSynth.isSealedProtoAt(src, at: i, off: off, end: end) { return true }
            else { i +%= 1 }
        }
        false
    }
    private static fun stepDepth(_ src: Span<u8>, pos: usize, le: usize, depth: u32) -> u32 { var d: u32 = depth
        for k in pos..le { d = src[k] == '{' ? (d +% 1) : ((src[k] == '}' && d > 0) ? (d -% 1) : d) }
        d }
    private static fun bytesEq(_ a: Span<u8>, aLo: usize, aHi: usize, _ b: Span<u8>, bLo: usize, bHi: usize) -> bool {
        if aHi < aLo || bHi < bLo || (aHi -% aLo) != (bHi -% bLo) || aHi > a.count || bHi > b.count { return false }
        for k in 0..(aHi -% aLo) { if a[aLo +% k] != b[bLo +% k] { return false } }
        true }
    private static fun isSpanTy(_ src: Span<u8>, lo: usize, hi: usize) -> bool { SynthCore.matchAt(src, at: lo, hi: hi, b"Span<") }
    private static fun parseFieldDeclLine(_ src: Span<u8>, pos: usize, le: usize, idx: usize, f: inout Span<usize>) -> bool {
        var q: usize = SynthCore.skipHorizWs(src, pos0: pos, hi: le)
        if SynthCore.matchAt(src, at: q, hi: le, b"pub ") { q = SynthCore.skipHorizWs(src, pos0: q +% 4, hi: le) }
        else if SynthCore.matchAt(src, at: q, hi: le, b"private ") { q = SynthCore.skipHorizWs(src, pos0: q +% 8, hi: le) }
        if !SynthCore.matchAt(src, at: q, hi: le, b"let ") && !SynthCore.matchAt(src, at: q, hi: le, b"var ") { return false }
        let ns: usize = SynthCore.skipHorizWs(src, pos0: q +% 4, hi: le)
        let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: le)
        let colon: usize = SynthCore.findByte(src, from: ne, hi: le, ch: ':')
        if ne <= ns || colon >= le || SynthCore.findByte(src, from: colon, hi: le, ch: '{') < le { return false }
        let ts: usize = SynthCore.skipHorizWs(src, pos0: colon +% 1, hi: le)
        f[idx] = ns
        f[16 +% idx] = ne
        f[32 +% idx] = ts
        f[48 +% idx] = SynthCore.trimEnd(src, lo: ts, hi0: SynthCore.findByte(src, from: ts, hi: le, ch: '='))
        true }
    private static fun scanStructFields(_ src: Span<u8>, ob: usize, maxFields: usize, f: inout Span<usize>) -> usize {
        var count: usize = 0
        var depth: u32 = 1
        var pos: usize = ob +% 1
        while pos < src.count && depth > 0 && count < maxFields limit 1024 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            if depth == 1 && ExistentialSynth.parseFieldDeclLine(src, pos: pos, le: le, idx: count, &f) { count +%= 1 }
            depth = ExistentialSynth.stepDepth(src, pos: pos, le: le, depth: depth)
            pos = le < src.count ? (le +% 1) : src.count }
        count }
    private static fun lineContainsProtoName(_ src: Span<u8>, colon: usize, ob: usize, pLo: usize, pHi: usize) -> bool {
        var i: usize = colon +% 1
        while i < ob limit 256 {
            if SynthCore.isIdentByte(src[i]) { let ne: usize = SynthCore.scanIdentEnd(src, pos0: i, hi: ob)
                if SynthCore.sliceEq(src, aLo: i, aHi: ne, bLo: pLo, bHi: pHi) { return true }
                i = ne } else { i +%= 1 } }
        false }
    private static fun hasSeenIdent(_ src: Span<u8>, _ sLo: Span<usize>, _ sHi: Span<usize>, cnt: usize, ns: usize, ne: usize) -> bool {
        for k in 0..cnt { if SynthCore.sliceEq(src, aLo: sLo[k], aHi: sHi[k], bLo: ns, bHi: ne) { return true } }
        false
    }
    private static fun parseConformerStruct(_ src: Span<u8>, pos: usize, le: usize, pLo: usize, pHi: usize, out: inout Span<usize>) -> bool {
        var q: usize = SynthCore.skipHorizWs(src, pos0: pos, hi: le)
        if SynthCore.matchAt(src, at: q, hi: le, b"pub ") { q = SynthCore.skipHorizWs(src, pos0: q +% 4, hi: le) }
        if SynthCore.matchAt(src, at: q, hi: le, b"local ") { q = SynthCore.skipHorizWs(src, pos0: q +% 6, hi: le) }
        if !SynthCore.matchAt(src, at: q, hi: le, b"struct ") { return false }
        let ns: usize = SynthCore.skipHorizWs(src, pos0: q +% 7, hi: le)
        let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: le)
        let afterN: usize = SynthCore.skipHorizWs(src, pos0: ne, hi: le)
        let colon: usize = SynthCore.findByte(src, from: ne, hi: le, ch: ':')
        let ob: usize = SynthCore.findByte(src, from: ne, hi: le, ch: '{')
        if ne <= ns || (afterN < le && src[afterN] == '<') || colon >= ob || ob >= le || !ExistentialSynth.lineContainsProtoName(src, colon: colon, ob: ob, pLo: pLo, pHi: pHi) { return false }
        out[0] = ns
        out[1] = ne
        out[2] = ob
        true }
    private static fun collectConformers(_ src: Span<u8>, pLo: usize, pHi: usize, cs: inout Span<usize>) -> usize {
        var cnt: usize = 0
        var pos: usize = 0
        var rec = Span<usize>(stack: 3)
        while pos < src.count && cnt < 16 limit 262_144 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            if ExistentialSynth.parseConformerStruct(src, pos: pos, le: le, pLo: pLo, pHi: pHi, &rec) && !ExistentialSynth.hasSeenIdent(src, cs[0..16], cs[16..32], cnt: cnt, ns: rec[0], ne: rec[1]) { cs[cnt] = rec[0]
                cs[16 +% cnt] = rec[1]
                cs[32 +% cnt] = rec[2]
                cnt +%= 1 }
            pos = le < src.count ? (le +% 1) : src.count }
        cnt }
    private static fun isSmallScalarConformer(_ src: Span<u8>, sOb: usize) -> bool {
        var f = Span<usize>(stack: 64)
        let n: usize = ExistentialSynth.scanStructFields(src, ob: sOb, maxFields: 16, &f)
        if n > 4 { return false }
        for k in 0..n { if ExistentialSynth.isSpanTy(src, lo: f[32 +% k], hi: f[48 +% k]) { return false } }
        true
    }
    private static fun emitForwardArgOne(_ src: Span<u8>, p: usize, colon: usize, lim: usize, o: inout Span<u8>, sp: inout Span<usize>) {
        let isInout: bool = SynthCore.matchAt(src, at: SynthCore.skipHorizWs(src, pos0: colon +% 1, hi: lim), hi: lim, b"inout ")
        if SynthCore.matchAt(src, at: p, hi: colon, b"_ ") { let ns: usize = SynthCore.skipHorizWs(src, pos0: p +% 2, hi: colon)
            if isInout { SynthCore.pushByte('&', &o, &sp) }
            ExistentialSynth.putS(src, ns, SynthCore.trimEnd(src, lo: ns, hi0: colon), &o, &sp)
            return }
        let lEnd: usize = SynthCore.scanIdentEnd(src, pos0: p, hi: colon)
        let rest: usize = SynthCore.skipHorizWs(src, pos0: lEnd, hi: colon)
        ExistentialSynth.putS(src, p, lEnd, &o, &sp)
        ExistentialSynth.putB(isInout ? b": &" : b": ", &o, &sp)
        ExistentialSynth.putS(src, rest < colon ? rest : p, rest < colon ? SynthCore.trimEnd(src, lo: rest, hi0: colon) : lEnd, &o, &sp)
    }
    private static fun emitForwardArgs(_ src: Span<u8>, lp: usize, rp: usize, o: inout Span<u8>, sp: inout Span<usize>) {
        var p: usize = lp +% 1
        var idx: usize = 0
        while p < rp limit 16 {
            p = SynthCore.skipHorizWs(src, pos0: p, hi: rp)
            if p >= rp { break }
            let colon: usize = SynthCore.findByte(src, from: p, hi: rp, ch: ':')
            let comma: usize = SynthCore.findByte(src, from: p, hi: rp, ch: ',')
            if colon < rp && colon < comma {
                if idx > 0 { ExistentialSynth.putB(b", ", &o, &sp) }
                ExistentialSynth.emitForwardArgOne(src, p: p, colon: colon, lim: comma < rp ? comma : rp, &o, &sp)
                idx +%= 1
            }
            p = comma < rp ? (comma +% 1) : rp
        }
    }
    private static fun emitWrapFactory(_ src: Span<u8>, pLo: usize, pHi: usize, sLo: usize, sHi: usize, sOb: usize, tagIdx: usize, o: inout Span<u8>, sp: inout Span<usize>) {
        var f = Span<usize>(stack: 64)
        let fCnt: usize = ExistentialSynth.scanStructFields(src, ob: sOb, maxFields: 4, &f)
        ExistentialSynth.putBS(b"    pub static fun from", src, sLo, sHi, &o, &sp)
        ExistentialSynth.putBS(b"(_ v: ", src, sLo, sHi, &o, &sp)
        ExistentialSynth.putBS(b") -> AlAny", src, pLo, pHi, &o, &sp)
        ExistentialSynth.putBS(b" { AlAny", src, pLo, pHi, &o, &sp)
        ExistentialSynth.putBU(b"(tag: ", tagIdx, &o, &sp)
        for k in 0..4 {
            ExistentialSynth.putBU(b", w", k, &o, &sp)
            if k < fCnt { ExistentialSynth.putBS(b": v.", src, f[k], f[16 +% k], &o, &sp)
                ExistentialSynth.putB(b" as u64", &o, &sp) }
            else { ExistentialSynth.putB(b": 0", &o, &sp) }
        }
        ExistentialSynth.putB(b") }\n", &o, &sp)
    }
    private static fun emitValueDispatchCase(_ src: Span<u8>, sLo: usize, sHi: usize, sOb: usize, _ mSpan: Span<usize>, tagIdx: usize, isLast: bool, o: inout Span<u8>, sp: inout Span<usize>) {
        var f = Span<usize>(stack: 64)
        let fCnt: usize = ExistentialSynth.scanStructFields(src, ob: sOb, maxFields: 4, &f)
        if isLast { ExistentialSynth.putB(b"            default { ", &o, &sp) }
        else { ExistentialSynth.putBU(b"            case ", tagIdx, &o, &sp)
            ExistentialSynth.putB(b" { ", &o, &sp) }
        ExistentialSynth.putS(src, sLo, sHi, &o, &sp)
        SynthCore.pushByte('(', &o, &sp)
        for k in 0..fCnt {
            if k > 0 { ExistentialSynth.putB(b", ", &o, &sp) }
            ExistentialSynth.putS(src, f[k], f[16 +% k], &o, &sp)
            ExistentialSynth.putBU(b": self.w", k, &o, &sp)
            ExistentialSynth.putBS(b" as ", src, f[32 +% k], f[48 +% k], &o, &sp)
        }
        ExistentialSynth.putBS(b").", src, mSpan[0], mSpan[1], &o, &sp)
        SynthCore.pushByte('(', &o, &sp)
        ExistentialSynth.emitForwardArgs(src, lp: mSpan[2], rp: mSpan[3], &o, &sp)
        ExistentialSynth.putB(b") }\n", &o, &sp)
    }
    private static fun emitFieldLoadExpr(_ src: Span<u8>, tLo: usize, tHi: usize, wi: usize, o: inout Span<u8>, sp: inout Span<usize>) -> usize {
        if ExistentialSynth.isSpanTy(src, lo: tLo, hi: tHi) {
            ExistentialSynth.putBU(b"Span(w[", wi, &o, &sp)
            ExistentialSynth.putBS(b"] as *", src, tLo +% 5, tHi > tLo +% 5 ? (tHi -% 1) : (tLo +% 5), &o, &sp)
            ExistentialSynth.putBU(b", count: w[", wi +% 1, &o, &sp)
            ExistentialSynth.putB(b"] as usize)", &o, &sp)
            return wi +% 2
        }
        ExistentialSynth.putBU(b"(w[", wi, &o, &sp)
        if SynthCore.eqWord(src, lo: tLo, hi: tHi, b"bool") { ExistentialSynth.putB(b"] != 0)", &o, &sp) }
        else { ExistentialSynth.putBS(b"] as ", src, tLo, tHi, &o, &sp)
            SynthCore.pushByte(')', &o, &sp) }
        wi +% 1
    }
    private static fun emitFieldStoreStmt(_ src: Span<u8>, fLo: usize, fHi: usize, tLo: usize, tHi: usize, wi: usize, o: inout Span<u8>, sp: inout Span<usize>) -> usize {
        if ExistentialSynth.isSpanTy(src, lo: tLo, hi: tHi) {
            ExistentialSynth.putBU(b"w[", wi, &o, &sp)
            ExistentialSynth.putBS(b"] = UnsafeRawBuffer.pointerToU64(_alTmp.", src, fLo, fHi, &o, &sp)
            ExistentialSynth.putBU(b".ptr)\n                w[", wi +% 1, &o, &sp)
            ExistentialSynth.putBS(b"] = _alTmp.", src, fLo, fHi, &o, &sp)
            ExistentialSynth.putB(b".count as u64\n                ", &o, &sp)
            return wi +% 2
        }
        ExistentialSynth.putBU(b"w[", wi, &o, &sp)
        ExistentialSynth.putBS(b"] = _alTmp.", src, fLo, fHi, &o, &sp)
        ExistentialSynth.putB(SynthCore.eqWord(src, lo: tLo, hi: tHi, b"bool") ? b" ? 1 : 0\n                " : b" as u64\n                ", &o, &sp)
        wi +% 1
    }
    private static fun emitRefDispatchCase(_ src: Span<u8>, _ meta: Span<usize>, _ mSpan: Span<usize>, flags: u32, o: inout Span<u8>, sp: inout Span<usize>) {
        var f = Span<usize>(stack: 64)
        let fCnt: usize = ExistentialSynth.scanStructFields(src, ob: meta[2], maxFields: 16, &f)
        var wTot: usize = 0
        for k in 0..fCnt { wTot +%= ExistentialSynth.isSpanTy(src, lo: f[32 +% k], hi: f[48 +% k]) ? 2 : 1 }
        if (flags & 4) != 0 { ExistentialSynth.putB(b"            default {\n                unsafe {\n", &o, &sp) }
        else { ExistentialSynth.putBU(b"            case ", meta[3] +% 1, &o, &sp)
            ExistentialSynth.putB(b" {\n                unsafe {\n", &o, &sp) }
        ExistentialSynth.putBU(b"                var w: Span<u64> = Span(self.dataPtr as *u64, count: ", wTot > 0 ? wTot : 1, &o, &sp)
        ExistentialSynth.putBS(b")\n                var _alTmp = ", src, meta[0], meta[1], &o, &sp)
        SynthCore.pushByte('(', &o, &sp)
        var wi: usize = 0
        for k in 0..fCnt {
            if k > 0 { ExistentialSynth.putB(b", ", &o, &sp) }
            ExistentialSynth.putS(src, f[k], f[16 +% k], &o, &sp)
            ExistentialSynth.putB(b": ", &o, &sp)
            wi = ExistentialSynth.emitFieldLoadExpr(src, tLo: f[32 +% k], tHi: f[48 +% k], wi: wi, &o, &sp)
        }
        ExistentialSynth.putBS((flags & 2) != 0 ? b")\n                _alTmp." : b")\n                let _alRes = _alTmp.", src, mSpan[0], mSpan[1], &o, &sp)
        SynthCore.pushByte('(', &o, &sp)
        ExistentialSynth.emitForwardArgs(src, lp: mSpan[2], rp: mSpan[3], &o, &sp)
        ExistentialSynth.putB(b")\n                ", &o, &sp)
        if (flags & 1) != 0 { var sw: usize = 0
            for k in 0..fCnt { sw = ExistentialSynth.emitFieldStoreStmt(src, fLo: f[k], fHi: f[16 +% k], tLo: f[32 +% k], tHi: f[48 +% k], wi: sw, &o, &sp) } }
        ExistentialSynth.putB((flags & 2) == 0 ? b"_alRes\n                }\n            }\n" : b"                }\n            }\n", &o, &sp)
    }
    private static fun emitMethodHeaderSanitized(_ src: Span<u8>, q: usize, le: usize, stripCt: bool, o: inout Span<u8>, sp: inout Span<usize>) {
        let trimHi: usize = SynthCore.trimEnd(src, lo: q, hi0: le)
        ExistentialSynth.putB(b"    pub ", &o, &sp)
        if !stripCt { ExistentialSynth.putS(src, q, trimHi, &o, &sp)
            return }
        var i: usize = q
        while i < trimHi limit 512 {
            if SynthCore.matchAt(src, at: i, hi: trimHi, b"constant_time,") { i +%= 14 }
            else if SynthCore.matchAt(src, at: i, hi: trimHi, b", constant_time") { i +%= 15 }
            else if SynthCore.matchAt(src, at: i, hi: trimHi, b"constant_time") { i +%= 13 }
            else { SynthCore.pushByte(src[i], &o, &sp)
                i +%= 1 }
        }
    }
    private static fun emitOneProtoMethod(_ src: Span<u8>, q: usize, le: usize, _ sLo: Span<usize>, _ sHi: Span<usize>, _ sOb: Span<usize>, cCnt: usize, isMut: bool, isRef: bool, o: inout Span<u8>, sp: inout Span<usize>) {
        let mLo: usize = SynthCore.skipHorizWs(src, pos0: q +% (isMut ? 13 : 4), hi: le)
        let mHi: usize = SynthCore.scanIdentEnd(src, pos0: mLo, hi: le)
        let lp: usize = SynthCore.findByte(src, from: mHi, hi: le, ch: '(')
        let rp: usize = lp < le ? SynthCore.findMatchingDelim(src, openIdx: lp, hi: le, openCh: '(', closeCh: ')') : le
        if mHi <= mLo || rp >= le { return }
        let isVoid: bool = SynthCore.findByte(src, from: rp, hi: le, ch: '>') >= le
        ExistentialSynth.emitMethodHeaderSanitized(src, q: q, le: le, stripCt: isRef, &o, &sp)
        ExistentialSynth.putB(isRef ? b" {\n        switch self.vtablePtr {\n" : b" {\n        switch self.tag {\n", &o, &sp)
        var mSpan = Span<usize>(stack: 8)
        mSpan[0] = mLo
        mSpan[1] = mHi
        mSpan[2] = lp
        mSpan[3] = rp
        for ci in 0..cCnt {
            if isRef { mSpan[4] = sLo[ci]
                mSpan[5] = sHi[ci]
                mSpan[6] = sOb[ci]
                mSpan[7] = ci
                ExistentialSynth.emitRefDispatchCase(src, mSpan[4..8], mSpan[0..4], flags: (isMut ? 1 : 0) | (isVoid ? 2 : 0) | (ci +% 1 == cCnt ? 4 : 0), &o, &sp) }
            else { ExistentialSynth.emitValueDispatchCase(src, sLo: sLo[ci], sHi: sHi[ci], sOb: sOb[ci], mSpan[0..4], tagIdx: ci, isLast: ci +% 1 == cCnt, &o, &sp) }
        }
        ExistentialSynth.putB(b"        }\n    }\n", &o, &sp)
    }
    private static fun emitProtoMethods(_ src: Span<u8>, pOb: usize, _ cs: Span<usize>, cCnt: usize, isRef: bool, o: inout Span<u8>, sp: inout Span<usize>) {
        var pos: usize = pOb +% 1
        var depth: u32 = 1
        while pos < src.count && depth > 0 limit 1024 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            let q: usize = SynthCore.skipHorizWs(src, pos0: pos, hi: le)
            if depth == 1 && (SynthCore.matchAt(src, at: q, hi: le, b"mutating fun ") || SynthCore.matchAt(src, at: q, hi: le, b"fun ")) {
                ExistentialSynth.emitOneProtoMethod(src, q: q, le: le, cs[0..16], cs[16..32], cs[32..48], cCnt: cCnt, isMut: SynthCore.matchAt(src, at: q, hi: le, b"mutating fun "), isRef: isRef, &o, &sp)
            }
            depth = ExistentialSynth.stepDepth(src, pos: pos, le: le, depth: depth)
            pos = le < src.count ? (le +% 1) : src.count
        }
    }
    private static fun emitRefFatPointerWitness(_ src: Span<u8>, pLo: usize, pHi: usize, pOb: usize, _ cs: Span<usize>, cCnt: usize, o: inout Span<u8>, sp: inout Span<usize>) {
        ExistentialSynth.putBS(b"\npub local struct AlRefAny", src, pLo, pHi, &o, &sp)
        ExistentialSynth.putB(b" {\n    pub let dataPtr: u64\n    pub let vtablePtr: u64\n    pub init(boxAddress dataPtr: u64, vtablePtr: u64) spec { effects no_alloc, no_recursion } { AlRefAny", &o, &sp)
        ExistentialSynth.putS(src, pLo, pHi, &o, &sp)
        ExistentialSynth.putB(b"(dataPtr: dataPtr, vtablePtr: vtablePtr) }\n", &o, &sp)
        for ci in 0..cCnt {
            ExistentialSynth.putBS(b"    pub static var vtable", src, cs[ci], cs[16 +% ci], &o, &sp)
            ExistentialSynth.putBU(b": u64 spec { effects no_alloc, no_recursion } { ", ci +% 1, &o, &sp)
            ExistentialSynth.putBS(b" }\n    pub init(borrow", src, cs[ci], cs[16 +% ci], &o, &sp)
            ExistentialSynth.putBS(b" v: inout ", src, cs[ci], cs[16 +% ci], &o, &sp)
            ExistentialSynth.putBS(b") spec { effects no_alloc, no_recursion } { AlRefAny", src, pLo, pHi, &o, &sp)
            ExistentialSynth.putBU(b"(dataPtr: unsafe { UnsafeRawBuffer.pointerToU64(&v) }, vtablePtr: ", ci +% 1, &o, &sp)
            ExistentialSynth.putB(b") }\n", &o, &sp)
        }
        ExistentialSynth.emitProtoMethods(src, pOb: pOb, cs, cCnt: cCnt, isRef: true, &o, &sp)
        ExistentialSynth.putB(b"}\n", &o, &sp)
    }
    private static fun synthesizeProtocolWitness(_ src: Span<u8>, pLo: usize, pHi: usize, pOb: usize, isSealed: bool, o: inout Span<u8>, sp: inout Span<usize>) {
        var cs = Span<usize>(stack: 48)
        let cCnt: usize = ExistentialSynth.collectConformers(src, pLo: pLo, pHi: pHi, &cs)
        if cCnt == 0 { return }
        if !isSealed { ExistentialSynth.emitRefFatPointerWitness(src, pLo: pLo, pHi: pHi, pOb: pOb, cs, cCnt: cCnt, &o, &sp) }
        var vs = Span<usize>(stack: 48)
        var vCnt: usize = 0
        for ci in 0..cCnt {
            if ExistentialSynth.isSmallScalarConformer(src, sOb: cs[32 +% ci]) { vs[vCnt] = cs[ci]
                vs[16 +% vCnt] = cs[16 +% ci]
                vs[32 +% vCnt] = cs[32 +% ci]
                vCnt +%= 1 }
        }
        if vCnt == 0 { return }
        ExistentialSynth.putBS(b"\npub struct AlAny", src, pLo, pHi, &o, &sp)
        ExistentialSynth.putBS(b" {\n    pub let tag: u32\n    pub let w0: u64\n    pub let w1: u64\n    pub let w2: u64\n    pub let w3: u64\n    pub static fun zero() -> AlAny", src, pLo, pHi, &o, &sp)
        ExistentialSynth.putBS(b" { AlAny", src, pLo, pHi, &o, &sp)
        ExistentialSynth.putB(b"(tag: 0, w0: 0, w1: 0, w2: 0, w3: 0) }\n", &o, &sp)
        for ci in 0..vCnt { ExistentialSynth.emitWrapFactory(src, pLo: pLo, pHi: pHi, sLo: vs[ci], sHi: vs[16 +% ci], sOb: vs[32 +% ci], tagIdx: ci, &o, &sp) }
        ExistentialSynth.emitProtoMethods(src, pOb: pOb, vs, cCnt: vCnt, isRef: false, &o, &sp)
        ExistentialSynth.putB(b"}\n", &o, &sp)
    }
    private static fun findLocalVarType(_ src: Span<u8>, vLo: usize, vHi: usize, limitPos: usize, outSpan: inout Span<usize>) -> bool {
        var pos: usize = 0
        var found = false
        while pos < limitPos limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: limitPos, ch: '\n')
            let q: usize = SynthCore.skipHorizWs(src, pos0: pos, hi: le)
            if SynthCore.matchAt(src, at: q, hi: le, b"var ") || SynthCore.matchAt(src, at: q, hi: le, b"let ") {
                let ns: usize = SynthCore.skipHorizWs(src, pos0: q +% 4, hi: le)
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: le)
                if SynthCore.sliceEq(src, aLo: ns, aHi: ne, bLo: vLo, bHi: vHi) {
                    let colon: usize = SynthCore.findByte(src, from: ne, hi: le, ch: ':')
                    let eq: usize = SynthCore.findByte(src, from: ne, hi: le, ch: '=')
                    let tS: usize = colon < eq ? SynthCore.skipHorizWs(src, pos0: colon +% 1, hi: le) : (eq < le ? SynthCore.skipHorizWs(src, pos0: eq +% 1, hi: le) : le)
                    let tE: usize = SynthCore.scanIdentEnd(src, pos0: tS, hi: le)
                    if tE > tS && src[tS] >= 'A' && src[tS] <= 'Z' { outSpan[0] = tS
                        outSpan[1] = tE
                        found = true }
                }
            }
            pos = le < limitPos ? (le +% 1) : limitPos
        }
        found
    }
    private static fun emitAnyCtorRewrite(_ src: Span<u8>, pLo: usize, pHi: usize, o: inout Span<u8>, sp: inout Span<usize>) -> usize {
        let cLo: usize = SynthCore.skipHorizWs(src, pos0: pHi +% 1, hi: src.count)
        if cLo < src.count && src[cLo] == '&' {
            let vLo: usize = SynthCore.skipHorizWs(src, pos0: cLo +% 1, hi: src.count)
            var tyS = Span<usize>(stack: 2)
            if ExistentialSynth.findLocalVarType(src, vLo: vLo, vHi: SynthCore.scanIdentEnd(src, pos0: vLo, hi: src.count), limitPos: pLo, &tyS) {
                ExistentialSynth.putBS(b"AlRefAny", src, pLo, pHi, &o, &sp)
                ExistentialSynth.putBS(b"(borrow", src, tyS[0], tyS[1], &o, &sp)
                ExistentialSynth.putB(b": ", &o, &sp)
                return cLo
            }
            ExistentialSynth.putBS(b"AlAny", src, pLo, pHi, &o, &sp)
            return pHi
        }
        let cHi: usize = SynthCore.scanIdentEnd(src, pos0: cLo, hi: src.count)
        let afterC: usize = SynthCore.skipHorizWs(src, pos0: cHi, hi: src.count)
        let isUpper: bool = cHi > cLo && src[cLo] >= 'A' && src[cLo] <= 'Z'
        if isUpper && afterC < src.count && src[afterC] == ',' {
            ExistentialSynth.putBS(b"AlRefAny", src, pLo, pHi, &o, &sp)
            ExistentialSynth.putBS(b"(borrow", src, cLo, cHi, &o, &sp)
            ExistentialSynth.putB(b": ", &o, &sp)
            return SynthCore.skipHorizWs(src, pos0: afterC +% 1, hi: src.count)
        }
        ExistentialSynth.putBS(b"AlAny", src, pLo, pHi, &o, &sp)
        if isUpper { ExistentialSynth.putBS(b".from", src, cLo, cHi, &o, &sp) }
        pHi
    }
    private static fun isInoutAnyAt(_ src: Span<u8>, i: usize) -> bool {
        SynthCore.matchAt(src, at: i, hi: src.count, b"inout any ") && (i == 0 || !SynthCore.isIdentByte(src[i -% 1])) && i +% 10 < src.count && src[i +% 10] >= 'A' && src[i +% 10] <= 'Z'
    }
    private static fun isRefUseAt(_ uni: Span<u8>, i: usize, nHi: usize) -> bool {
        (i >= 6 && SynthCore.matchAt(uni, at: i -% 6, hi: uni.count, b"inout ")) || (nHi +% 1 < uni.count && uni[nHi] == '(' && uni[SynthCore.skipHorizWs(uni, pos0: nHi +% 1, hi: uni.count)] == '&')
    }
    private static fun protoNeedsRef(_ uni: Span<u8>, pLo: usize, pHi: usize, isSealed: bool) -> bool {
        if isSealed { return false }
        var cs = Span<usize>(stack: 48)
        let cCnt: usize = ExistentialSynth.collectConformers(uni, pLo: pLo, pHi: pHi, &cs)
        for ci in 0..cCnt { if !ExistentialSynth.isSmallScalarConformer(uni, sOb: cs[32 +% ci]) { return true } }
        var i: usize = 0
        while i +% 5 < uni.count limit 262_144 {
            if ExistentialSynth.isAnyProtoAt(uni, at: i, off: 0, end: uni.count) {
                let nHi: usize = SynthCore.scanIdentEnd(uni, pos0: i +% 4, hi: uni.count)
                if ExistentialSynth.bytesEq(uni, aLo: i +% 4, aHi: nHi, uni, bLo: pLo, bHi: pHi) && ExistentialSynth.isRefUseAt(uni, i: i, nHi: nHi) { return true }
            }
            i +%= 1
        }
        false
    }
    private static fun isInRefList(_ src: Span<u8>, pLo: usize, pHi: usize, _ uni: Span<u8>, _ rSpan: Span<usize>, rCnt: usize) -> bool {
        for k in 0..rCnt { if ExistentialSynth.bytesEq(src, aLo: pLo, aHi: pHi, uni, bLo: rSpan[k], bHi: rSpan[16 +% k]) { return true } }
        false
    }
    private static fun skipQuotedLit(_ src: Span<u8>, i: usize, o: inout Span<u8>, sp: inout Span<usize>) -> usize {
        let qe: usize = SynthCore.findByte(src, from: i +% 1, hi: src.count, ch: '"')
        let nxt: usize = qe < src.count ? (qe +% 1) : src.count
        ExistentialSynth.putS(src, i, nxt, &o, &sp)
        nxt
    }
    private static fun stepRewriteAt(_ src: Span<u8>, _ uni: Span<u8>, _ rSpan: Span<usize>, rCnt: usize, i: usize, o: inout Span<u8>, sp: inout Span<usize>) -> usize {
        if i +% 1 < src.count && src[i] == '/' && src[i +% 1] == '/' { let le: usize = SynthCore.findByte(src, from: i, hi: src.count, ch: '\n')
            ExistentialSynth.putS(src, i, le, &o, &sp)
            return le }
        if src[i] == '"' { return ExistentialSynth.skipQuotedLit(src, i: i, &o, &sp) }
        if ExistentialSynth.isSealedProtoAt(src, at: i, off: 0, end: src.count) { return i +% 7 }
        if ExistentialSynth.isInoutAnyAt(src, i: i) { let pHi: usize = SynthCore.scanIdentEnd(src, pos0: i +% 10, hi: src.count)
            ExistentialSynth.putBS(b"inout AlRefAny", src, i +% 10, pHi, &o, &sp)
            return pHi }
        if ExistentialSynth.isAnyProtoAt(src, at: i, off: 0, end: src.count) { let pHi: usize = SynthCore.scanIdentEnd(src, pos0: i +% 4, hi: src.count)
            if pHi < src.count && src[pHi] == '(' { return ExistentialSynth.emitAnyCtorRewrite(src, pLo: i +% 4, pHi: pHi, &o, &sp) }
            ExistentialSynth.putBS(ExistentialSynth.isInRefList(src, pLo: i +% 4, pHi: pHi, uni, rSpan, rCnt: rCnt) ? b"AlRefAny" : b"AlAny", src, i +% 4, pHi, &o, &sp)
            return pHi }
        SynthCore.pushByte(src[i], &o, &sp)
        i +% 1
    }
    private static fun parseProtoHeader(_ src: Span<u8>, pos: usize, le: usize, outSpan: inout Span<usize>) -> bool {
        var q: usize = SynthCore.skipHorizWs(src, pos0: pos, hi: le)
        if SynthCore.matchAt(src, at: q, hi: le, b"pub ") { q = SynthCore.skipHorizWs(src, pos0: q +% 4, hi: le) }
        let isSealed: bool = SynthCore.matchAt(src, at: q, hi: le, b"sealed ")
        if isSealed { q = SynthCore.skipHorizWs(src, pos0: q +% 7, hi: le) }
        if !SynthCore.matchAt(src, at: q, hi: le, b"protocol ") { return false }
        let pLo: usize = SynthCore.skipHorizWs(src, pos0: q +% 9, hi: le)
        let pHi: usize = SynthCore.scanIdentEnd(src, pos0: pLo, hi: le)
        let ob: usize = SynthCore.findByte(src, from: pHi, hi: src.count, ch: '{')
        if pHi <= pLo || ob >= src.count { return false }
        outSpan[0] = pLo
        outSpan[1] = pHi
        outSpan[2] = ob
        outSpan[3] = isSealed ? 1 : 0
        true
    }
    private static fun srcMentionsAnyProto(_ src: Span<u8>, _ uni: Span<u8>, pLo: usize, pHi: usize) -> bool {
        var i: usize = 0
        while i +% 4 +% (pHi -% pLo) <= src.count limit 262_144 {
            if src[i] == 'a' && SynthCore.matchAt(src, at: i, hi: src.count, b"any ") && (i == 0 || !SynthCore.isIdentByte(src[i -% 1])) && ExistentialSynth.bytesEq(src, aLo: i +% 4, aHi: SynthCore.scanIdentEnd(src, pos0: i +% 4, hi: src.count), uni, bLo: pLo, bHi: pHi) { return true }
            i +%= 1
        }
        false
    }
    private static fun hasLocalProtoDecl(_ src: Span<u8>, _ uni: Span<u8>, pLo: usize, pHi: usize) -> bool {
        var pos: usize = 0
        var hdr = Span<usize>(stack: 4)
        while pos < src.count limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            if ExistentialSynth.parseProtoHeader(src, pos: pos, le: le, &hdr) && ExistentialSynth.bytesEq(src, aLo: hdr[0], aHi: hdr[1], uni, bLo: pLo, bHi: pHi) { return true }
            pos = le < src.count ? (le +% 1) : src.count
        }
        false
    }
    private static fun collectRefAnyProtos(_ uni: Span<u8>, rSpan: inout Span<usize>) -> usize {
        var cnt: usize = 0
        var hdr = Span<usize>(stack: 4)
        var pos: usize = 0
        while pos < uni.count && cnt < 16 limit 262_144 {
            let le: usize = SynthCore.findByte(uni, from: pos, hi: uni.count, ch: '\n')
            if ExistentialSynth.parseProtoHeader(uni, pos: pos, le: le, &hdr) && !ExistentialSynth.hasSeenIdent(uni, rSpan[0..16], rSpan[16..32], cnt: cnt, ns: hdr[0], ne: hdr[1]) && ExistentialSynth.protoNeedsRef(uni, pLo: hdr[0], pHi: hdr[1], isSealed: hdr[3] != 0) { rSpan[cnt] = hdr[0]
                rSpan[16 +% cnt] = hdr[1]
                cnt +%= 1 }
            pos = le < uni.count ? (le +% 1) : uni.count
        }
        cnt
    }
    /// Lowers `any Protocol`, `inout any P`, and `sealed protocol` in `src` using cross-module `universe` (`&any P` retired!).
    pub static fun expandSourceInUniverse(_ src: Span<u8>, universe: Span<u8>, out: inout Span<u8>) -> usize {
        if !ExistentialSynth.containsAnyProtocol(universe, off: 0, len: universe.count) { return 0 }
        var rSpan = Span<usize>(stack: 32)
        let refCnt: usize = ExistentialSynth.collectRefAnyProtos(universe, &rSpan)
        var pos = Span<usize>(stack: 1)
        var ri: usize = 0
        while ri < src.count limit 262_144 { ri = ExistentialSynth.stepRewriteAt(src, universe, rSpan, rCnt: refCnt, i: ri, &out, &pos) }
        var seen = Span<usize>(stack: 32)
        var hdr = Span<usize>(stack: 4)
        var seenCnt: usize = 0
        var scanPos: usize = 0
        while scanPos < universe.count limit 262_144 {
            let le: usize = SynthCore.findByte(universe, from: scanPos, hi: universe.count, ch: '\n')
            if ExistentialSynth.parseProtoHeader(universe, pos: scanPos, le: le, &hdr) && !ExistentialSynth.hasSeenIdent(universe, seen[0..16], seen[16..32], cnt: seenCnt, ns: hdr[0], ne: hdr[1]) && ExistentialSynth.hasLocalProtoDecl(src, universe, pLo: hdr[0], pHi: hdr[1]) && ExistentialSynth.srcMentionsAnyProto(universe, universe, pLo: hdr[0], pHi: hdr[1]) {
                if seenCnt < 16 { seen[seenCnt] = hdr[0]
                    seen[16 +% seenCnt] = hdr[1]
                    seenCnt +%= 1 }
                ExistentialSynth.synthesizeProtocolWitness(universe, pLo: hdr[0], pHi: hdr[1], pOb: hdr[2], isSealed: hdr[3] != 0, &out, &pos)
            }
            scanPos = le < universe.count ? (le +% 1) : universe.count
        }
        pos[0]
    }
    /// Single-file wrapper for `expandSourceInUniverse`.
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize { ExistentialSynth.expandSourceInUniverse(src, universe: src, &out) }
}
test "ExistentialSynth lowers 2-word any P, inout any P, >4-field structs & sealed protocol cleanly (skipping generic structs)" {
    let src: Span<u8> = b"proven mod m\npub protocol BigProto { fun sum() -> u64 spec { effects no_alloc, no_recursion } }\npub struct Six: BigProto { pub var a: u64\n pub var b: u64\n pub var c: u64\n pub var d: u64\n pub var e: u64\n pub var f: u64\n pub fun sum() -> u64 spec { effects no_alloc, no_recursion } { self.a +% self.f } }\npub struct Wrap<R: BigProto>: BigProto { pub var inner: R\n pub fun sum() -> u64 { self.inner.sum() } }\npub sealed protocol TagProto { fun code() -> u64 }\npub struct TagA: TagProto { pub let x: u64\n pub fun code() -> u64 { self.x } }\npub fun runRef(_ r: any BigProto) -> u64 { r.sum() }\npub fun runSealed(_ t: any TagProto) -> u64 { t.code() }\n"
    var out = Span<u8>(heap: 16_384)
    let n: usize = ExistentialSynth.expandSource(src, &out)
    var hasBorrowWrap = false
    for i in 0..(n > 10 ? (n -% 10) : 0) { if SynthCore.matchAt(out, at: i, hi: n, b"borrowWrap") { hasBorrowWrap = true } }
    expect(ExistentialSynth.containsAnyProtocol(src, off: 0, len: src.count) && n > src.count && !hasBorrowWrap)
}
