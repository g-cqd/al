/// Cross-frame structural & explicit view identity and zero-allocation double-buffered
/// geometry snapshots (`al.std.ui.motion.transition_identity`) — primary type `TransitionStore`.
mod al.std.ui.motion.transition_identity

use al.std.graphics.render.render
use al.std.graphics.sdf.sdf
use al.std.math.float_math
use al.std.math.geometry

/// Stable 64-bit transition identity combining explicit (`matchedGeometry`) and structural tree paths.
pub struct TransitionID: Sendable {
    /// Non-zero 64-bit identity token (`0` represents an untracked view).
    pub let raw: u64

    /// Untracked sentinel identity (`raw == 0`).
    pub static fun none() -> TransitionID { TransitionID(raw: 0) }

    /// Derives a non-zero structural identity from `parent`, `childIndex`, and view `tag` (FNV-1a mix).
    pub static fun structural(parent: u64, childIndex: u32, tag: u32) -> TransitionID {
        let seed: u64 = parent == 0 ? 14_695_981_039_346_656_037 : parent
        let h1: u64 = (seed ^ ((childIndex as u64) +% 1)) *% 1_099_511_628_211
        let h2: u64 = (h1 ^ ((tag as u64) << 17)) *% 1_099_511_628_211
        let mixed: u64 = h2 ^ (h2 >> 33)
        TransitionID(raw: mixed == 0 ? 1 : mixed)
    }

    /// Derives a non-zero explicit identity for `matchedGeometry(id:in:)` across structural branches.
    pub static fun explicit(namespaceId: u64, itemId: u64) -> TransitionID {
        if itemId == 0 {
            return TransitionID(raw: 0)
        }
        let h1: u64 = (namespaceId ^ 0x9E37_79B9_7F4A_7C15) *% 1_099_511_628_211
        let h2: u64 = (h1 ^ itemId) *% 1_099_511_628_211
        let mixed: u64 = (h2 ^ (h2 >> 29)) | 0x8000_0000_0000_0000
        TransitionID(raw: mixed == 0 ? 1 : mixed)
    }

    /// Resolves effective identity: explicit `matchedGeometry` ID takes precedence over structural path.
    pub static fun resolve(explicitId: u64, structuralId: u64) -> TransitionID {
        if explicitId != 0 {
            return TransitionID(raw: explicitId)
        }
        TransitionID(raw: structuralId)
    }

    /// `true` when this identity is valid and tracked (`raw != 0`, computed property).
    pub var valid: bool { self.raw != 0 }

    /// Returns `true` when this identity is valid and tracked (`raw != 0`).
    pub fun isValid() -> bool { self.raw != 0 }
}

/// Captured per-view geometry and shape metadata for one frame.
pub struct GeometrySnapshot: Sendable {
    /// Resolved 64-bit view or matched-geometry identity (`0` if empty/missing).
    pub let id: u64
    /// Layout frame in window points.
    pub let frame: Rect
    /// Effective corner radius in points (clamped non-negative).
    pub let radius: f32
    /// Corner curve model (`AppleContinuous`, `Circular`, or `Superellipse`).
    pub let cornerCurve: CornerCurve
    /// Effective opacity in `[0.0, 1.0]`.
    pub let opacity: f32
    /// Shape family discriminator (`0` roundedRect, `1` circle, `2` capsule, `3` superellipse, `4` diamond, `5` symbol).
    pub let shapeKind: u32
    /// Content/symbol identity hash for detecting symbol replacement across frames.
    pub let symbolHash: u64

    /// Empty sentinel snapshot (`id == 0`).
    pub static fun empty() -> GeometrySnapshot {
        GeometrySnapshot(
            id: 0, frame: Rect(x: 0.0, y: 0.0, width: 0.0, height: 0.0), radius: 0.0,
            cornerCurve: CornerCurve.appleContinuous(), opacity: 0.0, shapeKind: 0, symbolHash: 0
        )
    }

    /// Constructs a sanitized geometry snapshot safe against NaN/Inf inputs.
    pub static fun create(
        id: u64, frame: Rect, radius: f32, cornerCurve: CornerCurve,
        opacity: f32 = 1.0, shapeKind: u32 = 0, symbolHash: u64 = 0
    ) -> GeometrySnapshot {
        let safeR: f32 = FloatMath.max(FloatMath.sanitize(radius, fallback: 0.0), 0.0)
        let safeOp: f32 = FloatMath.clamp(FloatMath.sanitize(opacity, fallback: 1.0), lower: 0.0, upper: 1.0)
        GeometrySnapshot(
            id: id, frame: frame, radius: safeR, cornerCurve: cornerCurve,
            opacity: safeOp, shapeKind: shapeKind, symbolHash: symbolHash
        )
    }

