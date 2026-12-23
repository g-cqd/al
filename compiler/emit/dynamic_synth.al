/// Pure `@dynamicMemberLookup` & `@dynamicCallable` Lowering Pass (`proven mod`).
///
/// Lowers:
/// - `@dynamicMemberLookup` structs: `v.foo` -> `v.dynamicMember("foo")` for any member `foo` not declared on `v`'s struct.
/// - `@dynamicCallable` structs: `v(a, b)` -> `v.dynamicallyCall(withArguments: [a, b])` (or `v.dynamicallyCall(a, b)`).
/// Zero overhead when neither attribute is present.
proven mod compiler.emit.dynamic_synth

/// Stateless `@dynamicMemberLookup` and `@dynamicCallable` desugarer.
pub struct DynamicSynth {
    private static fun isIdentByte(_ b: u8) -> bool {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
    }

    private static fun isIdentStart(_ b: u8) -> bool {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || b == '_'
    }

    private static fun pushByte(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) {
        if pos[0] < out.count {
            out[pos[0]] = b
            pos[0] +%= 1
        }
    }

    private static fun pushBytes(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        for i in 0..s.count {
            DynamicSynth.pushByte(s[i], &out, &pos)
        }
    }

    private static fun pushSlice(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        for i in lo..hi {
            if i < src.count {
                DynamicSynth.pushByte(src[i], &out, &pos)
            }
        }
    }

