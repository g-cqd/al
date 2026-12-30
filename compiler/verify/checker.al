/// `al` Stage-2 Semantic Checker & RUP-Certified Formal Verifier.
///
/// Powers zero-Swift `al check` and `al verify`:
/// - `SelfHostCheck.check_module`: verifies cross-file call arity/resolution, constant-time
///   `secret` IFC guards, and compile-time `StackBuf`/range bounds invariants.
/// - `SelfHostCheck.verify_module`: generates bit-blasted CNF obligations for parsed functions,
///   proves UNSAT via `MiniSat.solve_with_rup`, and independently certifies every proof via
///   `RupChecker.verify_proof` (removing the SAT solver from the Trusted Computing Base).
proven mod compiler.verify.checker

use compiler.verify.checker_walk

use compiler.abi.wire
use compiler.ast.arena
use compiler.ast.tok_hash
use compiler.checker.target_prop
use compiler.emit.llvm_obj
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.semir.check_ifc
use compiler.semir.emit_ct_audit
use compiler.semir.inst
use compiler.semir.lower_ast
use compiler.semir.lower_expr
use compiler.semir.pipeline
use compiler.semir.types
use compiler.semir.verify_octagon
use compiler.semir.verify_pass
use compiler.semir.verify_pentagon
use compiler.semir.verify_tnum
use compiler.verify.actor_proto_check
use compiler.verify.const_check
use compiler.verify.effect_caps
use compiler.verify.fp_cast_guard
use compiler.verify.gpu_faial_warp
use compiler.verify.invariant_verify
use compiler.verify.ownership_linear
use compiler.verify.ownership_stmts
use compiler.verify.protocol_axioms
use compiler.tcb.sat_core
use compiler.verify.sendable_check
use compiler.verify.session_ic3
use compiler.verify.simd_equiv
use compiler.verify.spec_verify
use compiler.verify.switch_exhaust

/// `al` semantic checker & RUP-certified verifier for zero-Swift `al3`.
pub struct SelfHostCheck {
    private static fun detectPolicy(_ src: Span<u8>, _ tokens: Span<u64>) -> u32 {
        if tokens.count == 0 { return 0 }
        let t0: u64 = tokens[0]
        if AstArena.tokenIsWord(src, t0, 0x6E65766F7270, len: 6) { return 2 }
        AstArena.tokenIsWord(src, t0, 0x64656C616573, len: 6) ? 3 : 0
    }

    /// Computes a deterministic 32-bit FNV-1a key from a token's identifier text so `locals` matches
    /// every identifier occurrence of the same parameter/variable name (not just identical token indices).
    private static fun hashIdentTok(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) -> u32 { TokHash.fnv32TokenAt(src, tokens, tokIdx, fallback: tokIdx) }

    private static fun bindParamsAndTaints(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        pOff: usize, pCnt: usize, locals: inout Span<u32>, localCnt: inout Span<u32>,
        words: inout Span<u64>, instCnt: inout Span<u32>, taintTbl: inout Span<u32>
    ) {
        for pi in 0..pCnt {
            if pOff +% pi < extra.count {
                let pNode: u32 = extra[pOff +% pi]
                let pQual: u8 = SemPipeline.extractTypeQual(ast, typeNode: AstArena.nodeA(ast, pNode))
                let pSsa: u32 = SemInstBuf.append(&words, &instCnt, op: SemOp.opParam, qualifiers: pQual, flags: 0, typeID: SemType.typeU64, arg0: pi as u32, arg1: 0)
                let pTok: u32 = AstArena.nodeToken(ast, pNode)
                let _b: bool = SemExprLower.bindLocal(&locals, &localCnt, key: pTok, ssaID: pSsa)
                SemPipeline.recordTaint(&taintTbl, h: SemPipeline.hashIdentTok(src, tokens, tokIdx: pTok), m: pQual & 3)
            }
        }
    }

