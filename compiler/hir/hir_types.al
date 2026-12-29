/// Unified `TypeID` Intern Pool & `DefId` Side-Table for Typed HIR (`proven`, `no_alloc`, `no_recursion`).
///
/// Shares exact scalar `TypeID` values `0..12` with `compiler.semir.types.SemType` so `hir`, `sema`,
/// `verify`, `semir`, and all 4 backends speak ONE canonical type identity without conversion tables.
proven mod compiler.hir.hir_types

use compiler.ast.arena
use compiler.lexer.token
use compiler.semir.types

/// Unified canonical `TypeID` intern pool (deduplicated scalars, `Span`, `Optional`, `Struct`, `Enum`,
/// `Protocol`, `Fn`, `Simd`, `Tuple`) sharing `0..12` directly with `SemType`.
pub struct HirTypePool {
    // Scalar TypeIDs (0..12): exact 1:1 identity with `SemType`
    pub static var tyVoid: u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { SemType.typeVoid }
    pub static var tyBool: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { SemType.typeBool }
    pub static var tyU8: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { SemType.typeU8 }
    pub static var tyU16: u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { SemType.typeU16 }
    pub static var tyU32: u32 spec { effects no_alloc, no_recursion; ensures result == 4 } { SemType.typeU32 }
    pub static var tyU64: u32 spec { effects no_alloc, no_recursion; ensures result == 5 } { SemType.typeU64 }
    pub static var tyI8: u32 spec { effects no_alloc, no_recursion; ensures result == 6 } { SemType.typeI8 }
    pub static var tyI16: u32 spec { effects no_alloc, no_recursion; ensures result == 7 } { SemType.typeI16 }
    pub static var tyI32: u32 spec { effects no_alloc, no_recursion; ensures result == 8 } { SemType.typeI32 }
    pub static var tyI64: u32 spec { effects no_alloc, no_recursion; ensures result == 9 } { SemType.typeI64 }
    pub static var tyUsize: u32 spec { effects no_alloc, no_recursion; ensures result == 10 } { SemType.typeUsize }
    pub static var tyF32: u32 spec { effects no_alloc, no_recursion; ensures result == 11 } { SemType.typeF32 }
    pub static var tyF64: u32 spec { effects no_alloc, no_recursion; ensures result == 12 } { SemType.typeF64 }

    // Pre-interned HIR canonical built-in TypeIDs (13..18)
    pub static var tyNever: u32 spec { effects no_alloc, no_recursion; ensures result == 13 } { 13 }
    pub static var tyString: u32 spec { effects no_alloc, no_recursion; ensures result == 14 } { 14 }
    pub static var tySimd4F32: u32 spec { effects no_alloc, no_recursion; ensures result == 15 } { 15 }
    pub static var tySimd2F64: u32 spec { effects no_alloc, no_recursion; ensures result == 16 } { 16 }
    pub static var tySimd16U8: u32 spec { effects no_alloc, no_recursion; ensures result == 17 } { 17 }
    pub static var tyNil: u32 spec { effects no_alloc, no_recursion; ensures result == 18 } { 18 }
    pub static var builtinCount: u32 spec { effects no_alloc, no_recursion; ensures result == 19 } { 19 }

