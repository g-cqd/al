/// `al` Unified `SemIR v2` Driver Pipeline (`proven`).
///
/// Orchestrates EVERY formally proven `compiler/semir/` pass in one `al` entrypoint:
///   1. `SemAstLower` + `SemAstAudit` (block-parameter SSA lowering + CSR call-graph builder)
///   2. `SemIrVerifier` (O(N + B + E) structural, dominance, block-param typing & provenance check)
///   3. `SemIfcCheck` (4-bit safety qualifier lattice) + `SemOwnCheck` (linear/local/async ownership)
///   4. `SemEffectCheck` (Kahn-SCC transitive `no_alloc`/`no_recursion`/`unsafe`/`io<Cap>`/`constant_time`)
///   5. `SemVerifyPass` (sound `storeUnknown`-initialized Tier-0 `AbstractBV` + Tier-1 `Pentagon` + DMP flags)
///   6. `SemCtDmpAudit` (Apple Silicon M1/M2 DMP `< (1 << 52)` + Blade CT secret load/store audit)
///   7. `SemLratChecker` (O(|P|) linear-time LRAT UNSAT proof verification)
///   8. `SemHash` (128-bit declaration signature + body digest) + `SemC11Emit`
///
/// Performance-critical stack-first arena strategy:
/// - `nInst <= 128`: zero heap allocations (stack-resident scratch buffers, identical/faster than v1).
/// - `129..65_535`: dynamic heap-promoted flat SoA arenas with deterministic `defer { deallocate() }` (`0` leaks).
proven mod compiler.semir.pipeline

use compiler.abi.wire
use compiler.ast.arena
use compiler.lexer.token
use compiler.semir.aegraph_opt
use compiler.semir.audit_ast
use compiler.semir.check_effects
use compiler.semir.check_ifc
use compiler.semir.check_ownership
use compiler.semir.emit_c11
use compiler.semir.emit_ct_audit
use compiler.semir.hash
use compiler.semir.inst
use compiler.semir.types
use compiler.semir.verify_ir
use compiler.semir.verify_lrat
use compiler.semir.verify_pass
use compiler.semir.verify_pentagon
use compiler.semir.verify_tnum

/// `al` unified `SemIR v2` checking, verification, incremental hashing, capability audit, and emission pipeline.
pub struct SemPipeline {
    /// Maximum SemIR instructions per function (`65,535`).
    pub static fun maxInsts() -> usize spec { effects no_alloc, no_recursion; ensures result == 65_535 } { 65_535 }
    /// Maximum SemIR basic blocks per function (`4,096`).
    pub static fun maxBlocks() -> usize spec { effects no_alloc, no_recursion; ensures result == 4_096 } { 4_096 }
    /// Maximum functions per module in `auditModuleCallGraphEffects` / `auditModuleEffects` (`16,384`, 4× raised).
    pub static fun maxModuleFns() -> usize spec { effects no_alloc, no_recursion; ensures result == 16_384 } { 16_384 }

    /// Verifies a built-in UNSAT tautology through `SemLratChecker` (O(|P|) linear-time LRAT TCB self-check).
    pub static fun verifyLratSelfCheck() -> bool {
        var cnf = Span<u32>(stack: 16)
        var offsets = Span<u32>(stack: 8)
        for i in 0..8 {
            offsets[i] = 0xFFFF_FFFF
        }
        cnf[0] = 2
        cnf[1] = 0
        offsets[1] = 0
        cnf[2] = 3
        cnf[3] = 0
        offsets[2] = 2
        var proof = Span<u32>(stack: 8)
        proof[0] = 3
        proof[1] = 0
        proof[2] = 1
        proof[3] = 2
        proof[4] = 0
        SemLratChecker.verifyLratProof(&cnf, origCnfLength: 4, &offsets, proof, proofLength: 5, numVariables: 2)
    }

    pub static fun extractTypeQual(_ ast: Span<u32>, typeNode: u32) -> u8 {
        SemAstAudit.extractTypeQual(ast, typeNode: typeNode)
    }
    pub static fun hashIdentTok(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) -> u32 {
        SemAstAudit.hashIdentTok(src, tokens, tokIdx: tokIdx)
    }
    pub static fun recordTaint(tbl: inout Span<u32>, h: u32, m: u8) {
        SemAstAudit.recordTaint(&tbl, h: h, m: m)
    }

    pub static fun auditBlockIfc(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        tbl: inout Span<u32>, retQual: u8, blk: u32, depth: u32
    ) -> usize {
        SemAstAudit.auditBlockIfc(src, tokens, ast, extra, &tbl, retQual: retQual, blk: blk, depth: depth)
    }

