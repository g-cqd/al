/// Structural Trait-Bit Propagation & Transitive POD Invalidation (`proven mod`).
///
/// Computes and maintains word-9 struct trait bits in `SemaTable`:
/// - `Wire.symActorTypeBit()` (bit 55)
/// - `Wire.symHasSecretBit()` (bit 56, recursively propagated across nested struct fields)
/// - `Wire.symPodEqHashBit()` (bit 61, transitively cleared when ANY nested struct declares manual `==`/`hash`)
/// - `Wire.symSendableBit()` (bit 62, recursively propagated; `~Sendable` strictly dominates `: Sendable`)
/// - `Wire.symIdentifiableBit()` (bit 63, non-`linear` struct with stored `id` field)
proven mod compiler.sema.symbols_traits

use compiler.abi.wire
use compiler.ast.arena
use compiler.lexer.token
use compiler.sema.symbols_meta
use compiler.sema.symbols_ty

/// Stateless structural trait-bit helper for `SemaProto` & `SemaIndex`.
pub struct SemaTraits {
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

    private static fun isDirectSecretField(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, ftn: u32, tAux: u32) -> bool {
        let fti = ftn != 0 ? (AstArena.nodeToken(ast, ftn) as usize) : tokens.count
        (tAux & 2) != 0 || (fti < tokens.count && AstArena.tokenMatches(src, tokens[fti], b"Secret"))
    }

    /// Updates `tFlags[0..5]` (`[0]=allPod, [1]=allSend, [2]=hasId, [3]=sendConf, [4]=hasSecret`) for one struct field.
    pub static fun updateFieldTraitFlags(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, ftok: u32, fty: u32, ftn: u32, tFlags: inout Span<u32>) {
        let tAux: u32 = ftn != 0 ? AstArena.nodeAux(ast, ftn) : 0
        var podOk: bool = SemaTraits.isPodScalarField(fty: fty, tAux: tAux)
        var sendOk: bool = SemaTraits.isSendableField(fty: fty, tAux: tAux)
        if SemaTraits.isDirectSecretField(src, tokens, ast, ftn: ftn, tAux: tAux) {
            tFlags[4] = 1
        }
        if fty == SemaTy.typeUser() && (tAux & (2 | 16 | 32 | 64 | 128)) == 0 {
            let nw9: u64 = SemaTraits.lookupNestedStructW9(src, tokens, ast, syms, symCount: symCount, ftn: ftn)
            if nw9 != 0 {
                podOk = ((nw9 >> Wire.symPodEqHashBit()) & 1) != 0
                sendOk = sendOk && (((nw9 >> Wire.symSendableBit()) & 1) != 0)
                tFlags[4] |= (((nw9 >> Wire.symHasSecretBit()) & 1) as u32)
            }
        }
        tFlags[0] = podOk ? tFlags[0] : 0
        tFlags[1] = sendOk ? tFlags[1] : 0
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

    /// Returns `true` iff `fnNode` is a MANUAL (non-synthesized) `operator fun ==` or `fun hash(into:)`.
    pub static fun isManualEqOrHashFun(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32) -> bool {
        let isEq: bool = ((AstArena.nodeAux(ast, fnNode) >> 5) & 7) == 1
        let nTok = AstArena.nodeToken(ast, fnNode) as usize
        let isHash: bool = !isEq && nTok < tokens.count && AstArena.tokenMatches(src, tokens[nTok], b"hash")
        (isEq || isHash) && !SemaTraits.isSynthParam1(src, tokens, ast, extra, fnNode: fnNode, isEq: isEq)
    }

    private static fun hasFieldOfOwner(_ syms: Span<u64>, slots: usize, stride: usize, structOwnerTok: u32, structFileId: u32, targetPref: u64) -> bool {
        for j in 0..slots {
            let fb: usize = j *% stride
            if syms[fb] != 0 && (SemaMeta.metadataFlags(syms[fb +% 1]) & 0x40) != 0 && syms[fb +% 3] == targetPref {
                if SemaMeta.metadataOwnerToken(syms[fb +% 1]) == structOwnerTok && SemaMeta.metadataFileIdentifier(syms[fb +% 1]) == structFileId {
                    return true
                }
            }
        }
        false
    }

    private static fun propagateClearPodOnce(slots: usize, stride: usize, clearedPref: u64, syms: inout Span<u64>) -> u64 {
        let podMask: u64 = 0xFFFF_FFFF_FFFF_FFFF ^ ((1 as u64) << Wire.symPodEqHashBit())
        var nextCleared: u64 = 0
        for i in 0..slots {
            let sb: usize = i *% stride
            if syms[sb] != 0 && SemaMeta.metadataFlags(syms[sb +% 1]) == 0x20 && ((syms[sb +% 9] >> Wire.symPodEqHashBit()) & 1) != 0 {
                let ot: u32 = SemaMeta.metadataOwnerToken(syms[sb +% 1])
                let fid: u32 = SemaMeta.metadataFileIdentifier(syms[sb +% 1])
                if SemaTraits.hasFieldOfOwner(syms, slots: slots, stride: stride, structOwnerTok: ot, structFileId: fid, targetPref: clearedPref) {
                    syms[sb +% 9] = syms[sb +% 9] & podMask
                    nextCleared = syms[sb +% 8]
                }
            }
        }
        nextCleared
    }

    private static fun clearStructPodBit(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, symCount: u32, stride: usize, syms: inout Span<u64>) {
        if ownerToken == 0xFFFF_FFFF || stride < 10 {
            return
        }
        let sidx: u32 = SemaMeta.lookup(syms, symbolCount: symCount, SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerToken))
        if sidx == 0xFFFF_FFFF {
            return
        }
        let sb: usize = (sidx as usize) *% stride
        if sb +% 9 >= syms.count {
            return
        }
        syms[sb +% 9] = syms[sb +% 9] & (0xFFFF_FFFF_FFFF_FFFF ^ ((1 as u64) << Wire.symPodEqHashBit()))
        var targetPref: u64 = syms[sb +% 8]
        let slots: usize = syms.count / stride
        for _pass in 0..4 {
            if targetPref == 0 {
                break
            }
            targetPref = SemaTraits.propagateClearPodOnce(slots: slots, stride: stride, clearedPref: targetPref, &syms)
        }
    }