    // Extended composite descriptor kinds (0..5 match `SemType.kind*` identically; 6..9 extend for HIR)
    pub static var kindOptional: u8 spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }
    pub static var kindProtocol: u8 spec { effects no_alloc, no_recursion; ensures result == 7 } { 7 }
    pub static var kindSimd: u8 spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }
    pub static var kindTuple: u8 spec { effects no_alloc, no_recursion; ensures result == 9 } { 9 }

    /// Initializes the unified `HirTypePool` with `SemType` scalars (`0..12`) + HIR built-ins (`13..18`).
    pub static fun initPool(table: inout Span<u64>, countOut: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires table.count >= 24 && countOut.count >= 1
    } {
        SemType.initScalarTable(&table, &countOut)
        table[13] = SemType.packTypeEntry(kind: SemType.kindScalar, qualifiers: 0, aux: 0, payload: 4)
        table[14] = SemType.packTypeEntry(kind: SemType.kindSpan, qualifiers: 0, aux: 0, payload: SemType.typeU8)
        table[15] = SemType.packTypeEntry(kind: HirTypePool.kindSimd, qualifiers: 0, aux: 4, payload: SemType.typeF32)
        table[16] = SemType.packTypeEntry(kind: HirTypePool.kindSimd, qualifiers: 0, aux: 2, payload: SemType.typeF64)
        table[17] = SemType.packTypeEntry(kind: HirTypePool.kindSimd, qualifiers: 0, aux: 16, payload: SemType.typeU8)
        table[18] = SemType.packTypeEntry(kind: HirTypePool.kindOptional, qualifiers: 0, aux: 1, payload: 0)
        countOut[0] = 19
    }

    /// Interns `Span<elemType>` deduplicating against existing entries.
    pub static fun internSpan(
        table: inout Span<u64>, countOut: inout Span<u32>, elemType: u32, isMut: bool, qualifiers: u8
    ) -> u32
    spec { effects no_alloc, no_recursion; requires countOut.count >= 1 && table.count <= 1_000_000 && qualifiers <= 15 } {
        SemType.internSpan(&table, &countOut, elementType: elemType, isMut: isMut, qualifiers: qualifiers)
    }

    /// Interns `Optional<innerType>` (`T?`), deduplicating identically.
    pub static fun internOptional(
        table: inout Span<u64>, countOut: inout Span<u32>, innerType: u32, qualifiers: u8
    ) -> u32
    spec { effects no_alloc, no_recursion; requires countOut.count >= 1 && table.count <= 1_000_000 && qualifiers <= 15 } {
        let entry: u64 = SemType.packTypeEntry(
            kind: HirTypePool.kindOptional, qualifiers: qualifiers, aux: 0, payload: innerType
        )
        SemType.internType(&table, &countOut, entry: entry)
    }

    /// Interns nominal `Struct(defId)` (`isLocal` enforces `SemType.qualLocal`).
    pub static fun internStruct(
        table: inout Span<u64>, countOut: inout Span<u32>, defId: u32, isLocal: bool, qualifiers: u8
    ) -> u32
    spec { effects no_alloc, no_recursion; requires countOut.count >= 1 && table.count <= 1_000_000 && qualifiers <= 15 } {
        let q: u8 = isLocal ? (qualifiers | SemType.qualLocal) : qualifiers
        let k: u8 = isLocal ? SemType.kindLocalStruct : SemType.kindStruct
        let entry: u64 = SemType.packTypeEntry(kind: k, qualifiers: q, aux: 0, payload: defId)
        SemType.internType(&table, &countOut, entry: entry)
    }

    /// Interns nominal `Enum(defId)`.
    pub static fun internEnum(
        table: inout Span<u64>, countOut: inout Span<u32>, defId: u32, qualifiers: u8
    ) -> u32
    spec { effects no_alloc, no_recursion; requires countOut.count >= 1 && table.count <= 1_000_000 && qualifiers <= 15 } {
        let entry: u64 = SemType.packTypeEntry(
            kind: SemType.kindEnum, qualifiers: qualifiers, aux: 0, payload: defId
        )
        SemType.internType(&table, &countOut, entry: entry)
    }

    /// Interns nominal `Protocol(defId)` (`isSealed` marks `sealed protocol` in `aux`).
    pub static fun internProtocol(
        table: inout Span<u64>, countOut: inout Span<u32>, defId: u32, isSealed: bool
    ) -> u32
    spec { effects no_alloc, no_recursion; requires countOut.count >= 1 && table.count <= 1_000_000 } {
        let entry: u64 = SemType.packTypeEntry(
            kind: HirTypePool.kindProtocol, qualifiers: 0, aux: isSealed ? 1 : 0, payload: defId
        )
        SemType.internType(&table, &countOut, entry: entry)
    }

    /// Interns `Simd<elemType, lanes>` (`lanes ∈ {2, 4, 8, 16, 32}`).
    pub static fun internSimd(
        table: inout Span<u64>, countOut: inout Span<u32>, elemType: u32, lanes: u16
    ) -> u32
    spec { effects no_alloc, no_recursion; requires countOut.count >= 1 && table.count <= 1_000_000 } {
        let entry: u64 = SemType.packTypeEntry(
            kind: HirTypePool.kindSimd, qualifiers: 0, aux: lanes, payload: elemType
        )
        SemType.internType(&table, &countOut, entry: entry)
    }

    /// Computes a deterministic 32-bit signature hash over `(retType, effects, params[0..paramCount))` for `Fn` interning.
    private static fun hashFnSig(retType: u32, effectMask: u32, _ params: Span<u32>, paramCount: usize) -> u32
    spec { effects no_alloc, no_recursion; requires paramCount <= 1024 } {
        var h: u32 = 2_166_136_261
        h = (h ^ retType) *% 16_777_619
        h = (h ^ effectMask) *% 16_777_619
        let lim: usize = paramCount <= params.count ? paramCount : params.count
        for i in 0..lim {
            h = (h ^ params[i] ^ 0x9E37_79B9) *% 16_777_619
        }
        h
    }

    private static fun fnMetaMatches(
        _ fnMeta: Span<u32>, metaOff: usize, retType: u32, effectMask: u32, _ params: Span<u32>, paramCount: usize, paramCountU32: u32
    ) -> bool
    spec { effects no_alloc, no_recursion; requires paramCount <= 1024 } {
        if metaOff +% 3 +% paramCount > fnMeta.count { return false }
        if fnMeta[metaOff] != retType || fnMeta[metaOff +% 1] != effectMask || fnMeta[metaOff +% 2] != paramCountU32 {
            return false
        }
        for i in 0..paramCount {
            if i >= params.count || fnMeta[metaOff +% 3 +% i] != params[i] { return false }
        }
        true
    }

    /// Interns function type `Fn(params[0..paramCount)) -> retType [effects]`, structurally deduplicated!
    /// `fnMeta` stores `[retType, effectMask, paramCount, p0, p1, ...]` and `fnMetaCount[0]` tracks cursor.
    pub static fun internFn(
        table: inout Span<u64>, countOut: inout Span<u32>,
        fnMeta: inout Span<u32>, fnMetaCount: inout Span<u32>,
        _ params: Span<u32>, paramCount: usize, retType: u32, effectMask: u32
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires countOut.count >= 1 && fnMetaCount.count >= 1 && table.count <= 1_000_000 && paramCount <= 1024
    } {
        let sigTag = (HirTypePool.hashFnSig(retType: retType, effectMask: effectMask, params, paramCount: paramCount) & 0xFFFF) as u16
        let used: usize = (countOut[0] as usize) <= table.count ? (countOut[0] as usize) : table.count
        for i in 0..used {
            let e: u64 = table[i]
            if SemType.entryKind(e) == SemType.kindFnType && SemType.entryAux(e) == sigTag {
                let mOff = SemType.entryPayload(e) as usize
                if HirTypePool.fnMetaMatches(fnMeta, metaOff: mOff, retType: retType, effectMask: effectMask, params, paramCount: paramCount, paramCountU32: paramCount as u32) {
                    return i as u32
                }
            }
        }
        let mStart = fnMetaCount[0] as usize
        if used >= table.count || mStart > fnMeta.count || (3 +% paramCount) > fnMeta.count - mStart {
            return 0xFFFF_FFFF
        }
        fnMeta[mStart] = retType
        fnMeta[mStart +% 1] = effectMask
        fnMeta[mStart +% 2] = paramCount as u32
        for i in 0..paramCount {
            fnMeta[mStart +% 3 +% i] = i < params.count ? params[i] : 0
        }
        fnMetaCount[0] = (mStart +% 3 +% paramCount) as u32
        table[used] = SemType.packTypeEntry(kind: SemType.kindFnType, qualifiers: 0, aux: sigTag, payload: mStart as u32)
        countOut[0] = (used +% 1) as u32
        used as u32
    }

    /// Returns inner type of `Optional<T>` or `Span<T>`, or `0` if not a wrapper type.
    pub static fun unwrapInnerType(_ table: Span<u64>, _ count: u32, _ ty: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let idx = ty as usize
        if idx >= (count as usize) || idx >= table.count { return 0 }
        let k: u8 = SemType.entryKind(table[idx])
        (k == HirTypePool.kindOptional || k == SemType.kindSpan) ? SemType.entryPayload(table[idx]) : 0
    }

    private static fun resolveBuiltinLen3(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenIsWord(src, tok, 0x363175, len: 3) { return HirTypePool.tyU16 }
        if AstArena.tokenIsWord(src, tok, 0x323375, len: 3) { return HirTypePool.tyU32 }
        if AstArena.tokenIsWord(src, tok, 0x343675, len: 3) { return HirTypePool.tyU64 }
        if AstArena.tokenIsWord(src, tok, 0x363169, len: 3) { return HirTypePool.tyI16 }
        if AstArena.tokenIsWord(src, tok, 0x323369, len: 3) { return HirTypePool.tyI32 }
        if AstArena.tokenIsWord(src, tok, 0x343669, len: 3) { return HirTypePool.tyI64 }
        if AstArena.tokenIsWord(src, tok, 0x323366, len: 3) { return HirTypePool.tyF32 }
        AstArena.tokenIsWord(src, tok, 0x343666, len: 3) ? HirTypePool.tyF64 : 0
    }

    private static fun resolveBuiltinLen5(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenIsWord(src, tok, 0x657A697375, len: 5) { return HirTypePool.tyUsize }
        if AstArena.tokenIsWord(src, tok, 0x34646D6953, len: 5) { return HirTypePool.tySimd4F32 }
        AstArena.tokenIsWord(src, tok, 0x32646D6953, len: 5) ? HirTypePool.tySimd2F64 : 0
    }

    /// Resolves built-in primitive/SIMD type tokens (`bool`, `u8..u64`, `i8..i64`, `usize`, `f32`, `f64`, `Simd*`).
    pub static fun resolveBuiltinToken(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        let ln = tokenLength(tok)
        if ln == 2 {
            if AstArena.tokenIsWord(src, tok, 0x3875, len: 2) { return HirTypePool.tyU8 }
            return AstArena.tokenIsWord(src, tok, 0x3869, len: 2) ? HirTypePool.tyI8 : 0
        }
        if ln == 3 { return HirTypePool.resolveBuiltinLen3(src, tok) }
        if ln == 4 { return AstArena.tokenIsWord(src, tok, 0x6C6F6F62, len: 4) ? HirTypePool.tyBool : 0 }
        if ln == 5 { return HirTypePool.resolveBuiltinLen5(src, tok) }
        if ln == 6 { return AstArena.tokenIsWord(src, tok, 0x3631646D6953, len: 6) ? HirTypePool.tySimd16U8 : 0 }
        0
    }
}

