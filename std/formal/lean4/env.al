/// `al.std.formal.lean4.env` — Lean 4.34 Kernel Environment, `letVersion`-Keyed DefEq Cache,
/// & Non-Recursive Expression/Level Utilities (`proven`, `no_recursion`, zero leaks).
///
/// ```al
/// var env = KernelEnv.create()
/// var arena = ExprArena.create()
/// var lvls = LevelArena(capacity: 32)
/// let pU = lvls.mkParam(1)
/// let l1 = lvls.mkSucc(0)
/// let sU = arena.mkSort(pU, hasLevelParam: true, tier: 0)
/// let inst = Lean4EnvOps.instExprLevels(&arena, &lvls, sU, [1], [l1])
/// let il = arena.payloadA(inst) as u32
/// expect(ExprHandle.tag(inst) == ExprHandle.tagSort && lvls.isEquiv(il, l1))
/// lvls.deallocate()
/// arena.deallocate()
/// env.deallocate()
/// ```
proven mod al.std.formal.lean4.env

use al.std.collections.array
use al.std.formal.lean4.arena
use al.std.formal.lean4.bignat
use al.std.formal.lean4.levels

/// Constant kinds, reducibility hints, inductive flags, and built-in slots for [[KernelEnv]].
pub struct Lean4Const: Sendable {
    pub static let kindAxiom: u8 = 0
    pub static let kindDef: u8 = 1
    pub static let kindThm: u8 = 2
    pub static let kindOpaque: u8 = 3
    pub static let kindQuot: u8 = 4
    pub static let kindInduct: u8 = 5
    pub static let kindCtor: u8 = 6
    pub static let kindRec: u8 = 7
    pub static let hintOpaque: u8 = 0
    pub static let hintAbbrev: u8 = 1
    pub static let hintRegular: u8 = 2
    pub static let flagIsK: u32 = 1
    pub static let flagIsProp: u32 = 2
    pub static let flagIsRec: u32 = 4
    pub static let flagIsStruct: u32 = 8
    pub static let biNat: usize = 0
    pub static let biNatZero: usize = 1
    pub static let biNatSucc: usize = 2
    pub static let biBoolTrue: usize = 3
    pub static let biBoolFalse: usize = 4
    pub static let biQuotLift: usize = 5
    pub static let biQuotMk: usize = 6
    pub static let biNatAdd: usize = 7
    pub static let biNatSub: usize = 8
    pub static let biNatMul: usize = 9
    pub static let biNatPow: usize = 10
    pub static let biNatGcd: usize = 11
    pub static let biNatDiv: usize = 12
    pub static let biNatMod: usize = 13
    pub static let biNatBeq: usize = 14
    pub static let biNatBle: usize = 15
    pub static let biNatLand: usize = 16
    pub static let biNatLor: usize = 17
    pub static let biNatXor: usize = 18
    pub static let biNatShl: usize = 19
    pub static let biNatShr: usize = 20
}

/// `letVersion`-keyed DefEq cache preventing cross-`LetDecl` cache poisoning (`0` leaks).
pub linear struct DefEqCache: Releasable {
    var entries: Array<u64>
    var mask: usize
    /// Creates a power-of-two capacity DefEq cache.
    pub static fun create(cap: usize = 512) -> DefEqCache {
        var c = DefEqCache(entries: Array<u64>(capacity: cap *% 3), mask: cap -% 1)
        for _ in 0..(cap *% 3) { c.entries.append(ExprHandle.invalid) }
        c
    }
    private fun baseSlot(_ a: u64, _ b: u64, _ v: u64) -> usize spec { effects no_alloc, no_recursion } {
        let h: u64 = (a *% 0x9E37_79B9_7F4A_7C15) ^ (b *% 0xBF58_476D_1CE4_E5B9) ^ (v *% 0x94D0_49BB_1331_11EB)
        (((h ^ (h >> 32)) as usize) & self.mask) *% 3
    }
    /// Returns `true` iff `(a, b)` was cached under the exact same `letVer`.
    pub fun contains(_ a: u64, _ b: u64, letVer: u64) -> bool spec { effects no_alloc, no_recursion } {
        let s: usize = self.baseSlot(a, b, letVer)
        self.entries.get(s) == a && self.entries.get(s +% 1) == b && self.entries.get(s +% 2) == letVer
    }
    /// Inserts a verified DefEq pair `(a, b)` keyed by `letVer`.
    pub mutating fun insert(_ a: u64, _ b: u64, letVer: u64) {
        let s: usize = self.baseSlot(a, b, letVer)
        self.entries.set(s, a)
        self.entries.set(s +% 1, b)
        self.entries.set(s +% 2, letVer)
    }
    pub consuming fun deallocate() { self.entries.release() }
    pub consuming fun release() { self.deallocate() }
}

