/// Proved Lean 4.34 Universe Level Algebra (`al.std.formal.lean4.levels`).
///
/// Standalone zero-recursion, zero-GC hash-consed universe level arena (`LevelId = u32`, `NameId = u32`)
/// implementing Lean 4's normalizing constructors (`Zero`, `Succ`, `Max`, `IMax`, `Param`),
/// O(1) `isZero` / `isNotZero` via precomputed zero-valuation `offset`, complete iterative `IMax`-splitting
/// `isGe(l1, l2)` (splitting `Param` on BOTH `l1` AND `l2`), `isEquiv`, and checked `instParams`.
///
/// ```al
/// var arena = LevelArena(capacity: 64)
/// let u: u32 = arena.mkParam(1)
/// let v: u32 = arena.mkParam(2)
/// let uv: u32 = arena.mkMax(u, v)
/// let vu: u32 = arena.mkMax(v, u)
/// let iz: u32 = arena.mkIMax(u, 0)
/// let ok: bool = arena.isEquiv(uv, vu) && arena.isZero(iz)
/// arena.deallocate()
/// ok
/// ```
proven mod al.std.formal.lean4.levels

/// Kind tags for universe level nodes in [[LevelArena]].
pub struct LevelTag: Sendable {
    pub static let zero: u8 = 0
    pub static let succ: u8 = 1
    pub static let max: u8 = 2
    pub static let imax: u8 = 3
    pub static let param: u8 = 4
}

/// Pure static validation & hash helpers for Lean 4 universe levels (`no_alloc`, `no_recursion`).
pub struct LevelUtil: Sendable {
    pub static let invalidId: u32 = 0xFFFF_FFFF
    pub static let noParam: u32 = 0xFFFF_FFFF
    pub static fun hasDuplicateParams(_ paramNames: Span<u32>) -> bool spec { effects no_alloc, no_recursion } {
        let n: usize = paramNames.count
        for i in 0..n {
            for j in (i +% 1)..n { if paramNames[i] == paramNames[j] { return true } }
        }
        false
    }
    pub static fun hashNode(tag: u8, a: u32, b: u32) -> u64 spec { effects no_alloc, no_recursion } {
        var h: u64 = ((tag as u64) << 56) ^ ((a as u64) *% 0x9E37_79B9_7F4A_7C15) ^ ((b as u64) *% 0xBF58_476D_1CE4_E5B9)
        h = (h ^ (h >> 30)) *% 0xBF58_476D_1CE4_E5B9
        h = (h ^ (h >> 27)) *% 0x94D0_49BB_1331_11EB
        h ^ (h >> 31)
    }
    pub static fun tableSizeFor(_ cap: u32) -> usize spec { effects no_alloc, no_recursion } {
        var sz: usize = 32
        let want: usize = (cap as usize) *% 2
        while sz < want && sz < 8_388_608 limit 24 { sz = sz *% 2 }
        sz
    }
    pub static fun atomsDominate(
        aKeys: Span<u64>, aOffs: Span<u32>, aLen: usize,
        bKeys: Span<u64>, bOffs: Span<u32>, bLen: usize
    ) -> bool spec {
        effects no_alloc, no_recursion
        requires aLen <= aKeys.count && aLen <= aOffs.count && bLen <= bKeys.count && bLen <= bOffs.count
    } {
        for j in 0..bLen {
            let bk: u64 = bKeys[j]
            let bo: u32 = bOffs[j]
            var covered = false
            for i in 0..aLen {
                if (bk == 0 && aOffs[i] >= bo) || (bk != 0 && aKeys[i] == bk && aOffs[i] >= bo) { covered = true
                    break }
            }
            if !covered { return false }
        }
        true
    }
    pub static fun lookupParam(_ nameId: u32, _ paramNames: Span<u32>, _ actualLevels: Span<u32>) -> u32
    spec { effects no_alloc, no_recursion } {
        let n: usize = paramNames.count < actualLevels.count ? paramNames.count : actualLevels.count
        for i in 0..n { if paramNames[i] == nameId { return actualLevels[i] } }
        LevelUtil.invalidId
    }
}

