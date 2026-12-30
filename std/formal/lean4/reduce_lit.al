/// `al.std.formal.lean4.reduce_lit` — Lean 4.34 Kernel `Nat.*` / `String.ofList` Reduction & Lightweight `inferLite`.
///
/// Houses the 15 built-in arbitrary-precision `Nat.*` kernel reductions, UTF-8 `String.ofList` literal
/// expansion, and iterative (`no_recursion`) `inferLite` (used by `isDefEq` proof irrelevance, `isK`, `η`,
/// and `checkProjProps`).
///
/// ```al
/// var env = KernelEnv.create()
/// var arena = ExprArena.create()
/// var lvls = LevelArena(capacity: 32)
/// var lctx = LocalCtx.create()
/// let s0 = arena.mkSort(0, tier: 0)
/// let ty = Lean4LitOps.inferLite(env, &arena, &lvls, lctx, s0)
/// expect(ExprHandle.tag(ty) == ExprHandle.tagSort)
/// lctx.deallocate()
/// lvls.deallocate()
/// arena.deallocate()
/// env.deallocate()
/// ```
proven mod al.std.formal.lean4.reduce_lit

use al.std.collections.array
use al.std.formal.lean4.arena
use al.std.formal.lean4.bignat
use al.std.formal.lean4.env
use al.std.formal.lean4.levels

