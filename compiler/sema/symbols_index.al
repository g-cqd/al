/// `al` Stage-1 Symbol & Type Table (SH2).
///
/// Resolves types (`u8`..`usize`, `bool`, `void`, `Str`, `Span<T>`) and indexes all top-level
/// functions and `struct` static methods into a flat L1-resident `Span<u64>` symbol table
/// (stride-4 words per symbol: `[name_hash, meta, node_and_file, packed_param_types]`).
proven mod compiler.sema.symbols_index

use compiler.sema.symbols_defaults
use compiler.sema.symbols_meta
use compiler.sema.symbols_overload
use compiler.sema.symbols_proto
use compiler.sema.symbols_target
use compiler.sema.symbols_ty

use compiler.abi.wire
use compiler.ast.arena
use compiler.parser.cursor

/// Compact 4-bit type tags (`0..15`) for Stage-1 self-hosting (`bootstrap/` subset).
pub struct SemaIndex {
    pub static fun registerFun(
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
        let idx = symbolState[0] as usize
        let metadataOffset = AstArena.nodeA(ast, functionNode) as usize
        if metadataOffset +% 2 >= extra.count {
            return
        }
        let pOffset = extra[metadataOffset] as usize
        let pCount: u32 = extra[metadataOffset +% 1]
        let fAux: u32 = AstArena.nodeAux(ast, functionNode)
        let returnType: u32 = (fAux & 16) != 0 ? SemaTy.typeUser : SemaMeta.resolveTypeForOwner(src, tokens, ast, syms, symbolCount: symbolState[0], ownerToken: ownerToken, extra[metadataOffset +% 2])
        let stride: usize = SemaMeta.symStride(syms)
        var packed = Span<u64>(stack: 2)
        SemaDefaults.packParams(pOffset, pCount, src, tokens, ast, extra, syms, symCount: symbolState[0], ownerToken: ownerToken, stride: stride, isNative: (fAux & 2) != 0, &packed)
        let nameToken: u32 = AstArena.nodeToken(ast, functionNode)
        let firstLbl: u32 = (pCount > 0 && pOffset < extra.count) ? AstArena.nodeB(ast, extra[pOffset]) : 0xFFFF_FFFF
        let allLblH: u32 = SemaDefaults.paramLabelsHash16(src, tokens, ast, extra, pOffset: pOffset, pCount: pCount as usize)
        let h: u64 = SemaOverload.funRegHash(src, tokens, syms, symCount: symbolState[0], ownerToken: ownerToken, nameToken: nameToken, fAux: fAux, pCount: pCount, firstLabelTok: firstLbl, allLblHash: allLblH)
        let key: u64 = h != 0 ? h : 1
        let slot: usize = SemaMeta.findInsertSlot(syms, key, fallbackIndex: idx)
        let defCnt: u32 = SemaDefaults.countDefaultParams(ast, extra, pOffset: pOffset, pCount: pCount)
        let packedPCount: u32 = (pCount & 0x0F) | ((defCnt & 0x0F) << 4)
        let sbase: usize = slot *% stride
        if sbase +% 3 >= syms.count {
            return
        }
        let isNew: bool = syms[sbase] == 0
        syms[sbase] = key
        syms[sbase +% 1] = SemaMeta.packMetadata(
            returnType: returnType & 0xFF, parameterCount: packedPCount, flags: AstArena.nodeAux(ast, functionNode) & 0xFF,
            fileIdentifier: fileIdentifier & 0xFF, ownerToken: ownerToken
        )
        let isInit: bool = (fAux & 16) != 0
        syms[sbase +% 2] = isInit
        ? ((functionNode as u64) | ((SemaOverload.initSynthToken(src, tokens, pCount: pCount, firstLabelTok: firstLbl) as u64) << 32))
        : SemaProto.funReturnOwnerHash(src, tokens, ast, extra, retTypeNode: extra[metadataOffset +% 2], bodyNode: AstArena.nodeB(ast, functionNode), returnType: returnType, ownerToken: ownerToken)
        syms[sbase +% 3] = packed[0]
        if sbase +% 4 < syms.count {
            syms[sbase +% 4] = packed[1]
        }
        SemaMeta.stampFileIdHi(&syms, sbase: sbase, stride: 10, fileId: fileIdentifier)
        let isNewFlag: u32 = isNew ? 1 : 0
        symbolState[0] +%= isNewFlag
        var fm = Span<u32>(stack: 12)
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
        SemaOverload.finishFunExtra(src, tokens, ast, extra, packed, fm, functionNode: functionNode, sbase: sbase, stride: 10, &syms, &symbolState)
        SemaIndex.stampInoutMask(ast, extra, fAux: fAux, pOffset: pOffset, pCount: pCount, fnKey: key, &syms, &symbolState)
    }
    private static fun calcInoutMask(_ ast: Span<u32>, _ extra: Span<u32>, pOffset: usize, pCount: u32) -> u32 {
        var mask: u32 = 0
        var argIdx: u32 = 0
        let n: usize = (pCount as usize) <= 32 ? (pCount as usize) : 32
        for i in 0..n {
            if pOffset +% i >= extra.count { break }
            let mode: u32 = AstArena.nodeAux(ast, extra[pOffset +% i]) & 3
            if mode == 2 || mode == 3 { continue }
            if mode == 1 && argIdx < 32 { mask |= ((1 as u32) << argIdx) }
            argIdx +%= 1
        }
        mask
    }
    private static fun stampInoutMask(_ ast: Span<u32>, _ extra: Span<u32>, fAux: u32, pOffset: usize, pCount: u32, fnKey: u64, syms: inout Span<u64>, symbolState: inout Span<u32>) {
        if (fAux & 18) != 0 { return }
        let mask: u32 = SemaIndex.calcInoutMask(ast, extra, pOffset: pOffset, pCount: pCount)
        if mask == 0 { return }
        let ik: u64 = ((14_695_981_039_346_656_037 ^ 0x494E_4F55_544D_534B) ^ fnKey) *% 1_099_511_628_211
        let key: u64 = ik != 0 ? ik : 1
        let prev: u32 = SemaMeta.lookup(syms, symbolCount: symbolState[0], key)
        if prev != 0xFFFF_FFFF {
            let b: usize = (prev as usize) *% 10
            if b +% 3 < syms.count { syms[b +% 3] = syms[b +% 3] & (mask as u64) }
        } else { SemaDefaults.registerEntry(key, returnType: 0, parameterCount: 0, flags: 0x80, fileIdentifier: 0, ownerToken: 0xFFFF_FFFF, node: 0, nameToken: 0, packed: mask as u64, &syms, &symbolState) }
    }
    pub static fun symbolStructWordWidth(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let idx: usize = ((symbolIndex as usize) *% 10) +% 5
        idx < syms.count ? ((syms[idx] & 0xFFFF_FFFF) as u32) : 0
    }
    /// Returns the flattened `i64` word width (`1` for scalar, `2` for `u128`/`i128`/`Span`/`T?`, `N` for nested struct) of a field symbol.
    pub static fun fieldWordWidth(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, typeNode: u32, fty: u32) -> u32 {
        if fty == SemaTy.typeU128 || fty == SemaTy.typeI128 || SemaMeta.isSpanSemaTy(fty) {
            return 2
        }
        if fty != SemaTy.typeUser || typeNode == 0 {
            return 1
        }
        if (AstArena.nodeAux(ast, typeNode) & 32) != 0 {
            return 2
        }
        let ss: u32 = SemaMeta.lookup(syms, symbolCount: symCount, SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, typeNode)))
        if ss != 0xFFFF_FFFF && SemaMeta.symbolFlags(syms, ss) == 0x20 {
            let w: u32 = SemaIndex.symbolStructWordWidth(syms, ss)
            return w > 0 ? w : 1
        }
        1
    }
    pub static fun storeFieldWidth(_ key: u64, symCount: u32, width: u32, syms: inout Span<u64>) {
        let fi: u32 = SemaMeta.lookup(syms, symbolCount: symCount, key)
        if fi != 0xFFFF_FFFF {
            let b: usize = (fi as usize) *% 10
            if b +% 5 < syms.count {
                syms[b +% 5] = width as u64
            }
        }
    }
    pub static fun fieldTypeOwnerPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32,
        ftn: u32, fty: u32, stateToken: u32
    ) -> u64 {
        let fOwnerHash: u64 = SemaOverload.resolveReturnOwnerPrefix(src, tokens, ast, retTypeNode: ftn, returnType: fty, ownerToken: stateToken)
        if fOwnerHash != 0 || ftn == 0 {
            return fOwnerHash
        }
        let tn: u32 = AstArena.nodeToken(ast, ftn)
        SemaMeta.isEnumOwner(src, tokens, syms, symCount: symCount, ownerToken: tn)
        ? SemaMeta.ownerPrefixHash(src, tokens, ownerToken: tn)
        : 0
    }
    private static fun markLinearRelease(
        _ src: Span<u8>, _ tokens: Span<u64>, stateToken: u32,
        symCount: u32, stride: usize, syms: inout Span<u64>
    ) {
        var rh: u64 = SemaMeta.ownerPrefixHash(src, tokens, ownerToken: stateToken)
        let rw: u64 = 0x6573_6165_6C65_72
        for ri in 0..7 {
            rh = (rh ^ ((rw >> ((ri as u64) *% 8)) & 0xFF)) *% 1_099_511_628_211
        }
        let ridx: u32 = SemaMeta.lookup(syms, symbolCount: symCount, rh)
        if ridx != 0xFFFF_FFFF && SemaDefaults.symbolParameterCount(syms, ridx) == 1 {
            let rb: usize = (ridx as usize) *% stride
            if rb +% 9 < syms.count && ((syms[rb +% 9] >> Wire.symOwnedReceiverBit) & 1) != 0 {
                syms[rb +% 9] = syms[rb +% 9] | ((1 as u64) << Wire.symLinearReleaseBit)
            }
        }
    }
    private static fun finalizeStructEntry(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, stateNode: u32, stateToken: u32, wordOff: u32, packedOffs: u64, packedWids: u64, metaBits: u32, sh: u64, syms: inout Span<u64>, symCount: u32) {
        let sidx: u32 = SemaMeta.lookup(syms, symbolCount: symCount, sh)
        if sidx == 0xFFFF_FFFF {
            return
        }
        let sb: usize = (sidx as usize) *% 10
        if sb +% 7 < syms.count {
            syms[sb +% 5] = wordOff as u64
            syms[sb +% 6] = packedOffs
            syms[sb +% 7] = packedWids
        }
        SemaProto.stampStructPrefixHash(src, tokens, ast, stateNode: stateNode, stateToken: stateToken, sidx: sidx, stride: 10, &syms)
        let sAux: u32 = AstArena.nodeAux(ast, stateNode)
        if sb +% 9 < syms.count {
            let defFields: u32 = metaBits & 0xFF
            var w9: u64 = syms[sb +% 9] | (defFields > 0 ? ((defFields as u64) << 48) : 0)
            if (sAux & Wire.structLinearFlag) != 0 {
                w9 = w9 | ((1 as u64) << Wire.symLinearTypeBit)
                SemaIndex.markLinearRelease(src, tokens, stateToken: stateToken, symCount: symCount, stride: 10, &syms)
            }
            w9 = w9 | ((sAux & Wire.structLocalFlag) != 0 ? ((1 as u64) << Wire.symLocalTypeBit) : 0)
            syms[sb +% 9] = SemaProto.stampStructTraitBits(sAux: sAux, wordOff: wordOff, metaBits: metaBits, w9: w9)
        }
    }
    private static fun registerProtoDefaults(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, stateNode: u32, stateToken: u32, fileIdentifier: u32,
        syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        var protoDefs = Span<u32>(stack: 128)
        let pdCnt: usize = SemaProto.collectDefaultMethods(src, tokens, ast, extra, moduleRoot: moduleRoot, stateNode: stateNode, &protoDefs)
        for pi in 0..pdCnt {
            SemaIndex.registerFun(src, tokens, ast, extra, functionNode: protoDefs[pi], ownerToken: stateToken, fileIdentifier: fileIdentifier, &syms, &symbolState)
        }
    }
    pub static fun indexStruct(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, stateNode: u32, fileIdentifier: u32, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let stateToken: u32 = AstArena.nodeToken(ast, stateNode)
        if (AstArena.nodeAux(ast, stateNode) & 32) != 0 && SemaProto.isProtocolOwner(src, tokens, syms, symCount: symbolState[0], ownerToken: stateToken) {
            return
        }
        let mOffset = AstArena.nodeA(ast, stateNode) as usize
        let mCount = AstArena.nodeB(ast, stateNode) as usize
        var fidx: u32 = 0
        var defFields: u32 = 0
        var wordOff: u32 = 0
        var packedFtys: u64 = 0
        var packedOffs: u64 = 0
        var packedWids: u64 = 0
        var tFlags = Span<u32>(stack: 5)
        tFlags[0] = 1
        tFlags[1] = 1
        SemaProto.scanStructConformances(src, tokens, ast, extra, mOffset: mOffset, mCount: mCount, &tFlags)
        for j in 0..mCount {
            if mOffset +% j >= extra.count {
                break
            }
            let m: u32 = extra[mOffset +% j]
            let mk: u32 = AstArena.nodeKind(ast, m)
            if mk == AstKind.funDeclaration {
                SemaIndex.registerFun(src, tokens, ast, extra, functionNode: m, ownerToken: stateToken, fileIdentifier: fileIdentifier, &syms, &symbolState)
            } else if mk == AstKind.fieldDeclaration {
                let ftok: u32 = AstArena.nodeToken(ast, m)
                let ftn: u32 = AstArena.nodeA(ast, m)
                let fty: u32 = SemaMeta.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: symbolState[0], ftn)
                let fw: u32 = SemaIndex.fieldWordWidth(src, tokens, ast, syms, symCount: symbolState[0], typeNode: ftn, fty: fty)
                SemaProto.updateFieldTraitFlags(src, tokens, ast, syms, symCount: symbolState[0], ftok: ftok, fty: fty, ftn: ftn, &tFlags)
                if fidx < 8 {
                    let sh: u64 = ((fidx *% 8) as u64)
                    packedFtys = packedFtys | (((fty & 0xFF) as u64) << sh)
                    packedOffs = packedOffs | (((wordOff & 0xFF) as u64) << sh)
                    packedWids = packedWids | (((fw & 0xFF) as u64) << sh)
                }
                let fh: u64 = SemaMeta.qualHash(src, tokens, ownerToken: stateToken, nameToken: ftok)
                let fvis: u32 = (AstArena.nodeAux(ast, m) & 8) != 0 ? 8 : 0
                let fEnumPref: u64 = SemaIndex.fieldTypeOwnerPrefix(src, tokens, ast, syms, symCount: symbolState[0], ftn: ftn, fty: fty, stateToken: stateToken)
                SemaDefaults.registerEntry(fh, returnType: fty, parameterCount: wordOff, flags: 0x40 | fvis, fileIdentifier: fileIdentifier, ownerToken: stateToken, node: m, nameToken: ftok, packed: fEnumPref, &syms, &symbolState)
                SemaIndex.storeFieldWidth(fh, symCount: symbolState[0], width: fw, &syms)
                defFields = defFields +% (AstArena.nodeB(ast, m) != 0 ? 1 : 0)
                fidx +%= 1
                wordOff +%= fw
            }
        }
        SemaIndex.registerProtoDefaults(src, tokens, ast, extra, moduleRoot: moduleRoot, stateNode: stateNode, stateToken: stateToken, fileIdentifier: fileIdentifier, &syms, &symbolState)
        let sh: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: stateToken)
        let metaBits: u32 = SemaProto.packStructMetaBits(defFields: defFields, fidx: fidx, tFlags)
        if fidx > 0 || SemaMeta.lookup(syms, symbolCount: symbolState[0], sh) == 0xFFFF_FFFF {
            SemaDefaults.registerEntry(sh, returnType: SemaTy.typeUser, parameterCount: fidx, flags: 0x20, fileIdentifier: fileIdentifier, ownerToken: stateToken, node: stateNode, nameToken: stateToken, packed: packedFtys, &syms, &symbolState)
            SemaIndex.finalizeStructEntry(src, tokens, ast, stateNode: stateNode, stateToken: stateToken, wordOff: wordOff, packedOffs: packedOffs, packedWids: packedWids, metaBits: metaBits, sh: sh, &syms, symCount: symbolState[0])
        }
    }
    pub static fun enumCaseRawVal(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, cn: u32, fallback: u64) -> u64 {
        let ve: u32 = AstArena.nodeA(ast, cn)
        if ve == 0 { return fallback }
        let vk: u32 = AstArena.nodeKind(ast, ve)
        if vk == AstKind.intLiteral {
            return SemaMeta.parseIntValChecked(src, tokens[AstArena.nodeToken(ast, ve) as usize])
        }
        if vk == AstKind.unary && AstArena.nodeAux(ast, ve) == 53 && AstArena.nodeKind(ast, AstArena.nodeA(ast, ve)) == AstKind.intLiteral {
            return 0 -% SemaMeta.parseIntValChecked(src, tokens[AstArena.nodeToken(ast, AstArena.nodeA(ast, ve)) as usize])
        }
        fallback
    }
    private static fun enumRawReturnType(_ aux: u32) -> u32 {
        if (aux & 2) != 0 { return SemaTy.typeUser }
        let rc: u32 = (aux >> 2) & 0xF
        if rc == 4 { return SemaTy.typeU64 }
        rc == 8 ? SemaTy.typeI64 : SemaTy.typeU32
    }
    pub static fun indexEnum(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        enNode: u32, fileIdentifier: u32, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let enToken: u32 = AstArena.nodeToken(ast, enNode)
        let cOffset = AstArena.nodeA(ast, enNode) as usize
        let cCount = AstArena.nodeB(ast, enNode) as usize
        let enRetTy: u32 = SemaIndex.enumRawReturnType(AstArena.nodeAux(ast, enNode))
        var caseTotal: u32 = 0
        for k in 0..cCount {
            if cOffset +% k >= extra.count { break }
            if AstArena.nodeKind(ast, extra[cOffset +% k]) != AstKind.funDeclaration { caseTotal +%= 1 }
        }
        let eh: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: enToken)
        SemaDefaults.registerEntry(eh, returnType: enRetTy, parameterCount: caseTotal, flags: 0x80, fileIdentifier: fileIdentifier, ownerToken: enToken, node: enNode, nameToken: enToken, packed: 0, &syms, &symbolState)
        var cidx: u64 = 0
        for j in 0..cCount {
            if cOffset +% j >= extra.count { break }
            let cn: u32 = extra[cOffset +% j]
            if AstArena.nodeKind(ast, cn) == AstKind.funDeclaration {
                SemaIndex.registerFun(src, tokens, ast, extra, functionNode: cn, ownerToken: enToken, fileIdentifier: fileIdentifier, &syms, &symbolState)
                continue
            }
            let ctok: u32 = AstArena.nodeToken(ast, cn)
            let cval: u64 = SemaIndex.enumCaseRawVal(src, tokens, ast, cn: cn, fallback: cidx)
            let ch: u64 = SemaMeta.qualHash(src, tokens, ownerToken: enToken, nameToken: ctok)
            SemaDefaults.registerEntry(ch, returnType: enRetTy, parameterCount: (cval & 0xFF) as u32, flags: 0x80, fileIdentifier: fileIdentifier, ownerToken: enToken, node: cn, nameToken: ctok, packed: cval, &syms, &symbolState)
            let dh: u64 = SemaMeta.dotHash(src, tokens, nameToken: ctok)
            let prevDot: u32 = SemaMeta.lookup(syms, symbolCount: symbolState[0], dh)
            if prevDot == 0xFFFF_FFFF {
                SemaDefaults.registerEntry(dh, returnType: enRetTy, parameterCount: (cval & 0xFF) as u32, flags: 0x80, fileIdentifier: fileIdentifier, ownerToken: enToken, node: cn, nameToken: ctok, packed: cval, &syms, &symbolState)
            } else {
                let pBase: usize = (prevDot as usize) *% SemaMeta.symStride(syms)
                if pBase +% 9 < syms.count && (SemaMeta.symbolFlags(syms, prevDot) != 0x80 || SemaDefaults.symbolEnumValue64(syms, prevDot) != cval) {
                    syms[pBase +% 9] = syms[pBase +% 9] | ((1 as u64) << 40)
                }
            }
            cidx = cval +% 1
        }
    }
    pub static fun updateFieldSlotMeta(
        _ src: Span<u8>, _ tokens: Span<u64>, stateToken: u32, ftok: u32,
        wordOff: u32, fw: u32, symCount: u32, stride: usize, syms: inout Span<u64>
    ) {
        let fi: u32 = SemaMeta.lookup(syms, symbolCount: symCount, SemaMeta.qualHash(src, tokens, ownerToken: stateToken, nameToken: ftok))
        if fi == 0xFFFF_FFFF {
            return
        }
        let fb: usize = (fi as usize) *% stride
        if fb +% 5 < syms.count {
            syms[fb +% 1] = (syms[fb +% 1] & 0xFFFF_FFFF_FFFF_00FF) | (((wordOff & 0xFF) as u64) << 8)
            syms[fb +% 5] = fw as u64
        }
    }
    pub static fun refreshOneStruct(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        stateNode: u32, symCount: u32, markCycles: bool, syms: inout Span<u64>
    ) {
        let stateToken: u32 = AstArena.nodeToken(ast, stateNode)
        let mOffset = AstArena.nodeA(ast, stateNode) as usize
        let mCount = AstArena.nodeB(ast, stateNode) as usize
        var fidx: u32 = 0
        var wordOff: u32 = 0
        var packedOffs: u64 = 0
        var packedWids: u64 = 0
        for j in 0..mCount {
            if mOffset +% j >= extra.count {
                break
            }
            let m: u32 = extra[mOffset +% j]
            if AstArena.nodeKind(ast, m) == AstKind.fieldDeclaration {
                let ftn: u32 = AstArena.nodeA(ast, m)
                let fty: u32 = SemaMeta.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: symCount, ftn)
                let fw: u32 = SemaIndex.fieldWordWidth(src, tokens, ast, syms, symCount: symCount, typeNode: ftn, fty: fty)
                if fidx < 8 {
                    let sh: u64 = ((fidx *% 8) as u64)
                    packedOffs = packedOffs | (((wordOff & 0xFF) as u64) << sh)
                    packedWids = packedWids | (((fw & 0xFF) as u64) << sh)
                }
                SemaIndex.updateFieldSlotMeta(src, tokens, stateToken: stateToken, ftok: AstArena.nodeToken(ast, m), wordOff: wordOff, fw: fw, symCount: symCount, stride: 10, &syms)
                fidx +%= 1
                wordOff +%= fw
            }
        }
        let sidx: u32 = SemaMeta.lookup(syms, symbolCount: symCount, SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: stateToken))
        if sidx != 0xFFFF_FFFF {
            let sb: usize = (sidx as usize) *% 10
            if sb +% 9 < syms.count {
                let prevW: u64 = syms[sb +% 5]
                syms[sb +% 5] = wordOff as u64
                syms[sb +% 6] = packedOffs
                syms[sb +% 7] = packedWids
                if markCycles && (prevW != (wordOff as u64) || wordOff > 64) {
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
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.structDeclaration && (AstArena.nodeAux(ast, d) & 32) == 0 {
                SemaIndex.refreshOneStruct(src, tokens, ast, extra, stateNode: d, symCount: symCount, markCycles: markCycles, &syms)
            }
        }
    }
    private static fun preRegisterOneType(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, d: u32, dk: u32, fileIdentifier: u32,
        syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let tok: u32 = AstArena.nodeToken(ast, d)
        let h: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: tok)
        if SemaMeta.lookup(syms, symbolCount: symbolState[0], h) != 0xFFFF_FFFF {
            return
        }
        let fl: u32 = dk == AstKind.enumDeclaration ? 0x80 : (dk == AstKind.protocolDeclaration ? 0x10 : (dk == AstKind.typeAliasDeclaration ? 0x04 : 0x20))
        let rt: u32 = dk == AstKind.typeAliasDeclaration
        ? SemaMeta.resolveType(src, tokens, ast, AstArena.nodeA(ast, d))
        : (dk == AstKind.enumDeclaration ? ((AstArena.nodeAux(ast, d) & 2) != 0 ? SemaTy.typeUser : SemaTy.typeU32) : SemaTy.typeUser)
        SemaDefaults.registerEntry(h, returnType: rt, parameterCount: 0, flags: fl, fileIdentifier: fileIdentifier, ownerToken: tok, node: d, nameToken: tok, packed: 0, &syms, &symbolState)
    }
    /// Pre-registers all top-level `struct`, `enum`, `protocol`, and `type` alias names in `moduleRoot`.
    pub static fun preRegisterTypes(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        dOff: usize, dCnt: usize, fileIdentifier: u32, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration || dk == AstKind.protocolDeclaration || dk == AstKind.typeAliasDeclaration {
                SemaIndex.preRegisterOneType(src, tokens, ast, d: d, dk: dk, fileIdentifier: fileIdentifier, &syms, &symbolState)
            }
        }
    }
    /// Indexes all top-level functions, struct methods/fields, and enum cases in `mod_root` into `syms`.
    /// Returns total registered symbol count (`sym_st[0]`).
    pub static fun preRegisterModuleTypes(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, fileIdentifier: u32, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        SemaIndex.preRegisterTypes(src, tokens, ast, extra, dOff: dOff, dCnt: dCnt, fileIdentifier: fileIdentifier, &syms, &symbolState)
    }
    pub static fun indexModule(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, fileIdentifier: u32, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) -> u32 {
        let declarationOffset = AstArena.nodeA(ast, moduleRoot) as usize
        let declarationCount = AstArena.nodeB(ast, moduleRoot) as usize
        SemaIndex.preRegisterTypes(src, tokens, ast, extra, dOff: declarationOffset, dCnt: declarationCount, fileIdentifier: fileIdentifier, &syms, &symbolState)
        for i in 0..declarationCount {
            if declarationOffset +% i >= extra.count { break }
            let d: u32 = extra[declarationOffset +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration { SemaIndex.registerFun(src, tokens, ast, extra, functionNode: d, ownerToken: 0xFFFF_FFFF, fileIdentifier: fileIdentifier, &syms, &symbolState) }
            else if dk == AstKind.structDeclaration { SemaIndex.indexStruct(src, tokens, ast, extra, moduleRoot: moduleRoot, stateNode: d, fileIdentifier: fileIdentifier, &syms, &symbolState) }
            else if dk == AstKind.enumDeclaration { SemaIndex.indexEnum(src, tokens, ast, extra, enNode: d, fileIdentifier: fileIdentifier, &syms, &symbolState) }
        }
        let sc: u32 = symbolState.count > 0 ? symbolState[0] : 0
        for _ in 0..5 { SemaIndex.refreshStructLayouts(src, tokens, ast, extra, moduleRoot: moduleRoot, symCount: sc, markCycles: false, &syms) }
        SemaIndex.refreshStructLayouts(src, tokens, ast, extra, moduleRoot: moduleRoot, symCount: sc, markCycles: true, &syms)
        SymbolsTarget.registerModuleTargetMasks(src, tokens, ast, extra, moduleRoot: moduleRoot, &syms, &symbolState)
        symbolState.count > 0 ? symbolState[0] : sc
    }
    /// Returns the full 16-bit `fileIdentifier` (`0..65535`) of `symbolIndex` (low 8 bits in word 1, high 8 bits in word 9 bits 24..31).
    pub static fun symbolFileIdentifier(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = (symbolIndex as usize) *% 10
        if base +% 1 >= syms.count { return 0 }
        let lo: u32 = SemaMeta.metadataFileIdentifier(syms[base +% 1])
        let hi: u32 = base +% 9 < syms.count ? (((syms[base +% 9] >> 24) & 0xFF) as u32) : 0
        lo | (hi << 8)
    }
    pub static fun symbolDefaultParameterCount(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% 10) +% 1
        if base >= syms.count {
            return 0
        }
        let fl: u32 = SemaMeta.metadataFlags(syms[base])
        (fl & 0xE0) != 0 ? 0 : ((SemaMeta.metadataParameterCount(syms[base]) >> 4) & 0x0F)
    }
}
