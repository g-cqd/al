/// Extended Compile-Time Type & Object-Model Reflection Queries (`proven mod`).
///
/// Powers Phase 34 `reflect.*` predicates inside `#assert(...)`:
/// - `reflect.sizeOf(T)` / `reflect.alignOf(T)` (scalars, `Span<T>`, `*T`, packed & value structs)
/// - `reflect.hasField(T, "fieldName")` (structural field-presence query)
/// - `reflect.caseCount(E)` (compile-time enum case count)
/// - `reflect.isLinear(T)` / `reflect.isActor(T)` / `reflect.isValueType(T)` (object-model classification)
proven mod compiler.verify.reflect_types

use compiler.emit.synth_core

/// Stateless compile-time type-kind, field-name, and enum-case reflection helper.
pub struct ReflectTypes {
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

    private static fun parseTypeDeclKind(_ src: Span<u8>, p: usize, le: usize, nameLo: usize, nameHi: usize) -> u32 {
        var q: usize = p
        if SynthCore.matchAt(src, at: q, hi: le, b"pub ") {
            q = SynthCore.skipHorizWs(src, pos0: q +% 4, hi: le)
        }
        var kind: u32 = 1 // 1=value struct, 2=linear struct, 3=local struct, 4=packed struct, 5=actor, 6=enum
        if SynthCore.matchAt(src, at: q, hi: le, b"linear ") {
            kind = 2
            q = SynthCore.skipHorizWs(src, pos0: q +% 7, hi: le)
        } else if SynthCore.matchAt(src, at: q, hi: le, b"local ") {
            kind = 3
            q = SynthCore.skipHorizWs(src, pos0: q +% 6, hi: le)
        } else if SynthCore.matchAt(src, at: q, hi: le, b"packed ") {
            kind = 4
            q = SynthCore.skipHorizWs(src, pos0: q +% 7, hi: le)
        }
        if SynthCore.matchAt(src, at: q, hi: le, b"struct ") {
            let ns: usize = SynthCore.skipHorizWs(src, pos0: q +% 7, hi: le)
            let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: le)
            return SynthCore.sliceEq(src, aLo: ns, aHi: ne, bLo: nameLo, bHi: nameHi) ? kind : 0
        }
        if SynthCore.matchAt(src, at: q, hi: le, b"actor ") {
            let ns: usize = SynthCore.skipHorizWs(src, pos0: q +% 6, hi: le)
            let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: le)
            return SynthCore.sliceEq(src, aLo: ns, aHi: ne, bLo: nameLo, bHi: nameHi) ? 5 : 0
        }
        if SynthCore.matchAt(src, at: q, hi: le, b"enum ") {
            let ns: usize = SynthCore.skipHorizWs(src, pos0: q +% 5, hi: le)
            let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: le)
            return SynthCore.sliceEq(src, aLo: ns, aHi: ne, bLo: nameLo, bHi: nameHi) ? 6 : 0
        }
        0
    }

    /// Classifies `T` in `src`: `0=not found, 1=struct, 2=linear struct, 3=local struct, 4=packed struct, 5=actor, 6=enum`.
    pub static fun lookupTypeKind(_ src: Span<u8>, nameLo: usize, nameHi: usize) -> u32 {
        var pos: usize = 0
        for pos < src.count limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            let k: u32 = ReflectTypes.parseTypeDeclKind(src, p: SynthCore.skipHorizWs(src, pos0: pos, hi: le), le: le, nameLo: nameLo, nameHi: nameHi)
            if k != 0 {
                return k
            }
            pos = le < src.count ? (le +% 1) : src.count
        }
        0
    }

    private static fun findTypeBodyOpen(_ src: Span<u8>, nameLo: usize, nameHi: usize, wantKind: u32) -> usize {
        var pos: usize = 0
        for pos < src.count limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            let k: u32 = ReflectTypes.parseTypeDeclKind(src, p: SynthCore.skipHorizWs(src, pos0: pos, hi: le), le: le, nameLo: nameLo, nameHi: nameHi)
            if k != 0 && (wantKind == 0 || k == wantKind) {
                let ob: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '{')
                return ob < src.count ? ob : 0
            }
            pos = le < src.count ? (le +% 1) : src.count
        }
        0
    }

    /// Returns the number of `case ` declarations in `enum <name>` (`0` if not found).
    pub static fun enumCaseCount(_ src: Span<u8>, nameLo: usize, nameHi: usize) -> u64 {
        let ob: usize = ReflectTypes.findTypeBodyOpen(src, nameLo: nameLo, nameHi: nameHi, wantKind: 6)
        if ob == 0 {
            return 0
        }
        var count: u64 = 0
        var depth: u32 = 1
        var pos: usize = ob +% 1
        for pos < src.count && depth > 0 limit 4096 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(src, pos0: pos, hi: le)
            if depth == 1 && SynthCore.matchAt(src, at: p, hi: le, b"case ") {
                count +%= 1
            }
            for k in pos..le {
                if src[k] == '{' {
                    depth +%= 1
                } else if src[k] == '}' && depth > 0 {
                    depth -%= 1
                }
            }
            pos = le < src.count ? (le +% 1) : src.count
        }
        count
    }

    private static fun lineDeclaresField(_ src: Span<u8>, p: usize, le: usize, fLo: usize, fHi: usize) -> bool {
        var q: usize = p
        if SynthCore.matchAt(src, at: q, hi: le, b"@") {
            let sp: usize = SynthCore.findByte(src, from: q, hi: le, ch: ' ')
            q = sp < le ? SynthCore.skipHorizWs(src, pos0: sp +% 1, hi: le) : le
        }
        if SynthCore.matchAt(src, at: q, hi: le, b"pub ") {
            q = SynthCore.skipHorizWs(src, pos0: q +% 4, hi: le)
        } else if SynthCore.matchAt(src, at: q, hi: le, b"private ") {
            q = SynthCore.skipHorizWs(src, pos0: q +% 8, hi: le)
        }
        if !SynthCore.matchAt(src, at: q, hi: le, b"let ") && !SynthCore.matchAt(src, at: q, hi: le, b"var ") {
            return false
        }
        let ns: usize = SynthCore.skipHorizWs(src, pos0: q +% 4, hi: le)
        let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: le)
        SynthCore.sliceEq(src, aLo: ns, aHi: ne, bLo: fLo, bHi: fHi)
    }

    /// Returns `true` iff `struct`/`actor` `<typeName>` declares a stored/computed field `<fieldName>`.
    pub static fun typeHasField(_ src: Span<u8>, tLo: usize, tHi: usize, fLo: usize, fHi: usize) -> bool {
        let ob: usize = ReflectTypes.findTypeBodyOpen(src, nameLo: tLo, nameHi: tHi, wantKind: 0)
        if ob == 0 {
            return false
        }
        var depth: u32 = 1
        var pos: usize = ob +% 1
        for pos < src.count && depth > 0 limit 4096 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            if depth == 1 && ReflectTypes.lineDeclaresField(src, p: SynthCore.skipHorizWs(src, pos0: pos, hi: le), le: le, fLo: fLo, fHi: fHi) {
                return true
            }
            for k in pos..le {
                if src[k] == '{' {
                    depth +%= 1
                } else if src[k] == '}' && depth > 0 {
                    depth -%= 1
                }
            }
            pos = le < src.count ? (le +% 1) : src.count
        }
        false
    }
    private static fun evalKindPred(_ src: Span<u8>, lo: usize, hi: usize, pref: usize, wantKind: u32) -> bool {
        let rp: usize = SynthCore.findByte(src, from: lo +% pref, hi: hi, ch: ')')
        if rp >= hi {
            return false
        }
        let k: u32 = ReflectTypes.lookupTypeKind(src, nameLo: SynthCore.skipHorizWs(src, pos0: lo +% pref, hi: rp), nameHi: SynthCore.trimEnd(src, lo: lo +% pref, hi0: rp))
        wantKind == 9 ? (k == 1 || k == 3 || k == 4 || k == 6) : (k == wantKind)
    }

    /// Evaluates `reflect.hasField`, `reflect.isLinear`, `reflect.isActor`, and `reflect.isValueType` (`matched[0]=1` when recognized).
    pub static fun evalObjectPred(_ src: Span<u8>, lo: usize, hi: usize, matched: inout Span<u32>) -> bool {
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.hasField(") {
            matched[0] = 1
            let comma: usize = SynthCore.findByte(src, from: lo +% 17, hi: hi, ch: ',')
            let q0: usize = SynthCore.findByte(src, from: comma, hi: hi, ch: '"')
            let q1: usize = q0 +% 1 < hi ? SynthCore.findByte(src, from: q0 +% 1, hi: hi, ch: '"') : hi
            return comma < q0 && q1 < hi && ReflectTypes.typeHasField(src, tLo: SynthCore.skipHorizWs(src, pos0: lo +% 17, hi: comma), tHi: SynthCore.trimEnd(src, lo: lo +% 17, hi0: comma), fLo: q0 +% 1, fHi: q1)
        }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.isLinear(") {
            matched[0] = 1
            return ReflectTypes.evalKindPred(src, lo: lo, hi: hi, pref: 17, wantKind: 2)
        }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.isActor(") {
            matched[0] = 1
            return ReflectTypes.evalKindPred(src, lo: lo, hi: hi, pref: 16, wantKind: 5)
        }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.isValueType(") {
            matched[0] = 1
            return ReflectTypes.evalKindPred(src, lo: lo, hi: hi, pref: 20, wantKind: 9)
        }
        false
    }
}

test "ReflectTypes resolves primitive sizes, type kinds (linear/actor/value), field presence & enum case counts" {
    expect(ReflectTypes.primitiveSize(b"u8", lo: 0, hi: 2) == 1 && ReflectTypes.primitiveSize(b"f64", lo: 0, hi: 3) == 8)
    expect(ReflectTypes.primitiveSize(b"Span<u8>", lo: 0, hi: 8) == 16 && ReflectTypes.primitiveAlign(b"Span<u8>", lo: 0, hi: 8) == 8)
    let src: Span<u8> = b"proven mod m\npub linear struct Lease { pub let fd: i32 }\npub actor Limiter { pub var tokens: u64 }\npub enum Kind { case a\n case b\n case c }\n"
    expect(ReflectTypes.lookupTypeKind(src, nameLo: 31, nameHi: 36) == 2)
    expect(ReflectTypes.lookupTypeKind(src, nameLo: 67, nameHi: 74) == 5)
    expect(ReflectTypes.enumCaseCount(src, nameLo: 108, nameHi: 112) == 3)
    expect(ReflectTypes.typeHasField(src, tLo: 31, tHi: 36, fLo: 47, fHi: 49))
}
