/// Verified hardened slab allocator (`RegionSlab`) with out-of-band bitmap metadata, guard-page layout,
/// quarantine/zero-on-free for secret regions (`StarMalloc`, OOPSLA 2024), and region-owner disentanglement
/// checks (`DisLog`, POPL 2024) plus linear `SlabToken` ownership witnesses.
///
/// ```al
/// let total: u64 = RegionSlab.segmentTotalBytes(slotBytes: 64, slotCount: 16, guardPageBytes: 16_384)
/// let off3: u64 = RegionSlab.slotByteOffset(slot: 3, slotBytes: 64, slotCount: 16, guardPageBytes: 16_384)
/// expect(total > 32_768 && off3 == 16_384 +% 192)
/// ```
proven mod al.std.core.region_slab

use al.std.crypto.constant_time

/// Linear ownership witness proving a live slab allocation must be explicitly freed or transferred.
pub linear struct SlabToken {
    /// Owning region identifier that issued this token.
    pub let ownerRegionId: u32
    /// Zero-based slot index (`0..<slotCount`) within the owning slab.
    pub let slotIndex: u32
    /// Slab epoch generation active when this token was minted.
    pub let generation: u32

    /// Discharges a slab witness after its slot has been verified and reclaimed.
    pub consuming fun discharge()
    spec { effects no_alloc, no_recursion } {
        let _id: u32 = self.ownerRegionId
        let _slot: u32 = self.slotIndex
        let _gen: u32 = self.generation
    }
}

/// Out-of-band hardened region slab metadata (up to 64 fixed-size slots per slab segment).
///
/// Security invariants:
/// - **Out-of-band metadata (`allocBitmap` / `quarantineBitmap`):** stored outside the slot payload
///   region so buffer overflows inside a slot cannot corrupt allocator freelists (`StarMalloc`).
/// - **Disentanglement (`ownerRegionId`):** every allocation/free verifies the caller's region tag
///   matches `ownerRegionId`, preventing cross-task heap tangling (`DisLog`).
/// - **Guard-page layout (`segmentTotalBytes`):** reserves a leading and trailing guard page around
///   the data payload (`guardPageBytes = 16384` on Apple Silicon).
pub struct RegionSlab {
    /// Owning region identifier enforced by disentanglement checks (`DisLog`).
    pub let ownerRegionId: u32
    /// Fixed slot size in bytes (`8..65_536`, 8-byte aligned).
    pub let slotBytes: u32
    /// Total fixed slots managed by this slab segment (`1..64`).
    pub let slotCount: u32
    /// When `true`, reclaimed slots are wiped with `ConstantTime.wipe` and quarantined until epoch flush.
    pub let isSecretRegion: bool
    private var allocBitmap: u64
    private var quarantineBitmap: u64
    private var liveCount: u32
    /// Monotonic epoch generation incremented on every quarantine flush to invalidate stale tokens.
    pub var generation: u32

    invariant {
        self.slotBytes >= 8 && self.slotBytes <= 65_536 && (self.slotBytes & 7) == 0
            && self.slotCount >= 1 && self.slotCount <= 64
            && self.liveCount <= self.slotCount
            && (self.allocBitmap & self.quarantineBitmap) == 0
    }