/// Decoupled Lean 4.34 kernel constant environment (stride-6 SoA, O(1) lookup by `NameId`, `0` leaks).
pub linear struct KernelEnv: Releasable {
    var nameToIdx: Array<u32>
    var consts: Array<u64>
    var lvlParams: Array<u32>
    var rules: Array<u64>
    var builtins: Array<u32>
    /// Creates an empty `KernelEnv`.
    pub static fun create() -> KernelEnv {
        var e = KernelEnv(nameToIdx: Array<u32>(capacity: 64), consts: Array<u64>(capacity: 384), lvlParams: Array<u32>(capacity: 64), rules: Array<u64>(capacity: 96), builtins: Array<u32>(capacity: 24))
        for _ in 0..24 { e.builtins.append(0xFFFF_FFFF) }
        e
    }
    pub mutating fun setBuiltin(slot: usize, nameId: u32) { if slot < self.builtins.count { self.builtins.set(slot, nameId) } }
    pub fun builtin(_ slot: usize) -> u32 spec { effects no_alloc, no_recursion } { slot < self.builtins.count ? self.builtins.get(slot) : 0xFFFF_FFFF }
    pub fun lookup(_ nameId: u32) -> u32 spec { effects no_alloc, no_recursion } { (nameId as usize) < self.nameToIdx.count ? self.nameToIdx.get(nameId as usize) : 0xFFFF_FFFF }
    private fun word(_ ci: u32, _ off: usize) -> u64 spec { effects no_alloc, no_recursion } { self.consts.get((ci as usize) *% 6 +% off) }
    pub fun kindOf(_ ci: u32) -> u8 spec { effects no_alloc, no_recursion } { (self.word(ci, 0) & 0xFF) as u8 }
    pub fun hintKindOf(_ ci: u32) -> u8 spec { effects no_alloc, no_recursion } { ((self.word(ci, 0) >> 8) & 0xFF) as u8 }
    pub fun flagsOf(_ ci: u32) -> u32 spec { effects no_alloc, no_recursion } { ((self.word(ci, 0) >> 16) & 0xFFFF) as u32 }
    pub fun hintHeightOf(_ ci: u32) -> u32 spec { effects no_alloc, no_recursion } { ((self.word(ci, 0) >> 32) & 0xFFFF_FFFF) as u32 }
    pub fun typeOf(_ ci: u32) -> u64 spec { effects no_alloc, no_recursion } { self.word(ci, 1) }
    pub fun valOf(_ ci: u32) -> u64 spec { effects no_alloc, no_recursion } { self.word(ci, 2) }
    pub fun numParamsOf(_ ci: u32) -> u32 spec { effects no_alloc, no_recursion } { (self.word(ci, 3) & 0xFFFF) as u32 }
    pub fun numIndicesOf(_ ci: u32) -> u32 spec { effects no_alloc, no_recursion } { ((self.word(ci, 3) >> 16) & 0xFFFF) as u32 }
    pub fun numFieldsOf(_ ci: u32) -> u32 spec { effects no_alloc, no_recursion } { ((self.word(ci, 3) >> 32) & 0xFFFF) as u32 }
    pub fun lvlParamCount(_ ci: u32) -> usize spec { effects no_alloc, no_recursion } { ((self.word(ci, 3) >> 48) & 0xFFFF) as usize }
    pub fun numMotivesOf(_ ci: u32) -> u32 spec { effects no_alloc, no_recursion } { (self.word(ci, 4) & 0xFFFF) as u32 }
    pub fun numMinorsOf(_ ci: u32) -> u32 spec { effects no_alloc, no_recursion } { ((self.word(ci, 4) >> 16) & 0xFFFF) as u32 }
    pub fun extraNameOf(_ ci: u32) -> u32 spec { effects no_alloc, no_recursion } { ((self.word(ci, 4) >> 32) & 0xFFFF_FFFF) as u32 }
    pub fun lvlParamAt(_ ci: u32, _ k: usize) -> u32 spec { effects no_alloc, no_recursion } { self.lvlParams.get(((self.word(ci, 5) & 0xFFFF_FFFF) as usize) +% k) }
    pub fun ruleCount(_ ci: u32) -> usize spec { effects no_alloc, no_recursion } { ((self.word(ci, 5) >> 48) & 0xFFFF) as usize }
    pub fun ruleCtor(_ ci: u32, _ k: usize) -> u32 spec { effects no_alloc, no_recursion } { (self.rules.get(((((self.word(ci, 5) >> 32) & 0xFFFF) as usize) +% k) *% 2) & 0xFFFF_FFFF) as u32 }
    pub fun ruleFields(_ ci: u32, _ k: usize) -> u32 spec { effects no_alloc, no_recursion } { ((self.rules.get(((((self.word(ci, 5) >> 32) & 0xFFFF) as usize) +% k) *% 2) >> 32) & 0xFFFF_FFFF) as u32 }
    pub fun ruleRhsAt(_ ci: u32, _ k: usize) -> u64 spec { effects no_alloc, no_recursion } { self.rules.get(((((self.word(ci, 5) >> 32) & 0xFFFF) as usize) +% k) *% 2 +% 1) }
    /// Adds a constant declaration; enforces `Theorem` & `Opaque` NEVER store an unfoldable value.
    pub mutating fun addConst(nameId: u32, kind: u8, typeH: u64, valH: u64, lvlParamsIn: Span<u32>, hintKind: u8, hintHeight: u32, flags: u32, metaAIn: u64, metaBIn: u64) -> u32 {
        while self.nameToIdx.count <= (nameId as usize) limit 4_194_304 { self.nameToIdx.append(0xFFFF_FFFF) }
        let ci = (self.consts.count / 6) as u32
        let lOff: u64 = self.lvlParams.count & 0xFFFF_FFFF
        for i in 0..lvlParamsIn.count { self.lvlParams.append(lvlParamsIn[i]) }
        self.nameToIdx.set(nameId as usize, ci)
        let k64: u64 = kind
        let hk64: u64 = hintKind
        let fl64: u64 = flags & 0xFFFF
        let hh64: u64 = hintHeight
        self.consts.append(k64 | (hk64 << 8) | (fl64 << 16) | (hh64 << 32))
        self.consts.append(typeH)
        self.consts.append(kind == Lean4Const.kindDef ? valH : ExprHandle.invalid)
        self.consts.append((metaAIn & 0x0000_FFFF_FFFF_FFFF) | ((lvlParamsIn.count & 0xFFFF) << 48))
        self.consts.append(metaBIn)
        self.consts.append(lOff | (((self.rules.count / 2) & 0xFFFF) << 32))
        ci
    }
    /// Updates inductive `indCi` flags and primary constructor `ctor0Name` after constructors are checked.
    pub mutating fun setIndMeta(indCi: u32, ctor0Name: u32, flags: u32) {
        let i0: usize = (indCi as usize) *% 6
        let w0: u64 = self.consts.get(i0)
        let fl64: u64 = flags & 0xFFFF
        self.consts.set(i0, (w0 & 0xFFFF_FFFF_0000_FFFF) | (fl64 << 16))
        let i4: usize = i0 +% 4
        let w4: u64 = self.consts.get(i4)
        let c64: u64 = ctor0Name
        self.consts.set(i4, (w4 & 0x0000_0000_FFFF_FFFF) | (c64 << 32))
    }
    /// Appends a recursor computation rule to the most recently added `Rec` constant `recCi`.
    pub mutating fun addRecRule(recCi: u32, ctorName: u32, nFields: u32, rhs: u64) {
        let c64: u64 = ctorName
        let f64: u64 = nFields
        self.rules.append(c64 | (f64 << 32))
        self.rules.append(rhs)
        let idx: usize = (recCi as usize) *% 6 +% 5
        let cur: u64 = self.consts.get(idx)
        self.consts.set(idx, (cur & 0x0000_FFFF_FFFF_FFFF) | ((((cur >> 48) & 0xFFFF) +% 1) << 48))
    }
    /// Packs `(numParams, numIndices, numFields)` into `metaA`.
    pub static fun packMetaA(nParams: u32, nIndices: u32, nFields: u32) -> u64 spec { effects no_alloc, no_recursion } {
        let p: u64 = nParams & 0xFFFF
        let ix: u64 = nIndices & 0xFFFF
        let f: u64 = nFields & 0xFFFF
        p | (ix << 16) | (f << 32)
    }
    /// Packs `(numMotives, numMinors, extraName)` into `metaB`.
    pub static fun packMetaB(nMotives: u32, nMinors: u32, extraName: u32) -> u64 spec { effects no_alloc, no_recursion } {
        let m: u64 = nMotives & 0xFFFF
        let mi: u64 = nMinors & 0xFFFF
        let ex: u64 = extraName
        m | (mi << 16) | (ex << 32)
    }
    pub consuming fun deallocate() {
        self.nameToIdx.release()
        self.consts.release()
        self.lvlParams.release()
        self.rules.release()
        self.builtins.release()
    }
    pub consuming fun release() { self.deallocate() }
}

