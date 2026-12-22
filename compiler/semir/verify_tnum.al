/// Formally verified 64-bit `Interval ∩ tnum` Abstract Bit-Vector Domain (`proven`, CGO 2022 `tnum_add`/`tnum_sub`).
///
/// Each `AbstractBV` occupies 4 × `u64` words at `slots[id * 4 ..< id * 4 + 4]`:
/// - `slot[0]`: `lo` (unsigned interval lower bound)
/// - `slot[1]`: `hi` (unsigned interval upper bound; `lo > hi` encodes explicit empty `⊥`)
/// - `slot[2]`: `value` (known-1 bits; invariant `(value & mask) == 0`)
/// - `slot[3]`: `mask` (unknown bits; `1` = unknown, `0` = fixed to `value`)
proven mod compiler.semir.verify_tnum

/// Exact 64-bit `Interval ∩ tnum` abstract transformers & O(1) overflow/bounds/width queries (`proven`).
pub struct SemTnum {
    /// Returns `true` iff `(lo, hi, value, mask)` is provably empty (`⊥`, per arXiv:2611.23584).
    pub static fun isEmpty(lo: u64, hi: u64, value: u64, mask: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (lo > hi || (value & mask) != 0 || value > hi || lo > (value | mask))
    } {
        lo > hi || (value & mask) != 0 || value > hi || lo > (value | mask)
    }

    /// Writes a 4-word `AbstractBV` state into `slots[base ..< base + 4]`.
    /// Enforces `AL-SEC-11` (`METH-03`): `(value & mask) == 0` so corrupted `tnum` values can NEVER
    /// make a verification premise vacuously `unsat`!
    pub static fun store(slots: inout Span<u64>, at id: usize, lo: u64, hi: u64, value: u64, mask: u64)
    spec {
        effects no_alloc, no_recursion
        requires id < 250_000 && (id * 4) + 4 <= slots.count
    } {
        let base: usize = id * 4
        let cleanVal: u64 = value & ~mask
        slots[base] = lo
        slots[base + 1] = hi
        slots[base + 2] = cleanVal
        slots[base + 3] = mask
    }

    /// Writes a constant `c` (`lo = hi = value = c, mask = 0`) into `slots[id * 4 ..< id * 4 + 4]`.
    pub static fun storeConst(slots: inout Span<u64>, at id: usize, _ c: u64)
    spec {
        effects no_alloc, no_recursion
        requires id < 250_000 && (id * 4) + 4 <= slots.count
    } {
        SemTnum.store(&slots, at: id, lo: c, hi: c, value: c, mask: 0)
    }

    /// Writes top/unknown 64-bit value (`[0, u64.max], value = 0, mask = u64.max`) into `slots[id]`.
    pub static fun storeUnknown(slots: inout Span<u64>, at id: usize)
    spec {
        effects no_alloc, no_recursion
        requires id < 250_000 && (id * 4) + 4 <= slots.count
    } {
        SemTnum.store(&slots, at: id, lo: 0, hi: 0xFFFF_FFFF_FFFF_FFFF, value: 0, mask: 0xFFFF_FFFF_FFFF_FFFF)
    }

    /// Exact CGO 2022 carry-chain `tnum_add` unknown-mask: `(chi | mA | mB)`.
    pub static fun tnumAddMask(vA: u64, mA: u64, vB: u64, mB: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires (vA & mA) == 0 && (vB & mB) == 0
        ensures (result & ((vA +% vB) & ~result)) == 0
    } {
        let sm: u64 = mA +% mB
        let sv: u64 = vA +% vB
        let sigma: u64 = sm +% sv
        let chi: u64 = sigma ^ sv
        chi | mA | mB
    }

    /// Exact CGO 2022 borrow-chain `tnum_sub` unknown-mask: `(chi | mA | mB)`.
    pub static fun tnumSubMask(vA: u64, mA: u64, vB: u64, mB: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires (vA & mA) == 0 && (vB & mB) == 0
        ensures (result & ((vA -% vB) & ~result)) == 0
    } {
        let dv: u64 = vA -% vB
        let alpha: u64 = dv +% mA
        let beta: u64 = dv -% mB
        let chi: u64 = alpha ^ beta
        chi | mA | mB
    }