    /// Current number of live allocated slots in this slab.
    pub fun liveSlotCount() -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == self.liveCount
    } {
        self.liveCount
    }

    /// Creates a hardened slab owned by `ownerRegionId` with `slotCount` slots of `slotBytes` bytes.
    pub static fun create(
        ownerRegionId: u32,
        slotBytes: u32,
        slotCount: u32,
        isSecretRegion: bool
    ) -> RegionSlab
    spec {
        effects no_alloc, no_recursion
        requires slotBytes >= 8 && slotBytes <= 65_536
        requires (slotBytes & 7) == 0
        requires slotCount >= 1 && slotCount <= 64
        ensures result.ownerRegionId == ownerRegionId
        ensures result.slotBytes == slotBytes
        ensures result.slotCount == slotCount
        ensures result.allocBitmap == 0
        ensures result.quarantineBitmap == 0
        ensures result.liveCount == 0
        ensures result.generation == 1
    } {
        RegionSlab(
            ownerRegionId: ownerRegionId,
            slotBytes: slotBytes,
            slotCount: slotCount,
            isSecretRegion: isSecretRegion,
            allocBitmap: 0,
            quarantineBitmap: 0,
            liveCount: 0,
            generation: 1
        )
    }

    /// Computes total mapped segment size including leading + trailing guard pages (`guardPageBytes`).
    pub static fun segmentTotalBytes(slotBytes: u32, slotCount: u32, guardPageBytes: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires slotBytes >= 8 && slotBytes <= 65_536
        requires slotCount >= 1 && slotCount <= 64
        requires guardPageBytes >= 4_096 && guardPageBytes <= 65_536
        ensures result == (guardPageBytes as u64) * 2 + (slotBytes as u64) * (slotCount as u64)
    } {
        (guardPageBytes as u64) * 2 + (slotBytes as u64) * (slotCount as u64)
    }

    /// Byte offset of `slot` within the guarded segment (strictly past the leading guard page).
    pub static fun slotByteOffset(slot: u32, slotBytes: u32, slotCount: u32, guardPageBytes: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires slotBytes >= 8 && slotBytes <= 65_536
        requires slotCount >= 1 && slotCount <= 64
        requires slot < slotCount
        requires guardPageBytes >= 4_096 && guardPageBytes <= 65_536
        ensures result >= (guardPageBytes as u64)
    } {
        (guardPageBytes as u64) + (slot as u64) * (slotBytes as u64)
    }

    /// Number of currently live (allocated) slots in this slab.
    pub var allocatedCount: u32 { self.liveCount }

    /// Number of free (non-allocated, non-quarantined) slots remaining (`<= slotCount`).
    pub var freeSlotCount: u32 {
        let busy: u64 = self.allocBitmap | self.quarantineBitmap
        let used = (Bits.popcount64(busy) & 0xFFFF_FFFF) as u32
        self.slotCount >= used ? (self.slotCount -% used) : 0
    }

    /// `true` iff zero slots are currently live.
    pub var isEmpty: bool { self.liveCount == 0 }

    /// `true` iff all slots are either allocated or quarantined.
    pub var isFull: bool { self.freeSlotCount == 0 }

    /// O(1) hardware `ctz` (`Bits.trailingZeros64`) scan for the lowest available (non-allocated, non-quarantined) slot,
    /// returning `self.slotCount` when the slab is full.
    pub fun nextAvailableSlot() -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= self.slotCount
    } {
        let freeMask: u64 = ~(self.allocBitmap | self.quarantineBitmap)
        if freeMask == 0 {
            return self.slotCount
        }
        let idx = (Bits.trailingZeros64(freeMask) & 0xFFFF_FFFF) as u32
        idx < self.slotCount ? idx : self.slotCount
    }

    /// Returns `true` iff `slot` is currently free and not quarantined.
    pub fun isSlotAvailable(_ slot: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires slot < 64
        ensures result == (((self.allocBitmap | self.quarantineBitmap) & (1 << (slot as u64))) == 0)
    } {
        let mask: u64 = 1 << (slot as u64)
        ((self.allocBitmap | self.quarantineBitmap) & mask) == 0
    }

    /// Disentanglement guard (`DisLog`): verifies `callerRegionId` owns this slab.
    pub fun isDisentangledFor(callerRegionId: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.ownerRegionId == callerRegionId)
    } {
        self.ownerRegionId == callerRegionId
    }

    /// Reserves `slot` in the out-of-band allocation bitmap and increments `liveCount`.
    /// Callers must pass `slot < self.slotCount` where `isSlotAvailable(slot)` holds.
    pub mutating fun markAllocated(_ slot: u32, callerRegionId: u32) -> SlabToken
    spec {
        effects no_alloc, no_recursion
        requires callerRegionId == self.ownerRegionId
        requires self.slotCount >= 1 && self.slotCount <= 64
        requires slot < self.slotCount
        requires self.liveCount < self.slotCount
        requires ((self.allocBitmap | self.quarantineBitmap) & (1 << (slot as u64))) == 0
        ensures (self.allocBitmap & (1 << (slot as u64))) != 0
        ensures self.liveCount <= self.slotCount
        ensures result.ownerRegionId == self.ownerRegionId
        ensures result.slotIndex == slot
        ensures result.generation == self.generation
    } {
        let mask: u64 = 1 << (slot as u64)
        self.allocBitmap |= mask
        self.liveCount = self.liveCount + 1
        SlabToken(
            ownerRegionId: self.ownerRegionId,
            slotIndex: slot,
            generation: self.generation
        )
    }

    /// Reclaims `token`'s slot, consuming the linear witness, zeroing/quarantining when `isSecretRegion`
    /// is set (`StarMalloc` UAF + secret scrub hardening), and decrementing `liveCount`.
    pub mutating fun reclaim(_ token: consuming SlabToken, payload: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires token.ownerRegionId == self.ownerRegionId
        requires token.generation == self.generation
        requires self.slotCount >= 1 && self.slotCount <= 64
        requires token.slotIndex < self.slotCount
        requires self.liveCount >= 1 && self.liveCount <= self.slotCount
        requires (self.allocBitmap & (1 << (token.slotIndex as u64))) != 0
        requires payload.count <= 65_536
        ensures (self.allocBitmap & (1 << (token.slotIndex as u64))) == 0
        ensures self.liveCount < self.slotCount
    } {
        let mask: u64 = 1 << (token.slotIndex as u64)
        self.allocBitmap = self.allocBitmap & (~mask)
        if self.isSecretRegion {
            self.quarantineBitmap |= mask
            ConstantTime.wipe(&payload)
        }
        self.liveCount = self.liveCount - 1
        consume token.discharge()
    }

    /// Releases quarantined slots after an epoch drain and advances `generation` to invalidate stale handles.
    pub mutating fun flushQuarantine()
    spec {
        effects no_alloc, no_recursion
        requires self.generation < 0xFFFF_FFFF
        ensures self.quarantineBitmap == 0
        ensures self.generation > 0
    } {
        self.quarantineBitmap = 0
        self.generation = self.generation + 1
    }
}