    /// Core scratch-parameterized pipeline runner (`no_alloc`, `no_recursion`, supports `1..65_535` insts).
    private static fun runOnWordsWithScratch(
        words: inout Span<u64>, nInst: usize, retQual: u8, nameHash: u64,
        ownState: inout Span<u8>, absBuf: inout Span<u64>, secBits: inout Span<u64>,
        c11Out: inout Span<u8>, statsOut: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && nInst >= 1 && nInst <= 65_535 && nInst <= (words.count >> 1)
        requires retQual <= 15 && nInst <= ownState.count && (nInst * 4) <= absBuf.count
        requires ((nInst + 63) >> 6) <= secBits.count && c11Out.count <= 2_000_000
    } {
        var ifcDiag = Span<u32>(stack: 4)
        let ifcErr: u32 = SemIfcCheck.checkFunction(words, instCount: nInst, retQual: retQual, &ifcDiag)

        var ownDiag = Span<u32>(stack: 4)
        let ownErr: u32 = SemOwnCheck.checkFunction(words, instCount: nInst, &ownState, &ownDiag)

        var penLt = Span<u64>(stack: 64)
        var penLe = Span<u64>(stack: 64)
        for s in 0..nInst {
            SemTnum.storeUnknown(&absBuf, at: s)
        }
        SemPentagon.clear(&penLt, &penLe)
        let promoted: u32 = SemVerifyPass.runPassWithSecBits(
            &words, instCount: nInst, isConstantTimeFn: false, &secBits, &absBuf, penLt, penLe
        )
        let aeRewrites: usize = AegraphOpt.optimizeFlat(&words, nInst: nInst, isConstantTimeFn: false)

        var dCodes = Span<u32>(stack: 64)
        var dInsts = Span<u32>(stack: 64)
        let ctErrs: usize = SemCtDmpAudit.auditFunction(words, instCount: nInst, &dCodes, &dInsts)

        var paramTys = Span<u32>(stack: 1)
        var sigDig = Span<u64>(stack: 2)
        var bodyDig = Span<u64>(stack: 2)
        SemHash.hashSignature(nameHash: nameHash, returnType: SemType.typeU64, paramTys, paramCount: 0, effectMask: 0, &sigDig)
        SemHash.hashBody(sigDig, words, startInst: 0, instCount: nInst, &bodyDig)

        var c11Cur = Span<u32>(stack: 1)
        c11Cur[0] = 0
        let c11Checks: usize = SemC11Emit.emitFunction(words, instCount: nInst, &c11Out, &c11Cur)

        let totalErrs: usize = (ifcErr != 0 ? 1 : 0) +% (ownErr != 0 ? 1 : 0) +% ctErrs
        if statsOut.count >= 5 {
            statsOut[0] +%= (totalErrs as u32)
            statsOut[1] +%= promoted
            statsOut[2] +%= (c11Checks as u32)
            statsOut[3] +%= c11Cur[0]
            statsOut[4] = statsOut[4] ^ ((bodyDig[0] & 0xFFFF_FFFF) as u32)
            if statsOut.count >= 6 {
                statsOut[5] +%= (aeRewrites as u32)
            }
        }
        totalErrs
    }

    /// Runs `SemIfcCheck`, `SemOwnCheck`, `SemVerifyPass` (sound `storeUnknown` init), `SemCtDmpAudit`,
    /// 128-bit `SemHash` digest, and proof-guided `SemC11Emit` on lowered `SemIR v2` `words` (`1..65_535` insts).
    /// Zero heap allocations on small functions (`<= 32` tiny stack slab, `<= 128` medium stack slab);
    /// clean `defer`-freed dynamic arenas for `129..65_535` insts.
    pub static fun runOnWords(
        words: inout Span<u64>,
        nInst: usize,
        retQual: u8,
        nameHash: u64,
        statsOut: inout Span<u32>
    ) -> usize {
        if nInst == 0 || nInst > 65_535 || nInst > (words.count >> 1) || words.count > 2_000_000 || retQual > 15 {
            return 0
        }
        if nInst <= 32 {
            var ownState = Span<u8>(stack: 32)
            var absBuf = Span<u64>(stack: 128)
            var secBits = Span<u64>(stack: 1)
            var c11Out = Span<u8>(stack: 512)
            return SemPipeline.runOnWordsWithScratch(
                &words, nInst: nInst, retQual: retQual, nameHash: nameHash,
                &ownState, &absBuf, &secBits, &c11Out, &statsOut
            )
        }
        if nInst <= 128 {
            var ownState = Span<u8>(stack: 128)
            var absBuf = Span<u64>(stack: 512)
            var secBits = Span<u64>(stack: 2)
            var c11Out = Span<u8>(stack: 1024)
            return SemPipeline.runOnWordsWithScratch(
                &words, nInst: nInst, retQual: retQual, nameHash: nameHash,
                &ownState, &absBuf, &secBits, &c11Out, &statsOut
            )
        }
        let bitWords: usize = (nInst + 63) >> 6
        let rawC11Cap: usize = nInst * 32
        let c11Cap: usize = rawC11Cap <= 2_000_000 ? rawC11Cap : 2_000_000
        var ownState = Span<u8>.allocate(count: nInst)
        defer { ownState.deallocate() }
        var absBuf = Span<u64>.allocate(count: nInst * 4)
        defer { absBuf.deallocate() }
        var secBits = Span<u64>.allocate(count: bitWords)
        defer { secBits.deallocate() }
        var c11Out = Span<u8>.allocate(count: c11Cap)
        defer { c11Out.deallocate() }
        SemPipeline.runOnWordsWithScratch(
            &words, nInst: nInst, retQual: retQual, nameHash: nameHash,
            &ownState, &absBuf, &secBits, &c11Out, &statsOut
        )
    }

