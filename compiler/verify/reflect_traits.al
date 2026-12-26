/// Compile-Time Opportunistic & Explicit Trait Inference Reflection (`proven mod`).
///
/// Evaluates `#assert(reflect.isSendable(T))`, `#assert(reflect.isEquatable(T))`,
/// `#assert(reflect.isHashable(T))`, and `#assert(reflect.isIdentifiable(T))` across the
/// current module and imported module universe:
/// - **Manual conformance / opt-out ALWAYS wins:** explicit `: Sendable` / `~Sendable`,
///   `: Equatable` / `operator fun ==`, `: Hashable` / `fun hash(`, `: Identifiable` / `fun id(`.
/// - **Opportunistic inference:** pure value `struct`/`enum` types automatically satisfy
///   `Sendable` (when free of raw `*T` pointers, borrowed `Span<T>`, `UnsafeRawBuffer`, and `linear`),
///   `Equatable`/`Hashable` (when free of `secret` fields, `linear`, `*T`, `Span<T>`, and floats),
///   and `Identifiable` (when declaring a stored/computed `id` field on a non-`linear` struct).
/// - **CT-6 Security Firewall:** types containing `secret` fields NEVER opportunistically infer
///   `Equatable` or `Hashable`.
proven mod compiler.verify.reflect_traits

use compiler.emit.synth_core

/// Stateless compile-time opportunistic trait reflection evaluator.
pub struct ReflectTraits {
    private static fun bytesEq(_ a: Span<u8>, aLo: usize, aHi: usize, _ b: Span<u8>, bLo: usize, bHi: usize) -> bool {
        let al: usize = aHi >= aLo ? (aHi -% aLo) : 0
        let bl: usize = bHi >= bLo ? (bHi -% bLo) : 0
        if al != bl {
            return false
        }
        for i in 0..al {
            if a[aLo +% i] != b[bLo +% i] {
                return false
            }
        }
        true
    }

    private static fun parseHeaderKind(_ hay: Span<u8>, p0: usize, le: usize, outRest: inout Span<usize>) -> u32 {
        var p: usize = p0
        if SynthCore.matchAt(hay, at: p, hi: le, b"pub ") {
            p = SynthCore.skipHorizWs(hay, pos0: p +% 4, hi: le)
        } else if SynthCore.matchAt(hay, at: p, hi: le, b"private ") {
            p = SynthCore.skipHorizWs(hay, pos0: p +% 8, hi: le)
        }
        if SynthCore.matchAt(hay, at: p, hi: le, b"linear struct ") {
            outRest[0] = p +% 14
            return 2
        }
        if SynthCore.matchAt(hay, at: p, hi: le, b"local struct ") {
            outRest[0] = p +% 13
            return 3
        }
        if SynthCore.matchAt(hay, at: p, hi: le, b"struct ") {
            outRest[0] = p +% 7
            return 1
        }
        if SynthCore.matchAt(hay, at: p, hi: le, b"actor ") {
            outRest[0] = p +% 6
            return 5
        }
        if SynthCore.matchAt(hay, at: p, hi: le, b"enum ") {
            outRest[0] = p +% 5
            return 6
        }
        0
    }