    /// Empty sentinel snapshot (`static var` enabling `let s: GeometrySnapshot = .emptySnapshot`).
    pub static var emptySnapshot: GeometrySnapshot { GeometrySnapshot.empty() }

    /// `true` when this snapshot holds a valid recorded entry (`id != 0`, computed property).
    pub var valid: bool { self.id != 0 }

    /// Returns `true` when this snapshot holds a valid recorded entry (`id != 0`).
    pub fun isValid() -> bool { self.id != 0 }
}

/// Zero-allocation double-buffered cross-frame geometry store (`O(1)` frame swap, bounded probing).
///
/// Pre-allocates two flat SoA banks (previous frame & current frame) so recording and looking up
/// previous-frame bounds during layout/render allocates zero bytes per frame.
pub linear struct TransitionStore {
    let bank0: u64
    let bank1: u64
    /// Power-of-two slot capacity of each double-buffered geometry bank (`32..4096`).
    pub let capacity: u32
    let mask: u32
    var activeBank: u32
    var generation: u32

    invariant {
        self.capacity >= 32 && self.capacity <= 4096
            && self.mask == self.capacity - 1
            && self.activeBank <= 1
            && self.generation >= 1 && self.generation <= 4_000_000_000
    }

    private static fun clampPowerOfTwo(_ requested: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 32 && result <= 4096
    } {
        if requested <= 32 {
            return 32
        }
        if requested <= 64 {
            return 64
        }
        if requested <= 128 {
            return 128
        }
        if requested <= 256 {
            return 256
        }
        if requested <= 512 {
            return 512
        }
        if requested <= 1024 {
            return 1024
        }
        if requested <= 2048 {
            return 2048
        }
        4096
    }

    /// Allocates a double-buffered geometry store with power-of-two `capacity` (`32..4096`, default `256`).
    pub init(capacity: u32 = 256) {
        let cap: u32 = TransitionStore.clampPowerOfTwo(capacity)
        // 16 u32 lanes per entry = 64 bytes (exact Apple Silicon cache line per slot):
        // [0..1] id:u64, [2..3] symbolHash:u64, [4] gen:u32, [5] shapeKind:u32, [6] curveMode:u32,
        // [7] reserved, [8..15] f32: x, y, w, h, radius, curveExp, opacity, pad
        let words: u64 = (cap as u64) * 16
        Self(
            bank0: unsafe { allocateZeroed(words, stride: 4) },
            bank1: unsafe { allocateZeroed(words, stride: 4) },
            capacity: cap,
            mask: cap - 1,
            activeBank: 0,
            generation: 1
        )
    }

    /// Returns the active frame generation counter (`>= 1`).
    pub fun currentGeneration() -> u32 { self.generation }

    /// Releases both pre-allocated SoA banks.
    pub consuming fun release() {
        if self.bank0 != 0 {
            unsafe { UnsafeRawBuffer.free(self.bank0) }
        }
        if self.bank1 != 0 {
            unsafe { UnsafeRawBuffer.free(self.bank1) }
        }
    }

    private fun currentBuf() -> u64 { self.activeBank == 0 ? self.bank0 : self.bank1 }
    private fun previousBuf() -> u64 { self.activeBank == 0 ? self.bank1 : self.bank0 }

    private static fun zeroGenerations(_ buf: u64, _ cap: u32) spec { effects unsafe } {
        if buf == 0 {
            return
        }
        var i: u32 = 0
        for i < cap limit 4096 {
            UnsafeRawBuffer.store<u32>(buf, at: ((i as u64) * 16) + 4, 0)
            i += 1
        }
    }

    /// Advances to a new frame in `O(1)` by flipping active/previous banks (zero per-frame allocation).
    pub mutating fun beginFrame() {
        self.activeBank = self.activeBank == 0 ? 1 : 0
        if self.generation >= 4_000_000_000 {
            unsafe { TransitionStore.zeroGenerations(self.bank0, self.capacity) }
            unsafe { TransitionStore.zeroGenerations(self.bank1, self.capacity) }
            self.generation = 1
        } else {
            self.generation = self.generation + 1
        }
    }

    private static fun writeSlot(_ buf: u64, slot: u32, gen: u32, snap: GeometrySnapshot) spec { effects unsafe } {
        let base: u64 = (slot as u64) * 16
        UnsafeRawBuffer.store<u32>(buf, at: base, (snap.id & 0xFFFF_FFFF) as u32)
        UnsafeRawBuffer.store<u32>(buf, at: base + 1, ((snap.id >> 32) & 0xFFFF_FFFF) as u32)
        UnsafeRawBuffer.store<u32>(buf, at: base + 2, (snap.symbolHash & 0xFFFF_FFFF) as u32)
        UnsafeRawBuffer.store<u32>(buf, at: base + 3, ((snap.symbolHash >> 32) & 0xFFFF_FFFF) as u32)
        UnsafeRawBuffer.store<u32>(buf, at: base + 4, gen)
        UnsafeRawBuffer.store<u32>(buf, at: base + 5, snap.shapeKind)
        UnsafeRawBuffer.store<u32>(buf, at: base + 6, snap.cornerCurve.mode)
        UnsafeRawBuffer.store<f32>(buf, at: base + 8, snap.frame.x)
        UnsafeRawBuffer.store<f32>(buf, at: base + 9, snap.frame.y)
        UnsafeRawBuffer.store<f32>(buf, at: base + 10, snap.frame.width)
        UnsafeRawBuffer.store<f32>(buf, at: base + 11, snap.frame.height)
        UnsafeRawBuffer.store<f32>(buf, at: base + 12, snap.radius)
        UnsafeRawBuffer.store<f32>(buf, at: base + 13, snap.cornerCurve.exponent)
        UnsafeRawBuffer.store<f32>(buf, at: base + 14, snap.opacity)
    }

    private static fun readId(_ buf: u64, slot: u32) -> u64 spec { effects unsafe } {
        let base: u64 = (slot as u64) * 16
        let lo: u64 = UnsafeRawBuffer.load<u32>(buf, at: base) as u64
        let hi: u64 = UnsafeRawBuffer.load<u32>(buf, at: base + 1) as u64
        lo | (hi << 32)
    }

    private static fun readSlot(_ buf: u64, slot: u32) -> GeometrySnapshot spec { effects unsafe } {
        let base: u64 = (slot as u64) * 16
        let id: u64 = TransitionStore.readId(buf, slot: slot)
        let symLo: u64 = UnsafeRawBuffer.load<u32>(buf, at: base + 2) as u64
        let symHi: u64 = UnsafeRawBuffer.load<u32>(buf, at: base + 3) as u64
        let kind: u32 = UnsafeRawBuffer.load<u32>(buf, at: base + 5)
        let mode: u32 = UnsafeRawBuffer.load<u32>(buf, at: base + 6)
        let x: f32 = UnsafeRawBuffer.load<f32>(buf, at: base + 8)
        let y: f32 = UnsafeRawBuffer.load<f32>(buf, at: base + 9)
        let w: f32 = UnsafeRawBuffer.load<f32>(buf, at: base + 10)
        let h: f32 = UnsafeRawBuffer.load<f32>(buf, at: base + 11)
        let r: f32 = UnsafeRawBuffer.load<f32>(buf, at: base + 12)
        let exp: f32 = UnsafeRawBuffer.load<f32>(buf, at: base + 13)
        let op: f32 = UnsafeRawBuffer.load<f32>(buf, at: base + 14)
        GeometrySnapshot(
            id: id,
            frame: Rect(x: x, y: y, width: w, height: h),
            radius: r,
            cornerCurve: CornerCurve(mode: mode, exponent: exp),
            opacity: op,
            shapeKind: kind,
            symbolHash: symLo | (symHi << 32)
        )
    }

    /// Records `snapshot` into the current frame bank (`O(1)` average, zero allocations).
    pub mutating fun record(snapshot: GeometrySnapshot) -> bool {
        if snapshot.id == 0 {
            return false
        }
        let buf: u64 = self.currentBuf()
        if buf == 0 {
            return false
        }
        let start: u32 = ((snapshot.id ^ (snapshot.id >> 17)) as u32) & self.mask
        var probe: u32 = 0
        for probe < 16 limit 16 {
            let slot: u32 = (start + probe) & self.mask
            let gen: u32 = unsafe { UnsafeRawBuffer.load<u32>(buf, at: ((slot as u64) * 16) + 4) }
            if gen != self.generation || unsafe { TransitionStore.readId(buf, slot: slot) } == snapshot.id {
                unsafe { TransitionStore.writeSlot(buf, slot: slot, gen: self.generation, snap: snapshot) }
                return true
            }
            probe += 1
        }
        false
    }

    private static fun lookupInBank(_ buf: u64, targetGen: u32, id: u64, mask: u32) -> GeometrySnapshot spec { effects unsafe } {
        if buf == 0 || id == 0 || targetGen == 0 {
            return GeometrySnapshot.empty()
        }
        let start: u32 = ((id ^ (id >> 17)) as u32) & mask
        var probe: u32 = 0
        for probe < 16 limit 16 {
            let slot: u32 = (start + probe) & mask
            let gen: u32 = UnsafeRawBuffer.load<u32>(buf, at: ((slot as u64) * 16) + 4)
            if gen != targetGen {
                return GeometrySnapshot.empty()
            }
            if TransitionStore.readId(buf, slot: slot) == id {
                return TransitionStore.readSlot(buf, slot: slot)
            }
            probe += 1
        }
        GeometrySnapshot.empty()
    }

    /// Looks up the previous frame's snapshot for `id` (`GeometrySnapshot.empty()` if newly inserted).
    pub fun previous(id: u64) -> GeometrySnapshot {
        if self.generation <= 1 {
            return GeometrySnapshot.empty()
        }
        unsafe { TransitionStore.lookupInBank(self.previousBuf(), targetGen: self.generation - 1, id: id, mask: self.mask) }
    }

    /// Looks up the current frame's snapshot for `id` (used by `matchedGeometry` consumers in the same frame).
    pub fun current(id: u64) -> GeometrySnapshot {
        unsafe { TransitionStore.lookupInBank(self.currentBuf(), targetGen: self.generation, id: id, mask: self.mask) }
    }

    /// Convenience lookup for `matchedGeometry(id:in:)` checking current frame first, then previous frame.
    pub fun matchedSource(namespaceId: u64, itemId: u64) -> GeometrySnapshot {
        let mid: u64 = TransitionID.explicit(namespaceId: namespaceId, itemId: itemId).raw
        let cur: GeometrySnapshot = self.current(id: mid)
        if cur.isValid() {
            return cur
        }
        self.previous(id: mid)
    }
}

