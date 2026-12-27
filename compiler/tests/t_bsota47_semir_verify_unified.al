/// Wave 63 (`t940`, `BSOTA-47 W63-D`) — Unified `SemOwnCheck` (`originMask` + `inout` exclusivity + CFG merge)
/// & `SemEffectCheck` (`CallGraph` Tarjan SCC O(V+E) + CT boundary) E2E Verification Suite (`proven mod`).
///
/// Proves under ASan+UBSan+LSan AND TSan (`0` leaks):
/// 1. `SemOwnCheck.checkFunctionCfg`: overlapping `inout` alias on same root / non-disjoint sub-slice fails closed
///    (`diagExclusiveOverlap = 6`), while disjoint sub-slices (`flagDisjoint`) pass cleanly (`0`).
/// 2. `SemOwnCheck.checkFunctionCfg`: unbalanced linear consumption across a multi-predecessor CFG diamond fails closed
///    (`diagBranchMismatch = 7`), while balanced consumption across both arms passes cleanly (`0`).
/// 3. `SemEffectCheck.checkModuleEffectsUnified` via unified `CallGraph`:
///    - 200-function mutual-recursion SCC effect propagation (detecting `diagNoRecursionViolated = 2` on root ancestor),
///    - `no_alloc` violation across a 5-hop cycle (`diagNoAllocViolated = 1`),
///    - `constant_time` transitive boundary audit (`diagCtForbiddenInScope = 6` and `diagNonConstantTimeCall = 5`) + clean CT subgraph (`0`).
proven mod compiler.tests.t_bsota47_semir_verify_unified

use compiler.graph.call_graph
use compiler.semir.check_effects
use compiler.semir.check_ownership
use compiler.semir.inst
use compiler.semir.types