    private static fun verifyIrDynamic(
        _ words: Span<u64>, nInst: usize, _ blocks: Span<u64>, blockCount: usize,
        _ edgeArgs: Span<u32>, irDiagOut: inout Span<u32>
    ) -> u32 {
        var emptyProvBuf = Span<u32>(stack: 1)
        let emptyProv: Span<u32> = emptyProvBuf[0..0]
        if nInst <= 1024 && blockCount <= 128 {
            return SemIrVerifier.verifyFunction(
                words, nInst: nInst, blocks, blockCount: blockCount, edgeArgs, emptyProv, &irDiagOut
            )
        }
        var instBlock = Span<u32>.allocate(count: nInst)
        defer { instBlock.deallocate() }
        var paramCounts = Span<u32>.allocate(count: blockCount)
        defer { paramCounts.deallocate() }
        var idom = Span<u32>.allocate(count: blockCount)
        defer { idom.deallocate() }
        SemIrVerifier.verifyWithScratch(
            words, nInst: nInst, blocks, blockCount: blockCount, edgeArgs, emptyProv,
            &instBlock, &paramCounts, &idom, &irDiagOut
        )
    }

    private static fun isValidV2Bounds(
        wordsCount: usize, nInst: usize, blocksCount: usize, blockCount: usize, diagCount: usize
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        nInst > 0 && nInst <= 65_535 && wordsCount <= 2_000_000 && nInst <= (wordsCount >> 1)
            && blockCount > 0 && blockCount <= 4_096 && blockCount <= blocksCount && diagCount >= 2
    }

    /// Runs O(N + B + E) `SemIrVerifier` (with stack-first / dynamic-arena promotion) followed by `runOnWords`.
    /// Returns total error count (`irErr != 0` adds `1` and short-circuits before optimization/emission).
    pub static fun runOnWordsV2(
        words: inout Span<u64>, nInst: usize,
        _ blocks: Span<u64>, blockCount: usize, _ edgeArgs: Span<u32>,
        retQual: u8, nameHash: u64, statsOut: inout Span<u32>, irDiagOut: inout Span<u32>
    ) -> usize {
        if !SemPipeline.isValidV2Bounds(
            wordsCount: words.count, nInst: nInst, blocksCount: blocks.count, blockCount: blockCount, diagCount: irDiagOut.count
        ) {
            return 1
        }
        let irErr: u32 = SemPipeline.verifyIrDynamic(
            words, nInst: nInst, blocks, blockCount: blockCount, edgeArgs, &irDiagOut
        )
        if irErr != 0 {
            if statsOut.count >= 1 { statsOut[0] +%= 1 }
            return 1
        }
        SemPipeline.runOnWords(&words, nInst: nInst, retQual: retQual, nameHash: nameHash, &statsOut)
    }