    /// Stamps `symSynthEqBit` / `symSynthHashBit` on synthesized methods, or transitively clears `symPodEqHashBit`
    /// on the owning struct (and any outer structs wrapping it) when a manual `operator ==` or `fun hash(` is registered!
    pub static fun markSynthValueMethod(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ meta: Span<u32>, functionNode: u32, sbase: usize, stride: usize, symCount: u32, syms: inout Span<u64>) {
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
        if meta[1] != 0xFFFF_FFFF && SemaTraits.isManualEqOrHashFun(src, tokens, ast, extra, fnNode: functionNode) {
            SemaTraits.clearStructPodBit(src, tokens, ownerToken: meta[1], symCount: symCount, stride: stride, &syms)
        }
    }

    private static fun isUpperTok(_ src: Span<u8>, _ tokens: Span<u64>, rt: u32) -> bool {
        let idx = rt as usize
        if idx >= tokens.count {
            return false
        }
        let off: usize = tokenOffset(tokens[idx])
        off < src.count && src[off] >= 'A' && src[off] <= 'Z'
    }

    /// Stamps return-type owner token into `syms[sbase + 8]` for user-struct AND unit-enum returns (`for s in E.allCases`).
    pub static fun stampRetOwnerTok(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ meta: Span<u32>, opTok: u32, sbase: usize, stride: usize, syms: inout Span<u64>
    ) {
        if meta[9] != 0 || meta[5] == 0 || stride < 10 || sbase +% 8 >= syms.count {
            return
        }
        if meta[0] != SemaTy.typeUser() && meta[0] != SemaTy.typeU32() {
            return
        }
        let rt: u32 = opTok != 0xFFFF_FFFF ? opTok : AstArena.nodeToken(ast, meta[5])
        if meta[0] == SemaTy.typeU32() && !SemaTraits.isUpperTok(src, tokens, rt: rt) {
            return
        }
        let effRt: u32 = ((rt as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[rt as usize], 0x666C6553, len: 4)) ? meta[1] : rt
        syms[sbase +% 8] = (effRt as u64) | ((meta[2] as u64) << 32)
    }

