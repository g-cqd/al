/// Shared Pure String/Comment-Aware Synthesizer Core & Fail-Closed `@attribute` Registry (`proven mod`).
///
/// Provides common scanning/emission primitives for compiler synthesis passes and enforces `al`'s
/// canonical `lowerCamelCase` attribute grammar:
/// - Compiler attributes: `@derive`, `@field`, `@ignored`, `@threadLocal`, `@export`,
///   `@propertyWrapper`, `@resultBuilder`, `@dynamicMemberLookup`, `@dynamicCallable`,
///   `@budget`, `@inline`, `@unroll`, `@trustedBoundary`, `@unchecked`, `@repr`,
///   `@target`, `@packed`, `@bits`
/// - `@derive(...)` traits: `Codable`, `Observable` ONLY (layout/wire-format/AST macros).
///   Structural value/enum traits (`Equatable`, `Hashable`, `CaseIterable`, `RawRepresentable`, `OptionSet`,
///   `Identifiable`, `Sendable`) are pure protocols — NEVER `@derive(...)` macros!
/// - Plus any in-module `@propertyWrapper` or `@resultBuilder` struct name.
proven mod compiler.emit.synth_core

/// Stateless synthesizer utilities and fail-closed attribute validator.
pub struct SynthCore {
    @inline(always)
    pub static fun isIdentByte(_ b: u8) -> bool {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
    }

    @inline(always)
    pub static fun isIdentStart(_ b: u8) -> bool {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || b == '_'
    }

    @inline(always)
    pub static fun isDigit(_ b: u8) -> bool {
        b >= '0' && b <= '9'
    }

    @inline(always)
    pub static fun isWs(_ b: u8) -> bool {
        b == ' ' || b == '\t' || b == '\n' || b == '\r'
    }

    pub static fun skipWs(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        while i < hi && SynthCore.isWs(src[i]) limit 16_384 {
            i +%= 1
        }
        i
    }

    pub static fun skipHorizWs(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        while i < hi && (src[i] == ' ' || src[i] == '\t') limit 2048 {
            i +%= 1
        }
        i
    }

    pub static fun trimEnd(_ src: Span<u8>, lo: usize, hi0: usize) -> usize {
        var hi: usize = hi0
        while hi > lo && (src[hi -% 1] == ' ' || src[hi -% 1] == '\t' || src[hi -% 1] == '\r') limit 2048 {
            hi -%= 1
        }
        hi
    }

    /// Trims trailing whitespace including `\n` across `[lo, hi0)`.
    pub static fun trimEndAllWs(_ src: Span<u8>, lo: usize, hi0: usize) -> usize {
        var hi: usize = hi0
        while hi > lo && SynthCore.isWs(src[hi -% 1]) limit 4096 {
            hi -%= 1
        }
        hi
    }

    pub static fun scanIdentEnd(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        while i < hi && SynthCore.isIdentByte(src[i]) limit 1024 {
            i +%= 1
        }
        i
    }

    pub static fun findByte(_ src: Span<u8>, from pos0: usize, hi: usize, ch: u8) -> usize {
        var i: usize = pos0
        while i < hi && src[i] != ch limit 131_072 {
            i +%= 1
        }
        i
    }

    pub static fun matchAt(_ src: Span<u8>, at idx: usize, hi: usize, _ pat: Span<u8>) -> bool {
        if idx +% pat.count > hi || idx +% pat.count > src.count {
            return false
        }
        for j in 0..pat.count {
            if src[idx +% j] != pat[j] {
                return false
            }
        }
        true
    }

    pub static fun eqWord(_ src: Span<u8>, lo: usize, hi: usize, _ pat: Span<u8>) -> bool {
        hi -% lo == pat.count && SynthCore.matchAt(src, at: lo, hi: hi, pat)
    }

    pub static fun sliceEq(_ src: Span<u8>, aLo: usize, aHi: usize, bLo: usize, bHi: usize) -> bool {
        if aHi -% aLo != bHi -% bLo {
            return false
        }
        for i in 0..(aHi -% aLo) {
            if src[aLo +% i] != src[bLo +% i] {
                return false
            }
        }
        true
    }

