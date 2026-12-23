/// Pure KeyPath Literal (`\Type.field`, `\.field`) & `[keyPath:]` Lowering Pass (`proven mod`).
///
/// Desugars `\Type.field` into a zero-cost typed KeyPath struct `__AlKp_Type_field` with `.get(root)` and `.set(&root, val)`,
/// and lowers `obj[keyPath: kp]` / `obj[keyPath: kp] = val` / `obj[keyPath: \.field]` into direct field access.
proven mod compiler.emit.keypath_tls_synth

/// Stateless KeyPath literal and `[keyPath:]` desugarer.
pub struct KeyPathTlsSynth {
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
            KeyPathTlsSynth.pushByte(s[i], &out, &pos)
        }
    }

    private static fun pushSlice(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        for i in lo..hi {
            if i < src.count {
                KeyPathTlsSynth.pushByte(src[i], &out, &pos)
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
        for i < hi && KeyPathTlsSynth.isIdentByte(src[i]) limit 128 {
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

    private static fun isKeyPathAt(_ src: Span<u8>, at i: usize, hi: usize) -> bool {
        let b: u8 = src[i]
        if b == '\\' && i +% 2 < hi {
            if src[i +% 1] == '.' && KeyPathTlsSynth.isIdentStart(src[i +% 2]) {
                return true
            }
            if KeyPathTlsSynth.isIdentStart(src[i +% 1]) {
                let te: usize = KeyPathTlsSynth.scanIdentEnd(src, pos0: i +% 1, hi: hi)
                return te +% 1 < hi && src[te] == '.' && KeyPathTlsSynth.isIdentStart(src[te +% 1])
            }
        }
        b == '[' && KeyPathTlsSynth.matchAt(src, at: i, hi: hi, b"[keyPath:")
    }

    private static fun isQuoteToggle(_ src: Span<u8>, i: usize, off: usize) -> bool {
        src[i] == '"' && (i == off || src[i -% 1] != '\\')
    }

    private static fun isLineCommentAt(_ src: Span<u8>, i: usize, hi: usize) -> bool {
        src[i] == '/' && i +% 1 < hi && src[i +% 1] == '/'
    }

    private static fun isCharLitAt(_ src: Span<u8>, i: usize, hi: usize) -> bool {
        if src[i] != 39 {
            return false
        }
        (i +% 2 < hi && src[i +% 2] == 39) || (i +% 3 < hi && src[i +% 1] == '\\' && src[i +% 3] == 39)
    }

    private static fun charLitLen(_ src: Span<u8>, i: usize, hi: usize) -> usize {
        (i +% 3 < hi && src[i +% 1] == '\\' && src[i +% 3] == 39) ? 4 : 3
    }

    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` contains `[keyPath:` or `\Type.field`.
    pub static fun containsKeyPathOrTls(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 4 || off > src.count || len > src.count -% off {
            return false
        }
        let hi: usize = off +% len
        var inStr = false
        var i: usize = off
        for i < hi limit 262_144 {
            if KeyPathTlsSynth.isQuoteToggle(src, i: i, off: off) {
                inStr = !inStr
            } else if !inStr && KeyPathTlsSynth.isCharLitAt(src, i: i, hi: hi) {
                i +%= KeyPathTlsSynth.charLitLen(src, i: i, hi: hi)
                continue
            } else if !inStr && KeyPathTlsSynth.isLineCommentAt(src, i: i, hi: hi) {
                i = KeyPathTlsSynth.findByte(src, from: i, hi: hi, ch: '\n')
            } else if !inStr && KeyPathTlsSynth.isKeyPathAt(src, at: i, hi: hi) {
                return true
            }
            i +%= 1
        }
        false
    }

    private static fun isFieldDeclAt(_ src: Span<u8>, j: usize, fLo: usize, fLen: usize) -> bool {
        KeyPathTlsSynth.matchAt(src, at: j, hi: src.count, src[fLo..(fLo +% fLen)])
            && (j == 0 || !KeyPathTlsSynth.isIdentByte(src[j -% 1]))
            && j +% fLen < src.count && src[j +% fLen] == ':'
    }

    private static fun isTypeStop(_ b: u8) -> bool {
        b == '\n' || b == '=' || b == ',' || b == '}'
    }

    private static fun scanFieldInBody(_ src: Span<u8>, bodyStart: usize, fLo: usize, fLen: usize, outTy: inout Span<u32>) {
        var j: usize = bodyStart
        var depth: u32 = 1
        for j < src.count && depth > 0 limit 4096 {
            if src[j] == '{' {
                depth +%= 1
            } else if src[j] == '}' {
                depth -%= 1
            } else if depth == 1 && KeyPathTlsSynth.isFieldDeclAt(src, j: j, fLo: fLo, fLen: fLen) {
                let ts: usize = KeyPathTlsSynth.skipHorizWs(src, pos0: j +% fLen +% 1, hi: src.count)
                var te: usize = ts
                for te < src.count && !KeyPathTlsSynth.isTypeStop(src[te]) limit 64 {
                    te +%= 1
                }
                let teT: usize = KeyPathTlsSynth.trimEnd(src, lo: ts, hi0: te)
                outTy[0] = ts as u32
                outTy[1] = teT > ts ? ((teT -% ts) as u32) : 0
                return
            }
            j +%= 1
        }
    }

    private static fun findFieldTypeInStruct(_ src: Span<u8>, tyLo: usize, tyLen: usize, fLo: usize, fLen: usize, outTy: inout Span<u32>) {
        outTy[0] = 0
        outTy[1] = 0
        var i: usize = 0
        for i +% 7 < src.count limit 65_536 {
            if KeyPathTlsSynth.matchAt(src, at: i, hi: src.count, b"struct ") {
                let ns: usize = KeyPathTlsSynth.skipHorizWs(src, pos0: i +% 7, hi: src.count)
                let ne: usize = KeyPathTlsSynth.scanIdentEnd(src, pos0: ns, hi: src.count)
                if ne -% ns == tyLen && KeyPathTlsSynth.matchAt(src, at: ns, hi: src.count, src[tyLo..(tyLo +% tyLen)]) {
                    let ob: usize = KeyPathTlsSynth.findByte(src, from: ne, hi: src.count, ch: '{')
                    if ob +% 1 < src.count {
                        KeyPathTlsSynth.scanFieldInBody(src, bodyStart: ob +% 1, fLo: fLo, fLen: fLen, &outTy)
                    }
                    return
                }
            }
            i +%= 1
        }
    }

    private static fun registerKeyPath(_ src: Span<u8>, tyLo: usize, tyLen: usize, fLo: usize, fLen: usize, kpMeta: inout Span<u32>, kpCount: inout Span<usize>) {
        let n: usize = kpCount[0]
        for k in 0..n {
            let b: usize = k *% 4
            if (kpMeta[b +% 1] as usize) == tyLen && (kpMeta[b +% 3] as usize) == fLen
                && KeyPathTlsSynth.matchAt(src, at: kpMeta[b] as usize, hi: src.count, src[tyLo..(tyLo +% tyLen)])
                && KeyPathTlsSynth.matchAt(src, at: kpMeta[b +% 2] as usize, hi: src.count, src[fLo..(fLo +% fLen)]) {
                return
            }
        }
        if n < 32 {
            let b: usize = n *% 4
            kpMeta[b] = tyLo as u32
            kpMeta[b +% 1] = tyLen as u32
            kpMeta[b +% 2] = fLo as u32
            kpMeta[b +% 3] = fLen as u32
            kpCount[0] = n +% 1
        }
    }

    private static fun pushOptType(_ src: Span<u8>, _ fTy: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>) {
        if fTy[1] > 0 {
            KeyPathTlsSynth.pushSlice(src, lo: fTy[0] as usize, hi: (fTy[0] as usize) +% (fTy[1] as usize), &out, &pos)
        } else {
            KeyPathTlsSynth.pushBytes(b"i64", &out, &pos)
        }
    }

    private static fun emitKeyPathStructs(_ src: Span<u8>, _ kpMeta: Span<u32>, kpCount: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var fTy = Span<u32>(stack: 2)
        for k in 0..kpCount {
            let b: usize = k *% 4
            let tyLo = kpMeta[b] as usize
            let tyLen = kpMeta[b +% 1] as usize
            let fLo = kpMeta[b +% 2] as usize
            let fLen = kpMeta[b +% 3] as usize
            KeyPathTlsSynth.findFieldTypeInStruct(src, tyLo: tyLo, tyLen: tyLen, fLo: fLo, fLen: fLen, &fTy)
            KeyPathTlsSynth.pushBytes(b"\npub struct AlKp_", &out, &pos)
            KeyPathTlsSynth.pushSlice(src, lo: tyLo, hi: tyLo +% tyLen, &out, &pos)
            KeyPathTlsSynth.pushByte('_', &out, &pos)
            KeyPathTlsSynth.pushSlice(src, lo: fLo, hi: fLo +% fLen, &out, &pos)
            KeyPathTlsSynth.pushBytes(b" {\n    pub let __kpTag: u8\n    pub fun get(_ root: ", &out, &pos)
            KeyPathTlsSynth.pushSlice(src, lo: tyLo, hi: tyLo +% tyLen, &out, &pos)
            KeyPathTlsSynth.pushBytes(b") -> ", &out, &pos)
            KeyPathTlsSynth.pushOptType(src, fTy, &out, &pos)
            KeyPathTlsSynth.pushBytes(b" { root.", &out, &pos)
            KeyPathTlsSynth.pushSlice(src, lo: fLo, hi: fLo +% fLen, &out, &pos)
            KeyPathTlsSynth.pushBytes(b" }\n    pub fun set(_ root: inout ", &out, &pos)
            KeyPathTlsSynth.pushSlice(src, lo: tyLo, hi: tyLo +% tyLen, &out, &pos)
            KeyPathTlsSynth.pushBytes(b", _ value: ", &out, &pos)
            KeyPathTlsSynth.pushOptType(src, fTy, &out, &pos)
            KeyPathTlsSynth.pushBytes(b") { root.", &out, &pos)
            KeyPathTlsSynth.pushSlice(src, lo: fLo, hi: fLo +% fLen, &out, &pos)
            KeyPathTlsSynth.pushBytes(b" = value }\n}\n", &out, &pos)
        }
    }

    private static fun emitInlineKpSubscript(
        _ src: Span<u8>, idLo: usize, idHi: usize, ks: usize, ke: usize,
        isAssign: bool, afterB: usize, lineEnd: usize, rb: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        KeyPathTlsSynth.pushSlice(src, lo: idLo, hi: idHi, &out, &pos)
        KeyPathTlsSynth.pushByte('.', &out, &pos)
        KeyPathTlsSynth.pushSlice(src, lo: ks +% 2, hi: ke, &out, &pos)
        if isAssign {
            KeyPathTlsSynth.pushSlice(src, lo: afterB, hi: lineEnd, &out, &pos)
            return lineEnd
        }
        rb +% 1
    }

    private static fun emitNamedKpSubscript(
        _ src: Span<u8>, idLo: usize, idHi: usize, ks: usize, ke: usize,
        isAssign: bool, afterB: usize, lineEnd: usize, rb: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        KeyPathTlsSynth.pushSlice(src, lo: ks, hi: ke, &out, &pos)
        if isAssign {
            let rhsLo: usize = KeyPathTlsSynth.skipHorizWs(src, pos0: afterB +% 1, hi: lineEnd)
            let rhsHi: usize = KeyPathTlsSynth.trimEnd(src, lo: rhsLo, hi0: lineEnd)
            KeyPathTlsSynth.pushBytes(b".set(&", &out, &pos)
            KeyPathTlsSynth.pushSlice(src, lo: idLo, hi: idHi, &out, &pos)
            KeyPathTlsSynth.pushBytes(b", ", &out, &pos)
            KeyPathTlsSynth.pushSlice(src, lo: rhsLo, hi: rhsHi, &out, &pos)
            KeyPathTlsSynth.pushByte(')', &out, &pos)
            return lineEnd
        }
        KeyPathTlsSynth.pushBytes(b".get(", &out, &pos)
        KeyPathTlsSynth.pushSlice(src, lo: idLo, hi: idHi, &out, &pos)
        KeyPathTlsSynth.pushByte(')', &out, &pos)
        rb +% 1
    }

    private static fun tryRewriteKeyPathSubscript(_ src: Span<u8>, idLo: usize, idHi: usize, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        if !KeyPathTlsSynth.matchAt(src, at: idHi, hi: src.count, b"[keyPath:") {
            return 0
        }
        let ks: usize = KeyPathTlsSynth.skipHorizWs(src, pos0: idHi +% 9, hi: src.count)
        let rb: usize = KeyPathTlsSynth.findByte(src, from: ks, hi: src.count, ch: ']')
        if rb >= src.count {
            return 0
        }
        let ke: usize = KeyPathTlsSynth.trimEnd(src, lo: ks, hi0: rb)
        let afterB: usize = KeyPathTlsSynth.skipHorizWs(src, pos0: rb +% 1, hi: src.count)
        let lineEnd: usize = KeyPathTlsSynth.findByte(src, from: afterB, hi: src.count, ch: '\n')
        let isAssign: bool = afterB < lineEnd && src[afterB] == '=' && !(afterB +% 1 < lineEnd && src[afterB +% 1] == '=')
        if ks +% 2 <= ke && src[ks] == '\\' && src[ks +% 1] == '.' {
            return KeyPathTlsSynth.emitInlineKpSubscript(src, idLo: idLo, idHi: idHi, ks: ks, ke: ke, isAssign: isAssign, afterB: afterB, lineEnd: lineEnd, rb: rb, &out, &pos)
        }
        KeyPathTlsSynth.emitNamedKpSubscript(src, idLo: idLo, idHi: idHi, ks: ks, ke: ke, isAssign: isAssign, afterB: afterB, lineEnd: lineEnd, rb: rb, &out, &pos)
    }

    private static fun tryRewriteKeyPathLiteral(_ src: Span<u8>, at idx: usize, kpMeta: inout Span<u32>, kpCount: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        let ts: usize = idx +% 1
        let te: usize = KeyPathTlsSynth.scanIdentEnd(src, pos0: ts, hi: src.count)
        if te <= ts || te +% 1 >= src.count || src[te] != '.' {
            return 0
        }
        let fs: usize = te +% 1
        let fe: usize = KeyPathTlsSynth.scanIdentEnd(src, pos0: fs, hi: src.count)
        if fe <= fs {
            return 0
        }
        KeyPathTlsSynth.registerKeyPath(src, tyLo: ts, tyLen: te -% ts, fLo: fs, fLen: fe -% fs, &kpMeta, &kpCount)
        KeyPathTlsSynth.pushBytes(b"AlKp_", &out, &pos)
        KeyPathTlsSynth.pushSlice(src, lo: ts, hi: te, &out, &pos)
        KeyPathTlsSynth.pushByte('_', &out, &pos)
        KeyPathTlsSynth.pushSlice(src, lo: fs, hi: fe, &out, &pos)
        KeyPathTlsSynth.pushBytes(b"(__kpTag: 0)", &out, &pos)
        fe
    }

    private static fun expandStep(
        _ src: Span<u8>, i: usize, kpMeta: inout Span<u32>, kpCount: inout Span<usize>,
        out: inout Span<u8>, pos: inout Span<usize>, changed: inout Span<u32>
    ) -> usize {
        let b: u8 = src[i]
        if KeyPathTlsSynth.isCharLitAt(src, i: i, hi: src.count) {
            let cl: usize = KeyPathTlsSynth.charLitLen(src, i: i, hi: src.count)
            KeyPathTlsSynth.pushSlice(src, lo: i, hi: i +% cl, &out, &pos)
            return i +% cl
        }
        if b == '/' && i +% 1 < src.count && src[i +% 1] == '/' {
            let le: usize = KeyPathTlsSynth.findByte(src, from: i, hi: src.count, ch: '\n')
            KeyPathTlsSynth.pushSlice(src, lo: i, hi: le, &out, &pos)
            return le
        }
        if b == '\\' {
            let nextKp: usize = KeyPathTlsSynth.tryRewriteKeyPathLiteral(src, at: i, &kpMeta, &kpCount, &out, &pos)
            if nextKp > 0 {
                changed[0] = 1
                return nextKp
            }
        }
        if KeyPathTlsSynth.isIdentStart(b) {
            let ie: usize = KeyPathTlsSynth.scanIdentEnd(src, pos0: i, hi: src.count)
            let nextSub: usize = KeyPathTlsSynth.tryRewriteKeyPathSubscript(src, idLo: i, idHi: ie, &out, &pos)
            if nextSub > 0 {
                changed[0] = 1
                return nextSub
            }
            KeyPathTlsSynth.pushSlice(src, lo: i, hi: ie, &out, &pos)
            return ie
        }
        KeyPathTlsSynth.pushByte(b, &out, &pos)
        i +% 1
    }

    /// Expands all `\Type.field` and `[keyPath:]` forms in `src` into `out`.
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        if !KeyPathTlsSynth.containsKeyPathOrTls(src, off: 0, len: src.count) {
            return 0
        }
        var kpMeta = Span<u32>(stack: 128)
        var kpCount = Span<usize>(stack: 1)
        var pos = Span<usize>(stack: 1)
        var changed = Span<u32>(stack: 1)
        var inStr = false
        var i: usize = 0
        for i < src.count limit 262_144 {
            let b: u8 = src[i]
            if b == '"' && (i == 0 || src[i -% 1] != '\\') {
                inStr = !inStr
                KeyPathTlsSynth.pushByte(b, &out, &pos)
                i +%= 1
            } else if inStr {
                KeyPathTlsSynth.pushByte(b, &out, &pos)
                i +%= 1
            } else {
                i = KeyPathTlsSynth.expandStep(src, i: i, &kpMeta, &kpCount, &out, &pos, &changed)
            }
        }
        if kpCount[0] > 0 {
            KeyPathTlsSynth.emitKeyPathStructs(src, kpMeta, kpCount: kpCount[0], &out, &pos)
            changed[0] = 1
        }
        changed[0] != 0 ? pos[0] : 0
    }
}

test "KeyPathTlsSynth lowers \\Type.field KeyPaths and [keyPath:] cleanly" {
    let src: Span<u8> = b"mod m\npub struct Pt { pub var x: i64 }\npub fun f() -> i64 {\n    let kp = \\Pt.x\n    var p = Pt(x: 42)\n    p[keyPath: kp]\n}\n"
    var out = Span<u8>(stack: 4096)
    let n: usize = KeyPathTlsSynth.expandSource(src, &out)
    expect(n > 150)
}