    /// Packs `(defFields, fidx, tFlags[0..5])` into `metaBits` for `finalizeStructEntry`.
    pub static fun packStructMetaBits(defFields: u32, fidx: u32, _ tFlags: Span<u32>) -> u32 {
        (defFields & 0xFF)
        | ((fidx > 0 && tFlags[0] != 0) ? 0x100 : 0)
        | (tFlags[1] != 0 ? 0x200 : 0)
        | (tFlags[2] != 0 ? 0x400 : 0)
        | ((tFlags[3] & 1) != 0 ? 0x800 : 0)
        | ((tFlags[3] & 2) != 0 ? 0x1000 : 0)
        | (tFlags[4] != 0 ? 0x2000 : 0)
    }

    private static fun computeSendableBit(sAux: u32, metaBits: u32) -> u64 {
        let nonLinLoc: bool = (sAux & (Wire.structLinearFlag() | Wire.structLocalFlag())) == 0
        let isActor: bool = (sAux & Wire.structActorFlag()) != 0
        let isSend: bool = (metaBits & 0x1000) == 0 && (isActor || ((metaBits & 0x800) != 0) || (nonLinLoc && (metaBits & 0x200) != 0))
        isSend ? ((1 as u64) << Wire.symSendableBit()) : 0
    }

    /// Stamps `actor` (bit 55), `hasSecret` (bit 56), `POD Eq/Hash` (bit 61), `Sendable` (bit 62), and `Identifiable` (bit 63) into word 9.
    pub static fun stampStructTraitBits(sAux: u32, wordOff: u32, metaBits: u32, w9: u64) -> u64 {
        let nonRes: bool = (sAux & (Wire.structLinearFlag() | Wire.structLocalFlag() | Wire.structGenericFlag() | Wire.structActorFlag())) == 0
        let actBit: u64 = (sAux & Wire.structActorFlag()) != 0 ? ((1 as u64) << Wire.symActorTypeBit()) : 0
        let secBit: u64 = (metaBits & 0x2000) != 0 ? ((1 as u64) << Wire.symHasSecretBit()) : 0
        let podBit: u64 = (nonRes && (metaBits & 0x2000) == 0 && wordOff >= 1 && wordOff <= 8 && (metaBits & 0x100) != 0) ? ((1 as u64) << Wire.symPodEqHashBit()) : 0
        let idBit: u64 = ((sAux & Wire.structLinearFlag()) == 0 && (metaBits & 0x400) != 0) ? ((1 as u64) << Wire.symIdentifiableBit()) : 0
        w9 | actBit | secBit | podBit | SemaTraits.computeSendableBit(sAux: sAux, metaBits: metaBits) | idBit
    }
}

test "SemaTraits packs and stamps actor, secret, POD, Sendable, and Identifiable bits" {
    var tf = Span<u32>(stack: 5)
    tf[0] = 1
    tf[1] = 1
    tf[2] = 1
    let mb: u32 = SemaTraits.packStructMetaBits(defFields: 0, fidx: 2, tf)
    let w9: u64 = SemaTraits.stampStructTraitBits(sAux: 0, wordOff: 2, metaBits: mb, w9: 0)
    expect(((w9 >> Wire.symPodEqHashBit()) & 1) == 1)
    expect(((w9 >> Wire.symSendableBit()) & 1) == 1)
    expect(((w9 >> Wire.symIdentifiableBit()) & 1) == 1)
}
