/// `al.std.formal.lean4.typecheck` — Iterative Lean 4.34 CIC Declaration Verifier & Permitted Axiom Auditor
/// (`proven`, `no_recursion`, zero leaks).
///
/// ```al
/// var env = KernelEnv.create()
/// var arena = ExprArena.create()
/// var lvls = LevelArena(capacity: 32)
/// var lctx = LocalCtx.create()
/// var cache = DefEqCache.create()
/// var nL = Span<u32>(stack: 128)
/// var nT = Span<u32>(stack: 64)
/// var nM: Span<u32> = [0, 0]
/// let s0 = arena.mkSort(0, tier: 0)
/// let ty = TypeChecker.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, s0)
/// let l1 = lvls.mkSucc(0)
/// expect(ExprHandle.tag(ty) == ExprHandle.tagSort && lvls.isEquiv(arena.payloadA(ty) as u32, l1))
/// cache.deallocate()
/// lctx.deallocate()
/// lvls.deallocate()
/// arena.deallocate()
/// env.deallocate()
/// ```
proven mod al.std.formal.lean4.typecheck

use al.std.collections.array
use al.std.formal.lean4.arena
use al.std.formal.lean4.bignat
use al.std.formal.lean4.env
use al.std.formal.lean4.inductive
use al.std.formal.lean4.infer
use al.std.formal.lean4.levels
use al.std.formal.lean4.ndjson_stream
use al.std.formal.lean4.whnf_defeq

/// Verification status codes (`0 = ok`, `2 = active sorryAx declined`, `>= 10 = hard failure`).
pub struct CheckCode: Sendable {
    pub static let ok: u32 = 0
    pub static let sorryDeclined: u32 = 2
    pub static let errParse: u32 = 10
    pub static let errTypeCheck: u32 = 11
    pub static let errForbiddenAxiom: u32 = 12
    pub static let errUnsafeDecl: u32 = 13
    pub static let errInductive: u32 = 14
    pub static let errQuot: u32 = 15
    pub static let errCompareMismatch: u32 = 16
    pub static let errConeDiverged: u32 = 17
}

/// Summary report returned by [[TypeChecker.verifyDeclTable]] and [[Lean4Kernel.compareNdjson]].
pub struct VerifyReport: Sendable {
    pub let code: u32
    pub let checkedDecls: u32
    pub let allowedAxioms: u32
    pub let sorryCount: u32
    pub let forbiddenAxioms: u32
    pub let failedDeclIdx: u32
    pub static fun fail(_ code: u32, checked: u32, allowed: u32, sorry: u32, forb: u32, atIdx: u32) -> VerifyReport spec { effects no_alloc, no_recursion } {
        VerifyReport(code: code, checkedDecls: checked, allowedAxioms: allowed, sorryCount: sorry, forbiddenAxioms: forb, failedDeclIdx: atIdx)
    }
}

struct VerifyState {
    var allowedAx: u32
    var sorryCnt: u32
    var sorryId: u32
    var hasEq: bool
    var lastIndN: u32
    var lastIndL: u32
    var lastCtorCnt: u32
    var lastCtor0: u64
    static fun initial() -> VerifyState spec { effects no_alloc, no_recursion } {
        VerifyState(allowedAx: 0, sorryCnt: 0, sorryId: 0, hasEq: false, lastIndN: 0, lastIndL: 0, lastCtorCnt: 0, lastCtor0: ExprHandle.invalid)
    }
}