    private static fun runSemIrChecksOnWords(words: inout Span<u64>, nInst: usize, retQual: u8, isProven: bool, rep: inout Span<u32>) -> usize {
        var stats = Span<u32>(stack: 8)
        let baseErrs: usize = SemPipeline.runOnWords(&words, nInst: nInst, retQual: retQual, nameHash: nInst as u64, &stats)
        if !isProven || nInst == 0 { return baseErrs }
        let octPromoted: u32 = SemOctagonPass.promoteLoopBounds(&words, nInst: nInst, maxN: 1_048_576)
        if octPromoted > 0 && rep.count >= 5 { rep[4] +%= octPromoted }
        var ifcDiag = Span<u32>(stack: 2)
        let ssaIfcErr: u32 = SemIfcCheck.checkFunctionSsa(words, instCount: nInst, retQual: retQual, requireSecretWipe: false, &ifcDiag)
        if ssaIfcErr != 0 {
            if rep.count >= 10 && rep[9] == 0 { rep[9] = ssaIfcErr }
            return baseErrs +% 1
        }
        baseErrs
    }

    /// Runs the formally proven `AL-MIR` CFG+SSA lowering + Octagon loop-bound promotion + SSA IFC (`W0209`) + 4-tier verification + CT/DMP audit.
    private static fun runSemIrAudit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, bodyNode: u32, rep: inout Span<u32>
    ) -> usize {
        if bodyNode == 0 { return 0 }
        let metaOff = AstArena.nodeA(ast, functionNode) as usize
        let pOff: usize = metaOff < extra.count ? (extra[metaOff] as usize) : 0
        let pCnt: usize = metaOff +% 1 < extra.count ? (extra[metaOff +% 1] as usize) : 0
        let retQual: u8 = SemPipeline.extractTypeQual(ast, typeNode: metaOff +% 2 < extra.count ? extra[metaOff +% 2] : 0)
        let isProven: bool = rep.count >= 6 && rep[5] >= 2

        var locals = Span<u32>(stack: 128)
        var localCnt = Span<u32>(stack: 1)
        var blocks = Span<u64>(stack: 32)
        var words = Span<u64>(stack: 512)
        var instCnt = Span<u32>(stack: 1)
        var origins = Span<u32>(stack: 256)
        var overflow = Span<u32>(stack: 1)
        var taintTbl = Span<u32>(stack: 65)
        localCnt[0] = 0
        instCnt[0] = 0
        overflow[0] = 0
        taintTbl[0] = 0

        SelfHostCheck.bindParamsAndTaints(
            src, tokens, ast, extra, pOff: pOff, pCnt: pCnt, &locals, &localCnt, &words, &instCnt, &taintTbl
        )
        let ifcFlowErrs: usize = SemPipeline.auditBlockIfc(src, tokens, ast, extra, &taintTbl, retQual: retQual, blk: bodyNode, depth: 0)
        if isProven {
            let _nb: u32 = SemAstLower.lowerBlockCfg(ast, extra, blockNode: bodyNode, &locals, &localCnt, &blocks, &words, &instCnt, &origins, &overflow)
        } else {
            let _last: u32 = SemAstLower.lowerBlock(ast, extra, blockNode: bodyNode, &locals, &localCnt, &blocks, blockID: 0, &words, &instCnt)
        }
        let nInst: usize = (instCnt[0] as usize) <= 256 ? (instCnt[0] as usize) : 256
        ifcFlowErrs +% SelfHostCheck.runSemIrChecksOnWords(&words, nInst: nInst, retQual: retQual, isProven: isProven, &rep)
    }

    private static fun seedParamOwners(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, lkeys: inout Span<u32>, lowners: inout Span<u32>, lcnt: inout Span<u32>
    ) {
        let mOff = AstArena.nodeA(ast, functionNode) as usize
        if mOff +% 1 >= extra.count { return }
        let pOff = extra[mOff] as usize
        let pCnt = extra[mOff +% 1] as usize
        for i in 0..pCnt {
            if pOff +% i < extra.count { let pn: u32 = extra[pOff +% i]
                SelfHostCheckWalk.recordLocalOwner(src, tokens, ast, nameTok: AstArena.nodeToken(ast, pn), typeNode: AstArena.nodeA(ast, pn), initNode: 0, &lkeys, &lowners, &lcnt) }
        }
    }

    private static fun hasUpperReturnType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32) -> bool {
        if AstArena.nodeKind(ast, functionNode) != AstKind.funDeclaration { return false }
        let mOff = AstArena.nodeA(ast, functionNode) as usize
        if mOff +% 2 >= extra.count || extra[mOff +% 2] == 0 { return false }
        let rt = AstArena.nodeToken(ast, extra[mOff +% 2]) as usize
        if rt >= tokens.count { return false }
        let off: usize = tokenOffset(tokens[rt])
        off < src.count && src[off] >= 65 && src[off] <= 90
    }

    private static fun checkFnOwnership(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, functionNode: u32, ownerToken: u32, _ rep: Span<u32>
    ) -> u32 {
        let locErr: u32 = SelfHostCheck.hasUpperReturnType(src, tokens, ast, extra, functionNode: functionNode)
            ? OwnershipLinear.checkLocalReturnEscape(src, tokens, ast, extra, syms, symbolCount: symbolCount, functionNode: functionNode) : 0
        let sendErr: u32 = (rep.count < 12 || (rep[11] & 0x0400) != 0)
            ? SendableCheck.checkFunction(src, tokens, ast, extra, syms, symbolCount: symbolCount, functionNode: functionNode) : 0
        OwnershipStmts.checkFunction(src, tokens, ast, extra, syms, symbolCount: symbolCount, functionNode: functionNode, ownerToken: ownerToken) +% locErr +% sendErr
    }

    private static fun checkOneFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, functionNode: u32, ownerToken: u32, rep: inout Span<u32>
    ) {
        if rep.count >= 1 { rep[0] +%= 1 }
        let ownErrs: u32 = SelfHostCheck.checkFnOwnership(src, tokens, ast, extra, syms, symbolCount: symbolCount, functionNode: functionNode, ownerToken: ownerToken, rep)
        if ownErrs > 0 && rep.count >= 3 { rep[2] +%= ownErrs }
        let isTestFn: bool = (AstArena.nodeKind(ast, functionNode) != AstKind.funDeclaration)
        if rep.count >= 7 {
            let fnAux: u32 = AstArena.nodeAux(ast, functionNode)
            rep[6] = isTestFn ? 0 : (((fnAux & Wire.funDivFlag) != 0 ? 1 : 0) | ((fnAux & 256) != 0 ? 2 : 0))
        }
        let body: u32 = AstArena.nodeB(ast, functionNode)
        if body != 0 {
            var lkeys = Span<u32>(stack: 64)
            var lowners = Span<u32>(stack: 64)
            var lcnt = Span<u32>(stack: 2)
            lcnt[0] = 0
            SelfHostCheck.seedParamOwners(src, tokens, ast, extra, functionNode: functionNode, &lkeys, &lowners, &lcnt)
            let savedMask: u32 = TargetProp.pushFunVariantRep(src, tokens, nameToken: AstArena.nodeToken(ast, functionNode), &rep)
            SelfHostCheckWalk.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, blk: body, depth: 0, &rep)
            if rep.count >= 11 { rep[10] = savedMask }
            let semErrs: usize = SelfHostCheck.runSemIrAudit(src, tokens, ast, extra, functionNode: functionNode, bodyNode: body, &rep)
            if semErrs > 0 && rep.count >= 3 {
                rep[2] +%= (semErrs as u32)
            }
        }
    }

    private static fun checkConstIfNeeded(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, ownerToken: u32, functionNode: u32, rep: inout Span<u32>
    ) {
        if !ConstCheck.isValidConstant(src, tokens, ast, extra, syms, symCount: symbolCount, moduleRoot: moduleRoot, ownerToken: ownerToken, functionNode: functionNode) && rep.count >= 3 {
            rep[2] +%= 1
        }
    }

    private static fun checkContainerOwnHeader(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, structNode: u32, rep: inout Span<u32>
    ) {
        let sk: u32 = AstArena.nodeKind(ast, structNode)
        var errs: u32 = sk == AstKind.structDeclaration
        ? OwnershipLinear.checkStructLinearFields(src, tokens, ast, extra, syms, symbolCount: symbolCount, structNode: structNode)
        : (sk == AstKind.enumDeclaration ? OwnershipLinear.checkEnumLocalPayloads(src, tokens, ast, extra, syms, symbolCount: symbolCount, enumNode: structNode) : 0)
        errs +%= ActorProtoCheck.checkStructOrEnumProtocols(src, tokens, ast, extra, syms, symbolCount: symbolCount, containerNode: structNode)
        if errs > 0 && rep.count >= 3 {
            rep[2] +%= errs
        }
    }

    private static fun isActorContainer(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32, structNode: u32) -> bool {
        if AstArena.nodeKind(ast, structNode) != AstKind.structDeclaration { return false }
        if (AstArena.nodeAux(ast, structNode) & Wire.structActorFlag) != 0 { return true }
        SemaTable.structHasW9BitByPrefix(syms, symCount: symbolCount, ownerPrefHash: SemaTable.ownerPrefixHash(src, tokens, ownerToken: AstArena.nodeToken(ast, structNode)), bit: Wire.symActorTypeBit)
    }

    private static fun checkStructMethods(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, structNode: u32, rep: inout Span<u32>,
        fnNodes: inout Span<u32>, fnCap: usize, fnIdx: usize
    ) -> usize {
        let mOffset = AstArena.nodeA(ast, structNode) as usize
        let mCount = AstArena.nodeB(ast, structNode) as usize
        let ownerTok: u32 = AstArena.nodeToken(ast, structNode)
        SelfHostCheck.checkContainerOwnHeader(src, tokens, ast, extra, syms, symbolCount: symbolCount, structNode: structNode, &rep)
        var idx: usize = fnIdx
        let isActor: bool = SelfHostCheck.isActorContainer(src, tokens, ast, syms, symbolCount: symbolCount, structNode: structNode)
        for j in 0..mCount {
            if mOffset +% j >= extra.count { break }
            let m: u32 = extra[mOffset +% j]
            let mk: u32 = AstArena.nodeKind(ast, m)
            if isActor && mk == AstKind.fieldDeclaration && rep.count >= 3 {
                rep[2] +%= ActorProtoCheck.checkActorField(src, tokens, ast, syms, symbolCount: symbolCount, fieldNode: m)
            } else if mk == AstKind.funDeclaration {
                if isActor && rep.count >= 3 {
                    rep[2] +%= ActorProtoCheck.checkActorMethod(src, tokens, ast, extra, syms, symbolCount: symbolCount, functionNode: m)
                }
                SelfHostCheck.checkConstIfNeeded(src, tokens, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, ownerToken: ownerTok, functionNode: m, &rep)
                SelfHostCheck.checkOneFunction(src, tokens, ast, extra, syms, symbolCount: symbolCount, functionNode: m, ownerToken: ownerTok, &rep)
                if idx < fnCap && fnCap +% idx < fnNodes.count {
                    fnNodes[idx] = m
                    fnNodes[fnCap +% idx] = ownerTok
                    idx +%= 1
                }
            }
        }
        idx
    }

    private static fun isContainerDecl(_ dk: u32) -> bool { dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration }

    private static fun classifyEIdent(_ src: Span<u8>, _ t: u64, len: usize) -> u32 {
        (len == 7 && AstArena.tokenIsWord(src, t, 0x73746365666665, len: 7)) ? 0x0010 : ((len == 5 && AstArena.tokenIsWord(src, t, 0x7669757165, len: 5)) ? 0x0100 : 0)
    }

    private static fun classifyIdentModFlag(_ src: Span<u8>, _ t: u64) -> u32 {
        let len: usize = tokenLength(t)
        let off: usize = tokenOffset(t)
        if off >= src.count { return 0 }
        switch src[off] {
            case 101 { SelfHostCheck.classifyEIdent(src, t, len: len) }
            case 108 { (len == 5 && AstArena.tokenIsWord(src, t, 0x616D6D656C, len: 5)) ? 0x0200 : 0 }
            case 105 { (len == 9 && AstArena.tokenMatches(src, t, b"invariant")) ? 0x0008 : 0 }
            case 97 { (len == 5 && AstArena.tokenIsWord(src, t, 0x636E797361, len: 5)) ? 0x0400 : 0 }
            case 84 { (len == 9 && AstArena.tokenMatches(src, t, b"TaskGroup")) ? 0x0400 : 0 }
            case 115 { (len == 7 && AstArena.tokenIsWord(src, t, 0x6E6F6973736573, len: 7)) ? 0x0800 : 0 }
            default { 0 }
        }
    }

    private static fun classifyAttrModFlag(_ src: Span<u8>, _ t: u64) -> u32 {
        let len: usize = tokenLength(t)
        if len == 7 {
            if AstArena.tokenMatches(src, t, b"@target") { return 0x0082 }
            if AstArena.tokenMatches(src, t, b"@budget") { return 0x0010 }
            return 0
        }
        (len == 4 && AstArena.tokenMatches(src, t, b"@gpu")) ? 0x0080 : 0
    }

    private static fun scanModuleTokens(_ src: Span<u8>, _ tokens: Span<u64>, outFlags: inout Span<u32>) -> u32 {
        var inv: u32 = 0
        var flags: u32 = 0
        for ti in 0..tokens.count {
            let t: u64 = tokens[ti]
            let tk: u8 = tokenKind(t)
            if tk == 0 { break }
            if tk == 25 { if (flags & 0x0718) != 0x0718 { flags |= SelfHostCheck.classifyIdentModFlag(src, t) } }
            else if tk == 9 { flags |= 0x0004 }
            else if tk == 32 { flags |= SelfHostCheck.classifyAttrModFlag(src, t) }
            else if tk == 86 { inv +%= 1 }
        }
        outFlags[0] = flags
        inv
    }

    private static fun checkModuleDecl(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, decl: u32, rep: inout Span<u32>,
        fnNodes: inout Span<u32>, fnCap: usize, fnIdx: usize
    ) -> usize {
        let dk: u32 = AstArena.nodeKind(ast, decl)
        if dk == AstKind.funDeclaration {
            SelfHostCheck.checkConstIfNeeded(src, tokens, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, ownerToken: 0xFFFF_FFFF, functionNode: decl, &rep)
            SelfHostCheck.checkOneFunction(src, tokens, ast, extra, syms, symbolCount: symbolCount, functionNode: decl, ownerToken: 0xFFFF_FFFF, &rep)
            if fnIdx < fnCap && fnCap +% fnIdx < fnNodes.count {
                fnNodes[fnIdx] = decl
                fnNodes[fnCap +% fnIdx] = 0xFFFF_FFFF
                return fnIdx +% 1
            }
            return fnIdx
        }
        if dk == AstKind.testDeclaration {
            let hasSend: bool = rep.count < 12 || (rep[11] & 0x0400) != 0
            let testErrs: u32 = OwnershipStmts.checkTest(src, tokens, ast, extra, syms, symbolCount: symbolCount, testNode: decl)
                +% (hasSend ? SendableCheck.checkTest(src, tokens, ast, extra, syms, symbolCount: symbolCount, testNode: decl) : 0)
            if testErrs > 0 && rep.count >= 3 { rep[2] = rep[2] +% testErrs }
            return fnIdx
        }
        SelfHostCheck.isContainerDecl(dk)
            ? SelfHostCheck.checkStructMethods(src, tokens, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, structNode: decl, &rep, &fnNodes, fnCap: fnCap, fnIdx: fnIdx)
            : fnIdx
    }

    private static fun mapEffSubKind(_ code: u32) -> u32 {
        if code == 2 { return 2 }
        (code == 5 || code == 6) ? 105 : 1
    }

    private static fun auditModuleEffectsOnly(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fnNodes: Span<u32>, fnCap: usize, fnIdx: usize, rep: inout Span<u32>
    ) -> u32 {
        var effDiag = Span<u32>(stack: 4)
        let effErrs: u32 = SemPipeline.auditModuleCallGraphEffectsDiag(src, tokens, ast, fnNodes[0..fnCap], fnNodes[fnCap..(fnCap *% 2)], fnCount: fnIdx, &effDiag)
        if effErrs != 0 && rep.count >= 10 && rep[9] == 0 && (effDiag[1] as usize) < fnIdx {
            rep[8] = AstArena.nodeToken(ast, fnNodes[effDiag[1] as usize])
            rep[9] = SelfHostCheck.mapEffSubKind(effDiag[0])
        }
        effErrs != 0 ? 1 : 0
    }

    private static fun auditModuleCapsOnly(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fnNodes: Span<u32>, fnCap: usize, fnIdx: usize, rep: inout Span<u32>
    ) -> u32 {
        var capDiag = Span<u32>(stack: 4)
        let capErrs: u32 = EffectCaps.auditModuleIoCapsAndBudgetsDiag(src, tokens, ast, fnNodes[0..fnCap], fnNodes[fnCap..(fnCap *% 2)], fnCount: fnIdx, &capDiag)
        if capErrs != 0 && rep.count >= 10 && rep[9] == 0 && (capDiag[1] as usize) < fnIdx {
            rep[8] = AstArena.nodeToken(ast, fnNodes[capDiag[1] as usize])
            rep[9] = capDiag[0]
        }
        capErrs
    }

    private static fun auditModuleEffectsAndCaps(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fnNodes: Span<u32>, fnCap: usize, fnIdx: usize, modFlags: u32, rep: inout Span<u32>
    ) {
        var anyEffAux: u32 = 0
        for i in 0..fnIdx { anyEffAux |= AstArena.nodeAux(ast, fnNodes[i]) }
        let effErrs: u32 = (anyEffAux & (256 | Wire.funNoRecursionFlag | 1024)) != 0
            ? SelfHostCheck.auditModuleEffectsOnly(src, tokens, ast, fnNodes, fnCap: fnCap, fnIdx: fnIdx, &rep)
            : 0
        let capErrs: u32 = ((anyEffAux & (256 | 1024)) != 0 || (modFlags & 0x0010) != 0)
            ? SelfHostCheck.auditModuleCapsOnly(src, tokens, ast, fnNodes, fnCap: fnCap, fnIdx: fnIdx, &rep)
            : 0
        rep[2] +%= effErrs +% capErrs
    }

    private static fun countModuleFunctions(_ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32) -> usize {
        var total: usize = 0
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let dd: u32 = extra[dOff +% i]
            let ddk: u32 = AstArena.nodeKind(ast, dd)
            if ddk == AstKind.funDeclaration { total +%= 1 }
            else if SelfHostCheck.isContainerDecl(ddk) { total +%= AstArena.nodeB(ast, dd) as usize }
        }
        total > 128 ? (total +% 16) : 128
    }

    private static fun runModuleDeclsAndAudits(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32,
        fnNodes: inout Span<u32>, fnCap: usize, modFlags: u32, rep: inout Span<u32>
    ) -> u32 {
        var fnIdx: usize = 0
        let dOff0 = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt0 = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt0 {
            if dOff0 +% i >= extra.count { break }
            fnIdx = SelfHostCheck.checkModuleDecl(src, tokens, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, decl: extra[dOff0 +% i], &rep, &fnNodes, fnCap: fnCap, fnIdx: fnIdx)
        }
        if fnIdx > 0 && rep.count >= 3 {
            SelfHostCheck.auditModuleEffectsAndCaps(src, tokens, ast, fnNodes, fnCap: fnCap, fnIdx: fnIdx, modFlags: modFlags, &rep)
        }
        let invErrs: u32 = (modFlags & 0x0008) != 0 ? InvariantVerifier.verifyModuleInvariants(src, tokens, ast, extra, moduleRoot: moduleRoot, &rep) : 0
        let swErrs: u32 = (modFlags & 0x0004) != 0 ? SwitchExhaust.checkModule(src, tokens, ast, extra, syms, symCount: symbolCount, moduleRoot: moduleRoot) : 0
        if (invErrs +% swErrs) != 0 && rep.count >= 3 {
            rep[2] +%= invErrs +% swErrs
        }
        rep.count >= 3 ? rep[2] : 0
    }

    /// Semantically checks all declarations in `mod_root`, updating `rep`:
    /// `rep[0]` = checked functions, `rep[1]` = checked calls, `rep[2]` = error count,
    /// `rep[3]` = verified RUP proofs, `rep[4]` = checked constant range/bounds obligations,
    /// `rep[5]` = active module policy (`0` = default, `2` = proven, `3` = sealed).
    pub static fun checkModule(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, rep: inout Span<u32>
    ) -> u32 {
        if rep.count >= 6 { rep[5] = SelfHostCheck.detectPolicy(src, tokens) }
        var scanOut = Span<u32>(stack: 1)
        let invToks: u32 = SelfHostCheck.scanModuleTokens(src, tokens, &scanOut)
        let modFlags: u32 = scanOut[0]
        if rep.count >= 12 { rep[11] = (rep[11] & 1) | (modFlags & (~(1 as u32))) }
        if rep.count >= 3 { rep[2] = rep[2] +% invToks }
        let fnCap: usize = SelfHostCheck.countModuleFunctions(ast, extra, moduleRoot: moduleRoot)
        if fnCap <= 128 {
            var stackFn = Span<u32>(stack: 256)
            return SelfHostCheck.runModuleDeclsAndAudits(src, tokens, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, &stackFn, fnCap: fnCap, modFlags: modFlags, &rep)
        }
        var fnNodes = Span<u32>.allocate(count: fnCap *% 2)
        defer { fnNodes.deallocate() }
        SelfHostCheck.runModuleDeclsAndAudits(src, tokens, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, &fnNodes, fnCap: fnCap, modFlags: modFlags, &rep)
    }

    private static fun runTcbSelfCheck(rep: inout Span<u32>) -> u32 {
        let tcbDone: bool = rep.count >= 12 && (rep[11] & 1) != 0
        if tcbDone || (TcbSatCore.proveXorInvolutionCertified() && SemPipeline.verifyLratSelfCheck()) {
            if !tcbDone && rep.count >= 12 { rep[11] |= 1 }
            return 0
        }
        if rep.count >= 3 { rep[2] +%= 1 }
        1
    }

    private static fun shouldRunSimdEquiv(modFlags: u32, _ rep: Span<u32>) -> bool {
        (modFlags & 0x0100) != 0 || ((modFlags & 0x0002) != 0 && rep.count >= 6 && rep[5] >= 2)
    }

    private static fun runVerifyPasses(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, modFlags: u32, r10: u32, rep: inout Span<u32>
    ) -> u32 {
        let specErrs: u32 = SpecVerifier.verifyModuleSpecs(src, tokens, ast, extra, moduleRoot: moduleRoot, &rep)
        let axErrs: u32 = ProtocolAxiomVerifier.verifyModuleAxioms(src, tokens, ast, extra, moduleRoot: moduleRoot, &rep)
        let eqErrs: u32 = SelfHostCheck.shouldRunSimdEquiv(modFlags: modFlags, rep) ? SimdEquiv.verifyModuleEquiv(src, tokens, ast, extra, moduleRoot: moduleRoot, deepMode: (r10 & SimdEquiv.deepFlagBit) != 0, &rep) : 0
        let isMetal: bool = (r10 & GpuFaialWarp.metalAirFlagBit) != 0 || ((r10 & TargetProp.maskFlag) != 0 && (r10 & 64) != 0)
        let gpuErrs: u32 = (isMetal || (modFlags & 0x0080) != 0) ? GpuFaialWarp.verifyModuleGpu(src, tokens, ast, extra, moduleRoot: moduleRoot, forceMetalAir: isMetal, &rep) : 0
        let sessErrs: u32 = (modFlags & 0x0800) != 0 ? SessionSafetyChecker.verifyModuleSessions(src, tokens, &rep) : 0
        var fpOff = Span<usize>(stack: 1)
        let fpErrs: u32 = FpCastGuard.checkModuleFpCasts(src, tokens, &fpOff)
        specErrs +% axErrs +% eqErrs +% gpuErrs +% sessErrs +% fpErrs
    }

    /// Runs semantic checking plus real `spec { requires / ensures }` formal verification + RUP/LRAT certification on `mod_root`.
    /// Rejects violated postconditions (e.g. `liar.al`!) with non-zero error count.
    pub static fun verifyModule2(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, rep: inout Span<u32>
    ) -> u32 {
        let errs: u32 = SelfHostCheck.checkModule(src, tokens, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, &rep)
        if errs != 0 { return errs }
        let modFlags: u32 = rep.count >= 12 ? rep[11] : 0xFFFF_FFFF
        let r10: u32 = rep.count >= 11 ? rep[10] : 0
        let totalVerifyErrs: u32 = SelfHostCheck.runVerifyPasses(src, tokens, ast, extra, moduleRoot: moduleRoot, modFlags: modFlags, r10: r10, &rep)
        if totalVerifyErrs != 0 {
            if rep.count >= 3 { rep[2] +%= totalVerifyErrs }
            return totalVerifyErrs
        }
        SelfHostCheck.runTcbSelfCheck(&rep)
    }
}

test "SelfHostCheck verifies an empty module with TCB self-check ok and 0 user RUP proofs" {
    let src: Span<u8> = "mod m"
    var toks = Span<u64>(stack: 4)
    var ast = Span<u32>(stack: 16)
    var extra = Span<u32>(stack: 4)
    var syms = Span<u64>(stack: 8)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    let root: u32 = AstArena.alloc(&ast, &st, kind: AstKind.moduleNode, aux: 0, tok: 0, a: 0, b: 0)
    var rep = Span<u32>(stack: 12)
    expect(SelfHostCheck.verifyModule2(src, toks, ast, extra, syms, symbolCount: 0, moduleRoot: root, &rep) == 0)
    expect(rep[2] == 0 && rep[3] == 0 && (rep[11] & 1) != 0)
}
