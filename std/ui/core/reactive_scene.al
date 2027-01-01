/// Fine-Grained Reactive Scene Coordinator (`al.std.ui.core.reactive_scene` — `W129-1` / `t1322`).
///
/// Connects `ObservationRegistrar` + `ObservationDependencyTable` -> `DirtyLayoutCache` +
/// `UISceneLayout.layoutDirty` (O(changed) leaf invalidation with ancestor propagation & Salsa
/// early-cutoff), `TransitionStore` cross-frame geometry snapshots (`0` allocs/frame), and
/// `DarwinA11yBridge.syncAndPostNotifications` / `pollAction` into one linear zero-leak coordinator.
///
/// ```al
/// var rs = ReactiveScene(capacity: 32)
/// defer { rs.release() }
/// rs.bindNode(node: 2, observedMask: 1)
/// rs.registrar.didSet(fieldMask: 1)
/// rs.commitModelChanges(parents: [0xFFFF_FFFF, 0, 1], viewCount: 3) == 1
/// ```
proven mod al.std.ui.core.reactive_scene

use al.std.graphics.sdf.sdf
use al.std.math.geometry
use al.std.ui.a11y.a11y_tree
use al.std.ui.a11y.darwin_bridge
use al.std.ui.core.arena
use al.std.ui.core.engine
use al.std.ui.core.layout_cache
use al.std.ui.core.observation
use al.std.ui.motion.transition_identity

/// Summary counters for one reactive incremental layout / transition / A11y sync pass.
pub struct ReactiveSyncStats: Equatable, Sendable {
    /// Number of leaf UI nodes invalidated by observed property mutations.
    pub var invalidatedLeaves: u32
    /// Number of UI nodes actually re-laid out by `UISceneLayout.layoutDirty` (`0` when clean!).
    pub var relaidOutNodes: u32
    /// Number of geometry snapshots captured into `TransitionStore`.
    pub var snapshotsRecorded: u32
    /// Number of native macOS VoiceOver notifications posted via `DarwinA11yBridge`.
    pub var a11yNotifications: u32

    /// Zero-initialized reactive sync statistics.
    pub static fun zero() -> ReactiveSyncStats
    spec { effects no_alloc, no_recursion } {
        ReactiveSyncStats(invalidatedLeaves: 0, relaidOutNodes: 0, snapshotsRecorded: 0, a11yNotifications: 0)
    }
}