    pub static fun isAtLineStart(_ src: Span<u8>, idx: usize, off: usize) -> bool {
        var k: usize = idx
        while k > off limit 512 {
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

    @inline(always)
    pub static fun pushByte(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) {
        if pos[0] < out.count {
            out[pos[0]] = b
            pos[0] +%= 1
        }
    }

    /// Bulk-copies `s` into `out[pos[0]..)` with a single hoisted capacity calculation.
    pub static fun pushBytes(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        let p: usize = pos[0]
        if p >= out.count {
            return
        }
        let avail: usize = out.count -% p
        let take: usize = s.count <= avail ? s.count : avail
        for i in 0..take {
            out[p +% i] = s[i]
        }
        pos[0] = p +% take
    }

    /// Copies NUL-terminated C string `s` into `out[pos[0]..)` (bounded at 2048 bytes).
    pub static fun pushStr(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = 0
        while pos[0] < out.count limit 2048 {
            let b: u8 = (s as *u8)[i]
            if b == 0 {
                break
            }
            out[pos[0]] = b
            pos[0] +%= 1
            i +%= 1
        }
    }

    /// Bulk-copies `src[lo..min(hi, src.count))` into `out[pos[0]..)` with a single hoisted capacity check.
    pub static fun pushSlice(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let p: usize = pos[0]
        if p >= out.count || lo >= hi || lo >= src.count {
            return
        }
        let end: usize = hi <= src.count ? hi : src.count
        let req: usize = end -% lo
        let avail: usize = out.count -% p
        let take: usize = req <= avail ? req : avail
        for i in 0..take {
            out[p +% i] = src[lo +% i]
        }
        pos[0] = p +% take
    }

    pub static fun pushUsize(_ n0: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var digits = Span<u8>(stack: 24)
        var dn: usize = 0
        var nc: usize = n0
        if nc == 0 {
            SynthCore.pushByte('0', &out, &pos)
            return
        }
        while nc > 0 && dn < 24 limit 24 {
            digits[dn] = ('0' as u8) +% ((nc % 10) as u8)
            nc = nc / 10
            dn +%= 1
        }
        for k in 0..dn {
            SynthCore.pushByte(digits[dn -% 1 -% k], &out, &pos)
        }
    }

    pub static fun findMatchingDelim(_ src: Span<u8>, openIdx: usize, hi: usize, openCh: u8, closeCh: u8) -> usize {
        var d: u32 = 0
        var i: usize = openIdx
        while i < hi limit 131_072 {
            if src[i] == openCh {
                d +%= 1
            } else if src[i] == closeCh {
                d -%= 1
                if d == 0 {
                    return i
                }
            }
            i +%= 1
        }
        hi
    }

    private static fun isBuiltinAttrLo(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        SynthCore.eqWord(src, lo: lo, hi: hi, b"derive")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"field")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"ignored")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"threadLocal")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"export")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"inline")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"repr")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"target")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"packed")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"seamState")
    }

    private static fun isBuiltinAttrHi(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        SynthCore.eqWord(src, lo: lo, hi: hi, b"propertyWrapper")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"resultBuilder")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"dynamicMemberLookup")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"dynamicCallable")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"budget")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"unroll")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"trustedBoundary")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"unchecked")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"bits")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"migrate")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"discardableResult")
    }

    /// Returns `true` iff `src[lo..hi]` names one of the 21 canonical `lowerCamelCase` compiler attributes.
    pub static fun isKnownBuiltinAttr(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        SynthCore.isBuiltinAttrLo(src, lo: lo, hi: hi) || SynthCore.isBuiltinAttrHi(src, lo: lo, hi: hi)
    }

    /// Returns `true` iff `src[lo..hi]` names one of the 2 macro `@derive(...)` traits (`Codable`, `Observable`).
    /// Structural value/enum traits (`Equatable`, `Hashable`, `CaseIterable`, `RawRepresentable`, `OptionSet`)
    /// are pure protocols (Tier 0 opportunistic / Tier 1 protocol synthesis) — NEVER `@derive(...)` macros!
    pub static fun isKnownDeriveTrait(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        SynthCore.eqWord(src, lo: lo, hi: hi, b"Codable")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"Observable")
    }

    private static fun collectCustomAttrName(
        _ src: Span<u8>, afterAttr: usize, cOffs: inout Span<u32>, cLens: inout Span<u32>, nC: inout Span<usize>
    ) {
        var j: usize = afterAttr
        while j +% 7 < src.count limit 1024 {
            if SynthCore.matchAt(src, at: j, hi: src.count, b"struct ") {
                let ns: usize = SynthCore.skipWs(src, pos0: j +% 7, hi: src.count)
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: src.count)
                if ne > ns && nC[0] < cOffs.count {
                    cOffs[nC[0]] = ns as u32
                    cLens[nC[0]] = (ne -% ns) as u32
                    nC[0] +%= 1
                }
                return
            }
            j +%= 1
        }
    }

    /// Scans `src` for line-leading `@<attrWord>` annotations followed by `struct <Name>`, recording
    /// each struct name's `(offset, len)` into `cOffs`/`cLens` and returning the total count collected.
    pub static fun collectAnnotatedStructNames(
        _ src: Span<u8>, _ attrWord: Span<u8>, cOffs: inout Span<u32>, cLens: inout Span<u32>
    ) -> usize {
        var nC = Span<usize>(stack: 1)
        var pos: usize = 0
        while pos < src.count && nC[0] < cOffs.count limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(src, pos0: pos, hi: le)
            if p < le && src[p] == '@' {
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: p +% 1, hi: le)
                if SynthCore.eqWord(src, lo: p +% 1, hi: ne, attrWord) {
                    SynthCore.collectCustomAttrName(src, afterAttr: le, &cOffs, &cLens, &nC)
                }
            }
            pos = le < src.count ? (le +% 1) : src.count
        }
        nC[0]
    }

    private static fun collectCustomAttrs(_ src: Span<u8>, cOffs: inout Span<u32>, cLens: inout Span<u32>) -> usize {
        var nC = Span<usize>(stack: 1)
        var pos: usize = 0
        while pos < src.count limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(src, pos0: pos, hi: le)
            if p < le && src[p] == '@' {
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: p +% 1, hi: le)
                if SynthCore.eqWord(src, lo: p +% 1, hi: ne, b"resultBuilder")
                    || SynthCore.eqWord(src, lo: p +% 1, hi: ne, b"propertyWrapper") {
                    SynthCore.collectCustomAttrName(src, afterAttr: le, &cOffs, &cLens, &nC)
                }
            }
            pos = le < src.count ? (le +% 1) : src.count
        }
        nC[0]
    }

    private static fun matchesCustomAttr(_ src: Span<u8>, lo: usize, hi: usize, _ cOffs: Span<u32>, _ cLens: Span<u32>, nC: usize) -> bool {
        for k in 0..nC {
            let cLo = cOffs[k] as usize
            if SynthCore.sliceEq(src, aLo: lo, aHi: hi, bLo: cLo, bHi: cLo +% (cLens[k] as usize)) {
                return true
            }
        }
        false
    }

    private static fun validateDeriveList(_ src: Span<u8>, lp: usize, le: usize) -> bool {
        let rp: usize = SynthCore.findByte(src, from: lp +% 1, hi: le, ch: ')')
        if rp >= le {
            return false
        }
        var p: usize = lp +% 1
        var sawAny = false
        while p < rp limit 256 {
            p = SynthCore.skipHorizWs(src, pos0: p, hi: rp)
            if p >= rp {
                break
            }
            let e: usize = SynthCore.scanIdentEnd(src, pos0: p, hi: rp)
            if e <= p || !SynthCore.isKnownDeriveTrait(src, lo: p, hi: e) {
                return false
            }
            sawAny = true
            p = SynthCore.skipHorizWs(src, pos0: e, hi: rp)
            if p < rp && src[p] == ',' {
                p +%= 1
            } else if p < rp {
                return false
            }
        }
        sawAny
    }

    /// Returns `true` iff `src[i]` is `@` at line start (leading whitespace OR immediately after `/* ... */`).
    pub static fun isAttrCandidateAt(_ src: Span<u8>, at i: usize, off: usize) -> bool {
        if src[i] != '@' {
            return false
        }
        if SynthCore.isAtLineStart(src, idx: i, off: off) {
            return true
        }
        var p: usize = i
        while p > off && (src[p -% 1] == ' ' || src[p -% 1] == '\t') limit 512 {
            p -%= 1
        }
        p >= off +% 2 && src[p -% 2] == '*' && src[p -% 1] == '/'
    }

    pub static fun skipLeadingBlockComments(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var p: usize = SynthCore.skipHorizWs(src, pos0: pos0, hi: hi)
        while p +% 1 < hi && src[p] == '/' && src[p +% 1] == '*' limit 128 {
            var q: usize = p +% 2
            while q +% 1 < hi limit 8192 {
                if src[q] == '*' && src[q +% 1] == '/' {
                    q +%= 2
                    break
                }
                q +%= 1
            }
            p = SynthCore.skipHorizWs(src, pos0: q, hi: hi)
        }
        p
    }

    private static fun validateAttrPayload(_ src: Span<u8>, nameLo: usize, ne: usize, le: usize) -> bool {
        if SynthCore.eqWord(src, lo: nameLo, hi: ne, b"derive") {
            return ne < le && src[ne] == '(' && SynthCore.validateDeriveList(src, lp: ne, le: le)
        }
        if SynthCore.eqWord(src, lo: nameLo, hi: ne, b"trustedBoundary") {
            return ne >= le || src[ne] != '(' || SynthCore.findByte(src, from: ne +% 1, hi: le, ch: ')') < le
        }
        if SynthCore.eqWord(src, lo: nameLo, hi: ne, b"discardableResult") {
            return ne >= le || src[ne] != '('
        }
        true
    }

    /// Validates every `@attribute` (including after leading `/* ... */` comments) and `@derive(...)` list in `src`.
    /// Returns `0` when all attributes are valid, or the 1-based line number of the first invalid attribute.
    pub static fun validateAttributes(_ src: Span<u8>) -> u32 {
        var cOffs = Span<u32>(stack: 128)
        var cLens = Span<u32>(stack: 128)
        let nC: usize = SynthCore.collectCustomAttrs(src, &cOffs, &cLens)
        var pos: usize = 0
        var lineNo: u32 = 1
        while pos < src.count limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            let p: usize = SynthCore.skipLeadingBlockComments(src, pos0: pos, hi: le)
            if p < le && src[p] == '@' {
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: p +% 1, hi: le)
                let okName: bool = ne > p +% 1 && (SynthCore.isKnownBuiltinAttr(src, lo: p +% 1, hi: ne)
                    || SynthCore.matchesCustomAttr(src, lo: p +% 1, hi: ne, cOffs, cLens, nC: nC))
                if !okName || !SynthCore.validateAttrPayload(src, nameLo: p +% 1, ne: ne, le: le) {
                    return lineNo
                }
            }
            pos = le < src.count ? (le +% 1) : src.count
            lineNo +%= 1
        }
        0
    }
}

