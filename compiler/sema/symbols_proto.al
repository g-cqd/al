/// Protocol default method monomorphization helper for `SemaIndex`.
///
/// Finds default `funDeclaration` bodies inside `protocol P { ... }` and `extend P { ... }`
/// in `moduleRoot` and registers monomorphized symbol entries onto each conforming concrete
/// type `struct S: P` or `extend T: P` (skipping methods already overridden on `S`/`T`).
proven mod compiler.sema.symbols_proto

use compiler.abi.wire
use compiler.ast.arena
use compiler.ast.tok_hash
use compiler.parser.cursor
use compiler.sema.symbols_defaults
use compiler.sema.symbols_meta
use compiler.sema.symbols_traits
use compiler.sema.symbols_ty
pub struct SemaProto {
    /// Returns `true` when `nameToken` names a registered `protocol` declaration (`flags == 0x10`).
    pub static fun isProtocolOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, ownerToken: u32) -> bool {
        if ownerToken == 0xFFFF_FFFF { return false }
        let sym: u32 = SemaMeta.lookup(syms, symbolCount: symCount, SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerToken))
        sym != 0xFFFF_FFFF && SemaMeta.symbolFlags(syms, sym) == 0x10
    }
    private static fun hasLocalMethod(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stateNode: u32, nameHash: u64) -> bool {
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        let mCnt = AstArena.nodeB(ast, stateNode) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.funDeclaration && SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, m)) == nameHash { return true }
        }
        false
    }
    private static fun isDeclForProto(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, d: u32, protoHash: u64) -> bool {
        let dk: u32 = AstArena.nodeKind(ast, d)
        (dk == AstKind.protocolDeclaration || (dk == AstKind.structDeclaration && (AstArena.nodeAux(ast, d) & 32) != 0))
            && SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, d)) == protoHash
    }
    private static fun appendProtoMethods(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stateNode: u32, protoDecl: u32, out: inout Span<u32>, count: usize) -> usize {
        var n: usize = count
        let pOff = AstArena.nodeA(ast, protoDecl) as usize
        let pCnt = AstArena.nodeB(ast, protoDecl) as usize
        for k in 0..pCnt {
            if pOff +% k >= extra.count || n >= out.count { break }
            let fnN: u32 = extra[pOff +% k]
            if AstArena.nodeKind(ast, fnN) != AstKind.funDeclaration { continue }
            let mHash: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, fnN))
            if SemaProto.hasLocalMethod(src, tokens, ast, extra, stateNode: stateNode, nameHash: mHash) { continue }
            var dup = false
            for prev in 0..n { if SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, out[prev])) == mHash { dup = true
                break } }
            if !dup { out[n] = fnN
                n +%= 1 }
        }
        n
    }
    /// Collects all non-overridden protocol default `funDeclaration` nodes inherited by `stateNode` in `moduleRoot`.
    pub static fun collectDefaultMethods(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, stateNode: u32, out: inout Span<u32>) -> usize {
        if moduleRoot == 0 { return 0 }
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        let mCnt = AstArena.nodeB(ast, stateNode) as usize
        var n: usize = 0
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let cm: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, cm) != AstKind.conformanceDeclaration || AstArena.nodeAux(ast, cm) != 0 { continue }
            let pHash: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, cm))
            for di in 0..dCnt {
                if dOff +% di >= extra.count { break }
                let d: u32 = extra[dOff +% di]
                if SemaProto.isDeclForProto(src, tokens, ast, d: d, protoHash: pHash) { n = SemaProto.appendProtoMethods(src, tokens, ast, extra, stateNode: stateNode, protoDecl: d, &out, count: n) }
            }
        }
        n
    }
    /// Computes a deterministic 12-bit specialization tag (`1..4095`) using SplitMix64 avalanche mixing.
    pub static fun opaqueSpecTag(_ conformerPrefix: u64) -> u32 {
        let z0: u64 = (conformerPrefix ^ (conformerPrefix >> 30)) *% 0xBF58_476D_1CE4_E5B9
        let z1: u64 = (z0 ^ (z0 >> 27)) *% 0x94D0_49BB_1331_11EB
        let raw = ((z1 ^ (z1 >> 31)) & 0x0FFF) as u32
        raw != 0 ? raw : 1
    }
    /// Combines `1..4` concrete conformer prefix hashes into a deterministic non-linear 12-bit specialization tag (`t1018`/`t1130`).
    pub static fun multiOpaqueSpecTag(_ prefs: Span<u64>, count: usize) -> u32 {
        if count == 0 || prefs.count == 0 { return 1 }
        var acc: u64 = prefs[0]
        for i in 1..count { if i < prefs.count { acc = ((acc ^ (prefs[i] *% 0x9E37_79B9_7F4A_7C15)) ^ (acc >> 30)) *% 0xBF58_476D_1CE4_E5B9 } }
        SemaProto.opaqueSpecTag(acc)
    }

    /// Computes an order-sensitive owner prefix hash combining `Owner.` with an optional generic struct arg `Arg.` (`t1018`).
    pub static fun genericStructSpecPrefix(_ src: Span<u8>, _ tokens: Span<u64>, ownerTok: u32, argTok: u32) -> u64 {
        let base: u64 = SemaMeta.ownerPrefixHash(src, tokens, ownerToken: ownerTok)
        argTok == 0xFFFF_FFFF ? base : ((base *% 0x9E37_79B9_7F4A_7C15) ^ SemaMeta.ownerPrefixHash(src, tokens, ownerToken: argTok))
    }

    /// Computes FNV-1a hash of `Owner.name_ov<hex3>` matching `DriverCapiOps.fnQualHash48` for an explicit 12-bit tag.
    pub static fun taggedQualHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerPrefix: u64, nameToken: u32, tag: u32) -> u64 {
        var h: u64 = TokHash.fnv64ContinueTokenAt(ownerPrefix != 0 ? ownerPrefix : TokHash.basis64, src, tokens, nameToken)
        h = TokHash.fnv64Mix(TokHash.fnv64Mix(TokHash.fnv64Mix(h, 95), 111), 118)
        for i in 0..3 {
            let nib: u32 = (tag >> ((8 -% (i *% 4)) as u32)) & 0xF
            h = TokHash.fnv64Mix(h, (nib < 10 ? (48 +% nib) : (87 +% nib)) as u8)
        }
        h
    }

    /// Collects all `some Proto` parameter indices (`0..15`, up to 4) into `out`, returning count (`t1018`).
    pub static fun collectOpaqueParamIndices(_ ast: Span<u32>, _ extra: Span<u32>, pOffset: usize, pCount: usize, out: inout Span<u32>) -> usize {
        var n: usize = 0
        let lim: usize = pCount <= 16 ? pCount : 16
        for i in 0..lim {
            if pOffset +% i >= extra.count || n >= out.count { break }
            let tn: u32 = AstArena.nodeA(ast, extra[pOffset +% i])
            if tn != 0 && (AstArena.nodeAux(ast, tn) & 512) != 0 { out[n] = i as u32
                n +%= 1 }
        }
        n
    }

    /// Extracts all `1..4` opaque parameter indices for `symIdx` (`syms[sbase+7]` `"MOPQ"` multi-opaque word or `syms[sbase+9]` single slot, `t1018`).
    pub static fun symOpaqueParamIndices(_ syms: Span<u64>, symIdx: u32, out: inout Span<u32>) -> usize {
        if symIdx == 0xFFFF_FFFF { return 0 }
        let sb: usize = (symIdx as usize) *% 10
        if sb +% 9 >= syms.count || (syms[sb +% 9] & ((1 as u64) << Wire.symOpaqueParamBit)) == 0 { return 0 }
        if (syms[sb +% 7] >> 32) == 0x5051_4F4D {
            let pk: u64 = syms[sb +% 7] & 0xFFFF
            out[0] = (pk & 0x0F) as u32
            var n: usize = 1
            for k in 1..4 {
                let v = ((pk >> ((k *% 4) as u64)) & 0x0F) as u32
                if v > 0 && n < out.count { out[n] = v
                    n +%= 1 }
            }
            return n
        }
        out[0] = ((syms[sb +% 9] >> 48) & 0x0F) as u32
        1
    }

    /// Returns the parameter index (`0..15`) of the first `some Proto` parameter on `pOffset..pCount`, or `0xFFFF_FFFF`.
    pub static fun findOpaqueParamIndex(_ ast: Span<u32>, _ extra: Span<u32>, pOffset: usize, pCount: usize) -> u32 {
        var tmp = Span<u32>(stack: 1)
        SemaProto.collectOpaqueParamIndices(ast, extra, pOffset: pOffset, pCount: pCount, &tmp) > 0 ? tmp[0] : 0xFFFF_FFFF
    }

    private static fun symIsGenStruct(_ syms: Span<u64>, symIdx: u32, bit: u64) -> bool {
        let sb: usize = (symIdx as usize) *% 10
        symIdx != 0xFFFF_FFFF && sb +% 9 < syms.count && ((syms[sb +% 9] >> bit) & 1) != 0
    }
    /// Computes a non-zero 16-bit protocol conformance hash (`1..65535`) for cross-module `syms[sb + 4]` lookup (`t1023`).
    pub static fun protoHash16(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32) -> u16 {
        let h: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: tok)
        let lo = ((h ^ (h >> 16) ^ (h >> 32)) & 0xFFFF) as u16
        lo != 0 ? lo : 1
    }
    /// Returns the `"Struct."` owner prefix hash directly from `syms[symIdx * 10]` (works 100% cross-module, including `String`).
    pub static fun structPrefixBySym(_ syms: Span<u64>, symIdx: u32) -> u64 {
        let sb: usize = (symIdx as usize) *% 10
        (symIdx != 0xFFFF_FFFF && sb < syms.count && syms[sb] != 0) ? TokHash.fnv64Mix(syms[sb], 0x2E) : 0
    }
    /// Returns `true` iff struct symbol `symIdx` is a bounded generic struct (`struct S<R: Proto>`, bit 42 of `syms[sb + 9]`).
    pub static fun isBoundedGenericStructBySym(_ syms: Span<u64>, symIdx: u32) -> bool { SemaProto.symIsGenStruct(syms, symIdx: symIdx, bit: 42) }
    /// Returns `true` iff struct symbol `symIdx` has a generic-typed field (`bit 43` of `syms[sb + 9]`, `t1023`).
    pub static fun hasGenericFieldBySym(_ syms: Span<u64>, symIdx: u32) -> bool { SemaProto.symIsGenStruct(syms, symIdx: symIdx, bit: 43) }
    /// Returns `true` iff struct symbol `symIdx` conforms to `protoH16` (checked across all 4 × 16-bit slots in `syms[sb + 4]`).
    pub static fun structConformsProtoHash16(_ syms: Span<u64>, symIdx: u32, protoH16: u16) -> bool {
        let sb: usize = (symIdx as usize) *% 10
        if symIdx == 0xFFFF_FFFF || protoH16 == 0 || sb +% 4 >= syms.count || syms[sb +% 4] == 0 { return false }
        let pk: u64 = syms[sb +% 4]
        for k in 0..4 { if (((pk >> ((k *% 16) as u64)) & 0xFFFF) as u16) == protoH16 { return true } }
        false
    }
    /// Collects all concrete (or bounded-generic when `wantGeneric`) structs across ALL modules in `syms` conforming to `protoToken` (`0x8000_0000 | symIdx`).
    pub static fun collectCrossModuleConformers(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, protoToken: u32, wantGeneric: bool, out: inout Span<u32>, countIn: usize) -> usize {
        let _sc: u32 = symCount
        let pH16: u16 = SemaProto.protoHash16(src, tokens, tok: protoToken)
        var n: usize = countIn
        let lim: usize = syms.count / 10
        for s in 0..lim {
            if n >= out.count { break }
            let sb: usize = s *% 10
            if syms[sb] == 0 || SemaMeta.metadataFlags(syms[sb +% 1]) != 0x20 { continue }
            if SemaProto.isBoundedGenericStructBySym(syms, symIdx: s as u32) != wantGeneric || !SemaProto.structConformsProtoHash16(syms, symIdx: s as u32, protoH16: pH16) { continue }
            var dup = false
            for j in 0..n { if (out[j] & 0x8000_0000) != 0 && syms[((out[j] & 0x7FFF_FFFF) as usize) *% 10] == syms[sb] { dup = true
                break } }
            if !dup { out[n] = (s as u32) | 0x8000_0000
                n +%= 1 }
        }
        n
    }
    /// Returns `true` iff `ownerTok` names a bounded generic struct (`struct S<R: Proto>`, 100% cross-module via `syms[sb + 9]` bit 42).
    pub static fun isBoundedGenericStruct(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symCount: u32, ownerTok: u32) -> bool {
        let _uA: usize = ast.count +% extra.count
        ownerTok != 0xFFFF_FFFF && SemaProto.isBoundedGenericStructBySym(syms, symIdx: SemaMeta.lookup(syms, symbolCount: symCount, SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerTok)))
    }
    /// Returns `true` iff `fieldTok` on struct `ownerTok` has the struct's generic type parameter `<R: Proto>` (100% cross-module via `syms[sb + 9]`, `t1023`).
    pub static fun isGenericFieldOfStruct(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symCount: u32, ownerTok: u32, fieldTok: u32, outParamTok: inout Span<u32>) -> bool {
        let _uA: usize = ast.count +% extra.count
        if ownerTok == 0xFFFF_FFFF || fieldTok == 0xFFFF_FFFF { return false }
        let sIdx: u32 = SemaMeta.lookup(syms, symbolCount: symCount, SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerTok))
        if !SemaProto.hasGenericFieldBySym(syms, symIdx: sIdx) { return false }
        if (((syms[((sIdx as usize) *% 10) +% 9] >> 8) & 0xFFFF) as u32) != ((SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: fieldTok) & 0xFFFF) as u32) { return false }
        outParamTok[0] = 1
        true
    }
    private static fun isStructConformerDecl(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, d: u32) -> bool {
        if AstArena.nodeKind(ast, d) != AstKind.structDeclaration { return false }
        let dTok: u32 = AstArena.nodeToken(ast, d)
        (AstArena.nodeAux(ast, d) & 32) == 0 || ((dTok as usize) < tokens.count && tokenOffset(tokens[dTok as usize]) < src.count && src[tokenOffset(tokens[dTok as usize])] >= 65 && src[tokenOffset(tokens[dTok as usize])] <= 90)
    }
    /// Collects the owner tokens of all concrete `struct` declarations (and `extend Struct: Proto`) in `moduleRoot` conforming to `protoToken`.
    pub static fun collectConformers(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, protoToken: u32, out: inout Span<u32>) -> usize {
        if moduleRoot == 0 { return 0 }
        let pHash: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: protoToken)
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        var n: usize = 0
        for di in 0..dCnt {
            if dOff +% di >= extra.count || n >= out.count { break }
            let d: u32 = extra[dOff +% di]
            if !SemaProto.isStructConformerDecl(src, tokens, ast, d: d) { continue }
            let mOff = AstArena.nodeA(ast, d) as usize
            let mCnt = AstArena.nodeB(ast, d) as usize
            for j in 0..mCnt {
                if mOff +% j >= extra.count { break }
                let cm: u32 = extra[mOff +% j]
                if AstArena.nodeKind(ast, cm) == AstKind.conformanceDeclaration && AstArena.nodeAux(ast, cm) == 0 && SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, cm)) == pHash {
                    n = SemaProto.appendUniqueTypeTok(src, tokens, tok: AstArena.nodeToken(ast, d), &out, count: n)
                    break }
            }
        }
        n
    }
    /// Extracts `<Param: Bound>` (`conformanceDeclaration` with `aux == 1`) from `stateNode`, writing `[paramTok, boundTok]`.
    pub static fun findGenericBound(_ ast: Span<u32>, _ extra: Span<u32>, stateNode: u32, outPair: inout Span<u32>) -> bool {
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        let mCnt = AstArena.nodeB(ast, stateNode) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.conformanceDeclaration && AstArena.nodeAux(ast, m) == 1 { outPair[0] = AstArena.nodeToken(ast, m)
                outPair[1] = AstArena.nodeA(ast, m)
                return true }
        }
        false
    }
    /// Extracts `<Param: Bound>` immediately after `functionNode`'s name token (`fnName < Param : Bound`), writing `[paramTok, boundTok]`.
    pub static fun findFunGenericBound(_ tokens: Span<u64>, _ ast: Span<u32>, functionNode: u32, outPair: inout Span<u32>) -> bool {
        let fnTok = AstArena.nodeToken(ast, functionNode) as usize
        if fnTok +% 4 >= tokens.count || ((tokens[fnTok +% 1] >> 56) as u8) != 45 || ((tokens[fnTok +% 2] >> 56) as u8) != 25 || ((tokens[fnTok +% 3] >> 56) as u8) != 41 || ((tokens[fnTok +% 4] >> 56) as u8) != 25 { return false }
        outPair[0] = (fnTok +% 2) as u32
        outPair[1] = (fnTok +% 4) as u32
        true
    }
    private static fun appendUniqueTypeTok(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32, out: inout Span<u32>, count: usize) -> usize {
        if count >= out.count { return count }
        let th: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: tok)
        for i in 0..count { if SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: out[i]) == th { return count } }
        out[count] = tok
        count +% 1
    }
    private static fun isGenericCallAt(_ tokens: Span<u64>, at ti: usize) -> bool {
        ti +% 4 < tokens.count && ((tokens[ti] >> 56) as u8) == 25 && ((tokens[ti +% 1] >> 56) as u8) == 45 && ((tokens[ti +% 2] >> 56) as u8) == 25 && ((tokens[ti +% 3] >> 56) as u8) == 46 && ((tokens[ti +% 4] >> 56) as u8) == 35
    }
    private static fun collectCallSiteArgsForName(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, fnTok: u32, out: inout Span<u32>, countIn: usize) -> usize {
        let fnHash: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: fnTok)
        var n: usize = countIn
        for ti in 0..tokens.count {
            if ti == (fnTok as usize) || n >= out.count || !SemaProto.isGenericCallAt(tokens, at: ti) || SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ti as u32) != fnHash { continue }
            let argTok = (ti +% 2) as u32
            let aSym: u32 = SemaMeta.lookup(syms, symbolCount: symCount, SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: argTok))
            if aSym != 0xFFFF_FFFF && SemaMeta.symbolFlags(syms, aSym) == 0x20 { n = SemaProto.appendUniqueTypeTok(src, tokens, tok: argTok, &out, count: n) }
        }
        n
    }

    /// Collects all concrete struct type arguments for a `<H: Bound>` generic function from local conformers + `<Arg>(` call sites.
    pub static fun collectGenericFunArgs(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symCount: u32, moduleRoot: u32, functionNode: u32, boundToken: u32, out: inout Span<u32>) -> usize {
        var n: usize = SemaProto.collectConformers(src, tokens, ast, extra, moduleRoot: moduleRoot, protoToken: boundToken, &out)
        n = SemaProto.collectCallSiteArgsForName(src, tokens, syms, symCount: symCount, fnTok: AstArena.nodeToken(ast, functionNode), &out, countIn: n)
        if moduleRoot == 0 { return n }
        let bHash: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: boundToken)
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        var gp = Span<u32>(stack: 2)
        for di in 0..dCnt {
            if dOff +% di >= extra.count || n >= out.count { break }
            let d: u32 = extra[dOff +% di]
            if AstArena.nodeKind(ast, d) == AstKind.funDeclaration && SemaProto.findFunGenericBound(tokens, ast, functionNode: d, &gp) && SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: gp[1]) == bHash {
                n = SemaProto.collectCallSiteArgsForName(src, tokens, syms, symCount: symCount, fnTok: AstArena.nodeToken(ast, d), &out, countIn: n)
            }
        }
        n
    }
    private static fun structHasBoundedGenericMethod(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stateNode: u32, nameHash: u64) -> bool {
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        let mCnt = AstArena.nodeB(ast, stateNode) as usize
        var gp = Span<u32>(stack: 2)
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.funDeclaration && SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, m)) == nameHash && SemaProto.findFunGenericBound(tokens, ast, functionNode: m, &gp) { return true }
        }
        false
    }
    private static fun declHasBoundedGenericFun(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, d: u32, ownerToken: u32, oHash: u64, nHash: u64) -> bool {
        let dk: u32 = AstArena.nodeKind(ast, d)
        var gp = Span<u32>(stack: 2)
        if ownerToken == 0xFFFF_FFFF { return dk == AstKind.funDeclaration && SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, d)) == nHash && SemaProto.findFunGenericBound(tokens, ast, functionNode: d, &gp) }
        (dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration) && SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, d)) == oHash && SemaProto.structHasBoundedGenericMethod(src, tokens, ast, extra, stateNode: d, nameHash: nHash)
    }
    /// Returns `true` iff `(ownerToken, nameToken)` in `moduleRoot` declares a bounded `<H: Protocol>` generic function.
    pub static fun hasBoundedGenericFun(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, ownerToken: u32, nameToken: u32) -> bool {
        if moduleRoot == 0 || nameToken == 0xFFFF_FFFF { return false }
        let nHash: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: nameToken)
        let oHash: u64 = ownerToken != 0xFFFF_FFFF ? SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerToken) : 0
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for di in 0..dCnt {
            if dOff +% di >= extra.count { break }
            if SemaProto.declHasBoundedGenericFun(src, tokens, ast, extra, d: extra[dOff +% di], ownerToken: ownerToken, oHash: oHash, nHash: nHash) { return true }
        }
        false
    }
    /// Computes FNV-1a hash of `Owner__Arg.member` (matching `DriverCapiDecl.fnQualHash48` for `Owner__Arg__member`).
    pub static fun genericSpecQualHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerTok: u32, argTok: u32, nameTok: u32) -> u64 {
        let h1: u64 = TokHash.fnv64Mix(TokHash.fnv64ContinueTokenAt(TokHash.basis64, src, tokens, ownerTok), 0x2E)
        let h2: u64 = TokHash.fnv64Mix(TokHash.fnv64Mix(TokHash.fnv64ContinueTokenAt(h1, src, tokens, argTok), 95), 95)
        TokHash.fnv64ContinueTokenAt(h2, src, tokens, nameTok)
    }
    /// Returns `true` when `tok` names a builtin collection/string/optional struct that stays `%al_obj`.
    pub static fun isBuiltinFullObjStruct(_ src: Span<u8>, tok: u64) -> bool {
        AstArena.tokenMatches(src, tok, b"Array") || AstArena.tokenMatches(src, tok, b"Dictionary") || AstArena.tokenMatches(src, tok, b"String") || AstArena.tokenMatches(src, tok, b"Substring") || AstArena.tokenMatches(src, tok, b"Optional") || AstArena.tokenMatches(src, tok, b"Any")
    }
    /// Delegates field trait-flag update (`allPod`, `allSend`, `hasId`, `hasSecret`) to `SemaTraits` and records generic field name hash (`t1023`).
    pub static fun updateFieldTraitFlags(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, ftok: u32, fty: u32, ftn: u32, tFlags: inout Span<u32>) {
        SemaTraits.updateFieldTraitFlags(src, tokens, ast, syms, symCount: symCount, ftok: ftok, fty: fty, ftn: ftn, &tFlags)
        if (tFlags[3] & 4) != 0 && ftn != 0 && ((SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, ftn)) & 0xFFF) as u32) == ((tFlags[3] >> 4) & 0xFFF) {
            tFlags[3] = (tFlags[3] & 0x0000_FFFF) | 8 | (((SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ftok) & 0xFFFF) as u32) << 16)
        }
    }

    /// Returns the parameter index (`0..15`) of the first parameter whose type matches `paramTok`, or `0xFFFF_FFFF`.
    pub static fun findGenericParamIndex(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        pOffset: usize, pCount: usize, paramTok: u32
    ) -> u32 {
        let pHash: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: paramTok)
        for i in 0..pCount {
            if pOffset +% i >= extra.count { break }
            let tn: u32 = AstArena.nodeA(ast, extra[pOffset +% i])
            if tn != 0 && SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, tn)) == pHash {
                return i as u32
            }
        }
        0xFFFF_FFFF
    }

    private static fun setPackedParamUser(sbase: usize, idx: usize, syms: inout Span<u64>) {
        let wi: usize = sbase +% 3 +% (idx >> 3)
        let sh = ((idx & 7) *% 8) as u64
        if wi < syms.count { syms[wi] = (syms[wi] & ~((0xFF as u64) << sh)) | ((SemaTy.typeUser as u64) << sh) }
    }

    private static fun patchGenericParamTypes(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, pOffset: usize, pCount: usize, paramTok: u32, sbase: usize, syms: inout Span<u64>) {
        let pHash: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: paramTok)
        var firstGi: u32 = 0xFFFF_FFFF
        let lim: usize = pCount <= 16 ? pCount : 16
        for i in 0..lim {
            if pOffset +% i >= extra.count { break }
            let pn: u32 = extra[pOffset +% i]
            let tn: u32 = AstArena.nodeA(ast, pn)
            if tn == 0 || SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, tn)) != pHash { continue }
            if firstGi == 0xFFFF_FFFF { firstGi = i as u32 }
            if (AstArena.nodeAux(ast, pn) & 3) != 1 { SemaProto.setPackedParamUser(sbase: sbase, idx: i, &syms) }
        }
        if firstGi < 16 && sbase +% 9 < syms.count { syms[sbase +% 9] = syms[sbase +% 9] | ((1 as u64) << Wire.symOpaqueParamBit) | (((firstGi & 0x0F) as u64) << 48) }
    }

    /// Delegates synthesized-method bit stamping & transitive manual `==`/`hash` POD invalidation to `SemaTraits`,
    /// packs extra `some Proto` indices (`2..4`) into `syms[sbase + 7]` (`"MOPQ"`, `t1018`), and marks `<V: Proto>(_ v: V)` (`t1009`).
    pub static fun markSynthValueMethod(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ meta: Span<u32>, functionNode: u32, sbase: usize, stride: usize, symCount: u32, syms: inout Span<u64>) {
        SemaTraits.markSynthValueMethod(src, tokens, ast, extra, meta, functionNode: functionNode, sbase: sbase, stride: stride, symCount: symCount, &syms)
        var opqs = Span<u32>(stack: 4)
        let nOpq: usize = SemaProto.collectOpaqueParamIndices(ast, extra, pOffset: meta[6] as usize, pCount: meta[7] as usize, &opqs)
        if nOpq >= 2 && meta[9] <= 4 && sbase +% 7 < syms.count {
            var pk: u64 = (0x5051_4F4D as u64) << 32
            for k in 0..nOpq { pk = pk | (((opqs[k] & 0x0F) as u64) << ((k *% 4) as u64)) }
            syms[sbase +% 7] = pk
        }
        var gp = Span<u32>(stack: 2)
        if SemaProto.findFunGenericBound(tokens, ast, functionNode: functionNode, &gp) {
            SemaProto.patchGenericParamTypes(src, tokens, ast, extra, pOffset: meta[6] as usize, pCount: meta[7] as usize, paramTok: gp[0], sbase: sbase, &syms)
        }
    }

    private static fun updateConformanceTraitFlags(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, confNode: u32, tFlags: inout Span<u32>) {
        let cAux: u32 = AstArena.nodeAux(ast, confNode)
        if cAux == 1 { tFlags[3] = (tFlags[3] & 0xFFFF_000F) | 4 | (((SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, confNode)) & 0xFFF) as u32) << 4)
            return }
        let pTok = AstArena.nodeToken(ast, confNode) as usize
        if pTok < tokens.count && AstArena.tokenMatches(src, tokens[pTok], b"Sendable") { tFlags[3] |= (cAux == 2 ? 2 : ((cAux == 0 || cAux == 3) ? 1 : 0)) }
    }
    /// Scans all `conformanceDeclaration` & `funDeclaration` members of a struct for trait & generic-bound metadata.
    pub static fun scanStructConformances(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, mOffset: usize, mCount: usize, tFlags: inout Span<u32>) {
        for j in 0..mCount {
            if mOffset +% j >= extra.count { break }
            let m: u32 = extra[mOffset +% j]
            let mk: u32 = AstArena.nodeKind(ast, m)
            if mk == AstKind.conformanceDeclaration { SemaProto.updateConformanceTraitFlags(src, tokens, ast, confNode: m, &tFlags) }
            else if mk == AstKind.funDeclaration && SemaTraits.isManualEqOrHashFun(src, tokens, ast, extra, fnNode: m) { tFlags[0] = 0 }
        }
    }
    /// Delegates struct trait-flag packing to `SemaTraits` + packs generic-struct bits (`bits 14..31`, `t1023`).
    pub static fun packStructMetaBits(defFields: u32, fidx: u32, _ tFlags: Span<u32>) -> u32 { SemaTraits.packStructMetaBits(defFields: defFields, fidx: fidx, tFlags) | ((tFlags[3] & 4) != 0 ? 0x4000 : 0) | ((tFlags[3] & 8) != 0 ? 0x8000 : 0) | (tFlags[3] & 0xFFFF_0000) }
    /// Delegates word-9 trait-bit stamping to `SemaTraits` + stamps generic struct/field bits (`42`, `43`, `8..23`, `t1023`).
    pub static fun stampStructTraitBits(sAux: u32, wordOff: u32, metaBits: u32, w9: u64) -> u64 { SemaTraits.stampStructTraitBits(sAux: sAux, wordOff: wordOff, metaBits: metaBits, w9: w9) | ((metaBits & 0x4000) != 0 ? ((1 as u64) << 42) : 0) | ((metaBits & 0x8000) != 0 ? ((1 as u64) << 43) : 0) | ((((metaBits >> 16) & 0xFFFF) as u64) << 8) }
    private static fun isBuiltinMarkerProto(_ src: Span<u8>, tok: u64) -> bool {
        AstArena.tokenMatches(src, tok, b"Sendable") || AstArena.tokenMatches(src, tok, b"Equatable") || AstArena.tokenMatches(src, tok, b"Hashable") || AstArena.tokenMatches(src, tok, b"Comparable") || AstArena.tokenMatches(src, tok, b"Releasable")
    }
    private static fun skipGenericAngles(_ tokens: Span<u64>, start: usize) -> usize {
        var ti: usize = start
        if ti >= tokens.count || ((tokens[ti] >> 56) as u8) != 45 { return ti }
        var gd: u32 = 1
        ti +%= 1
        while ti < tokens.count && gd > 0 limit 128 {
            let tk = (tokens[ti] >> 56) as u8
            gd = tk == 45 ? (gd +% 1) : (tk == 46 ? (gd -% 1) : gd)
            ti +%= 1
        }
        ti
    }
    private static fun stampStructConformances(_ src: Span<u8>, _ tokens: Span<u64>, stateToken: u32, sb: usize, syms: inout Span<u64>) {
        if sb +% 4 >= syms.count { return }
        var ti: usize = SemaProto.skipGenericAngles(tokens, start: (stateToken as usize) +% 1)
        if ti >= tokens.count || ((tokens[ti] >> 56) as u8) != 41 { return }
        ti +%= 1
        var pk: u64 = syms[sb +% 4]
        var slots: usize = 0
        while slots < 4 && (((pk >> ((slots *% 16) as u64)) & 0xFFFF) != 0) limit 4 { slots +%= 1 }
        while ti < tokens.count && slots < 4 limit 128 {
            let tk = (tokens[ti] >> 56) as u8
            if tk == 33 || tk == 0 { break }
            if tk == 57 { ti +%= 2
                continue }
            if tk == 25 && !SemaProto.isBuiltinMarkerProto(src, tokens[ti]) { pk = pk | ((SemaProto.protoHash16(src, tokens, tok: ti as u32) as u64) << ((slots *% 16) as u64))
                slots +%= 1 }
            ti +%= 1
        }
        syms[sb +% 4] = pk
    }
    /// Resolves the return-type owner prefix hash for a function (handling opaque `-> some Protocol` bodies).
    pub static fun funReturnOwnerHash(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, retTypeNode: u32, bodyNode: u32, returnType: u32, ownerToken: u32) -> u64 {
        if returnType < 13 || returnType > 16 || retTypeNode == 0 { return 0 }
        if (AstArena.nodeAux(ast, retTypeNode) & 512) != 0 {
            let infTok: u32 = SemaProto.inferOpaqueReturnToken(ast, extra, bodyNode: bodyNode)
            if infTok != 0xFFFF_FFFF { return SemaMeta.ownerPrefixHash(src, tokens, ownerToken: infTok) }
        }
        let rt: u32 = AstArena.nodeToken(ast, retTypeNode)
        SemaMeta.ownerPrefixHash(src, tokens, ownerToken: ((rt as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[rt as usize], 0x666C6553, len: 4)) ? ownerToken : rt)
    }
    /// Infers the concrete struct token returned by an opaque `-> some Protocol` function body (`0xFFFF_FFFF` if unknown).
    pub static fun inferOpaqueReturnToken(_ ast: Span<u32>, _ extra: Span<u32>, bodyNode: u32) -> u32 {
        if bodyNode == 0 || AstArena.nodeKind(ast, bodyNode) != AstKind.block { return 0xFFFF_FFFF }
        let off = AstArena.nodeA(ast, bodyNode) as usize
        let cnt = AstArena.nodeB(ast, bodyNode) as usize
        if cnt == 0 || off +% cnt > extra.count { return 0xFFFF_FFFF }
        let lastS: u32 = extra[off +% cnt -% 1]
        let sk: u32 = AstArena.nodeKind(ast, lastS)
        let exprN: u32 = (sk == AstKind.expressionStatement || sk == AstKind.returnStatement) ? AstArena.nodeA(ast, lastS) : lastS
        (AstArena.nodeKind(ast, exprN) == AstKind.call && AstArena.nodeKind(ast, AstArena.nodeA(ast, exprN)) == AstKind.ident) ? AstArena.nodeToken(ast, AstArena.nodeA(ast, exprN)) : 0xFFFF_FFFF
    }
    /// Stores protocol conformance hashes in `syms[sb + 4]` (all structs incl. `String`) and `ownerPrefixHash` in `syms[sb + 8]`.
    pub static fun stampStructPrefixHash(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, stateNode: u32, stateToken: u32, sidx: u32, stride: usize, syms: inout Span<u64>) {
        if sidx == 0xFFFF_FFFF || (AstArena.nodeAux(ast, stateNode) & 32) != 0 { return }
        let sb: usize = (sidx as usize) *% stride
        if sb +% 8 >= syms.count || (stateToken as usize) >= tokens.count { return }
        SemaProto.stampStructConformances(src, tokens, stateToken: stateToken, sb: sb, &syms)
        if !SemaProto.isBuiltinFullObjStruct(src, tokens[stateToken as usize]) { syms[sb +% 8] = SemaMeta.ownerPrefixHash(src, tokens, ownerToken: stateToken) }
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