/// Pure iterative (`no_recursion`) Lean 4.34 CIC type checker & declaration verifier.
pub struct TypeChecker: Sendable {
    /// Full iterative (`no_recursion`) Lean 4.34 CIC bidirectional type inference (`ExprHandle.invalid` on error).
    pub static fun infer(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ root: u64, fuel: u32 = 256) -> u64 spec { effects no_recursion } {
        ExprInfer.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, root, fuel: fuel)
    }
    private static fun loadWireNats(_ wire: NdjsonWire, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>) spec { effects no_alloc, no_recursion } {
        BigNatPool.init(&nM)
        var limbOff: u32 = 0
        for i in 0..wire.natCount() {
            let ln: usize = wire.natLimbCount(i as u32)
            if (i *% 2 +% 1) >= nT.count || (limbOff as usize) +% ln > nL.count { break }
            nT[i *% 2] = limbOff
            nT[i *% 2 +% 1] = ln as u32
            for k in 0..ln { nL[(limbOff as usize) +% k] = wire.natLimbAt(i as u32, k) }
            limbOff +%= ln as u32
            nM[0] = limbOff
            nM[1] = (i +% 1) as u32
        }
    }
    private static fun findIndSortLevel(_ arena: ExprArena, _ tyH: u64, minBinders: u32) -> u32 spec { effects no_alloc, no_recursion } {
        var cur: u64 = tyH
        var cnt: u32 = 0
        while ExprHandle.tag(cur) == ExprHandle.tagForallE limit 256 {
            cur = arena.payloadB(cur)
            cnt +%= 1
        }
        (cnt >= minBinders && ExprHandle.tag(cur) == ExprHandle.tagSort) ? (arena.payloadA(cur) as u32) : LevelUtil.invalidId
    }
    private static fun noMentionInRange(_ arena: ExprArena, _ sp: Span<u64>, lo: usize, hi: usize, parN: u32) -> bool spec { effects no_alloc, no_recursion } {
        for j in lo..hi { if InductiveValidator.mentionsAnyInd(arena, sp[j], [parN]) { return false } }
        true
    }
    private static fun pushNestedParams(_ env: KernelEnv, _ arena: ExprArena, item: u64, parN: u32, wk: inout Span<u64>, wsp: inout usize) -> bool spec { effects no_alloc, no_recursion } {
        var subSp = Span<u64>(stack: 32)
        var subSc: usize = 0
        let subHd: u64 = Lean4EnvOps.collectSpine(arena, item, &subSp, &subSc)
        if ExprHandle.tag(subHd) != ExprHandle.tagConst { return false }
        let shn = arena.payloadA(subHd) as u32
        if shn == parN { return TypeChecker.noMentionInRange(arena, subSp, lo: 0, hi: subSc, parN: parN) }
        let shCi: u32 = env.lookup(shn)
        if shCi == 0xFFFF_FFFF || env.kindOf(shCi) != Lean4Const.kindInduct { return false }
        let shNP: usize = env.numParamsOf(shCi)
        if subSc < shNP || !TypeChecker.noMentionInRange(arena, subSp, lo: shNP, hi: subSc, parN: parN) { return false }
        for j in 0..shNP {
            if InductiveValidator.mentionsAnyInd(arena, subSp[j], [parN]) {
                if wsp >= 32 { return false }
                wk[wsp] = subSp[j]
                wsp +%= 1
            }
        }
        true
    }
    private static fun checkNestedAppPos(_ env: KernelEnv, _ arena: ExprArena, _ cur: u64, parN: u32) -> bool spec { effects no_alloc, no_recursion } {
        var wk = Span<u64>(stack: 32)
        wk[0] = cur
        var wsp: usize = 1
        var steps: u32 = 0
        while wsp > 0 && steps < 64 limit 64 {
            steps +%= 1
            wsp -%= 1
            let item: u64 = wk[wsp]
            if !TypeChecker.pushNestedParams(env, arena, item: item, parN: parN, &wk, &wsp) { return false }
        }
        wsp == 0
    }
    private static fun checkFieldPosWhnf(env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, field0: u64, parN: u32) -> bool spec { effects no_recursion } {
        let baseCtx: usize = lctx.count()
        defer { while lctx.count() > baseCtx limit 128 { _ = lctx.pop() } }
        var cur: u64 = WhnfEngine.whnf(env, &arena, &lvls, &lctx, &nL, &nT, &nM, field0, fuel: 256)
        if !InductiveValidator.mentionsAnyInd(arena, cur, [parN]) { return true }
        while ExprHandle.tag(cur) == ExprHandle.tagForallE limit 256 {
            let dom: u64 = arena.payloadA(cur)
            if InductiveValidator.mentionsAnyInd(arena, dom, [parN]) { return false }
            let fv: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: dom), tier: 1)
            let cb: u64 = arena.payloadB(cur)
            let nxt: u64 = ExprOps.instantiate1(&arena, body: cb, arg: fv, tier: 1)
            cur = WhnfEngine.whnf(env, &arena, &lvls, &lctx, &nL, &nT, &nM, nxt, fuel: 256)
        }
        TypeChecker.checkNestedAppPos(env, arena, cur, parN: parN)
    }
    private static fun checkPosWithWhnf(env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ info: Span<u64>) -> bool spec { effects no_recursion } {
        var cur: u64 = info[0]
        let nP = info[1] as u32
        let parN = info[2] as u32
        let baseCtx: usize = lctx.count()
        defer { while lctx.count() > baseCtx limit 128 { _ = lctx.pop() } }
        for _ in 0..(nP as usize) {
            if ExprHandle.tag(cur) != ExprHandle.tagForallE { return false }
            let dom: u64 = arena.payloadA(cur)
            if InductiveValidator.mentionsAnyInd(arena, dom, [parN]) { return false }
            let fv: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: dom), tier: 1)
            let cb: u64 = arena.payloadB(cur)
            cur = ExprOps.instantiate1(&arena, body: cb, arg: fv, tier: 1)
        }
        while ExprHandle.tag(cur) == ExprHandle.tagForallE limit 256 {
            let fDom: u64 = arena.payloadA(cur)
            if !TypeChecker.checkFieldPosWhnf(env, &arena, &lvls, &lctx, &nL, &nT, &nM, fDom, parN: parN) { return false }
            let fv: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: fDom), tier: 1)
            let cb: u64 = arena.payloadB(cur)
            cur = ExprOps.instantiate1(&arena, body: cb, arg: fv, tier: 1)
        }
        let retOk: bool = InductiveValidator.checkFieldStrictPositivity(arena, cur, [parN])
        var hd: u64 = cur
        while ExprHandle.tag(hd) == ExprHandle.tagApp limit 64 { hd = arena.payloadA(hd) }
        retOk && ExprHandle.tag(hd) == ExprHandle.tagConst && (arena.payloadA(hd) as u32) == parN
    }
    private static fun checkCtorFieldUnivs(env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ info: Span<u64>) -> u32 spec { effects no_recursion } {
        var cur: u64 = info[0]
        let nP = info[1] as usize
        let indLvl = info[2] as u32
        let baseCtx: usize = lctx.count()
        defer { while lctx.count() > baseCtx limit 128 { _ = lctx.pop() } }
        for _ in 0..nP {
            if ExprHandle.tag(cur) != ExprHandle.tagForallE { return CheckCode.errInductive }
            let dom: u64 = arena.payloadA(cur)
            let fv: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: dom), tier: 1)
            let cb: u64 = arena.payloadB(cur)
            cur = ExprOps.instantiate1(&arena, body: cb, arg: fv, tier: 1)
        }
        var fLvls = Span<u32>(stack: 64)
        var nf: usize = 0
        while ExprHandle.tag(cur) == ExprHandle.tagForallE && nf < 64 limit 64 {
            let dom: u64 = arena.payloadA(cur)
            let dTy: u64 = ExprInfer.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, dom)
            fLvls[nf] = ExprInfer.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: dTy, fuel: 256)
            nf +%= 1
            let fv: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: dom), tier: 1)
            let cb: u64 = arena.payloadB(cur)
            cur = ExprOps.instantiate1(&arena, body: cb, arg: fv, tier: 1)
        }
        InductiveValidator.checkCtorUniverses(&lvls, indLevel: indLvl, fLvls[0..nf]) == IndError.ok ? CheckCode.ok : CheckCode.errInductive
    }
    private static fun copyDeclLps(_ decls: DeclTable, i: usize, out: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion } {
        let n: usize = decls.lpCountAt(i)
        for k in 0..n { out[k] = decls.lpAt(i, k) }
        n
    }
    private static fun updateStructFlags(env: inout KernelEnv, indCi: u32, ctorName: u32, ctorTy: u64, nI: u32, st: inout VerifyState) spec { effects no_recursion } {
        if st.lastCtorCnt == 0 {
            st.lastCtor0 = ctorTy
            let curFl: u32 = env.flagsOf(indCi)
            let isStr: bool = (curFl & Lean4Const.flagIsRec) == 0 && nI == 0
            env.setIndMeta(indCi: indCi, ctor0Name: ctorName, flags: isStr ? (curFl | Lean4Const.flagIsStruct) : (curFl & ~Lean4Const.flagIsStruct))
        } else {
            let ex0: u32 = env.extraNameOf(indCi)
            let fl0: u32 = env.flagsOf(indCi) & ~Lean4Const.flagIsStruct
            env.setIndMeta(indCi: indCi, ctor0Name: ex0, flags: fl0)
        }
        st.lastCtorCnt +%= 1
    }
    private static fun registerIndCtor(env: inout KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ decls: DeclTable, st: inout VerifyState) -> u32 spec { effects no_recursion } {
        let i = st.allowedAx as usize
        let tyH: u64 = decls.typeAt(i)
        let parN: u32 = ((decls.auxAAt(i) >> 32) as u32) != 0 ? ((decls.auxAAt(i) >> 32) as u32) : st.lastIndN
        let indCi: u32 = env.lookup(parN)
        if indCi == 0xFFFF_FFFF { return CheckCode.errInductive }
        let nP: u32 = env.numParamsOf(indCi)
        let nI: u32 = env.numIndicesOf(indCi)
        let nF = (decls.auxBAt(i) & 0xFFFF) as u32
        var indLps = Span<u32>(stack: 16)
        let nIndLp: usize = env.lvlParamCount(indCi)
        for k in 0..nIndLp { indLps[k] = env.lvlParamAt(indCi, k) }
        if !TypeChecker.checkPosWithWhnf(env, &arena, &lvls, &lctx, &nL, &nT, &nM, [tyH, nP as u64, parN as u64]) { return CheckCode.errInductive }
        if InductiveValidator.checkCtorResult(arena, lvls, tyH, indName: parN, indLps[0..nIndLp], numParams: nP, numIndices: nI, numFields: nF) != IndError.ok { return CheckCode.errInductive }
        if TypeChecker.checkCtorFieldUnivs(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, [tyH, nP as u64, st.lastIndL as u64]) != CheckCode.ok { return CheckCode.errInductive }
        TypeChecker.updateStructFlags(&env, indCi: indCi, ctorName: decls.nameAt(i), ctorTy: tyH, nI: nI, &st)
        var lps = Span<u32>(stack: 32)
        let nLp: usize = TypeChecker.copyDeclLps(decls, i: i, &lps)
        _ = env.addConst(nameId: decls.nameAt(i), kind: Lean4Const.kindCtor, typeH: tyH, valH: ExprHandle.invalid, lvlParamsIn: lps[0..nLp], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: KernelEnv.packMetaA(nParams: nP, nIndices: nI, nFields: nF), metaBIn: KernelEnv.packMetaB(nMotives: 0, nMinors: 0, extraName: parN))
        CheckCode.ok
    }
    private static fun checkPropLargeElim(env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, nP: u32, st: VerifyState) -> bool spec { effects no_recursion } {
        var fProp = Span<u8>(stack: 64)
        let baseCtx: usize = lctx.count()
        defer { while lctx.count() > baseCtx limit 128 { _ = lctx.pop() } }
        var cur: u64 = st.lastCtor0
        var nf: usize = 0
        if st.lastCtorCnt == 1 && cur != ExprHandle.invalid {
            for _ in 0..(nP as usize) {
                if ExprHandle.tag(cur) == ExprHandle.tagForallE {
                    let d0: u64 = arena.payloadA(cur)
                    let cb0: u64 = arena.payloadB(cur)
                    let fv0: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: d0), tier: 1)
                    cur = ExprOps.instantiate1(&arena, body: cb0, arg: fv0, tier: 1)
                }
            }
            while ExprHandle.tag(cur) == ExprHandle.tagForallE && nf < 64 limit 64 {
                let dom: u64 = arena.payloadA(cur)
                let dTy: u64 = ExprInfer.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, dom)
                let lv: u32 = ExprInfer.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: dTy, fuel: 256)
                fProp[nf] = (lv != LevelUtil.invalidId && lvls.isZero(lv)) ? 1 : 0
                nf +%= 1
                let cb1: u64 = arena.payloadB(cur)
                let fv1: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: dom), tier: 1)
                cur = ExprOps.instantiate1(&arena, body: cb1, arg: fv1, tier: 1)
            }
        }
        InductiveValidator.canElimToType(arena, isProp: true, ctorCount: st.lastCtorCnt, st.lastCtor0, numParams: nP, fProp[0..nf])
    }
    private static fun checkRecName(_ names: NameTable, recN: u32, indN: u32) -> bool spec { effects no_alloc, no_recursion } {
        if names.prefix(recN) != indN || names.kind(recN) != 1 { return false }
        var sb = Span<u8>(stack: 16)
        let len: usize = names.copySegment(recN, &sb)
        if len == 3 && sb[0..3] == b"rec" { return true }
        if len < 5 || sb[0..4] != b"rec_" { return false }
        for k in 4..len { if sb[k] < '0' || sb[k] > '9' { return false } }
        true
    }
    private static fun validateRecHeader(_ env: KernelEnv, _ arena: ExprArena, _ lvls: LevelArena, indCi: u32, auxA: u64, auxB: u64, tyH: u64, st: VerifyState) -> bool spec { effects no_alloc, no_recursion } {
        let nMot = ((auxA >> 16) & 0xFFFF) as u32
        let nMin = ((auxA >> 32) & 0xFFFF) as u32
        if ((auxA & 0xFFFF) as u32) != env.numParamsOf(indCi) || ((auxB & 0xFFFF) as u32) != env.numIndicesOf(indCi) || nMot == 0 { return false }
        if (nMot == 1 && nMin != st.lastCtorCnt) || (nMot > 1 && nMin < st.lastCtorCnt) { return false }
        if TypeChecker.findIndSortLevel(arena, tyH, minBinders: 0) != LevelUtil.invalidId { return false }
        let c0Ci: u32 = env.lookup(env.extraNameOf(indCi))
        let c0F: u32 = c0Ci != 0xFFFF_FFFF ? env.numFieldsOf(c0Ci) : 0
        InductiveValidator.validateIsK(claimedIsK: ((auxA >> 48) & 1) != 0, isProp: lvls.isZero(st.lastIndL), isRec: (env.flagsOf(indCi) & Lean4Const.flagIsRec) != 0, numInds: nMot, ctorCount: st.lastCtorCnt, ctor0NumFields: c0F) == IndError.ok
    }
    private static fun checkRecDecl(env: inout KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ decls: DeclTable, st: VerifyState) -> u32 spec { effects no_recursion } {
        let i = st.allowedAx as usize
        let indCi: u32 = env.lookup(st.lastIndN)
        let auxA: u64 = decls.auxAAt(i)
        let auxB: u64 = decls.auxBAt(i)
        if indCi == 0xFFFF_FFFF || !TypeChecker.validateRecHeader(env, arena, lvls, indCi: indCi, auxA: auxA, auxB: auxB, tyH: decls.typeAt(i), st: st) { return CheckCode.errInductive }
        let nP = (auxA & 0xFFFF) as u32
        var lps = Span<u32>(stack: 32)
        let nLp: usize = TypeChecker.copyDeclLps(decls, i: i, &lps)
        if lvls.isZero(st.lastIndL) && nLp > env.lvlParamCount(indCi) && !TypeChecker.checkPropLargeElim(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, nP: nP, st: st) { return CheckCode.errInductive }
        let rCi: u32 = env.addConst(nameId: decls.nameAt(i), kind: Lean4Const.kindRec, typeH: decls.typeAt(i), valH: ExprHandle.invalid, lvlParamsIn: lps[0..nLp], hintKind: 0, hintHeight: 0, flags: ((auxA >> 48) & 1) != 0 ? Lean4Const.flagIsK : 0, metaAIn: KernelEnv.packMetaA(nParams: nP, nIndices: (auxB & 0xFFFF) as u32, nFields: 0), metaBIn: KernelEnv.packMetaB(nMotives: ((auxA >> 16) & 0xFFFF) as u32, nMinors: ((auxA >> 32) & 0xFFFF) as u32, extraName: st.lastIndN))
        for k in 0..decls.recRuleCountAt(i) { env.addRecRule(recCi: rCi, ctorName: decls.recRuleCtorAt(i, k), nFields: decls.recRuleFieldsAt(i, k), rhs: decls.recRuleRhsAt(i, k)) }
        CheckCode.ok
    }
    private static fun checkIndType(env: inout KernelEnv, _ arena: ExprArena, _ lvls: LevelArena, _ decls: DeclTable, i: usize, st: inout VerifyState) -> u32 spec { effects no_recursion } {
        let tyH: u64 = decls.typeAt(i)
        let nP = (decls.auxAAt(i) & 0xFFFF) as u32
        let nI = (decls.auxBAt(i) & 0xFFFF) as u32
        let indLvl: u32 = TypeChecker.findIndSortLevel(arena, tyH, minBinders: nP +% nI)
        if indLvl == LevelUtil.invalidId { return CheckCode.errInductive }
        let fl: u32 = (lvls.isZero(indLvl) ? Lean4Const.flagIsProp : 0) | ((decls.auxAAt(i) & 0x10000) != 0 ? Lean4Const.flagIsRec : 0)
        var lps = Span<u32>(stack: 32)
        let nLp: usize = TypeChecker.copyDeclLps(decls, i: i, &lps)
        _ = env.addConst(nameId: decls.nameAt(i), kind: Lean4Const.kindInduct, typeH: tyH, valH: ExprHandle.invalid, lvlParamsIn: lps[0..nLp], hintKind: 0, hintHeight: 0, flags: fl, metaAIn: KernelEnv.packMetaA(nParams: nP, nIndices: nI, nFields: 0), metaBIn: 0)
        st.lastIndN = decls.nameAt(i)
        st.lastIndL = indLvl
        st.lastCtorCnt = 0
        st.lastCtor0 = ExprHandle.invalid
        CheckCode.ok
    }
    private static fun checkIndDecl(env: inout KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ decls: DeclTable, st: inout VerifyState) -> u32 spec { effects no_recursion } {
        let i = st.allowedAx as usize
        let kind: u8 = decls.kindAt(i)
        let isUnsafe: bool = kind == DeclKind.indRec ? (((decls.auxAAt(i) >> 49) & 1) != 0) : ((decls.auxBAt(i) & 0x40000) != 0)
        if isUnsafe { return CheckCode.errUnsafeDecl }
        let sortTy: u64 = ExprInfer.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, decls.typeAt(i))
        if ExprInfer.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: sortTy, fuel: 256) == LevelUtil.invalidId { return CheckCode.errTypeCheck }
        if kind == DeclKind.indType { return TypeChecker.checkIndType(&env, arena, lvls, decls, i: i, &st) }
        if kind == DeclKind.indCtor { return TypeChecker.registerIndCtor(&env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, decls, &st) }
        TypeChecker.checkRecDecl(&env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, decls, st)
    }
    private static fun checkDefOrThm(env: inout KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ decls: DeclTable, st: inout VerifyState) -> u32 spec { effects no_recursion } {
        let i = st.allowedAx as usize
        if (decls.auxBAt(i) & 0x40000) != 0 { return CheckCode.errUnsafeDecl }
        let kind: u8 = decls.kindAt(i)
        let tyH: u64 = decls.typeAt(i)
        let sTy: u64 = ExprInfer.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, tyH)
        let tLvl: u32 = ExprInfer.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: sTy, fuel: 256)
        if tLvl == LevelUtil.invalidId || (kind == DeclKind.thmDecl && !lvls.isZero(tLvl)) { return CheckCode.errTypeCheck }
        let vTy: u64 = ExprInfer.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, decls.valAt(i))
        if vTy == ExprHandle.invalid || !WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, vTy, tyH) { return CheckCode.errTypeCheck }
        if st.sorryId != 0 && InductiveValidator.mentionsAnyInd(arena, decls.valAt(i), [st.sorryId]) { st.sorryCnt +%= 1 }
        var lps = Span<u32>(stack: 32)
        let nLp: usize = TypeChecker.copyDeclLps(decls, i: i, &lps)
        let ck: u8 = kind == DeclKind.defDecl ? Lean4Const.kindDef : (kind == DeclKind.thmDecl ? Lean4Const.kindThm : Lean4Const.kindOpaque)
        _ = env.addConst(nameId: decls.nameAt(i), kind: ck, typeH: tyH, valH: decls.valAt(i), lvlParamsIn: lps[0..nLp], hintKind: kind == DeclKind.defDecl ? ((decls.auxAAt(i) & 0xFF) as u8) : Lean4Const.hintOpaque, hintHeight: (decls.auxAAt(i) >> 32) as u32, flags: 0, metaAIn: 0, metaBIn: 0)
        CheckCode.ok
    }
    private static fun checkAxiomDecl(env: inout KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ decls: DeclTable, st: inout VerifyState) -> u32 spec { effects no_recursion } {
        let i = st.allowedAx as usize
        let tyH: u64 = decls.typeAt(i)
        let sTy: u64 = ExprInfer.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, tyH)
        if ExprInfer.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: sTy, fuel: 256) == LevelUtil.invalidId { return CheckCode.errTypeCheck }
        var lps = Span<u32>(stack: 32)
        let nLp: usize = TypeChecker.copyDeclLps(decls, i: i, &lps)
        _ = env.addConst(nameId: decls.nameAt(i), kind: Lean4Const.kindAxiom, typeH: tyH, valH: ExprHandle.invalid, lvlParamsIn: lps[0..nLp], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: 0, metaBIn: 0)
        CheckCode.ok
    }
    private static fun isDefKind(_ kind: u8) -> bool spec { effects no_alloc, no_recursion } {
        kind == DeclKind.defDecl || kind == DeclKind.thmDecl || kind == DeclKind.opaqueDecl
    }
    private static fun checkQuotDecl(env: inout KernelEnv, _ decls: DeclTable, i: usize, hasEq: bool) -> u32 spec { effects no_recursion } {
        if AxiomPolicy.validateQuotInit(hasEq: hasEq) != IndError.ok { return CheckCode.errQuot }
        var lps = Span<u32>(stack: 32)
        let nLp: usize = TypeChecker.copyDeclLps(decls, i: i, &lps)
        _ = env.addConst(nameId: decls.nameAt(i), kind: Lean4Const.kindQuot, typeH: decls.typeAt(i), valH: ExprHandle.invalid, lvlParamsIn: lps[0..nLp], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: 0, metaBIn: 0)
        CheckCode.ok
    }
    private static fun checkDeclAt(env: inout KernelEnv, _ names: NameTable, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ decls: DeclTable, st: inout VerifyState) -> u32 spec { effects no_recursion } {
        let i = st.allowedAx as usize
        let kind: u8 = decls.kindAt(i)
        let nid: u32 = decls.nameAt(i)
        var lps = Span<u32>(stack: 32)
        let nLp: usize = TypeChecker.copyDeclLps(decls, i: i, &lps)
        if LevelUtil.hasDuplicateParams(lps[0..nLp]) { return CheckCode.errTypeCheck }
        Lean4EnvOps.registerBuiltinName(&env, names, nid: nid, &st.hasEq)
        if kind == DeclKind.axiomDecl {
            let cls: u32 = AxiomPolicy.classifyAxiom(names, nid)
            if cls == AxiomStatus.forbidden { return CheckCode.errForbiddenAxiom }
            if cls == AxiomStatus.sorry { st.sorryId = nid }
            return TypeChecker.checkAxiomDecl(&env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, decls, &st)
        }
        if TypeChecker.isDefKind(kind) { return TypeChecker.checkDefOrThm(&env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, decls, &st) }
        if kind == DeclKind.quotDecl { return TypeChecker.checkQuotDecl(&env, decls, i: i, hasEq: st.hasEq) }
        if kind == DeclKind.indRec && !TypeChecker.checkRecName(names, recN: nid, indN: st.lastIndN) { return CheckCode.errInductive }
        TypeChecker.checkIndDecl(&env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, decls, &st)
    }
    /// Verifies an entire parsed [[DeclTable]] with strict axiom allowlist, full CIC type checking, & `0` leaks.
    pub static fun verifyDeclTable(_ names: NameTable, _ wire: NdjsonWire, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ decls: DeclTable) -> VerifyReport spec { effects no_recursion } {
        var env = KernelEnv.create()
        var lctx = LocalCtx.create()
        var cache = DefEqCache.create()
        var nL = Span<u32>.allocate(count: 131_072)
        var nT = Span<u32>.allocate(count: 131_072)
        var nM = Span<u32>.allocate(count: 2)
        defer {
            nM.deallocate()
            nT.deallocate()
            nL.deallocate()
            cache.deallocate()
            lctx.deallocate()
            env.deallocate()
        }
        TypeChecker.loadWireNats(wire, &nL, &nT, &nM)
        let baseLimbs: u32 = nM[0]
        let baseNats: u32 = nM[1]
        var st: VerifyState = VerifyState.initial()
        var allowedAxCnt: u32 = 0
        for i in 0..decls.count() {
            st.allowedAx = i as u32
            let rc: u32 = TypeChecker.checkDeclAt(&env, names, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, decls, &st)
            if rc != CheckCode.ok {
                return VerifyReport.fail(rc, checked: i as u32, allowed: allowedAxCnt, sorry: st.sorryCnt, forb: rc == CheckCode.errForbiddenAxiom ? 1 : 0, atIdx: i as u32)
            }
            if decls.kindAt(i) == DeclKind.axiomDecl && decls.nameAt(i) != st.sorryId { allowedAxCnt +%= 1 }
            arena.resetScratch()
            lctx.letVersion +%= 1
            nM[0] = baseLimbs
            nM[1] = baseNats
        }
        VerifyReport(code: st.sorryCnt > 0 ? CheckCode.sorryDeclined : CheckCode.ok, checkedDecls: decls.count() as u32, allowedAxioms: allowedAxCnt, sorryCount: st.sorryCnt, forbiddenAxioms: 0, failedDeclIdx: 0)
    }
}