/// Linear zero-per-frame-allocation reactive coordinator uniting `ObservationRegistrar`,
/// `DirtyLayoutCache`/`UISceneLayout.layoutDirty`, `TransitionStore`, and `DarwinA11yBridge`.
pub linear struct ReactiveScene {
    /// Per-property 64-bit observation registrar (`willSet`/`didSet`/`consumeDirty`).
    pub var registrar: ObservationRegistrar
    /// Cross-frame double-buffered `TransitionStore` for zero-alloc matched-geometry snapshots.
    pub var transitions: TransitionStore
    /// Native macOS VoiceOver bridge (`syncAndPostNotifications` + `pollAction`).
    pub let darwinA11y: DarwinA11yBridge
    /// Maximum tracked UI node capacity (`<= 4096`).
    pub let capacity: u32
    /// Monotonic reactive invalidation generation.
    pub var generation: u64
    let viewMasksPtr: u64
    let parentsPtr: u64
    let dirtyBitsPtr: u64

    /// Allocates pre-sized flat SoA buffers once (zero per-frame heap allocations).
    pub init(capacity: u32 = 512) {
        let cap: u32 = capacity < 32 ? 32 : (capacity > 4096 ? 4096 : capacity)
        Self(
            registrar: ObservationRegistrar(),
            transitions: TransitionStore(capacity: cap),
            darwinA11y: DarwinA11yBridge(capacity: cap),
            capacity: cap,
            generation: 0,
            viewMasksPtr: unsafe { allocateZeroed(cap as u64, stride: 8) },
            parentsPtr: unsafe { allocateZeroed(cap as u64, stride: 4) },
            dirtyBitsPtr: unsafe { allocateZeroed(DirtyLayoutCache.bitsetWords as u64, stride: 8) }
        )
    }

    /// Deterministically releases all backing buffers (`0` leaks).
    pub consuming fun release() {
        self.transitions.release()
        self.darwinA11y.release()
        if self.viewMasksPtr != 0 { unsafe { UnsafeRawBuffer.free(self.viewMasksPtr) } }
        if self.parentsPtr != 0 { unsafe { UnsafeRawBuffer.free(self.parentsPtr) } }
        if self.dirtyBitsPtr != 0 { unsafe { UnsafeRawBuffer.free(self.dirtyBitsPtr) } }
    }

    /// Attaches the native macOS `NSView` raw pointer to `DarwinA11yBridge` (no-op on non-macOS).
    pub fun attachA11yView(_ nsViewRaw: u64) spec { effects unsafe } {
        if nsViewRaw != 0 { self.darwinA11y.attachToView(nsViewRaw) }
    }

    /// Records the 64-bit property dependency mask observed by UI node `node` (`O(1)`, `no_alloc`).
    pub fun bindNode(node: u32, observedMask: u64) {
        if self.viewMasksPtr == 0 || node >= self.capacity { return }
        unsafe {
            var vm: *u64 = self.viewMasksPtr
            vm[node as u64] = observedMask
        }
    }

    /// Clears all recorded node dependency masks & dirty bits (`O(capacity)`, `no_alloc`).
    pub fun resetBindings() {
        if self.viewMasksPtr != 0 {
            unsafe {
                var vm: *u64 = self.viewMasksPtr
                for i in 0..(self.capacity as usize) { vm[i as u64] = 0 }
            }
        }
        if self.dirtyBitsPtr != 0 {
            unsafe {
                var db: *u64 = self.dirtyBitsPtr
                for w in 0..64 { db[w as u64] = 0 }
            }
        }
    }

    /// Copies the parent-pointer column out of `scene` into our pre-allocated `parentsPtr` (`O(N)`, `no_alloc`).
    pub fun syncParentsFromScene(_ scene: UIScene) -> usize {
        let hdr: u64 = unsafe { scene.headerAddress() }
        if hdr == 0 || self.parentsPtr == 0 { return 0 }
        let rawCnt = scene.nodeCount() as usize
        let cap = self.capacity as usize
        let n: usize = rawCnt <= cap ? rawCnt : cap
        unsafe {
            var pp: *u32 = self.parentsPtr
            for i in 0..n {
                pp[i as u64] = UISceneStore.loadU32(hdr, i as u32, UIColumn.parent)
            }
        }
        n
    }

    private static fun loadDirtyBits(ptr: u64, db: inout Span<u64>) spec { effects unsafe } {
        let src: *u64 = ptr
        for w in 0..64 { db[w] = src[w as u64] }
    }

    private static fun storeDirtyBits(ptr: u64, _ db: Span<u64>) spec { effects unsafe } {
        var dst: *u64 = ptr
        for w in 0..64 { dst[w as u64] = db[w] }
    }

    /// Propagates pending `ObservationRegistrar` dirty property bits against explicit `parents[0..viewCount]`
    /// into our internal `DirtyLayoutCache` bitset, returning the exact count of invalidated leaf nodes.
    pub mutating fun commitModelChanges(parents: Span<u32>, viewCount: usize) -> usize {
        let dirty: u64 = self.registrar.consumeDirty()
        if dirty == 0 || self.viewMasksPtr == 0 || self.dirtyBitsPtr == 0 { return 0 }
        let cap = self.capacity as usize
        let n: usize = viewCount <= cap ? viewCount : cap
        if n == 0 { return 0 }
        var db = Span<u64>(stack: 64)
        unsafe { ReactiveScene.loadDirtyBits(self.dirtyBitsPtr, &db) }
        var totalInvalid: usize = 0
        let vmSrc: *u64 = unsafe { self.viewMasksPtr }
        for i in 0..n {
            if (unsafe { vmSrc[i as u64] } & dirty) != 0 {
                DirtyLayoutCache.markDirtyWithAncestors(node: i as u32, parents, &db)
                totalInvalid +%= 1
            }
        }
        unsafe { ReactiveScene.storeDirtyBits(self.dirtyBitsPtr, db) }
        if totalInvalid > 0 { self.generation +%= 1 }
        totalInvalid
    }

    /// Returns `true` iff `node` is currently marked dirty in the internal `DirtyLayoutCache` bitset.
    pub fun isNodeDirty(_ node: u32) -> bool {
        if self.dirtyBitsPtr == 0 || node >= 4096 { return false }
        let word = (node / 64) as u64
        let bit: u64 = (1 as u64) << ((node & 63) as u64)
        (unsafe { (self.dirtyBitsPtr as *u64)[word] } & bit) != 0
    }

    /// Propagates pending `ObservationRegistrar` mutations directly to observed leaf nodes and runs
    /// `UISceneLayout.layoutDirty` (`O(changed)` leaf relayout + Salsa size-equality early-cutoff:
    /// if a leaf's measured size is unchanged, parent & siblings are skipped completely!).
    pub mutating fun relayoutDirty(_ scene: UIScene, size: Size) -> ReactiveSyncStats {
        var stats = ReactiveSyncStats.zero()
        if self.dirtyBitsPtr == 0 || self.parentsPtr == 0 || self.viewMasksPtr == 0 { return stats }
        let n: usize = self.syncParentsFromScene(scene)
        if n == 0 { return stats }
        var db = Span<u64>(stack: 64)
        unsafe { ReactiveScene.loadDirtyBits(self.dirtyBitsPtr, &db) }
        let dirty: u64 = self.registrar.consumeDirty()
        if dirty != 0 {
            let vmPtr: *u64 = unsafe { self.viewMasksPtr }
            for i in 0..n {
                if (unsafe { vmPtr[i as u64] } & dirty) != 0 {
                    UISceneLayout.markDirty(&db, at: i as u32)
                    stats.invalidatedLeaves +%= 1
                }
            }
            if stats.invalidatedLeaves > 0 { self.generation +%= 1 }
        }
        stats.relaidOutNodes = UISceneLayout.layoutDirty(scene, size: size, &db)
        unsafe { ReactiveScene.storeDirtyBits(self.dirtyBitsPtr, db) }
        stats
    }

    /// Captures laid-out interactive & surface frames from `scene` into `TransitionStore` (`0` allocs/frame).
    pub mutating fun captureTransitions(_ scene: UIScene) -> u32 {
        self.transitions.beginFrame()
        let hdr: u64 = unsafe { scene.headerAddress() }
        if hdr == 0 { return 0 }
        let rawCnt = scene.nodeCount() as usize
        let cap = self.capacity as usize
        let n: usize = rawCnt <= cap ? rawCnt : cap
        var recorded: u32 = 0
        for i in 1..n {
            let idx = i as u32
            let hitID: u32 = unsafe { UISceneStore.loadU32(hdr, idx, UIColumn.hitID) }
            if hitID == 0 { continue }
            let rect = Rect(
                x: unsafe { UISceneStore.loadF32(hdr, idx, UIColumn.frameX) },
                y: unsafe { UISceneStore.loadF32(hdr, idx, UIColumn.frameY) },
                width: unsafe { UISceneStore.loadF32(hdr, idx, UIColumn.frameWidth) },
                height: unsafe { UISceneStore.loadF32(hdr, idx, UIColumn.frameHeight) }
            )
            let rad: f32 = unsafe { UISceneStore.loadF32(hdr, idx, UIColumn.cornerRadius) }
            let op: f32 = unsafe { UISceneStore.loadF32(hdr, idx, UIColumn.opacity) }
            let snap = GeometrySnapshot(id: hitID as u64, frame: rect, radius: rad, cornerCurve: CornerCurve.appleContinuous(), opacity: op)
            if self.transitions.record(snapshot: snap) { recorded +%= 1 }
        }
        recorded
    }

    /// Synchronizes `tree` to macOS VoiceOver (`DarwinA11yBridge.syncAndPostNotifications`) and returns posted diff count.
    pub fun syncDarwinA11y(_ tree: A11yTree) -> u32 {
        self.darwinA11y.syncAndPostNotifications(tree)
    }

    /// Polls one pending VoiceOver action (`AXPress` / `AXIncrement` / `AXDecrement` / `AXFocused`) from `DarwinA11yBridge`.
    pub fun pollDarwinA11yAction() -> A11yActionEvent {
        self.darwinA11y.pollAction()
    }
}

