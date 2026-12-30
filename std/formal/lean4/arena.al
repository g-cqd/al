/// `al.std.formal.lean4.arena` — 64-Bit Hash-Consed Streaming `Name`/`Expr` Arena &
/// DAG-Memoized Substitutions (`proven`, `no_recursion`, zero leaks).
///
/// Standalone leaf foundation for `al-leanchk` targeting `constantterm/gln`:
/// 40-bit slot `ExprHandle`, `NameTable` (`Name.anonymous = 0`), `LocalCtx` (`letVersion`),
/// split persistent/O(1)-reset scratch `ExprArena`, and DAG-memoized `ExprOps` (`O(|DAG|)`).
///
/// ```al
/// var arena = ExprArena.create()
/// defer { arena.deallocate() }
/// let b0 = arena.mkBVar(0, tier: 0)
/// let c0 = arena.mkSort(0, tier: 0)
/// let body = arena.mkApp(b0, c0, tier: 0)
/// let inst = ExprOps.instantiate1(&arena, body: body, arg: c0)
/// expect(ExprHandle.looseBVarRange(inst) == 0)
/// ```
proven mod al.std.formal.lean4.arena

use al.std.collections.array

/// 64-bit `ExprHandle` bit-packing helpers (`0..39` slot, `40..43` tag, `44` tier, `45..60` looseBVarRange, `61..63` flags).
pub struct ExprHandle: Sendable {
    pub static let tagBVar: u32 = 0
    pub static let tagFVar: u32 = 1
    pub static let tagSort: u32 = 2
    pub static let tagConst: u32 = 3
    pub static let tagApp: u32 = 4
    pub static let tagLam: u32 = 5
    pub static let tagForallE: u32 = 6
    pub static let tagLetE: u32 = 7
    pub static let tagProj: u32 = 8
    pub static let tagNatLit: u32 = 9
    pub static let tagStrLit: u32 = 10
    pub static let flagHasFVar: u32 = 1
    pub static let flagHasLevelParam: u32 = 2
    pub static let flagIsPropHint: u32 = 4
    pub static let slotMask: u64 = 0x0000_00FF_FFFF_FFFF
    pub static let invalid: u64 = 0xFFFF_FFFF_FFFF_FFFF

    /// Packs 40-bit slot, 4-bit tag, 1-bit tier, 16-bit `looseBVarRange`, and 3-bit flags into `u64`.
    pub static fun pack(slot: u64, tag: u32, tier: u32, looseBVarRange: u32, flags: u32) -> u64 spec { effects no_alloc, no_recursion } { (slot & ExprHandle.slotMask) | (((tag & 0x0F) as u64) << 40) | (((tier & 1) as u64) << 44) | (((looseBVarRange & 0xFFFF) as u64) << 45) | (((flags & 7) as u64) << 61) }
    pub static fun slot(_ h: u64) -> u64 spec { effects no_alloc, no_recursion } { h & ExprHandle.slotMask }
    pub static fun tag(_ h: u64) -> u32 spec { effects no_alloc, no_recursion } { ((h >> 40) & 0x0F) as u32 }
    pub static fun tier(_ h: u64) -> u32 spec { effects no_alloc, no_recursion } { ((h >> 44) & 1) as u32 }
    pub static fun looseBVarRange(_ h: u64) -> u32 spec { effects no_alloc, no_recursion } { ((h >> 45) & 0xFFFF) as u32 }
    pub static fun flags(_ h: u64) -> u32 spec { effects no_alloc, no_recursion } { ((h >> 61) & 7) as u32 }
    pub static fun hasFVar(_ h: u64) -> bool spec { effects no_alloc, no_recursion } { (ExprHandle.flags(h) & 1) != 0 }
    pub static fun hasLevelParam(_ h: u64) -> bool spec { effects no_alloc, no_recursion } { (ExprHandle.flags(h) & 2) != 0 }
    pub static fun isPropHint(_ h: u64) -> bool spec { effects no_alloc, no_recursion } { (ExprHandle.flags(h) & 4) != 0 }
    pub static fun maxU16(_ a: u32, _ b: u32) -> u32 spec { effects no_alloc, no_recursion } { (a >= b ? a : b) > 0xFFFF ? 0xFFFF : (a >= b ? a : b) }
    pub static fun decLbr(_ lbr: u32) -> u32 spec { effects no_alloc, no_recursion } { lbr > 0 ? (lbr -% 1) : 0 }
}