    private static fun matchAt(_ src: Span<u8>, at idx: usize, hi: usize, _ pat: Span<u8>) -> bool {
        if idx +% pat.count > hi {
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
        for k > off limit 64 {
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

    private static fun skipWs(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        for i < hi && (src[i] == ' ' || src[i] == '\t') limit 256 {
            i +%= 1
        }
        i
    }

    private static fun scanIdentEnd(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        for i < hi && DynamicSynth.isIdentByte(src[i]) limit 128 {
            i +%= 1
        }
        i
    }

    private static fun findLineEnd(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        for i < hi && src[i] != '\n' limit 4096 {
            i +%= 1
        }
        i
    }

    private static fun findMatchingDelim(_ src: Span<u8>, openIdx: usize, hi: usize, openCh: u8, closeCh: u8) -> usize {
        var depth: u32 = 1
        var i: usize = openIdx +% 1
        var inStr = false
        for i < hi && depth > 0 limit 65_536 {
            let b: u8 = src[i]
            if b == '"' && (i == 0 || src[i -% 1] != '\\') {
                inStr = !inStr
            } else if !inStr && b == openCh {
                depth +%= 1
            } else if !inStr && b == closeCh {
                depth -%= 1
            }
            i +%= 1
        }
        depth == 0 ? (i -% 1) : hi
    }

    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` contains `@dynamicMemberLookup` or `@dynamicCallable`.
    pub static fun containsDynamicAttr(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 16 || off > src.count || len > src.count -% off {
            return false
        }
        let hi: usize = off +% len
        let lim: usize = hi -% 15
        for i in off..lim {
            if src[i] == '@' && DynamicSynth.isAtLineStart(src, idx: i, off: off) {
                if DynamicSynth.matchAt(src, at: i, hi: hi, b"@dynamicMemberLookup")
                    || DynamicSynth.matchAt(src, at: i, hi: hi, b"@dynamicCallable") {
                    return true
                }
            }
        }
        false
    }

    private static fun hasSubstrInRange(_ src: Span<u8>, lo: usize, hi: usize, _ pat: Span<u8>) -> bool {
        if pat.count == 0 || hi < lo || hi -% lo < pat.count {
            return false
        }
        let lim: usize = hi -% pat.count +% 1
        for i in lo..lim {
            if DynamicSynth.matchAt(src, at: i, hi: hi, pat) {
                return true
            }
        }
        false
    }

    private static fun findOrAddStruct(
        _ src: Span<u8>, nLo: usize, nLen: usize, bLo: usize, bHi: usize, kindBit: u32,
        sMeta: inout Span<u32>, sCount: inout Span<usize>
    ) {
        let n: usize = sCount[0]
        for k in 0..n {
            let b: usize = k *% 6
            if (sMeta[b +% 1] as usize) == nLen && DynamicSynth.matchAt(src, at: sMeta[b] as usize, hi: src.count, src[nLo..(nLo +% nLen)]) {
                sMeta[b +% 4] = sMeta[b +% 4] | kindBit
                return
            }
        }
        if n < 16 {
            let b: usize = n *% 6
            sMeta[b] = nLo as u32
            sMeta[b +% 1] = nLen as u32
            sMeta[b +% 2] = bLo as u32
            sMeta[b +% 3] = bHi as u32
            sMeta[b +% 4] = kindBit
            sMeta[b +% 5] = DynamicSynth.hasSubstrInRange(src, lo: bLo, hi: bHi, b"withArguments") ? 1 : 0
            sCount[0] = n +% 1
        }
    }

    private static fun parseDynamicStructAt(
        _ src: Span<u8>, start: usize, kindBit: u32, sMeta: inout Span<u32>, sCount: inout Span<usize>
    ) {
        var j: usize = start
        for j +% 7 < src.count limit 128 {
            if DynamicSynth.matchAt(src, at: j, hi: src.count, b"struct ") {
                let ns: usize = DynamicSynth.skipWs(src, pos0: j +% 7, hi: src.count)
                let ne: usize = DynamicSynth.scanIdentEnd(src, pos0: ns, hi: src.count)
                var ob: usize = ne
                for ob < src.count && src[ob] != '{' limit 128 {
                    ob +%= 1
                }
                let cb: usize = ob < src.count ? DynamicSynth.findMatchingDelim(src, openIdx: ob, hi: src.count, openCh: '{', closeCh: '}') : ob
                if ne > ns {
                    DynamicSynth.findOrAddStruct(src, nLo: ns, nLen: ne -% ns, bLo: ob, bHi: cb, kindBit: kindBit, &sMeta, &sCount)
                }
                return
            }
            j +%= 1
        }
    }

    private static fun collectDynamicStructs(_ src: Span<u8>, sMeta: inout Span<u32>) -> usize {
        var sCount = Span<usize>(stack: 1)
        var i: usize = 0
        for i < src.count limit 65_536 {
            if src[i] == '@' && DynamicSynth.isAtLineStart(src, idx: i, off: 0) {
                let isMem: bool = DynamicSynth.matchAt(src, at: i, hi: src.count, b"@dynamicMemberLookup")
                let isCall: bool = DynamicSynth.matchAt(src, at: i, hi: src.count, b"@dynamicCallable")
                if isMem || isCall {
                    let step: usize = isMem ? 20 : 16
                    DynamicSynth.parseDynamicStructAt(src, start: i +% step, kindBit: isMem ? 1 : 2, &sMeta, &sCount)
                    i +%= step
                    continue
                }
            }
            i +%= 1
        }
        sCount[0]
    }

    private static fun matchStructIdx(_ src: Span<u8>, lo: usize, len: usize, nS: usize, _ sMeta: Span<u32>) -> usize {
        for k in 0..nS {
            let b: usize = k *% 6
            if (sMeta[b +% 1] as usize) == len && DynamicSynth.matchAt(src, at: sMeta[b] as usize, hi: src.count, src[lo..(lo +% len)]) {
                return k
            }
        }
        999
    }

    private static fun addVarBinding(_ src: Span<u8>, vLo: usize, vLen: usize, sIdx: usize, vMeta: inout Span<u32>, vCount: inout Span<usize>) {
        if vLen == 0 || vCount[0] >= 64 {
            return
        }
        let n: usize = vCount[0]
        for k in 0..n {
            let b: usize = k *% 3
            if (vMeta[b +% 1] as usize) == vLen && DynamicSynth.matchAt(src, at: vMeta[b] as usize, hi: src.count, src[vLo..(vLo +% vLen)]) {
                vMeta[b +% 2] = sIdx as u32
                return
            }
        }
        let b: usize = n *% 3
        vMeta[b] = vLo as u32
        vMeta[b +% 1] = vLen as u32
        vMeta[b +% 2] = sIdx as u32
        vCount[0] = n +% 1
    }

    private static fun tryRecordBinding(_ src: Span<u8>, at pos: usize, nS: usize, _ sMeta: Span<u32>, vMeta: inout Span<u32>, vCount: inout Span<usize>) -> usize {
        let vs: usize = DynamicSynth.skipWs(src, pos0: pos, hi: src.count)
        let ve: usize = DynamicSynth.scanIdentEnd(src, pos0: vs, hi: src.count)
        let afterV: usize = DynamicSynth.skipWs(src, pos0: ve, hi: src.count)
        if afterV < src.count && (src[afterV] == ':' || src[afterV] == '=') {
            let ts: usize = DynamicSynth.skipWs(src, pos0: afterV +% 1, hi: src.count)
            let te: usize = DynamicSynth.scanIdentEnd(src, pos0: ts, hi: src.count)
            let si: usize = DynamicSynth.matchStructIdx(src, lo: ts, len: te -% ts, nS: nS, sMeta)
            if si < nS {
                DynamicSynth.addVarBinding(src, vLo: vs, vLen: ve -% vs, sIdx: si, &vMeta, &vCount)
            }
        }
        ve
    }

    private static fun collectVarBindings(_ src: Span<u8>, nS: usize, _ sMeta: Span<u32>, vMeta: inout Span<u32>) -> usize {
        var vCount = Span<usize>(stack: 1)
        var i: usize = 0
        for i < src.count limit 65_536 {
            if (DynamicSynth.matchAt(src, at: i, hi: src.count, b"let ") || DynamicSynth.matchAt(src, at: i, hi: src.count, b"var "))
                && (i == 0 || !DynamicSynth.isIdentByte(src[i -% 1])) {
                i = DynamicSynth.tryRecordBinding(src, at: i +% 4, nS: nS, sMeta, &vMeta, &vCount)
                continue
            }
            i +%= 1
        }
        vCount[0]
    }

    private static fun isDeclaredMember(_ src: Span<u8>, bLo: usize, bHi: usize, mLo: usize, mLen: usize) -> bool {
        var i: usize = bLo
        for i +% mLen < bHi limit 4096 {
            if DynamicSynth.matchAt(src, at: i, hi: bHi, src[mLo..(mLo +% mLen)])
                && (i == bLo || !DynamicSynth.isIdentByte(src[i -% 1])) {
                let endM: usize = i +% mLen
                if endM < bHi && (src[endM] == ':' || src[endM] == '(') {
                    return true
                }
            }
            i +%= 1
        }
        false
    }

    private static fun lookupVarStruct(_ src: Span<u8>, lo: usize, len: usize, nV: usize, _ vMeta: Span<u32>) -> usize {
        for k in 0..nV {
            let b: usize = k *% 3
            if (vMeta[b +% 1] as usize) == len && DynamicSynth.matchAt(src, at: vMeta[b] as usize, hi: src.count, src[lo..(lo +% len)]) {
                return vMeta[b +% 2] as usize
            }
        }
        999
    }

    private static fun tryRewriteDynamicMember(
        _ src: Span<u8>, idLo: usize, idHi: usize, sb: usize, _ sMeta: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        if (sMeta[sb +% 4] & 1) == 0 || idHi >= src.count || src[idHi] != '.' {
            return 0
        }
        let ms: usize = idHi +% 1
        let me: usize = DynamicSynth.scanIdentEnd(src, pos0: ms, hi: src.count)
        if me <= ms || (me < src.count && src[me] == '(') {
            return 0
        }
        if DynamicSynth.isDeclaredMember(src, bLo: sMeta[sb +% 2] as usize, bHi: sMeta[sb +% 3] as usize, mLo: ms, mLen: me -% ms) {
            return 0
        }
        DynamicSynth.pushSlice(src, lo: idLo, hi: idHi, &out, &pos)
        DynamicSynth.pushBytes(b".dynamicMember(\"", &out, &pos)
        DynamicSynth.pushSlice(src, lo: ms, hi: me, &out, &pos)
        DynamicSynth.pushBytes(b"\")", &out, &pos)
        me
    }

    private static fun tryRewriteDynamicCall(
        _ src: Span<u8>, idLo: usize, idHi: usize, sb: usize, _ sMeta: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        if (sMeta[sb +% 4] & 2) == 0 || idHi >= src.count || src[idHi] != '(' {
            return 0
        }
        let cp: usize = DynamicSynth.findMatchingDelim(src, openIdx: idHi, hi: src.count, openCh: '(', closeCh: ')')
        if cp >= src.count {
            return 0
        }
        DynamicSynth.pushSlice(src, lo: idLo, hi: idHi, &out, &pos)
        DynamicSynth.pushBytes(sMeta[sb +% 5] != 0 ? b".dynamicallyCall(withArguments: [" : b".dynamicallyCall(", &out, &pos)
        DynamicSynth.pushSlice(src, lo: idHi +% 1, hi: cp, &out, &pos)
        DynamicSynth.pushBytes(sMeta[sb +% 5] != 0 ? b"])" : b")", &out, &pos)
        cp +% 1
    }

    private static fun tryRewriteDynamicUse(
        _ src: Span<u8>, idLo: usize, idHi: usize, si: usize, _ sMeta: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        let sb: usize = si *% 6
        let mEnd: usize = DynamicSynth.tryRewriteDynamicMember(src, idLo: idLo, idHi: idHi, sb: sb, sMeta, &out, &pos)
        mEnd > 0 ? mEnd : DynamicSynth.tryRewriteDynamicCall(src, idLo: idLo, idHi: idHi, sb: sb, sMeta, &out, &pos)
    }

    private static fun expandStep(
        _ src: Span<u8>, i: usize, nS: usize, _ sMeta: Span<u32>, nV: usize, _ vMeta: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>, changed: inout Span<u32>
    ) -> usize {
        if src[i] == '/' && i +% 1 < src.count && src[i +% 1] == '/' {
            let le: usize = DynamicSynth.findLineEnd(src, pos0: i, hi: src.count)
            DynamicSynth.pushSlice(src, lo: i, hi: le, &out, &pos)
            return le
        }
        if DynamicSynth.isIdentStart(src[i]) && (i == 0 || src[i -% 1] != '.') {
            let ie: usize = DynamicSynth.scanIdentEnd(src, pos0: i, hi: src.count)
            let si: usize = DynamicSynth.lookupVarStruct(src, lo: i, len: ie -% i, nV: nV, vMeta)
            if si < nS {
                let nextI: usize = DynamicSynth.tryRewriteDynamicUse(src, idLo: i, idHi: ie, si: si, sMeta, &out, &pos)
                if nextI > 0 {
                    changed[0] = 1
                    return nextI
                }
            }
            DynamicSynth.pushSlice(src, lo: i, hi: ie, &out, &pos)
            return ie
        }
        DynamicSynth.pushByte(src[i], &out, &pos)
        i +% 1
    }

    /// Expands `@dynamicMemberLookup` and `@dynamicCallable` usages in `src` into `out`.
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        if !DynamicSynth.containsDynamicAttr(src, off: 0, len: src.count) {
            return 0
        }
        var sMeta = Span<u32>(stack: 96)
        let nS: usize = DynamicSynth.collectDynamicStructs(src, &sMeta)
        var vMeta = Span<u32>(stack: 192)
        let nV: usize = nS > 0 ? DynamicSynth.collectVarBindings(src, nS: nS, sMeta, &vMeta) : 0
        if nV == 0 {
            return 0
        }
        var pos = Span<usize>(stack: 1)
        var changed = Span<u32>(stack: 1)
        var inStr = false
        var i: usize = 0
        for i < src.count limit 262_144 {
            let b: u8 = src[i]
            if b == '"' && (i == 0 || src[i -% 1] != '\\') {
                inStr = !inStr
                DynamicSynth.pushByte(b, &out, &pos)
                i +%= 1
            } else if inStr {
                DynamicSynth.pushByte(b, &out, &pos)
                i +%= 1
            } else {
                i = DynamicSynth.expandStep(src, i: i, nS: nS, sMeta, nV: nV, vMeta, &out, &pos, &changed)
            }
        }
        changed[0] != 0 ? pos[0] : 0
    }
}

test "DynamicSynth lowers @dynamicMemberLookup and @dynamicCallable cleanly" {
    let src: Span<u8> = b"mod m\n@dynamicMemberLookup\n@dynamicCallable\npub struct Dyn {\n    pub let base: i64\n    pub fun dynamicMember(_ k: Str) -> i64 { self.base }\n    pub fun dynamicallyCall(withArguments args: Span<i64>) -> i64 { args.count as i64 }\n}\npub fun f() -> i64 {\n    let d = Dyn(base: 10)\n    d.hello +% d(1, 2)\n}\n"
    var out = Span<u8>(stack: 4096)
    let n: usize = DynamicSynth.expandSource(src, &out)
    expect(n > 150)
}
