/// `al` Stage-1 Symbol & Type Table (SH2).
///
/// Resolves types (`u8`..`usize`, `bool`, `void`, `Str`, `Span<T>`) and indexes all top-level
/// functions and `struct` static methods into a flat L1-resident `Span<u64>` symbol table
/// (stride-4 words per symbol: `[name_hash, meta, node_and_file, packed_param_types]`).
proven mod compiler.sema.symbols_defaults

use compiler.sema.symbols_meta
use compiler.sema.symbols_ty

use compiler.abi.wire
use compiler.ast.arena
use compiler.parser.cursor

/// Compact 4-bit type tags (`0..15`) for Stage-1 self-hosting (`bootstrap/` subset).
pub struct SemaDefaults {
    pub static fun packFloatDefault(_ src: Span<u8>, _ tok: u64, isNeg: bool) -> u64 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len == 0 || off +% len > src.count {
            return 0
        }
        var mant: u64 = 0
        var exp10: i64 = 0
        var inFrac = false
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
                let se: i64 = SemaMeta.parseSciExp(src, from: off +% i +% 1, end: off +% len)
                if se > 100 {
                    return 0
                }
                return SemaMeta.finishPackedFloat(mantIn: mant, expIn: exp10 +% se, isNeg: isNeg)
            }
            let d: u64 = SemaMeta.hexDigit(ch)
            if d >= 10 {
                return 0
            }
            mant = mant *% 10 +% d
            if mant > 8_388_607 {
                return 0
            }
            exp10 = inFrac ? (exp10 -% 1) : exp10
        }
        SemaMeta.finishPackedFloat(mantIn: mant, expIn: exp10, isNeg: isNeg)
    }

    /// Returns the full 64-bit raw value of an enum case symbol (`syms[sbase + 3]`, falling back to `parameterCount`).
    pub static fun symbolEnumValue64(_ syms: Span<u64>, _ symbolIndex: u32) -> u64 {
        let sbase: usize = (symbolIndex as usize) *% SemaMeta.symStride(syms)
        if sbase +% 3 >= syms.count { return 0 }
        let meta: u64 = syms[sbase +% 1]
        if SemaMeta.metadataFlags(meta) == 0x80 && (syms[sbase +% 2] & 0xFFFF_FFFF) != 0 && syms[sbase +% 3] != 0 {
            return syms[sbase +% 3]
        }
        SemaMeta.metadataParameterCount(meta) as u64
    }

    pub static fun symbolParameterCount(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let sbase: usize = (symbolIndex as usize) *% SemaMeta.symStride(syms)
        if sbase +% 1 >= syms.count { return 0 }
        let meta: u64 = syms[sbase +% 1]
        let raw: u32 = SemaMeta.metadataParameterCount(meta)
        let fl: u32 = SemaMeta.metadataFlags(meta)
        if fl == 0x80 && sbase +% 3 < syms.count && (syms[sbase +% 2] & 0xFFFF_FFFF) != 0 && syms[sbase +% 3] != 0 {
            return (syms[sbase +% 3] & 0xFFFF_FFFF) as u32
        }
        (fl & 0xE0) != 0 ? raw : (raw & 0x0F)
    }

    /// Returns the number of parameters with default values on a function symbol (`0..15`).
    pub static fun symbolDefaultIsValid(_ syms: Span<u64>, _ symbolIndex: u32, _ defIndex: usize) -> bool {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 || defIndex >= 6 {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> ((32 +% defIndex) as u64)) & 1) != 0
    }

    /// Extracts parameter `p_idx`'s full 8-bit `SemaTy` tag from symbol `sym_idx` (or 4-bit in legacy small tables).
    pub static fun symbolIsConstant(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> 38) & 1) != 0
    }

    /// Marks computed-property accessors in `syms[sbase+9]`: bit `Wire.symGetterBit` getter (`Wire.funGetterFlag`), bit 43 setter (`aux 0x2000`).
    /// Accessors take no defaults, so bits 32..47 carry no default-validity data for them.
    pub static fun symbolDefaultValue(_ syms: Span<u64>, _ symbolIndex: u32, _ defIndex: usize) -> u32 {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 || defIndex >= 6 {
            return 0
        }
        let sbase: usize = (symbolIndex as usize) *% stride
        let wordIdx: usize = sbase +% 5 +% (defIndex / 2)
        if wordIdx >= syms.count {
            return 0
        }
        let shift = ((defIndex & 1) *% 32) as u64
        ((syms[wordIdx] >> shift) & 0xFFFF_FFFF) as u32
    }

    /// Returns the 16-bit non-trailing default-parameter bitmask (`0` when all defaults are trailing).
    pub static fun lookupEnumCaseDefaultScalar(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, typeTok: u32, caseTokIdx: u32
    ) -> u64 {
        if typeTok == 0xFFFF_FFFF {
            return 0
        }
        let es: u32 = SemaMeta.lookup(syms, symbolCount: symCount, SemaMeta.qualHash(src, tokens, ownerToken: typeTok, nameToken: caseTokIdx))
        if es == 0xFFFF_FFFF {
            return 0
        }
        if SemaMeta.symbolFlags(syms, es) == 0x80 {
            return (SemaDefaults.symbolParameterCount(syms, es) as u64) | 0x1_0000_0000
        }
        if SemaDefaults.symbolIsConstant(syms, es) && SemaDefaults.symbolDefaultIsValid(syms, es, 0) {
            return (SemaDefaults.symbolDefaultValue(syms, es, 0) as u64) | 0x1_0000_0000
        }
        0
    }

    pub static fun lookupConstDefaultScalar(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, ownerToken: u32, defTokIdx: u32
    ) -> u64 {
        var cs: u32 = ownerToken != 0xFFFF_FFFF
        ? SemaMeta.lookup(syms, symbolCount: symCount, SemaMeta.qualHash(src, tokens, ownerToken: ownerToken, nameToken: defTokIdx))
        : 0xFFFF_FFFF
        if cs == 0xFFFF_FFFF {
            cs = SemaMeta.lookup(syms, symbolCount: symCount, SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: defTokIdx))
        }
        if cs != 0xFFFF_FFFF && SemaDefaults.symbolIsConstant(syms, cs) && SemaDefaults.symbolDefaultIsValid(syms, cs, 0) {
            return (SemaDefaults.symbolDefaultValue(syms, cs, 0) as u64) | 0x1_0000_0000
        }
        0
    }

    pub static fun packNumDefault(_ src: Span<u8>, _ t: u64, k: u8, isNeg: bool, paramTy: u32) -> u64 {
        if paramTy == SemaTy.typeF32 || paramTy == SemaTy.typeF64 {
            return (k == 27 || k == 26) ? SemaDefaults.packFloatDefault(src, t, isNeg: isNeg) : 0
        }
        k == 26 ? SemaMeta.packIntDefault(src, t, isNeg: isNeg, isSignedParam: paramTy == SemaTy.typeI32 || paramTy == SemaTy.typeI64) : 0
    }

    pub static fun packDefaultVal(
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
            return isNeg ? 0 : SemaDefaults.lookupConstDefaultScalar(src, tokens, syms, symCount: symCount, ownerToken: ownerToken, defTokIdx: defTokIdx)
        }
        if k == 29 {
            return (!isNeg && paramTy == SemaTy.typeString) ? 0x4_0000_0000 : 0
        }
        SemaDefaults.packNumDefault(src, t, k: k, isNeg: isNeg, paramTy: paramTy)
    }

    /// Computes the 64-bit FNV-1a lookup key `"#df:<fnKey>:<defSlot>"` for zero-arg static factory default calls.
    pub static fun defaultFactoryKey(_ fnKey: u64, _ defSlot: usize) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037 ^ 0x4446_4341_4C4C_3131
        h = (h ^ fnKey) *% 1_099_511_628_211
        h = (h ^ (defSlot as u64)) *% 1_099_511_628_211
        h != 0 ? h : 1
    }

    pub static fun packDefaultDotOrScalar(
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
            return SemaDefaults.lookupEnumCaseDefaultScalar(src, tokens, syms, symCount: symCount, typeTok: dotOwner, caseTokIdx: defTok)
        }
        if isNeg && defTok >= 2 && ((defTok +% 2) as usize) < tokens.count && tokenKind(tokens[(defTok -% 1) as usize]) == 42 {
            return 0x2_0000_0000
        }
        SemaDefaults.packDefaultVal(src, tokens, syms, symCount: symCount, ownerToken: ownerToken, defTokIdx: defTok, isNeg: isNeg, paramTy: paramTy)
    }

    pub static fun registerEntry(
        _ keyRaw: u64, returnType: u32, parameterCount: u32, flags: u32, fileIdentifier: u32, ownerToken: u32,
        node: u32, nameToken: u32, packed: u64, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        if symbolState.count < 2 {
            return
        }
        let idx = symbolState[0] as usize
        let key: u64 = keyRaw != 0 ? keyRaw : 1
        let stride: usize = SemaMeta.symStride(syms)
        let slot: usize = SemaMeta.findInsertSlot(syms, key, fallbackIndex: idx)
        let sbase: usize = slot *% stride
        if sbase +% 3 >= syms.count {
            return
        }
        let isNew: bool = syms[sbase] == 0
        syms[sbase] = key
        syms[sbase +% 1] = SemaMeta.packMetadata(
            returnType: returnType & 0xFF, parameterCount: parameterCount & 0xFF, flags: flags & 0xFF,
            fileIdentifier: fileIdentifier & 0xFF, ownerToken: ownerToken
        )
        syms[sbase +% 2] = (node as u64) | ((nameToken as u64) << 32)
        syms[sbase +% 3] = packed
        SemaMeta.stampFileIdHi(&syms, sbase: sbase, stride: stride, fileId: fileIdentifier)
        if isNew {
            symbolState[0] = (idx +% 1) as u32
        }
    }

    pub static fun symbolReturnType(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% SemaMeta.symStride(syms)) +% 1
        base < syms.count ? SemaMeta.metadataReturnType(syms[base]) : 0
    }

    /// Extracts the flags byte (`0x20` struct, `0x40` field, `0x80` enum/case) of symbol `sym_idx`.
    pub static fun registerDefaultFactoryCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        fnKey: u64, pn: u32, rel: u32, defSlot: usize,
        syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let defTok: u32 = AstArena.nodeToken(ast, pn) +% rel
        if defTok < 2 || (defTok as usize) >= tokens.count {
            return
        }
        let calleeH: u64 = SemaMeta.qualHash(src, tokens, ownerToken: defTok -% 2, nameToken: defTok)
        let cs: u32 = SemaMeta.lookup(syms, symbolCount: symbolState[0], calleeH)
        if cs == 0xFFFF_FFFF || SemaDefaults.symbolParameterCount(syms, cs) != 0 {
            return
        }
        let fk: u64 = SemaDefaults.defaultFactoryKey(fnKey, defSlot)
        SemaDefaults.registerEntry(fk, returnType: SemaDefaults.symbolReturnType(syms, cs), parameterCount: 0, flags: 0x80, fileIdentifier: 0, ownerToken: 0xFFFF_FFFF, node: 0, nameToken: 0, packed: calleeH, &syms, &symbolState)
    }

    /// Packs up to 8 raw decoded UTF-8 bytes of a `Str = "..."` default literal into a `u64` (empty string -> `0`),
    /// stored under `defaultFactoryKey(fnKey, defSlot)` with `flags = 0x82` & `parameterCount = byteLen`!
    pub static fun registerDefaultStringLiteral(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        fnKey: u64, pn: u32, rel: u32, defSlot: usize,
        syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let defTok: u32 = AstArena.nodeToken(ast, pn) +% rel
        if (defTok as usize) >= tokens.count {
            return
        }
        let tok: u64 = tokens[defTok as usize]
        let rawOff: usize = tokenOffset(tok)
        let rawLen: usize = tokenLength(tok)
        if rawLen < 2 || rawOff +% rawLen > src.count {
            return
        }
        let innerLen: usize = rawLen -% 2
        if innerLen > 8 {
            return
        }
        var packed: u64 = 0
        for i in 0..innerLen {
            let b: u8 = src[rawOff +% 1 +% i]
            if b == 92 {
                return
            }
            packed = packed | ((b as u64) << ((i *% 8) as u64))
        }
        let fk: u64 = SemaDefaults.defaultFactoryKey(fnKey, defSlot)
        SemaDefaults.registerEntry(fk, returnType: SemaTy.typeString, parameterCount: innerLen as u32, flags: 0x82, fileIdentifier: 0, ownerToken: 0xFFFF_FFFF, node: 0, nameToken: 0, packed: packed, &syms, &symbolState)
    }

    pub static fun packOneDefaultSlot(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnKey: u64, ownerToken: u32,
        pn: u32, paramTy: u32, defSlot: usize, syms: inout Span<u64>, symbolState: inout Span<u32>, out: inout Span<u64>
    ) {
        let paux: u32 = AstArena.nodeAux(ast, pn)
        let rel: u32 = (paux >> 4) & 0x7FF
        let isNeg: bool = (paux & 8) != 0
        let pv: u64 = SemaDefaults.packDefaultDotOrScalar(src, tokens, ast, syms, symCount: symbolState[0], ownerToken: ownerToken, pn: pn, paramTy: paramTy, rel: rel, isNeg: isNeg)
        let lh = SemaMeta.paramLabelHash16(src, tokens, lblTok: AstArena.nodeB(ast, pn)) as u64
        let defSlotKey: u64 = SemaDefaults.defaultFactoryKey(fnKey, defSlot)
        if defSlot >= 6 {
            let extraPacked: u64 = (pv & 0xFFFF_FFFF) | ((lh & 0xFFFF) << 32) | (((pv >> 32) & 3) << 48)
            SemaDefaults.registerEntry(defSlotKey, returnType: 0, parameterCount: 0, flags: 0x81, fileIdentifier: 0, ownerToken: 0xFFFF_FFFF, node: 0, nameToken: 0, packed: extraPacked, &syms, &symbolState)
            if (pv & 0x2_0000_0000) != 0 {
                SemaDefaults.registerDefaultFactoryCall(src, tokens, ast, fnKey: fnKey, pn: pn, rel: rel, defSlot: defSlot +% 16, &syms, &symbolState)
            } else if (pv & 0x4_0000_0000) != 0 {
                SemaDefaults.registerDefaultStringLiteral(src, tokens, ast, fnKey: fnKey, pn: pn, rel: rel, defSlot: defSlot +% 16, &syms, &symbolState)
            }
            return
        }
        let wordIdx: usize = defSlot / 2
        let shift = ((defSlot & 1) *% 32) as u64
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
            SemaDefaults.registerDefaultFactoryCall(src, tokens, ast, fnKey: fnKey, pn: pn, rel: rel, defSlot: defSlot, &syms, &symbolState)
        } else if (pv & 0x4_0000_0000) != 0 {
            SemaDefaults.registerDefaultStringLiteral(src, tokens, ast, fnKey: fnKey, pn: pn, rel: rel, defSlot: defSlot, &syms, &symbolState)
        }
    }

    pub static fun unpackedParamTy(_ packedParams: Span<u64>, _ i: usize) -> u32 {
        i < 8 ? (((packedParams[0] >> ((i *% 8) as u64)) & 0xFF) as u32) : (((packedParams[1] >> (((i -% 8) *% 8) as u64)) & 0xFF) as u32)
    }

    /// Packs up to 6 default parameter values, 16-bit label hashes, and scalar validity bitmask
    /// directly into `syms[sbase+5..9]` when `stride == 10`.
    pub static fun storeDefaults(
        _ pOffset: usize, _ pCount: u32, _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ packedParams: Span<u64>, ownerToken: u32, sbase: usize, stride: usize, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        if stride < 10 || sbase +% 9 >= syms.count {
            return
        }
        let fnKey: u64 = syms[sbase]
        var out = Span<u64>(stack: 6)
        for w in 0..5 {
            out[w] = 0
        }
        let n: usize = (pCount as usize) <= 16 ? (pCount as usize) : 16
        var defSlot: usize = 0
        var seenDef = false
        var nonTrailing = false
        var defMask: u64 = 0
        for i in 0..n {
            if pOffset +% i >= extra.count {
                break
            }
            let pn: u32 = extra[pOffset +% i]
            if (AstArena.nodeAux(ast, pn) & 4) != 0 {
                seenDef = true
                if defSlot < 12 {
                    SemaDefaults.packOneDefaultSlot(src, tokens, ast, fnKey: fnKey, ownerToken: ownerToken, pn: pn, paramTy: SemaDefaults.unpackedParamTy(packedParams, i), defSlot: defSlot, &syms, &symbolState, &out)
                    defMask = defMask | ((1 as u64) << (i as u64))
                    defSlot +%= 1
                }
            } else if seenDef {
                nonTrailing = true
            }
        }
        if nonTrailing {
            out[4] = out[4] | ((defMask & 0xFFFF) << 48)
        }
        out[4] = out[4] | (syms[sbase +% 9] & 0x0000_0000_FF00_0000)
        for w in 0..5 {
            syms[sbase +% 5 +% w] = out[w]
        }
    }

    pub static fun countDefaultParams(_ ast: Span<u32>, _ extra: Span<u32>, pOffset: usize, pCount: u32) -> u32 {
        var defs: u32 = 0
        let n: usize = (pCount as usize) <= 16 ? (pCount as usize) : 16
        for i in 0..n {
            if pOffset +% i < extra.count && (AstArena.nodeAux(ast, extra[pOffset +% i]) & 4) != 0 {
                defs +%= 1
            }
        }
        defs
    }

    pub static fun packParams(
        _ pOffset: usize, _ pCount: u32, _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, ownerToken: u32, stride: usize, isNative: bool, out: inout Span<u64>
    ) {
        var lo: u64 = 0
        var hi: u64 = 0
        let n: usize = (pCount as usize) <= 16 ? (pCount as usize) : 16
        for i in 0..n {
            if pOffset +% i < extra.count {
                let pty: u32 = SemaMeta.resolvePackedParamTy(src, tokens, ast, syms, symCount: symCount, ownerToken: ownerToken, pnode: extra[pOffset +% i], isNative: isNative)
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

    /// Computes FNV-1a hash of `Owner.op_<code>` (`1..6`) or `Owner.subscript_{get,set}` (`7..8`) from an `Owner.` prefix hash.
    pub static fun opMethodHashFromPrefix(ownerPrefix: u64, opCode: u32) -> u64 {
        var h: u64 = ownerPrefix != 0 ? ownerPrefix : 14_695_981_039_346_656_037
        if opCode == 7 || opCode == 8 {
            let nm: Span<u8> = opCode == 7 ? b"subscript_get" : b"subscript_set"
            for i in 0..13 {
                h = (h ^ (nm[i] as u64)) *% 1_099_511_628_211
            }
            return h
        }
        h = (h ^ 111) *% 1_099_511_628_211
        h = (h ^ 112) *% 1_099_511_628_211
        h = (h ^ 95) *% 1_099_511_628_211
        (h ^ ((48 +% (opCode & 7)) as u64)) *% 1_099_511_628_211
    }

    /// Computes FNV-1a hash of `Owner.op_<code>` (`1..6`) or `Owner.subscript_{get,set}` (`7..8`).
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
        SemaDefaults.opMethodHashFromPrefix(ownerPrefix: h, opCode: opCode)
    }

    pub static fun overloadTag(pCount: u32, allLblHash: u32) -> u32 {
        let mixed: u32 = ((allLblHash ^ (pCount *% 2654435761)) ^ (allLblHash >> 8)) & 0x0FFF
        mixed != 0 ? mixed : 1
    }

    /// Computes a deterministic 16-bit FNV-1a hash over ALL non-self parameter labels of a declaration.
    pub static fun paramLabelsHash16(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, pOffset: usize, pCount: usize) -> u32 {
        var h: u64 = 14_695_981_039_346_656_037
        var any = false
        for i in 0..pCount {
            if pOffset +% i >= extra.count {
                break
            }
            let pn: u32 = extra[pOffset +% i]
            let paux: u32 = AstArena.nodeAux(ast, pn) & 3
            if paux != 2 && paux != 3 {
                let lh: u32 = SemaMeta.paramLabelHash16(src, tokens, lblTok: AstArena.nodeB(ast, pn))
                h = (h ^ (lh as u64)) *% 1_099_511_628_211
                any = any || lh != 0
            }
        }
        if !any {
            return 0
        }
        let tag = (((h ^ (h >> 32)) ^ (h >> 16)) & 0xFFFF) as u32
        tag != 0 ? tag : 1
    }

    /// Computes a deterministic 16-bit FNV-1a hash over ALL call-site argument labels (matching `paramLabelsHash16`).
    pub static fun callArgLabelsHash16(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, argOffset: usize, argc: usize) -> u32 {
        var h: u64 = 14_695_981_039_346_656_037
        var any = false
        for i in 0..argc {
            if argOffset +% i >= extra.count {
                break
            }
            let rawLbl: u32 = AstArena.nodeToken(ast, extra[argOffset +% i])
            let lh: u32 = rawLbl > 0 ? SemaMeta.paramLabelHash16(src, tokens, lblTok: rawLbl -% 1) : 0
            h = (h ^ (lh as u64)) *% 1_099_511_628_211
            any = any || lh != 0
        }
        if !any {
            return 0
        }
        let tag = (((h ^ (h >> 32)) ^ (h >> 16)) & 0xFFFF) as u32
        tag != 0 ? tag : 1
    }
}