/// Flat SoA hash-consed Lean 4 universe level arena (`LevelId 0` pre-seeded as `Level.zero`, `no_recursion`).
pub struct LevelArena {
    var tags: Span<u8>
    var argA: Span<u32>
    var argB: Span<u32>
    var offsets: Span<u32>
    var hashTab: Span<u32>
    pub var count: u32
    pub let capacity: u32
    let hashMask: usize

    /// Allocates a `LevelArena` with `LevelId 0` pre-seeded to `Level.zero`.
    pub init(capacity: u32 = 1024) {
        let cap: u32 = capacity < 16 ? 16 : (capacity > 4_194_304 ? 4_194_304 : capacity)
        let hSize: usize = LevelUtil.tableSizeFor(cap)
        var t = Span<u8>.allocate(count: cap as usize)
        var a = Span<u32>.allocate(count: cap as usize)
        var b = Span<u32>.allocate(count: cap as usize)
        var o = Span<u32>.allocate(count: cap as usize)
        var ht = Span<u32>.allocate(count: hSize)
        for i in 0..hSize { ht[i] = LevelUtil.invalidId }
        t[0] = LevelTag.zero
        a[0] = 0
        b[0] = 0
        o[0] = 0
        ht[(LevelUtil.hashNode(tag: LevelTag.zero, a: 0, b: 0) as usize) & (hSize -% 1)] = 0
        Self(tags: t, argA: a, argB: b, offsets: o, hashTab: ht, count: 1, capacity: cap, hashMask: hSize -% 1)
    }
    /// Frees all backing SoA slabs (`0` leaks).
    pub mutating fun deallocate() {
        self.tags.deallocate()
        self.argA.deallocate()
        self.argB.deallocate()
        self.offsets.deallocate()
        self.hashTab.deallocate()
        self.count = 0
    }
    pub fun isValid(_ l: u32) -> bool spec { effects no_alloc, no_recursion } { l < self.count }
    pub fun tagOf(_ l: u32) -> u8 spec { effects no_alloc, no_recursion } { l < self.count ? self.tags[l as usize] : 0xFF }
    pub fun leftOf(_ l: u32) -> u32 spec { effects no_alloc, no_recursion } { l < self.count ? self.argA[l as usize] : 0 }
    pub fun rightOf(_ l: u32) -> u32 spec { effects no_alloc, no_recursion } { l < self.count ? self.argB[l as usize] : 0 }
    pub fun offsetOf(_ l: u32) -> u32 spec { effects no_alloc, no_recursion } { l < self.count ? self.offsets[l as usize] : 0 }
    pub fun isZero(_ l: u32) -> bool spec { effects no_alloc, no_recursion } { l < self.count && self.tags[l as usize] == LevelTag.zero }
    pub fun isNotZero(_ l: u32) -> bool spec { effects no_alloc, no_recursion } { l < self.count && self.offsets[l as usize] > 0 }
    pub fun mkZero() -> u32 spec { effects no_alloc, no_recursion } { 0 }
    private mutating fun intern(tag: u8, a: u32, b: u32, off: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let mask: usize = self.hashMask
        var slot: usize = (LevelUtil.hashNode(tag: tag, a: a, b: b) as usize) & mask
        for _ in 0..(mask +% 1) {
            let cur: u32 = self.hashTab[slot]
            if cur == LevelUtil.invalidId {
                if self.count >= self.capacity { return LevelUtil.invalidId }
                let id: u32 = self.count
                let idx = id as usize
                self.tags[idx] = tag
                self.argA[idx] = a
                self.argB[idx] = b
                self.offsets[idx] = off
                self.hashTab[slot] = id
                self.count = id +% 1
                return id
            }
            let cIdx = cur as usize
            if self.tags[cIdx] == tag && self.argA[cIdx] == a && self.argB[cIdx] == b { return cur }
            slot = (slot +% 1) & mask
        }
        LevelUtil.invalidId
    }
    pub mutating fun mkParam(_ nameId: u32) -> u32 spec { effects no_alloc, no_recursion } { self.intern(tag: LevelTag.param, a: nameId, b: 0, off: 0) }
    pub mutating fun mkSucc(_ u: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if u >= self.count { return LevelUtil.invalidId }
        let off: u32 = self.offsets[u as usize]
        off >= 0x7FFF_FFFE ? LevelUtil.invalidId : self.intern(tag: LevelTag.succ, a: u, b: 0, off: off +% 1)
    }
    private mutating fun internMaxUnfactored(_ cu: u32, _ cv: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if cu == 0 { return cv }
        if cv == 0 || cu == cv { return cu }
        let ou: u32 = self.offsets[cu as usize]
        let ov: u32 = self.offsets[cv as usize]
        self.intern(tag: LevelTag.max, a: cu, b: cv, off: ou >= ov ? ou : ov)
    }
    private mutating fun mkMaxPair(_ u: u32, _ v: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if u == 0 { return v }
        if v == 0 || u == v { return u }
        var cu: u32 = u
        var cv: u32 = v
        var common: u32 = 0
        while self.tagOf(cu) == LevelTag.succ && self.tagOf(cv) == LevelTag.succ limit 1024 {
            cu = self.argA[cu as usize]
            cv = self.argA[cv as usize]
            common = common +% 1
        }
        var acc: u32 = self.internMaxUnfactored(cu, cv)
        for _ in 0..(common as usize) {
            if acc == LevelUtil.invalidId { return LevelUtil.invalidId }
            acc = self.mkSucc(acc)
        }
        acc
    }