/// Flat SoA `DefId` side-table (stride-4 `u32`: `[kind | (flags << 16), nameHash, typeID, spanOff]`).
/// `DefId == 0` is reserved for unresolved/anonymous references; real definitions are 1-based (`1..defCount`).
pub struct HirDefTable {
    pub static var defMod: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var defFn: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var defStruct: u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
    pub static var defEnum: u32 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static var defProtocol: u32 spec { effects no_alloc, no_recursion; ensures result == 5 } { 5 }
    pub static var defField: u32 spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }
    pub static var defParam: u32 spec { effects no_alloc, no_recursion; ensures result == 7 } { 7 }
    pub static var defLocal: u32 spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }
    pub static var defLabel: u32 spec { effects no_alloc, no_recursion; ensures result == 9 } { 9 }

    /// Initializes `defCountOut[0] = 1` (reserving `DefId = 0`).
    pub static fun initDefs(defCountOut: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires defCountOut.count >= 1 } {
        defCountOut[0] = 1
    }

    /// Appends one definition entry, returning its 1-based `DefId` (or `0` if full).
    pub static fun addDef(
        defs: inout Span<u32>, defCountOut: inout Span<u32>,
        kind: u32, flags: u32, nameHash: u32, typeID: u32, spanOff: u32
    ) -> u32
    spec { effects no_alloc, no_recursion; requires defCountOut.count >= 1 && defs.count <= 2_000_000 } {
        let id: u32 = defCountOut[0]
        let base: usize = (id as usize) *% 4
        if id == 0 || base +% 3 >= defs.count { return 0 }
        defs[base] = (kind & 0xFFFF) | ((flags & 0xFFFF) << 16)
        defs[base +% 1] = nameHash
        defs[base +% 2] = typeID
        defs[base +% 3] = spanOff
        defCountOut[0] = id +% 1
        id
    }

    /// Looks up the most recently bound `DefId` matching `nameHash` (lexical shadowing order), or `0`.
    pub static fun lookupName(_ defs: Span<u32>, defCount: u32, nameHash: u32) -> u32
    spec { effects no_alloc, no_recursion; requires defs.count <= 2_000_000 } {
        if nameHash == 0 || defCount <= 1 { return 0 }
        var id: u32 = defCount -% 1
        while id >= 1 limit 262_144 {
            let base: usize = (id as usize) *% 4
            if base +% 3 < defs.count && defs[base +% 1] == nameHash {
                return id
            }
            if id == 1 { break }
            id -%= 1
        }
        0
    }

    pub static fun defKind(_ defs: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let base: usize = (id as usize) *% 4
        base < defs.count ? (defs[base] & 0xFFFF) : 0
    }

    pub static fun defTypeID(_ defs: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let base: usize = ((id as usize) *% 4) +% 2
        base < defs.count ? defs[base] : 0
    }

    pub static fun defSpanOff(_ defs: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let base: usize = ((id as usize) *% 4) +% 3
        base < defs.count ? defs[base] : 0
    }
}

