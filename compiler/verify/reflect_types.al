/// Extended Cross-Module Compile-Time Type & Object-Model Reflection Queries (`proven mod`).
///
/// Powers `reflect.*` predicates inside `#assert(...)` (both local and across imported modules):
/// - `reflect.sizeOf(T)` / `reflect.alignOf(T)` / `reflect.fieldCount(T)` / `reflect.caseCount(E)`
/// - `reflect.hasField(T, "name")` / `reflect.fieldName(T, idx) == "name"` / `reflect.caseName(E, idx) == "name"`
/// - `reflect.isLinear(T)` / `reflect.isActor(T)` / `reflect.isValueType(T)`
proven mod compiler.verify.reflect_types

use compiler.emit.synth_core
use compiler.verify.reflect_traits

/// Stateless cross-module compile-time type-kind, field, and enum-case reflection helper.
pub struct ReflectTypes {
    /// Compares `a[aLo..aHi]` against `b[bLo..bHi]` across potentially distinct buffers.
    pub static fun bytesEq(_ a: Span<u8>, aLo: usize, aHi: usize, _ b: Span<u8>, bLo: usize, bHi: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if aHi < aLo || bHi < bLo || (aHi -% aLo) != (bHi -% bLo) || aHi > a.count || bHi > b.count {
            return false
        }
        let n: usize = aHi -% aLo
        for i in 0..n {
            if a[aLo +% i] != b[bLo +% i] {
                return false
            }
        }
        true
    }