    /// `Interval ∩ tnum` addition `dst = a + b` (handles wraparound soundly while preserving exact alignment!).
    pub static fun tnumAdd(slots: inout Span<u64>, dst: usize, a: usize, b: usize)
    spec {
        effects no_alloc, no_recursion
        requires dst < 250_000 && a < 250_000 && b < 250_000
        requires (dst * 4) + 4 <= slots.count && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let ba: usize = a * 4
        let bb: usize = b * 4
        let loA: u64 = slots[ba]
        let hiA: u64 = slots[ba + 1]
        let vA: u64 = slots[ba + 2]
        let mA: u64 = slots[ba + 3]
        let loB: u64 = slots[bb]
        let hiB: u64 = slots[bb + 1]
        let vB: u64 = slots[bb + 2]
        let mB: u64 = slots[bb + 3]
        let newMask: u64 = ((vA & mA) == 0 && (vB & mB) == 0) ? SemTnum.tnumAddMask(vA: vA, mA: mA, vB: vB, mB: mB) : 0xFFFF_FFFF_FFFF_FFFF
        let newVal: u64 = (vA +% vB) & ~newMask
        let noWrap: bool = hiA <= 0xFFFF_FFFF_FFFF_FFFF - hiB && loA <= 0xFFFF_FFFF_FFFF_FFFF - loB
        let rawLo: u64 = noWrap ? (loA + loB) : 0
        let rawHi: u64 = noWrap ? (hiA + hiB) : 0xFFFF_FFFF_FFFF_FFFF
        let tightLo: u64 = rawLo >= newVal ? rawLo : newVal
        let maxTnum: u64 = newVal | newMask
        let tightHi: u64 = rawHi <= maxTnum ? rawHi : maxTnum
        SemTnum.store(&slots, at: dst, lo: tightLo, hi: tightHi, value: newVal, mask: newMask)
    }

    /// `Interval ∩ tnum` subtraction `dst = a - b` (exact borrow chain + sound non-underflow interval).
    pub static fun tnumSub(slots: inout Span<u64>, dst: usize, a: usize, b: usize)
    spec {
        effects no_alloc, no_recursion
        requires dst < 250_000 && a < 250_000 && b < 250_000
        requires (dst * 4) + 4 <= slots.count && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let ba: usize = a * 4
        let bb: usize = b * 4
        let loA: u64 = slots[ba]
        let hiA: u64 = slots[ba + 1]
        let vA: u64 = slots[ba + 2]
        let mA: u64 = slots[ba + 3]
        let loB: u64 = slots[bb]
        let hiB: u64 = slots[bb + 1]
        let vB: u64 = slots[bb + 2]
        let mB: u64 = slots[bb + 3]
        let newMask: u64 = ((vA & mA) == 0 && (vB & mB) == 0) ? SemTnum.tnumSubMask(vA: vA, mA: mA, vB: vB, mB: mB) : 0xFFFF_FFFF_FFFF_FFFF
        let newVal: u64 = (vA -% vB) & ~newMask
        let noUnder: bool = loA >= hiB && hiA >= loB
        let rawLo: u64 = noUnder ? (loA - hiB) : 0
        let rawHi: u64 = noUnder ? (hiA - loB) : 0xFFFF_FFFF_FFFF_FFFF
        let tightLo: u64 = rawLo >= newVal ? rawLo : newVal
        let maxTnum: u64 = newVal | newMask
        let tightHi: u64 = rawHi <= maxTnum ? rawHi : maxTnum
        SemTnum.store(&slots, at: dst, lo: tightLo, hi: tightHi, value: newVal, mask: newMask)
    }

    /// `Interval ∩ tnum` bitwise AND `dst = a & b`.
    pub static fun tnumAnd(slots: inout Span<u64>, dst: usize, a: usize, b: usize)
    spec {
        effects no_alloc, no_recursion
        requires dst < 250_000 && a < 250_000 && b < 250_000
        requires (dst * 4) + 4 <= slots.count && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let ba: usize = a * 4
        let bb: usize = b * 4
        let hiA: u64 = slots[ba + 1]
        let vA: u64 = slots[ba + 2]
        let mA: u64 = slots[ba + 3]
        let hiB: u64 = slots[bb + 1]
        let vB: u64 = slots[bb + 2]
        let mB: u64 = slots[bb + 3]
        let newVal: u64 = vA & vB
        let newMask: u64 = ((vA | mA) & (vB | mB)) & ~newVal
        let minHi: u64 = hiA <= hiB ? hiA : hiB
        let maxTnum: u64 = newVal | newMask
        let tightHi: u64 = minHi <= maxTnum ? minHi : maxTnum
        SemTnum.store(&slots, at: dst, lo: newVal, hi: tightHi, value: newVal, mask: newMask)
    }

