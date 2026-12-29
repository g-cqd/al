/// Formally verified Swift-`@Observable`-style fine-grained reactive observation (`proven`, `no_alloc`).
///
/// Tracks per-property reads and mutations using single-cycle 64-bit bitmasks (`u64`, up to 64 tracked
/// properties per `@derive(Observable)` model) and bridges directly into `DirtyLayoutCache` so ONLY views
/// that actually read a mutated property are invalidated.
///
/// ```al
/// var reg = ObservationRegistrar()
/// reg.beginTracking()
/// reg.access(fieldMask: 1)
/// reg.endTracking() == 1
/// ```
proven mod al.std.ui.core.observation

use al.std.core.ops
use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream
use al.std.ui.core.layout_cache

/// Zero-allocation per-model observation registrar for `@derive(Observable)` structs (`proven`).
pub struct ObservationRegistrar: Equatable, TextOutputStreamable, Sendable {
    var trackedMask: u64
    var dirtyMask: u64
    var pendingWillSetMask: u64
    var version: u64
    var trackingActive: bool

    /// Creates a clean `ObservationRegistrar` with zero tracked or dirty fields.
    pub init()
    spec {
        effects no_alloc, no_recursion
        ensures result.trackedMask == 0 && result.dirtyMask == 0 && result.version == 0 && !result.trackingActive
    } {
        ObservationRegistrar(trackedMask: 0, dirtyMask: 0, pendingWillSetMask: 0, version: 0, trackingActive: false)
    }

    /// Starts a fine-grained observation tracking scope (mirrors Swift `withObservationTracking`).
    pub mutating fun beginTracking()
    spec {
        effects no_alloc, no_recursion
        ensures self.trackingActive && self.trackedMask == 0
    } {
        self.trackedMask = 0
        self.trackingActive = true
    }

    /// Ends the active tracking scope and returns the bitmask of every property accessed during the scope.
    pub mutating fun endTracking() -> u64
    spec {
        effects no_alloc, no_recursion
        ensures !self.trackingActive && result == self.trackedMask
    } {
        self.trackingActive = false
        self.trackedMask
    }

    /// Records a property read (`fieldMask` bit) when inside an active tracking scope.
    pub mutating fun access(fieldMask: u64)
    spec { effects no_alloc, no_recursion } {
        guard self.trackingActive else {
            return
        }
        self.trackedMask |= fieldMask
    }

    /// Marks `fieldMask` as entering mutation (paired with `didSet`).
    pub mutating fun willSet(fieldMask: u64)
    spec { effects no_alloc, no_recursion } {
        self.pendingWillSetMask |= fieldMask
    }

    /// Completes mutation of `fieldMask`, marks it dirty, and advances the monotonic generation counter.
    pub mutating fun didSet(fieldMask: u64)
    spec { effects no_alloc, no_recursion } {
        self.pendingWillSetMask &= 0xFFFF_FFFF_FFFF_FFFF ^ fieldMask
        self.dirtyMask |= fieldMask
        self.version +%= 1
    }

    /// Returns `true` iff any property in `observedMask` has mutated since the last `consumeDirty()`.
    pub fun needsInvalidation(observedMask: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == ((self.dirtyMask & observedMask) != 0)
    } {
        (self.dirtyMask & observedMask) != 0
    }

    /// Returns the number of distinct properties currently marked dirty (single ARM64 `cnt` / x86 `popcnt`).
    pub fun dirtyFieldCount() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= 64
    } {
        Bits.popcount64(self.dirtyMask) as usize
    }

    /// Returns the current dirty property bitmask and clears it for the next frame.
    pub mutating fun consumeDirty() -> u64
    spec {
        effects no_alloc, no_recursion
        ensures self.dirtyMask == 0
    } {
        let mask: u64 = self.dirtyMask
        self.dirtyMask = 0
        mask
    }

    /// Returns the monotonic mutation generation counter.
    pub fun currentVersion() -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result == self.version
    } { self.version }

    /// `TextOutputStreamable`: streams `"ObservationRegistrar(version=<v>, dirty=0x<hex>, tracked=0x<hex>, active=<b?>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"ObservationRegistrar(version=")
            && TextStreamFmt.writeU64(to: &out, self.version)
            && TextStreamFmt.writeText(to: &out, b", dirty=0x")
            && TextStreamFmt.writeHex(to: &out, self.dirtyMask)
            && TextStreamFmt.writeText(to: &out, b", tracked=0x")
            && TextStreamFmt.writeHex(to: &out, self.trackedMask)
            && TextStreamFmt.writeText(to: &out, self.trackingActive ? b", active=true)" : b", active=false)")
    }

    /// Formats this registrar's diagnostic state into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
}