    private static fun appendUniqueTerm(_ cur: u32, terms: inout Span<u32>, tLen: inout usize) -> bool spec { effects no_alloc, no_recursion } {
        for j in 0..tLen { if terms[j] == cur { return true } }
        if tLen >= 64 { return false }
        terms[tLen] = cur
        tLen = tLen +% 1
        true
    }
    /// Normalizing `Max(u, v)` (`max(0,u)=u`, `max(u,u)=u`, `max(succ u, succ v)=succ(max(u,v))`, deduplicated & right-associative).
    pub mutating fun mkMax(_ u: u32, _ v: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if u >= self.count || v >= self.count { return LevelUtil.invalidId }
        if u == 0 { return v }
        if v == 0 || u == v { return u }
        var terms = Span<u32>(stack: 64)
        var stk = Span<u32>(stack: 64)
        var tLen: usize = 0
        stk[0] = v
        stk[1] = u
        var sp: usize = 2
        while sp > 0 limit 256 {
            sp = sp -% 1
            let cur: u32 = stk[sp]
            if cur == 0 { continue }
            if self.tagOf(cur) == LevelTag.max && sp +% 2 <= 64 {
                stk[sp] = self.argB[cur as usize]
                stk[sp +% 1] = self.argA[cur as usize]
                sp = sp +% 2
            } else if !LevelArena.appendUniqueTerm(cur, &terms, &tLen) { return LevelUtil.invalidId }
        }
        if tLen == 0 { return 0 }
        var acc: u32 = terms[tLen -% 1]
        var k: usize = tLen -% 1
        while k > 0 limit 65 {
            k = k -% 1
            acc = self.mkMaxPair(terms[k], acc)
            if acc == LevelUtil.invalidId { return LevelUtil.invalidId }
        }
        acc
    }

