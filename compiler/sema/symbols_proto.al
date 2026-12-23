/// Protocol default method monomorphization helper for `SemaIndex`.
///
/// Finds default `funDeclaration` bodies inside `protocol P { ... }` and `extend P { ... }`
/// in `moduleRoot` and registers monomorphized symbol entries onto each conforming concrete
/// type `struct S: P` or `extend T: P` (skipping methods already overridden on `S`/`T`).
proven mod compiler.sema.symbols_proto

use compiler.ast.arena
use compiler.sema.symbols_defaults
use compiler.sema.symbols_meta
use compiler.sema.symbols_ty

pub struct SemaProto {
    /// Returns `true` when `nameToken` names a registered `protocol` declaration (`flags == 0x10`).
    pub static fun isProtocolOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, ownerToken: u32) -> bool {
        if ownerToken == 0xFFFF_FFFF {
            return false
        }
        let sym: u32 = SemaMeta.lookup(syms, symbolCount: symCount, SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerToken))
        sym != 0xFFFF_FFFF && SemaMeta.symbolFlags(syms, sym) == 0x10
    }

    private static fun hasLocalMethod(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stateNode: u32, nameHash: u64) -> bool {
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        let mCnt = AstArena.nodeB(ast, stateNode) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count {
                break
            }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.funDeclaration()
                && SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, m)) == nameHash
            {
                return true
            }
        }
        false
    }

    private static fun isDeclForProto(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, d: u32, protoHash: u64) -> bool {
        let dk: u32 = AstArena.nodeKind(ast, d)
        let isProtoDecl: bool = dk == AstKind.protocolDeclaration()
        let isProtoExt: bool = dk == AstKind.structDeclaration() && (AstArena.nodeAux(ast, d) & 32) != 0
        (isProtoDecl || isProtoExt) && SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, d)) == protoHash
    }

    private static fun appendProtoMethods(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        stateNode: u32, protoDecl: u32, out: inout Span<u32>, count: usize
    ) -> usize {
        var n: usize = count
        let pOff = AstArena.nodeA(ast, protoDecl) as usize
        let pCnt = AstArena.nodeB(ast, protoDecl) as usize
        for k in 0..pCnt {
            if pOff +% k >= extra.count || n >= out.count {
                break
            }
            let fnN: u32 = extra[pOff +% k]
            if AstArena.nodeKind(ast, fnN) != AstKind.funDeclaration() {
                continue
            }
            let mHash: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, fnN))
            if SemaProto.hasLocalMethod(src, tokens, ast, extra, stateNode: stateNode, nameHash: mHash) {
                continue
            }
            var dup = false
            for prev in 0..n {
                if SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, out[prev])) == mHash {
                    dup = true
                    break
                }
            }
            if !dup {
                out[n] = fnN
                n +%= 1
            }
        }
        n
    }

    /// Collects all non-overridden protocol default `funDeclaration` nodes inherited by `stateNode`
    /// from its `conformanceDeclaration` list across `protocol P` and `extend P` blocks in `moduleRoot`.
    pub static fun collectDefaultMethods(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, stateNode: u32, out: inout Span<u32>
    ) -> usize {
        if moduleRoot == 0 {
            return 0
        }
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        let mCnt = AstArena.nodeB(ast, stateNode) as usize
        var n: usize = 0
        for j in 0..mCnt {
            if mOff +% j >= extra.count {
                break
            }
            let cm: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, cm) != AstKind.conformanceDeclaration() || AstArena.nodeAux(ast, cm) != 0 {
                continue
            }
            let pHash: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, cm))
            for di in 0..dCnt {
                if dOff +% di >= extra.count {
                    break
                }
                let d: u32 = extra[dOff +% di]
                if SemaProto.isDeclForProto(src, tokens, ast, d: d, protoHash: pHash) {
                    n = SemaProto.appendProtoMethods(src, tokens, ast, extra, stateNode: stateNode, protoDecl: d, &out, count: n)
                }
            }
        }
        n
    }

    /// Computes a deterministic 12-bit specialization tag (`1..4095`) from a concrete conformer's owner prefix hash.
    pub static fun opaqueSpecTag(_ conformerPrefix: u64) -> u32 {
        let raw = (((conformerPrefix ^ (conformerPrefix >> 32)) ^ (conformerPrefix >> 16)) & 0x0FFF) as u32
        raw != 0 ? raw : 1
    }

    /// Computes FNV-1a hash of `Owner.name_ov<hex3>` matching `PureCapiOps.fnQualHash48` for an explicit 12-bit tag.
    pub static fun taggedQualHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerPrefix: u64, nameToken: u32, tag: u32) -> u64 {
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
            h = (h ^ ((nib < 10 ? (48 +% nib) : (87 +% nib)) as u64)) *% 1_099_511_628_211
        }
        h
    }

    /// Returns the parameter index (`0..15`) of the first `some Proto` parameter on `pOffset..pCount`, or `0xFFFF_FFFF`.
    pub static fun findOpaqueParamIndex(_ ast: Span<u32>, _ extra: Span<u32>, pOffset: usize, pCount: usize) -> u32 {
        for i in 0..pCount {
            if pOffset +% i >= extra.count {
                break
            }
            let tn: u32 = AstArena.nodeA(ast, extra[pOffset +% i])
            if tn != 0 && (AstArena.nodeAux(ast, tn) & 512) != 0 {
                return i as u32
            }
        }
        0xFFFF_FFFF
    }

    /// Collects the owner tokens of all concrete `struct` declarations in `moduleRoot` conforming to `protoToken`.
    pub static fun collectConformers(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, protoToken: u32, out: inout Span<u32>
    ) -> usize {
        if moduleRoot == 0 {
            return 0
        }
        let pHash: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: protoToken)
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        var n: usize = 0
        for di in 0..dCnt {
            if dOff +% di >= extra.count || n >= out.count {
                break
            }
            let d: u32 = extra[dOff +% di]
            if AstArena.nodeKind(ast, d) != AstKind.structDeclaration() || (AstArena.nodeAux(ast, d) & 32) != 0 {
                continue
            }
            let mOff = AstArena.nodeA(ast, d) as usize
            let mCnt = AstArena.nodeB(ast, d) as usize
            for j in 0..mCnt {
                if mOff +% j >= extra.count {
                    break
                }
                let cm: u32 = extra[mOff +% j]
                if AstArena.nodeKind(ast, cm) == AstKind.conformanceDeclaration()
                    && AstArena.nodeAux(ast, cm) == 0
                    && SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, cm)) == pHash
                {
                    out[n] = AstArena.nodeToken(ast, d)
                    n +%= 1
                    break
                }
            }
        }
        n
    }

    /// Extracts `<Param: Bound>` (`conformanceDeclaration` with `aux == 1`) from `stateNode`, writing `[paramTok, boundTok]`.
    pub static fun findGenericBound(_ ast: Span<u32>, _ extra: Span<u32>, stateNode: u32, outPair: inout Span<u32>) -> bool {
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        let mCnt = AstArena.nodeB(ast, stateNode) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count {
                break
            }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.conformanceDeclaration() && AstArena.nodeAux(ast, m) == 1 {
                outPair[0] = AstArena.nodeToken(ast, m)
                outPair[1] = AstArena.nodeA(ast, m)
                return true
            }
        }
        false
    }

    /// Computes FNV-1a hash of `Owner__Arg.member` (matching `PureCapiDecl.fnQualHash48` for `Owner__Arg__member`).
    pub static fun genericSpecQualHash(
        _ src: Span<u8>, _ tokens: Span<u64>, ownerTok: u32, argTok: u32, nameTok: u32
    ) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        if (ownerTok as usize) < tokens.count {
            let ot: u64 = tokens[ownerTok as usize]
            let oo: usize = tokenOffset(ot)
            let ol: usize = tokenLength(ot)
            for i in 0..ol {
                if oo +% i < src.count {
                    h = (h ^ (src[oo +% i] as u64)) *% 1_099_511_628_211
                }
            }
        }
        h = (h ^ 0x2E) *% 1_099_511_628_211
        if (argTok as usize) < tokens.count {
            let at: u64 = tokens[argTok as usize]
            let ao: usize = tokenOffset(at)
            let al: usize = tokenLength(at)
            for i in 0..al {
                if ao +% i < src.count {
                    h = (h ^ (src[ao +% i] as u64)) *% 1_099_511_628_211
                }
            }
        }
        h = (h ^ 95) *% 1_099_511_628_211
        h = (h ^ 95) *% 1_099_511_628_211
        if (nameTok as usize) < tokens.count {
            let nt: u64 = tokens[nameTok as usize]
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
    /// Returns `true` when `tok` names a builtin collection/string/optional struct that stays `%al_obj`.
    pub static fun isBuiltinFullObjStruct(_ src: Span<u8>, tok: u64) -> bool {
        AstArena.tokenMatches(src, tok, b"Array") || AstArena.tokenMatches(src, tok, b"Dictionary")
            || AstArena.tokenMatches(src, tok, b"String") || AstArena.tokenMatches(src, tok, b"Substring")
            || AstArena.tokenMatches(src, tok, b"Optional") || AstArena.tokenMatches(src, tok, b"Any")
    }

    /// Returns `true` iff field type `(fty, tAux)` is a non-secret integer/bool/unit-enum POD scalar.
    pub static fun isPodScalarField(fty: u32, tAux: u32) -> bool {
        (tAux & (2 | 8 | 16 | 32 | 64 | 128)) == 0 && ((fty >= 1 && fty <= 8) || fty == 40 || fty == 41)
    }

    /// Returns `true` iff field type `(fty, tAux)` is opportunistically `Sendable`-safe (no `*T` or `Span<T>`).
    pub static fun isSendableField(fty: u32, tAux: u32) -> bool {
        (tAux & 128) == 0 && !SemaMeta.isSpanSemaTy(fty)
    }

    private static fun lookupNestedStructW9(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, ftn: u32) -> u64 {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 || ftn == 0 {
            return 0
        }
        let ss: u32 = SemaMeta.lookup(syms, symbolCount: symCount, SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, ftn)))
        if ss == 0xFFFF_FFFF || SemaMeta.symbolFlags(syms, ss) != 0x20 {
            return 0
        }
        let sb: usize = (ss as usize) *% stride
        sb +% 9 < syms.count ? (syms[sb +% 9] | 1) : 0
    }

    /// Updates `tFlags[0..4]` (`[0]=allPod, [1]=allSend, [2]=hasId`) for one struct field `(ftok, fty, ftn)`,
    /// recursively propagating both POD eligibility and non-`Sendable` status across nested structs!
    pub static fun updateFieldTraitFlags(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, ftok: u32, fty: u32, ftn: u32, tFlags: inout Span<u32>) {
        let tAux: u32 = ftn != 0 ? AstArena.nodeAux(ast, ftn) : 0
        var podOk: bool = SemaProto.isPodScalarField(fty: fty, tAux: tAux)
        var sendOk: bool = SemaProto.isSendableField(fty: fty, tAux: tAux)
        if fty == SemaTy.typeUser() && (tAux & (2 | 16 | 32 | 64 | 128)) == 0 {
            let nw9: u64 = SemaProto.lookupNestedStructW9(src, tokens, ast, syms, symCount: symCount, ftn: ftn)
            if nw9 != 0 {
                podOk = ((nw9 >> Wire.symPodEqHashBit()) & 1) != 0
                sendOk = sendOk && (((nw9 >> Wire.symSendableBit()) & 1) != 0)
            }
        }
        if !podOk {
            tFlags[0] = 0
        }
        if !sendOk {
            tFlags[1] = 0
        }
        if (ftok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[ftok as usize], 0x6469, len: 2) {
            tFlags[2] = 1
        }
    }

    private static fun isSynthParam1(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, isEq: bool) -> bool {
        let mOff = AstArena.nodeA(ast, fnNode) as usize
        if mOff +% 1 >= extra.count || extra[mOff +% 1] != 2 {
            return false
        }
        let pOff = extra[mOff] as usize
        let p1Tok = (pOff +% 1 < extra.count) ? (AstArena.nodeToken(ast, extra[pOff +% 1]) as usize) : tokens.count
        p1Tok < tokens.count && AstArena.tokenMatches(src, tokens[p1Tok], isEq ? b"_alSynthOther" : b"_alSynthHasher")
    }

    private static fun isManualEqOrHashFun(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32) -> bool {
        let isEq: bool = ((AstArena.nodeAux(ast, fnNode) >> 5) & 7) == 1
        let nTok = AstArena.nodeToken(ast, fnNode) as usize
        let isHash: bool = !isEq && nTok < tokens.count && AstArena.tokenMatches(src, tokens[nTok], b"hash")
        (isEq || isHash) && !SemaProto.isSynthParam1(src, tokens, ast, extra, fnNode: fnNode, isEq: isEq)
    }

    private static fun clearStructPodBit(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, symCount: u32, stride: usize, syms: inout Span<u64>) {
        if ownerToken == 0xFFFF_FFFF || stride < 10 {
            return
        }
        let sidx: u32 = SemaMeta.lookup(syms, symbolCount: symCount, SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerToken))
        if sidx != 0xFFFF_FFFF {
            let sb: usize = (sidx as usize) *% stride
            if sb +% 9 < syms.count {
                syms[sb +% 9] = syms[sb +% 9] & (0xFFFF_FFFF_FFFF_FFFF ^ ((1 as u64) << Wire.symPodEqHashBit()))
            }
        }
    }

    /// Stamps `Wire.symSynthEqBit()` (53) or `Wire.symSynthHashBit()` (54) on `ValueDeriveSynth`-generated methods,
    /// and clears `Wire.symPodEqHashBit()` on the owning struct whenever a MANUAL `operator ==` or `fun hash(` is registered!
    pub static fun markSynthValueMethod(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ meta: Span<u32>, sbase: usize, stride: usize, symCount: u32, syms: inout Span<u64>) {
        if stride < 10 || sbase +% 9 >= syms.count {
            return
        }
        if meta[7] == 2 && (meta[6] as usize) +% 1 < extra.count {
            let p1Tok = AstArena.nodeToken(ast, extra[(meta[6] as usize) +% 1]) as usize
            if p1Tok < tokens.count && AstArena.tokenMatches(src, tokens[p1Tok], b"_alSynthOther") {
                syms[sbase +% 9] = syms[sbase +% 9] | ((1 as u64) << Wire.symSynthEqBit())
                return
            }
            if p1Tok < tokens.count && AstArena.tokenMatches(src, tokens[p1Tok], b"_alSynthHasher") {
                syms[sbase +% 9] = syms[sbase +% 9] | ((1 as u64) << Wire.symSynthHashBit())
                return
            }
        }
        if meta[1] != 0xFFFF_FFFF && SemaProto.isManualEqOrHashFun(src, tokens, ast, extra, fnNode: meta[0]) {
            SemaProto.clearStructPodBit(src, tokens, ownerToken: meta[1], symCount: symCount, stride: stride, &syms)
        }
    }

    /// Records explicit `: Sendable` (`|= 1`) or `~Sendable` (`|= 2`) conformance override (`~Sendable` always dominates).
    pub static fun updateConformanceTraitFlags(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, confNode: u32, tFlags: inout Span<u32>) {
        let pTok = AstArena.nodeToken(ast, confNode) as usize
        if pTok < tokens.count && AstArena.tokenMatches(src, tokens[pTok], b"Sendable") {
            let cAux: u32 = AstArena.nodeAux(ast, confNode)
            if cAux == 0 {
                tFlags[3] |= 1
            } else if cAux == 2 {
                tFlags[3] |= 2
            }
        }
    }

    /// Scans all `conformanceDeclaration` & `funDeclaration` members of a struct for explicit `: Sendable` / `~Sendable`
    /// and manual `operator ==` / `fun hash(` overrides (disqualifying nested POD bitwise propagation).
    pub static fun scanStructConformances(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, mOffset: usize, mCount: usize, tFlags: inout Span<u32>) {
        for j in 0..mCount {
            if mOffset +% j >= extra.count {
                break
            }
            let m: u32 = extra[mOffset +% j]
            let mk: u32 = AstArena.nodeKind(ast, m)
            if mk == AstKind.conformanceDeclaration() {
                SemaProto.updateConformanceTraitFlags(src, tokens, ast, confNode: m, &tFlags)
            } else if mk == AstKind.funDeclaration() && SemaProto.isManualEqOrHashFun(src, tokens, ast, extra, fnNode: m) {
                tFlags[0] = 0
            }
        }
    }

    /// Packs `(defFields, fidx, tFlags[0..4])` into `metaBits` for `finalizeStructEntry`.
    /// Bits: `0..7`=defFields, `0x100`=allPod, `0x200`=allSend, `0x400`=hasId, `0x800`=explicitSendable, `0x1000`=explicitNonSendable.
    pub static fun packStructMetaBits(defFields: u32, fidx: u32, _ tFlags: Span<u32>) -> u32 {
        (defFields & 0xFF)
        | ((fidx > 0 && tFlags[0] != 0) ? 0x100 : 0)
        | (tFlags[1] != 0 ? 0x200 : 0)
        | (tFlags[2] != 0 ? 0x400 : 0)
        | ((tFlags[3] & 1) != 0 ? 0x800 : 0)
        | ((tFlags[3] & 2) != 0 ? 0x1000 : 0)
    }

    private static fun computeSendableBit(sAux: u32, metaBits: u32) -> u64 {
        let nonLinLoc: bool = (sAux & (Wire.structLinearFlag() | Wire.structLocalFlag())) == 0
        let isActor: bool = (sAux & Wire.structActorFlag()) != 0
        let isSend: bool = (metaBits & 0x1000) == 0 && (isActor || ((metaBits & 0x800) != 0) || (nonLinLoc && (metaBits & 0x200) != 0))
        isSend ? ((1 as u64) << Wire.symSendableBit()) : 0
    }

    /// Stamps `actor` (bit 55), `POD Eq/Hash` (bit 61), `Sendable` (bit 62, `~Sendable` dominates), and `Identifiable` (bit 63, non-`linear`) into word 9.
    pub static fun stampStructTraitBits(sAux: u32, wordOff: u32, metaBits: u32, w9: u64) -> u64 {
        let nonRes: bool = (sAux & (Wire.structLinearFlag() | Wire.structLocalFlag() | Wire.structGenericFlag() | Wire.structActorFlag())) == 0
        let actBit: u64 = (sAux & Wire.structActorFlag()) != 0 ? ((1 as u64) << Wire.symActorTypeBit()) : 0
        let podBit: u64 = (nonRes && wordOff >= 1 && wordOff <= 8 && (metaBits & 0x100) != 0) ? ((1 as u64) << Wire.symPodEqHashBit()) : 0
        let idBit: u64 = ((sAux & Wire.structLinearFlag()) == 0 && (metaBits & 0x400) != 0) ? ((1 as u64) << Wire.symIdentifiableBit()) : 0
        w9 | actBit | podBit | SemaProto.computeSendableBit(sAux: sAux, metaBits: metaBits) | idBit
    }

    /// Resolves the return-type owner prefix hash for a function (handling opaque `-> some Protocol` bodies).
    pub static fun funReturnOwnerHash(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        retTypeNode: u32, bodyNode: u32, returnType: u32, ownerToken: u32
    ) -> u64 {
        if returnType < 13 || returnType > 16 || retTypeNode == 0 {
            return 0
        }
        if (AstArena.nodeAux(ast, retTypeNode) & 512) != 0 {
            let infTok: u32 = SemaProto.inferOpaqueReturnToken(ast, extra, bodyNode: bodyNode)
            if infTok != 0xFFFF_FFFF {
                return SemaMeta.ownerPrefixHash(src, tokens, ownerToken: infTok)
            }
        }
        let rt: u32 = AstArena.nodeToken(ast, retTypeNode)
        let isSelf: bool = (rt as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[rt as usize], 0x666C6553, len: 4)
        SemaMeta.ownerPrefixHash(src, tokens, ownerToken: isSelf ? ownerToken : rt)
    }

    /// Infers the concrete struct token returned by an opaque `-> some Protocol` function body (`0xFFFF_FFFF` if unknown).
    pub static fun inferOpaqueReturnToken(_ ast: Span<u32>, _ extra: Span<u32>, bodyNode: u32) -> u32 {
        if bodyNode == 0 || AstArena.nodeKind(ast, bodyNode) != AstKind.block() {
            return 0xFFFF_FFFF
        }
        let off = AstArena.nodeA(ast, bodyNode) as usize
        let cnt = AstArena.nodeB(ast, bodyNode) as usize
        if cnt == 0 || off +% cnt > extra.count {
            return 0xFFFF_FFFF
        }
        let lastS: u32 = extra[off +% cnt -% 1]
        let sk: u32 = AstArena.nodeKind(ast, lastS)
        let exprN: u32 = (sk == AstKind.expressionStatement() || sk == AstKind.returnStatement()) ? AstArena.nodeA(ast, lastS) : lastS
        if AstArena.nodeKind(ast, exprN) == AstKind.call() && AstArena.nodeKind(ast, AstArena.nodeA(ast, exprN)) == AstKind.ident() {
            return AstArena.nodeToken(ast, AstArena.nodeA(ast, exprN))
        }
        0xFFFF_FFFF
    }

    /// Stores the struct's `ownerPrefixHash` in word 8 of its existing struct symbol (zero extra symbol slots!)
    /// when it is eligible for compact register struct ABI (`1..4` words, non-builtin).
    pub static fun stampStructPrefixHash(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, stateNode: u32, stateToken: u32,
        sidx: u32, stride: usize, syms: inout Span<u64>
    ) {
        if sidx == 0xFFFF_FFFF || stride < 10 || (AstArena.nodeAux(ast, stateNode) & 32) != 0 {
            return
        }
        let sb: usize = (sidx as usize) *% stride
        if sb +% 8 >= syms.count || (stateToken as usize) >= tokens.count || SemaProto.isBuiltinFullObjStruct(src, tokens[stateToken as usize]) {
            return
        }
        syms[sb +% 8] = SemaMeta.ownerPrefixHash(src, tokens, ownerToken: stateToken)
    }
}

test "SemaProto genericSpecQualHash distinguishes different type args and member names" {
    let src: Span<u8> = "Box u32 u64 get set"
    var toks = Span<u64>(stack: 5)
    toks[0] = ((25 as u64) << 56) | ((3 as u64) << 32) | 0
    toks[1] = ((25 as u64) << 56) | ((3 as u64) << 32) | 4
    toks[2] = ((25 as u64) << 56) | ((3 as u64) << 32) | 8
    toks[3] = ((25 as u64) << 56) | ((3 as u64) << 32) | 12
    toks[4] = ((25 as u64) << 56) | ((3 as u64) << 32) | 16
    let h1: u64 = SemaProto.genericSpecQualHash(src, toks, ownerTok: 0, argTok: 1, nameTok: 3)
    let h2: u64 = SemaProto.genericSpecQualHash(src, toks, ownerTok: 0, argTok: 2, nameTok: 3)
    let h3: u64 = SemaProto.genericSpecQualHash(src, toks, ownerTok: 0, argTok: 1, nameTok: 4)
    expect(h1 != 0 && h1 != h2 && h1 != h3 && h2 != h3)
}
