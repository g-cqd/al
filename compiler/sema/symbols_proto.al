/// Protocol default method monomorphization helper for `SemaIndex`.
///
/// Finds default `funDeclaration` bodies inside `protocol P { ... }` and `extend P { ... }`
/// in `moduleRoot` and registers monomorphized symbol entries onto each conforming concrete
/// type `struct S: P` or `extend T: P` (skipping methods already overridden on `S`/`T`).
mod compiler.sema.symbols_proto

use compiler.ast.arena
use compiler.sema.symbols_meta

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
            if pOff +% k >= extra.count || n >= out.count { break }
            let fnN: u32 = extra[pOff +% k]
            if AstArena.nodeKind(ast, fnN) != AstKind.funDeclaration() { continue }
            let mHash: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, fnN))
            if SemaProto.hasLocalMethod(src, tokens, ast, extra, stateNode: stateNode, nameHash: mHash) { continue }
            var dup = false
            for prev in 0..n {
                if SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, out[prev])) == mHash {
                    dup = true
                    break
                }
            }
            if !dup {
                out[n] = fnN
                n = n +% 1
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
        if moduleRoot == 0 { return 0 }
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        let mCnt = AstArena.nodeB(ast, stateNode) as usize
        var n: usize = 0
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let cm: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, cm) != AstKind.conformanceDeclaration() { continue }
            let pHash: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, cm))
            for di in 0..dCnt {
                if dOff +% di >= extra.count { break }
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
                if no +% i < src.count { h = (h ^ (src[no +% i] as u64)) *% 1_099_511_628_211 }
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
            if pOffset +% i >= extra.count { break }
            let tn: u32 = AstArena.nodeA(ast, extra[pOffset +% i])
            if tn != 0 && (AstArena.nodeAux(ast, tn) & 512) != 0 { return i as u32 }
        }
        0xFFFF_FFFF
    }

    /// Collects the owner tokens of all concrete `struct` declarations in `moduleRoot` conforming to `protoToken`.
    pub static fun collectConformers(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, protoToken: u32, out: inout Span<u32>
    ) -> usize {
        if moduleRoot == 0 { return 0 }
        let pHash: u64 = SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: protoToken)
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        var n: usize = 0
        for di in 0..dCnt {
            if dOff +% di >= extra.count || n >= out.count { break }
            let d: u32 = extra[dOff +% di]
            if AstArena.nodeKind(ast, d) != AstKind.structDeclaration() || (AstArena.nodeAux(ast, d) & 32) != 0 { continue }
            let mOff = AstArena.nodeA(ast, d) as usize
            let mCnt = AstArena.nodeB(ast, d) as usize
            for j in 0..mCnt {
                if mOff +% j >= extra.count { break }
                let cm: u32 = extra[mOff +% j]
                if AstArena.nodeKind(ast, cm) == AstKind.conformanceDeclaration()
                    && SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, cm)) == pHash
                {
                    out[n] = AstArena.nodeToken(ast, d)
                    n = n +% 1
                    break
                }
            }
        }
        n
    }
}