suite "Wave 63 (t940) Unified SemOwnCheck (originMask + CFG) & SemEffectCheck (CallGraph SCC)" {
    test "1. SemOwnCheck: overlapping inout alias fails closed while disjoint sub-slices pass" {
        // Inst 0: opParam (root origin bit 0)
        // Inst 1: opSlice(base=0, flags=0) -> aliases origin bit 0
        // Inst 2: opSlice(base=0, flags=0) -> aliases origin bit 0
        // Inst 3: opCall(edgeArgs=[inout 1, inout 2]) -> OVERLAP!
        // Inst 4: opRet(void)
        var words = Span<u64>(stack: 16)
        var cnt = Span<u32>(stack: 1)
        var edgeArgs = Span<u32>(stack: 8)
        var eCnt = Span<u32>(stack: 1)
        var ov = Span<u32>(stack: 1)
        var blocks = Span<u64>(stack: 2)
        var origins = Span<u64>(stack: 8)
        var diag = Span<u32>(stack: 2)

        let p0: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
        let s1: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opSlice, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: p0, arg1: 16)
        let s2: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opSlice, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: p0, arg1: 16)
        var callArgVals = Span<u32>(stack: 2)
        callArgVals[0] = s1 | SemOwnCheck.argInoutBit
        callArgVals[1] = s2 | SemOwnCheck.argInoutBit
        let argSlice: u32 = SemInstBuf.appendEdgeArgs(&edgeArgs, &eCnt, callArgVals, count: 2, &ov)
        let callId: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opCall, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 99, arg1: argSlice)
        let _retId: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 0xFFFF_FFFF, arg1: 0)
        blocks[0] = SemInstBuf.packBlock(startInst: 0, instCount: cnt[0])

        let rBad: u32 = SemOwnCheck.checkFunctionCfg(words, instCount: cnt[0] as usize, blocks, blockCount: 1, edgeArgs, &origins, &diag)
        expect(rBad == SemOwnCheck.diagExclusiveOverlap && diag[1] == callId)

        // Also reject inout + shared read of the same origin bit (s1 is inout, s2 is shared read)
        edgeArgs[1] = s2
        expect(SemOwnCheck.checkFunctionCfg(words, instCount: cnt[0] as usize, blocks, blockCount: 1, edgeArgs, &origins, &diag) == SemOwnCheck.diagExclusiveOverlap)

        // Now mark s1 and s2 as proven disjoint sub-slices (`SemOp.flagDisjoint`) -> distinct origin bits -> PASS (0)!
        let _m1: bool = SemInstBuf.markFlags(&words, id: s1, addFlags: SemOp.flagDisjoint)
        let _m2: bool = SemInstBuf.markFlags(&words, id: s2, addFlags: SemOp.flagDisjoint)
        edgeArgs[1] = s2 | SemOwnCheck.argInoutBit
        expect(SemOwnCheck.checkFunctionCfg(words, instCount: cnt[0] as usize, blocks, blockCount: 1, edgeArgs, &origins, &diag) == SemOwnCheck.diagOk)
        expect((origins[s1 as usize] & origins[s2 as usize]) == 0 && origins[s1 as usize] != 0 && origins[s2 as usize] != 0)
    }

    test "2. SemOwnCheck: unbalanced linear move across CFG diamond fails closed while balanced diamond passes" {
        // CFG Diamond:
        // Block 0 (entry): inst 0 = opParam(linear), inst 1 = opParam(bool cond), inst 2 = opCondBr(cond, then=1, else=2)
        // Block 1 (then):  inst 3 = opRelease(0), inst 4 = opBranch(target=3)
        // Block 2 (else):  inst 5 = opBranch(target=3)   <-- UNBALANCED: did NOT consume inst 0!
        // Block 3 (merge): inst 6 = opBlockParam, inst 7 = opRet(void)
        var words = Span<u64>(stack: 24)
        var cnt = Span<u32>(stack: 1)
        var blocks = Span<u64>(stack: 4)
        var edgeArgs = Span<u32>(stack: 4)
        var origins = Span<u64>(stack: 12)
        var diag = Span<u32>(stack: 2)

        let _b0: bool = SemInstBuf.beginBlock(&blocks, blockID: 0, cnt)
        let lin0: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: SemType.qualLinear, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
        let cond1: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeBool, arg0: 1, arg1: 0)
        let _br0: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: cond1, arg1: SemInstBuf.packCondTargets(thenBlk: 1, elseBlk: 2))
        let _e0: bool = SemInstBuf.endBlock(&blocks, blockID: 0, cnt)

        let _b1: bool = SemInstBuf.beginBlock(&blocks, blockID: 1, cnt)
        let _rel1: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opRelease, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: lin0, arg1: 0)
        let _br1: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 3, arg1: 0)
        let _e1: bool = SemInstBuf.endBlock(&blocks, blockID: 1, cnt)

        let _b2: bool = SemInstBuf.beginBlock(&blocks, blockID: 2, cnt)
        let _br2: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 3, arg1: 0)
        let _e2: bool = SemInstBuf.endBlock(&blocks, blockID: 2, cnt)

        let _b3: bool = SemInstBuf.beginBlock(&blocks, blockID: 3, cnt)
        let _bp3: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 3)
        let _ret3: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 0xFFFF_FFFF, arg1: 0)
        let _e3: bool = SemInstBuf.endBlock(&blocks, blockID: 3, cnt)

        let rUnbal: u32 = SemOwnCheck.checkFunctionCfg(words, instCount: cnt[0] as usize, blocks, blockCount: 4, edgeArgs, &origins, &diag)
        expect(rUnbal == SemOwnCheck.diagBranchMismatch)

        // Now balance Block 2 by passing lin0 as an edge-arg consumption on branch to merge (or releasing in Block 2)
        var wordsOk = Span<u64>(stack: 24)
        var cntOk = Span<u32>(stack: 1)
        var blksOk = Span<u64>(stack: 4)
        let _ob0: bool = SemInstBuf.beginBlock(&blksOk, blockID: 0, cntOk)
        let l0: u32 = SemInstBuf.append(&wordsOk, &cntOk, op: SemOp.opParam, qualifiers: SemType.qualLinear, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
        let c1: u32 = SemInstBuf.append(&wordsOk, &cntOk, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeBool, arg0: 1, arg1: 0)
        let _obr0: u32 = SemInstBuf.append(&wordsOk, &cntOk, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: c1, arg1: SemInstBuf.packCondTargets(thenBlk: 1, elseBlk: 2))
        let _oe0: bool = SemInstBuf.endBlock(&blksOk, blockID: 0, cntOk)
        let _ob1: bool = SemInstBuf.beginBlock(&blksOk, blockID: 1, cntOk)
        let _orel1: u32 = SemInstBuf.append(&wordsOk, &cntOk, op: SemOp.opRelease, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: l0, arg1: 0)
        let _obr1: u32 = SemInstBuf.append(&wordsOk, &cntOk, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 3, arg1: 0)
        let _oe1: bool = SemInstBuf.endBlock(&blksOk, blockID: 1, cntOk)
        let _ob2: bool = SemInstBuf.beginBlock(&blksOk, blockID: 2, cntOk)
        let _orel2: u32 = SemInstBuf.append(&wordsOk, &cntOk, op: SemOp.opRelease, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: l0, arg1: 0)
        let _obr2: u32 = SemInstBuf.append(&wordsOk, &cntOk, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 3, arg1: 0)
        let _oe2: bool = SemInstBuf.endBlock(&blksOk, blockID: 2, cntOk)
        let _ob3: bool = SemInstBuf.beginBlock(&blksOk, blockID: 3, cntOk)
        let _oret3: u32 = SemInstBuf.append(&wordsOk, &cntOk, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 0xFFFF_FFFF, arg1: 0)
        let _oe3: bool = SemInstBuf.endBlock(&blksOk, blockID: 3, cntOk)
        expect(SemOwnCheck.checkFunctionCfg(wordsOk, instCount: cntOk[0] as usize, blksOk, blockCount: 4, edgeArgs, &origins, &diag) == SemOwnCheck.diagOk)
    }

    test "3. SemEffectCheck via unified CallGraph: 200-fn mutual SCC, 5-hop cycle no_alloc & CT boundary audit" {
        // 200 functions: chain 0 -> 1 -> ... -> 194 -> 5-hop mutual cycle 195 -> 196 -> 197 -> 198 -> 199 -> 195
        let n: usize = 200
        var rp = Span<u32>.allocate(count: n +% 1)
        var ci = Span<u32>.allocate(count: n)
        var decl = Span<u64>.allocate(count: n)
        var dir = Span<u64>.allocate(count: n)
        var act = Span<u64>.allocate(count: n)
        var sccIds = Span<u32>.allocate(count: n)
        var diag = Span<u32>(stack: 2)
        defer {
            rp.deallocate()
            ci.deallocate()
            decl.deallocate()
            dir.deallocate()
            act.deallocate()
            sccIds.deallocate()
        }
        for i in 0..n {
            rp[i] = i as u32
            decl[i] = 0
            dir[i] = 0
            ci[i] = (i +% 1) as u32
        }
        rp[n] = n as u32
        ci[199] = 195

        // (a) 200-fn mutual-recursion SCC propagates effRec all the way to root 0 (declaring no_recursion)
        decl[0] = SemEffectCheck.effNoRecursion()
        let rRec: u32 = SemEffectCheck.checkModuleEffectsUnified(fnCount: n, rp, ci, decl, dir, &act, &sccIds, &diag)
        expect(rRec == SemEffectCheck.diagNoRecursionViolated && diag[1] == 0)
        // Verify Tarjan SCC collapsed 195..199 into a single SCC id
        expect(sccIds[195] == sccIds[199] && sccIds[195] == sccIds[197])

        // (b) 5-hop cycle where fn 198 allocates -> fn 195 declaring no_alloc MUST fail with diagNoAllocViolated!
        decl[0] = 0
        decl[195] = SemEffectCheck.effNoAlloc()
        dir[198] = SemEffectCheck.effAlloc()
        let rAlloc: u32 = SemEffectCheck.checkModuleEffectsUnified(fnCount: n, rp, ci, decl, dir, &act, &sccIds, &diag)
        expect(rAlloc == SemEffectCheck.diagNoAllocViolated && diag[1] == 195)

        // (c) Break cycle (199 -> leaf), test CT transitive boundary audit via CallGraph.checkCtBoundary!
        rp[n] = 199
        decl[195] = 0
        for i in 0..n { decl[i] = SemEffectCheck.effConstantTime() }
        // fn 198 still allocates -> root 0 (CT) inherits alloc -> diagCtForbiddenInScope (6)!
        let rCtBad: u32 = SemEffectCheck.checkModuleEffectsUnified(fnCount: n, rp, ci, decl, dir, &act, &sccIds, &diag)
        expect(rCtBad == SemEffectCheck.diagCtForbiddenInScope && diag[1] == 0)

        // Remove alloc, make fn 199 non-CT while 198 is CT -> diagNonConstantTimeCall (5) at 198!
        dir[198] = 0
        decl[199] = 0
        let rCtNon: u32 = SemEffectCheck.checkModuleEffectsUnified(fnCount: n, rp, ci, decl, dir, &act, &sccIds, &diag)
        expect(rCtNon == SemEffectCheck.diagNonConstantTimeCall && diag[1] == 198)

        // Mark fn 199 CT as well -> entire 200-fn CT subgraph verifies 100% CLEAN (0)!
        decl[199] = SemEffectCheck.effConstantTime()
        expect(SemEffectCheck.checkModuleEffectsUnified(fnCount: n, rp, ci, decl, dir, &act, &sccIds, &diag) == SemEffectCheck.diagOk)
    }
}