    /// Finds type declaration header `[headerLo, headerHi, openBrace, kind]` in `hay` for `needle[nameLo..nameHi]`.
    private static fun findTypeDecl(_ hay: Span<u8>, _ needle: Span<u8>, nameLo: usize, nameHi: usize, out: inout Span<usize>) -> bool {
        var pos: usize = 0
        var rest = Span<usize>(stack: 1)
        while pos < hay.count limit 65_536 {
            let le: usize = SynthCore.findByte(hay, from: pos, hi: hay.count, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(hay, pos0: pos, hi: le)
            let k: u32 = ReflectTraits.parseHeaderKind(hay, p0: p, le: le, &rest)
            if k != 0 {
                let ns: usize = SynthCore.skipHorizWs(hay, pos0: rest[0], hi: le)
                let ne: usize = SynthCore.scanIdentEnd(hay, pos0: ns, hi: le)
                if ne > ns && ReflectTraits.bytesEq(hay, aLo: ns, aHi: ne, needle, bLo: nameLo, bHi: nameHi) {
                    let ob: usize = SynthCore.findByte(hay, from: ne, hi: hay.count, ch: '{')
                    if ob < hay.count {
                        out[0] = ne
                        out[1] = ob
                        out[2] = k as usize
                        return true
                    }
                }
            }
            pos = le < hay.count ? (le +% 1) : hay.count
        }
        false
    }

    private static fun isProtoSep(_ b: u8) -> bool {
        b == ' ' || b == ',' || b == ':' || b == '{' || b == '\n'
    }

    private static fun headerHasProto(_ hay: Span<u8>, lo: usize, ob: usize, _ proto: Span<u8>) -> bool {
        let colon: usize = SynthCore.findByte(hay, from: lo, hi: ob, ch: ':')
        if colon >= ob {
            return false
        }
        var i: usize = colon +% 1
        while i +% proto.count <= ob limit 256 {
            let endI: usize = i +% proto.count
            let prevOk: bool = i == colon +% 1 || ReflectTraits.isProtoSep(hay[i -% 1])
            let nextOk: bool = endI >= ob || ReflectTraits.isProtoSep(hay[endI])
            if prevOk && nextOk && SynthCore.matchAt(hay, at: i, hi: ob, proto) {
                return true
            }
            i +%= 1
        }
        false
    }

    private static fun lineContains(_ hay: Span<u8>, lo: usize, hi: usize, _ pat: Span<u8>) -> bool {
        if pat.count == 0 || hi < lo || hi -% lo < pat.count {
            return false
        }
        var i: usize = lo
        while i +% pat.count <= hi limit 512 {
            if SynthCore.matchAt(hay, at: i, hi: hi, pat) {
                return true
            }
            i +%= 1
        }
        false
    }

    private static fun isPodScalarTypeWord(_ hay: Span<u8>, lo: usize, hi: usize) -> bool {
        SynthCore.eqWord(hay, lo: lo, hi: hi, b"bool")
            || SynthCore.eqWord(hay, lo: lo, hi: hi, b"u8")
            || SynthCore.eqWord(hay, lo: lo, hi: hi, b"u16")
            || SynthCore.eqWord(hay, lo: lo, hi: hi, b"u32")
            || SynthCore.eqWord(hay, lo: lo, hi: hi, b"u64")
            || SynthCore.eqWord(hay, lo: lo, hi: hi, b"usize")
            || SynthCore.eqWord(hay, lo: lo, hi: hi, b"i8")
            || SynthCore.eqWord(hay, lo: lo, hi: hi, b"i16")
            || SynthCore.eqWord(hay, lo: lo, hi: hi, b"i32")
            || SynthCore.eqWord(hay, lo: lo, hi: hi, b"i64")
    }

    private static fun isNonSendableType(_ hay: Span<u8>, tLo: usize, tHi: usize) -> bool {
        (tLo < tHi && hay[tLo] == '*')
            || ReflectTraits.lineContains(hay, lo: tLo, hi: tHi, b"Span<")
            || ReflectTraits.lineContains(hay, lo: tLo, hi: tHi, b"UnsafeRawBuffer")
            || ReflectTraits.lineContains(hay, lo: tLo, hi: tHi, b"linear ")
    }

    private static fun stepBraces(_ hay: Span<u8>, lo: usize, hi: usize, depth: u32) -> u32 {
        var d: u32 = depth
        for k in lo..hi {
            if hay[k] == '{' {
                d +%= 1
            } else if hay[k] == '}' && d > 0 {
                d -%= 1
            }
        }
        d
    }

    private static fun stripFieldPrefix(_ hay: Span<u8>, p0: usize, le: usize) -> usize {
        var q: usize = p0
        if SynthCore.matchAt(hay, at: q, hi: le, b"@") {
            let sp: usize = SynthCore.findByte(hay, from: q, hi: le, ch: ' ')
            q = sp < le ? SynthCore.skipHorizWs(hay, pos0: sp +% 1, hi: le) : le
        }
        if SynthCore.matchAt(hay, at: q, hi: le, b"pub ") {
            q = SynthCore.skipHorizWs(hay, pos0: q +% 4, hi: le)
        } else if SynthCore.matchAt(hay, at: q, hi: le, b"private ") {
            q = SynthCore.skipHorizWs(hay, pos0: q +% 8, hi: le)
        }
        q
    }

    private static fun isSimpleTypeIdent(_ hay: Span<u8>, tLo: usize, tHi: usize) -> bool {
        if tLo >= tHi || hay[tLo] < 'A' || hay[tLo] > 'Z' {
            return false
        }
        SynthCore.scanIdentEnd(hay, pos0: tLo, hi: tHi) == tHi
    }

    private static fun classifyNestedType(_ hay: Span<u8>, _ uni: Span<u8>, tLo: usize, tHi: usize, depth: u32, flags: inout Span<u32>) {
        if depth >= 6 || !ReflectTraits.isSimpleTypeIdent(hay, tLo: tLo, tHi: tHi) {
            flags[1] = 1
            return
        }
        var f1 = Span<u32>(stack: 1)
        let sIn: bool = ReflectTraits.evalTraitIn(hay, hay, uni, nLo: tLo, nHi: tHi, traitCode: 1, depth: depth +% 1, &f1)
        let isSend: bool = f1[0] != 0 ? sIn : ReflectTraits.evalTraitIn(uni, hay, uni, nLo: tLo, nHi: tHi, traitCode: 1, depth: depth +% 1, &f1)
        if f1[0] != 0 && !isSend {
            flags[3] = 1
        }
        var f2 = Span<u32>(stack: 1)
        let eIn: bool = ReflectTraits.evalTraitIn(hay, hay, uni, nLo: tLo, nHi: tHi, traitCode: 2, depth: depth +% 1, &f2)
        let isEq: bool = f2[0] != 0 ? eIn : ReflectTraits.evalTraitIn(uni, hay, uni, nLo: tLo, nHi: tHi, traitCode: 2, depth: depth +% 1, &f2)
        if f2[0] == 0 || !isEq {
            flags[1] = 1
        }
    }

    private static fun classifyFieldType(_ hay: Span<u8>, _ uni: Span<u8>, col: usize, le: usize, depth: u32, flags: inout Span<u32>) {
        let eq: usize = SynthCore.findByte(hay, from: col +% 1, hi: le, ch: '=')
        let lim: usize = eq < le ? eq : le
        let tLo: usize = SynthCore.skipHorizWs(hay, pos0: col +% 1, hi: lim)
        let tHi: usize = SynthCore.trimEnd(hay, lo: tLo, hi0: lim)
        flags[0] +%= 1
        if ReflectTraits.isNonSendableType(hay, tLo: tLo, tHi: tHi) {
            flags[3] = 1
        }
        if ReflectTraits.lineContains(hay, lo: tLo, hi: tHi, b"secret ") || SynthCore.matchAt(hay, at: tLo, hi: tHi, b"Secret<") {
            flags[2] = 1
            flags[1] = 1
        } else if !ReflectTraits.isPodScalarTypeWord(hay, lo: tLo, hi: tHi) {
            ReflectTraits.classifyNestedType(hay, uni, tLo: tLo, tHi: tHi, depth: depth, &flags)
        }
    }

    private static fun scanDeclLine(_ hay: Span<u8>, _ uni: Span<u8>, p: usize, le: usize, depth: u32, flags: inout Span<u32>) {
        if ReflectTraits.lineContains(hay, lo: p, hi: le, b"operator fun ==") {
            flags[5] |= 1
        }
        if ReflectTraits.lineContains(hay, lo: p, hi: le, b"fun hash(") {
            flags[5] |= 2
        }
        if ReflectTraits.lineContains(hay, lo: p, hi: le, b"fun id(") {
            flags[5] |= 4
        }
        let q: usize = ReflectTraits.stripFieldPrefix(hay, p0: p, le: le)
        if !SynthCore.matchAt(hay, at: q, hi: le, b"let ") && !SynthCore.matchAt(hay, at: q, hi: le, b"var ") {
            return
        }
        let ns: usize = SynthCore.skipHorizWs(hay, pos0: q +% 4, hi: le)
        let ne: usize = SynthCore.scanIdentEnd(hay, pos0: ns, hi: le)
        if SynthCore.eqWord(hay, lo: ns, hi: ne, b"id") {
            flags[4] = 1
        }
        let col: usize = SynthCore.findByte(hay, from: ne, hi: le, ch: ':')
        if SynthCore.findByte(hay, from: ne, hi: le, ch: '{') >= le && col < le {
            ReflectTraits.classifyFieldType(hay, uni, col: col, le: le, depth: depth, &flags)
        }
    }

    /// Scans struct/enum body at `ob` into `flags[0..6]`:
    /// `[0]=fieldCnt, [1]=nonPodField, [2]=hasSecretField, [3]=nonSendField, [4]=hasIdMember, [5]=customMask (1=eq,2=hash,4=id)`.
    private static fun scanBodyFacts(_ hay: Span<u8>, _ uni: Span<u8>, ob: usize, depth: u32, flags: inout Span<u32>) {
        var bDepth: u32 = 1
        var pos: usize = ob +% 1
        while pos < hay.count && bDepth > 0 limit 4096 {
            let nl: usize = SynthCore.findByte(hay, from: pos, hi: hay.count, ch: '\n')
            let rb: usize = bDepth == 1 ? SynthCore.findByte(hay, from: pos, hi: nl, ch: '}') : nl
            let le: usize = rb < nl ? rb : nl
            let p: usize = SynthCore.skipHorizWs(hay, pos0: pos, hi: le)
            if bDepth == 1 && !SynthCore.matchAt(hay, at: p, hi: le, b"//") {
                ReflectTraits.scanDeclLine(hay, uni, p: p, le: le, depth: depth, &flags)
            }
            bDepth = ReflectTraits.stepBraces(hay, lo: pos, hi: nl, depth: bDepth)
            pos = nl < hay.count ? (nl +% 1) : hay.count
        }
    }

    private static fun evalSendableOrId(_ hay: Span<u8>, _ hdr: Span<usize>, _ bf: Span<u32>, traitCode: u32) -> bool {
        let k = hdr[2] as u32
        if traitCode == 1 {
            if ReflectTraits.headerHasProto(hay, lo: hdr[0], ob: hdr[1], b"~Sendable") {
                return false
            }
            if k == 5 || ReflectTraits.headerHasProto(hay, lo: hdr[0], ob: hdr[1], b"Sendable") {
                return true
            }
            return k != 2 && k != 3 && bf[3] == 0
        }
        if ReflectTraits.headerHasProto(hay, lo: hdr[0], ob: hdr[1], b"Identifiable") || (bf[5] & 4) != 0 {
            return true
        }
        k != 2 && bf[4] != 0
    }

    private static fun evalEqOrHash(_ hay: Span<u8>, _ hdr: Span<usize>, _ bf: Span<u32>, isEq: bool) -> bool {
        if bf[2] != 0 {
            return isEq ? ((bf[5] & 1) != 0) : ((bf[5] & 2) != 0)
        }
        let explicit: bool = isEq
        ? (ReflectTraits.headerHasProto(hay, lo: hdr[0], ob: hdr[1], b"Equatable") || (bf[5] & 1) != 0)
        : (ReflectTraits.headerHasProto(hay, lo: hdr[0], ob: hdr[1], b"Hashable") || (bf[5] & 2) != 0)
        if explicit {
            return true
        }
        let k = hdr[2] as u32
        k == 6 ? true : (k == 1 && bf[0] >= 1 && bf[0] <= 8 && bf[1] == 0)
    }

    /// Evaluates trait code (`1=isSendable`, `2=isEquatable`, `3=isHashable`, `4=isIdentifiable`) for type in `hay`.
    private static fun evalTraitIn(_ hay: Span<u8>, _ needle: Span<u8>, _ uni: Span<u8>, nLo: usize, nHi: usize, traitCode: u32, depth: u32, found: inout Span<u32>) -> bool {
        var hdr = Span<usize>(stack: 3)
        if !ReflectTraits.findTypeDecl(hay, needle, nameLo: nLo, nameHi: nHi, &hdr) {
            return false
        }
        found[0] = 1
        var bf = Span<u32>(stack: 6)
        ReflectTraits.scanBodyFacts(hay, uni, ob: hdr[1], depth: depth, &bf)
        if traitCode == 1 || traitCode == 4 {
            return ReflectTraits.evalSendableOrId(hay, hdr, bf, traitCode: traitCode)
        }
        ReflectTraits.evalEqOrHash(hay, hdr, bf, isEq: traitCode == 2)
    }

    private static fun evalTraitAcross(_ src: Span<u8>, _ uni: Span<u8>, lo: usize, hi: usize, pref: usize, traitCode: u32) -> bool {
        let rp: usize = SynthCore.findByte(src, from: lo +% pref, hi: hi, ch: ')')
        if rp >= hi {
            return false
        }
        let nLo: usize = SynthCore.skipHorizWs(src, pos0: lo +% pref, hi: rp)
        let nHi: usize = SynthCore.trimEnd(src, lo: nLo, hi0: rp)
        var found = Span<u32>(stack: 1)
        let r0: bool = ReflectTraits.evalTraitIn(src, src, uni, nLo: nLo, nHi: nHi, traitCode: traitCode, depth: 0, &found)
        found[0] != 0 ? r0 : ReflectTraits.evalTraitIn(uni, src, uni, nLo: nLo, nHi: nHi, traitCode: traitCode, depth: 0, &found)
    }

    /// Evaluates `reflect.{isSendable,isEquatable,isHashable,isIdentifiable}` across `src` + `uni`.
    pub static fun evalTraitPredIn(_ src: Span<u8>, _ uni: Span<u8>, lo: usize, hi: usize, matched: inout Span<u32>) -> bool {
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.isSendable(") {
            matched[0] = 1
            return ReflectTraits.evalTraitAcross(src, uni, lo: lo, hi: hi, pref: 19, traitCode: 1)
        }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.isEquatable(") {
            matched[0] = 1
            return ReflectTraits.evalTraitAcross(src, uni, lo: lo, hi: hi, pref: 20, traitCode: 2)
        }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.isHashable(") {
            matched[0] = 1
            return ReflectTraits.evalTraitAcross(src, uni, lo: lo, hi: hi, pref: 19, traitCode: 3)
        }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.isIdentifiable(") {
            matched[0] = 1
            return ReflectTraits.evalTraitAcross(src, uni, lo: lo, hi: hi, pref: 23, traitCode: 4)
        }
        false
    }
}

test "ReflectTraits infers Sendable/Equatable/Hashable/Identifiable with CT-6 secret & raw-ptr firewalls" {
    let src: Span<u8> = b"pub struct Pt { pub let x: i64\n pub let y: i64\n}\npub struct Order { pub let id: u64\n pub let total: u64\n}\npub struct Sec { pub let key: secret u64\n}\npub struct Raw { pub let p: *u8\n}\npub linear struct Fd { pub let fd: i32\n}\n"
    var m = Span<u32>(stack: 1)
    let p1: Span<u8> = b"reflect.isSendable(Pt)"
    let p2: Span<u8> = b"reflect.isSendable(Raw)"
    let p3: Span<u8> = b"reflect.isSendable(Fd)"
    let p4: Span<u8> = b"reflect.isEquatable(Pt)"
    let p5: Span<u8> = b"reflect.isEquatable(Sec)"
    let p6: Span<u8> = b"reflect.isIdentifiable(Order)"
    let p7: Span<u8> = b"reflect.isIdentifiable(Pt)"
    expect(ReflectTraits.evalTraitPredIn(p1, src, lo: 0, hi: p1.count, &m))
    expect(!ReflectTraits.evalTraitPredIn(p2, src, lo: 0, hi: p2.count, &m))
    expect(!ReflectTraits.evalTraitPredIn(p3, src, lo: 0, hi: p3.count, &m))
    expect(ReflectTraits.evalTraitPredIn(p4, src, lo: 0, hi: p4.count, &m))
    expect(!ReflectTraits.evalTraitPredIn(p5, src, lo: 0, hi: p5.count, &m))
    expect(ReflectTraits.evalTraitPredIn(p6, src, lo: 0, hi: p6.count, &m))
    expect(!ReflectTraits.evalTraitPredIn(p7, src, lo: 0, hi: p7.count, &m))
}
