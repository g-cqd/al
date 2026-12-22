/// Pure-`al` Stage-1 Symbol & Type Table (SH2).
///
/// Resolves types (`u8`..`usize`, `bool`, `void`, `Str`, `Span<T>`) and indexes all top-level
/// functions and `struct` static methods into a flat L1-resident `Span<u64>` symbol table
/// (stride-4 words per symbol: `[name_hash, meta, node_and_file, packed_param_types]`).
proven mod compiler.sema.symbols_meta

use compiler.sema.symbols_ty

use compiler.abi.wire
use compiler.ast.arena
use compiler.parser.cursor

/// Compact 4-bit type tags (`0..15`) for Stage-1 self-hosting (`bootstrap/` subset).
pub struct SemaMeta {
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
            case 0x3869 { SemaTy.typeI8() }
            case 0x363169 { SemaTy.typeI16() }
            case 0x323369 { SemaTy.typeI32() }
            case 0x343669 { SemaTy.typeI64() }
            case 0x657A697375 { SemaTy.typeUsize() }
            case 0x323366 { SemaTy.typeF32() }
            case 0x343666 { SemaTy.typeF64() }
            default { 0 }
        }
    }

    /// Maps a pointee `SemaTy` code to its typed pointer `*T` code (`30..39`).
    private static fun resolvePointerType(_ inner: u32) -> u32 {
        switch inner {
            case 3 { 37 }
            case 4 { 31 }
            case 5, 8 { 32 }
            case 6 { 33 }
            case 7 { 34 }
            case 19 { 35 }
            case 20 { 36 }
            case 40 { 39 }
            case 41 { 38 }
            default { 30 }
        }
    }

    private static fun resolveSpanType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, innerNode: u32) -> u32 {
        switch SemaMeta.resolveType(src, tokens, ast, innerNode) {
            case 2 { SemaTy.typeSpanU8() }
            case 3 { SemaTy.typeSpanU16() }
            case 40 { SemaTy.typeSpanI8() }
            case 41 { SemaTy.typeSpanI16() }
            case 4 { SemaTy.typeSpanU32() }
            case 6 { SemaTy.typeSpanI32() }
            case 5 { SemaTy.typeSpanU64() }
            case 7 { SemaTy.typeSpanI64() }
            case 8 { SemaTy.typeSpanUsize() }
            case 19 { SemaTy.typeSpanF32() }
            case 20 { SemaTy.typeSpanF64() }
            case 16 { SemaTy.typeSpanObj() }
            default { SemaTy.typeSpanU8() }
        }
    }

    private static fun resolveTypeWord(_ w: u64) -> u32 {
        switch w {
            case 0x64696F76 { SemaTy.typeVoid() } // void
            case 0x6C6F6F62 { SemaTy.typeBool() } // bool
            case 0x3875 { SemaTy.typeU8() } // u8
            case 0x363175 { SemaTy.typeU16() } // u16
            case 0x3869 { SemaTy.typeI8() } // i8
            case 0x363169 { SemaTy.typeI16() } // i16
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

    private static fun resolveNamedTypeWord(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ typeNode: u32, w: u64, len: usize) -> u32 {
        if w == 0x6E617053 && len == 4 { return SemaMeta.resolveSpanType(src, tokens, ast, innerNode: AstArena.nodeA(ast, typeNode)) }
        if w == 0x34646D6953 && len == 5 && SemaMeta.resolveType(src, tokens, ast, AstArena.nodeA(ast, typeNode)) == SemaTy.typeF32() {
            return SemaTy.typeSimd4F32()
        }
        SemaMeta.resolveTypeWord(w)
    }

    pub static fun resolveType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ typeNode: u32) -> u32 {
        if typeNode == 0 { return SemaTy.typeVoid() }
        let taux: u32 = AstArena.nodeAux(ast, typeNode)
        if (taux & 3168) != 0 { return SemaTy.typeUser() }
        if (taux & 128) != 0 {
            return SemaMeta.resolvePointerType(SemaMeta.resolveType(src, tokens, ast, AstArena.nodeA(ast, typeNode)))
        }
        if (taux & 16) != 0 { return SemaTy.typeString() }
        let ti = AstArena.nodeToken(ast, typeNode) as usize
        if ti >= tokens.count { return SemaTy.typeU64() }
        let tok: u64 = tokens[ti]
        let len: usize = tokenLength(tok)
        let off: usize = tokenOffset(tok)
        if len == 0 || off +% len > src.count { return SemaTy.typeU64() }
        if len > 8 { return SemaTy.typeUser() }
        var w: u64 = 0
        for i in 0..len { w = w | ((src[off +% i] as u64) << ((i *% 8) as u64)) }
        SemaMeta.resolveNamedTypeWord(src, tokens, ast, typeNode, w: w, len: len)
    }

    /// Resolves `typeNode` consulting `syms` so registered `enum` types lower to `u32` (tag) and
    /// generic single-uppercase type parameters (`T`/`U`/`K`/`V` with no struct/enum symbol) lower to `u64` (word-sized scalar).
    pub static fun qualHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, nameToken: u32) -> u64 {
        if ownerToken == 0xFFFF_FE01 || ownerToken == 0xFFFF_FE02 {
            return SemaMeta.qualHashFromPrefix(SemaMeta.ownerPrefixHash(src, tokens, ownerToken: ownerToken), src, tokens, nameToken: nameToken)
        }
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
    pub static fun symStride(_ syms: Span<u64>) -> usize {
        syms.count >= 40_960 ? 10 : (syms.count >= 16_384 ? 8 : 4)
    }
    pub static fun symbolFlags(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% SemaMeta.symStride(syms)) +% 1
        base < syms.count ? SemaMeta.metadataFlags(syms[base]) : 0
    }

    /// Extracts `param_cnt` (or field index / enum tag) of symbol `sym_idx`.
    pub static fun symMask(_ syms: Span<u64>) -> usize { syms.count >= 32_768 ? 4095 : 2047 }

    /// Computes a nonzero 16-bit FNV-1a label hash (`1..65535`) for parameter/argument matching, or `0` for `_`/unlabeled.
    pub static fun lookup(_ syms: Span<u64>, symbolCount: u32, _ hash: u64) -> u32 {
        let key: u64 = hash != 0 ? hash : 1
        let stride: usize = SemaMeta.symStride(syms)
        if syms.count >= 8192 {
            let mask: usize = SemaMeta.symMask(syms)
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
        let n = symbolCount as usize
        for i in 0..n {
            let base: usize = i *% stride
            if base < syms.count && syms[base] == key {
                return i as u32
            }
        }
        0xFFFF_FFFF
    }

    private static fun isSingleUpperGenericParam(_ src: Span<u8>, _ tokens: Span<u64>, tn: u32) -> bool {
        if (tn as usize) >= tokens.count || tokenLength(tokens[tn as usize]) != 1 { return false }
        let off: usize = tokenOffset(tokens[tn as usize])
        off < src.count && src[off] >= 65 && src[off] <= 90
    }

    /// Extracts the return type tag of symbol `sym_idx`.
    pub static fun resolveTypeWithSyms(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ typeNode: u32) -> u32 {
        let base: u32 = SemaMeta.resolveType(src, tokens, ast, typeNode)
        if base != SemaTy.typeUser() || typeNode == 0 || (AstArena.nodeAux(ast, typeNode) & 3168) != 0 { return base }
        let tn: u32 = AstArena.nodeToken(ast, typeNode)
        let sidx: u32 = SemaMeta.lookup(syms, symbolCount: symbolCount, SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: tn))
        if sidx != 0xFFFF_FFFF {
            let sfl: u32 = SemaMeta.symbolFlags(syms, sidx)
            if sfl == 0x80 || sfl == 0x04 {
                let b: usize = ((sidx as usize) *% SemaMeta.symStride(syms)) +% 1
                return b < syms.count ? SemaMeta.metadataReturnType(syms[b]) : SemaTy.typeU32()
            }
            return base
        }
        SemaMeta.isSingleUpperGenericParam(src, tokens, tn: tn) ? SemaTy.typeU64() : base
    }

    /// Computes the 64-bit FNV-1a prefix hash of `Owner.` (for chaining member/call lookups across modules), or `0` if invalid.
    pub static fun ownerPrefixHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32) -> u64 {
        if ownerToken == 0xFFFF_FE01 { return 0x4F26_D9DC_02B1_8F78 }
        if ownerToken == 0xFFFF_FE02 { return 0xD482_C29F_3369_5161 }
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
        SemaMeta.qualHashFromPrefix((14_695_981_039_346_656_037 ^ 0x2E) *% 1_099_511_628_211, src, tokens, nameToken: nameToken)
    }

    /// Computes a deterministic 64-bit hash for `owner.name` (or just `name` when `owner_tok == 0xFFFF_FFFF`).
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
        let tag = (((h ^ (h >> 32)) ^ (h >> 16)) & 0xFFFF) as u32
        tag != 0 ? tag : 1
    }

    pub static fun findInsertSlot(_ syms: Span<u64>, _ key: u64, fallbackIndex: usize) -> usize {
        if syms.count < 8192 {
            return fallbackIndex
        }
        let stride: usize = SemaMeta.symStride(syms)
        let mask: usize = SemaMeta.symMask(syms)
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
        let s: u32 = SemaMeta.lookup(syms, symbolCount: symCount, SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerToken))
        s != 0xFFFF_FFFF && SemaMeta.symbolFlags(syms, s) == 0x80
    }

    pub static fun isSpanSemaTy(_ st: u32) -> bool {
        (st >= 10 && st <= 12) || (st >= 21 && st <= 24) || st == 28 || st == 29 || (st >= 43 && st <= 45)
    }

    pub static fun resolveSelfSemaTy(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, ownerToken: u32) -> u32 {
        if ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count {
            let prim: u32 = SemaMeta.resolvePrimitiveToken(src, tokens[ownerToken as usize])
            if prim != 0 { return prim }
            let s: u32 = SemaMeta.lookup(syms, symbolCount: symCount, SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerToken))
            let mb: usize = ((s as usize) *% SemaMeta.symStride(syms)) +% 1
            if s != 0xFFFF_FFFF && mb < syms.count && SemaMeta.metadataFlags(syms[mb]) == 0x80 && SemaMeta.metadataReturnType(syms[mb]) != SemaTy.typeUser() {
                return SemaTy.typeU32()
            }
        }
        SemaTy.typeUser()
    }

    pub static fun resolveTypeForOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32,
        ownerToken: u32, _ typeNode: u32
    ) -> u32 {
        if typeNode != 0 && ownerToken != 0xFFFF_FFFF {
            let ti = AstArena.nodeToken(ast, typeNode) as usize
            if ti < tokens.count && AstArena.tokenIsWord(src, tokens[ti], 0x666C6553, len: 4) {
                return SemaMeta.resolveSelfSemaTy(src, tokens, syms, symCount: symbolCount, ownerToken: ownerToken)
            }
        }
        SemaMeta.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: symbolCount, typeNode)
    }

    pub static fun resolvePackedParamTy(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32,
        ownerToken: u32, pnode: u32, isNative: bool
    ) -> u32 {
        let paux: u32 = AstArena.nodeAux(ast, pnode) & 3
        if paux == 3 { return SemaTy.typeString() }
        if paux == 2 {
            let st: u32 = SemaMeta.resolveSelfSemaTy(src, tokens, syms, symCount: symCount, ownerToken: ownerToken)
            if st == SemaTy.typeUser() && (AstArena.nodeAux(ast, pnode) & Wire.paramOwnedFlag()) == 0 {
                return SemaTy.typeString()
            }
            return st
        }
        let baseTy: u32 = SemaMeta.resolveTypeForOwner(src, tokens, ast, syms, symbolCount: symCount, ownerToken: ownerToken, AstArena.nodeA(ast, pnode))
        let isSpan: bool = SemaMeta.isSpanSemaTy(baseTy)
        (isNative && isSpan) || (paux == 1 && !isSpan && baseTy != SemaTy.typeString()) ? SemaTy.typeString() : baseTy
    }

    pub static fun hexDigit(_ ch: u8) -> u64 {
        if ch >= 48 && ch <= 57 {
            return (ch -% 48) as u64
        }
        if ch >= 65 && ch <= 70 {
            return (ch -% 55) as u64
        }
        (ch >= 97 && ch <= 102) ? ((ch -% 87) as u64) : 99
    }

    pub static fun intRadix(_ src: Span<u8>, off: usize, len: usize) -> u64 {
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

    pub static fun parseIntValChecked(_ src: Span<u8>, _ tok: u64) -> u64 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len == 0 || off +% len > src.count {
            return 0x2_0000_0000
        }
        let radix: u64 = SemaMeta.intRadix(src, off: off, len: len)
        let start: usize = radix != 10 ? 2 : 0
        var v: u64 = 0
        for i in start..len {
            let ch: u8 = src[off +% i]
            if ch == 95 {
                continue
            }
            let d: u64 = SemaMeta.hexDigit(ch)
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

    pub static fun packIntDefault(_ src: Span<u8>, _ tok: u64, isNeg: bool, isSignedParam: bool) -> u64 {
        let v: u64 = SemaMeta.parseIntValChecked(src, tok)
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

    pub static fun parseSciExp(_ src: Span<u8>, from: usize, end: usize) -> i64 {
        var idx: usize = from
        var neg = false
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

    pub static fun finishPackedFloat(mantIn: u64, expIn: i64, isNeg: bool) -> u64 {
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
}