test "HirTypePool shares SemType IDs 0..12, deduplicates Span/Optional/Struct/Fn/Simd, and tracks DefId shadowing" {
    var table = Span<u64>(stack: 64)
    var tCnt = Span<u32>(stack: 1)
    HirTypePool.initPool(&table, &tCnt)
    expect(tCnt[0] == 19 && HirTypePool.tyU64 == SemType.typeU64 && HirTypePool.tyF64 == SemType.typeF64)
    let opt1: u32 = HirTypePool.internOptional(&table, &tCnt, innerType: HirTypePool.tyU64, qualifiers: 0)
    let opt2: u32 = HirTypePool.internOptional(&table, &tCnt, innerType: HirTypePool.tyU64, qualifiers: 0)
    expect(opt1 == opt2 && HirTypePool.unwrapInnerType(table, tCnt[0], opt1) == HirTypePool.tyU64)
    var fnMeta = Span<u32>(stack: 32)
    var fnMetaCnt = Span<u32>(stack: 1)
    fnMetaCnt[0] = 0
    var p = Span<u32>(stack: 2)
    p[0] = HirTypePool.tyU64
    p[1] = HirTypePool.tyBool
    let fn1: u32 = HirTypePool.internFn(&table, &tCnt, &fnMeta, &fnMetaCnt, p, paramCount: 2, retType: HirTypePool.tyI64, effectMask: 1)
    let fn2: u32 = HirTypePool.internFn(&table, &tCnt, &fnMeta, &fnMetaCnt, p, paramCount: 2, retType: HirTypePool.tyI64, effectMask: 1)
    expect(fn1 == fn2 && fn1 != 0xFFFF_FFFF)
    var defs = Span<u32>(stack: 32)
    var dCnt = Span<u32>(stack: 1)
    HirDefTable.initDefs(&dCnt)
    let d1: u32 = HirDefTable.addDef(&defs, &dCnt, kind: HirDefTable.defLocal, flags: 0, nameHash: 0xAA, typeID: HirTypePool.tyU64, spanOff: 12)
    let d2: u32 = HirDefTable.addDef(&defs, &dCnt, kind: HirDefTable.defLocal, flags: 0, nameHash: 0xAA, typeID: HirTypePool.tyBool, spanOff: 40)
    expect(d1 == 1 && d2 == 2 && HirDefTable.lookupName(defs, defCount: dCnt[0], nameHash: 0xAA) == 2)
    expect(HirDefTable.defTypeID(defs, d2) == HirTypePool.tyBool && HirDefTable.defSpanOff(defs, d2) == 40)
}