/// Hash-consed Lean 4 hierarchical `Name` intern table (`NameId 0 = Name.anonymous`).
pub linear struct NameTable: Releasable {
    var meta: Array<u64>
    var dataA: Array<u64>
    var hashes: Array<u64>
    var bytes: Array<u8>
    var buckets: Array<u32>
    var nextSlot: Array<u32>

    /// Creates a `NameTable` pre-seeded with `NameId 0 = Name.anonymous`.
    pub static fun create() -> NameTable {
        var t = NameTable(meta: Array<u64>(capacity: 64), dataA: Array<u64>(capacity: 64), hashes: Array<u64>(capacity: 64), bytes: Array<u8>(capacity: 256), buckets: Array<u32>(capacity: 128), nextSlot: Array<u32>(capacity: 64))
        for _ in 0..128 { t.buckets.append(0xFFFF_FFFF) }
        t.meta.append(0)
        t.dataA.append(0)
        t.hashes.append(0xCBF2_9CE4_8422_2325)
        t.nextSlot.append(0xFFFF_FFFF)
        t
    }
    pub fun count() -> usize spec { effects no_alloc, no_recursion } { self.meta.count }
    pub fun kind(_ id: u32) -> u8 spec { effects no_alloc, no_recursion } { (id as usize) < self.meta.count ? (((self.meta.get(id as usize) >> 32) & 0xFF) as u8) : 0 }
    pub fun prefix(_ id: u32) -> u32 spec { effects no_alloc, no_recursion } { (id as usize) < self.meta.count ? ((self.meta.get(id as usize) & 0xFFFF_FFFF) as u32) : 0 }
    pub fun numValue(_ id: u32) -> u64 spec { effects no_alloc, no_recursion } { (id as usize) < self.dataA.count ? self.dataA.get(id as usize) : 0 }
    pub fun hashOf(_ id: u32) -> u64 spec { effects no_alloc, no_recursion } { (id as usize) < self.hashes.count ? self.hashes.get(id as usize) : 0 }
    /// Copies the UTF-8 segment of `Name.str` into `out`, returning its length.
    pub fun copySegment(_ id: u32, out: inout Span<u8>) -> usize spec { effects no_alloc, no_recursion } {
        if self.kind(id) != 1 { return 0 }
        let off = self.dataA.get(id as usize) as usize
        let len = ((self.meta.get(id as usize) >> 40) & 0x00FF_FFFF) as usize
        let n = len < out.count ? len : out.count
        for i in 0..n { out[i] = self.bytes.get(off +% i) }
        len
    }
    private static fun packMeta(pre: u32, kind: u8, len: usize) -> u64 spec { effects no_alloc, no_recursion } { (pre as u64) | ((kind as u64) << 32) | (((len as u64) & 0x00FF_FFFF) << 40) }
    private static fun fnvMix(_ h: u64, _ b: u8) -> u64 spec { effects no_alloc, no_recursion } { (h ^ (b as u64)) *% 0x0000_0100_0000_01B3 }
    private fun strMatches(_ id: u32, _ seg: Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
        let off = self.dataA.get(id as usize) as usize
        for i in 0..seg.count { if self.bytes.get(off +% i) != seg[i] { return false } }
        true
    }
    private mutating fun insertEntry(metaVal: u64, dA: u64, h: u64, b: usize) -> u32 {
        let id = self.meta.count as u32
        self.meta.append(metaVal)
        self.dataA.append(dA)
        self.hashes.append(h)
        self.nextSlot.append(self.buckets.get(b))
        self.buckets.set(b, id)
        if self.meta.count *% 4 >= self.buckets.count *% 3 {
            let newCap = self.buckets.count *% 2
            self.buckets.clear()
            for _ in 0..newCap { self.buckets.append(0xFFFF_FFFF) }
            let mask = (newCap -% 1) as u64
            for i in 1..self.meta.count {
                let nb = (self.hashes.get(i) & mask) as usize
                self.nextSlot.set(i, self.buckets.get(nb))
                self.buckets.set(nb, i as u32)
            }
        }
        id
    }
    /// Interns `Name.str(pre, seg)` and returns its canonical `NameId`.
    pub mutating fun internStr(pre: u32, _ seg: Span<u8>) -> u32 {
        var h = NameTable.fnvMix(self.hashOf(pre), 1)
        for i in 0..seg.count { h = NameTable.fnvMix(h, seg[i]) }
        let b = (h & ((self.buckets.count -% 1) as u64)) as usize
        var cur = self.buckets.get(b)
        let wantMeta = NameTable.packMeta(pre: pre, kind: 1, len: seg.count)
        while cur != 0xFFFF_FFFF limit 1_048_576 {
            let ci = cur as usize
            if self.hashes.get(ci) == h && self.meta.get(ci) == wantMeta && self.strMatches(cur, seg) { return cur }
            cur = self.nextSlot.get(ci)
        }
        let off = self.bytes.count as u64
        for i in 0..seg.count { self.bytes.append(seg[i]) }
        self.insertEntry(metaVal: wantMeta, dA: off, h: h, b: b)
    }
    /// Interns `Name.num(pre, n)` and returns its canonical `NameId`.
    pub mutating fun internNum(pre: u32, _ n: u64) -> u32 {
        var h = NameTable.fnvMix(self.hashOf(pre), 2)
        for s in 0..8 { h = NameTable.fnvMix(h, ((n >> ((s *% 8) as u64)) & 0xFF) as u8) }
        let b = (h & ((self.buckets.count -% 1) as u64)) as usize
        var cur = self.buckets.get(b)
        let wantMeta = NameTable.packMeta(pre: pre, kind: 2, len: 0)
        while cur != 0xFFFF_FFFF limit 1_048_576 {
            let ci = cur as usize
            if self.hashes.get(ci) == h && self.meta.get(ci) == wantMeta && self.dataA.get(ci) == n { return cur }
            cur = self.nextSlot.get(ci)
        }
        self.insertEntry(metaVal: wantMeta, dA: n, h: h, b: b)
    }
    pub consuming fun deallocate() {
        self.meta.release()
        self.dataA.release()
        self.hashes.release()
        self.bytes.release()
        self.buckets.release()
        self.nextSlot.release()
    }
    pub consuming fun release() { self.deallocate() }
}