    private mutating fun mkIMaxAtom(_ cu: u32, _ cv: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if self.isZero(cv) { return 0 }
        if self.isNotZero(cv) { return self.mkMax(cu, cv) }
        (self.isZero(cu) || cu == cv) ? cv : self.intern(tag: LevelTag.imax, a: cu, b: cv, off: 0)
    }
    private fun isDistributableRhs(_ cv: u32) -> bool spec { effects no_alloc, no_recursion } {
        let tg: u8 = self.tagOf(cv)
        !self.isNotZero(cv) && (tg == LevelTag.max || tg == LevelTag.imax)
    }
    /// Normalizing `IMax(u, v)` (`imax(u,0)=0`, `imax(u,succ v)=max(u,succ v)`, `imax(0,v)=v`, `imax(u,u)=u`, RHS distribution).
    pub mutating fun mkIMax(_ u: u32, _ v: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if u >= self.count || v >= self.count { return LevelUtil.invalidId }
        if !self.isDistributableRhs(v) { return self.mkIMaxAtom(u, v) }
        var workU = Span<u32>(stack: 64)
        var workV = Span<u32>(stack: 64)
        workU[0] = u
        workV[0] = v
        var sp: usize = 1
        var acc: u32 = 0
        while sp > 0 limit 256 {
            sp = sp -% 1
            let cu: u32 = workU[sp]
            let cv: u32 = workV[sp]
            if self.isDistributableRhs(cv) {
                if sp +% 2 > 64 { return LevelUtil.invalidId }
                let isMax: bool = self.tags[cv as usize] == LevelTag.max
                workU[sp] = isMax ? cu : self.argA[cv as usize]
                workV[sp] = self.argB[cv as usize]
                workU[sp +% 1] = cu
                workV[sp +% 1] = isMax ? self.argA[cv as usize] : self.argB[cv as usize]
                sp = sp +% 2
            } else {
                let piece: u32 = self.mkIMaxAtom(cu, cv)
                acc = piece == LevelUtil.invalidId ? LevelUtil.invalidId : self.mkMax(acc, piece)
                if acc == LevelUtil.invalidId { return LevelUtil.invalidId }
            }
        }
        acc
    }
    private fun pushChildren(_ cur: u32, stk: inout Span<u32>, sp: inout usize) -> bool spec { effects no_alloc, no_recursion } {
        let tg: u8 = self.tags[cur as usize]
        if tg == LevelTag.succ {
            if sp >= stk.count { return false }
            stk[sp] = self.argA[cur as usize]
            sp = sp +% 1
        } else if tg == LevelTag.max || tg == LevelTag.imax {
            if sp +% 2 > stk.count { return false }
            stk[sp] = self.argB[cur as usize]
            stk[sp +% 1] = self.argA[cur as usize]
            sp = sp +% 2
        }
        true
    }
    private fun findParamInSubtree(_ root: u32) -> u32 spec { effects no_alloc, no_recursion } {
        var stk = Span<u32>(stack: 128)
        stk[0] = root
        var sp: usize = 1
        while sp > 0 limit 512 {
            sp = sp -% 1
            let cur: u32 = stk[sp]
            if cur >= self.count { continue }
            if self.tags[cur as usize] == LevelTag.param { return self.argA[cur as usize] }
            let _ok: bool = self.pushChildren(cur, &stk, &sp)
        }
        LevelUtil.noParam
    }
    private fun findIMaxSplitParam(_ root: u32) -> u32 spec { effects no_alloc, no_recursion } {
        var stk = Span<u32>(stack: 128)
        stk[0] = root
        var sp: usize = 1
        while sp > 0 limit 512 {
            sp = sp -% 1
            let cur: u32 = stk[sp]
            if cur >= self.count { continue }
            if self.tags[cur as usize] == LevelTag.imax {
                let p: u32 = self.findParamInSubtree(self.argB[cur as usize])
                if p != LevelUtil.noParam { return p }
            }
            let _ok: bool = self.pushChildren(cur, &stk, &sp)
        }
        LevelUtil.noParam
    }
    private fun flattenIMaxFree(_ root: u32, keys: inout Span<u64>, offs: inout Span<u32>, outLen: inout usize) -> bool
    spec { effects no_alloc, no_recursion } {
        var stkId = Span<u32>(stack: 128)
        var stkOff = Span<u32>(stack: 128)
        stkId[0] = root
        stkOff[0] = 0
        var sp: usize = 1
        outLen = 0
        while sp > 0 limit 512 {
            sp = sp -% 1
            let cur: u32 = stkId[sp]
            let off: u32 = stkOff[sp]
            if cur >= self.count || self.tags[cur as usize] == LevelTag.imax { return false }
            let tg: u8 = self.tags[cur as usize]
            if tg == LevelTag.succ {
                if off >= 0x7FFF_FFFE || sp >= 128 { return false }
                stkId[sp] = self.argA[cur as usize]
                stkOff[sp] = off +% 1
                sp = sp +% 1
            } else if tg == LevelTag.max {
                if sp +% 2 > 128 { return false }
                stkId[sp] = self.argB[cur as usize]
                stkOff[sp] = off
                stkId[sp +% 1] = self.argA[cur as usize]
                stkOff[sp +% 1] = off
                sp = sp +% 2
            } else if outLen < keys.count {
                keys[outLen] = tg == LevelTag.param ? ((self.argA[cur as usize] as u64) +% 1) : 0
                offs[outLen] = off
                outLen = outLen +% 1
            } else { return false }
        }
        outLen > 0
    }
    /// Returns `true` iff every `Param` occurring in `l` appears in `paramNames`.
    pub fun allParamsBound(_ l: u32, paramNames: Span<u32>) -> bool spec { effects no_alloc, no_recursion } {
        if l >= self.count { return false }
        var stk = Span<u32>(stack: 128)
        stk[0] = l
        var sp: usize = 1
        while sp > 0 limit 512 {
            sp = sp -% 1
            let cur: u32 = stk[sp]
            if cur >= self.count { return false }
            if self.tags[cur as usize] == LevelTag.param {
                if LevelUtil.lookupParam(self.argA[cur as usize], paramNames, paramNames) == LevelUtil.invalidId { return false }
            } else if !self.pushChildren(cur, &stk, &sp) { return false }
        }
        true
    }
    private mutating fun instReduce(_ tg: u8, valStk: inout Span<u32>, vp: inout usize) -> bool spec { effects no_alloc, no_recursion } {
        if tg == LevelTag.succ {
            if vp < 1 { return false }
            valStk[vp -% 1] = self.mkSucc(valStk[vp -% 1])
            return valStk[vp -% 1] != LevelUtil.invalidId
        }
        if vp < 2 { return false }
        let res: u32 = tg == LevelTag.max ? self.mkMax(valStk[vp -% 2], valStk[vp -% 1]) : self.mkIMax(valStk[vp -% 2], valStk[vp -% 1])
        if res == LevelUtil.invalidId { return false }
        valStk[vp -% 2] = res
        vp = vp -% 1
        true
    }

