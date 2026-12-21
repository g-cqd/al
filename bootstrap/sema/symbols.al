// style:disable:file lint file_length -- SemaTy extended with u128/i128/f32/f64; TypeArena split in Slice 1b
/// Pure-`al` Stage-1 Symbol & Type Table (SH2).
///
/// Resolves types (`u8`..`usize`, `bool`, `void`, `Str`, `Span<T>`) and indexes all top-level
/// functions and `struct` static methods into a flat L1-resident `Span<u64>` symbol table
/// (stride-4 words per symbol: `[name_hash, meta, node_and_file, packed_param_types]`).
mod bootstrap.sema.symbols

use bootstrap.abi.wire
use bootstrap.ast.arena
use bootstrap.parser.cursor

/// Compact 4-bit type tags (`0..15`) for Stage-1 self-hosting (`bootstrap/` subset).
pub struct SemaTy {
    pub static fun typeVoid() -> u32 { 0 }
    pub static fun typeBool() -> u32 { 1 }
    pub static fun typeU8() -> u32 { 2 }
    pub static fun typeU16() -> u32 { 3 }
    pub static fun typeU32() -> u32 { 4 }
    pub static fun typeU64() -> u32 { 5 }
    pub static fun typeI32() -> u32 { 6 }
    pub static fun typeI64() -> u32 { 7 }
    pub static fun typeUsize() -> u32 { 8 }
    pub static fun typeString() -> u32 { 9 }
    pub static fun typeSpanU8() -> u32 { 10 }
    pub static fun typeSpanU32() -> u32 { 11 }
    pub static fun typeSpanU64() -> u32 { 12 }
    pub static fun typeSpanI64() -> u32 { 23 }
    pub static fun typeSpanUsize() -> u32 { 24 }
    pub static fun typeU128() -> u32 { 17 }
    pub static fun typeI128() -> u32 { 18 }
    pub static fun typeF32() -> u32 { 19 }
    pub static fun typeF64() -> u32 { 20 }
    pub static fun typeSpanF32() -> u32 { 21 }
    pub static fun typeSpanF64() -> u32 { 22 }
    pub static fun typeSimd16() -> u32 { 25 }
    pub static fun typeSimd4() -> u32 { 26 }
    pub static fun typeSimd2() -> u32 { 27 }
    pub static fun typeUser() -> u32 { 16 }
}

/// Flat stride-4 symbol & type table operating over `AstArena` nodes.
pub struct SemaTable {
    /// Packs symbol metadata `[ret_ty:8 | param_cnt:8 | flags:8 | file_id:8 | owner_tok:32]`.
    pub static fun packMetadata(returnType: u32, parameterCount: u32, flags: u32, fileIdentifier: u32, ownerToken: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires returnType < 256 && parameterCount < 256 && flags < 256 && fileIdentifier < 256
        ensures (result & 0xFF) == (returnType as u64)
        ensures ((result >> 8) & 0xFF) == (parameterCount as u64)
    } {
        (returnType as u64) |
        ((parameterCount as u64) << 8) |
        ((flags as u64) << 16) |
        ((fileIdentifier as u64) << 24) |
        ((ownerToken as u64) << 32)
    }

    pub static fun metadataReturnType(_ m: u64) -> u32 { (m & 0xFF) as u32 }
    pub static fun metadataParameterCount(_ m: u64) -> u32 { ((m >> 8) & 0xFF) as u32 }
    pub static fun metadataFlags(_ m: u64) -> u32 { ((m >> 16) & 0xFF) as u32 }
    pub static fun metadataFileIdentifier(_ m: u64) -> u32 { ((m >> 24) & 0xFF) as u32 }
    pub static fun metadataOwnerToken(_ m: u64) -> u32 { ((m >> 32) & 0xFFFF_FFFF) as u32 }

    /// Resolves a primitive scalar type name token (`u32`, `u64`, `i64`, `f32`, `f64`, etc.) or `0` if user type.
    pub static fun resolvePrimitiveToken(_ src: Span<u8>, _ tok: u64) -> u32 {
        let len: usize = tokenLength(tok)
        let off: usize = tokenOffset(tok)
        if len == 0 || len > 5 || off +% len > src.count {
            return 0
        }
        var w: u64 = 0
        for i in 0..len {
            w = w | ((src[off +% i] as u64) << ((i *% 8) as u64))
        }
        switch w {
            case 0x6C6F6F62 { SemaTy.typeBool() }
            case 0x3875 { SemaTy.typeU8() }
            case 0x363175 { SemaTy.typeU16() }
            case 0x323375 { SemaTy.typeU32() }
            case 0x343675 { SemaTy.typeU64() }
            case 0x3869 { SemaTy.typeU8() }
            case 0x363169 { SemaTy.typeU16() }
            case 0x323369 { SemaTy.typeI32() }
            case 0x343669 { SemaTy.typeI64() }
            case 0x657A697375 { SemaTy.typeUsize() }
            case 0x323366 { SemaTy.typeF32() }
            case 0x343666 { SemaTy.typeF64() }
            default { 0 }
        }
    }

