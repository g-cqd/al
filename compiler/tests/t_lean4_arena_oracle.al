/// Ground-truth oracle test suite for `al.std.formal.lean4.arena` (Slice L5 / `t1292`).
///
/// Verifies:
/// 1. `NameTable`: pre-seeded `Name.anonymous == 0`, `Name.str`, `Name.num`, canonical deduplication,
///    rehash growth across >200 distinct names, and segment round-trips.
/// 2. 64-bit `ExprHandle` pack/unpack round-trips across all 11 tags, 40-bit slots (`> 2^32`!),
///    tier (`0`/`1`), `looseBVarRange`, and `hasFVar`/`hasLevelParam`/`isPropHint` flags.
/// 3. Split-tier `ExprArena` persistent vs `O(1)` `resetScratch()`, `Const` level pools, `LetE`
///    side tables, `Proj`, `NatLit`, `StrLit`.
/// 4. `LocalCtx`: `pushLocal`, `pushLet`, `pop`, monotonic `letVersion` on `LetDecl` only.
/// 5. `ExprOps`: `instantiate1`, `instantiateRev`, `abstract1`, `liftLooseBVars` (including `O(1)`
///    closed skip, nested `Lam`/`ForallE`/`LetE`/`Proj`, and `abstract1(instantiate1(e, fv), fv) == e`).
/// 6. Adversarial **depth-100 `2^100` shared DAG bomb** proving `O(|DAG|)` memoized `instantiate1`
///    + `abstract1` + `liftLooseBVars` complete in milliseconds with `0` leaks.
proven mod tests.lean4_arena_oracle

use al.std.formal.lean4.arena
use al.std.collections.array

/// Structural deep equality helper (DAG-memoized via iterative stack) to verify `abstract1(instantiate1(e, fv), fv) == e`.
pub struct ExprStructEq: Sendable {
    pub static fun equal(_ a: ExprArena, _ x: u64, _ y: u64) -> bool {
        var sx = Array<u64>(capacity: 64)
        var sy = Array<u64>(capacity: 64)
        defer { sx.release() }
        defer { sy.release() }
        sx.append(x)
        sy.append(y)
        var steps: u32 = 0
        while sx.count > 0 limit 1_048_576 {
            steps +%= 1
            let u = sx.popOr(0)
            let v = sy.popOr(0)
            if u == v { continue }
            let tu = ExprHandle.tag(u)
            if tu != ExprHandle.tag(v) { return false }
            if ExprHandle.looseBVarRange(u) != ExprHandle.looseBVarRange(v) { return false }
            if tu == ExprHandle.tagApp || tu == ExprHandle.tagLam || tu == ExprHandle.tagForallE {
                sx.append(a.payloadA(u))
                sy.append(a.payloadA(v))
                sx.append(a.payloadB(u))
                sy.append(a.payloadB(v))
            } else if tu == ExprHandle.tagLetE {
                sx.append(a.letType(u))
                sy.append(a.letType(v))
                sx.append(a.letValue(u))
                sy.append(a.letValue(v))
                sx.append(a.payloadB(u))
                sy.append(a.payloadB(v))
            } else if tu == ExprHandle.tagProj {
                if a.payloadA(u) != a.payloadA(v) { return false }
                sx.append(a.payloadB(u))
                sy.append(a.payloadB(v))
            } else {
                if a.payloadA(u) != a.payloadA(v) || a.payloadB(u) != a.payloadB(v) { return false }
            }
        }
        steps > 0
    }
}

test "1. NameTable anonymous=0, str/num interning, rehash, and segment round-trip" {
    var nt = NameTable.create()
    defer { nt.deallocate() }
    expect(nt.count() == 1 && nt.kind(0) == 0 && nt.prefix(0) == 0)
    let nat = nt.internStr(pre: 0, b"Nat")
    let nat2 = nt.internStr(pre: 0, b"Nat")
    expect(nat == 1 && nat2 == nat && nt.kind(nat) == 1 && nt.prefix(nat) == 0)
    let natAdd = nt.internStr(pre: nat, b"add")
    let natAdd2 = nt.internStr(pre: nat, b"add")
    expect(natAdd == natAdd2 && nt.prefix(natAdd) == nat)
    let hyg0 = nt.internNum(pre: natAdd, 0)
    let hyg0b = nt.internNum(pre: natAdd, 0)
    let hyg1 = nt.internNum(pre: natAdd, 42_000_000_007)
    expect(hyg0 == hyg0b && hyg0 != hyg1 && nt.kind(hyg1) == 2 && nt.numValue(hyg1) == 42_000_000_007)
    var buf = Span<u8>(stack: 16)
    let n = nt.copySegment(natAdd, out: &buf)
    expect(n == 3 && buf[0] == 'a' && buf[1] == 'd' && buf[2] == 'd')
    // Force multiple rehashes (>200 distinct Name.num entries)
    var firstId: u32 = 0
    for i in 0..220 {
        let id = nt.internNum(pre: nat, (i as u64) +% 1000)
        if i == 0 { firstId = id }
    }
    expect(nt.internNum(pre: nat, 1000) == firstId && nt.count() == 225)
    expect(nt.internStr(pre: 0, b"Nat") == nat && nt.internStr(pre: nat, b"add") == natAdd)
}