/// Free-variable local context stack with monotonic `letVersion` for sound DefEq cache invalidation.
pub linear struct LocalCtx: Releasable {
    var fvarIds: Array<u32>
    var types: Array<u64>
    var vals: Array<u64>
    pub var nextFVarId: u32
    pub var letVersion: u64

    /// Creates an empty local context (`letVersion == 0`).
    pub static fun create() -> LocalCtx { LocalCtx(fvarIds: Array<u32>(capacity: 32), types: Array<u64>(capacity: 32), vals: Array<u64>(capacity: 32), nextFVarId: 1, letVersion: 0) }
    pub fun count() -> usize spec { effects no_alloc, no_recursion } { self.fvarIds.count }
    private mutating fun pushEntry(typeHandle: u64, valHandle: u64, isLet: bool) -> u32 {
        let id = self.nextFVarId
        self.nextFVarId +%= 1
        self.fvarIds.append(id)
        self.types.append(typeHandle)
        self.vals.append(valHandle)
        if isLet { self.letVersion +%= 1 }
        id
    }
    pub mutating fun pushLocal(typeHandle: u64) -> u32 { self.pushEntry(typeHandle: typeHandle, valHandle: ExprHandle.invalid, isLet: false) }
    pub mutating fun pushLet(typeHandle: u64, valHandle: u64) -> u32 { self.pushEntry(typeHandle: typeHandle, valHandle: valHandle, isLet: true) }
    pub mutating fun pop() -> bool {
        if self.fvarIds.count == 0 { return false }
        let _id = self.fvarIds.popOr(0)
        let _ty = self.types.popOr(ExprHandle.invalid)
        if self.vals.popOr(ExprHandle.invalid) != ExprHandle.invalid { self.letVersion +%= 1 }
        true
    }
    private fun findSlot(_ fvarId: u32) -> usize spec { effects no_alloc, no_recursion } {
        var i = self.fvarIds.count
        while i > 0 limit 1_048_576 {
            i -%= 1
            if self.fvarIds.get(i) == fvarId { return i }
        }
        0xFFFF_FFFF_FFFF_FFFF
    }
    pub fun lookupType(_ fvarId: u32) -> u64 spec { effects no_alloc, no_recursion } { self.findSlot(fvarId) < self.types.count ? self.types.get(self.findSlot(fvarId)) : ExprHandle.invalid }
    pub fun lookupLetVal(_ fvarId: u32) -> u64 spec { effects no_alloc, no_recursion } { self.findSlot(fvarId) < self.vals.count ? self.vals.get(self.findSlot(fvarId)) : ExprHandle.invalid }
    pub consuming fun deallocate() {
        self.fvarIds.release()
        self.types.release()
        self.vals.release()
    }
    pub consuming fun release() { self.deallocate() }
}