suite "al.std.ui.motion.transition_identity cross-frame store" {
    test "structural vs explicit IDs and zero-alloc double-buffered frame swap" {
        let sA = TransitionID.structural(parent: 0, childIndex: 0, tag: 11)
        let sB = TransitionID.structural(parent: 0, childIndex: 1, tag: 11)
        let exp = TransitionID.explicit(namespaceId: 42, itemId: 7)
        let resolved = TransitionID.resolve(explicitId: exp.raw, structuralId: sA.raw)

        var store = TransitionStore(capacity: 64)
        let snap1 = GeometrySnapshot.create(
            id: sA.raw,
            frame: Rect(x: 10.0, y: 20.0, width: 120.0, height: 44.0),
            radius: 12.0,
            cornerCurve: CornerCurve.appleContinuous(),
            opacity: 1.0,
            shapeKind: 0,
            symbolHash: 0xABCD
        )
        let ok1: bool = store.record(snapshot: snap1)
        let ok2: bool = store.record(snapshot: GeometrySnapshot.create(
                id: exp.raw,
                frame: Rect(x: 200.0, y: 80.0, width: 60.0, height: 60.0),
                radius: 30.0,
                cornerCurve: CornerCurve.circular(),
                opacity: 0.9,
                shapeKind: 1,
                symbolHash: 0x1234
        ))

        // Advance to frame 2: frame 1 entries become previous(), current() starts clean.
        store.beginFrame()
        let prevA: GeometrySnapshot = store.previous(id: sA.raw)
        let currA: GeometrySnapshot = store.current(id: sA.raw)
        let matched: GeometrySnapshot = store.matchedSource(namespaceId: 42, itemId: 7)

        // Advance to frame 3 without re-recording sA: previous() must now be empty (no stale leak).
        store.beginFrame()
        let expiredA: GeometrySnapshot = store.previous(id: sA.raw)
        store.release()

        expect(sA.isValid())
        expect(sB.isValid())
        expect(sA.raw != sB.raw)
        expect(resolved.raw == exp.raw)
        expect(ok1)
        expect(ok2)
        expect(prevA.isValid())
        expect(!currA.isValid())
        expect(!expiredA.isValid())
        expect(FloatMath.isApproximatelyEqual(prevA.frame.x, 10.0, tolerance: 0.001))
        expect(prevA.symbolHash == 0xABCD)
        expect(matched.isValid())
        expect(FloatMath.isApproximatelyEqual(matched.radius, 30.0, tolerance: 0.001))
    }
}