#assert(reflect.sizeOf(SlabToken) == 24)
#assert(reflect.alignOf(SlabToken) == 8)
#assert(reflect.isLinear(SlabToken))
#assert(reflect.hasField(SlabToken, "ownerRegionId"))
#assert(reflect.hasField(SlabToken, "slotIndex"))
#assert(reflect.hasField(SlabToken, "generation"))
#assert(reflect.sizeOf(RegionSlab) == 64)
#assert(reflect.alignOf(RegionSlab) == 8)
#assert(!reflect.isLinear(RegionSlab))
#assert(reflect.isValueType(RegionSlab))
#assert(reflect.hasField(RegionSlab, "allocBitmap"))
#assert(reflect.hasField(RegionSlab, "quarantineBitmap"))

suite "RegionSlab StarMalloc+DisLog Hardening" {
    test "guard page layout, out-of-band alloc, secret zero-on-free & quarantine flush" {
        var slab = RegionSlab.create(
            ownerRegionId: 7,
            slotBytes: 64,
            slotCount: 16,
            isSecretRegion: true
        )
        let totalBytes: u64 = RegionSlab.segmentTotalBytes(slotBytes: 64, slotCount: 16, guardPageBytes: 16_384)
        let off3: u64 = RegionSlab.slotByteOffset(slot: 3, slotBytes: 64, slotCount: 16, guardPageBytes: 16_384)
        let tok: SlabToken = slab.markAllocated(3, callerRegionId: 7)
        var slotBuf = Span<u8>(stack: 8)
        slotBuf[0] = 0xAA
        slotBuf[7] = 0x55
        slab.reclaim(consume tok, payload: &slotBuf)
        let quarantinedAfterFree: bool = !slab.isSlotAvailable(3)
        slab.flushQuarantine()
        let availableAfterFlush: bool = slab.isSlotAvailable(3)
        expect(totalBytes == 33_792)
        expect(off3 == 16_576)
        expect(slotBuf[0] == 0)
        expect(slotBuf[7] == 0)
        expect(quarantinedAfterFree)
        expect(availableAfterFlush)
        expect(slab.liveSlotCount() == 0)
        expect(slab.generation == 2)
    }
}