suite "ReactiveScene O(changed) leaf invalidation, TransitionStore snapshots & DarwinA11yBridge" {
    test "ObservationRegistrar mutation invalidates ONLY bound leaf + ancestors and skips clean subtrees" {
        var rs = ReactiveScene(capacity: 64)
        let scene = UIScene(capacity: 32)
        defer { scene.release()
            rs.release() }
        let hdr: u64 = unsafe { scene.headerAddress() }
        let root: u32 = unsafe { UISceneStore.pushNode(hdr, kind: UINodeKind.vStack) }
        let c1: u32 = unsafe { UISceneStore.pushNode(hdr, kind: UINodeKind.card) }
        let c2: u32 = unsafe { UISceneStore.pushNode(hdr, kind: UINodeKind.card) }
        unsafe {
            UISceneStore.storeU32(hdr, c1, UIColumn.parent, root)
            UISceneStore.storeU32(hdr, c2, UIColumn.parent, root)
            UISceneStore.storeU32(hdr, root, UIColumn.firstChild, c1)
            UISceneStore.storeU32(hdr, root, UIColumn.lastChild, c2)
            UISceneStore.storeU32(hdr, c1, UIColumn.nextSibling, c2)
            UISceneStore.storeU32(hdr, c1, UIColumn.hitID, 10)
            UISceneStore.storeU32(hdr, c2, UIColumn.hitID, 20)
            UISceneStore.storeF32(hdr, c1, UIColumn.fixedWidth, 100.0)
            UISceneStore.storeF32(hdr, c1, UIColumn.fixedHeight, 40.0)
            UISceneStore.storeF32(hdr, c2, UIColumn.fixedWidth, 100.0)
            UISceneStore.storeF32(hdr, c2, UIColumn.fixedHeight, 40.0)
            UISceneStore.storeF32(hdr, c1, UIColumn.opacity, 1.0)
            UISceneStore.storeF32(hdr, c2, UIColumn.opacity, 1.0)
        }
        let sz = Size(width: 200.0, height: 200.0)
        let _full: u32 = UISceneLayout.layout(scene, size: sz)
        rs.bindNode(node: c1, observedMask: 1)
        rs.bindNode(node: c2, observedMask: 2)
        // Clean frame -> 0 nodes re-laid out!
        let st0: ReactiveSyncStats = rs.relayoutDirty(scene, size: sz)
        expect(st0.invalidatedLeaves == 0 && st0.relaidOutNodes == 0)
        // Mutate property bit 0 (observed ONLY by c1) without changing size -> Salsa early cutoff skips c2!
        rs.registrar.willSet(fieldMask: 1)
        rs.registrar.didSet(fieldMask: 1)
        let st1: ReactiveSyncStats = rs.relayoutDirty(scene, size: sz)
        expect(st1.invalidatedLeaves == 1 && st1.relaidOutNodes == 1 && rs.generation == 1)
        // Capture transitions into TransitionStore across two frames
        expect(rs.captureTransitions(scene) == 2 && rs.transitions.current(id: 10).isValid)
        expect(rs.captureTransitions(scene) == 2 && rs.transitions.previous(id: 10).isValid)
        expect(rs.pollDarwinA11yAction().kind == A11yActionKind.none)
    }
}