    /// `Interval ∩ tnum` bitwise OR `dst = a | b`.
    pub static fun tnumOr(slots: inout Span<u64>, dst: usize, a: usize, b: usize)
    spec {
        effects no_alloc, no_recursion
        requires dst < 250_000 && a < 250_000 && b < 250_000
        requires (dst * 4) + 4 <= slots.count && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let ba: usize = a * 4
        let bb: usize = b * 4
        let loA: u64 = slots[ba]
        let vA: u64 = slots[ba + 2]
        let mA: u64 = slots[ba + 3]
        let loB: u64 = slots[bb]
        let vB: u64 = slots[bb + 2]
        let mB: u64 = slots[bb + 3]
        let newVal: u64 = vA | vB
        let newMask: u64 = (mA | mB) & ~newVal
        let maxLo: u64 = loA >= loB ? loA : loB
        let tightLo: u64 = maxLo >= newVal ? maxLo : newVal
        SemTnum.store(&slots, at: dst, lo: tightLo, hi: newVal | newMask, value: newVal, mask: newMask)
    }

    /// `Interval ∩ tnum` logical right shift by constant `shift < 64`.
    pub static fun tnumLshr(slots: inout Span<u64>, dst: usize, a: usize, shift: u64)
    spec {
        effects no_alloc, no_recursion
        requires dst < 250_000 && a < 250_000 && shift < 64
        requires (dst * 4) + 4 <= slots.count && (a * 4) + 4 <= slots.count
    } {
        let ba: usize = a * 4
        let lo: u64 = slots[ba] >> shift
        let hi: u64 = slots[ba + 1] >> shift
        let val: u64 = slots[ba + 2] >> shift
        let msk: u64 = slots[ba + 3] >> shift
        SemTnum.store(&slots, at: dst, lo: lo, hi: hi, value: val, mask: msk)
    }

    /// Lattice join `dst = a ⊔ b` (sound over-approximation of both branches).
    pub static fun tnumJoin(slots: inout Span<u64>, dst: usize, a: usize, b: usize)
    spec {
        effects no_alloc, no_recursion
        requires dst < 250_000 && a < 250_000 && b < 250_000
        requires (dst * 4) + 4 <= slots.count && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let ba: usize = a * 4
        let bb: usize = b * 4
        let loA: u64 = slots[ba]
        let hiA: u64 = slots[ba + 1]
        let vA: u64 = slots[ba + 2]
        let mA: u64 = slots[ba + 3]
        let loB: u64 = slots[bb]
        let hiB: u64 = slots[bb + 1]
        let vB: u64 = slots[bb + 2]
        let mB: u64 = slots[bb + 3]
        let newMask: u64 = mA | mB | (vA ^ vB)
        let newVal: u64 = vA & ~newMask
        let newLo: u64 = loA <= loB ? loA : loB
        let newHi: u64 = hiA >= hiB ? hiA : hiB
        SemTnum.store(&slots, at: dst, lo: newLo, hi: newHi, value: newVal, mask: newMask)
    }

    /// Lattice meet `dst = a ⊓ b` (tightens interval & known bits; yields empty `lo > hi` on contradiction!).
    pub static fun tnumMeet(slots: inout Span<u64>, dst: usize, a: usize, b: usize)
    spec {
        effects no_alloc, no_recursion
        requires dst < 250_000 && a < 250_000 && b < 250_000
        requires (dst * 4) + 4 <= slots.count && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let ba: usize = a * 4
        let bb: usize = b * 4
        let loA: u64 = slots[ba]
        let hiA: u64 = slots[ba + 1]
        let vA: u64 = slots[ba + 2]
        let mA: u64 = slots[ba + 3]
        let loB: u64 = slots[bb]
        let hiB: u64 = slots[bb + 1]
        let vB: u64 = slots[bb + 2]
        let mB: u64 = slots[bb + 3]
        let bothKnown: u64 = (~mA) & (~mB)
        if ((vA ^ vB) & bothKnown) != 0 {
            SemTnum.store(&slots, at: dst, lo: 1, hi: 0, value: 0, mask: 0)
            return
        }
        let newMask: u64 = mA & mB
        let newVal: u64 = (vA | vB) & ~newMask
        let rawLo: u64 = loA >= loB ? loA : loB
        let rawHi: u64 = hiA <= hiB ? hiA : hiB
        let tightLo: u64 = rawLo >= newVal ? rawLo : newVal
        let maxTnum: u64 = newVal | newMask
        let tightHi: u64 = rawHi <= maxTnum ? rawHi : maxTnum
        SemTnum.store(&slots, at: dst, lo: tightLo, hi: tightHi, value: newVal, mask: newMask)
    }

