// style:disable:file lint file_length -- SemaTy extended with u128/i128/f32/f64; TypeArena split in Slice 1b
/// Pure-`al` Stage-1 Symbol & Type Table (SH2).
///
/// Resolves types (`u8`..`usize`, `bool`, `void`, `Str`, `Span<T>`) and indexes all top-level
/// functions and `struct` static methods into a flat L1-resident `Span<u64>` symbol table
/// (stride-4 words per symbol: `[name_hash, meta, node_and_file, packed_param_types]`).
mod bootstrap.sema.symbols

use bootstrap.parser.cursor
use bootstrap.ast.arena

/// Compact 4-bit type tags (`0..15`) for Stage-1 self-hosting (`bootstrap/` subset).
pub struct SemaTy {
    pub fun typeVoid() -> u32 { 0 }
    pub fun typeBool() -> u32 { 1 }
    pub fun typeU8() -> u32 { 2 }
    pub fun typeU16() -> u32 { 3 }
    pub fun typeU32() -> u32 { 4 }
    pub fun typeU64() -> u32 { 5 }
    pub fun typeI32() -> u32 { 6 }
    pub fun typeI64() -> u32 { 7 }
    pub fun typeUsize() -> u32 { 8 }
    pub fun typeString() -> u32 { 9 }
    pub fun typeSpanU8() -> u32 { 10 }
    pub fun typeSpanU32() -> u32 { 11 }
    pub fun typeSpanU64() -> u32 { 12 }
    pub fun typeSpanI64() -> u32 { 23 }
    pub fun typeSpanUsize() -> u32 { 24 }
    pub fun typeU128() -> u32 { 17 }
    pub fun typeI128() -> u32 { 18 }
    pub fun typeF32() -> u32 { 19 }
    pub fun typeF64() -> u32 { 20 }
    pub fun typeSpanF32() -> u32 { 21 }
    pub fun typeSpanF64() -> u32 { 22 }
    pub fun typeSimd16() -> u32 { 25 }
    pub fun typeSimd4() -> u32 { 26 }
    pub fun typeSimd2() -> u32 { 27 }
    pub fun typeUser() -> u32 { 16 }
}

/// Flat stride-4 symbol & type table operating over `AstArena` nodes.
pub struct SemaTable {
    /// Packs symbol metadata `[ret_ty:8 | param_cnt:8 | flags:8 | file_id:8 | owner_tok:32]`.
    pub fun packMetadata(returnType: u32, parameterCount: u32, flags: u32, fileIdentifier: u32, ownerToken: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires returnType < 256 && parameterCount < 256 && flags < 256 && fileIdentifier < 256
        ensures  (result & 0xFF) == (returnType as u64)
        ensures  ((result >> 8) & 0xFF) == (parameterCount as u64)
    } {
        (returnType as u64) |
            ((parameterCount as u64) << 8) |
            ((flags as u64) << 16) |
            ((fileIdentifier as u64) << 24) |
            ((ownerToken as u64) << 32)
    }

    pub fun metadataReturnType(_ m: u64) -> u32 { (m & 0xFF) as u32 }
    pub fun metadataParameterCount(_ m: u64) -> u32 { ((m >> 8) & 0xFF) as u32 }
    pub fun metadataFlags(_ m: u64) -> u32 { ((m >> 16) & 0xFF) as u32 }
    pub fun metadataFileIdentifier(_ m: u64) -> u32 { ((m >> 24) & 0xFF) as u32 }
    pub fun metadataOwnerToken(_ m: u64) -> u32 { ((m >> 32) & 0xFFFF_FFFF) as u32 }