    private static fun isPrim8(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        src[lo] == '*' || SynthCore.eqWord(src, lo: lo, hi: hi, b"Str")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"u64") || SynthCore.eqWord(src, lo: lo, hi: hi, b"i64")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"usize") || SynthCore.eqWord(src, lo: lo, hi: hi, b"isize")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"f64")
    }

    private static fun isPrim1Or2(_ src: Span<u8>, lo: usize, hi: usize) -> u64 {
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"u8") || SynthCore.eqWord(src, lo: lo, hi: hi, b"i8")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"bool") {
            return 1
        }
        (SynthCore.eqWord(src, lo: lo, hi: hi, b"u16") || SynthCore.eqWord(src, lo: lo, hi: hi, b"i16")) ? 2 : 0
    }

    /// Returns primitive byte size (`0` when `src[lo..hi]` is not a built-in scalar/pointer/span type).
    pub static fun primitiveSize(_ src: Span<u8>, lo: usize, hi: usize) -> u64 {
        if hi <= lo {
            return 0
        }
        if ReflectTypes.isPrim8(src, lo: lo, hi: hi) {
            return 8
        }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"Span<")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"u128") || SynthCore.eqWord(src, lo: lo, hi: hi, b"i128") {
            return 16
        }
        let s12: u64 = ReflectTypes.isPrim1Or2(src, lo: lo, hi: hi)
        if s12 > 0 {
            return s12
        }
        (SynthCore.eqWord(src, lo: lo, hi: hi, b"u32") || SynthCore.eqWord(src, lo: lo, hi: hi, b"i32")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"f32")) ? 4 : 0
    }

    /// Returns alignment in bytes (`1..8`) for primitive types (`0` when user type).
    pub static fun primitiveAlign(_ src: Span<u8>, lo: usize, hi: usize) -> u64 {
        let sz: u64 = ReflectTypes.primitiveSize(src, lo: lo, hi: hi)
        sz == 16 ? 8 : sz
    }

    private static fun skipTypeDeclPrefixes(_ hay: Span<u8>, p: usize, le: usize, kindOut: inout Span<u32>) -> usize {
        var q: usize = p
        kindOut[0] = 1
        for _ in 0..4 {
            if SynthCore.matchAt(hay, at: q, hi: le, b"@packed(") {
                kindOut[0] = 4
                let rp: usize = SynthCore.findByte(hay, from: q +% 8, hi: le, ch: ')')
                q = rp < le ? SynthCore.skipHorizWs(hay, pos0: rp +% 1, hi: le) : le
            } else if SynthCore.matchAt(hay, at: q, hi: le, b"@") {
                let sp: usize = SynthCore.findByte(hay, from: q, hi: le, ch: ' ')
                q = sp < le ? SynthCore.skipHorizWs(hay, pos0: sp +% 1, hi: le) : le
            } else if SynthCore.matchAt(hay, at: q, hi: le, b"pub ") {
                q = SynthCore.skipHorizWs(hay, pos0: q +% 4, hi: le)
            } else if SynthCore.matchAt(hay, at: q, hi: le, b"linear ") {
                kindOut[0] = 2
                q = SynthCore.skipHorizWs(hay, pos0: q +% 7, hi: le)
            } else if SynthCore.matchAt(hay, at: q, hi: le, b"local ") {
                kindOut[0] = 3
                q = SynthCore.skipHorizWs(hay, pos0: q +% 6, hi: le)
            } else { break }
        }
        q
    }

    private static fun parseTypeDeclKind(
        _ hay: Span<u8>, p: usize, le: usize, _ needle: Span<u8>, nameLo: usize, nameHi: usize
    ) -> u32 {
        var kBox = Span<u32>(stack: 1)
        let q: usize = ReflectTypes.skipTypeDeclPrefixes(hay, p: p, le: le, &kBox)
        let kind: u32 = kBox[0]
        if SynthCore.matchAt(hay, at: q, hi: le, b"struct ") {
            let ns: usize = SynthCore.skipHorizWs(hay, pos0: q +% 7, hi: le)
            let ne: usize = SynthCore.scanIdentEnd(hay, pos0: ns, hi: le)
            return ReflectTypes.bytesEq(hay, aLo: ns, aHi: ne, needle, bLo: nameLo, bHi: nameHi) ? kind : 0
        }
        if SynthCore.matchAt(hay, at: q, hi: le, b"actor ") {
            let ns: usize = SynthCore.skipHorizWs(hay, pos0: q +% 6, hi: le)
            let ne: usize = SynthCore.scanIdentEnd(hay, pos0: ns, hi: le)
            return ReflectTypes.bytesEq(hay, aLo: ns, aHi: ne, needle, bLo: nameLo, bHi: nameHi) ? 5 : 0
        }
        if SynthCore.matchAt(hay, at: q, hi: le, b"enum ") {
            let ns: usize = SynthCore.skipHorizWs(hay, pos0: q +% 5, hi: le)
            let ne: usize = SynthCore.scanIdentEnd(hay, pos0: ns, hi: le)
            return ReflectTypes.bytesEq(hay, aLo: ns, aHi: ne, needle, bLo: nameLo, bHi: nameHi) ? 6 : 0
        }
        0
    }

    /// Classifies `needle[nameLo..nameHi]` in `hay`: `0=not found, 1=struct, 2=linear, 3=local, 4=packed, 5=actor, 6=enum`.
    pub static fun lookupTypeKindIn(_ hay: Span<u8>, _ needle: Span<u8>, nameLo: usize, nameHi: usize) -> u32 {
        var pos: usize = 0
        while pos < hay.count limit 262_144 {
            let le: usize = SynthCore.findByte(hay, from: pos, hi: hay.count, ch: '\n')
            let k: u32 = ReflectTypes.parseTypeDeclKind(hay, p: SynthCore.skipHorizWs(hay, pos0: pos, hi: le), le: le, needle, nameLo: nameLo, nameHi: nameHi)
            if k != 0 {
                return k
            }
            pos = le < hay.count ? (le +% 1) : hay.count
        }
        0
    }

    /// Classifies `T` in `src` (backward-compatible single-buffer entry point).
    pub static fun lookupTypeKind(_ src: Span<u8>, nameLo: usize, nameHi: usize) -> u32 {
        ReflectTypes.lookupTypeKindIn(src, src, nameLo: nameLo, nameHi: nameHi)
    }

    private static fun findTypeBodyOpenIn(
        _ hay: Span<u8>, _ needle: Span<u8>, nameLo: usize, nameHi: usize, wantKind: u32
    ) -> usize {
        var pos: usize = 0
        while pos < hay.count limit 262_144 {
            let le: usize = SynthCore.findByte(hay, from: pos, hi: hay.count, ch: '\n')
            let k: u32 = ReflectTypes.parseTypeDeclKind(hay, p: SynthCore.skipHorizWs(hay, pos0: pos, hi: le), le: le, needle, nameLo: nameLo, nameHi: nameHi)
            if k != 0 && (wantKind == 0 || k == wantKind) {
                let ob: usize = SynthCore.findByte(hay, from: pos, hi: hay.count, ch: '{')
                return ob < hay.count ? ob : 0
            }
            pos = le < hay.count ? (le +% 1) : hay.count
        }
        0
    }

    private static fun extractFieldIdent(_ hay: Span<u8>, p: usize, le: usize, outSpan: inout Span<usize>) -> bool {
        var q: usize = p
        if SynthCore.matchAt(hay, at: q, hi: le, b"@") {
            let sp: usize = SynthCore.findByte(hay, from: q, hi: le, ch: ' ')
            q = sp < le ? SynthCore.skipHorizWs(hay, pos0: sp +% 1, hi: le) : le
        }
        if SynthCore.matchAt(hay, at: q, hi: le, b"pub ") {
            q = SynthCore.skipHorizWs(hay, pos0: q +% 4, hi: le)
        } else if SynthCore.matchAt(hay, at: q, hi: le, b"private ") {
            q = SynthCore.skipHorizWs(hay, pos0: q +% 8, hi: le)
        }
        if !SynthCore.matchAt(hay, at: q, hi: le, b"let ") && !SynthCore.matchAt(hay, at: q, hi: le, b"var ") {
            return false
        }
        // Exclude computed properties (`var foo: T { ... }`) — only stored instance fields have layout/storage!
        if SynthCore.findByte(hay, from: q +% 4, hi: le, ch: '{') < le {
            return false
        }
        let ns: usize = SynthCore.skipHorizWs(hay, pos0: q +% 4, hi: le)
        let ne: usize = SynthCore.scanIdentEnd(hay, pos0: ns, hi: le)
        if ne <= ns {
            return false
        }
        outSpan[0] = ns
        outSpan[1] = ne
        true
    }

    private static fun stepBraceDepth(_ hay: Span<u8>, pos: usize, le: usize, depth: u32) -> u32 {
        var d: u32 = depth
        for k in pos..le {
            if hay[k] == '{' {
                d +%= 1
            } else if hay[k] == '}' && d > 0 {
                d -%= 1
            }
        }
        d
    }

    /// Returns the number of `case ` declarations in `enum <name>` inside `hay`.
    pub static fun enumCaseCountIn(_ hay: Span<u8>, _ needle: Span<u8>, nameLo: usize, nameHi: usize) -> u64 {
        let ob: usize = ReflectTypes.findTypeBodyOpenIn(hay, needle, nameLo: nameLo, nameHi: nameHi, wantKind: 6)
        if ob == 0 {
            return 0
        }
        var count: u64 = 0
        var depth: u32 = 1
        var pos: usize = ob +% 1
        while pos < hay.count && depth > 0 limit 4096 {
            let le: usize = SynthCore.findByte(hay, from: pos, hi: hay.count, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(hay, pos0: pos, hi: le)
            if depth == 1 && SynthCore.matchAt(hay, at: p, hi: le, b"case ") {
                count +%= 1
            }
            depth = ReflectTypes.stepBraceDepth(hay, pos: pos, le: le, depth: depth)
            pos = le < hay.count ? (le +% 1) : hay.count
        }
        count
    }

    /// Returns the number of `case ` declarations in `enum <name>` (`0` if not found).
    pub static fun enumCaseCount(_ src: Span<u8>, nameLo: usize, nameHi: usize) -> u64 {
        ReflectTypes.enumCaseCountIn(src, src, nameLo: nameLo, nameHi: nameHi)
    }

    /// Returns the number of stored/computed fields in `struct`/`actor` `<name>` inside `hay`.
    pub static fun structFieldCountIn(_ hay: Span<u8>, _ needle: Span<u8>, nameLo: usize, nameHi: usize) -> u64 {
        let ob: usize = ReflectTypes.findTypeBodyOpenIn(hay, needle, nameLo: nameLo, nameHi: nameHi, wantKind: 0)
        if ob == 0 {
            return 0
        }
        var count: u64 = 0
        var depth: u32 = 1
        var pos: usize = ob +% 1
        var fSpan = Span<usize>(stack: 2)
        while pos < hay.count && depth > 0 limit 4096 {
            let le: usize = SynthCore.findByte(hay, from: pos, hi: hay.count, ch: '\n')
            if depth == 1 && ReflectTypes.extractFieldIdent(hay, p: SynthCore.skipHorizWs(hay, pos0: pos, hi: le), le: le, &fSpan) {
                count +%= 1
            }
            depth = ReflectTypes.stepBraceDepth(hay, pos: pos, le: le, depth: depth)
            pos = le < hay.count ? (le +% 1) : hay.count
        }
        count
    }

    /// Returns `true` iff `struct`/`actor` `<typeName>` in `hay` declares field `<fieldName>`.
    pub static fun typeHasFieldIn(_ hay: Span<u8>, _ needle: Span<u8>, tLo: usize, tHi: usize, fLo: usize, fHi: usize) -> bool {
        let ob: usize = ReflectTypes.findTypeBodyOpenIn(hay, needle, nameLo: tLo, nameHi: tHi, wantKind: 0)
        if ob == 0 {
            return false
        }
        var depth: u32 = 1
        var pos: usize = ob +% 1
        var fSpan = Span<usize>(stack: 2)
        while pos < hay.count && depth > 0 limit 4096 {
            let le: usize = SynthCore.findByte(hay, from: pos, hi: hay.count, ch: '\n')
            if depth == 1 && ReflectTypes.extractFieldIdent(hay, p: SynthCore.skipHorizWs(hay, pos0: pos, hi: le), le: le, &fSpan) {
                if ReflectTypes.bytesEq(hay, aLo: fSpan[0], aHi: fSpan[1], needle, bLo: fLo, bHi: fHi) {
                    return true
                }
            }
            depth = ReflectTypes.stepBraceDepth(hay, pos: pos, le: le, depth: depth)
            pos = le < hay.count ? (le +% 1) : hay.count
        }
        false
    }

    /// Single-buffer `typeHasField`.
    pub static fun typeHasField(_ src: Span<u8>, tLo: usize, tHi: usize, fLo: usize, fHi: usize) -> bool {
        ReflectTypes.typeHasFieldIn(src, src, tLo: tLo, tHi: tHi, fLo: fLo, fHi: fHi)
    }

    private static fun lineMemberIdent(_ hay: Span<u8>, p: usize, le: usize, isCase: bool, outSpan: inout Span<usize>) -> bool {
        if isCase {
            if !SynthCore.matchAt(hay, at: p, hi: le, b"case ") {
                return false
            }
            let ns: usize = SynthCore.skipHorizWs(hay, pos0: p +% 5, hi: le)
            let ne: usize = SynthCore.scanIdentEnd(hay, pos0: ns, hi: le)
            if ne <= ns {
                return false
            }
            outSpan[0] = ns
            outSpan[1] = ne
            return true
        }
        ReflectTypes.extractFieldIdent(hay, p: p, le: le, &outSpan)
    }

    /// Returns `true` iff the `wantIdx`-th field (or enum case when `isCase == true`) of `T` in `hay` equals `needle[wLo..wHi]`.
    pub static fun nthMemberMatchesIn(
        _ hay: Span<u8>, _ needle: Span<u8>, tLo: usize, tHi: usize, wantIdx: u64,
        wLo: usize, wHi: usize, isCase: bool
    ) -> bool {
        let ob: usize = ReflectTypes.findTypeBodyOpenIn(hay, needle, nameLo: tLo, nameHi: tHi, wantKind: isCase ? 6 : 0)
        if ob == 0 {
            return false
        }
        var curIdx: u64 = 0
        var depth: u32 = 1
        var pos: usize = ob +% 1
        var mSpan = Span<usize>(stack: 2)
        while pos < hay.count && depth > 0 limit 4096 {
            let le: usize = SynthCore.findByte(hay, from: pos, hi: hay.count, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(hay, pos0: pos, hi: le)
            if depth == 1 && ReflectTypes.lineMemberIdent(hay, p: p, le: le, isCase: isCase, &mSpan) {
                if curIdx == wantIdx {
                    return ReflectTypes.bytesEq(hay, aLo: mSpan[0], aHi: mSpan[1], needle, bLo: wLo, bHi: wHi)
                }
                curIdx +%= 1
            }
            depth = ReflectTypes.stepBraceDepth(hay, pos: pos, le: le, depth: depth)
            pos = le < hay.count ? (le +% 1) : hay.count
        }
        false
    }

    /// Evaluates `reflect.policy` word rank (`.draft=0`, `.safe=1`, `.proven=2`, `.sealed=3`, else `99`).
    pub static fun evalPolicyWord(_ src: Span<u8>, lo: usize, hi: usize) -> u64 {
        if SynthCore.eqWord(src, lo: lo, hi: hi, b".draft") {
            return 0
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b".safe") {
            return 1
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b".proven") {
            return 2
        }
        SynthCore.eqWord(src, lo: lo, hi: hi, b".sealed") ? 3 : 99
    }

    /// Evaluates `reflect.fieldCount(T)` or `reflect.caseCount(E)` across `src` and `uni`.
    pub static fun evalCountTerm(_ src: Span<u8>, _ uni: Span<u8>, lo: usize, hi: usize, isField: bool) -> u64 {
        let pref: usize = isField ? 19 : 18
        let rp: usize = SynthCore.findByte(src, from: lo +% pref, hi: hi, ch: ')')
        if rp >= hi {
            return 0
        }
        let nLo: usize = SynthCore.skipHorizWs(src, pos0: lo +% pref, hi: rp)
        let nHi: usize = SynthCore.trimEnd(src, lo: nLo, hi0: rp)
        let v: u64 = isField ? ReflectTypes.structFieldCountIn(src, src, nameLo: nLo, nameHi: nHi) : ReflectTypes.enumCaseCountIn(src, src, nameLo: nLo, nameHi: nHi)
        v > 0 ? v : (isField ? ReflectTypes.structFieldCountIn(uni, src, nameLo: nLo, nameHi: nHi) : ReflectTypes.enumCaseCountIn(uni, src, nameLo: nLo, nameHi: nHi))
    }

    private static fun parseIdxArg(_ src: Span<u8>, lo0: usize, hi0: usize) -> u64 {
        let lo: usize = SynthCore.skipHorizWs(src, pos0: lo0, hi: hi0)
        let hi: usize = SynthCore.trimEnd(src, lo: lo, hi0: hi0)
        var v: u64 = 0
        var i: usize = lo
        while i < hi limit 24 {
            let c: u8 = src[i]
            if c >= '0' && c <= '9' {
                v = v *% 10 +% ((c -% '0') as u64)
            }
            i +%= 1
        }
        v
    }

    private static fun evalMemberNamePred(_ src: Span<u8>, _ uni: Span<u8>, lo: usize, hi: usize, pref: usize, isCase: bool) -> bool {
        let comma: usize = SynthCore.findByte(src, from: lo +% pref, hi: hi, ch: ',')
        let rp: usize = SynthCore.findByte(src, from: comma, hi: hi, ch: ')')
        let q0: usize = SynthCore.findByte(src, from: rp, hi: hi, ch: '"')
        let q1: usize = q0 +% 1 < hi ? SynthCore.findByte(src, from: q0 +% 1, hi: hi, ch: '"') : hi
        if comma >= rp || rp >= q0 || q1 >= hi {
            return false
        }
        let tLo: usize = SynthCore.skipHorizWs(src, pos0: lo +% pref, hi: comma)
        let tHi: usize = SynthCore.trimEnd(src, lo: tLo, hi0: comma)
        let idx: u64 = ReflectTypes.parseIdxArg(src, lo0: comma +% 1, hi0: rp)
        ReflectTypes.nthMemberMatchesIn(src, src, tLo: tLo, tHi: tHi, wantIdx: idx, wLo: q0 +% 1, wHi: q1, isCase: isCase)
            || ReflectTypes.nthMemberMatchesIn(uni, src, tLo: tLo, tHi: tHi, wantIdx: idx, wLo: q0 +% 1, wHi: q1, isCase: isCase)
    }

    private static fun evalKindPredIn(_ src: Span<u8>, _ uni: Span<u8>, lo: usize, hi: usize, pref: usize, wantKind: u32) -> bool {
        let rp: usize = SynthCore.findByte(src, from: lo +% pref, hi: hi, ch: ')')
        if rp >= hi {
            return false
        }
        let nLo: usize = SynthCore.skipHorizWs(src, pos0: lo +% pref, hi: rp)
        let nHi: usize = SynthCore.trimEnd(src, lo: nLo, hi0: rp)
        var k: u32 = ReflectTypes.lookupTypeKindIn(src, src, nameLo: nLo, nameHi: nHi)
        if k == 0 {
            k = ReflectTypes.lookupTypeKindIn(uni, src, nameLo: nLo, nameHi: nHi)
        }
        wantKind == 9 ? (k == 1 || k == 3 || k == 4 || k == 6) : (k == wantKind)
    }

    /// Evaluates `reflect.{hasField,fieldName,caseName,isLinear,isActor,isValueType}` across `src` + `uni`.
    pub static fun evalObjectPredIn(_ src: Span<u8>, _ uni: Span<u8>, lo: usize, hi: usize, matched: inout Span<u32>) -> bool {
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.hasField(") {
            matched[0] = 1
            let comma: usize = SynthCore.findByte(src, from: lo +% 17, hi: hi, ch: ',')
            let q0: usize = SynthCore.findByte(src, from: comma, hi: hi, ch: '"')
            let q1: usize = q0 +% 1 < hi ? SynthCore.findByte(src, from: q0 +% 1, hi: hi, ch: '"') : hi
            if comma >= q0 || q1 >= hi {
                return false
            }
            let tLo: usize = SynthCore.skipHorizWs(src, pos0: lo +% 17, hi: comma)
            let tHi: usize = SynthCore.trimEnd(src, lo: tLo, hi0: comma)
            return ReflectTypes.typeHasFieldIn(src, src, tLo: tLo, tHi: tHi, fLo: q0 +% 1, fHi: q1)
                || ReflectTypes.typeHasFieldIn(uni, src, tLo: tLo, tHi: tHi, fLo: q0 +% 1, fHi: q1)
        }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.fieldName(") {
            matched[0] = 1
            return ReflectTypes.evalMemberNamePred(src, uni, lo: lo, hi: hi, pref: 18, isCase: false)
        }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.caseName(") {
            matched[0] = 1
            return ReflectTypes.evalMemberNamePred(src, uni, lo: lo, hi: hi, pref: 17, isCase: true)
        }
        ReflectTypes.evalKindObjPredIn(src, uni, lo: lo, hi: hi, &matched)
    }

    private static fun evalKindObjPredIn(_ src: Span<u8>, _ uni: Span<u8>, lo: usize, hi: usize, matched: inout Span<u32>) -> bool {
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.isLinear(") {
            matched[0] = 1
            return ReflectTypes.evalKindPredIn(src, uni, lo: lo, hi: hi, pref: 17, wantKind: 2)
        }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.isActor(") {
            matched[0] = 1
            return ReflectTypes.evalKindPredIn(src, uni, lo: lo, hi: hi, pref: 16, wantKind: 5)
        }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.isValueType(") {
            matched[0] = 1
            return ReflectTypes.evalKindPredIn(src, uni, lo: lo, hi: hi, pref: 20, wantKind: 9)
        }
        ReflectTraits.evalTraitPredIn(src, uni, lo: lo, hi: hi, &matched)
    }

    /// Single-buffer compatibility wrapper for `evalObjectPredIn`.
    pub static fun evalObjectPred(_ src: Span<u8>, lo: usize, hi: usize, matched: inout Span<u32>) -> bool {
        ReflectTypes.evalObjectPredIn(src, src, lo: lo, hi: hi, &matched)
    }
}

test "ReflectTypes resolves cross-module kinds, fieldCount, fieldName, caseCount & caseName" {
    let imported: Span<u8> = b"proven mod dep\npub linear struct Lease {\n    pub let fd: i32\n    pub let tag: u64\n}\npub enum Kind {\n    case alpha\n    case beta\n}\n"
    let caller: Span<u8> = b"Lease Kind fd tag alpha beta"
    expect(ReflectTypes.lookupTypeKindIn(imported, caller, nameLo: 0, nameHi: 5) == 2)
    expect(ReflectTypes.structFieldCountIn(imported, caller, nameLo: 0, nameHi: 5) == 2)
    expect(ReflectTypes.nthMemberMatchesIn(imported, caller, tLo: 0, tHi: 5, wantIdx: 0, wLo: 11, wHi: 13, isCase: false))
    expect(ReflectTypes.nthMemberMatchesIn(imported, caller, tLo: 0, tHi: 5, wantIdx: 1, wLo: 14, wHi: 17, isCase: false))
    expect(ReflectTypes.enumCaseCountIn(imported, caller, nameLo: 6, nameHi: 10) == 2)
    expect(ReflectTypes.nthMemberMatchesIn(imported, caller, tLo: 6, tHi: 10, wantIdx: 1, wLo: 24, wHi: 28, isCase: true))
}