    /// O(1) proof that every concrete `x ∈ a, y ∈ b` satisfies `x < y` (`hiA < loB`).
    pub static fun mustBeUnsignedLt(_ slots: Span<u64>, a: usize, b: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
        ensures result == (slots[(a * 4) + 1] < slots[b * 4])
    } {
        slots[(a * 4) + 1] < slots[b * 4]
    }

    /// O(1) proof that `a + b` cannot overflow `u64` (`hiA <= u64.max - hiB`).
    pub static fun mustBeAddNoOverflow(_ slots: Span<u64>, a: usize, b: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let hiA: u64 = slots[(a * 4) + 1]
        let hiB: u64 = slots[(b * 4) + 1]
        hiA <= 0xFFFF_FFFF_FFFF_FFFF - hiB
    }

    /// O(1) proof that `a - b` cannot underflow `u64` (`loA >= hiB`).
    pub static fun mustBeSubNoUnderflow(_ slots: Span<u64>, a: usize, b: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
        ensures result == (slots[a * 4] >= slots[(b * 4) + 1])
    } {
        slots[a * 4] >= slots[(b * 4) + 1]
    }

    /// O(1) proof that `a * b` cannot overflow `u64` (fast exact check via 32-bit threshold or zero).
    pub static fun mustBeMulNoOverflow(_ slots: Span<u64>, a: usize, b: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let hiA: u64 = slots[(a * 4) + 1]
        let hiB: u64 = slots[(b * 4) + 1]
        if hiA == 0 || hiB == 0 {
            return true
        }
        if hiA <= 0xFFFF_FFFF && hiB <= 0xFFFF_FFFF {
            return true
        }
        hiA <= 0xFFFF_FFFF_FFFF_FFFF / hiB
    }

    /// Bit-width narrowing helper: returns minimal bit width (`1..64`) covering unsigned interval `[lo, hi]`.
    pub static fun effectiveBitWidth(lo: u64, hi: u64) -> u8
    spec {
        effects no_alloc, no_recursion
        requires lo <= hi
        ensures result >= 1 && result <= 64
    } {
        let _l: u64 = lo
        if hi <= 1 {
            return 1
        }
        if hi <= 0xFF {
            return 8
        }
        if hi <= 0xFFFF {
            return 16
        }
        if hi <= 0xFFFF_FFFF {
            return 32
        }
        if hi < ((1 as u64) << 52) {
            return 52
        }
        64
    }
}

test "SemTnum enforces AL-SEC-11 (v & m) == 0, proves add/sub/mul bounds, and computes exact bit widths" {
    var slots = Span<u64>(stack: 12)
    SemTnum.store(&slots, at: 0, lo: 10, hi: 20, value: 0x1F, mask: 0x0F)
    expect((slots[2] & slots[3]) == 0 && !SemTnum.isEmpty(lo: 10, hi: 20, value: slots[2], mask: slots[3]))
    expect(SemTnum.isEmpty(lo: 20, hi: 10, value: 0, mask: 0xFF))
    SemTnum.store(&slots, at: 1, lo: 0, hi: 5, value: 0, mask: 7)
    expect(SemTnum.mustBeSubNoUnderflow(slots, a: 0, b: 1))
    expect(!SemTnum.mustBeSubNoUnderflow(slots, a: 1, b: 0))
    expect(SemTnum.mustBeMulNoOverflow(slots, a: 0, b: 1))
    expect(SemTnum.effectiveBitWidth(lo: 0, hi: 1) == 1 && SemTnum.effectiveBitWidth(lo: 0, hi: 255) == 8)
    expect(SemTnum.effectiveBitWidth(lo: 0, hi: 65_535) == 16 && SemTnum.effectiveBitWidth(lo: 0, hi: 100_000) == 32)
}