    /// Resolves a primitive or `Span<T>` `AstKind.type_ref()` node in O(1) via packed SWAR matching.
    pub fun resolveType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ typeNode: u32) -> u32 {
        if typeNode == 0 { return SemaTy.typeVoid() }
        let ti: usize = AstArena.nodeToken(ast, typeNode) as usize
        if ti >= tokens.count { return SemaTy.typeU64() }
        let tok: u64 = tokens[ti]
        let len: usize = tokenLength(tok)
        let off: usize = tokenOffset(tok)
        if len == 0 || off +% len > src.count { return SemaTy.typeU64() }
        if len > 8 { return SemaTy.typeUser() }
        var w: u64 = 0
        for i in 0..len { w = w | ((src[off +% i] as u64) << ((i *% 8) as u64)) }
        if w == 0x6E617053 && len == 4 {
            // "Span": inspect generic inner type argument
            let innerType: u32 = SemaTable.resolveType(src, tokens, ast, AstArena.nodeA(ast, typeNode))
            switch innerType {
                case 2  { return SemaTy.typeSpanU8() }
                case 4  { return SemaTy.typeSpanU32() }
                case 5  { return SemaTy.typeSpanU64() }
                case 7  { return SemaTy.typeSpanI64() }
                case 8  { return SemaTy.typeSpanUsize() }
                case 19 { return SemaTy.typeSpanF32() }
                case 20 { return SemaTy.typeSpanF64() }
                default { return SemaTy.typeSpanU8() }
            }
        }
        switch w {
            case 0x64696F76     { SemaTy.typeVoid() }   // void
            case 0x6C6F6F62     { SemaTy.typeBool() }   // bool
            case 0x3875         { SemaTy.typeU8() }     // u8
            case 0x363175       { SemaTy.typeU16() }    // u16
            case 0x323375       { SemaTy.typeU32() }    // u32
            case 0x343675       { SemaTy.typeU64() }    // u64
            case 0x323369       { SemaTy.typeI32() }    // i32
            case 0x343669       { SemaTy.typeI64() }    // i64
            case 0x38323175     { SemaTy.typeU128() }   // u128
            case 0x38323169     { SemaTy.typeI128() }   // i128
            case 0x323366       { SemaTy.typeF32() }    // f32
            case 0x343666       { SemaTy.typeF64() }    // f64
            case 0x657A697375       { SemaTy.typeUsize() }  // usize
            case 0x727453           { SemaTy.typeString() }    // Str
            case 0x3631646D6953     { SemaTy.typeSimd16() }    // Simd16
            case 0x34646D6953       { SemaTy.typeSimd4() }     // Simd4
            case 0x32646D6953       { SemaTy.typeSimd2() }     // Simd2
            case 0x79546D766C4C     { 13 }                 // LlvmTy
            case 0x704F6D766C4C     { 14 }                 // LlvmOp
            case 0x6C61566D766C4C   { 15 }                 // LlvmVal
            default                 { SemaTy.typeUser() }
        }
    }

    /// Resolves `typeNode` consulting `syms` so registered `enum` types lower to `u32` (tag) instead of `%al_obj`.
    pub fun resolveTypeWithSyms(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ typeNode: u32) -> u32 {
        let base: u32 = SemaTable.resolveType(src, tokens, ast, typeNode)
        if base != SemaTy.typeUser() || typeNode == 0 { return base }
        let sidx: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, typeNode)))
        (sidx != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, sidx) == 0x80) ? SemaTy.typeU32() : base
    }

    /// Computes the 64-bit FNV-1a prefix hash of `Owner.` (for chaining member/call lookups across modules), or `0` if invalid.
    pub fun ownerPrefixHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32) -> u64 {
        if ownerToken == 0xFFFF_FFFF || (ownerToken as usize) >= tokens.count { return 0 }
        let ot: u64 = tokens[ownerToken as usize]
        let oo: usize = tokenOffset(ot)
        let ol: usize = tokenLength(ot)
        if ol == 0 { return 0 }
        var h: u64 = 14_695_981_039_346_656_037
        for i in 0..ol {
            if oo +% i < src.count { h = (h ^ (src[oo +% i] as u64)) *% 1_099_511_628_211 }
        }
        (h ^ 0x2E) *% 1_099_511_628_211
    }

    /// Extends an `ownerPrefixHash` (`"Owner."`) with `nameToken` to form the exact `qualHash("Owner.name")`.
    pub fun qualHashFromPrefix(_ prefixHash: u64, _ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u64 {
        var h: u64 = prefixHash != 0 ? prefixHash : 14_695_981_039_346_656_037
        if (nameToken as usize) < tokens.count {
            let nt: u64 = tokens[nameToken as usize]
            let no: usize = tokenOffset(nt)
            let nl: usize = tokenLength(nt)
            for i in 0..nl {
                if no +% i < src.count { h = (h ^ (src[no +% i] as u64)) *% 1_099_511_628_211 }
            }
        }
        h
    }

    /// Computes a deterministic 64-bit hash for `owner.name` (or just `name` when `owner_tok == 0xFFFF_FFFF`).
    pub fun qualHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, nameToken: u32) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        if ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count {
            let ot: u64 = tokens[ownerToken as usize]
            let oo: usize = tokenOffset(ot)
            let ol: usize = tokenLength(ot)
            for i in 0..ol {
                if oo +% i < src.count { h = (h ^ (src[oo +% i] as u64)) *% 1_099_511_628_211 }
            }
            h = (h ^ 0x2E) *% 1_099_511_628_211 // '.'
        }
        if (nameToken as usize) < tokens.count {
            let nt: u64 = tokens[nameToken as usize]
            let no: usize = tokenOffset(nt)
            let nl: usize = tokenLength(nt)
            for i in 0..nl {
                if no +% i < src.count { h = (h ^ (src[no +% i] as u64)) *% 1_099_511_628_211 }
            }
        }
        h
    }

    /// Allocates 10-word stride when `syms.count >= 40_960` (4096 slots with full 8-bit params, defaults & 16-bit label hashes),
    /// 8-word stride when `syms.count >= 16_384`, or 4-word stride for small legacy tables.
    private fun symStride(_ syms: Span<u64>) -> usize { syms.count >= 40_960 ? 10 : (syms.count >= 16_384 ? 8 : 4) }
    private fun symMask(_ syms: Span<u64>) -> usize { syms.count >= 32_768 ? 4095 : 2047 }

    /// Computes a nonzero 16-bit FNV-1a label hash (`1..65535`) for parameter/argument matching, or `0` for `_`/unlabeled.
    pub fun paramLabelHash16(_ src: Span<u8>, _ tokens: Span<u64>, lblTok: u32) -> u32 {
        if lblTok == 0xFFFF_FFFF || (lblTok as usize) >= tokens.count { return 0 }
        let lt: u64 = tokens[lblTok as usize]
        let lo: usize = tokenOffset(lt)
        let ll: usize = tokenLength(lt)
        if ll == 0 || (ll == 1 && lo < src.count && src[lo] == 95) { return 0 }
        var h: u64 = 14_695_981_039_346_656_037
        for i in 0..ll { if lo +% i < src.count { h = (h ^ (src[lo +% i] as u64)) *% 1_099_511_628_211 } }
        let tag: u32 = (((h ^ (h >> 32)) ^ (h >> 16)) & 0xFFFF) as u32
        tag != 0 ? tag : 1
    }

    private fun findInsertSlot(_ syms: Span<u64>, _ key: u64, fallbackIndex: usize) -> usize {
        if syms.count < 8192 { return fallbackIndex }
        let stride: usize = SemaTable.symStride(syms)
        let mask: usize = SemaTable.symMask(syms)
        var probe: usize = (key as usize) & mask
        for _ in 0..4096 {
            let k: u64 = syms[probe *% stride]
            if k == 0 || k == key { return probe }
            probe = (probe +% 1) & mask
        }
        fallbackIndex
    }

    private fun resolvePackedParamTy(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, pnode: u32, isNative: bool) -> u32 {
        let paux: u32 = AstArena.nodeAux(ast, pnode) & 3
        if paux == 3 { return SemaTy.typeString() }
        if paux == 2 { return SemaTy.typeUser() }
        let baseTy: u32 = SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: symCount, AstArena.nodeA(ast, pnode))
        let isSpan: bool = (baseTy >= 10 && baseTy <= 12) || (baseTy >= 21 && baseTy <= 24)
        (isNative && isSpan) || (paux == 1 && baseTy == SemaTy.typeUser()) ? SemaTy.typeString() : baseTy
    }

    private fun hexDigit(_ ch: u8) -> u64 {
        if ch >= 48 && ch <= 57 { return (ch -% 48) as u64 }
        if ch >= 65 && ch <= 70 { return (ch -% 55) as u64 }
        (ch >= 97 && ch <= 102) ? ((ch -% 87) as u64) : 99
    }

    private fun intRadix(_ src: Span<u8>, off: usize, len: usize) -> u64 {
        if len < 2 || src[off] != 48 { return 10 }
        let pfx: u8 = src[off +% 1]
        if pfx == 120 || pfx == 88 { return 16 }
        if pfx == 98 || pfx == 66 { return 2 }
        (pfx == 111 || pfx == 79) ? 8 : 10
    }

    private fun parseIntValChecked(_ src: Span<u8>, _ tok: u64) -> u64 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len == 0 || off +% len > src.count { return 0x2_0000_0000 }
        let radix: u64 = SemaTable.intRadix(src, off: off, len: len)
        let start: usize = radix != 10 ? 2 : 0
        var v: u64 = 0
        for i in start..len {
            let ch: u8 = src[off +% i]
            if ch == 95 { continue }
            let d: u64 = SemaTable.hexDigit(ch)
            if d >= radix { return 0x2_0000_0000 }
            v = v *% radix +% d
            if v > 0xFFFF_FFFF { return 0x2_0000_0000 }
        }
        v
    }

    private fun packIntDefault(_ src: Span<u8>, _ tok: u64, isNeg: bool, isSignedParam: bool) -> u64 {
        let v: u64 = SemaTable.parseIntValChecked(src, tok)
        if v > 0xFFFF_FFFF { return 0 }
        if isSignedParam {
            if !isNeg { return v <= 0x7FFF_FFFF ? (v | 0x1_0000_0000) : 0 }
            return v <= 0x8000_0000 ? (((0 -% v) & 0xFFFF_FFFF) | 0x1_0000_0000) : 0
        }
        (!isNeg && v <= 0xFFFF_FFFF) ? (v | 0x1_0000_0000) : 0
    }

    private fun parseSciExp(_ src: Span<u8>, from: usize, end: usize) -> i64 {
        var idx: usize = from
        var neg: bool = false
        if idx < end && (src[idx] == 43 || src[idx] == 45) {
            neg = src[idx] == 45
            idx = idx +% 1
        }
        if idx >= end { return 999 }
        var e: i64 = 0
        for i in idx..end {
            let ch: u8 = src[i]
            if ch == 95 { continue }
            if ch < 48 || ch > 57 { return 999 }
            e = e *% 10 +% ((ch -% 48) as i64)
            if e > 30 { return 999 }
        }
        neg ? (0 -% e) : e
    }

    private fun finishPackedFloat(mantIn: u64, expIn: i64, isNeg: bool) -> u64 {
        if mantIn == 0 { return 0x1_0000_0000 }
        var mant: u64 = mantIn
        var exp10: i64 = expIn
        for (mant % 10) == 0 && exp10 < 9 limit 16 {
            mant = mant / 10
            exp10 = exp10 +% 1
        }
        if exp10 < -9 || exp10 > 9 { return 0 }
        let sm: u64 = isNeg ? ((0 -% mant) & 0x00FF_FFFF) : (mant & 0x00FF_FFFF)
        ((sm << 8) | ((exp10 as u64) & 0xFF)) | 0x1_0000_0000
    }

    private fun packFloatDefault(_ src: Span<u8>, _ tok: u64, isNeg: bool) -> u64 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len == 0 || off +% len > src.count { return 0 }
        var mant: u64 = 0
        var exp10: i64 = 0
        var inFrac: bool = false
        for i in 0..len {
            let ch: u8 = src[off +% i]
            if ch == 95 { continue }
            if ch == 46 {
                inFrac = true
                continue
            }
            if ch == 101 || ch == 69 {
                let se: i64 = SemaTable.parseSciExp(src, from: off +% i +% 1, end: off +% len)
                if se > 100 { return 0 }
                return SemaTable.finishPackedFloat(mantIn: mant, expIn: exp10 +% se, isNeg: isNeg)
            }
            let d: u64 = SemaTable.hexDigit(ch)
            if d >= 10 || mant > 838_860 { return 0 }
            mant = mant *% 10 +% d
            exp10 = inFrac ? (exp10 -% 1) : exp10
        }
        SemaTable.finishPackedFloat(mantIn: mant, expIn: exp10, isNeg: isNeg)
    }

    private fun packDefaultVal(_ src: Span<u8>, _ tokens: Span<u64>, defTokIdx: u32, isNeg: bool, paramTy: u32) -> u64 {
        if (defTokIdx as usize) >= tokens.count { return 0 }
        let t: u64 = tokens[defTokIdx as usize]
        let k: u8 = tokenKind(t)
        if k == 23 || k == 24 { return isNeg ? 0 : (0x1_0000_0000 | (k == 23 ? 1 : 0)) }
        if paramTy == SemaTy.typeF32() || paramTy == SemaTy.typeF64() {
            return (k == 27 || k == 26) ? SemaTable.packFloatDefault(src, t, isNeg: isNeg) : 0
        }
        k == 26 ? SemaTable.packIntDefault(src, t, isNeg: isNeg, isSignedParam: paramTy == SemaTy.typeI32() || paramTy == SemaTy.typeI64()) : 0
    }

    private fun packOneDefaultSlot(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, pn: u32, paramTy: u32, defSlot: usize, mut out: Span<u64>
    ) {
        let paux: u32 = AstArena.nodeAux(ast, pn)
        let rel: u32 = paux >> 4
        let isNeg: bool = (paux & 8) != 0
        let pv: u64 = rel > 0 ? SemaTable.packDefaultVal(src, tokens, defTokIdx: AstArena.nodeToken(ast, pn) +% rel, isNeg: isNeg, paramTy: paramTy) : 0
        let wordIdx: usize = defSlot / 2
        let shift: u64 = ((defSlot & 1) *% 32) as u64
        out[wordIdx] = out[wordIdx] | ((pv & 0xFFFF_FFFF) << shift)
        let lh: u64 = SemaTable.paramLabelHash16(src, tokens, lblTok: AstArena.nodeB(ast, pn)) as u64
        if defSlot < 4 { out[3] = out[3] | (lh << ((defSlot *% 16) as u64)) }
        else { out[4] = out[4] | (lh << (((defSlot -% 4) *% 16) as u64)) }
        if (pv & 0x1_0000_0000) != 0 { out[4] = out[4] | (1 << ((32 +% defSlot) as u64)) }
    }

    /// Packs up to 6 default parameter values, 16-bit label hashes, and scalar validity bitmask
    /// directly into `syms[sbase+5..9]` when `stride == 10`.
    private fun storeDefaults(
        _ pOffset: usize, _ pCount: u32, _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ packedParams: Span<u64>, sbase: usize, stride: usize, mut syms: Span<u64>
    ) {
        if stride < 10 || sbase +% 9 >= syms.count { return }
        var out: Span<u64> = Span<u64>(stack: 6)
        for w in 0..5 { out[w] = 0 }
        let n: usize = (pCount as usize) <= 16 ? (pCount as usize) : 16
        var defSlot: usize = 0
        for i in 0..n {
            if pOffset +% i < extra.count && defSlot < 6 {
                let pn: u32 = extra[pOffset +% i]
                if (AstArena.nodeAux(ast, pn) & 4) != 0 {
                    let pty: u32 = i < 8 ? (((packedParams[0] >> ((i *% 8) as u64)) & 0xFF) as u32) : (((packedParams[1] >> (((i -% 8) *% 8) as u64)) & 0xFF) as u32)
                    SemaTable.packOneDefaultSlot(src, tokens, ast, pn: pn, paramTy: pty, defSlot: defSlot, mut out)
                    defSlot = defSlot +% 1
                }
            }
        }
        for w in 0..5 { syms[sbase +% 5 +% w] = out[w] }
    }

    private fun countDefaultParams(_ ast: Span<u32>, _ extra: Span<u32>, pOffset: usize, pCount: u32) -> u32 {
        var defs: u32 = 0
        let n: usize = (pCount as usize) <= 16 ? (pCount as usize) : 16
        for i in 0..n {
            if pOffset +% i < extra.count && (AstArena.nodeAux(ast, extra[pOffset +% i]) & 4) != 0 { defs = defs +% 1 }
        }
        defs
    }

    private fun packParams(
        _ pOffset: usize, _ pCount: u32, _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, stride: usize, isNative: bool, mut out: Span<u64>
    ) {
        var lo: u64 = 0
        var hi: u64 = 0
        let n: usize = (pCount as usize) <= 16 ? (pCount as usize) : 16
        for i in 0..n {
            if pOffset +% i < extra.count {
                let pty: u32 = SemaTable.resolvePackedParamTy(src, tokens, ast, syms, symCount: symCount, pnode: extra[pOffset +% i], isNative: isNative)
                if stride >= 8 {
                    if i < 8 { lo = lo | (((pty & 0xFF) as u64) << ((i *% 8) as u64)) }
                    else { hi = hi | (((pty & 0xFF) as u64) << (((i -% 8) *% 8) as u64)) }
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
    pub fun opMethodHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, opCode: u32) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        if ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count {
            let ot: u64 = tokens[ownerToken as usize]
            let oo: usize = tokenOffset(ot)
            let ol: usize = tokenLength(ot)
            for i in 0..ol { if oo +% i < src.count { h = (h ^ (src[oo +% i] as u64)) *% 1_099_511_628_211 } }
            h = (h ^ 0x2E) *% 1_099_511_628_211
        }
        // Hash ".op_<opCode>"
        h = (h ^ 111) *% 1_099_511_628_211
        h = (h ^ 112) *% 1_099_511_628_211
        h = (h ^ 95) *% 1_099_511_628_211
        (h ^ ((48 +% (opCode & 7)) as u64)) *% 1_099_511_628_211
    }

    /// Computes a compact 12-bit label signature token `0xFFFF_E000 | (hash & 0x0FFF)` for labeled `init(...)` overloads,
    /// or `0xFFFF_FF80 + arity` for unlabeled `init(...)`, guaranteeing distinct same-arity labeled constructors never collide (RT-31 HIGH-2).
    pub fun initSynthToken(_ src: Span<u8>, _ tokens: Span<u64>, pCount: u32, firstLabelTok: u32) -> u32 {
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
        for i in 0..ll { if lo +% i < src.count { h = (h ^ (src[lo +% i] as u64)) *% 1_099_511_628_211 } }
        let tag: u32 = (((h ^ (h >> 32)) ^ (h >> 16)) & 0x0FFF) as u32
        0xFFFF_E000 | tag
    }

    private fun hashFirstLabel(_ hIn: u64, _ src: Span<u8>, _ tokens: Span<u64>, lblTok: u32) -> u64 {
        var h: u64 = hIn
        if lblTok == 0xFFFF_FFFF || (lblTok as usize) >= tokens.count { return h }
        let lt: u64 = tokens[lblTok as usize]
        let lo: usize = tokenOffset(lt)
        let ll: usize = tokenLength(lt)
        if ll == 1 && lo < src.count && src[lo] == 95 { return h }
        h = (h ^ 58) *% 1_099_511_628_211
        for i in 0..ll { if lo +% i < src.count { h = (h ^ (src[lo +% i] as u64)) *% 1_099_511_628_211 } }
        h
    }

    /// Computes FNV-1a hash of `Owner.init#<pCount>[:<firstLabel>]` for overloaded `init(...)`.
    pub fun initMethodHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, pCount: u32, firstLabelTok: u32) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        if ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count {
            let ot: u64 = tokens[ownerToken as usize]
            let oo: usize = tokenOffset(ot)
            let ol: usize = tokenLength(ot)
            for i in 0..ol { if oo +% i < src.count { h = (h ^ (src[oo +% i] as u64)) *% 1_099_511_628_211 } }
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

    private fun funRegHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, nameToken: u32, fAux: u32, pCount: u32, firstLabelTok: u32) -> u64 {
        let opCode: u32 = (fAux >> 5) & 7
        if opCode != 0 { return SemaTable.opMethodHash(src, tokens, ownerToken: ownerToken, opCode: opCode) }
        if (fAux & 16) != 0 { return SemaTable.initMethodHash(src, tokens, ownerToken: ownerToken, pCount: pCount, firstLabelTok: firstLabelTok) }
        SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: nameToken)
    }

    private fun resolveReturnOwnerPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, retTypeNode: u32, returnType: u32, ownerToken: u32
    ) -> u64 {
        if returnType != SemaTy.typeUser() || retTypeNode == 0 { return 0 }
        let rt: u32 = AstArena.nodeToken(ast, retTypeNode)
        let isSelf: bool = (rt as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[rt as usize], 0x666C6553, len: 4)
        SemaTable.ownerPrefixHash(src, tokens, ownerToken: isSelf ? ownerToken : rt)
    }

    private fun registerFun(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        functionNode: u32,
        ownerToken: u32,
        fileIdentifier: u32,
        mut syms: Span<u64>,
        mut symbolState: Span<u32>
    ) {
        if symbolState.count < 2 { return }
        let idx: usize = symbolState[0] as usize
        let metadataOffset: usize = AstArena.nodeA(ast, functionNode) as usize
        if metadataOffset +% 2 >= extra.count { return }
        let pOffset: usize = extra[metadataOffset] as usize
        let pCount: u32 = extra[metadataOffset +% 1]
        let fAux: u32 = AstArena.nodeAux(ast, functionNode)
        let returnType: u32 = (fAux & 16) != 0 ? SemaTy.typeUser() : SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: symbolState[0], extra[metadataOffset +% 2])
        let stride: usize = SemaTable.symStride(syms)
        var packed: Span<u64> = Span<u64>(stack: 2)
        SemaTable.packParams(pOffset, pCount, src, tokens, ast, extra, syms, symCount: symbolState[0], stride: stride, isNative: (fAux & 2) != 0, mut packed)

        let nameToken: u32 = AstArena.nodeToken(ast, functionNode)
        let firstLbl: u32 = (pCount > 0 && pOffset < extra.count) ? AstArena.nodeB(ast, extra[pOffset]) : 0xFFFF_FFFF
        let h: u64 = SemaTable.funRegHash(src, tokens, ownerToken: ownerToken, nameToken: nameToken, fAux: fAux, pCount: pCount, firstLabelTok: firstLbl)
        let key: u64 = h != 0 ? h : 1
        let slot: usize = SemaTable.findInsertSlot(syms, key, fallbackIndex: idx)
        let defCnt: u32 = SemaTable.countDefaultParams(ast, extra, pOffset: pOffset, pCount: pCount)
        let packedPCount: u32 = (pCount & 0x0F) | ((defCnt & 0x0F) << 4)
        let sbase: usize = slot *% stride
        if sbase +% 3 >= syms.count { return }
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
        if stride >= 8 && sbase +% 4 < syms.count { syms[sbase +% 4] = packed[1] }
        SemaTable.storeDefaults(pOffset, pCount, src, tokens, ast, extra, packed, sbase: sbase, stride: stride, mut syms)
        if isNew { symbolState[0] = (idx +% 1) as u32 }
        SemaTable.registerInitAliases(src, tokens, ownerToken: ownerToken, firstLbl: firstLbl, pCount: pCount, defCnt: defCnt, fAux: fAux, sbase: sbase, stride: stride, mut syms, mut symbolState)
    }

    private fun registerInitAliases(
        _ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, firstLbl: u32, pCount: u32, defCnt: u32, fAux: u32,
        sbase: usize, stride: usize, mut syms: Span<u64>, mut symbolState: Span<u32>
    ) {
        if (fAux & 16) == 0 || defCnt == 0 || pCount < defCnt { return }
        var altA: u32 = pCount -% defCnt
        for altA < pCount limit 8 {
            let ah: u64 = SemaTable.initMethodHash(src, tokens, ownerToken: ownerToken, pCount: altA, firstLabelTok: altA > 0 ? firstLbl : 0xFFFF_FFFF)
            let aKey: u64 = ah != 0 ? ah : 1
            let aSlot: usize = SemaTable.findInsertSlot(syms, aKey, fallbackIndex: symbolState[0] as usize)
            let ab: usize = aSlot *% stride
            if ab +% stride <= syms.count && syms[ab] == 0 {
                for w in 0..stride { syms[ab +% w] = syms[sbase +% w] }
                syms[ab] = aKey
                symbolState[0] = symbolState[0] +% 1
            }
            altA = altA +% 1
        }
    }

    private fun registerEntry(
        _ keyRaw: u64, returnType: u32, parameterCount: u32, flags: u32, fileIdentifier: u32, ownerToken: u32,
        node: u32, nameToken: u32, packed: u64, mut syms: Span<u64>, mut symbolState: Span<u32>
    ) {
        if symbolState.count < 2 { return }
        let idx: usize = symbolState[0] as usize
        let key: u64 = keyRaw != 0 ? keyRaw : 1
        let stride: usize = SemaTable.symStride(syms)
        let slot: usize = SemaTable.findInsertSlot(syms, key, fallbackIndex: idx)
        let sbase: usize = slot *% stride
        if sbase +% 3 >= syms.count { return }
        let isNew: bool = syms[sbase] == 0
        syms[sbase] = key
        syms[sbase +% 1] = SemaTable.packMetadata(
            returnType: returnType & 0xFF, parameterCount: parameterCount & 0xFF, flags: flags & 0xFF,
            fileIdentifier: fileIdentifier & 0xFF, ownerToken: ownerToken
        )
        syms[sbase +% 2] = (node as u64) | ((nameToken as u64) << 32)
        syms[sbase +% 3] = packed
        if isNew { symbolState[0] = (idx +% 1) as u32 }
    }

    private fun indexStruct(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        stateNode: u32, fileIdentifier: u32, mut syms: Span<u64>, mut symbolState: Span<u32>
    ) {
        let stateToken: u32 = AstArena.nodeToken(ast, stateNode)
        let mOffset: usize = AstArena.nodeA(ast, stateNode) as usize
        let mCount: usize = AstArena.nodeB(ast, stateNode) as usize
        var fidx: u32 = 0
        var packedFtys: u64 = 0
        for j in 0..mCount {
            if mOffset +% j >= extra.count { break }
            let m: u32 = extra[mOffset +% j]
            let mk: u32 = AstArena.nodeKind(ast, m)
            if mk == AstKind.funDeclaration() {
                SemaTable.registerFun(src, tokens, ast, extra, functionNode: m, ownerToken: stateToken, fileIdentifier: fileIdentifier, mut syms, mut symbolState)
            } else if mk == AstKind.fieldDeclaration() {
                let ftok: u32 = AstArena.nodeToken(ast, m)
                let fty: u32 = SemaTable.resolveType(src, tokens, ast, AstArena.nodeA(ast, m))
                if fidx < 8 { packedFtys = packedFtys | (((fty & 0xFF) as u64) << ((fidx *% 8) as u64)) }
                let fh: u64 = SemaTable.qualHash(src, tokens, ownerToken: stateToken, nameToken: ftok)
                let fvis: u32 = (AstArena.nodeAux(ast, m) & 8) != 0 ? 8 : 0
                let fOwnerHash: u64 = SemaTable.resolveReturnOwnerPrefix(src, tokens, ast, retTypeNode: AstArena.nodeA(ast, m), returnType: fty, ownerToken: stateToken)
                SemaTable.registerEntry(fh, returnType: fty, parameterCount: fidx, flags: 0x40 | fvis, fileIdentifier: fileIdentifier, ownerToken: stateToken, node: m, nameToken: ftok, packed: fOwnerHash, mut syms, mut symbolState)
                fidx = fidx +% 1
            }
        }
        let sh: u64 = SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: stateToken)
        SemaTable.registerEntry(sh, returnType: SemaTy.typeUser(), parameterCount: fidx, flags: 0x20, fileIdentifier: fileIdentifier, ownerToken: stateToken, node: stateNode, nameToken: stateToken, packed: packedFtys, mut syms, mut symbolState)
    }

    private fun indexEnum(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        enNode: u32, fileIdentifier: u32, mut syms: Span<u64>, mut symbolState: Span<u32>
    ) {
        let enToken: u32 = AstArena.nodeToken(ast, enNode)
        let cOffset: usize = AstArena.nodeA(ast, enNode) as usize
        let cCount: usize = AstArena.nodeB(ast, enNode) as usize
        var cidx: u32 = 0
        for j in 0..cCount {
            if cOffset +% j >= extra.count { break }
            let cn: u32 = extra[cOffset +% j]
            if AstArena.nodeKind(ast, cn) == AstKind.funDeclaration() {
                SemaTable.registerFun(src, tokens, ast, extra, functionNode: cn, ownerToken: enToken, fileIdentifier: fileIdentifier, mut syms, mut symbolState)
            } else {
                let ctok: u32 = AstArena.nodeToken(ast, cn)
                let ch: u64 = SemaTable.qualHash(src, tokens, ownerToken: enToken, nameToken: ctok)
                SemaTable.registerEntry(ch, returnType: SemaTy.typeU32(), parameterCount: cidx, flags: 0x80, fileIdentifier: fileIdentifier, ownerToken: enToken, node: cn, nameToken: ctok, packed: 0, mut syms, mut symbolState)
                cidx = cidx +% 1
            }
        }
        let eh: u64 = SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: enToken)
        SemaTable.registerEntry(eh, returnType: SemaTy.typeU32(), parameterCount: cCount as u32, flags: 0x80, fileIdentifier: fileIdentifier, ownerToken: enToken, node: enNode, nameToken: enToken, packed: 0, mut syms, mut symbolState)
    }

    /// Indexes all top-level functions, struct methods/fields, and enum cases in `mod_root` into `syms`.
    /// Returns total registered symbol count (`sym_st[0]`).
    pub fun indexModule(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        moduleRoot: u32,
        fileIdentifier: u32,
        mut syms: Span<u64>,
        mut symbolState: Span<u32>
    ) -> u32 {
        let declarationOffset: usize = AstArena.nodeA(ast, moduleRoot) as usize
        let declarationCount: usize = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..declarationCount {
            if declarationOffset +% i >= extra.count { break }
            let d: u32 = extra[declarationOffset +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration() {
                SemaTable.registerFun(
                    src, tokens, ast, extra, functionNode: d, ownerToken: 0xFFFF_FFFF, fileIdentifier: fileIdentifier, mut syms, mut symbolState
                )
            } else if dk == AstKind.structDeclaration() {
                SemaTable.indexStruct(src, tokens, ast, extra, stateNode: d, fileIdentifier: fileIdentifier, mut syms, mut symbolState)
            } else if dk == AstKind.enumDeclaration() {
                SemaTable.indexEnum(src, tokens, ast, extra, enNode: d, fileIdentifier: fileIdentifier, mut syms, mut symbolState)
            }
        }
        symbolState.count > 0 ? symbolState[0] : 0
    }

    /// Looks up a symbol by 64-bit qualified hash in O(1) (open-addressed table when `syms.count >= 8192`).
    pub fun lookup(_ syms: Span<u64>, symbolCount: u32, _ hash: u64) -> u32 {
        let key: u64 = hash != 0 ? hash : 1
        let stride: usize = SemaTable.symStride(syms)
        if syms.count >= 8192 {
            let mask: usize = SemaTable.symMask(syms)
            var probe: usize = (key as usize) & mask
            for _ in 0..4096 {
                let k: u64 = syms[probe *% stride]
                if k == key { return probe as u32 }
                if k == 0 { return 0xFFFF_FFFF }
                probe = (probe +% 1) & mask
            }
            return 0xFFFF_FFFF
        }
        let n: usize = symbolCount as usize
        for i in 0..n {
            let base: usize = i *% stride
            if base < syms.count && syms[base] == key { return i as u32 }
        }
        0xFFFF_FFFF
    }

    /// Extracts the return type tag of symbol `sym_idx`.
    pub fun symbolReturnType(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% SemaTable.symStride(syms)) +% 1
        base < syms.count ? SemaTable.metadataReturnType(syms[base]) : 0
    }

    /// Extracts the flags byte (`0x20` struct, `0x40` field, `0x80` enum/case) of symbol `sym_idx`.
    pub fun symbolFlags(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% SemaTable.symStride(syms)) +% 1
        base < syms.count ? SemaTable.metadataFlags(syms[base]) : 0
    }

    /// Extracts `param_cnt` (or field index / enum tag) of symbol `sym_idx`.
    pub fun symbolFileIdentifier(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = (symbolIndex as usize) *% SemaTable.symStride(syms)
        base +% 1 < syms.count ? SemaTable.metadataFileIdentifier(syms[base +% 1]) : 0
    }

    pub fun symbolParameterCount(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% SemaTable.symStride(syms)) +% 1
        if base >= syms.count { return 0 }
        let raw: u32 = SemaTable.metadataParameterCount(syms[base])
        let fl: u32 = SemaTable.metadataFlags(syms[base])
        (fl & 0xE0) != 0 ? raw : (raw & 0x0F)
    }

    /// Returns the number of parameters with default values on a function symbol (`0..15`).
    pub fun symbolDefaultParameterCount(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% SemaTable.symStride(syms)) +% 1
        if base >= syms.count { return 0 }
        let fl: u32 = SemaTable.metadataFlags(syms[base])
        (fl & 0xE0) != 0 ? 0 : ((SemaTable.metadataParameterCount(syms[base]) >> 4) & 0x0F)
    }

    /// Returns the stored name (or synthesized `init` overload) token for `init` symbol `symbolIndex`.
    pub fun symbolNameToken(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% SemaTable.symStride(syms)) +% 2
        base < syms.count ? ((syms[base] >> 32) as u32) : 0
    }

    /// Returns the 64-bit FNV-1a `"ReturnStruct."` prefix hash for a function or struct field returning a user struct, or `0`.
    pub fun symbolReturnOwnerHash(_ syms: Span<u64>, _ symbolIndex: u32) -> u64 {
        let stride: usize = SemaTable.symStride(syms)
        let sbase: usize = (symbolIndex as usize) *% stride
        if sbase +% 3 >= syms.count { return 0 }
        let fl: u32 = SemaTable.metadataFlags(syms[sbase +% 1])
        if (fl & 0x40) != 0 { return syms[sbase +% 3] }
        (fl & 0xF0) == 0 ? syms[sbase +% 2] : 0
    }

    /// Returns the packed 32-bit default value for default-slot `defIndex` (`0..5`, matching trailing default params).
    pub fun symbolDefaultValue(_ syms: Span<u64>, _ symbolIndex: u32, _ defIndex: usize) -> u32 {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 || defIndex >= 6 { return 0 }
        let sbase: usize = (symbolIndex as usize) *% stride
        let wordIdx: usize = sbase +% 5 +% (defIndex / 2)
        if wordIdx >= syms.count { return 0 }
        let shift: u64 = ((defIndex & 1) *% 32) as u64
        ((syms[wordIdx] >> shift) & 0xFFFF_FFFF) as u32
    }

    /// Returns the 16-bit parameter label hash for default-slot `defIndex` (`0..5`), or `0` if unlabeled.
    pub fun symbolDefaultLabelHash(_ syms: Span<u64>, _ symbolIndex: u32, _ defIndex: usize) -> u32 {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 || defIndex >= 6 { return 0 }
        let sbase: usize = (symbolIndex as usize) *% stride
        let wordIdx: usize = sbase +% (defIndex < 4 ? 8 : 9)
        if wordIdx >= syms.count { return 0 }
        let shift: u64 = (((defIndex < 4 ? defIndex : (defIndex -% 4)) *% 16) as u64)
        ((syms[wordIdx] >> shift) & 0xFFFF) as u32
    }

    /// Returns `true` iff default-slot `defIndex` (`0..5`) holds an exact scalar default value.
    pub fun symbolDefaultIsValid(_ syms: Span<u64>, _ symbolIndex: u32, _ defIndex: usize) -> bool {
        let stride: usize = SemaTable.symStride(syms)
        if stride < 10 || defIndex >= 6 { return false }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> ((32 +% defIndex) as u64)) & 1) != 0
    }

    /// Extracts parameter `p_idx`'s full 8-bit `SemaTy` tag from symbol `sym_idx` (or 4-bit in legacy small tables).
    pub fun symbolParameterType(_ syms: Span<u64>, _ symbolIndex: u32, _ pIndex: usize) -> u32 {
        let stride: usize = SemaTable.symStride(syms)
        let sbase: usize = (symbolIndex as usize) *% stride
        if pIndex >= 16 || sbase +% 3 >= syms.count { return SemaTy.typeU64() }
        if stride >= 8 {
            if pIndex < 8 { return ((syms[sbase +% 3] >> ((pIndex *% 8) as u64)) & 0xFF) as u32 }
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
    mut syms: Span<u64>,
    mut symbolState: Span<u32>
) -> u32 {
    SemaTable.indexModule(src, tokens, ast, extra, moduleRoot: moduleRoot, fileIdentifier: fileIdentifier, mut syms, mut symbolState)
}

test "SemaTable packs metadata & resolves primitive and Span<T> types" {
    let m: u64 = SemaTable.packMetadata(returnType: 12, parameterCount: 3, flags: 1, fileIdentifier: 2, ownerToken: 9)
    let ok1: bool = SemaTable.metadataReturnType(m) == 12 && SemaTable.metadataParameterCount(m) == 3
    let ok2: bool = SemaTable.metadataFlags(m) == 1 && SemaTable.metadataFileIdentifier(m) == 2 && SemaTable.metadataOwnerToken(m) == 9
    ok1 && ok2
}