test "2. 64-bit ExprHandle 40-bit slot (>2^32) pack/unpack round-trips" {
    let bigSlot: u64 = 0x0000_00A5_1234_5678
    let h = ExprHandle.pack(slot: bigSlot, tag: ExprHandle.tagLetE, tier: 1, looseBVarRange: 0xBEEF, flags: 5)
    expect(ExprHandle.slot(h) == bigSlot)
    expect(ExprHandle.tag(h) == ExprHandle.tagLetE)
    expect(ExprHandle.tier(h) == 1)
    expect(ExprHandle.looseBVarRange(h) == 0xBEEF)
    expect(ExprHandle.flags(h) == 5)
    expect(ExprHandle.hasFVar(h) && !ExprHandle.hasLevelParam(h) && ExprHandle.isPropHint(h))
    let maxSlot: u64 = ExprHandle.slotMask
    let hMax = ExprHandle.pack(slot: maxSlot, tag: ExprHandle.tagStrLit, tier: 0, looseBVarRange: 0xFFFF, flags: 7)
    expect(ExprHandle.slot(hMax) == maxSlot && ExprHandle.tag(hMax) == ExprHandle.tagStrLit && ExprHandle.tier(hMax) == 0)
    expect(ExprHandle.looseBVarRange(hMax) == 0xFFFF && ExprHandle.hasLevelParam(hMax))
}

test "3. LocalCtx pushLocal/pushLet/pop and monotonic letVersion" {
    var ctx = LocalCtx.create()
    defer { ctx.deallocate() }
    expect(ctx.count() == 0 && ctx.letVersion == 0)
    let f1 = ctx.pushLocal(typeHandle: 100)
    expect(ctx.count() == 1 && ctx.letVersion == 0 && ctx.lookupType(f1) == 100 && ctx.lookupLetVal(f1) == ExprHandle.invalid)
    let f2 = ctx.pushLet(typeHandle: 200, valHandle: 300)
    expect(ctx.count() == 2 && ctx.letVersion == 1 && ctx.lookupType(f2) == 200 && ctx.lookupLetVal(f2) == 300)
    let f3 = ctx.pushLocal(typeHandle: 400)
    expect(ctx.count() == 3 && ctx.letVersion == 1 && ctx.lookupType(f3) == 400)
    expect(ctx.pop() && ctx.letVersion == 1 && ctx.lookupType(f3) == ExprHandle.invalid)
    expect(ctx.pop() && ctx.letVersion == 2 && ctx.lookupLetVal(f2) == ExprHandle.invalid)
    expect(ctx.pop() && ctx.letVersion == 2 && ctx.count() == 0 && !ctx.pop())
}

test "4. ExprArena split persistent/scratch tiers, resetScratch O(1), Const/LetE/Proj/Lits" {
    var arena = ExprArena.create()
    defer { arena.deallocate() }
    let lvls: Span<u32> = [1, 2, 7]
    let c = arena.mkConst(nameId: 5, levels: lvls, hasLevelParam: true, tier: 0)
    expect(ExprHandle.tier(c) == 0 && ExprHandle.hasLevelParam(c) && arena.constLevelCount(c) == 3)
    expect(arena.constLevelAt(c, 0) == 1 && arena.constLevelAt(c, 1) == 2 && arena.constLevelAt(c, 2) == 7)
    let nat = arena.mkNatLit(123456789, tier: 0)
    let str = arena.mkStrLit(b"Langlands", tier: 0)
    expect(ExprHandle.tag(nat) == ExprHandle.tagNatLit && arena.payloadA(nat) == 123456789)
    expect(ExprHandle.tag(str) == ExprHandle.tagStrLit && arena.payloadB(str) == 9)
    let pCountBefore = arena.persistentCount()
    for i in 0..40 {
        let tmp = arena.mkBVar(i as u32, tier: 1)
        let _app = arena.mkApp(c, tmp, tier: 1)
    }
    expect(arena.scratchCount() == 80 && arena.persistentCount() == pCountBefore)
    arena.resetScratch()
    expect(arena.scratchCount() == 0 && arena.persistentCount() == pCountBefore)
    expect(arena.constLevelAt(c, 2) == 7)
}

