/// Pure `@threadLocal var` Source-Level Lowering Pass (`proven mod`).
///
/// Desugars top-level `@threadLocal var name: T = init` into per-thread lazy-initialized TLS slots
/// backed by `pthread_key_create`/`pthread_getspecific`/`pthread_setspecific` (`UnsafeRawBuffer.tlsGet/tlsSet`).
proven mod compiler.emit.tls_synth

/// Stateless `@threadLocal var` desugarer.
pub struct TlsSynth {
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
            TlsSynth.pushByte(s[i], &out, &pos)
        }
    }

    private static fun pushSlice(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        for i in lo..hi {
            if i < src.count {
                TlsSynth.pushByte(src[i], &out, &pos)
            }
        }
    }

    private static fun pushDigit(_ n: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if n >= 10 {
            TlsSynth.pushByte(('0' as u8) +% ((n / 10) as u8), &out, &pos)
        }
        TlsSynth.pushByte(('0' as u8) +% ((n % 10) as u8), &out, &pos)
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

    private static fun skipHorizWs(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        for i < hi && (src[i] == ' ' || src[i] == '\t') limit 256 {
            i +%= 1
        }
        i
    }

    private static fun trimEnd(_ src: Span<u8>, lo: usize, hi0: usize) -> usize {
        var hi: usize = hi0
        for hi > lo && (src[hi -% 1] == ' ' || src[hi -% 1] == '\t' || src[hi -% 1] == '\r') limit 256 {
            hi -%= 1
        }
        hi
    }

    private static fun scanIdentEnd(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        for i < hi && TlsSynth.isIdentByte(src[i]) limit 128 {
            i +%= 1
        }
        i
    }

    private static fun findByte(_ src: Span<u8>, from pos0: usize, hi: usize, ch: u8) -> usize {
        var i: usize = pos0
        for i < hi && src[i] != ch limit 4096 {
            i +%= 1
        }
        i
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

    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` contains a `@threadLocal` declaration line.
    pub static fun containsTlsDecl(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 16 || off > src.count || len > src.count -% off {
            return false
        }
        let hi: usize = off +% len
        let lim: usize = hi -% 12
        for i in off..lim {
            if src[i] == '@' && TlsSynth.isAtLineStart(src, idx: i, off: off)
                && TlsSynth.matchAt(src, at: i, hi: hi, b"@threadLocal ") {
                return true
            }
        }
        false
    }

    private static fun parseTlsDecl(_ src: Span<u8>, lineLo: usize, lineHi: usize, meta: inout Span<u32>, slot: usize) -> bool {
        let p0: usize = TlsSynth.skipHorizWs(src, pos0: lineLo, hi: lineHi)
        if !TlsSynth.matchAt(src, at: p0, hi: lineHi, b"@threadLocal ") {
            return false
        }
        let p1: usize = TlsSynth.skipHorizWs(src, pos0: p0 +% 13, hi: lineHi)
        if !TlsSynth.matchAt(src, at: p1, hi: lineHi, b"var ") {
            return false
        }
        let ns: usize = TlsSynth.skipHorizWs(src, pos0: p1 +% 4, hi: lineHi)
        let ne: usize = TlsSynth.scanIdentEnd(src, pos0: ns, hi: lineHi)
        let col: usize = TlsSynth.findByte(src, from: ne, hi: lineHi, ch: ':')
        let eq: usize = col < lineHi ? TlsSynth.findByte(src, from: col +% 1, hi: lineHi, ch: '=') : lineHi
        if ne <= ns || eq >= lineHi {
            return false
        }
        let ts: usize = TlsSynth.skipHorizWs(src, pos0: col +% 1, hi: eq)
        let te: usize = TlsSynth.trimEnd(src, lo: ts, hi0: eq)
        let is0: usize = TlsSynth.skipHorizWs(src, pos0: eq +% 1, hi: lineHi)
        let ie0: usize = TlsSynth.trimEnd(src, lo: is0, hi0: lineHi)
        let b: usize = slot *% 6
        meta[b] = ns as u32
        meta[b +% 1] = (ne -% ns) as u32
        meta[b +% 2] = ts as u32
        meta[b +% 3] = (te -% ts) as u32
        meta[b +% 4] = is0 as u32
        meta[b +% 5] = (ie0 -% is0) as u32
        true
    }

    private static fun emitTlsBodyPrefix(slot: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        TlsSynth.pushBytes(b" {\n        var base: u64 = unsafe { UnsafeRawBuffer.tlsGet() }\n        if base == 0 {\n            base = unsafe { UnsafeRawBuffer.alloc(1024) }\n            unsafe { UnsafeRawBuffer.tlsSet(base) }\n        }\n        let p: Str = unsafe { UnsafeRawBuffer.u64ToPointer(base) }\n        let mask: u64 = unsafe { UnsafeRawBuffer.load<u64>(p, at: 64) }\n        let bit: u64 = (1 as u64) << ", &out, &pos)
        TlsSynth.pushDigit(slot, &out, &pos)
        TlsSynth.pushByte('\n', &out, &pos)
    }

    private static fun emitTlsHelper(_ src: Span<u8>, _ meta: Span<u32>, slot: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let b: usize = slot *% 6
        let nLo = meta[b] as usize
        let nHi: usize = nLo +% (meta[b +% 1] as usize)
        let tLo = meta[b +% 2] as usize
        let tHi: usize = tLo +% (meta[b +% 3] as usize)
        let iLo = meta[b +% 4] as usize
        let iHi: usize = iLo +% (meta[b +% 5] as usize)
        let isBool: bool = (tHi -% tLo) == 4 && TlsSynth.matchAt(src, at: tLo, hi: tHi, b"bool")
        TlsSynth.pushBytes(b"pub struct AlTls_", &out, &pos)
        TlsSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
        TlsSynth.pushBytes(b" {\n    pub static fun get() -> ", &out, &pos)
        TlsSynth.pushSlice(src, lo: tLo, hi: tHi, &out, &pos)
        TlsSynth.emitTlsBodyPrefix(slot: slot, &out, &pos)
        TlsSynth.pushBytes(b"        if (mask & bit) == 0 {\n            let iv: ", &out, &pos)
        TlsSynth.pushSlice(src, lo: tLo, hi: tHi, &out, &pos)
        TlsSynth.pushBytes(b" = (", &out, &pos)
        TlsSynth.pushSlice(src, lo: iLo, hi: iHi, &out, &pos)
        TlsSynth.pushBytes(b")\n            unsafe { UnsafeRawBuffer.store<u64>(p, at: ", &out, &pos)
        TlsSynth.pushDigit(slot, &out, &pos)
        TlsSynth.pushBytes(isBool ? b", value: iv ? 1 : 0) }\n" : b", value: iv as u64) }\n", &out, &pos)
        TlsSynth.pushBytes(b"            unsafe { UnsafeRawBuffer.store<u64>(p, at: 64, value: mask | bit) }\n            return iv\n        }\n        let rawV: u64 = unsafe { UnsafeRawBuffer.load<u64>(p, at: ", &out, &pos)
        TlsSynth.pushDigit(slot, &out, &pos)
        TlsSynth.pushBytes(isBool ? b") }\n        rawV != 0\n    }\n" : b") }\n        rawV as ", &out, &pos)
        if !isBool {
            TlsSynth.pushSlice(src, lo: tLo, hi: tHi, &out, &pos)
            TlsSynth.pushBytes(b"\n    }\n", &out, &pos)
        }
        TlsSynth.pushBytes(b"    pub static fun set(_ v: ", &out, &pos)
        TlsSynth.pushSlice(src, lo: tLo, hi: tHi, &out, &pos)
        TlsSynth.pushByte(')', &out, &pos)
        TlsSynth.emitTlsBodyPrefix(slot: slot, &out, &pos)
        TlsSynth.pushBytes(b"        unsafe { UnsafeRawBuffer.store<u64>(p, at: ", &out, &pos)
        TlsSynth.pushDigit(slot, &out, &pos)
        TlsSynth.pushBytes(isBool ? b", value: v ? 1 : 0) }\n" : b", value: v as u64) }\n", &out, &pos)
        TlsSynth.pushBytes(b"        unsafe { UnsafeRawBuffer.store<u64>(p, at: 64, value: mask | bit) }\n    }\n}\n", &out, &pos)
    }

    private static fun matchTlsVar(_ src: Span<u8>, lo: usize, len: usize, nTls: usize, _ tlsMeta: Span<u32>) -> usize {
        for k in 0..nTls {
            let b: usize = k *% 6
            if (tlsMeta[b +% 1] as usize) == len && TlsSynth.matchAt(src, at: tlsMeta[b] as usize, hi: src.count, src[lo..(lo +% len)]) {
                return k
            }
        }
        999
    }

    private static fun emitTlsCompound(_ src: Span<u8>, idLo: usize, idHi: usize, afterWs: usize, lineEnd: usize, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        let isAddW: bool = TlsSynth.matchAt(src, at: afterWs, hi: lineEnd, b"+%=")
        let isSubW: bool = TlsSynth.matchAt(src, at: afterWs, hi: lineEnd, b"-%=")
        let isAdd: bool = TlsSynth.matchAt(src, at: afterWs, hi: lineEnd, b"+=")
        let isSub: bool = TlsSynth.matchAt(src, at: afterWs, hi: lineEnd, b"-=")
        if !isAddW && !isSubW && !isAdd && !isSub {
            return 0
        }
        let opLen: usize = (isAddW || isSubW) ? 3 : 2
        let rhsLo: usize = TlsSynth.skipHorizWs(src, pos0: afterWs +% opLen, hi: lineEnd)
        let rhsHi: usize = TlsSynth.trimEnd(src, lo: rhsLo, hi0: lineEnd)
        TlsSynth.pushBytes(b"AlTls_", &out, &pos)
        TlsSynth.pushSlice(src, lo: idLo, hi: idHi, &out, &pos)
        TlsSynth.pushBytes(b".set(AlTls_", &out, &pos)
        TlsSynth.pushSlice(src, lo: idLo, hi: idHi, &out, &pos)
        TlsSynth.pushBytes(isAddW ? b".get() +% (" : (isSubW ? b".get() -% (" : (isAdd ? b".get() + (" : b".get() - (")), &out, &pos)
        TlsSynth.pushSlice(src, lo: rhsLo, hi: rhsHi, &out, &pos)
        TlsSynth.pushBytes(b"))", &out, &pos)
        lineEnd
    }

    private static fun tryRewriteTlsIdent(_ src: Span<u8>, idLo: usize, idHi: usize, nTls: usize, _ tlsMeta: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        if TlsSynth.matchTlsVar(src, lo: idLo, len: idHi -% idLo, nTls: nTls, tlsMeta) >= nTls
            || (idLo > 0 && src[idLo -% 1] == '.') || (idHi < src.count && src[idHi] == ':') {
            return 0
        }
        let afterWs: usize = TlsSynth.skipHorizWs(src, pos0: idHi, hi: src.count)
        let lineEnd: usize = TlsSynth.findByte(src, from: afterWs, hi: src.count, ch: '\n')
        if afterWs < lineEnd && src[afterWs] == '=' && !(afterWs +% 1 < lineEnd && src[afterWs +% 1] == '=') {
            let rhsLo: usize = TlsSynth.skipHorizWs(src, pos0: afterWs +% 1, hi: lineEnd)
            let rhsHi: usize = TlsSynth.trimEnd(src, lo: rhsLo, hi0: lineEnd)
            TlsSynth.pushBytes(b"AlTls_", &out, &pos)
            TlsSynth.pushSlice(src, lo: idLo, hi: idHi, &out, &pos)
            TlsSynth.pushBytes(b".set(", &out, &pos)
            TlsSynth.pushSlice(src, lo: rhsLo, hi: rhsHi, &out, &pos)
            TlsSynth.pushByte(')', &out, &pos)
            return lineEnd
        }
        let cmpEnd: usize = TlsSynth.emitTlsCompound(src, idLo: idLo, idHi: idHi, afterWs: afterWs, lineEnd: lineEnd, &out, &pos)
        if cmpEnd > 0 {
            return cmpEnd
        }
        TlsSynth.pushBytes(b"AlTls_", &out, &pos)
        TlsSynth.pushSlice(src, lo: idLo, hi: idHi, &out, &pos)
        TlsSynth.pushBytes(b".get()", &out, &pos)
        idHi
    }

    private static fun collectTlsDecls(_ src: Span<u8>, tlsMeta: inout Span<u32>) -> usize {
        var nTls: usize = 0
        var i: usize = 0
        for i < src.count && nTls < 32 limit 65_536 {
            let le: usize = TlsSynth.findByte(src, from: i, hi: src.count, ch: '\n')
            if TlsSynth.parseTlsDecl(src, lineLo: i, lineHi: le, &tlsMeta, slot: nTls) {
                nTls +%= 1
            }
            i = le < src.count ? (le +% 1) : src.count
        }
        nTls
    }

    private static fun expandStep(_ src: Span<u8>, i: usize, nTls: usize, _ tlsMeta: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>, st: inout Span<usize>) -> usize {
        let b: u8 = src[i]
        if b == '/' && i +% 1 < src.count && src[i +% 1] == '/' {
            let le: usize = TlsSynth.findByte(src, from: i, hi: src.count, ch: '\n')
            TlsSynth.pushSlice(src, lo: i, hi: le, &out, &pos)
            return le
        }
        if b == '@' && TlsSynth.isAtLineStart(src, idx: i, off: 0) && TlsSynth.matchAt(src, at: i, hi: src.count, b"@threadLocal ") {
            let le: usize = TlsSynth.findByte(src, from: i, hi: src.count, ch: '\n')
            if st[0] < nTls {
                TlsSynth.emitTlsHelper(src, tlsMeta, slot: st[0], &out, &pos)
                st[0] +%= 1
            }
            return le < src.count ? (le +% 1) : src.count
        }
        if TlsSynth.isIdentStart(b) {
            let ie: usize = TlsSynth.scanIdentEnd(src, pos0: i, hi: src.count)
            let nextTls: usize = TlsSynth.tryRewriteTlsIdent(src, idLo: i, idHi: ie, nTls: nTls, tlsMeta, &out, &pos)
            if nextTls > 0 {
                return nextTls
            }
            TlsSynth.pushSlice(src, lo: i, hi: ie, &out, &pos)
            return ie
        }
        TlsSynth.pushByte(b, &out, &pos)
        i +% 1
    }

    /// Expands all `@threadLocal var` declarations and accesses in `src` into `out`.
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        if !TlsSynth.containsTlsDecl(src, off: 0, len: src.count) {
            return 0
        }
        var tlsMeta = Span<u32>(stack: 192)
        let nTls: usize = TlsSynth.collectTlsDecls(src, &tlsMeta)
        if nTls == 0 {
            return 0
        }
        var pos = Span<usize>(stack: 1)
        var st = Span<usize>(stack: 2)
        var inStr = false
        var i: usize = 0
        for i < src.count limit 262_144 {
            let b: u8 = src[i]
            if b == '"' && (i == 0 || src[i -% 1] != '\\') {
                inStr = !inStr
                TlsSynth.pushByte(b, &out, &pos)
                i +%= 1
            } else if inStr {
                TlsSynth.pushByte(b, &out, &pos)
                i +%= 1
            } else {
                i = TlsSynth.expandStep(src, i: i, nTls: nTls, tlsMeta, &out, &pos, &st)
            }
        }
        pos[0]
    }
}

test "TlsSynth lowers @threadLocal var declarations and compound mutations" {
    let src: Span<u8> = b"mod m\n@threadLocal var counter: i64 = 7\npub fun f() -> i64 {\n    counter +%= 1\n    counter\n}\n"
    var out = Span<u8>(stack: 8192)
    let n: usize = TlsSynth.expandSource(src, &out)
    expect(n > 300)
}