    /// Runs `SemIrVerifier` -> domtree-scoped `AegraphOpt` -> post-opt `SemIrVerifier` -> `runOnWords`.
    /// Records `AegraphOpt` rewrites into `statsOut[5]` when `statsOut.count >= 6` and preserves CT isolation.
    pub static fun runOnWordsV2Optimized(
        words: inout Span<u64>, nInst: usize,
        _ blocks: Span<u64>, blockCount: usize, edgeArgs: inout Span<u32>,
        retQual: u8, nameHash: u64, isConstantTimeFn: bool, statsOut: inout Span<u32>, irDiagOut: inout Span<u32>
    ) -> usize {
        if !SemPipeline.isValidV2Bounds(
            wordsCount: words.count, nInst: nInst, blocksCount: blocks.count, blockCount: blockCount, diagCount: irDiagOut.count
        ) {
            return 1
        }
        let preErr: u32 = SemPipeline.verifyIrDynamic(words, nInst: nInst, blocks, blockCount: blockCount, edgeArgs, &irDiagOut)
        if preErr != 0 {
            if statsOut.count >= 1 { statsOut[0] +%= 1 }
            return 1
        }
        let rw: usize = AegraphOpt.optimizeFunction(&words, nInst: nInst, blocks, blockCount: blockCount, &edgeArgs, isConstantTimeFn: isConstantTimeFn)
        if statsOut.count >= 6 { statsOut[5] +%= (rw as u32) }
        let postErr: u32 = SemPipeline.verifyIrDynamic(words, nInst: nInst, blocks, blockCount: blockCount, edgeArgs, &irDiagOut)
        if postErr != 0 {
            if statsOut.count >= 1 { statsOut[0] +%= 1 }
            return 1
        }
        SemPipeline.runOnWords(&words, nInst: nInst, retQual: retQual, nameHash: nameHash, &statsOut)
    }

    private static fun seedModuleCallGraphEffects(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize,
        fnHashes: inout Span<u32>, fnOwners: inout Span<u32>, declEff: inout Span<u64>, dirEff: inout Span<u64>, ctFlags: inout Span<u8>
    ) {
        for i in 0..fnCount {
            let fnNode: u32 = fnNodes[i]
            let fAux: u32 = AstArena.nodeAux(ast, fnNode)
            fnHashes[i] = SemAstAudit.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, fnNode))
            let ot: u32 = i < fnOwnerToks.count ? fnOwnerToks[i] : 0xFFFF_FFFF
            fnOwners[i] = ot != 0xFFFF_FFFF ? SemAstAudit.hashIdentTok(src, tokens, tokIdx: ot) : 0
            declEff[i] = ((fAux & 256) != 0 ? SemEffectCheck.effNoAlloc() : 0) | ((fAux & Wire.funNoRecursionFlag) != 0 ? SemEffectCheck.effNoRecursion() : 0)
            ctFlags[i] = (fAux & 1024) != 0 ? 1 : 0
            dirEff[i] = SemAstAudit.bodyDirectEffectMask(src, tokens, ast, bodyNode: AstArena.nodeB(ast, fnNode))
                | ((fAux & 4) != 0 ? SemEffectCheck.effCtForbidden() : 0)
        }
    }

    private static fun checkCtScopeForbidden(fnCount: usize, _ ctFlags: Span<u8>, _ actual: Span<u64>, diagOut: inout Span<u32>) -> u32 {
        let ctBadMask: u64 = SemEffectCheck.effCtForbidden() | SemEffectCheck.effNonDet()
        for i in 0..fnCount {
            if ctFlags[i] != 0 && (actual[i] & ctBadMask) != 0 {
                if diagOut.count >= 2 { diagOut[0] = SemEffectCheck.diagCtForbiddenInScope
                    diagOut[1] = i as u32 }
                return SemEffectCheck.diagCtForbiddenInScope
            }
        }
        0
    }

    /// Builds a CSR call graph across `fnNodes[0..fnCount]` (up to `16,384` functions, 4× raised!) and runs unified O(V + E)
    /// Tarjan SCC `SemEffectCheck.checkModuleEffectsUnified` (`no_alloc`, `no_recursion`, dual-lattice `constant_time`).
    pub static fun auditModuleCallGraphEffectsDiag(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, diagOut: inout Span<u32>
    ) -> u32 {
        if fnCount == 0 || fnCount > 16_384 || fnCount > fnNodes.count { return 0 }
        var fnHashes = Span<u32>.allocate(count: fnCount)
        var fnOwners = Span<u32>.allocate(count: fnCount)
        var declEff = Span<u64>.allocate(count: fnCount)
        var dirEff = Span<u64>.allocate(count: fnCount)
        var rowPtr = Span<u32>.allocate(count: fnCount +% 1)
        var colIdx = Span<u32>.allocate(count: fnCount *% 16 +% 256)
        var actual = Span<u64>.allocate(count: fnCount)
        var sccIds = Span<u32>.allocate(count: fnCount)
        var ctFlags = Span<u8>.allocate(count: fnCount)
        defer { fnHashes.deallocate()
            fnOwners.deallocate()
            declEff.deallocate()
            dirEff.deallocate()
            rowPtr.deallocate()
            colIdx.deallocate()
            actual.deallocate()
            sccIds.deallocate()
            ctFlags.deallocate() }
        SemPipeline.seedModuleCallGraphEffects(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, &fnHashes, &fnOwners, &declEff, &dirEff, &ctFlags)
        var cur: usize = 0
        rowPtr[0] = 0
        for i in 0..fnCount {
            cur = SemAstAudit.scanBodyCalls(src, tokens, ast, bodyNode: AstArena.nodeB(ast, fnNodes[i]), fnHashes, fnOwners, fnCount: fnCount, callerIdx: i, &colIdx, edgeCursor: cur)
            rowPtr[i +% 1] = cur as u32
        }
        let covErr: u32 = SemEffectCheck.checkModuleEffectsUnified(fnCount: fnCount, rowPtr, colIdx, declEff, dirEff, &actual, &sccIds, &diagOut)
        covErr != 0 ? covErr : SemPipeline.checkCtScopeForbidden(fnCount: fnCount, ctFlags, actual, &diagOut)
    }

    pub static fun auditModuleCallGraphEffects(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize
    ) -> u32 {
        var diag = Span<u32>(stack: 4)
        SemPipeline.auditModuleCallGraphEffectsDiag(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, &diag)
    }

    pub static fun auditModuleEffects(
        fnCount: usize, _ rowPtr: Span<u32>, _ colIdx: Span<u32>, _ declared: Span<u64>, _ direct: Span<u64>
    ) -> u32 {
        if fnCount == 0 || fnCount > 16_384 { return 0 }
        var actual = Span<u64>.allocate(count: fnCount)
        var sccIds = Span<u32>.allocate(count: fnCount)
        var diag = Span<u32>(stack: 4)
        defer {
            actual.deallocate()
            sccIds.deallocate()
        }
        SemEffectCheck.checkModuleEffectsUnified(
            fnCount: fnCount, rowPtr, colIdx, declared, direct, &actual, &sccIds, &diag
        )
    }

    static fun isRawBufferToken(_ src: Span<u8>, _ t: u64) -> bool {
        AstArena.tokenIsLongWord(src, t, 0x6152656661736E55, 0x72656666754277, len: 15)
    }

    pub static fun auditSourceCapabilities(_ src: Span<u8>, _ tokens: Span<u64>, outCounts: inout Span<u32>) {
        let n: usize = tokens.count
        for i in 0..n {
            let t: u64 = tokens[i]
            let k: u8 = tokenKind(t)
            if k == 0 {
                break
            }
            if AstArena.tokenIsWord(src, t, 0x65766974616E, len: 6) && outCounts.count >= 1 {
                outCounts[0] +%= 1
            } else if SemPipeline.isRawBufferToken(src, t) && outCounts.count >= 2 {
                outCounts[1] +%= 1
            } else if (AstArena.tokenIsWord(src, t, 0x66754270616548, len: 7) || AstArena.tokenIsWord(src, t, 0x657461636F6C6C61, len: 8)) && outCounts.count >= 3 {
                outCounts[2] +%= 1
            } else if k == 3 && outCounts.count >= 4 {
                outCounts[3] +%= 1
            }
        }
    }
}