/// Bridges `@derive(Observable)` property bitmasks directly into `DirtyLayoutCache` (`proven`, `no_alloc`).
pub struct ObservationDependencyTable {
    /// Stores the bitmask of properties observed by UI scene node `node`.
    pub static fun recordViewDependencies(node: u32, observedMask: u64, viewMasks: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires (node as usize) < viewMasks.count
    } {
        viewMasks[node as usize] = observedMask
    }

    /// Invalidates ONLY UI nodes whose observed property mask overlaps `dirtyMask` (plus their ancestors).
    /// Returns the exact count of directly invalidated UI nodes.
    pub static fun propagateMutation(
        dirtyMask: u64, viewCount: usize, _ viewMasks: Span<u64>,
        _ parents: Span<u32>, layoutDirtyBits: inout Span<u64>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires viewCount <= viewMasks.count && viewCount <= DirtyLayoutCache.maxNodes
        ensures result <= viewCount
    } {
        guard dirtyMask != 0 else {
            return 0
        }
        var invalidated: usize = 0
        for i in 0..viewCount {
            if (viewMasks[i] & dirtyMask) != 0 {
                DirtyLayoutCache.markDirtyWithAncestors(node: i as u32, parents, &layoutDirtyBits)
                invalidated +%= 1
            }
        }
        invalidated
    }
}

test "ObservationRegistrar tracks per-property reads and bridges fine-grained invalidation to DirtyLayoutCache" {
    let keyCount: u64 = 1 << 0
    let keyTitle: u64 = 1 << 1
    let keyTheme: u64 = 1 << 2

    var reg = ObservationRegistrar()
    // View 3 reads ONLY `count`; View 4 reads ONLY `title`
    reg.beginTracking()
    reg.access(fieldMask: keyCount)
    let view3Mask: u64 = reg.endTracking()

    reg.beginTracking()
    reg.access(fieldMask: keyTitle)
    let view4Mask: u64 = reg.endTracking()

    expect(view3Mask == keyCount && view4Mask == keyTitle)

    // Mutate ONLY `count` -> View 3 invalidates, View 4 stays 100% clean.
    reg.willSet(fieldMask: keyCount)
    reg.didSet(fieldMask: keyCount)
    expect(reg.currentVersion() == 1 && reg.dirtyFieldCount() == 1)
    expect(reg.needsInvalidation(observedMask: view3Mask))
    expect(!reg.needsInvalidation(observedMask: view4Mask))
    expect(!reg.needsInvalidation(observedMask: keyTheme))

    // Bridge directly into DirtyLayoutCache (tree: 0 -> {1 -> 3, 2 -> 4})
    var parents = Span<u32>(stack: 5)
    parents[0] = 0xFFFF_FFFF
    parents[1] = 0
    parents[2] = 0
    parents[3] = 1
    parents[4] = 2
    var viewMasks = Span<u64>(stack: 5)
    ObservationDependencyTable.recordViewDependencies(node: 3, observedMask: view3Mask, &viewMasks)
    ObservationDependencyTable.recordViewDependencies(node: 4, observedMask: view4Mask, &viewMasks)
    var dirtyBits = Span<u64>(stack: 64)
    DirtyLayoutCache.clearAll(&dirtyBits)

    let dirty: u64 = reg.consumeDirty()
    expect(dirty == keyCount && reg.dirtyFieldCount() == 0)
    let hitCount: usize = ObservationDependencyTable.propagateMutation(
        dirtyMask: dirty, viewCount: 5, viewMasks, parents, &dirtyBits
    )
    expect(hitCount == 1)
    expect(DirtyLayoutCache.isDirty(node: 3, dirtyBits) && DirtyLayoutCache.isDirty(node: 1, dirtyBits) && DirtyLayoutCache.isDirty(node: 0, dirtyBits))
    expect(!DirtyLayoutCache.isDirty(node: 2, dirtyBits) && !DirtyLayoutCache.isDirty(node: 4, dirtyBits))
}