test "SynthCore enforces canonical lowerCamelCase attributes and macro-only @derive(Codable, Observable)" {
    let okSrc: Span<u8> = b"mod m\n@derive(Codable, Observable)\npub struct M: Equatable {\n    pub var a: i64\n}\n@propertyWrapper\npub struct Clamped { pub var wrappedValue: i64 }\n@Clamped\npub var x: i64 = 1\n@threadLocal var tls: i64 = 0\n@budget(maxTraps: 0)\n@trustedBoundary(\"posix\")\n@discardableResult\npub fun f() -> bool { true }\n"
    expect(SynthCore.validateAttributes(okSrc) == 0 && SynthCore.validateAttributes(b"mod m\n@discardableResult(x)\npub fun f() {}\n") == 2)

    let badAttr: Span<u8> = b"mod m\n@dervie(Codable)\npub struct S { pub let a: i64 }\n"
    expect(SynthCore.validateAttributes(badAttr) == 2)

    let badSnake: Span<u8> = b"mod m\n@trusted_boundary(\"posix\")\npub fun f() {}\n"
    expect(SynthCore.validateAttributes(badSnake) == 2)

    let badUnclosedTb: Span<u8> = b"mod m\n@trustedBoundary(\"posix\"\npub fun f() {}\n"
    expect(SynthCore.validateAttributes(badUnclosedTb) == 2)

    let badProtoEq: Span<u8> = b"mod m\n@derive(Equatable)\npub struct S { pub let a: i64 }\n"
    expect(SynthCore.validateAttributes(badProtoEq) == 2)

    let badProtoOs: Span<u8> = b"mod m\n@derive(OptionSet)\npub struct F { pub let rawValue: u64 }\n"
    expect(SynthCore.validateAttributes(badProtoOs) == 2)

    let badProtoCi: Span<u8> = b"mod m\n@derive(CaseIterable)\npub enum E { case a }\n"
    expect(SynthCore.validateAttributes(badProtoCi) == 2)

    let legacyPascal: Span<u8> = b"mod m\n@CaseIterable\npub enum E { case a }\n"
    expect(SynthCore.validateAttributes(legacyPascal) == 2)
}