    private mutating fun instExpand(
        _ cur: u32, _ tg: u8, _ paramNames: Span<u32>, _ actualLevels: Span<u32>,
        stkId: inout Span<u32>, stkVis: inout Span<u8>, sp: inout usize, valStk: inout Span<u32>, vp: inout usize
    ) -> bool spec { effects no_alloc, no_recursion } {
        if tg == LevelTag.zero || tg == LevelTag.param {
            if vp >= valStk.count { return false }
            let rep: u32 = tg == LevelTag.zero ? 0 : LevelUtil.lookupParam(self.argA[cur as usize], paramNames, actualLevels)
            valStk[vp] = rep != LevelUtil.invalidId ? rep : cur
            vp = vp +% 1
            return true
        }
        let need: usize = tg == LevelTag.succ ? 2 : 3
        if sp +% need > stkId.count { return false }
        stkId[sp] = cur
        stkVis[sp] = 1
        stkId[sp +% 1] = tg == LevelTag.succ ? self.argA[cur as usize] : self.argB[cur as usize]
        stkVis[sp +% 1] = 0
        if need == 3 { stkId[sp +% 2] = self.argA[cur as usize]
            stkVis[sp +% 2] = 0 }
        sp = sp +% need
        true
    }

    private mutating fun instUnchecked(_ root: u32, _ paramNames: Span<u32>, _ actualLevels: Span<u32>) -> u32
    spec { effects no_alloc, no_recursion } {
        var stkId = Span<u32>(stack: 256)
        var stkVis = Span<u8>(stack: 256)
        var valStk = Span<u32>(stack: 256)
        stkId[0] = root
        stkVis[0] = 0
        var sp: usize = 1
        var vp: usize = 0
        while sp > 0 limit 1024 {
            sp = sp -% 1
            let cur: u32 = stkId[sp]
            let vis: u8 = stkVis[sp]
            if cur >= self.count { return LevelUtil.invalidId }
            let tg: u8 = self.tags[cur as usize]
            if vis == 0 {
                if !self.instExpand(cur, tg, paramNames, actualLevels, &stkId, &stkVis, &sp, &valStk, &vp) { return LevelUtil.invalidId }
            } else if !self.instReduce(tg, &valStk, &vp) { return LevelUtil.invalidId }
        }
        vp == 1 ? valStk[0] : LevelUtil.invalidId
    }
    /// Instantiates universe parameters in `l` with strict arity, duplicate-param, and valid-actual checks.
    pub mutating fun instParams(_ l: u32, paramNames: Span<u32>, actualLevels: Span<u32>) -> u32
    spec { effects no_alloc, no_recursion } {
        if l >= self.count || paramNames.count != actualLevels.count || LevelUtil.hasDuplicateParams(paramNames) { return LevelUtil.invalidId }
        for i in 0..actualLevels.count { if actualLevels[i] >= self.count { return LevelUtil.invalidId } }
        paramNames.count == 0 ? l : self.instUnchecked(l, paramNames, actualLevels)
    }
    private mutating fun splitAndPush(a: u32, b: u32, d: u32, splitP: u32, wl: inout Span<u32>, sp: inout usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if d >= 16 || sp +% 6 > wl.count { return false }
        let pNode: u32 = self.mkParam(splitP)
        let pSucc: u32 = self.mkSucc(pNode)
        if pSucc == LevelUtil.invalidId { return false }
        var pName = Span<u32>(stack: 1)
        var pVal = Span<u32>(stack: 1)
        pName[0] = splitP
        pVal[0] = 0
        let a0: u32 = self.instUnchecked(a, pName, pVal)
        let b0: u32 = self.instUnchecked(b, pName, pVal)
        pVal[0] = pSucc
        let a1: u32 = self.instUnchecked(a, pName, pVal)
        let b1: u32 = self.instUnchecked(b, pName, pVal)
        if a0 == LevelUtil.invalidId || b0 == LevelUtil.invalidId || a1 == LevelUtil.invalidId || b1 == LevelUtil.invalidId { return false }
        wl[sp] = a1
        wl[sp +% 1] = b1
        wl[sp +% 2] = d +% 1
        wl[sp +% 3] = a0
        wl[sp +% 4] = b0
        wl[sp +% 5] = d +% 1
        sp = sp +% 6
        true
    }
    /// Complete iterative Lean 4 universe ordering: `true` iff `forall rho, eval(l1, rho) >= eval(l2, rho)`.
    pub mutating fun isGe(_ l1: u32, _ l2: u32) -> bool spec { effects no_alloc, no_recursion } {
        if l1 >= self.count || l2 >= self.count { return false }
        var wl = Span<u32>(stack: 192)
        var aKeys = Span<u64>(stack: 64)
        var aOffs = Span<u32>(stack: 64)
        var bKeys = Span<u64>(stack: 64)
        var bOffs = Span<u32>(stack: 64)
        wl[0] = l1
        wl[1] = l2
        wl[2] = 0
        var sp: usize = 3
        while sp >= 3 limit 512 {
            sp = sp -% 3
            let a: u32 = wl[sp]
            let b: u32 = wl[sp +% 1]
            let d: u32 = wl[sp +% 2]
            if a == b || self.isZero(b) { continue }
            if self.offsets[a as usize] < self.offsets[b as usize] { return false }
            let splitL: u32 = self.findIMaxSplitParam(a)
            let splitP: u32 = splitL != LevelUtil.noParam ? splitL : self.findIMaxSplitParam(b)
            if splitP != LevelUtil.noParam {
                if !self.splitAndPush(a: a, b: b, d: d, splitP: splitP, &wl, &sp) { return false }
            } else {
                var aLen: usize = 0
                var bLen: usize = 0
                if !self.flattenIMaxFree(a, &aKeys, &aOffs, &aLen) || !self.flattenIMaxFree(b, &bKeys, &bOffs, &bLen) { return false }
                if !LevelUtil.atomsDominate(aKeys, aOffs, aLen, bKeys, bOffs, bLen) { return false }
            }
        }
        true
    }
    /// Returns `true` iff `l1` and `l2` are semantically equivalent for every universe valuation.
    pub mutating fun isEquiv(_ l1: u32, _ l2: u32) -> bool spec { effects no_alloc, no_recursion } { self.isGe(l1, l2) && self.isGe(l2, l1) }
}

suite "LevelArena smoke" {
    test "pre-seeded Zero, IMax split on LHS & RHS, and param instantiation" {
        var ar = LevelArena(capacity: 128)
        let u: u32 = ar.mkParam(1)
        let p: u32 = ar.mkParam(2)
        let l1: u32 = ar.mkSucc(0)
        let im: u32 = ar.mkIMax(u, p)
        let up: u32 = ar.mkMax(u, p)
        let pu: u32 = ar.mkMax(p, u)
        expect(ar.isZero(0) && !ar.isNotZero(0) && ar.isNotZero(l1))
        expect(ar.isGe(im, p) && !ar.isGe(im, u) && ar.isEquiv(up, pu))
        ar.deallocate()
    }
}