test "SemPipeline runs IFC, ownership, effects, 4-tier verify, LRAT, hash & C11 emit" {
    var words = Span<u64>(stack: 32)
    var cnt = Span<u32>(stack: 1)
    cnt[0] = 0
    let c0: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 10, arg1: 0)
    let c1: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 20, arg1: 0)
    let sum: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opAddChecked, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: c0, arg1: c1)
    let _ret: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: sum, arg1: 0)
    var stats = Span<u32>(stack: 8)
    let errs: usize = SemPipeline.runOnWords(&words, nInst: 4, retQual: 0, nameHash: 42, &stats)
    var rowPtr = Span<u32>(stack: 3)
    rowPtr[0] = 0
    rowPtr[1] = 1
    rowPtr[2] = 1
    var colIdx = Span<u32>(stack: 2)
    colIdx[0] = 1
    var decl = Span<u64>(stack: 2)
    decl[0] = 1
    decl[1] = 0
    var dir = Span<u64>(stack: 2)
    dir[0] = 0
    dir[1] = 16
    let effErr: u32 = SemPipeline.auditModuleEffects(fnCount: 2, rowPtr, colIdx, decl, dir)
    expect(SemPipeline.verifyLratSelfCheck())
    expect(errs == 0)
    expect(stats[1] >= 1)
    expect(stats[2] == 0)
    expect(stats[3] > 0)
    expect(effErr == 1)
}