/// Split-tier 16-byte-per-node flat SoA `Expr` arena (`tier=0` persistent, `tier=1` O(1)-reset scratch).
pub linear struct ExprArena: Releasable {
    var pA: Array<u64>
    var pB: Array<u64>
    var pLetSide: Array<u64>
    var pLevelPool: Array<u32>
    var sA: Array<u64>
    var sB: Array<u64>
    var sLetSide: Array<u64>
    var sLevelPool: Array<u32>
    var memoKeys: Array<u64>
    var memoVals: Array<u64>
    var memoGen: Array<u32>
    var curMemoGen: u32
    var strBytes: Array<u8>

    /// Creates a new split-tier `ExprArena`.
    pub static fun create() -> ExprArena {
        var a = ExprArena(pA: Array<u64>(capacity: 256), pB: Array<u64>(capacity: 256), pLetSide: Array<u64>(capacity: 32), pLevelPool: Array<u32>(capacity: 64), sA: Array<u64>(capacity: 256), sB: Array<u64>(capacity: 256), sLetSide: Array<u64>(capacity: 32), sLevelPool: Array<u32>(capacity: 64), memoKeys: Array<u64>(capacity: 256), memoVals: Array<u64>(capacity: 256), memoGen: Array<u32>(capacity: 256), curMemoGen: 1, strBytes: Array<u8>(capacity: 128))
        for _ in 0..256 { a.memoKeys.append(0) }
        for _ in 0..256 { a.memoVals.append(0) }
        for _ in 0..256 { a.memoGen.append(0) }
        a
    }
    pub fun persistentCount() -> usize spec { effects no_alloc, no_recursion } { self.pA.count }
    pub fun scratchCount() -> usize spec { effects no_alloc, no_recursion } { self.sA.count }
    /// Resets the entire per-declaration scratch tier in O(1).
    pub mutating fun resetScratch() spec { effects no_alloc, no_recursion } {
        self.sA.clear()
        self.sB.clear()
        self.sLetSide.clear()
        self.sLevelPool.clear()
    }
    pub fun payloadA(_ h: u64) -> u64 spec { effects no_alloc, no_recursion } { ExprHandle.tier(h) == 0 ? self.pA.get(ExprHandle.slot(h) as usize) : self.sA.get(ExprHandle.slot(h) as usize) }
    pub fun payloadB(_ h: u64) -> u64 spec { effects no_alloc, no_recursion } { ExprHandle.tier(h) == 0 ? self.pB.get(ExprHandle.slot(h) as usize) : self.sB.get(ExprHandle.slot(h) as usize) }
    pub fun letValue(_ h: u64) -> u64 spec { effects no_alloc, no_recursion } { ExprHandle.tier(h) == 0 ? self.pLetSide.get((self.payloadA(h) & 0xFFFF_FFFF) as usize) : self.sLetSide.get((self.payloadA(h) & 0xFFFF_FFFF) as usize) }
    pub fun letType(_ h: u64) -> u64 spec { effects no_alloc, no_recursion } { ExprHandle.tier(h) == 0 ? self.pLetSide.get(((self.payloadA(h) & 0xFFFF_FFFF) as usize) +% 1) : self.sLetSide.get(((self.payloadA(h) & 0xFFFF_FFFF) as usize) +% 1) }
    pub fun strByteAt(_ h: u64, _ k: usize) -> u8 spec { effects no_alloc, no_recursion } { self.strBytes.get((self.payloadA(h) as usize) +% k) }
    pub fun strLen(_ h: u64) -> usize spec { effects no_alloc, no_recursion } { self.payloadB(h) as usize }
    pub fun constLevelAt(_ h: u64, _ k: usize) -> u32 spec { effects no_alloc, no_recursion } { ExprHandle.tier(h) == 0 ? self.pLevelPool.get(((self.payloadB(h) & 0xFFFF_FFFF) as usize) +% k) : self.sLevelPool.get(((self.payloadB(h) & 0xFFFF_FFFF) as usize) +% k) }
    pub fun constLevelCount(_ h: u64) -> usize spec { effects no_alloc, no_recursion } { ((self.payloadB(h) >> 32) & 0xFFFF_FFFF) as usize }
    private mutating fun allocNode(tier: u32, tag: u32, lbr: u32, flags: u32, a: u64, b: u64) -> u64 {
        if (tier & 1) == 0 {
            let slot = self.pA.count as u64
            self.pA.append(a)
            self.pB.append(b)
            return ExprHandle.pack(slot: slot, tag: tag, tier: 0, looseBVarRange: lbr, flags: flags)
        }
        let slot = self.sA.count as u64
        self.sA.append(a)
        self.sB.append(b)
        ExprHandle.pack(slot: slot, tag: tag, tier: 1, looseBVarRange: lbr, flags: flags)
    }
    pub mutating fun mkBVar(_ idx: u32, tier: u32) -> u64 { self.allocNode(tier: tier, tag: ExprHandle.tagBVar, lbr: idx < 0xFFFE ? (idx +% 1) : 0xFFFF, flags: 0, a: idx as u64, b: 0) }
    pub mutating fun mkFVar(_ fvarId: u32, tier: u32) -> u64 { self.allocNode(tier: tier, tag: ExprHandle.tagFVar, lbr: 0, flags: ExprHandle.flagHasFVar, a: fvarId as u64, b: 0) }
    pub mutating fun mkSort(_ levelId: u32, hasLevelParam: bool = false, tier: u32 = 0) -> u64 { self.allocNode(tier: tier, tag: ExprHandle.tagSort, lbr: 0, flags: hasLevelParam ? 2 : 0, a: levelId as u64, b: 0) }
    pub mutating fun mkConst(nameId: u32, levels: Span<u32>, hasLevelParam: bool = false, tier: u32 = 0) -> u64 {
        let t = tier & 1
        let off = (t == 0 ? self.pLevelPool.count : self.sLevelPool.count) as u64
        for i in 0..levels.count { if t == 0 { self.pLevelPool.append(levels[i]) } else { self.sLevelPool.append(levels[i]) } }
        self.allocNode(tier: t, tag: ExprHandle.tagConst, lbr: 0, flags: hasLevelParam ? 2 : 0, a: nameId as u64, b: ((levels.count as u64) << 32) | (off & 0xFFFF_FFFF))
    }
    pub mutating fun mkApp(_ fnH: u64, _ argH: u64, tier: u32) -> u64 { self.allocNode(tier: tier, tag: ExprHandle.tagApp, lbr: ExprHandle.maxU16(ExprHandle.looseBVarRange(fnH), ExprHandle.looseBVarRange(argH)), flags: (ExprHandle.flags(fnH) | ExprHandle.flags(argH)) & 3, a: fnH, b: argH) }
    pub mutating fun mkLam(tyH: u64, bodyH: u64, tier: u32) -> u64 { self.allocNode(tier: tier, tag: ExprHandle.tagLam, lbr: ExprHandle.maxU16(ExprHandle.looseBVarRange(tyH), ExprHandle.decLbr(ExprHandle.looseBVarRange(bodyH))), flags: (ExprHandle.flags(tyH) | ExprHandle.flags(bodyH)) & 3, a: tyH, b: bodyH) }
    pub mutating fun mkForallE(tyH: u64, bodyH: u64, tier: u32) -> u64 { self.allocNode(tier: tier, tag: ExprHandle.tagForallE, lbr: ExprHandle.maxU16(ExprHandle.looseBVarRange(tyH), ExprHandle.decLbr(ExprHandle.looseBVarRange(bodyH))), flags: (ExprHandle.flags(tyH) | ExprHandle.flags(bodyH)) & 3, a: tyH, b: bodyH) }
    private mutating fun appendLetPair(t: u32, valH: u64, tyH: u64) -> u64 {
        let sideIdx = (t == 0 ? self.pLetSide.count : self.sLetSide.count) as u64
        if t == 0 { self.pLetSide.append(valH) } else { self.sLetSide.append(valH) }
        if t == 0 { self.pLetSide.append(tyH) } else { self.sLetSide.append(tyH) }
        sideIdx
    }
    pub mutating fun mkLetE(tyH: u64, valH: u64, bodyH: u64, tier: u32) -> u64 {
        let t = tier & 1
        let sideIdx = self.appendLetPair(t: t, valH: valH, tyH: tyH)
        let lbr = ExprHandle.maxU16(ExprHandle.maxU16(ExprHandle.looseBVarRange(tyH), ExprHandle.looseBVarRange(valH)), ExprHandle.decLbr(ExprHandle.looseBVarRange(bodyH)))
        self.allocNode(tier: t, tag: ExprHandle.tagLetE, lbr: lbr, flags: (ExprHandle.flags(tyH) | ExprHandle.flags(valH) | ExprHandle.flags(bodyH)) & 3, a: sideIdx, b: bodyH)
    }
    pub mutating fun mkProj(typeNameId: u32, fieldIdx: u32, structH: u64, tier: u32) -> u64 { self.allocNode(tier: tier, tag: ExprHandle.tagProj, lbr: ExprHandle.looseBVarRange(structH), flags: ExprHandle.flags(structH) & 3, a: ((fieldIdx as u64) << 32) | (typeNameId as u64), b: structH) }
    pub mutating fun mkNatLit(_ natIdOrVal: u64, tier: u32) -> u64 { self.allocNode(tier: tier, tag: ExprHandle.tagNatLit, lbr: 0, flags: 0, a: natIdOrVal, b: 0) }
    pub mutating fun mkStrLit(_ s: Span<u8>, tier: u32) -> u64 {
        let off = self.strBytes.count as u64
        for i in 0..s.count { self.strBytes.append(s[i]) }
        self.allocNode(tier: tier, tag: ExprHandle.tagStrLit, lbr: 0, flags: 0, a: off, b: s.count as u64)
    }
    pub mutating fun beginMemoPass() {
        self.curMemoGen +%= 1
        if self.curMemoGen == 0 {
            for i in 0..self.memoGen.count { self.memoGen.set(i, 0) }
            self.curMemoGen = 1
        }
    }
    private static fun hashKey(_ k: u64) -> u64 spec { effects no_alloc, no_recursion } {
        let x = (k ^ (k >> 30)) *% 0xBF58_476D_1CE4_E5B9
        ((x ^ (x >> 27)) *% 0x94D0_49BB_1331_11EB) ^ (((x ^ (x >> 27)) *% 0x94D0_49BB_1331_11EB) >> 31)
    }
    pub fun memoGet(_ key: u64) -> u64 spec { effects no_alloc, no_recursion } {
        let cap = self.memoKeys.count
        var i = (ExprArena.hashKey(key) as usize) & (cap -% 1)
        for _ in 0..cap {
            if self.memoGen.get(i) != self.curMemoGen { return ExprHandle.invalid }
            if self.memoKeys.get(i) == key { return self.memoVals.get(i) }
            i = (i +% 1) & (cap -% 1)
        }
        ExprHandle.invalid
    }
    private mutating fun growMemo() {
        let oldCap = self.memoKeys.count
        let newCap = oldCap *% 2
        var nk = Array<u64>(capacity: newCap)
        var nv = Array<u64>(capacity: newCap)
        var ng = Array<u32>(capacity: newCap)
        for _ in 0..newCap { nk.append(0) }
        for _ in 0..newCap { nv.append(0) }
        for _ in 0..newCap { ng.append(0) }
        let mask = newCap -% 1
        for j in 0..oldCap {
            if self.memoGen.get(j) == self.curMemoGen {
                let k = self.memoKeys.get(j)
                var slot = (ExprArena.hashKey(k) as usize) & mask
                while ng.get(slot) == self.curMemoGen limit 1_048_576 { slot = (slot +% 1) & mask }
                nk.set(slot, k)
                nv.set(slot, self.memoVals.get(j))
                ng.set(slot, self.curMemoGen)
            }
        }
        self.memoKeys.release()
        self.memoVals.release()
        self.memoGen.release()
        self.memoKeys = nk
        self.memoVals = nv
        self.memoGen = ng
    }
    pub mutating fun memoPut(_ key: u64, _ val: u64, used: usize) {
        if used *% 2 >= self.memoKeys.count { self.growMemo() }
        let mask = self.memoKeys.count -% 1
        var slot = (ExprArena.hashKey(key) as usize) & mask
        while self.memoGen.get(slot) == self.curMemoGen && self.memoKeys.get(slot) != key limit 1_048_576 { slot = (slot +% 1) & mask }
        self.memoKeys.set(slot, key)
        self.memoVals.set(slot, val)
        self.memoGen.set(slot, self.curMemoGen)
    }
    /// Releases all persistent, scratch, memo, and string slabs (`0` leaks).
    pub consuming fun deallocate() {
        self.pA.release()
        self.pB.release()
        self.pLetSide.release()
        self.pLevelPool.release()
        self.sA.release()
        self.sB.release()
        self.sLetSide.release()
        self.sLevelPool.release()
        self.memoKeys.release()
        self.memoVals.release()
        self.memoGen.release()
        self.strBytes.release()
    }
    pub consuming fun release() { self.deallocate() }
}