/// Shared non-recursive spine, universe-level instantiation, and lightweight inference ops.
pub struct Lean4EnvOps: Sendable {
    /// Pushes a 3-word frame `(a, b, tag)` onto a flat `Array<u64>` worklist.
    pub static fun push3(stk: inout Array<u64>, _ a: u64, _ b: u64, _ k: u64) spec { effects no_recursion } {
        stk.append(a)
        stk.append(b)
        stk.append(k)
    }
    /// Rebuilds left-associated `App` spine `head args[from..to]` in scratch tier `1`.
    pub static fun mkApps(_ arena: inout ExprArena, head: u64, _ args: Span<u64>, from: usize, to: usize) -> u64 spec { effects no_recursion } {
        var cur: u64 = head
        for i in from..to { cur = arena.mkApp(cur, args[i], tier: 1) }
        cur
    }
    /// Unwinds left-associated `App` spine into `out[0..argc]` (left-to-right order) and returns head.
    pub static fun collectSpine(_ arena: ExprArena, _ e0: u64, out: inout Span<u64>, argc: inout usize) -> u64 spec { effects no_alloc, no_recursion } {
        var cur: u64 = e0
        var n: usize = 0
        while ExprHandle.tag(cur) == ExprHandle.tagApp && n < out.count limit 256 {
            out[n] = arena.payloadB(cur)
            cur = arena.payloadA(cur)
            n +%= 1
        }
        for i in 0..(n / 2) {
            let tmp: u64 = out[i]
            out[i] = out[n -% 1 -% i]
            out[n -% 1 -% i] = tmp
        }
        argc = n
        cur
    }
    private static fun mKey(_ e: u64) -> u64 spec { effects no_alloc, no_recursion } {
        let t: u64 = ExprHandle.tier(e)
        ExprHandle.slot(e) ^ (t << 40)
    }
    private static fun instLeaf(_ arena: inout ExprArena, _ lvls: inout LevelArena, e: u64, _ pN: Span<u32>, _ act: Span<u32>) -> u64 spec { effects no_recursion } {
        let pa: u64 = arena.payloadA(e)
        if ExprHandle.tag(e) == ExprHandle.tagSort {
            let nl: u32 = lvls.instParams(pa as u32, paramNames: pN, actualLevels: act)
            if nl == LevelUtil.invalidId { return ExprHandle.invalid }
            let hp: bool = !lvls.allParamsBound(nl, paramNames: [])
            return arena.mkSort(nl, hasLevelParam: hp, tier: 1)
        }
        if ExprHandle.tag(e) != ExprHandle.tagConst { return e }
        let n: usize = arena.constLevelCount(e)
        var outL = Span<u32>(stack: 16)
        var hasP = false
        for i in 0..n {
            if i >= 16 { return ExprHandle.invalid }
            let lv: u32 = arena.constLevelAt(e, i)
            outL[i] = lvls.instParams(lv, paramNames: pN, actualLevels: act)
            if outL[i] == LevelUtil.invalidId { return ExprHandle.invalid }
            if !lvls.allParamsBound(outL[i], paramNames: []) { hasP = true }
        }
        arena.mkConst(nameId: pa as u32, levels: outL[0..n], hasLevelParam: hasP, tier: 1)
    }
    private static fun instRebuild(_ arena: inout ExprArena, e: u64) -> u64 spec { effects no_recursion } {
        let tg: u32 = ExprHandle.tag(e)
        if tg == ExprHandle.tagLetE {
            let c0: u64 = arena.memoGet(Lean4EnvOps.mKey(arena.letType(e)))
            let c1: u64 = arena.memoGet(Lean4EnvOps.mKey(arena.letValue(e)))
            let c2: u64 = arena.memoGet(Lean4EnvOps.mKey(arena.payloadB(e)))
            return arena.mkLetE(tyH: c0, valH: c1, bodyH: c2, tier: 1)
        }
        if tg == ExprHandle.tagProj {
            let pa: u64 = arena.payloadA(e)
            let cs: u64 = arena.memoGet(Lean4EnvOps.mKey(arena.payloadB(e)))
            return arena.mkProj(typeNameId: (pa & 0xFFFF_FFFF) as u32, fieldIdx: (pa >> 32) as u32, structH: cs, tier: 1)
        }
        let c0: u64 = arena.memoGet(Lean4EnvOps.mKey(arena.payloadA(e)))
        let c1: u64 = arena.memoGet(Lean4EnvOps.mKey(arena.payloadB(e)))
        tg == ExprHandle.tagApp ? arena.mkApp(c0, c1, tier: 1) : (tg == ExprHandle.tagLam ? arena.mkLam(tyH: c0, bodyH: c1, tier: 1) : arena.mkForallE(tyH: c0, bodyH: c1, tier: 1))
    }
    private static fun instStepNode(_ arena: inout ExprArena, _ lvls: inout LevelArena, e: u64, _ pN: Span<u32>, _ act: Span<u32>, stk: inout Array<u64>, used: inout usize) spec { effects no_recursion } {
        let mk: u64 = Lean4EnvOps.mKey(e)
        if !ExprHandle.hasLevelParam(e) {
            used +%= 1
            arena.memoPut(mk, e, used: used)
            return
        }
        let tg: u32 = ExprHandle.tag(e)
        if tg == ExprHandle.tagApp || tg == ExprHandle.tagLam || tg == ExprHandle.tagForallE || tg == ExprHandle.tagLetE || tg == ExprHandle.tagProj {
            Lean4EnvOps.push3(&stk, e, 0, 1)
            Lean4EnvOps.push3(&stk, arena.payloadB(e), 0, 0)
            if tg == ExprHandle.tagLetE {
                Lean4EnvOps.push3(&stk, arena.letValue(e), 0, 0)
                Lean4EnvOps.push3(&stk, arena.letType(e), 0, 0)
            } else if tg != ExprHandle.tagProj {
                Lean4EnvOps.push3(&stk, arena.payloadA(e), 0, 0)
            }
            return
        }
        let leaf: u64 = Lean4EnvOps.instLeaf(&arena, &lvls, e, pN, act)
        used +%= 1
        arena.memoPut(mk, leaf, used: used)
    }
    /// Iterative universe-level parameter instantiation over an `ExprHandle` (`no_recursion`).
    pub static fun instExprLevels(_ arena: inout ExprArena, _ lvls: inout LevelArena, _ root: u64, _ pN: Span<u32>, _ act: Span<u32>) -> u64 spec { effects no_recursion } {
        if pN.count == 0 || !ExprHandle.hasLevelParam(root) { return root }
        arena.beginMemoPass()
        var stk = Array<u64>(capacity: 96)
        defer { stk.release() }
        Lean4EnvOps.push3(&stk, root, 0, 0)
        var used: usize = 0
        while stk.count >= 3 limit 65_536 {
            let ph: u64 = stk.popOr(0)
            _ = stk.popOr(0)
            let e: u64 = stk.popOr(root)
            let mk: u64 = Lean4EnvOps.mKey(e)
            if ph == 1 {
                let reb: u64 = Lean4EnvOps.instRebuild(&arena, e)
                used +%= 1
                arena.memoPut(mk, reb, used: used)
            } else if arena.memoGet(mk) == ExprHandle.invalid {
                Lean4EnvOps.instStepNode(&arena, &lvls, e, pN, act, &stk, &used)
            }
        }
        let ans: u64 = arena.memoGet(Lean4EnvOps.mKey(root))
        ans != ExprHandle.invalid ? ans : root
    }
    /// Instantiates universe level parameters of constant `ci` onto `body` using `cH`'s levels.
    pub static fun instConstBody(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, ci: u32, cH: u64, body: u64) -> u64 spec { effects no_recursion } {
        let nP: usize = env.lvlParamCount(ci)
        if nP != arena.constLevelCount(cH) { return ExprHandle.invalid }
        if nP == 0 { return body }
        var pN = Span<u32>(stack: 16)
        var act = Span<u32>(stack: 16)
        for i in 0..nP { pN[i] = env.lvlParamAt(ci, i) }
        for i in 0..nP { act[i] = arena.constLevelAt(cH, i) }
        Lean4EnvOps.instExprLevels(&arena, &lvls, body, pN[0..nP], act[0..nP])
    }
    /// Unfolds `Def` constant `cH` once (strictly returns `invalid` on `Thm` and `Opaque` decls).
    pub static fun unfoldConstVal(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, cH: u64) -> u64 spec { effects no_recursion } {
        let ci: u32 = env.lookup(arena.payloadA(cH) as u32)
        if ci == 0xFFFF_FFFF || env.kindOf(ci) != Lean4Const.kindDef { return ExprHandle.invalid }
        let val: u64 = env.valOf(ci)
        val == ExprHandle.invalid ? ExprHandle.invalid : Lean4EnvOps.instConstBody(env, &arena, &lvls, ci: ci, cH: cH, body: val)
    }
    /// Lightweight non-recursive type inference used internally by `isDefEq` (proof irrelevance, `isK`, `η`).
    pub static fun inferLite(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, _ e0: u64) -> u64 spec { effects no_recursion } {
        var sp = Span<u64>(stack: 64)
        var sc: usize = 0
        let hd: u64 = ExprHandle.tag(e0) == ExprHandle.tagApp ? Lean4EnvOps.collectSpine(arena, e0, &sp, &sc) : e0
        let tg: u32 = ExprHandle.tag(hd)
        var ty: u64 = ExprHandle.invalid
        if tg == ExprHandle.tagFVar { ty = lctx.lookupType(arena.payloadA(hd) as u32) }
        else if tg == ExprHandle.tagSort {
            let nl: u32 = lvls.mkSucc(arena.payloadA(hd) as u32)
            ty = nl != LevelUtil.invalidId ? arena.mkSort(nl, tier: 1) : ExprHandle.invalid
        } else if tg == ExprHandle.tagNatLit {
            let nn: u32 = env.builtin(Lean4Const.biNat)
            ty = nn != 0xFFFF_FFFF ? arena.mkConst(nameId: nn, levels: [], tier: 1) : ExprHandle.invalid
        } else if tg == ExprHandle.tagConst {
            let ci: u32 = env.lookup(arena.payloadA(hd) as u32)
            if ci != 0xFFFF_FFFF { ty = Lean4EnvOps.instConstBody(env, &arena, &lvls, ci: ci, cH: hd, body: env.typeOf(ci)) }
        }
        for i in 0..sc {
            if ExprHandle.tag(ty) != ExprHandle.tagForallE { return ExprHandle.invalid }
            let bodyH: u64 = arena.payloadB(ty)
            ty = ExprOps.instantiate1(&arena, body: bodyH, arg: sp[i], tier: 1)
        }
        ty
    }
    /// Expands a kernel `NatLit` one step (`0 -> Nat.zero`, `n+1 -> Nat.succ n`).
    pub static fun expandNatLit(
        _ env: KernelEnv, _ arena: inout ExprArena,
        nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, litH: u64
    ) -> u64 spec { effects no_recursion } {
        let id = arena.payloadA(litH) as u32
        if BigNatPool.limbCount(id, nL, nT, nM) == 0 {
            let zn: u32 = env.builtin(Lean4Const.biNatZero)
            return zn != 0xFFFF_FFFF ? arena.mkConst(nameId: zn, levels: [], tier: 1) : ExprHandle.invalid
        }
        let one: u32 = BigNatPool.fromU64(1, &nL, &nT, &nM)
        let pred: u32 = BigNatPool.sub(id, one, &nL, &nT, &nM)
        let sn: u32 = env.builtin(Lean4Const.biNatSucc)
        if pred == BigNatPool.invalidId || sn == 0xFFFF_FFFF { return ExprHandle.invalid }
        let pred64: u64 = pred
        let sConst: u64 = arena.mkConst(nameId: sn, levels: [], tier: 1)
        let pLit: u64 = arena.mkNatLit(pred64, tier: 1)
        arena.mkApp(sConst, pLit, tier: 1)
    }
    /// Evaluates one of the 14 binary Lean 4.34 kernel `Nat.*` operations (`slots 7..20`).
    pub static fun evalNatOp(
        _ env: KernelEnv, _ arena: inout ExprArena,
        nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, s: usize, a: u32, b: u32
    ) -> u64 spec { effects no_recursion } {
        if s == Lean4Const.biNatBeq || s == Lean4Const.biNatBle {
            let ok: bool = s == Lean4Const.biNatBeq ? BigNatPool.beq(a, b, nL, nT, nM) : BigNatPool.ble(a, b, nL, nT, nM)
            let bn: u32 = env.builtin(ok ? Lean4Const.biBoolTrue : Lean4Const.biBoolFalse)
            return bn != 0xFFFF_FFFF ? arena.mkConst(nameId: bn, levels: [], tier: 1) : ExprHandle.invalid
        }
        let rId: u32 = switch s {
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
        if rId == BigNatPool.invalidId { return ExprHandle.invalid }
        let r64: u64 = rId
        arena.mkNatLit(r64, tier: 1)
    }
    /// Reduces all 15 built-in Lean 4.34 kernel `Nat.*` ops (pushing arg-reduction frames when needed).
    pub static fun tryReduceNat(
        _ env: KernelEnv, _ arena: inout ExprArena,
        nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>,
        nId: u32, cur: u64, _ args: Span<u64>, argc: usize, frames: inout Array<u64>
    ) -> u64 spec { effects no_recursion } {
        if nId == env.builtin(Lean4Const.biNatSucc) && argc == 1 {
            if ExprHandle.tag(args[0]) != ExprHandle.tagNatLit {
                Lean4EnvOps.push3(&frames, cur, 0, 5)
                return args[0]
            }
            let r: u32 = BigNatPool.succ(arena.payloadA(args[0]) as u32, &nL, &nT, &nM)
            if r == BigNatPool.invalidId { return ExprHandle.invalid }
            let r64: u64 = r
            return arena.mkNatLit(r64, tier: 1)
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
                let a0 = arena.payloadA(args[0]) as u32
                let b0 = arena.payloadA(args[1]) as u32
                let res: u64 = Lean4EnvOps.evalNatOp(env, &arena, &nL, &nT, &nM, s: s, a: a0, b: b0)
                return res == ExprHandle.invalid ? ExprHandle.invalid : Lean4EnvOps.mkApps(&arena, head: res, args, from: 2, to: argc)
            }
        }
        ExprHandle.invalid
    }
    private static fun registerTopBuiltin(env: inout KernelEnv, seg: Span<u8>, nid: u32, hasEq: inout bool) spec { effects no_recursion } {
        if seg == "Nat" { env.setBuiltin(slot: Lean4Const.biNat, nameId: nid) }
        else if seg == "String" { env.setBuiltin(slot: 21, nameId: nid) }
        else if seg == "Eq" { hasEq = true }
    }
    /// Registers Lean 4 well-known built-in `NameId`s (`Nat.*`, `Bool.*`, `Quot.*`, `String`, `Eq`) onto `env`.
    pub static fun registerBuiltinName(env: inout KernelEnv, _ names: NameTable, nid: u32, hasEq: inout bool) spec { effects no_recursion } {
        var b = Span<u8>(stack: 64)
        let seg: Span<u8> = b[0..names.copySegment(nid, &b)]
        let pre: u32 = names.prefix(nid)
        if pre == 0 {
            Lean4EnvOps.registerTopBuiltin(&env, seg: seg, nid: nid, &hasEq)
            return
        }
        if names.prefix(pre) != 0 { return }
        var pb = Span<u8>(stack: 64)
        let pseg: Span<u8> = pb[0..names.copySegment(pre, &pb)]
        if pseg == "Bool" { env.setBuiltin(slot: seg == "true" ? Lean4Const.biBoolTrue : (seg == "false" ? Lean4Const.biBoolFalse : 99), nameId: nid) }
        else if pseg == "Quot" { env.setBuiltin(slot: seg == "lift" ? Lean4Const.biQuotLift : (seg == "mk" ? Lean4Const.biQuotMk : 99), nameId: nid) }
        else if pseg == "Nat" { Lean4EnvOps.registerNatName(&env, seg: seg, nid: nid) }
    }
    private static fun registerNatName(env: inout KernelEnv, seg: Span<u8>, nid: u32) spec { effects no_recursion } {
        if seg == "zero" { env.setBuiltin(slot: Lean4Const.biNatZero, nameId: nid) }
        else if seg == "succ" { env.setBuiltin(slot: Lean4Const.biNatSucc, nameId: nid) }
        else if seg == "add" { env.setBuiltin(slot: Lean4Const.biNatAdd, nameId: nid) }
        else if seg == "sub" { env.setBuiltin(slot: Lean4Const.biNatSub, nameId: nid) }
        else if seg == "mul" { env.setBuiltin(slot: Lean4Const.biNatMul, nameId: nid) }
        else if seg == "pow" { env.setBuiltin(slot: Lean4Const.biNatPow, nameId: nid) }
        else if seg == "gcd" { env.setBuiltin(slot: Lean4Const.biNatGcd, nameId: nid) }
        else if seg == "div" { env.setBuiltin(slot: Lean4Const.biNatDiv, nameId: nid) }
        else if seg == "mod" { env.setBuiltin(slot: Lean4Const.biNatMod, nameId: nid) }
        else { Lean4EnvOps.registerNatBitName(&env, seg: seg, nid: nid) }
    }
    private static fun registerNatBitName(env: inout KernelEnv, seg: Span<u8>, nid: u32) spec { effects no_recursion } {
        if seg == "beq" { env.setBuiltin(slot: Lean4Const.biNatBeq, nameId: nid) }
        else if seg == "ble" { env.setBuiltin(slot: Lean4Const.biNatBle, nameId: nid) }
        else if seg == "land" { env.setBuiltin(slot: Lean4Const.biNatLand, nameId: nid) }
        else if seg == "lor" { env.setBuiltin(slot: Lean4Const.biNatLor, nameId: nid) }
        else if seg == "xor" { env.setBuiltin(slot: Lean4Const.biNatXor, nameId: nid) }
        else if seg == "shiftLeft" { env.setBuiltin(slot: Lean4Const.biNatShl, nameId: nid) }
        else if seg == "shiftRight" { env.setBuiltin(slot: Lean4Const.biNatShr, nameId: nid) }
    }
}