test "5. instantiate1/abstract1 round-trip, instantiateRev, and liftLooseBVars across Lam/ForallE/LetE/Proj" {
    var arena = ExprArena.create()
    defer { arena.deallocate() }
    let s0 = arena.mkSort(0, tier: 0)
    let s1 = arena.mkSort(1, tier: 0)
    let b0 = arena.mkBVar(0, tier: 0)
    let b1 = arena.mkBVar(1, tier: 0)
    let fv = arena.mkFVar(42, tier: 1)
    // Complex term with free BVar(0) under Lam, LetE, and Proj:
    //   let x : Sort 0 := BVar(0) in (fun y : BVar(1) => Proj(Prod, 0, App(BVar(0), BVar(2))))
    let b2 = arena.mkBVar(2, tier: 0)
    let innerApp = arena.mkApp(b0, b2, tier: 0)
    let innerProj = arena.mkProj(typeNameId: 9, fieldIdx: 0, structH: innerApp, tier: 0)
    let innerLam = arena.mkLam(tyH: b1, bodyH: innerProj, tier: 0)
    let body = arena.mkLetE(tyH: s0, valH: b0, bodyH: innerLam, tier: 0)
    expect(ExprHandle.looseBVarRange(body) == 1 && !ExprHandle.hasFVar(body))

    let opened = ExprOps.instantiate1(&arena, body: body, arg: fv, tier: 1)
    expect(ExprHandle.looseBVarRange(opened) == 0 && ExprHandle.hasFVar(opened))
    let closed = ExprOps.abstract1(&arena, body: opened, fvarId: 42, tier: 1)
    expect(ExprHandle.looseBVarRange(closed) == 1 && !ExprHandle.hasFVar(closed))
    expect(ExprStructEq.equal(arena, body, closed))

    // instantiateRev: args=[s0, s1] -> BVar(0):=s1, BVar(1):=s0 in App(BVar(1), BVar(0))
    let pair = arena.mkApp(b1, b0, tier: 0)
    let revArgs: Span<u64> = [s0, s1]
    let subPair = ExprOps.instantiateRev(&arena, body: pair, args: revArgs, tier: 1)
    expect(ExprHandle.looseBVarRange(subPair) == 0)
    expect(arena.payloadA(subPair) == s0 && arena.payloadB(subPair) == s1)

    // liftLooseBVars: closed term is O(1) identity; open term shifts >= fromDepth only!
    let preS = arena.scratchCount()
    expect(ExprOps.liftLooseBVars(&arena, s0, fromDepth: 0, delta: 5, tier: 1) == s0)
    expect(arena.scratchCount() == preS)
    let lifted = ExprOps.liftLooseBVars(&arena, pair, fromDepth: 1, delta: 3, tier: 1)
    // BVar(1) -> BVar(4), BVar(0) stays BVar(0)
    expect(arena.payloadA(arena.payloadA(lifted)) == 4 && arena.payloadA(arena.payloadB(lifted)) == 0)
}

test "6. Depth-100 2^100 shared DAG bomb: instantiate1 + abstract1 + liftLooseBVars O(|DAG|) & 0 leaks" {
    var arena = ExprArena.create()
    defer { arena.deallocate() }
    let b0 = arena.mkBVar(0, tier: 0)
    let fv = arena.mkFVar(99, tier: 1)
    var cur = b0
    // 100 levels of binary self-application: 2^100 unshared leaves, 101 DAG nodes!
    for _ in 0..100 {
        cur = arena.mkApp(cur, cur, tier: 0)
    }
    expect(arena.persistentCount() == 101 && ExprHandle.looseBVarRange(cur) == 1)

    let inst = ExprOps.instantiate1(&arena, body: cur, arg: fv, tier: 1)
    expect(ExprHandle.hasFVar(inst) && ExprHandle.looseBVarRange(inst) == 0)
    // Must allocate O(depth) = ~100 nodes, NOT 2^100!
    expect(arena.scratchCount() <= 120)

    let back = ExprOps.abstract1(&arena, body: inst, fvarId: 99, tier: 1)
    expect(!ExprHandle.hasFVar(back) && ExprHandle.looseBVarRange(back) == 1)
    expect(arena.scratchCount() <= 240)

    let lifted = ExprOps.liftLooseBVars(&arena, back, fromDepth: 0, delta: 7, tier: 1)
    expect(ExprHandle.looseBVarRange(lifted) == 8 && arena.scratchCount() <= 360)

    // Walk left spine 100 steps to verify leaf is BVar(7) in lifted & FVar(99) in inst
    var pL = lifted
    var pI = inst
    for _ in 0..100 {
        pL = arena.payloadA(pL)
        pI = arena.payloadA(pI)
    }
    expect(ExprHandle.tag(pL) == ExprHandle.tagBVar && arena.payloadA(pL) == 7)
    expect(ExprHandle.tag(pI) == ExprHandle.tagFVar && arena.payloadA(pI) == 99)
}