/// DAG-memoized iterative (`no_recursion`) substitution, abstraction, and de Bruijn lifting kernels.
pub struct ExprOps: Sendable {
    private static fun memoKey(_ node: u64, _ depth: u32) -> u64 spec { effects no_alloc, no_recursion } { ((depth as u64) << 40) | ((ExprHandle.slot(node) ^ ((ExprHandle.tier(node) as u64) << 39)) & 0x0000_00FF_FFFF_FFFF) }
    private static fun shouldSkip(_ mode: u32, _ e: u64, _ d: u32) -> bool spec { effects no_alloc, no_recursion } { mode == 1 ? !ExprHandle.hasFVar(e) : ExprHandle.looseBVarRange(e) <= d }
    private static fun evalLeaf(_ arena: inout ExprArena, mode: u32, e: u64, d: u32, args: Span<u64>, fvarOrDelta: u32, tier: u32) -> u64 {
        let tag = ExprHandle.tag(e)
        if mode == 0 && tag == ExprHandle.tagBVar {
            let idx = arena.payloadA(e) as u32
            let nArgs = args.count as u32
            if idx < d { return e }
            return idx < d +% nArgs ? args[(idx -% d) as usize] : arena.mkBVar(idx -% nArgs, tier: tier)
        }
        if mode == 1 && tag == ExprHandle.tagFVar { return (arena.payloadA(e) as u32) == fvarOrDelta ? arena.mkBVar(d, tier: tier) : e }
        if mode == 2 && tag == ExprHandle.tagBVar {
            let idx = arena.payloadA(e) as u32
            return idx >= d ? arena.mkBVar(idx +% fvarOrDelta, tier: tier) : e
        }
        e
    }
    private static fun rebuildBinary(_ arena: inout ExprArena, tag: u32, e: u64, d: u32, tier: u32) -> u64 {
        let c0 = arena.memoGet(ExprOps.memoKey(arena.payloadA(e), d))
        let c1 = arena.memoGet(ExprOps.memoKey(arena.payloadB(e), tag == ExprHandle.tagApp ? d : (d +% 1)))
        if c0 == arena.payloadA(e) && c1 == arena.payloadB(e) { return e }
        if tag == ExprHandle.tagApp { return arena.mkApp(c0, c1, tier: tier) }
        tag == ExprHandle.tagLam ? arena.mkLam(tyH: c0, bodyH: c1, tier: tier) : arena.mkForallE(tyH: c0, bodyH: c1, tier: tier)
    }
    private static fun rebuildFromMemo(_ arena: inout ExprArena, e: u64, d: u32, tier: u32) -> u64 {
        let tag = ExprHandle.tag(e)
        if tag == ExprHandle.tagApp || tag == ExprHandle.tagLam || tag == ExprHandle.tagForallE { return ExprOps.rebuildBinary(&arena, tag: tag, e: e, d: d, tier: tier) }
        if tag == ExprHandle.tagLetE {
            let c0 = arena.memoGet(ExprOps.memoKey(arena.letType(e), d))
            let c1 = arena.memoGet(ExprOps.memoKey(arena.letValue(e), d))
            let c2 = arena.memoGet(ExprOps.memoKey(arena.payloadB(e), d +% 1))
            return (c0 == arena.letType(e) && c1 == arena.letValue(e) && c2 == arena.payloadB(e)) ? e : arena.mkLetE(tyH: c0, valH: c1, bodyH: c2, tier: tier)
        }
        if tag == ExprHandle.tagProj {
            let c0 = arena.memoGet(ExprOps.memoKey(arena.payloadB(e), d))
            if c0 == arena.payloadB(e) { return e }
            let pa = arena.payloadA(e)
            return arena.mkProj(typeNameId: (pa & 0xFFFF_FFFF) as u32, fieldIdx: (pa >> 32) as u32, structH: c0, tier: tier)
        }
        e
    }
    private static fun pushWork(_ wn: inout Array<u64>, _ wd: inout Array<u32>, _ wp: inout Array<u8>, node: u64, depth: u32, phase: u8) {
        wn.append(node)
        wd.append(depth)
        wp.append(phase)
    }
    private static fun pushPair(_ wn: inout Array<u64>, _ wd: inout Array<u32>, _ wp: inout Array<u8>, e: u64, d: u32, cA: u64, cB: u64, dB: u32) {
        ExprOps.pushWork(&wn, &wd, &wp, node: e, depth: d, phase: 1)
        ExprOps.pushWork(&wn, &wd, &wp, node: cB, depth: dB, phase: 0)
        ExprOps.pushWork(&wn, &wd, &wp, node: cA, depth: d, phase: 0)
    }
    private static fun pushChildren(_ arena: ExprArena, _ wn: inout Array<u64>, _ wd: inout Array<u32>, _ wp: inout Array<u8>, e: u64, d: u32) -> bool {
        let tag = ExprHandle.tag(e)
        if tag == ExprHandle.tagApp || tag == ExprHandle.tagLam || tag == ExprHandle.tagForallE {
            ExprOps.pushPair(&wn, &wd, &wp, e: e, d: d, cA: arena.payloadA(e), cB: arena.payloadB(e), dB: tag == ExprHandle.tagApp ? d : (d +% 1))
            return true
        }
        if tag == ExprHandle.tagLetE {
            ExprOps.pushPair(&wn, &wd, &wp, e: e, d: d, cA: arena.letValue(e), cB: arena.payloadB(e), dB: d +% 1)
            ExprOps.pushWork(&wn, &wd, &wp, node: arena.letType(e), depth: d, phase: 0)
            return true
        }
        if tag == ExprHandle.tagProj {
            ExprOps.pushWork(&wn, &wd, &wp, node: e, depth: d, phase: 1)
            ExprOps.pushWork(&wn, &wd, &wp, node: arena.payloadB(e), depth: d, phase: 0)
            return true
        }
        false
    }
    private static fun runDagPass(_ arena: inout ExprArena, mode: u32, root: u64, initDepth: u32, args: Span<u64>, fvarOrDelta: u32, tier: u32) -> u64 {
        if ExprOps.shouldSkip(mode, root, initDepth) { return root }
        arena.beginMemoPass()
        var wn = Array<u64>(capacity: 64)
        var wd = Array<u32>(capacity: 64)
        var wp = Array<u8>(capacity: 64)
        defer { wn.release() }
        defer { wd.release() }
        defer { wp.release() }
        ExprOps.pushWork(&wn, &wd, &wp, node: root, depth: initDepth, phase: 0)
        var usedMemo: usize = 0
        while wn.count > 0 limit 4_194_304 {
            let e = wn.popOr(root)
            let d = wd.popOr(0)
            let ph = wp.popOr(0)
            let mk = ExprOps.memoKey(e, d)
            if ph == 1 {
                let rebuilt = ExprOps.rebuildFromMemo(&arena, e: e, d: d, tier: tier)
                usedMemo +%= 1
                arena.memoPut(mk, rebuilt, used: usedMemo)
                continue
            }
            if arena.memoGet(mk) != ExprHandle.invalid { continue }
            if ExprOps.shouldSkip(mode, e, d) {
                usedMemo +%= 1
                arena.memoPut(mk, e, used: usedMemo)
                continue
            }
            if !ExprOps.pushChildren(arena, &wn, &wd, &wp, e: e, d: d) {
                let leaf = ExprOps.evalLeaf(&arena, mode: mode, e: e, d: d, args: args, fvarOrDelta: fvarOrDelta, tier: tier)
                usedMemo +%= 1
                arena.memoPut(mk, leaf, used: usedMemo)
            }
        }
        let ans = arena.memoGet(ExprOps.memoKey(root, initDepth))
        ans != ExprHandle.invalid ? ans : root
    }
    /// Substitutes `BVar(0) := arg` throughout `body` (DAG-memoized, `O(|DAG|)`).
    pub static fun instantiate1(_ arena: inout ExprArena, body: u64, arg: u64, tier: u32 = 1) -> u64 {
        var one = Span<u64>(stack: 1)
        one[0] = arg
        ExprOps.runDagPass(&arena, mode: 0, root: body, initDepth: 0, args: one, fvarOrDelta: 0, tier: tier)
    }
    /// Substitutes `BVar(0) := args[n-1], ..., BVar(n-1) := args[0]` in one DAG-memoized pass.
    pub static fun instantiateRev(_ arena: inout ExprArena, body: u64, args: Span<u64>, tier: u32 = 1) -> u64 {
        if args.count == 0 { return body }
        if args.count <= 32 {
            var rev = Span<u64>(stack: 32)
            for j in 0..args.count { rev[j] = args[args.count -% 1 -% j] }
            return ExprOps.runDagPass(&arena, mode: 0, root: body, initDepth: 0, args: rev[0..args.count], fvarOrDelta: 0, tier: tier)
        }
        var cur = body
        for j in 0..args.count { cur = ExprOps.instantiate1(&arena, body: cur, arg: args[args.count -% 1 -% j], tier: tier) }
        cur
    }
    /// Replaces `FVar(fvarId)` with `BVar(depth)` throughout `body` (DAG-memoized, `O(|DAG|)`).
    pub static fun abstract1(_ arena: inout ExprArena, body: u64, fvarId: u32, tier: u32 = 1) -> u64 { ExprOps.runDagPass(&arena, mode: 1, root: body, initDepth: 0, args: [], fvarOrDelta: fvarId, tier: tier) }
    /// Shifts loose de Bruijn indices `>= fromDepth` up by `delta` (`O(1)` skip when `looseBVarRange <= fromDepth`).
    pub static fun liftLooseBVars(_ arena: inout ExprArena, _ e: u64, fromDepth: u32, delta: u32, tier: u32 = 1) -> u64 {
        if delta == 0 || ExprHandle.looseBVarRange(e) <= fromDepth { return e }
        ExprOps.runDagPass(&arena, mode: 2, root: e, initDepth: fromDepth, args: [], fvarOrDelta: delta, tier: tier)
    }
}