/// Pure iterative (`no_recursion`) Lean 4.34 literal reduction and lightweight type inference helpers.
pub struct Lean4LitOps: Sendable {
    private static fun inferBaseTy(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, _ extra: Span<u64>, _ base: u64) -> u64 spec { effects no_recursion } {
        var bsp = Span<u64>(stack: 32)
        var bsc: usize = 0
        let bhd: u64 = ExprHandle.tag(base) == ExprHandle.tagApp ? Lean4EnvOps.collectSpine(arena, base, &bsp, &bsc) : base
        let btg: u32 = ExprHandle.tag(bhd)
        var curTy: u64 = ExprHandle.invalid
        if btg == ExprHandle.tagFVar { curTy = lctx.lookupType(arena.payloadA(bhd) as u32) }
        else if btg == ExprHandle.tagBVar {
            let db = arena.payloadA(bhd) as usize
            if db < extra.count { curTy = extra[extra.count -% 1 -% db] }
        } else if btg == ExprHandle.tagConst {
            let ci: u32 = env.lookup(arena.payloadA(bhd) as u32)
            if ci != 0xFFFF_FFFF { curTy = Lean4EnvOps.instConstBody(env, &arena, &lvls, ci: ci, cH: bhd, body: env.typeOf(ci)) }
        }
        for i in 0..bsc {
            if ExprHandle.tag(curTy) != ExprHandle.tagForallE { return ExprHandle.invalid }
            let cb: u64 = arena.payloadB(curTy)
            curTy = ExprOps.instantiate1(&arena, body: cb, arg: bsp[i], tier: 1)
        }
        curTy
    }
    private static fun unfoldToStruct(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ curTy0: u64, sName: u32) -> u64 spec { effects no_recursion } {
        var curTy: u64 = curTy0
        for _ in 0..16 {
            var ssp = Span<u64>(stack: 32)
            var ssc: usize = 0
            let shd: u64 = Lean4EnvOps.collectSpine(arena, curTy, &ssp, &ssc)
            if ExprHandle.tag(shd) != ExprHandle.tagConst || (arena.payloadA(shd) as u32) == sName { break }
            let unf: u64 = Lean4EnvOps.unfoldConstVal(env, &arena, &lvls, shd)
            if unf == ExprHandle.invalid { break }
            curTy = Lean4EnvOps.mkApps(&arena, head: unf, ssp, from: 0, to: ssc)
        }
        curTy
    }
    private static fun instCtorParamsAndFields(_ arena: inout ExprArena, _ curC0: u64, _ ssp: Span<u64>, nP: usize, sName: u32, sObj: u64, fIdx: u32) -> u64 spec { effects no_recursion } {
        var curC: u64 = curC0
        for p in 0..nP {
            if ExprHandle.tag(curC) != ExprHandle.tagForallE { return ExprHandle.invalid }
            let cb: u64 = arena.payloadB(curC)
            curC = ExprOps.instantiate1(&arena, body: cb, arg: ssp[p], tier: 1)
        }
        for j in 0..(fIdx as usize) {
            if ExprHandle.tag(curC) != ExprHandle.tagForallE { return ExprHandle.invalid }
            let prj: u64 = arena.mkProj(typeNameId: sName, fieldIdx: j as u32, structH: sObj, tier: 1)
            let cb: u64 = arena.payloadB(curC)
            curC = ExprOps.instantiate1(&arena, body: cb, arg: prj, tier: 1)
        }
        ExprHandle.tag(curC) == ExprHandle.tagForallE ? arena.payloadA(curC) : ExprHandle.invalid
    }
    private static fun stepProjType(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ curTy0: u64, ph: u64) -> u64 spec { effects no_recursion } {
        let pa: u64 = arena.payloadA(ph)
        let sName = (pa & 0xFFFF_FFFF) as u32
        let fIdx = ((pa >> 32) & 0xFFFF_FFFF) as u32
        let iCi: u32 = env.lookup(sName)
        let cCi: u32 = (iCi != 0xFFFF_FFFF && env.kindOf(iCi) == Lean4Const.kindInduct) ? env.lookup(env.extraNameOf(iCi)) : 0xFFFF_FFFF
        if cCi == 0xFFFF_FFFF || curTy0 == ExprHandle.invalid { return ExprHandle.invalid }
        let curTy: u64 = Lean4LitOps.unfoldToStruct(env, &arena, &lvls, curTy0, sName: sName)
        var ssp = Span<u64>(stack: 32)
        var ssc: usize = 0
        let shd: u64 = Lean4EnvOps.collectSpine(arena, curTy, &ssp, &ssc)
        let nP: usize = env.numParamsOf(iCi)
        if ExprHandle.tag(shd) != ExprHandle.tagConst || (arena.payloadA(shd) as u32) != sName || ssc != nP { return ExprHandle.invalid }
        let curC0: u64 = Lean4EnvOps.instConstBody(env, &arena, &lvls, ci: iCi, cH: shd, body: env.typeOf(cCi))
        let sObj: u64 = arena.payloadB(ph)
        Lean4LitOps.instCtorParamsAndFields(&arena, curC0, ssp, nP: nP, sName: sName, sObj: sObj, fIdx: fIdx)
    }
    private static fun inferLiteProj(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, _ extra: Span<u64>, _ proj0: u64) -> u64 spec { effects no_recursion } {
        var chain = Span<u64>(stack: 16)
        var depth: usize = 0
        var base: u64 = proj0
        while ExprHandle.tag(base) == ExprHandle.tagProj && depth < 16 limit 16 {
            chain[depth] = base
            base = arena.payloadB(base)
            depth +%= 1
        }
        var curTy: u64 = Lean4LitOps.inferBaseTy(env, &arena, &lvls, lctx, extra, base)
        var step: usize = depth
        while step > 0 limit 16 {
            step -%= 1
            curTy = Lean4LitOps.stepProjType(env, &arena, &lvls, curTy, ph: chain[step])
            if curTy == ExprHandle.invalid { return ExprHandle.invalid }
        }
        curTy
    }
    private static fun unfoldToForall(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ ty0: u64) -> u64 spec { effects no_recursion } {
        var tyC: u64 = ty0
        for _ in 0..32 {
            if ExprHandle.tag(tyC) == ExprHandle.tagForallE { return tyC }
            var tsp = Span<u64>(stack: 16)
            var tsc: usize = 0
            let thd: u64 = Lean4EnvOps.collectSpine(arena, tyC, &tsp, &tsc)
            if ExprHandle.tag(thd) == ExprHandle.tagConst {
                let unf: u64 = Lean4EnvOps.unfoldConstVal(env, &arena, &lvls, thd)
                if unf == ExprHandle.invalid { break }
                tyC = Lean4EnvOps.mkApps(&arena, head: unf, tsp, from: 0, to: tsc)
            } else if ExprHandle.tag(thd) == ExprHandle.tagLam && tsc > 0 {
                let lb: u64 = arena.payloadB(thd)
                let red: u64 = ExprOps.instantiate1(&arena, body: lb, arg: tsp[0], tier: 1)
                tyC = Lean4EnvOps.mkApps(&arena, head: red, tsp, from: 1, to: tsc)
            } else { break }
        }
        tyC
    }
    private static fun inferLiteLamOrConst(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, _ extra: Span<u64>, hd: u64, sc: usize) -> u64 spec { effects no_recursion } {
        let tg: u32 = ExprHandle.tag(hd)
        if tg == ExprHandle.tagConst {
            let ci: u32 = env.lookup(arena.payloadA(hd) as u32)
            return ci != 0xFFFF_FFFF ? Lean4EnvOps.instConstBody(env, &arena, &lvls, ci: ci, cH: hd, body: env.typeOf(ci)) : ExprHandle.invalid
        }
        if tg == ExprHandle.tagProj { return Lean4LitOps.inferLiteProj(env, &arena, &lvls, lctx, extra, hd) }
        if tg == ExprHandle.tagLam && sc == 0 && ExprHandle.tag(arena.payloadB(hd)) == ExprHandle.tagConst {
            let bd: u64 = arena.payloadB(hd)
            let ci2: u32 = env.lookup(arena.payloadA(bd) as u32)
            if ci2 != 0xFFFF_FFFF {
                let domH: u64 = arena.payloadA(hd)
                let bty: u64 = Lean4EnvOps.instConstBody(env, &arena, &lvls, ci: ci2, cH: bd, body: env.typeOf(ci2))
                if bty != ExprHandle.invalid { return arena.mkForallE(tyH: domH, bodyH: bty, tier: 1) }
            }
        }
        ExprHandle.invalid
    }
    private static fun inferLiteHead(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, _ extra: Span<u64>, hd: u64, sc: usize) -> u64 spec { effects no_recursion } {
        let tg: u32 = ExprHandle.tag(hd)
        if tg == ExprHandle.tagBVar {
            let db = arena.payloadA(hd) as usize
            return db < extra.count ? extra[extra.count -% 1 -% db] : ExprHandle.invalid
        }
        if tg == ExprHandle.tagFVar { return lctx.lookupType(arena.payloadA(hd) as u32) }
        if tg == ExprHandle.tagSort {
            let nl: u32 = lvls.mkSucc(arena.payloadA(hd) as u32)
            return nl != LevelUtil.invalidId ? arena.mkSort(nl, tier: 1) : ExprHandle.invalid
        }
        if tg == ExprHandle.tagNatLit || tg == ExprHandle.tagStrLit {
            let nn: u32 = env.builtin(tg == ExprHandle.tagNatLit ? Lean4Const.biNat : 21)
            return nn != 0xFFFF_FFFF ? arena.mkConst(nameId: nn, levels: [], tier: 1) : ExprHandle.invalid
        }
        Lean4LitOps.inferLiteLamOrConst(env, &arena, &lvls, lctx, extra, hd: hd, sc: sc)
    }
    private static fun inferLiteAtom(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, _ extra: Span<u64>, _ e0: u64) -> u64 spec { effects no_recursion } {
        var sp = Span<u64>(stack: 64)
        var sc: usize = 0
        let hd: u64 = ExprHandle.tag(e0) == ExprHandle.tagApp ? Lean4EnvOps.collectSpine(arena, e0, &sp, &sc) : e0
        var ty: u64 = Lean4LitOps.inferLiteHead(env, &arena, &lvls, lctx, extra, hd: hd, sc: sc)
        for i in 0..sc {
            if ExprHandle.tag(ty) != ExprHandle.tagForallE { ty = Lean4LitOps.unfoldToForall(env, &arena, &lvls, ty) }
            if ExprHandle.tag(ty) != ExprHandle.tagForallE { return ExprHandle.invalid }
            let bodyH: u64 = arena.payloadB(ty)
            ty = ExprOps.instantiate1(&arena, body: bodyH, arg: sp[i], tier: 1)
        }
        ty
    }
    /// Lightweight non-recursive type inference used internally by `isDefEq` (proof irrelevance, `isK`, `η`) & `checkProjProps`.
    pub static fun inferLite(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, _ e0: u64) -> u64 spec { effects no_recursion } {
        if ExprHandle.tag(e0) != ExprHandle.tagForallE { return Lean4LitOps.inferLiteAtom(env, &arena, &lvls, lctx, [], e0) }
        var cur: u64 = e0
        var depth: u32 = 0
        var localTys = Span<u64>(stack: 32)
        while ExprHandle.tag(cur) == ExprHandle.tagForallE && depth < 32 limit 32 {
            localTys[depth as usize] = arena.payloadA(cur)
            depth +%= 1
            cur = arena.payloadB(cur)
        }
        let bTy: u64 = Lean4LitOps.inferLiteAtom(env, &arena, &lvls, lctx, localTys[0..(depth as usize)], cur)
        if bTy == ExprHandle.invalid || ExprHandle.tag(bTy) != ExprHandle.tagSort { return ExprHandle.invalid }
        let bl = arena.payloadA(bTy) as u32
        if lvls.isZero(bl) { return arena.mkSort(0, tier: 1) }
        var resL: u32 = bl
        var k = depth as usize
        while k > 0 limit 32 {
            k -%= 1
            let dTy2: u64 = Lean4LitOps.inferLiteAtom(env, &arena, &lvls, lctx, localTys[0..k], localTys[k])
            if dTy2 == ExprHandle.invalid || ExprHandle.tag(dTy2) != ExprHandle.tagSort { return ExprHandle.invalid }
            resL = lvls.mkIMax(arena.payloadA(dTy2) as u32, resL)
        }
        resL != LevelUtil.invalidId ? arena.mkSort(resL, tier: 1) : ExprHandle.invalid
    }
    private static fun natU64Of(_ raw: u64, _ nL: Span<u32>, _ nT: Span<u32>, _ nM: Span<u32>) -> u64? spec { effects no_alloc, no_recursion } {
        if (raw >> 63) != 0 { return raw & 0x7FFF_FFFF_FFFF_FFFF }
        BigNatPool.toU64(raw as u32, nL, nT, nM)
    }
    /// Returns `true` iff two `NatLit` `payloadA` values (either inline bit-63 `u64` or `BigNatPool` ID) are equal.
    pub static fun natLitEq(_ ra: u64, _ rb: u64, _ nL: Span<u32>, _ nT: Span<u32>, _ nM: Span<u32>) -> bool spec { effects no_alloc, no_recursion } {
        if ra == rb { return true }
        let ua = Lean4LitOps.natU64Of(ra, nL, nT, nM)
        let ub = Lean4LitOps.natU64Of(rb, nL, nT, nM)
        if ua != nil && ub != nil { return (ua ?? 0) == (ub ?? 0) }
        if (ra >> 63) != 0 || (rb >> 63) != 0 { return false }
        BigNatPool.beq(ra as u32, rb as u32, nL, nT, nM)
    }
    /// Returns `true` iff `NatLit` `payloadA` equals `0` (supports inline bit-63 `u64` & `BigNatPool` ID).
    pub static fun natLitIsZero(_ raw: u64, _ nL: Span<u32>, _ nT: Span<u32>, _ nM: Span<u32>) -> bool spec { effects no_alloc, no_recursion } {
        (raw >> 63) != 0 ? (raw & 0x7FFF_FFFF_FFFF_FFFF) == 0 : BigNatPool.limbCount(raw as u32, nL, nT, nM) == 0
    }
    /// Returns `pred(raw)` as a `NatLit` `payloadA` (ZERO `BigNatPool` allocations for all values `< 2^62`!).
    pub static fun natLitPred(_ raw: u64, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>) -> u64 spec { effects no_alloc, no_recursion } {
        if let v = Lean4LitOps.natU64Of(raw, nL, nT, nM) {
            return v == 0 ? 0xFFFF_FFFF : (0x8000_0000_0000_0000 | (v -% 1))
        }
        let one: u32 = BigNatPool.fromU64(1, &nL, &nT, &nM)
        let p: u32 = BigNatPool.sub(raw as u32, one, &nL, &nT, &nM)
        p == BigNatPool.invalidId ? 0xFFFF_FFFF : (p as u64)
    }
    /// Expands a kernel `NatLit` one step (`0 -> Nat.zero`, `n+1 -> Nat.succ n`) with zero `BigNatPool` allocs for `< 2^62`.
    pub static fun expandNatLit(_ env: KernelEnv, _ arena: inout ExprArena, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, litH: u64) -> u64 spec { effects no_recursion } {
        let raw: u64 = arena.payloadA(litH)
        if Lean4LitOps.natLitIsZero(raw, nL, nT, nM) {
            let zn: u32 = env.builtin(Lean4Const.biNatZero)
            return zn != 0xFFFF_FFFF ? arena.mkConst(nameId: zn, levels: [], tier: 1) : ExprHandle.invalid
        }
        let sn: u32 = env.builtin(Lean4Const.biNatSucc)
        if sn == 0xFFFF_FFFF { return ExprHandle.invalid }
        let predRaw: u64 = Lean4LitOps.natLitPred(raw, &nL, &nT, &nM)
        if predRaw == 0xFFFF_FFFF { return ExprHandle.invalid }
        let sConst: u64 = arena.mkConst(nameId: sn, levels: [], tier: 1)
        let pLit: u64 = arena.mkNatLit(predRaw, tier: 1)
        arena.mkApp(sConst, pLit, tier: 1)
    }
    private static fun evalSmallNatBit(s: usize, a: u64, b: u64) -> u64 spec { effects no_alloc, no_recursion } {
        if s == 16 { return a & b }
        if s == 17 { return a | b }
        if s == 18 { return a ^ b }
        if s == 19 { return (b < 62 && (a >> (62 -% b)) == 0) ? (a << b) : 0xFFFF_FFFF_FFFF_FFFF }
        if s == 20 { return b >= 64 ? 0 : (a >> b) }
        0xFFFF_FFFF_FFFF_FFFF
    }
    private static fun evalSmallNatDivMod(s: usize, a: u64, b: u64) -> u64 spec { effects no_alloc, no_recursion } {
        if s == 12 { return b == 0 ? 0 : (a / b) }
        if s == 13 { return b == 0 ? a : (a % b) }
        Lean4LitOps.evalSmallNatBit(s: s, a: a, b: b)
    }
    private static fun evalSmallNatBin(s: usize, a: u64, b: u64) -> u64 spec { effects no_alloc, no_recursion } {
        if a > 0x3FFF_FFFF_FFFF_FFFF || b > 0x3FFF_FFFF_FFFF_FFFF { return 0xFFFF_FFFF_FFFF_FFFF }
        if s == 7 { return a <= 0x3FFF_FFFF_FFFF_FFFF -% b ? (a +% b) : 0xFFFF_FFFF_FFFF_FFFF }
        if s == 8 { return a >= b ? (a -% b) : 0 }
        if s == 9 { return (a <= 0x7FFF_FFFF && b <= 0x7FFF_FFFF) ? (a *% b) : 0xFFFF_FFFF_FFFF_FFFF }
        Lean4LitOps.evalSmallNatDivMod(s: s, a: a, b: b)
    }
    private static fun toPoolId(_ raw: u64, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        (raw >> 63) != 0 ? BigNatPool.fromU64(raw & 0x7FFF_FFFF_FFFF_FFFF, &nL, &nT, &nM) : (raw as u32)
    }
    private static fun evalNatBin(s: usize, a: u32, b: u32, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        switch s {
            case 7 { BigNatPool.add(a, b, &nL, &nT, &nM) }
            case 8 { BigNatPool.sub(a, b, &nL, &nT, &nM) }
            case 9 { BigNatPool.mul(a, b, &nL, &nT, &nM) }
            case 10 { BigNatPool.pow(a, b, &nL, &nT, &nM) }
            case 11 { BigNatPool.gcd(a, b, &nL, &nT, &nM) }
            case 12 { BigNatPool.div(a, b, &nL, &nT, &nM) }
            case 13 { BigNatPool.mod(a, b, &nL, &nT, &nM) }
            case 16 { BigNatPool.land(a, b, &nL, &nT, &nM) }
            case 17 { BigNatPool.lor(a, b, &nL, &nT, &nM) }
            case 18 { BigNatPool.xor(a, b, &nL, &nT, &nM) }
            case 19 { BigNatPool.shiftLeft(a, b, &nL, &nT, &nM) }
            default { BigNatPool.shiftRight(a, b, &nL, &nT, &nM) }
        }
    }
    private static fun evalNatCmp(_ env: KernelEnv, _ arena: inout ExprArena, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, isBeq: bool, ra: u64, rb: u64) -> u64 spec { effects no_recursion } {
        let ua = Lean4LitOps.natU64Of(ra, nL, nT, nM)
        let ub = Lean4LitOps.natU64Of(rb, nL, nT, nM)
        let ok: bool = (ua != nil && ub != nil) ? (isBeq ? ((ua ?? 0) == (ub ?? 0)) : ((ua ?? 0) <= (ub ?? 0))) : (isBeq ? Lean4LitOps.natLitEq(ra, rb, nL, nT, nM) : BigNatPool.ble(Lean4LitOps.toPoolId(ra, &nL, &nT, &nM), Lean4LitOps.toPoolId(rb, &nL, &nT, &nM), nL, nT, nM))
        let bn: u32 = env.builtin(ok ? Lean4Const.biBoolTrue : Lean4Const.biBoolFalse)
        bn != 0xFFFF_FFFF ? arena.mkConst(nameId: bn, levels: [], tier: 1) : ExprHandle.invalid
    }
    /// Evaluates one of the 14 binary Lean 4.34 kernel `Nat.*` operations (`slots 7..20`) with inline fast-path!
    pub static fun evalNatOp(_ env: KernelEnv, _ arena: inout ExprArena, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, s: usize, ra: u64, rb: u64) -> u64 spec { effects no_recursion } {
        if s == Lean4Const.biNatBeq || s == Lean4Const.biNatBle {
            return Lean4LitOps.evalNatCmp(env, &arena, &nL, &nT, &nM, isBeq: s == Lean4Const.biNatBeq, ra: ra, rb: rb)
        }
        let ua = Lean4LitOps.natU64Of(ra, nL, nT, nM)
        let ub = Lean4LitOps.natU64Of(rb, nL, nT, nM)
        if ua != nil && ub != nil {
            let sv: u64 = Lean4LitOps.evalSmallNatBin(s: s, a: ua ?? 0, b: ub ?? 0)
            if sv != 0xFFFF_FFFF_FFFF_FFFF { return arena.mkNatLit(0x8000_0000_0000_0000 | sv, tier: 1) }
        }
        let a: u32 = Lean4LitOps.toPoolId(ra, &nL, &nT, &nM)
        let b: u32 = Lean4LitOps.toPoolId(rb, &nL, &nT, &nM)
        let rId: u32 = Lean4LitOps.evalNatBin(s: s, a: a, b: b, &nL, &nT, &nM)
        rId == BigNatPool.invalidId ? ExprHandle.invalid : arena.mkNatLit(rId as u64, tier: 1)
    }
    /// Returns `true` iff `e` is an application of one of the 14 binary Lean 4.34 built-in kernel `Nat.*` ops.
    pub static fun isBuiltinNatOpApp(_ env: KernelEnv, _ arena: ExprArena, _ e: u64) -> bool spec { effects no_alloc, no_recursion } {
        if ExprHandle.tag(e) != ExprHandle.tagApp { return false }
        var cur: u64 = e
        var argc: usize = 0
        while ExprHandle.tag(cur) == ExprHandle.tagApp && argc < 16 limit 16 {
            cur = arena.payloadA(cur)
            argc +%= 1
        }
        if argc < 2 || ExprHandle.tag(cur) != ExprHandle.tagConst { return false }
        let nId = arena.payloadA(cur) as u32
        for s in 7..21 { if nId == env.builtin(s) { return true } }
        false
    }
    private static fun tryReduceNatSucc(_ arena: inout ExprArena, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, cur: u64, arg0: u64, doDelta: bool, frames: inout Array<u64>) -> u64 spec { effects no_recursion } {
        if ExprHandle.tag(arg0) != ExprHandle.tagNatLit {
            if !doDelta { return ExprHandle.invalid }
            Lean4EnvOps.push3(&frames, cur, 0, 5)
            return arg0
        }
        let ra: u64 = arena.payloadA(arg0)
        if let v = Lean4LitOps.natU64Of(ra, nL, nT, nM) {
            if v < 0x3FFF_FFFF_FFFF_FFFF { return arena.mkNatLit(0x8000_0000_0000_0000 | (v +% 1), tier: 1) }
        }
        let aid: u32 = Lean4LitOps.toPoolId(ra, &nL, &nT, &nM)
        let r: u32 = BigNatPool.succ(aid, &nL, &nT, &nM)
        r == BigNatPool.invalidId ? ExprHandle.invalid : arena.mkNatLit(r as u64, tier: 1)
    }
    /// Reduces all 15 built-in Lean 4.34 kernel `Nat.*` ops (`callInfo = [nId, cur, argc, doDelta]`).
    pub static fun tryReduceNat(_ env: KernelEnv, _ arena: inout ExprArena, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ callInfo: Span<u64>, _ args: Span<u64>, frames: inout Array<u64>) -> u64 spec { effects no_recursion } {
        let nId = callInfo[0] as u32
        let cur: u64 = callInfo[1]
        let argc = callInfo[2] as usize
        if nId == env.builtin(Lean4Const.biNatSucc) && argc == 1 {
            return Lean4LitOps.tryReduceNatSucc(&arena, &nL, &nT, &nM, cur: cur, arg0: args[0], doDelta: callInfo[3] != 0, &frames)
        }
        if argc < 2 { return ExprHandle.invalid }
        for s in 7..21 {
            if nId == env.builtin(s) {
                if ExprHandle.tag(args[0]) != ExprHandle.tagNatLit {
                    Lean4EnvOps.push3(&frames, cur, 0, 5)
                    return args[0]
                }
                if ExprHandle.tag(args[1]) != ExprHandle.tagNatLit {
                    Lean4EnvOps.push3(&frames, cur, 1, 5)
                    return args[1]
                }
                let ra: u64 = arena.payloadA(args[0])
                let rb: u64 = arena.payloadA(args[1])
                let res: u64 = Lean4LitOps.evalNatOp(env, &arena, &nL, &nT, &nM, s: s, ra: ra, rb: rb)
                return res == ExprHandle.invalid ? ExprHandle.invalid : Lean4EnvOps.mkApps(&arena, head: res, args, from: 2, to: argc)
            }
        }
        ExprHandle.invalid
    }
    private static fun decodeUtf8CodePoints(_ arena: ExprArena, litH: u64, cps: inout Span<u32>, ncp: inout usize) -> bool spec { effects no_alloc, no_recursion } {
        let slen: usize = arena.strLen(litH)
        var i: usize = 0
        while i < slen && ncp < cps.count limit 2048 {
            let b0 = arena.strByteAt(litH, i) as u32
            if b0 < 0x80 { cps[ncp] = b0
                i +%= 1 }
            else if (b0 & 0xE0) == 0xC0 && i +% 1 < slen { cps[ncp] = ((b0 & 0x1F) << 6) | ((arena.strByteAt(litH, i +% 1) as u32) & 0x3F)
                i +%= 2 }
            else if (b0 & 0xF0) == 0xE0 && i +% 2 < slen { cps[ncp] = ((b0 & 0x0F) << 12) | (((arena.strByteAt(litH, i +% 1) as u32) & 0x3F) << 6) | ((arena.strByteAt(litH, i +% 2) as u32) & 0x3F)
                i +%= 3 }
            else if (b0 & 0xF8) == 0xF0 && i +% 3 < slen { cps[ncp] = ((b0 & 0x07) << 18) | (((arena.strByteAt(litH, i +% 1) as u32) & 0x3F) << 12) | (((arena.strByteAt(litH, i +% 2) as u32) & 0x3F) << 6) | ((arena.strByteAt(litH, i +% 3) as u32) & 0x3F)
                i +%= 4 }
            else { return false }
            ncp +%= 1
        }
        i == slen
    }
    /// Expands a UTF-8 `StrLit` to `String.ofList (List.cons (Char.ofNat c0) ... List.nil)`.
    pub static fun expandStrLit(_ env: KernelEnv, _ arena: inout ExprArena, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, litH: u64) -> u64 spec { effects no_recursion } {
        let ofListN: u32 = env.builtin(22)
        let charN: u32 = env.builtin(23)
        let charOfNatN: u32 = env.builtin(24)
        let listNilN: u32 = env.builtin(25)
        let listConsN: u32 = env.builtin(26)
        if ofListN == 0xFFFF_FFFF || charN == 0xFFFF_FFFF || charOfNatN == 0xFFFF_FFFF || listNilN == 0xFFFF_FFFF || listConsN == 0xFFFF_FFFF { return ExprHandle.invalid }
        var cps = Span<u32>(stack: 512)
        var ncp: usize = 0
        if !Lean4LitOps.decodeUtf8CodePoints(arena, litH: litH, &cps, &ncp) { return ExprHandle.invalid }
        let charC: u64 = arena.mkConst(nameId: charN, levels: [], tier: 1)
        let charOfNatC: u64 = arena.mkConst(nameId: charOfNatN, levels: [], tier: 1)
        let consC: u64 = arena.mkConst(nameId: listConsN, levels: [0], tier: 1)
        let consChar: u64 = arena.mkApp(consC, charC, tier: 1)
        let nilC: u64 = arena.mkConst(nameId: listNilN, levels: [0], tier: 1)
        var lst: u64 = arena.mkApp(nilC, charC, tier: 1)
        var k: usize = ncp
        while k > 0 limit 512 {
            k -%= 1
            let nLit: u64 = arena.mkNatLit(0x8000_0000_0000_0000 | (cps[k] as u64), tier: 1)
            let chE: u64 = arena.mkApp(charOfNatC, nLit, tier: 1)
            let c1: u64 = arena.mkApp(consChar, chE, tier: 1)
            lst = arena.mkApp(c1, lst, tier: 1)
        }
        let ofListC: u64 = arena.mkConst(nameId: ofListN, levels: [], tier: 1)
        arena.mkApp(ofListC, lst, tier: 1)
    }
}