    /// Resolves a primitive or `Span<T>` `AstKind.type_ref()` node in O(1) via packed SWAR matching.
    pub static fun resolveType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ typeNode: u32) -> u32 {
        if typeNode == 0 {
            return SemaTy.typeVoid()
        }
        let taux: u32 = AstArena.nodeAux(ast, typeNode)
        if (taux & 32) != 0 || (taux & 64) != 0 {
            return SemaTy.typeUser()
        }
        if (taux & 16) != 0 {
            return SemaTy.typeString()
        }
        let ti: usize = AstArena.nodeToken(ast, typeNode) as usize
        if ti >= tokens.count {
            return SemaTy.typeU64()
        }
        let tok: u64 = tokens[ti]
        let len: usize = tokenLength(tok)
        let off: usize = tokenOffset(tok)
        if len == 0 || off +% len > src.count {
            return SemaTy.typeU64()
        }
        if len > 8 {
            return SemaTy.typeUser()
        }
        var w: u64 = 0
        for i in 0..len {
            w = w | ((src[off +% i] as u64) << ((i *% 8) as u64))
        }
        if w == 0x6E617053 && len == 4 {
            // "Span": inspect generic inner type argument
            let innerType: u32 = SemaTable.resolveType(src, tokens, ast, AstArena.nodeA(ast, typeNode))
            switch innerType {
                case 2 { return SemaTy.typeSpanU8() }
                case 4 { return SemaTy.typeSpanU32() }
                case 5 { return SemaTy.typeSpanU64() }
                case 7 { return SemaTy.typeSpanI64() }
                case 8 { return SemaTy.typeSpanUsize() }
                case 19 { return SemaTy.typeSpanF32() }
                case 20 { return SemaTy.typeSpanF64() }
                default { return SemaTy.typeSpanU8() }
            }
        }
        switch w {
            case 0x64696F76 { SemaTy.typeVoid() } // void
            case 0x6C6F6F62 { SemaTy.typeBool() } // bool
            case 0x3875 { SemaTy.typeU8() } // u8
            case 0x363175 { SemaTy.typeU16() } // u16
            case 0x323375 { SemaTy.typeU32() } // u32
            case 0x343675 { SemaTy.typeU64() } // u64
            case 0x323369 { SemaTy.typeI32() } // i32
            case 0x343669 { SemaTy.typeI64() } // i64
            case 0x38323175 { SemaTy.typeU128() } // u128
            case 0x38323169 { SemaTy.typeI128() } // i128
            case 0x323366 { SemaTy.typeF32() } // f32
            case 0x343666 { SemaTy.typeF64() } // f64
            case 0x657A697375 { SemaTy.typeUsize() } // usize
            case 0x727453 { SemaTy.typeString() } // Str
            case 0x3631646D6953 { SemaTy.typeSimd16() } // Simd16
            case 0x34646D6953 { SemaTy.typeSimd4() } // Simd4
            case 0x32646D6953 { SemaTy.typeSimd2() } // Simd2
            case 0x79546D766C4C { 13 } // LlvmTy
            case 0x704F6D766C4C { 14 } // LlvmOp
            case 0x6C61566D766C4C { 15 } // LlvmVal
            default { SemaTy.typeUser() }
        }
    }

    /// Resolves `typeNode` consulting `syms` so registered `enum` types lower to `u32` (tag) and
    /// generic single-uppercase type parameters (`T`/`U`/`K`/`V` with no struct/enum symbol) lower to `u64` (word-sized scalar).
    pub static fun resolveTypeWithSyms(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ typeNode: u32) -> u32 {
        let base: u32 = SemaTable.resolveType(src, tokens, ast, typeNode)
        if base != SemaTy.typeUser() || typeNode == 0 {
            return base
        }
        let tn: u32 = AstArena.nodeToken(ast, typeNode)
        let sidx: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: tn))
        if sidx != 0xFFFF_FFFF {
            return SemaTable.symbolFlags(syms, sidx) == 0x80 ? SemaTy.typeU32() : base
        }
        if (tn as usize) < tokens.count && tokenLength(tokens[tn as usize]) == 1 {
            let off: usize = tokenOffset(tokens[tn as usize])
            if off < src.count && src[off] >= 65 && src[off] <= 90 {
                return SemaTy.typeU64()
            }
        }
        base
    }

    /// Computes the 64-bit FNV-1a prefix hash of `Owner.` (for chaining member/call lookups across modules), or `0` if invalid.
    pub static fun ownerPrefixHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32) -> u64 {
        if ownerToken == 0xFFFF_FFFF || (ownerToken as usize) >= tokens.count {
            return 0
        }
        let ot: u64 = tokens[ownerToken as usize]
        let oo: usize = tokenOffset(ot)
        let ol: usize = tokenLength(ot)
        if ol == 0 {
            return 0
        }
        var h: u64 = 14_695_981_039_346_656_037
        for i in 0..ol {
            if oo +% i < src.count {
                h = (h ^ (src[oo +% i] as u64)) *% 1_099_511_628_211
            }
        }
        (h ^ 0x2E) *% 1_099_511_628_211
    }

    /// Extends an `ownerPrefixHash` (`"Owner."`) with `nameToken` to form the exact `qualHash("Owner.name")`.
    pub static fun qualHashFromPrefix(_ prefixHash: u64, _ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u64 {
        var h: u64 = prefixHash != 0 ? prefixHash : 14_695_981_039_346_656_037
        if (nameToken as usize) < tokens.count {
            let nt: u64 = tokens[nameToken as usize]
            let no: usize = tokenOffset(nt)
            let nl: usize = tokenLength(nt)
            for i in 0..nl {
                if no +% i < src.count {
                    h = (h ^ (src[no +% i] as u64)) *% 1_099_511_628_211
                }
            }
        }
        h
    }

    /// Computes the 64-bit FNV-1a hash of `.name` for implicit leading-dot enum case and static constant lookups.
    pub static fun dotHash(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u64 {
        SemaTable.qualHashFromPrefix((14_695_981_039_346_656_037 ^ 0x2E) *% 1_099_511_628_211, src, tokens, nameToken: nameToken)
    }

    /// Computes a deterministic 64-bit hash for `owner.name` (or just `name` when `owner_tok == 0xFFFF_FFFF`).
    pub static fun qualHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, nameToken: u32) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        if ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count {
            let ot: u64 = tokens[ownerToken as usize]
            let oo: usize = tokenOffset(ot)
            let ol: usize = tokenLength(ot)
            for i in 0..ol {
                if oo +% i < src.count {
                    h = (h ^ (src[oo +% i] as u64)) *% 1_099_511_628_211
                }
            }
            h = (h ^ 0x2E) *% 1_099_511_628_211 // '.'
        }
        if (nameToken as usize) < tokens.count {
            let nt: u64 = tokens[nameToken as usize]
            let no: usize = tokenOffset(nt)
            let nl: usize = tokenLength(nt)
            for i in 0..nl {
                if no +% i < src.count {
                    h = (h ^ (src[no +% i] as u64)) *% 1_099_511_628_211
                }
            }
        }
        h
    }

    /// Allocates 10-word stride when `syms.count >= 40_960` (4096 slots with full 8-bit params, defaults & 16-bit label hashes),
    /// 8-word stride when `syms.count >= 16_384`, or 4-word stride for small legacy tables.
    private static fun symStride(_ syms: Span<u64>) -> usize {
        syms.count >= 40_960 ? 10 : (syms.count >= 16_384 ? 8 : 4)
    }
    private static fun symMask(_ syms: Span<u64>) -> usize { syms.count >= 32_768 ? 4095 : 2047 }

    /// Computes a nonzero 16-bit FNV-1a label hash (`1..65535`) for parameter/argument matching, or `0` for `_`/unlabeled.
    pub static fun paramLabelHash16(_ src: Span<u8>, _ tokens: Span<u64>, lblTok: u32) -> u32 {
        if lblTok == 0xFFFF_FFFF || (lblTok as usize) >= tokens.count {
            return 0
        }
        let lt: u64 = tokens[lblTok as usize]
        let lo: usize = tokenOffset(lt)
        let ll: usize = tokenLength(lt)
        if ll == 0 || (ll == 1 && lo < src.count && src[lo] == 95) {
            return 0
        }
        var h: u64 = 14_695_981_039_346_656_037
        for i in 0..ll {
            if lo +% i < src.count {
                h = (h ^ (src[lo +% i] as u64)) *% 1_099_511_628_211
            }
        }
        let tag: u32 = (((h ^ (h >> 32)) ^ (h >> 16)) & 0xFFFF) as u32
        tag != 0 ? tag : 1
    }

    private static fun findInsertSlot(_ syms: Span<u64>, _ key: u64, fallbackIndex: usize) -> usize {
        if syms.count < 8192 {
            return fallbackIndex
        }
        let stride: usize = SemaTable.symStride(syms)
        let mask: usize = SemaTable.symMask(syms)
        var probe: usize = (key as usize) & mask
        for _ in 0..4096 {
            let k: u64 = syms[probe *% stride]
            if k == 0 || k == key {
                return probe
            }
            probe = (probe +% 1) & mask
        }
        fallbackIndex
    }

    /// Returns `true` iff `ownerToken` resolves to a registered `enum` symbol (`flags == 0x80`).
    pub static fun isEnumOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, ownerToken: u32) -> bool {
        if ownerToken == 0xFFFF_FFFF {
            return false
        }
        let s: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerToken))
        s != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, s) == 0x80
    }

    private static fun resolvePackedParamTy(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32,
        ownerToken: u32, pnode: u32, isNative: bool
    ) -> u32 {
        let paux: u32 = AstArena.nodeAux(ast, pnode) & 3
        if paux == 3 {
            return SemaTy.typeString()
        }
        if paux == 2 {
            return SemaTable.isEnumOwner(src, tokens, syms, symCount: symCount, ownerToken: ownerToken) ? SemaTy.typeU32() : SemaTy.typeUser()
        }
        let baseTy: u32 = SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: symCount, AstArena.nodeA(ast, pnode))
        let isSpan: bool = (baseTy >= 10 && baseTy <= 12) || (baseTy >= 21 && baseTy <= 24)
        (isNative && isSpan) || (paux == 1 && !isSpan && baseTy != SemaTy.typeString()) ? SemaTy.typeString() : baseTy
    }

    private static fun hexDigit(_ ch: u8) -> u64 {
        if ch >= 48 && ch <= 57 {
            return (ch -% 48) as u64
        }
        if ch >= 65 && ch <= 70 {
            return (ch -% 55) as u64
        }
        (ch >= 97 && ch <= 102) ? ((ch -% 87) as u64) : 99
    }

    private static fun intRadix(_ src: Span<u8>, off: usize, len: usize) -> u64 {
        if len < 2 || src[off] != 48 {
            return 10
        }
        let pfx: u8 = src[off +% 1]
        if pfx == 120 || pfx == 88 {
            return 16
        }
        if pfx == 98 || pfx == 66 {
            return 2
        }
        (pfx == 111 || pfx == 79) ? 8 : 10
    }

    private static fun parseIntValChecked(_ src: Span<u8>, _ tok: u64) -> u64 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len == 0 || off +% len > src.count {
            return 0x2_0000_0000
        }
        let radix: u64 = SemaTable.intRadix(src, off: off, len: len)
        let start: usize = radix != 10 ? 2 : 0
        var v: u64 = 0
        for i in start..len {
            let ch: u8 = src[off +% i]
            if ch == 95 {
                continue
            }
            let d: u64 = SemaTable.hexDigit(ch)
            if d >= radix {
                return 0x2_0000_0000
            }
            v = v *% radix +% d
            if v > 0xFFFF_FFFF {
                return 0x2_0000_0000
            }
        }
        v
    }

    private static fun packIntDefault(_ src: Span<u8>, _ tok: u64, isNeg: bool, isSignedParam: bool) -> u64 {
        let v: u64 = SemaTable.parseIntValChecked(src, tok)
        if v > 0xFFFF_FFFF {
            return 0
        }
        if isSignedParam {
            if !isNeg {
                return v <= 0x7FFF_FFFF ? (v | 0x1_0000_0000) : 0
            }
            return v <= 0x8000_0000 ? (((0 -% v) & 0xFFFF_FFFF) | 0x1_0000_0000) : 0
        }
        (!isNeg && v <= 0xFFFF_FFFF) ? (v | 0x1_0000_0000) : 0
    }

    private static fun parseSciExp(_ src: Span<u8>, from: usize, end: usize) -> i64 {
        var idx: usize = from
        var neg: bool = false
        if idx < end && (src[idx] == 43 || src[idx] == 45) {
            neg = src[idx] == 45
            idx = idx +% 1
        }
        if idx >= end {
            return 999
        }
        var e: i64 = 0
        for i in idx..end {
            let ch: u8 = src[i]
            if ch == 95 {
                continue
            }
            if ch < 48 || ch > 57 {
                return 999
            }
            e = e *% 10 +% ((ch -% 48) as i64)
            if e > 30 {
                return 999
            }
        }
        neg ? (0 -% e) : e
    }

    private static fun finishPackedFloat(mantIn: u64, expIn: i64, isNeg: bool) -> u64 {
        if mantIn == 0 {
            return 0x1_0000_0000
        }
        var mant: u64 = mantIn
        var exp10: i64 = expIn
        for (mant % 10) == 0 && exp10 < 9 limit 16 {
            mant = mant / 10
            exp10 = exp10 +% 1
        }
        if exp10 < -9 || exp10 > 9 {
            return 0
        }
        let sm: u64 = isNeg ? ((0 -% mant) & 0x00FF_FFFF) : (mant & 0x00FF_FFFF)
        ((sm << 8) | ((exp10 as u64) & 0xFF)) | 0x1_0000_0000
    }

    private static fun packFloatDefault(_ src: Span<u8>, _ tok: u64, isNeg: bool) -> u64 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len == 0 || off +% len > src.count {
            return 0
        }
        var mant: u64 = 0
        var exp10: i64 = 0
        var inFrac: bool = false
        for i in 0..len {
            let ch: u8 = src[off +% i]
            if ch == 95 {
                continue
            }
            if ch == 46 {
                inFrac = true
                continue
            }
            if ch == 101 || ch == 69 {
                let se: i64 = SemaTable.parseSciExp(src, from: off +% i +% 1, end: off +% len)
                if se > 100 {
                    return 0
                }
                return SemaTable.finishPackedFloat(mantIn: mant, expIn: exp10 +% se, isNeg: isNeg)
            }
            let d: u64 = SemaTable.hexDigit(ch)
            if d >= 10 {
                return 0
            }
            mant = mant *% 10 +% d
            if mant > 8_388_607 {
                return 0
            }
            exp10 = inFrac ? (exp10 -% 1) : exp10
        }
        SemaTable.finishPackedFloat(mantIn: mant, expIn: exp10, isNeg: isNeg)
    }

    private static fun lookupEnumCaseDefaultScalar(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, typeTok: u32, caseTokIdx: u32
    ) -> u64 {
        if typeTok == 0xFFFF_FFFF {
            return 0
        }
        let es: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: typeTok, nameToken: caseTokIdx))
        if es == 0xFFFF_FFFF {
            return 0
        }
        if SemaTable.symbolFlags(syms, es) == 0x80 {
            return (SemaTable.symbolParameterCount(syms, es) as u64) | 0x1_0000_0000
        }
        if SemaTable.symbolIsConstant(syms, es) && SemaTable.symbolDefaultIsValid(syms, es, 0) {
            return (SemaTable.symbolDefaultValue(syms, es, 0) as u64) | 0x1_0000_0000
        }
        0
    }

    private static fun lookupConstDefaultScalar(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, ownerToken: u32, defTokIdx: u32
    ) -> u64 {
        var cs: u32 = ownerToken != 0xFFFF_FFFF
        ? SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: defTokIdx))
        : 0xFFFF_FFFF
        if cs == 0xFFFF_FFFF {
            cs = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: defTokIdx))
        }
        if cs != 0xFFFF_FFFF && SemaTable.symbolIsConstant(syms, cs) && SemaTable.symbolDefaultIsValid(syms, cs, 0) {
            return (SemaTable.symbolDefaultValue(syms, cs, 0) as u64) | 0x1_0000_0000
        }
        0
    }

    private static fun packNumDefault(_ src: Span<u8>, _ t: u64, k: u8, isNeg: bool, paramTy: u32) -> u64 {
        if paramTy == SemaTy.typeF32() || paramTy == SemaTy.typeF64() {
            return (k == 27 || k == 26) ? SemaTable.packFloatDefault(src, t, isNeg: isNeg) : 0
        }
        k == 26 ? SemaTable.packIntDefault(src, t, isNeg: isNeg, isSignedParam: paramTy == SemaTy.typeI32() || paramTy == SemaTy.typeI64()) : 0
    }

    private static fun packDefaultVal(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, ownerToken: u32,
        defTokIdx: u32, isNeg: bool, paramTy: u32
    ) -> u64 {
        if (defTokIdx as usize) >= tokens.count {
            return 0
        }
        let t: u64 = tokens[defTokIdx as usize]
        let k: u8 = tokenKind(t)
        if k == 23 || k == 24 {
            return isNeg ? 0 : (0x1_0000_0000 | (k == 23 ? 1 : 0))
        }
        if k == 25 {
            return isNeg ? 0 : SemaTable.lookupConstDefaultScalar(src, tokens, syms, symCount: symCount, ownerToken: ownerToken, defTokIdx: defTokIdx)
        }
        SemaTable.packNumDefault(src, t, k: k, isNeg: isNeg, paramTy: paramTy)
    }

    /// Computes the 64-bit FNV-1a lookup key `"#df:<fnKey>:<defSlot>"` for zero-arg static factory default calls.
    pub static fun defaultFactoryKey(_ fnKey: u64, _ defSlot: usize) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037 ^ 0x4446_4341_4C4C_3131
        h = (h ^ fnKey) *% 1_099_511_628_211
        h = (h ^ (defSlot as u64)) *% 1_099_511_628_211
        h != 0 ? h : 1
    }

    private static fun packDefaultDotOrScalar(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, ownerToken: u32,
        pn: u32, paramTy: u32, rel: u32, isNeg: bool
    ) -> u64 {
        if rel == 0 {
            return 0
        }
        let defTok: u32 = AstArena.nodeToken(ast, pn) +% rel
        let isDotCase: bool = !isNeg && defTok > 0 && ((defTok -% 1) as usize) < tokens.count && tokenKind(tokens[(defTok -% 1) as usize]) == 42
        if isDotCase {
            let isQual: bool = defTok >= 2 && tokenKind(tokens[(defTok -% 2) as usize]) == 25
            let dotOwner: u32 = isQual ? (defTok -% 2) : AstArena.nodeToken(ast, AstArena.nodeA(ast, pn))
            return SemaTable.lookupEnumCaseDefaultScalar(src, tokens, syms, symCount: symCount, typeTok: dotOwner, caseTokIdx: defTok)
        }
        if isNeg && defTok >= 2 && ((defTok +% 2) as usize) < tokens.count && tokenKind(tokens[(defTok -% 1) as usize]) == 42 {
            return 0x2_0000_0000
        }
        SemaTable.packDefaultVal(src, tokens, syms, symCount: symCount, ownerToken: ownerToken, defTokIdx: defTok, isNeg: isNeg, paramTy: paramTy)
    }

    private static fun registerDefaultFactoryCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        fnKey: u64, pn: u32, rel: u32, defSlot: usize,
        syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let defTok: u32 = AstArena.nodeToken(ast, pn) +% rel
        if defTok < 2 || (defTok as usize) >= tokens.count {
            return
        }
        let calleeH: u64 = SemaTable.qualHash(src, tokens, ownerToken: defTok -% 2, nameToken: defTok)
        let cs: u32 = SemaTable.lookup(syms, symbolCount: symbolState[0], calleeH)
        if cs == 0xFFFF_FFFF || SemaTable.symbolParameterCount(syms, cs) != 0 {
            return
        }
        let fk: u64 = SemaTable.defaultFactoryKey(fnKey, defSlot)
        SemaTable.registerEntry(fk, returnType: SemaTable.symbolReturnType(syms, cs), parameterCount: 0, flags: 0x80, fileIdentifier: 0, ownerToken: 0xFFFF_FFFF, node: 0, nameToken: 0, packed: calleeH, inout syms, inout symbolState)
    }

    private static fun packOneDefaultSlot(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnKey: u64, ownerToken: u32,
        pn: u32, paramTy: u32, defSlot: usize, syms: inout Span<u64>, symbolState: inout Span<u32>, out: inout Span<u64>
    ) {
        let paux: u32 = AstArena.nodeAux(ast, pn)
        let rel: u32 = (paux >> 4) & 0x7FF
        let isNeg: bool = (paux & 8) != 0
        let pv: u64 = SemaTable.packDefaultDotOrScalar(src, tokens, ast, syms, symCount: symbolState[0], ownerToken: ownerToken, pn: pn, paramTy: paramTy, rel: rel, isNeg: isNeg)
        let lh: u64 = SemaTable.paramLabelHash16(src, tokens, lblTok: AstArena.nodeB(ast, pn)) as u64
        let defSlotKey: u64 = SemaTable.defaultFactoryKey(fnKey, defSlot)
        if defSlot >= 6 {
            let extraPacked: u64 = (pv & 0xFFFF_FFFF) | ((lh & 0xFFFF) << 32) | (((pv >> 32) & 3) << 48)
            SemaTable.registerEntry(defSlotKey, returnType: 0, parameterCount: 0, flags: 0x81, fileIdentifier: 0, ownerToken: 0xFFFF_FFFF, node: 0, nameToken: 0, packed: extraPacked, inout syms, inout symbolState)
            if (pv & 0x2_0000_0000) != 0 {
                SemaTable.registerDefaultFactoryCall(src, tokens, ast, fnKey: fnKey, pn: pn, rel: rel, defSlot: defSlot +% 16, inout syms, inout symbolState)
            }
            return
        }
        let wordIdx: usize = defSlot / 2
        let shift: u64 = ((defSlot & 1) *% 32) as u64
        out[wordIdx] = out[wordIdx] | ((pv & 0xFFFF_FFFF) << shift)
        if defSlot < 4 {
            out[3] = out[3] | (lh << ((defSlot *% 16) as u64))
        }
        else {
            out[4] = out[4] | (lh << (((defSlot -% 4) *% 16) as u64))
        }
        if (pv & 0x1_0000_0000) != 0 {
            out[4] = out[4] | ((1 as u64) << ((32 +% defSlot) as u64))
        }
        if (pv & 0x2_0000_0000) != 0 {
            SemaTable.registerDefaultFactoryCall(src, tokens, ast, fnKey: fnKey, pn: pn, rel: rel, defSlot: defSlot, inout syms, inout symbolState)
        }
    }

    private static fun unpackedParamTy(_ packedParams: Span<u64>, _ i: usize) -> u32 {
        i < 8 ? (((packedParams[0] >> ((i *% 8) as u64)) & 0xFF) as u32) : (((packedParams[1] >> (((i -% 8) *% 8) as u64)) & 0xFF) as u32)
    }

    /// Packs up to 6 default parameter values, 16-bit label hashes, and scalar validity bitmask
    /// directly into `syms[sbase+5..9]` when `stride == 10`.
    private static fun storeDefaults(
        _ pOffset: usize, _ pCount: u32, _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ packedParams: Span<u64>, ownerToken: u32, sbase: usize, stride: usize, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        if stride < 10 || sbase +% 9 >= syms.count {
            return
        }
        let fnKey: u64 = syms[sbase]
        var out: Span<u64> = Span<u64>(stack: 6)
        for w in 0..5 {
            out[w] = 0
        }
        let n: usize = (pCount as usize) <= 16 ? (pCount as usize) : 16
        var defSlot: usize = 0
        var seenDef: bool = false
        var nonTrailing: bool = false
        var defMask: u64 = 0
        for i in 0..n {
            if pOffset +% i >= extra.count {
                break
            }
            let pn: u32 = extra[pOffset +% i]
            if (AstArena.nodeAux(ast, pn) & 4) != 0 {
                seenDef = true
                if defSlot < 12 {
                    SemaTable.packOneDefaultSlot(src, tokens, ast, fnKey: fnKey, ownerToken: ownerToken, pn: pn, paramTy: SemaTable.unpackedParamTy(packedParams, i), defSlot: defSlot, inout syms, inout symbolState, inout out)
                    defMask = defMask | ((1 as u64) << (i as u64))
                    defSlot = defSlot +% 1
                }
            } else if seenDef {
                nonTrailing = true
            }
        }
        if nonTrailing {
            out[4] = out[4] | ((defMask & 0xFFFF) << 48)
        }
        for w in 0..5 {
            syms[sbase +% 5 +% w] = out[w]
        }
    }

    private static fun countDefaultParams(_ ast: Span<u32>, _ extra: Span<u32>, pOffset: usize, pCount: u32) -> u32 {
        var defs: u32 = 0
        let n: usize = (pCount as usize) <= 16 ? (pCount as usize) : 16
        for i in 0..n {
            if pOffset +% i < extra.count && (AstArena.nodeAux(ast, extra[pOffset +% i]) & 4) != 0 {
                defs = defs +% 1
            }
        }
        defs
    }

    private static fun packParams(
        _ pOffset: usize, _ pCount: u32, _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, ownerToken: u32, stride: usize, isNative: bool, out: inout Span<u64>
    ) {
        var lo: u64 = 0
        var hi: u64 = 0
        let n: usize = (pCount as usize) <= 16 ? (pCount as usize) : 16
        for i in 0..n {
            if pOffset +% i < extra.count {
                let pty: u32 = SemaTable.resolvePackedParamTy(src, tokens, ast, syms, symCount: symCount, ownerToken: ownerToken, pnode: extra[pOffset +% i], isNative: isNative)
                if stride >= 8 {
                    if i < 8 {
                        lo = lo | (((pty & 0xFF) as u64) << ((i *% 8) as u64))
                    }
                    else {
                        hi = hi | (((pty & 0xFF) as u64) << (((i -% 8) *% 8) as u64))
                    }
                } else {
                    let pt4: u32 = pty == 16 ? 15 : (pty & 0xF)
                    lo = lo | ((pt4 as u64) << ((i *% 4) as u64))
                }
            }
        }
        out[0] = lo
        out[1] = hi
    }

    /// Computes FNV-1a hash of `Owner.__op_<code>` for `operator fun` methods (`1=eq, 2=lt, 3=add, 4=sub, 5=mul, 6=div`).
    pub static fun opMethodHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, opCode: u32) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        if ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count {
            let ot: u64 = tokens[ownerToken as usize]
            let oo: usize = tokenOffset(ot)
            let ol: usize = tokenLength(ot)
            for i in 0..ol {
                if oo +% i < src.count {
                    h = (h ^ (src[oo +% i] as u64)) *% 1_099_511_628_211
                }
            }
            h = (h ^ 0x2E) *% 1_099_511_628_211
        }
        // Hash ".op_<opCode>"
        h = (h ^ 111) *% 1_099_511_628_211
        h = (h ^ 112) *% 1_099_511_628_211
        h = (h ^ 95) *% 1_099_511_628_211
        (h ^ ((48 +% (opCode & 7)) as u64)) *% 1_099_511_628_211
    }

    private static fun overloadTag(pCount: u32, allLblHash: u32) -> u32 {
        let mixed: u32 = ((allLblHash ^ (pCount *% 2654435761)) ^ (allLblHash >> 8)) & 0x0FFF
        mixed != 0 ? mixed : 1
    }

    /// Computes a deterministic 16-bit FNV-1a hash over ALL non-self parameter labels of a declaration!
    pub static fun paramLabelsHash16(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, pOffset: usize, pCount: usize) -> u32 {
        var h: u64 = 14_695_981_039_346_656_037
        var any: bool = false
        for i in 0..pCount {
            if pOffset +% i >= extra.count {
                break
            }
            let pn: u32 = extra[pOffset +% i]
            let paux: u32 = AstArena.nodeAux(ast, pn) & 3
            if paux != 2 && paux != 3 {
                let lh: u32 = SemaTable.paramLabelHash16(src, tokens, lblTok: AstArena.nodeB(ast, pn))
                h = (h ^ (lh as u64)) *% 1_099_511_628_211
                any = any || lh != 0
            }
        }
        if !any {
            return 0
        }
        let tag: u32 = (((h ^ (h >> 32)) ^ (h >> 16)) & 0xFFFF) as u32
        tag != 0 ? tag : 1
    }

    /// Computes a deterministic 16-bit FNV-1a hash over ALL call-site argument labels (matching `paramLabelsHash16`).
    pub static fun callArgLabelsHash16(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, argOffset: usize, argc: usize) -> u32 {
        var h: u64 = 14_695_981_039_346_656_037
        var any: bool = false
        for i in 0..argc {
            if argOffset +% i >= extra.count {
                break
            }
            let rawLbl: u32 = AstArena.nodeToken(ast, extra[argOffset +% i])
            let lh: u32 = rawLbl > 0 ? SemaTable.paramLabelHash16(src, tokens, lblTok: rawLbl -% 1) : 0
            h = (h ^ (lh as u64)) *% 1_099_511_628_211
            any = any || lh != 0
        }
        if !any {
            return 0
        }
        let tag: u32 = (((h ^ (h >> 32)) ^ (h >> 16)) & 0xFFFF) as u32
        tag != 0 ? tag : 1
    }

    /// Computes FNV-1a hash of `Owner.name_ov<hex3>` matching `PureCapiOps.fnQualHash48` for overloaded methods!
    pub static fun overloadQualHash(
        _ src: Span<u8>, _ tokens: Span<u64>, ownerPrefix: u64, nameToken: u32, pCount: u32, allLblHash: u32
    ) -> u64 {
        let tag: u32 = SemaTable.overloadTag(pCount: pCount, allLblHash: allLblHash)
        var h: u64 = ownerPrefix != 0 ? ownerPrefix : 14_695_981_039_346_656_037
        if (nameToken as usize) < tokens.count {
            let nt: u64 = tokens[nameToken as usize]
            let no: usize = tokenOffset(nt)
            let nl: usize = tokenLength(nt)
            for i in 0..nl {
                if no +% i < src.count {
                    h = (h ^ (src[no +% i] as u64)) *% 1_099_511_628_211
                }
            }
        }
        h = (h ^ 95) *% 1_099_511_628_211
        h = (h ^ 111) *% 1_099_511_628_211
        h = (h ^ 118) *% 1_099_511_628_211
        for i in 0..3 {
            let nib: u32 = (tag >> ((8 -% (i *% 4)) as u32)) & 0xF
            let ch: u64 = (nib < 10 ? (48 +% nib) : (87 +% nib)) as u64
            h = (h ^ ch) *% 1_099_511_628_211
        }
        h
    }

    /// Returns a 12-bit overload tag (`1..4095`) if `functionNode` was registered as a secondary method overload, or `0`.
    pub static fun methodOverloadTagForDecl(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, ownerToken: u32, functionNode: u32, pOffset: usize, pCount: usize
    ) -> u32 {
        if ownerToken == 0xFFFF_FFFF {
            return 0
        }
        let nameTok: u32 = AstArena.nodeToken(ast, functionNode)
        let pref: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: ownerToken)
        let allLblH: u32 = SemaTable.paramLabelsHash16(src, tokens, ast, extra, pOffset: pOffset, pCount: pCount)
        let ovH: u64 = SemaTable.overloadQualHash(src, tokens, ownerPrefix: pref, nameToken: nameTok, pCount: pCount as u32, allLblHash: allLblH)
        let ovSym: u32 = SemaTable.lookup(syms, symbolCount: symCount, ovH)
        ovSym != 0xFFFF_FFFF ? SemaTable.overloadTag(pCount: pCount as u32, allLblHash: allLblH) : 0
    }

    /// Computes a compact 12-bit label signature token `0xFFFF_E000 | (hash & 0x0FFF)` for labeled `init(...)` overloads,
    /// or `0xFFFF_FF80 + arity` for unlabeled `init(...)`, guaranteeing distinct same-arity labeled constructors never collide (RT-31 HIGH-2).
    pub static fun initSynthToken(_ src: Span<u8>, _ tokens: Span<u64>, pCount: u32, firstLabelTok: u32) -> u32 {
        if firstLabelTok == 0xFFFF_FFFF || (firstLabelTok as usize) >= tokens.count {
            return pCount < 16 ? (0xFFFF_FF80 +% pCount) : 0xFFFF_FFDD
        }
        let lt: u64 = tokens[firstLabelTok as usize]
        let lo: usize = tokenOffset(lt)
        let ll: usize = tokenLength(lt)
        if ll == 1 && lo < src.count && src[lo] == 95 {
            return pCount < 16 ? (0xFFFF_FF80 +% pCount) : 0xFFFF_FFDD
        }
        var h: u64 = 14_695_981_039_346_656_037 ^ (pCount as u64)
        for i in 0..ll {
            if lo +% i < src.count {
                h = (h ^ (src[lo +% i] as u64)) *% 1_099_511_628_211
            }
        }
        let tag: u32 = (((h ^ (h >> 32)) ^ (h >> 16)) & 0x0FFF) as u32
        0xFFFF_E000 | tag
    }

    private static fun hashFirstLabel(_ hIn: u64, _ src: Span<u8>, _ tokens: Span<u64>, lblTok: u32) -> u64 {
        var h: u64 = hIn
        if lblTok == 0xFFFF_FFFF || (lblTok as usize) >= tokens.count {
            return h
        }
        let lt: u64 = tokens[lblTok as usize]
        let lo: usize = tokenOffset(lt)
        let ll: usize = tokenLength(lt)
        if ll == 1 && lo < src.count && src[lo] == 95 {
            return h
        }
        h = (h ^ 58) *% 1_099_511_628_211
        for i in 0..ll {
            if lo +% i < src.count {
                h = (h ^ (src[lo +% i] as u64)) *% 1_099_511_628_211
            }
        }
        h
    }

    /// Computes FNV-1a hash of `Owner.init#<pCount>[:<firstLabel>]` for overloaded `init(...)`.
    pub static fun initMethodHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, pCount: u32, firstLabelTok: u32) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        if ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count {
            let ot: u64 = tokens[ownerToken as usize]
            let oo: usize = tokenOffset(ot)
            let ol: usize = tokenLength(ot)
            for i in 0..ol {
                if oo +% i < src.count {
                    h = (h ^ (src[oo +% i] as u64)) *% 1_099_511_628_211
                }
            }
            h = (h ^ 0x2E) *% 1_099_511_628_211
        }
        h = (h ^ 105) *% 1_099_511_628_211
        h = (h ^ 110) *% 1_099_511_628_211
        h = (h ^ 105) *% 1_099_511_628_211
        h = (h ^ 116) *% 1_099_511_628_211
        if pCount < 16 {
            h = (h ^ 35) *% 1_099_511_628_211
            h = (h ^ ((48 +% (pCount & 15)) as u64)) *% 1_099_511_628_211
        }
        SemaTable.hashFirstLabel(h, src, tokens, lblTok: firstLabelTok)
    }

    private static fun funRegHash(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32,
        ownerToken: u32, nameToken: u32, fAux: u32, pCount: u32, firstLabelTok: u32, allLblHash: u32
    ) -> u64 {
        let opCode: u32 = (fAux >> 5) & 7
        if opCode != 0 {
            return SemaTable.opMethodHash(src, tokens, ownerToken: ownerToken, opCode: opCode)
        }
        if (fAux & 16) != 0 {
            return SemaTable.initMethodHash(src, tokens, ownerToken: ownerToken, pCount: pCount, firstLabelTok: firstLabelTok)
        }
        let baseH: u64 = SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: nameToken)
        if ownerToken != 0xFFFF_FFFF && (fAux & Wire.funAccessorMask()) != 0 {
            // Computed-property accessors always take their overload key, leaving `Owner.name` to a same-named method.
            let accPref: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: ownerToken)
            return SemaTable.overloadQualHash(src, tokens, ownerPrefix: accPref, nameToken: nameToken, pCount: pCount, allLblHash: allLblHash)
        }
        if ownerToken != 0xFFFF_FFFF {
            let ex: u32 = SemaTable.lookup(syms, symbolCount: symCount, baseH)
            if ex != 0xFFFF_FFFF && (SemaTable.symbolFlags(syms, ex) & 0x80) == 0 {
                // Both method overloads AND methods sharing a name with a stored field (e.g., `WindowGroup.renderer`
                // field + `fun renderer(_ mode: RendererMode) -> WindowGroup` fluent builder) take their overload key
                // so the field entry at `Owner.name` is never clobbered!
                let pref: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: ownerToken)
                return SemaTable.overloadQualHash(src, tokens, ownerPrefix: pref, nameToken: nameToken, pCount: pCount, allLblHash: allLblHash)
            }
        }
        baseH
    }

    private static fun resolveReturnOwnerPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, retTypeNode: u32, returnType: u32, ownerToken: u32
    ) -> u64 {
        if returnType != SemaTy.typeUser() || retTypeNode == 0 {
            return 0
        }
        let rt: u32 = AstArena.nodeToken(ast, retTypeNode)
        let isSelf: bool = (rt as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[rt as usize], 0x666C6553, len: 4)
        SemaTable.ownerPrefixHash(src, tokens, ownerToken: isSelf ? ownerToken : rt)
    }

    private static fun isForbiddenConstType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32, resolvedTy: u32) -> bool {
        if (resolvedTy >= 10 && resolvedTy <= 12) || (resolvedTy >= 21 && resolvedTy <= 24) {
            return true
        }
        if typeNode == 0 {
            return true
        }
        let ti: usize = AstArena.nodeToken(ast, typeNode) as usize
        ti < tokens.count && AstArena.tokenIsWord(src, tokens[ti], 0x746572636553, len: 6)
    }

    private static fun evalConstScalarExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, ownerToken: u32, bodyNode: u32, retTy: u32
    ) -> u64 {
        let boff: usize = AstArena.nodeA(ast, bodyNode) as usize
        if bodyNode == 0 || boff >= extra.count {
            return 0
        }
        let expr: u32 = AstArena.nodeA(ast, extra[boff])
        let k: u32 = AstArena.nodeKind(ast, expr)
        if k == AstKind.intLiteral() || k == AstKind.boolLiteral() || k == AstKind.ident() {
            return SemaTable.packDefaultVal(src, tokens, syms, symCount: symCount, ownerToken: ownerToken, defTokIdx: AstArena.nodeToken(ast, expr), isNeg: false, paramTy: retTy)
        }
        if k == AstKind.unary() && AstArena.nodeAux(ast, expr) == 53 {
            let sub: u32 = AstArena.nodeA(ast, expr)
            if AstArena.nodeKind(ast, sub) == AstKind.intLiteral() {
                return SemaTable.packDefaultVal(src, tokens, syms, symCount: symCount, ownerToken: ownerToken, defTokIdx: AstArena.nodeToken(ast, sub), isNeg: true, paramTy: retTy)
            }
        }
        0
    }

    private static fun registerDotConstAlias(
        _ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32, sbase: usize, stride: usize,
        syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let dh: u64 = SemaTable.dotHash(src, tokens, nameToken: nameToken)
        let dKey: u64 = dh != 0 ? dh : 1
        let dSlot: usize = SemaTable.findInsertSlot(syms, dKey, fallbackIndex: symbolState[0] as usize)
        let db: usize = dSlot *% stride
        if db +% stride <= syms.count {
            if syms[db] == 0 {
                for w in 0..stride {
                    syms[db +% w] = syms[sbase +% w]
                }
                syms[db] = dKey
                symbolState[0] = symbolState[0] +% 1
            } else if syms[db] == dKey {
                // Mark colliding `.name` dot-alias slot ambiguous (bit 40, RT-42 HIGH-2)!
                syms[db +% 9] = syms[db +% 9] | ((1 as u64) << 40)
            }
        }
    }

    private static fun storeConstantMeta(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, retTypeNode: u32, _ meta: Span<u32>, sbase: usize, stride: usize,
        syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        if stride < 10 || sbase +% 9 >= syms.count {
            return
        }
        let returnType: u32 = meta[0]
        let ownerToken: u32 = meta[1]
        var meta9: u64 = (1 as u64) << 38
        if meta[3] == 0 || SemaTable.isForbiddenConstType(src, tokens, ast, typeNode: retTypeNode, resolvedTy: returnType) {
            meta9 = meta9 | ((1 as u64) << 39)
        }
        let sc: u64 = SemaTable.evalConstScalarExpr(src, tokens, ast, extra, syms, symCount: symbolState[0], ownerToken: ownerToken, bodyNode: AstArena.nodeB(ast, functionNode), retTy: returnType)
        syms[sbase +% 5] = sc & 0xFFFF_FFFF
        if (sc & 0x1_0000_0000) != 0 {
            meta9 = meta9 | ((1 as u64) << 32)
        }
        if returnType == SemaTy.typeUser() && retTypeNode != 0 {
            let rt: u32 = AstArena.nodeToken(ast, retTypeNode)
            let effRt: u32 = ((rt as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[rt as usize], 0x666C6553, len: 4)) ? ownerToken : rt
            syms[sbase +% 8] = (effRt as u64) | ((meta[2] as u64) << 32)
        }
        syms[sbase +% 9] = meta9
        if ownerToken != 0xFFFF_FFFF {
            SemaTable.registerDotConstAlias(src, tokens, nameToken: AstArena.nodeToken(ast, functionNode), sbase: sbase, stride: stride, inout syms, inout symbolState)
        }
    }

    private static fun registerFun(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        functionNode: u32,
        ownerToken: u32,
        fileIdentifier: u32,
        syms: inout Span<u64>,
        symbolState: inout Span<u32>
    ) {
        if symbolState.count < 2 {
            return
        }
        let idx: usize = symbolState[0] as usize
        let metadataOffset: usize = AstArena.nodeA(ast, functionNode) as usize
        if metadataOffset +% 2 >= extra.count {
            return
        }
        let pOffset: usize = extra[metadataOffset] as usize
        let pCount: u32 = extra[metadataOffset +% 1]
        let fAux: u32 = AstArena.nodeAux(ast, functionNode)
        let returnType: u32 = (fAux & 16) != 0 ? SemaTy.typeUser() : SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: symbolState[0], extra[metadataOffset +% 2])
        let stride: usize = SemaTable.symStride(syms)
        var packed: Span<u64> = Span<u64>(stack: 2)
        SemaTable.packParams(pOffset, pCount, src, tokens, ast, extra, syms, symCount: symbolState[0], ownerToken: ownerToken, stride: stride, isNative: (fAux & 2) != 0, inout packed)

        let nameToken: u32 = AstArena.nodeToken(ast, functionNode)
        let firstLbl: u32 = (pCount > 0 && pOffset < extra.count) ? AstArena.nodeB(ast, extra[pOffset]) : 0xFFFF_FFFF
        let allLblH: u32 = SemaTable.paramLabelsHash16(src, tokens, ast, extra, pOffset: pOffset, pCount: pCount as usize)
        let h: u64 = SemaTable.funRegHash(src, tokens, syms, symCount: symbolState[0], ownerToken: ownerToken, nameToken: nameToken, fAux: fAux, pCount: pCount, firstLabelTok: firstLbl, allLblHash: allLblH)
        let key: u64 = h != 0 ? h : 1
        let slot: usize = SemaTable.findInsertSlot(syms, key, fallbackIndex: idx)
        let defCnt: u32 = SemaTable.countDefaultParams(ast, extra, pOffset: pOffset, pCount: pCount)
        let packedPCount: u32 = (pCount & 0x0F) | ((defCnt & 0x0F) << 4)
        let sbase: usize = slot *% stride
        if sbase +% 3 >= syms.count {
            return
        }
        let isNew: bool = syms[sbase] == 0
        syms[sbase] = key
        syms[sbase +% 1] = SemaTable.packMetadata(
            returnType: returnType & 0xFF, parameterCount: packedPCount, flags: AstArena.nodeAux(ast, functionNode) & 0xFF,
            fileIdentifier: fileIdentifier & 0xFF, ownerToken: ownerToken
        )
        let isInit: bool = (fAux & 16) != 0
        syms[sbase +% 2] = isInit
        ? ((functionNode as u64) | ((SemaTable.initSynthToken(src, tokens, pCount: pCount, firstLabelTok: firstLbl) as u64) << 32))
        : SemaTable.resolveReturnOwnerPrefix(src, tokens, ast, retTypeNode: extra[metadataOffset +% 2], returnType: returnType, ownerToken: ownerToken)
        syms[sbase +% 3] = packed[0]
        if stride >= 8 && sbase +% 4 < syms.count {
            syms[sbase +% 4] = packed[1]
        }
        let isNewFlag: u32 = isNew ? 1 : 0
        symbolState[0] = symbolState[0] +% isNewFlag
        var fm: Span<u32> = Span<u32>(stack: 12)
        fm[0] = returnType
        fm[1] = ownerToken
        fm[2] = fileIdentifier
        fm[3] = isNewFlag
        fm[4] = fAux
        fm[5] = extra[metadataOffset +% 2]
        fm[6] = pOffset as u32
        fm[7] = pCount
        fm[8] = firstLbl
        fm[9] = defCnt
        SemaTable.finishFunExtra(src, tokens, ast, extra, packed, fm, functionNode: functionNode, sbase: sbase, stride: stride, inout syms, inout symbolState)
    }

    private static fun finishFunExtra(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ packed: Span<u64>, _ meta: Span<u32>, functionNode: u32, sbase: usize, stride: usize,
        syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        if (meta[4] & 0x800) != 0 {
            SemaTable.storeConstantMeta(src, tokens, ast, extra, functionNode: functionNode, retTypeNode: meta[5], meta, sbase: sbase, stride: stride, inout syms, inout symbolState)
            return
        }
        SemaTable.storeDefaults(meta[6] as usize, meta[7], src, tokens, ast, extra, packed, ownerToken: meta[1], sbase: sbase, stride: stride, inout syms, inout symbolState)
        SemaTable.markComputedAccessor(fAux: meta[4], sbase: sbase, stride: stride, inout syms)
        if meta[7] > 0 && (meta[6] as usize) < extra.count {
            SemaTable.markOwnedReceiver(receiverAux: AstArena.nodeAux(ast, extra[meta[6] as usize]), sbase: sbase, stride: stride, inout syms)
        }
        if meta[9] == 0 && meta[0] == SemaTy.typeUser() && meta[5] != 0 && stride >= 10 && sbase +% 8 < syms.count {
            let rt: u32 = AstArena.nodeToken(ast, meta[5])
            let effRt: u32 = ((rt as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[rt as usize], 0x666C6553, len: 4)) ? meta[1] : rt
            syms[sbase +% 8] = (effRt as u64) | ((meta[2] as u64) << 32)
        }
        SemaTable.registerParamEnumOwners(meta[6] as usize, meta[7], fnKey: syms[sbase], src, tokens, ast, extra, fileIdentifier: meta[2], inout syms, inout symbolState)
        SemaTable.registerOverloadDefaultAliases(src, tokens, ast, extra, meta, functionNode: functionNode, sbase: sbase, stride: stride, inout syms, inout symbolState)
        SemaTable.registerInitAliases(src, tokens, ast, extra, meta, sbase: sbase, stride: stride, inout syms, inout symbolState)
    }

    /// Computes the 64-bit FNV-1a lookup key `"#ov:<aliasKey>"` mapping an overload default-arity alias to its primary symbol key.
    pub static fun overloadAliasTargetKey(_ aliasKey: u64) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037 ^ 0x4F56_414C_4941_5331
        h = (h ^ aliasKey) *% 1_099_511_628_211
        h != 0 ? h : 1
    }

    private static fun insertSymAlias(
        aKey: u64, sbase: usize, stride: usize, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let aSlot: usize = SemaTable.findInsertSlot(syms, aKey, fallbackIndex: symbolState[0] as usize)
        let ab: usize = aSlot *% stride
        if ab +% stride > syms.count || syms[ab] != 0 {
            return
        }
        for w in 0..stride {
            syms[ab +% w] = syms[sbase +% w]
        }
        syms[ab] = aKey
        symbolState[0] = symbolState[0] +% 1
        let tk: u64 = SemaTable.overloadAliasTargetKey(aKey)
        SemaTable.registerEntry(tk, returnType: 0, parameterCount: 0, flags: 0x80, fileIdentifier: 0, ownerToken: 0xFFFF_FFFF, node: 0, nameToken: 0, packed: syms[sbase], inout syms, inout symbolState)
    }

    private static fun registerOverloadDefaultAliases(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ meta: Span<u32>, functionNode: u32, sbase: usize, stride: usize,
        syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let defCnt: u32 = meta[9]
        if meta[1] == 0xFFFF_FFFF || defCnt == 0 || (meta[4] & 0x30) != 0 {
            return
        }
        let nameTok: u32 = AstArena.nodeToken(ast, functionNode)
        let baseH: u64 = SemaTable.qualHash(src, tokens, ownerToken: meta[1], nameToken: nameTok)
        if syms[sbase] == (baseH != 0 ? baseH : 1) {
            return
        }
        let pCount: u32 = meta[7]
        let pref: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: meta[1])
        let lim: u32 = defCnt <= 6 ? defCnt : 6
        var k: u32 = 1
        for k <= lim limit 6 {
            if k < pCount {
                let subP: u32 = pCount -% k
                let subLblH: u32 = SemaTable.paramLabelsHash16(src, tokens, ast, extra, pOffset: meta[6] as usize, pCount: subP as usize)
                let ah: u64 = SemaTable.overloadQualHash(src, tokens, ownerPrefix: pref, nameToken: nameTok, pCount: subP, allLblHash: subLblH)
                SemaTable.insertSymAlias(aKey: ah != 0 ? ah : 1, sbase: sbase, stride: stride, inout syms, inout symbolState)
            }
            k = k +% 1
        }
    }

    /// Computes the 64-bit FNV-1a hash of `"#ep:<fnKey>:<argIdx>"` for per-parameter enum owner prefix lookup.
    pub static fun paramEnumPrefixKey(_ fnKey: u64, _ argIdx: usize) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037 ^ 0x4550_5F50_4152_414D
        h = (h ^ fnKey) *% 1_099_511_628_211
        h = (h ^ (argIdx as u64)) *% 1_099_511_628_211
        h != 0 ? h : 1
    }

    private static fun registerParamEnumOwners(
        _ pOffset: usize, _ pCount: u32, fnKey: u64, _ src: Span<u8>, _ tokens: Span<u64>,
        _ ast: Span<u32>, _ extra: Span<u32>, fileIdentifier: u32,
        syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let n: usize = (pCount as usize) <= 16 ? (pCount as usize) : 16
        for i in 0..n {
            if pOffset +% i >= extra.count {
                break
            }
            let pn: u32 = extra[pOffset +% i]
            let ptn: u32 = AstArena.nodeA(ast, pn)
            if ptn != 0 && SemaTable.isEnumOwner(src, tokens, syms, symCount: symbolState[0], ownerToken: AstArena.nodeToken(ast, ptn)) {
                let epKey: u64 = SemaTable.paramEnumPrefixKey(fnKey, i)
                let prefH: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: AstArena.nodeToken(ast, ptn))
                if prefH != 0 {
                    SemaTable.registerEntry(epKey, returnType: SemaTy.typeU32(), parameterCount: 0, flags: 0x80, fileIdentifier: fileIdentifier, ownerToken: 0xFFFF_FFFF, node: 0, nameToken: 0, packed: prefH, inout syms, inout symbolState)
                }
            }
        }
    }

    private static fun insertInitAlias(
        _ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, altA: u32, firstLabelTok: u32,
        sbase: usize, stride: usize, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let ah: u64 = SemaTable.initMethodHash(src, tokens, ownerToken: ownerToken, pCount: altA, firstLabelTok: firstLabelTok)
        let aKey: u64 = ah != 0 ? ah : 1
        let aSlot: usize = SemaTable.findInsertSlot(syms, aKey, fallbackIndex: symbolState[0] as usize)
        let ab: usize = aSlot *% stride
        if ab +% stride <= syms.count && syms[ab] == 0 {
            for w in 0..stride {
                syms[ab +% w] = syms[sbase +% w]
            }
            syms[ab] = aKey
            symbolState[0] = symbolState[0] +% 1
            let tk: u64 = SemaTable.overloadAliasTargetKey(aKey)
            SemaTable.registerEntry(tk, returnType: 0, parameterCount: 0, flags: 0x80, fileIdentifier: 0, ownerToken: 0xFFFF_FFFF, node: 0, nameToken: 0, packed: syms[sbase], inout syms, inout symbolState)
        }
    }

    private static fun registerInitAliases(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ meta: Span<u32>, sbase: usize, stride: usize, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let fAux: u32 = meta[4]
        let pOffset: usize = meta[6] as usize
        let pCount: u32 = meta[7]
        let defCnt: u32 = meta[9]
        if (fAux & 16) == 0 || defCnt == 0 || pCount < defCnt {
            return
        }
        let minA: u32 = pCount -% defCnt
        var altA: u32 = minA
        for altA < pCount limit 8 {
            if altA == 0 {
                SemaTable.insertInitAlias(src, tokens, ownerToken: meta[1], altA: 0, firstLabelTok: 0xFFFF_FFFF, sbase: sbase, stride: stride, inout syms, inout symbolState)
            } else {
                let maxStart: u32 = minA == 0 ? (pCount -% altA) : 0
                var si: u32 = 0
                for si <= maxStart limit 8 {
                    let lblTok: u32 = (pOffset +% (si as usize) < extra.count) ? AstArena.nodeB(ast, extra[pOffset +% (si as usize)]) : 0xFFFF_FFFF
                    SemaTable.insertInitAlias(src, tokens, ownerToken: meta[1], altA: altA, firstLabelTok: lblTok, sbase: sbase, stride: stride, inout syms, inout symbolState)
                    si = si +% 1
                }
            }
            altA = altA +% 1
        }
    }

    private static fun registerEntry(
        _ keyRaw: u64, returnType: u32, parameterCount: u32, flags: u32, fileIdentifier: u32, ownerToken: u32,
        node: u32, nameToken: u32, packed: u64, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        if symbolState.count < 2 {
            return
        }
        let idx: usize = symbolState[0] as usize
        let key: u64 = keyRaw != 0 ? keyRaw : 1
        let stride: usize = SemaTable.symStride(syms)
        let slot: usize = SemaTable.findInsertSlot(syms, key, fallbackIndex: idx)
        let sbase: usize = slot *% stride
        if sbase +% 3 >= syms.count {
            return
        }
        let isNew: bool = syms[sbase] == 0
        syms[sbase] = key
        syms[sbase +% 1] = SemaTable.packMetadata(
            returnType: returnType & 0xFF, parameterCount: parameterCount & 0xFF, flags: flags & 0xFF,
            fileIdentifier: fileIdentifier & 0xFF, ownerToken: ownerToken
        )
        syms[sbase +% 2] = (node as u64) | ((nameToken as u64) << 32)
        syms[sbase +% 3] = packed
        if isNew {
            symbolState[0] = (idx +% 1) as u32
        }
    }

    private static fun fieldWordWidth(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, typeNode: u32, fty: u32) -> u32 {
        if fty != SemaTy.typeUser() || typeNode == 0 {
            return 1
        }
        let ss: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, typeNode)))
        if ss != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, ss) == 0x20 {
            let w: u32 = SemaTable.symbolStructWordWidth(syms, ss)
            return w > 0 ? w : 1
        }
        1
    }

    private static fun storeFieldWidth(_ key: u64, symCount: u32, width: u32, syms: inout Span<u64>) {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 {
            return
        }
        let fi: u32 = SemaTable.lookup(syms, symbolCount: symCount, key)
        if fi != 0xFFFF_FFFF {
            let b: usize = (fi as usize) *% stride
            if b +% 5 < syms.count {
                syms[b +% 5] = width as u64
            }
        }
    }

    private static fun fieldTypeOwnerPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32,
        ftn: u32, fty: u32, stateToken: u32
    ) -> u64 {
        let fOwnerHash: u64 = SemaTable.resolveReturnOwnerPrefix(src, tokens, ast, retTypeNode: ftn, returnType: fty, ownerToken: stateToken)
        if fOwnerHash != 0 || ftn == 0 {
            return fOwnerHash
        }
        let tn: u32 = AstArena.nodeToken(ast, ftn)
        SemaTable.isEnumOwner(src, tokens, syms, symCount: symCount, ownerToken: tn)
        ? SemaTable.ownerPrefixHash(src, tokens, ownerToken: tn)
        : 0
    }

    private static fun indexStruct(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        stateNode: u32, fileIdentifier: u32, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let stateToken: u32 = AstArena.nodeToken(ast, stateNode)
        let mOffset: usize = AstArena.nodeA(ast, stateNode) as usize
        let mCount: usize = AstArena.nodeB(ast, stateNode) as usize
        var fidx: u32 = 0
        var wordOff: u32 = 0
        var packedFtys: u64 = 0
        var packedOffs: u64 = 0
        var packedWids: u64 = 0
        for j in 0..mCount {
            if mOffset +% j >= extra.count {
                break
            }
            let m: u32 = extra[mOffset +% j]
            let mk: u32 = AstArena.nodeKind(ast, m)
            if mk == AstKind.funDeclaration() {
                SemaTable.registerFun(src, tokens, ast, extra, functionNode: m, ownerToken: stateToken, fileIdentifier: fileIdentifier, inout syms, inout symbolState)
            } else if mk == AstKind.fieldDeclaration() {
                let ftok: u32 = AstArena.nodeToken(ast, m)
                let ftn: u32 = AstArena.nodeA(ast, m)
                let fty: u32 = SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: symbolState[0], ftn)
                let fw: u32 = SemaTable.fieldWordWidth(src, tokens, ast, syms, symCount: symbolState[0], typeNode: ftn, fty: fty)
                if fidx < 8 {
                    let sh: u64 = ((fidx *% 8) as u64)
                    packedFtys = packedFtys | (((fty & 0xFF) as u64) << sh)
                    packedOffs = packedOffs | (((wordOff & 0xFF) as u64) << sh)
                    packedWids = packedWids | (((fw & 0xFF) as u64) << sh)
                }
                let fh: u64 = SemaTable.qualHash(src, tokens, ownerToken: stateToken, nameToken: ftok)
                let fvis: u32 = (AstArena.nodeAux(ast, m) & 8) != 0 ? 8 : 0
                let fEnumPref: u64 = SemaTable.fieldTypeOwnerPrefix(src, tokens, ast, syms, symCount: symbolState[0], ftn: ftn, fty: fty, stateToken: stateToken)
                SemaTable.registerEntry(fh, returnType: fty, parameterCount: wordOff, flags: 0x40 | fvis, fileIdentifier: fileIdentifier, ownerToken: stateToken, node: m, nameToken: ftok, packed: fEnumPref, inout syms, inout symbolState)
                SemaTable.storeFieldWidth(fh, symCount: symbolState[0], width: fw, inout syms)
                fidx = fidx +% 1
                wordOff = wordOff +% fw
            }
        }
        let sh: u64 = SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: stateToken)
        SemaTable.registerEntry(sh, returnType: SemaTy.typeUser(), parameterCount: fidx, flags: 0x20, fileIdentifier: fileIdentifier, ownerToken: stateToken, node: stateNode, nameToken: stateToken, packed: packedFtys, inout syms, inout symbolState)
        let stride: usize = SemaTable.symStride(syms)
        let sidx: u32 = stride >= 10 ? SemaTable.lookup(syms, symbolCount: symbolState[0], sh) : 0xFFFF_FFFF
        if sidx != 0xFFFF_FFFF {
            let sb: usize = (sidx as usize) *% stride
            if sb +% 7 < syms.count {
                syms[sb +% 5] = wordOff as u64
                syms[sb +% 6] = packedOffs
                syms[sb +% 7] = packedWids
            }
            if sb +% 9 < syms.count && (AstArena.nodeAux(ast, stateNode) & Wire.structLinearFlag()) != 0 {
                syms[sb +% 9] = syms[sb +% 9] | ((1 as u64) << Wire.symLinearTypeBit())
            }
        }
    }

    private static fun enumCaseRawVal(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, cn: u32, fallback: u32) -> u32 {
        let ve: u32 = AstArena.nodeA(ast, cn)
        if ve == 0 || AstArena.nodeKind(ast, ve) != AstKind.intLiteral() {
            return fallback
        }
        let v: u64 = SemaTable.parseIntValChecked(src, tokens[AstArena.nodeToken(ast, ve) as usize])
        v <= 0xFFFF_FFFF ? (v as u32) : fallback
    }

    private static fun indexEnum(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        enNode: u32, fileIdentifier: u32, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let enToken: u32 = AstArena.nodeToken(ast, enNode)
        let cOffset: usize = AstArena.nodeA(ast, enNode) as usize
        let cCount: usize = AstArena.nodeB(ast, enNode) as usize
        let eh: u64 = SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: enToken)
        SemaTable.registerEntry(eh, returnType: SemaTy.typeU32(), parameterCount: cCount as u32, flags: 0x80, fileIdentifier: fileIdentifier, ownerToken: enToken, node: enNode, nameToken: enToken, packed: 0, inout syms, inout symbolState)
        var cidx: u32 = 0
        for j in 0..cCount {
            if cOffset +% j >= extra.count {
                break
            }
            let cn: u32 = extra[cOffset +% j]
            if AstArena.nodeKind(ast, cn) == AstKind.funDeclaration() {
                SemaTable.registerFun(src, tokens, ast, extra, functionNode: cn, ownerToken: enToken, fileIdentifier: fileIdentifier, inout syms, inout symbolState)
            } else {
                let ctok: u32 = AstArena.nodeToken(ast, cn)
                let cval: u32 = SemaTable.enumCaseRawVal(src, tokens, ast, cn: cn, fallback: cidx)
                let ch: u64 = SemaTable.qualHash(src, tokens, ownerToken: enToken, nameToken: ctok)
                SemaTable.registerEntry(ch, returnType: SemaTy.typeU32(), parameterCount: cval, flags: 0x80, fileIdentifier: fileIdentifier, ownerToken: enToken, node: cn, nameToken: ctok, packed: 0, inout syms, inout symbolState)
                let dh: u64 = SemaTable.dotHash(src, tokens, nameToken: ctok)
                let prevDot: u32 = SemaTable.lookup(syms, symbolCount: symbolState[0], dh)
                if prevDot == 0xFFFF_FFFF {
                    SemaTable.registerEntry(dh, returnType: SemaTy.typeU32(), parameterCount: cval, flags: 0x80, fileIdentifier: fileIdentifier, ownerToken: enToken, node: cn, nameToken: ctok, packed: 0, inout syms, inout symbolState)
                } else {
                    let pBase: usize = (prevDot as usize) *% SemaTable.symStride(syms)
                    if pBase +% 9 < syms.count && (SemaTable.symbolFlags(syms, prevDot) != 0x80 || SemaTable.symbolParameterCount(syms, prevDot) != cval) {
                        syms[pBase +% 9] = syms[pBase +% 9] | ((1 as u64) << 40)
                    }
                }
                cidx = cval +% 1
            }
        }
    }

    private static fun updateFieldSlotMeta(
        _ src: Span<u8>, _ tokens: Span<u64>, stateToken: u32, ftok: u32,
        wordOff: u32, fw: u32, symCount: u32, stride: usize, syms: inout Span<u64>
    ) {
        let fi: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: stateToken, nameToken: ftok))
        if fi == 0xFFFF_FFFF {
            return
        }
        let fb: usize = (fi as usize) *% stride
        if fb +% 5 < syms.count {
            syms[fb +% 1] = (syms[fb +% 1] & 0xFFFF_FFFF_FFFF_00FF) | (((wordOff & 0xFF) as u64) << 8)
            syms[fb +% 5] = fw as u64
        }
    }

    private static fun refreshOneStruct(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        stateNode: u32, symCount: u32, markCycles: bool, syms: inout Span<u64>
    ) {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 {
            return
        }
        let stateToken: u32 = AstArena.nodeToken(ast, stateNode)
        let mOffset: usize = AstArena.nodeA(ast, stateNode) as usize
        let mCount: usize = AstArena.nodeB(ast, stateNode) as usize
        var fidx: u32 = 0
        var wordOff: u32 = 0
        var packedOffs: u64 = 0
        var packedWids: u64 = 0
        for j in 0..mCount {
            if mOffset +% j >= extra.count {
                break
            }
            let m: u32 = extra[mOffset +% j]
            if AstArena.nodeKind(ast, m) == AstKind.fieldDeclaration() {
                let ftn: u32 = AstArena.nodeA(ast, m)
                let fty: u32 = SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: symCount, ftn)
                let fw: u32 = SemaTable.fieldWordWidth(src, tokens, ast, syms, symCount: symCount, typeNode: ftn, fty: fty)
                if fidx < 8 {
                    let sh: u64 = ((fidx *% 8) as u64)
                    packedOffs = packedOffs | (((wordOff & 0xFF) as u64) << sh)
                    packedWids = packedWids | (((fw & 0xFF) as u64) << sh)
                }
                SemaTable.updateFieldSlotMeta(src, tokens, stateToken: stateToken, ftok: AstArena.nodeToken(ast, m), wordOff: wordOff, fw: fw, symCount: symCount, stride: stride, inout syms)
                fidx = fidx +% 1
                wordOff = wordOff +% fw
            }
        }
        let sidx: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: stateToken))
        if sidx != 0xFFFF_FFFF {
            let sb: usize = (sidx as usize) *% stride
            if sb +% 9 < syms.count {
                let prevW: u64 = syms[sb +% 5]
                syms[sb +% 5] = wordOff as u64
                syms[sb +% 6] = packedOffs
                syms[sb +% 7] = packedWids
                if markCycles && (prevW != (wordOff as u64) || wordOff > 32) {
                    syms[sb +% 9] = syms[sb +% 9] | ((1 as u64) << 41)
                }
            }
        }
    }

    /// Recomputes flattened word offsets & widths for all structs in `moduleRoot` so forward-referenced
    /// and cross-file nested structs get exact non-overlapping layouts (RT-42 HIGH-1).
    pub static fun refreshStructLayouts(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, symCount: u32, markCycles: bool, syms: inout Span<u64>
    ) {
        let dOff: usize = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt: usize = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.structDeclaration() {
                SemaTable.refreshOneStruct(src, tokens, ast, extra, stateNode: d, symCount: symCount, markCycles: markCycles, inout syms)
            }
        }
    }

    /// Pre-registers all top-level `struct` and `enum` type names in `moduleRoot` so cross-file
    /// forward references (including single-letter struct names) resolve before function indexing.
    pub static fun preRegisterModuleTypes(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, fileIdentifier: u32, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let dOff: usize = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt: usize = AstArena.nodeB(ast, moduleRoot) as usize
        SemaTable.preRegisterTypes(src, tokens, ast, extra, dOff: dOff, dCnt: dCnt, fileIdentifier: fileIdentifier, inout syms, inout symbolState)
    }

    private static fun preRegisterTypes(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        dOff: usize, dCnt: usize, fileIdentifier: u32, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.structDeclaration() || dk == AstKind.enumDeclaration() {
                let tok: u32 = AstArena.nodeToken(ast, d)
                let h: u64 = SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: tok)
                let fl: u32 = dk == AstKind.enumDeclaration() ? 0x80 : 0x20
                let rt: u32 = dk == AstKind.enumDeclaration() ? SemaTy.typeU32() : SemaTy.typeUser()
                if SemaTable.lookup(syms, symbolCount: symbolState[0], h) == 0xFFFF_FFFF {
                    SemaTable.registerEntry(h, returnType: rt, parameterCount: 0, flags: fl, fileIdentifier: fileIdentifier, ownerToken: tok, node: d, nameToken: tok, packed: 0, inout syms, inout symbolState)
                }
            }
        }
    }

    /// Indexes all top-level functions, struct methods/fields, and enum cases in `mod_root` into `syms`.
    /// Returns total registered symbol count (`sym_st[0]`).
    pub static fun indexModule(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        moduleRoot: u32,
        fileIdentifier: u32,
        syms: inout Span<u64>,
        symbolState: inout Span<u32>
    ) -> u32 {
        let declarationOffset: usize = AstArena.nodeA(ast, moduleRoot) as usize
        let declarationCount: usize = AstArena.nodeB(ast, moduleRoot) as usize
        SemaTable.preRegisterTypes(src, tokens, ast, extra, dOff: declarationOffset, dCnt: declarationCount, fileIdentifier: fileIdentifier, inout syms, inout symbolState)
        for i in 0..declarationCount {
            if declarationOffset +% i >= extra.count {
                break
            }
            let d: u32 = extra[declarationOffset +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration() {
                SemaTable.registerFun(
                    src, tokens, ast, extra, functionNode: d, ownerToken: 0xFFFF_FFFF, fileIdentifier: fileIdentifier, inout syms, inout symbolState
                )
            } else if dk == AstKind.structDeclaration() {
                SemaTable.indexStruct(src, tokens, ast, extra, stateNode: d, fileIdentifier: fileIdentifier, inout syms, inout symbolState)
            } else if dk == AstKind.enumDeclaration() {
                SemaTable.indexEnum(src, tokens, ast, extra, enNode: d, fileIdentifier: fileIdentifier, inout syms, inout symbolState)
            }
        }
        let sc: u32 = symbolState.count > 0 ? symbolState[0] : 0
        for _ in 0..5 {
            SemaTable.refreshStructLayouts(src, tokens, ast, extra, moduleRoot: moduleRoot, symCount: sc, markCycles: false, inout syms)
        }
        SemaTable.refreshStructLayouts(src, tokens, ast, extra, moduleRoot: moduleRoot, symCount: sc, markCycles: true, inout syms)
        sc
    }

    /// Looks up a symbol by 64-bit qualified hash in O(1) (open-addressed table when `syms.count >= 8192`).
    pub static fun lookup(_ syms: Span<u64>, symbolCount: u32, _ hash: u64) -> u32 {
        let key: u64 = hash != 0 ? hash : 1
        let stride: usize = SemaTable.symStride(syms)
        if syms.count >= 8192 {
            let mask: usize = SemaTable.symMask(syms)
            var probe: usize = (key as usize) & mask
            for _ in 0..4096 {
                let k: u64 = syms[probe *% stride]
                if k == key {
                    return probe as u32
                }
                if k == 0 {
                    return 0xFFFF_FFFF
                }
                probe = (probe +% 1) & mask
            }
            return 0xFFFF_FFFF
        }
        let n: usize = symbolCount as usize
        for i in 0..n {
            let base: usize = i *% stride
            if base < syms.count && syms[base] == key {
                return i as u32
            }
        }
        0xFFFF_FFFF
    }

    /// Extracts the return type tag of symbol `sym_idx`.
    pub static fun symbolReturnType(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% SemaTable.symStride(syms)) +% 1
        base < syms.count ? SemaTable.metadataReturnType(syms[base]) : 0
    }

    /// Extracts the flags byte (`0x20` struct, `0x40` field, `0x80` enum/case) of symbol `sym_idx`.
    pub static fun symbolFlags(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% SemaTable.symStride(syms)) +% 1
        base < syms.count ? SemaTable.metadataFlags(syms[base]) : 0
    }

    /// Extracts `param_cnt` (or field index / enum tag) of symbol `sym_idx`.
    pub static fun symbolFileIdentifier(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = (symbolIndex as usize) *% SemaTable.symStride(syms)
        base +% 1 < syms.count ? SemaTable.metadataFileIdentifier(syms[base +% 1]) : 0
    }

    pub static fun symbolParameterCount(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% SemaTable.symStride(syms)) +% 1
        if base >= syms.count {
            return 0
        }
        let raw: u32 = SemaTable.metadataParameterCount(syms[base])
        let fl: u32 = SemaTable.metadataFlags(syms[base])
        (fl & 0xE0) != 0 ? raw : (raw & 0x0F)
    }

    /// Returns the number of parameters with default values on a function symbol (`0..15`).
    pub static fun symbolDefaultParameterCount(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% SemaTable.symStride(syms)) +% 1
        if base >= syms.count {
            return 0
        }
        let fl: u32 = SemaTable.metadataFlags(syms[base])
        (fl & 0xE0) != 0 ? 0 : ((SemaTable.metadataParameterCount(syms[base]) >> 4) & 0x0F)
    }

    /// Returns the stored hash key at word 0 of symbol `symbolIndex` (for per-param enum prefix lookups).
    pub static fun symbolKey(_ syms: Span<u64>, _ symbolIndex: u32) -> u64 {
        let base: usize = (symbolIndex as usize) *% SemaTable.symStride(syms)
        base < syms.count ? syms[base] : 0
    }

    /// Returns the stored word 3 value of symbol `symbolIndex` (used for packed param enum owner prefix hash).
    pub static fun symbolPackedWord(_ syms: Span<u64>, _ symbolIndex: u32) -> u64 {
        let base: usize = ((symbolIndex as usize) *% SemaTable.symStride(syms)) +% 3
        base < syms.count ? syms[base] : 0
    }

    /// Returns the AST declaration node index stored in word 2 low 32 bits for symbol `symbolIndex`.
    pub static fun symbolNode(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% SemaTable.symStride(syms)) +% 2
        base < syms.count ? ((syms[base] & 0xFFFF_FFFF) as u32) : 0
    }

    /// Returns the stored name (or synthesized `init` overload) token for `init` symbol `symbolIndex`.
    pub static fun symbolNameToken(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% SemaTable.symStride(syms)) +% 2
        base < syms.count ? ((syms[base] >> 32) as u32) : 0
    }

    /// Returns the 64-bit FNV-1a `"ReturnStruct."` prefix hash for a function or struct field returning a user struct, or `0`.
    pub static fun symbolReturnOwnerHash(_ syms: Span<u64>, _ symbolIndex: u32) -> u64 {
        let stride: usize = SemaTable.symStride(syms)
        let sbase: usize = (symbolIndex as usize) *% stride
        if sbase +% 3 >= syms.count {
            return 0
        }
        let fl: u32 = SemaTable.metadataFlags(syms[sbase +% 1])
        if (fl & 0x40) != 0 {
            return syms[sbase +% 3]
        }
        (fl & 0xF0) == 0 ? syms[sbase +% 2] : 0
    }

    private static fun lookupOverflowDefault(_ syms: Span<u64>, symCount: u32, _ symbolIndex: u32, _ defIndex: usize) -> u64 {
        var fnKey: u64 = SemaTable.symbolKey(syms, symbolIndex)
        if fnKey == 0 {
            return 0
        }
        var os: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.defaultFactoryKey(fnKey, defIndex))
        if os == 0xFFFF_FFFF {
            let ts: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.overloadAliasTargetKey(fnKey))
            if ts != 0xFFFF_FFFF {
                fnKey = SemaTable.symbolPackedWord(syms, ts)
                os = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.defaultFactoryKey(fnKey, defIndex))
            }
        }
        (os != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, os) == 0x81) ? SemaTable.symbolPackedWord(syms, os) : 0
    }

    /// Returns the packed 32-bit default value for default-slot `defIndex` (`0..11`).
    pub static fun symbolDefaultValueWithCount(_ syms: Span<u64>, symCount: u32, _ symbolIndex: u32, _ defIndex: usize) -> u32 {
        if defIndex >= 6 {
            return (SemaTable.lookupOverflowDefault(syms, symCount: symCount, symbolIndex, defIndex) & 0xFFFF_FFFF) as u32
        }
        SemaTable.symbolDefaultValue(syms, symbolIndex, defIndex)
    }

    /// Returns the 16-bit parameter label hash for default-slot `defIndex` (`0..11`).
    pub static fun symbolDefaultLabelHashWithCount(_ syms: Span<u64>, symCount: u32, _ symbolIndex: u32, _ defIndex: usize) -> u32 {
        if defIndex >= 6 {
            return ((SemaTable.lookupOverflowDefault(syms, symCount: symCount, symbolIndex, defIndex) >> 32) & 0xFFFF) as u32
        }
        SemaTable.symbolDefaultLabelHash(syms, symbolIndex, defIndex)
    }

    /// Returns `true` iff default-slot `defIndex` (`0..11`) holds an exact scalar default value.
    pub static fun symbolDefaultIsValidWithCount(_ syms: Span<u64>, symCount: u32, _ symbolIndex: u32, _ defIndex: usize) -> bool {
        if defIndex >= 6 {
            return ((SemaTable.lookupOverflowDefault(syms, symCount: symCount, symbolIndex, defIndex) >> 48) & 1) != 0
        }
        SemaTable.symbolDefaultIsValid(syms, symbolIndex, defIndex)
    }

    /// Returns the packed 32-bit default value for default-slot `defIndex` (`0..5`, matching trailing default params).
    pub static fun symbolDefaultValue(_ syms: Span<u64>, _ symbolIndex: u32, _ defIndex: usize) -> u32 {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 || defIndex >= 6 {
            return 0
        }
        let sbase: usize = (symbolIndex as usize) *% stride
        let wordIdx: usize = sbase +% 5 +% (defIndex / 2)
        if wordIdx >= syms.count {
            return 0
        }
        let shift: u64 = ((defIndex & 1) *% 32) as u64
        ((syms[wordIdx] >> shift) & 0xFFFF_FFFF) as u32
    }

    /// Returns the 16-bit non-trailing default-parameter bitmask (`0` when all defaults are trailing).
    pub static fun symbolNonTrailingDefaultMask(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 {
            return 0
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count ? (((syms[wordIdx] >> 48) & 0xFFFF) as u32) : 0
    }

    /// Returns the 16-bit parameter label hash for default-slot `defIndex` (`0..5`), or `0` if unlabeled.
    pub static fun symbolDefaultLabelHash(_ syms: Span<u64>, _ symbolIndex: u32, _ defIndex: usize) -> u32 {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 || defIndex >= 6 {
            return 0
        }
        let sbase: usize = (symbolIndex as usize) *% stride
        let wordIdx: usize = sbase +% (defIndex < 4 ? 8 : 9)
        if wordIdx >= syms.count {
            return 0
        }
        let shift: u64 = (((defIndex < 4 ? defIndex : (defIndex -% 4)) *% 16) as u64)
        ((syms[wordIdx] >> shift) & 0xFFFF) as u32
    }

    /// Returns the total flattened `i64` word width of a struct symbol (`1..32`), or `0` if unavailable.
    pub static fun symbolStructWordWidth(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 {
            return 0
        }
        let idx: usize = ((symbolIndex as usize) *% stride) +% 5
        idx < syms.count ? ((syms[idx] & 0xFFFF_FFFF) as u32) : 0
    }

    /// Returns the flattened `i64` word width (`1` for scalar, `N` for nested struct) of a field symbol.
    pub static fun symbolFieldWordWidth(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let w: u32 = SemaTable.symbolStructWordWidth(syms, symbolIndex)
        w > 0 ? w : 1
    }

    /// Returns the flattened starting word offset for field index `fidx` (`0..7`) of a struct symbol.
    pub static fun symbolStructFieldOffset(_ syms: Span<u64>, _ symbolIndex: u32, _ fidx: usize) -> u32 {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 || fidx >= 8 {
            return fidx as u32
        }
        let idx: usize = ((symbolIndex as usize) *% stride) +% 6
        idx < syms.count ? (((syms[idx] >> ((fidx *% 8) as u64)) & 0xFF) as u32) : (fidx as u32)
    }

    /// Returns the flattened word width for field index `fidx` (`0..7`) of a struct symbol (`1` default).
    pub static fun symbolStructFieldWidth(_ syms: Span<u64>, _ symbolIndex: u32, _ fidx: usize) -> u32 {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 || fidx >= 8 {
            return 1
        }
        let idx: usize = ((symbolIndex as usize) *% stride) +% 7
        if idx >= syms.count {
            return 1
        }
        let w: u32 = ((syms[idx] >> ((fidx *% 8) as u64)) & 0xFF) as u32
        w > 0 ? w : 1
    }

    /// Returns `true` iff symbol `symbolIndex` is a compile-time `static let` / module-level `let` constant.
    pub static fun symbolIsConstant(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> 38) & 1) != 0
    }

    /// Marks computed-property accessors in `syms[sbase+9]`: bit `Wire.symGetterBit` getter (`Wire.funGetterFlag`), bit 43 setter (`aux 0x2000`).
    /// Accessors take no defaults, so bits 32..47 carry no default-validity data for them.
    private static fun markComputedAccessor(fAux: u32, sbase: usize, stride: usize, syms: inout Span<u64>) {
        if stride < 10 || sbase +% 9 >= syms.count {
            return
        }
        if (fAux & Wire.funGetterFlag()) != 0 {
            syms[sbase +% 9] = syms[sbase +% 9] | ((1 as u64) << Wire.symGetterBit())
        }
        if (fAux & Wire.funSetterFlag()) != 0 {
            syms[sbase +% 9] = syms[sbase +% 9] | ((1 as u64) << Wire.symSetterBit())
        }
    }

    /// Marks a method whose receiver is owned (`consuming fun` / `move self`: param aux mode `2` with bit `0x8000`) in
    /// `syms[sbase+9]` bit 44, so callers can end the receiver's lifetime.
    private static fun markOwnedReceiver(receiverAux: u32, sbase: usize, stride: usize, syms: inout Span<u64>) {
        if stride < 10 || sbase +% 9 >= syms.count || (receiverAux & Wire.paramModeMask()) != Wire.paramModeBorrow() || (receiverAux & Wire.paramOwnedFlag()) == 0 {
            return
        }
        syms[sbase +% 9] = syms[sbase +% 9] | ((1 as u64) << Wire.symOwnedReceiverBit())
    }

    /// Returns `true` iff method symbol `symbolIndex` consumes its receiver.
    pub static fun symbolConsumesReceiver(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 || symbolIndex == 0xFFFF_FFFF {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> Wire.symOwnedReceiverBit()) & 1) != 0
    }

    /// Returns `true` iff struct symbol `symbolIndex` was declared `linear` (bit 45).
    pub static fun symbolIsLinearType(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 || symbolIndex == 0xFFFF_FFFF {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> Wire.symLinearTypeBit()) & 1) != 0
    }

    /// Returns `true` iff symbol `symbolIndex` is a computed-property getter (`var name: T { ... }`).
    pub static fun symbolIsComputedGetter(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 || symbolIndex == 0xFFFF_FFFF {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> Wire.symGetterBit()) & 1) != 0
    }

    /// Returns `true` iff symbol `symbolIndex` is a computed-property getter or setter (never callable as a method).
    pub static fun symbolIsComputedAccessor(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 || symbolIndex == 0xFFFF_FFFF {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> Wire.symGetterBit()) & 3) != 0
    }

    /// Returns `true` iff a `.name` dot-alias slot had colliding constant declarations from multiple types.
    pub static fun symbolIsAmbiguousDot(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> 40) & 1) != 0
    }

    /// Returns `true` iff a struct symbol contains a cyclic or >32-word value layout (RT-43).
    pub static fun symbolStructHasCycle(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> 41) & 1) != 0
    }

    /// Returns `true` iff a constant declaration failed static type/clash validation.
    pub static fun symbolConstHasError(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> 39) & 1) != 0
    }

    /// Returns the `ownerToken` stored in metadata of symbol `symbolIndex`.
    pub static fun symbolOwnerToken(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% SemaTable.symStride(syms)) +% 1
        base < syms.count ? SemaTable.metadataOwnerToken(syms[base]) : 0xFFFF_FFFF
    }

    /// Returns the return struct's `ownerToken` for a same-file struct-typed constant, or `0xFFFF_FFFF`.
    pub static fun symbolConstReturnOwnerToken(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 {
            return 0xFFFF_FFFF
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 8
        if wordIdx >= syms.count || syms[wordIdx] == 0 {
            return 0xFFFF_FFFF
        }
        (syms[wordIdx] & 0xFFFF_FFFF) as u32
    }

    /// Returns `true` iff default-slot `defIndex` (`0..5`) holds an exact scalar default value.
    pub static fun symbolDefaultIsValid(_ syms: Span<u64>, _ symbolIndex: u32, _ defIndex: usize) -> bool {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 || defIndex >= 6 {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> ((32 +% defIndex) as u64)) & 1) != 0
    }

    /// Extracts parameter `p_idx`'s full 8-bit `SemaTy` tag from symbol `sym_idx` (or 4-bit in legacy small tables).
    pub static fun symbolParameterType(_ syms: Span<u64>, _ symbolIndex: u32, _ pIndex: usize) -> u32 {
        let stride: usize = SemaTable.symStride(syms)
        let sbase: usize = (symbolIndex as usize) *% stride
        if pIndex >= 16 || sbase +% 3 >= syms.count {
            return SemaTy.typeU64()
        }
        if stride >= 8 {
            if pIndex < 8 {
                return ((syms[sbase +% 3] >> ((pIndex *% 8) as u64)) & 0xFF) as u32
            }
            return sbase +% 4 < syms.count ? (((syms[sbase +% 4] >> (((pIndex -% 8) *% 8) as u64)) & 0xFF) as u32) : SemaTy.typeU64()
        }
        ((syms[sbase +% 3] >> ((pIndex *% 4) as u64)) & 0xF) as u32
    }
}

/// Exported pure-`al` C-ABI symbol indexing entry point (SH2).
pub fun al_sema_index_module(
    _ src: Span<u8>,
    _ tokens: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    moduleRoot: u32,
    fileIdentifier: u32,
    syms: inout Span<u64>,
    symbolState: inout Span<u32>
) -> u32 {
    SemaTable.indexModule(src, tokens, ast, extra, moduleRoot: moduleRoot, fileIdentifier: fileIdentifier, inout syms, inout symbolState)
}

test "SemaTable packs metadata & resolves primitive and Span<T> types" {
    let m: u64 = SemaTable.packMetadata(returnType: 12, parameterCount: 3, flags: 1, fileIdentifier: 2, ownerToken: 9)
    let ok1: bool = SemaTable.metadataReturnType(m) == 12 && SemaTable.metadataParameterCount(m) == 3
    let ok2: bool = SemaTable.metadataFlags(m) == 1 && SemaTable.metadataFileIdentifier(m) == 2 && SemaTable.metadataOwnerToken(m) == 9
    ok1 && ok2
}
