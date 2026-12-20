// style:disable:file lint file_length -- multiline formatted
/// Zero-allocation flat Structure-of-Arrays (SoA) Accessibility Semantic Tree
/// (`al.std.ui.dsl.accessibility_tree`) — primary type `AccessibilityTree`.
///
/// Extracts semantic roles (`AccessibilityRole`), state traits (`AccessibilityTraits`), focusability,
/// parent hierarchy, and laid-out hit rectangles directly from a `UIScene` in a single `O(N)` pass
/// with zero per-frame allocations — ready for VoiceOver (`NSAccessibilityElement` /
/// `UIAccessibilityElement`), AT-SPI2 (Linux), touch-exploration hit testing, and Tab / Shift-Tab
/// keyboard focus traversal.
mod al.std.ui.dsl.accessibility_tree

use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.core.arena
use al.std.ui.core.engine
use al.std.ui.dsl.commands
use al.std.ui.dsl.dsl
use al.std.ui.dsl.view

/// Immutable snapshot of one semantic node inside `AccessibilityTree`.
pub struct AccessibilityNode: Sendable {
    /// Corresponding index inside the source `UIScene` (`0xFFFF_FFFF` if invalid).
    pub let sceneIndex: u32
    /// Parent node index inside `AccessibilityTree` (`0xFFFF_FFFF` for root).
    pub let parentIndex: u32
    /// Semantic role announced to assistive technologies.
    pub let role: AccessibilityRole
    /// Combined accessibility state flags (`AccessibilityTraits`).
    pub let traits: AccessibilityTraits
    /// Interactive hit identifier (`0` if non-interactive).
    pub let hitID: u32
    /// Laid-out bounding rectangle in logical points.
    pub let frame: Rect

    /// Invalid sentinel node returned on out-of-bounds queries.
    pub static fun invalid() -> AccessibilityNode {
        AccessibilityNode(
            sceneIndex: 0xFFFF_FFFF,
            parentIndex: 0xFFFF_FFFF,
            role: .none,
            traits: AccessibilityTraits.hidden,
            hitID: 0,
            frame: Rect(x: 0.0, y: 0.0, width: 0.0, height: 0.0)
        )
    }

    /// Returns `true` when this node is visible to assistive technologies.
    pub fun isAccessible() -> bool {
        self.sceneIndex != 0xFFFF_FFFF && !self.traits.contains(AccessibilityTraits.hidden)
    }

    /// Returns `true` when this node is disabled.
    pub fun isDisabled() -> bool {
        self.traits.contains(AccessibilityTraits.disabled)
    }

    /// Returns `true` when this node can receive keyboard / VoiceOver focus.
    pub fun isFocusable() -> bool {
        if !self.isAccessible() || self.isDisabled() {
            return false
        }
        switch self.role {
            case .button { true }
            case .textField { true }
            case .toggle { true }
            case .slider { true }
            default { self.hitID != 0 }
        }
    }
}

/// Pre-allocated linear flat SoA semantic tree mirroring a `UIScene` for assistive technologies.
pub linear struct AccessibilityTree {
    let header: u64
    let data: u64
    /// Maximum node capacity (`16..65536`).
    pub let capacity: u32

    invariant {
        self.capacity >= 16 && self.capacity <= 65_536
    }

    private static let strideWords: u64 = 9

    private static fun roleToU32(_ role: AccessibilityRole) -> u32 {
        switch role {
            case .none { 0 }
            case .button { 1 }
            case .heading { 2 }
            case .textField { 3 }
            case .scrollArea { 4 }
            case .image { 5 }
            case .symbol { 6 }
            case .group { 7 }
            case .toggle { 8 }
            case .slider { 9 }
            case .window { 10 }
        }
    }

    private static fun u32ToRole(_ code: u32) -> AccessibilityRole {
        switch code {
            case 1 { .button }
            case 2 { .heading }
            case 3 { .textField }
            case 4 { .scrollArea }
            case 5 { .image }
            case 6 { .symbol }
            case 7 { .group }
            case 8 { .toggle }
            case 9 { .slider }
            case 10 { .window }
            default { .none }
        }
    }

    private static fun inferRole(kind: u32, hitID: u32) -> AccessibilityRole {
        if kind == UINodeKind.root {
            return .window
        }
        if kind == UINodeKind.button {
            return .button
        }
        if kind == UINodeKind.scrollView {
            return .scrollArea
        }
        if kind == UINodeKind.gauge {
            return .slider
        }
        if kind == UINodeKind.text {
            return hitID != 0 ? .button : .heading
        }
        if kind == UINodeKind.spacer {
            return .none
        }
        hitID != 0 ? .button : .group
    }

    /// Allocates a reusable `AccessibilityTree` with capacity `16..65536` (`0` allocs per `sync`).
    pub init(capacity: u32 = 512) {
        let cap: u32 = capacity < 16 ? 16 : (capacity > 65_536 ? 65_536 : capacity)
        let hdr: u64 = unsafe { allocateZeroed(4, stride: 8) }
        let buf: u64 = unsafe { allocateZeroed((cap as u64) * AccessibilityTree.strideWords, stride: 4) }
        Self(header: hdr, data: buf, capacity: cap)
    }

    /// Releases backing SoA storage cleanly (also invoked automatically by `Checker+AutoRelease`).
    pub consuming fun release() {
        if self.header != 0 {
            unsafe { UnsafeRawBuffer.free(self.header) }
        }
        if self.data != 0 {
            unsafe { UnsafeRawBuffer.free(self.data) }
        }
    }

    /// Number of semantic nodes synchronized from the last `UIScene` (`<= capacity <= 65_536`).
    pub fun nodeCount() -> u32 {
        if self.header == 0 {
            return 0
        }
        let raw: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 0) }
        let cap: u64 = self.capacity <= 65_536 ? (self.capacity as u64) : 65_536
        (raw <= cap ? raw : cap) as u32
    }

    private fun storeNode(
        index: u32,
        parent: u32,
        roleCode: u32,
        traitsRaw: u32,
        hitID: u32,
        frame: Rect
    ) {
        let base: u64 = (index as u64) * AccessibilityTree.strideWords
        unsafe { UnsafeRawBuffer.store<u32>(self.data, at: base + 0, index) }
        unsafe { UnsafeRawBuffer.store<u32>(self.data, at: base + 1, parent) }
        unsafe { UnsafeRawBuffer.store<u32>(self.data, at: base + 2, roleCode) }
        unsafe { UnsafeRawBuffer.store<u32>(self.data, at: base + 3, traitsRaw) }
        unsafe { UnsafeRawBuffer.store<u32>(self.data, at: base + 4, hitID) }
        unsafe { UnsafeRawBuffer.store<f32>(self.data, at: base + 5, frame.x) }
        unsafe { UnsafeRawBuffer.store<f32>(self.data, at: base + 6, frame.y) }
        unsafe { UnsafeRawBuffer.store<f32>(self.data, at: base + 7, frame.width) }
        unsafe { UnsafeRawBuffer.store<f32>(self.data, at: base + 8, frame.height) }
    }

    /// Synchronizes semantic roles, traits (inheriting ancestor `hidden`/`disabled`), and frames from `scene`.
    pub fun sync(from scene: UIScene) -> u32 {
        if self.header == 0 || self.data == 0 {
            return 0
        }
        let hdr: u64 = unsafe { scene.headerAddress() }
        if hdr == 0 {
            unsafe { UnsafeRawBuffer.store<u64>(self.header, at: 0, 0) }
            return 0
        }
        let rawCount: u32 = scene.nodeCount()
        let count: u32 = rawCount <= self.capacity ? rawCount : self.capacity
        for rawIdx in 0..(count as usize) {
            let idx: u32 = rawIdx as u32
            let kind: u32 = unsafe { UISceneStore.loadU32(hdr, idx, UIColumn.kind) }
            let parent: u32 = unsafe { UISceneStore.loadU32(hdr, idx, UIColumn.parent) }
            let flags: u32 = unsafe { UISceneStore.loadU32(hdr, idx, UIColumn.flags) }
            let hitID: u32 = unsafe { UISceneStore.loadU32(hdr, idx, UIColumn.hitID) }
            var traitsRaw: u32 = 0
            if (flags & 2) != 0 {
                traitsRaw = traitsRaw | AccessibilityTraits.disabled.rawValue
            }
            if (flags & 16) != 0 || kind == UINodeKind.spacer {
                traitsRaw = traitsRaw | AccessibilityTraits.hidden.rawValue
            }
            if kind == UINodeKind.gauge {
                traitsRaw = traitsRaw | AccessibilityTraits.updatesFrequently.rawValue
            }
            if parent < idx {
                let pTraits: u32 = unsafe { UnsafeRawBuffer.load<u32>(
                        self.data, at: (parent as u64) * AccessibilityTree.strideWords + 3
                    ) }
                traitsRaw = traitsRaw | (pTraits & (AccessibilityTraits.disabled.rawValue | AccessibilityTraits.hidden.rawValue))
            }
            let role: AccessibilityRole = AccessibilityTree.inferRole(kind: kind, hitID: hitID)
            self.storeNode(
                index: idx, parent: parent, roleCode: AccessibilityTree.roleToU32(role),
                traitsRaw: traitsRaw, hitID: hitID, frame: scene.nodeFrame(idx)
            )
        }
        unsafe { UnsafeRawBuffer.store<u64>(self.header, at: 0, count as u64) }
        count
    }

    /// Overrides the semantic role and traits for a specific synchronized node (`ViewAccessibility`).
    pub fun applyAccessibility(index: u32, _ descriptor: ViewAccessibility) {
        if self.data == 0 || index >= self.nodeCount() {
            return
        }
        let base: u64 = (index as u64) * AccessibilityTree.strideWords
        unsafe { UnsafeRawBuffer.store<u32>(self.data, at: base + 2, AccessibilityTree.roleToU32(descriptor.role)) }
        unsafe { UnsafeRawBuffer.store<u32>(self.data, at: base + 3, descriptor.traits.rawValue) }
    }

    /// Reads the `AccessibilityNode` snapshot at `index` (or `AccessibilityNode.invalid()` if out of bounds).
    pub fun nodeAt(_ index: u32) -> AccessibilityNode {
        if self.data == 0 || index >= self.nodeCount() {
            return AccessibilityNode.invalid()
        }
        let base: u64 = (index as u64) * AccessibilityTree.strideWords
        AccessibilityNode(
            sceneIndex: unsafe { UnsafeRawBuffer.load<u32>(self.data, at: base + 0) },
            parentIndex: unsafe { UnsafeRawBuffer.load<u32>(self.data, at: base + 1) },
            role: AccessibilityTree.u32ToRole(unsafe { UnsafeRawBuffer.load<u32>(self.data, at: base + 2) }),
            traits: AccessibilityTraits(rawValue: unsafe { UnsafeRawBuffer.load<u32>(self.data, at: base + 3) }),
            hitID: unsafe { UnsafeRawBuffer.load<u32>(self.data, at: base + 4) },
            frame: Rect(
                x: unsafe { UnsafeRawBuffer.load<f32>(self.data, at: base + 5) },
                y: unsafe { UnsafeRawBuffer.load<f32>(self.data, at: base + 6) },
                width: unsafe { UnsafeRawBuffer.load<f32>(self.data, at: base + 7) },
                height: unsafe { UnsafeRawBuffer.load<f32>(self.data, at: base + 8) }
            )
        )
    }

    private static fun isHitCandidate(_ node: AccessibilityNode) -> bool {
        if !node.isAccessible() {
            return false
        }
        switch node.role {
            case .none { false }
            case .window { false }
            case .group { node.hitID != 0 }
            default { true }
        }
    }

    /// Reverse Z-order VoiceOver / touch-exploration hit test returning the top accessible node index
    /// covering `(x, y)`, or `0xFFFF_FFFF` when none matches.
    pub fun hitTest(x: f32, y: f32) -> u32 {
        let count: u32 = self.nodeCount()
        if count == 0 || x != x || y != y {
            return 0xFFFF_FFFF
        }
        var step: u32 = 0
        for _ in 0..(count as usize) {
            let idx: u32 = count - 1 - step
            let node: AccessibilityNode = self.nodeAt(idx)
            if AccessibilityTree.isHitCandidate(node) && node.frame.contains(x: x, y: y) {
                return idx
            }
            step += 1
        }
        0xFFFF_FFFF
    }

    /// Returns the first keyboard-focusable node index, or `0xFFFF_FFFF` if none exist.
    pub fun firstFocusable() -> u32 {
        let count: u32 = self.nodeCount()
        for rawIdx in 0..(count as usize) {
            let idx: u32 = rawIdx as u32
            if self.nodeAt(idx).isFocusable() {
                return idx
            }
        }
        0xFFFF_FFFF
    }

    /// Returns the next keyboard-focusable node after `currentIndex` (Tab wraparound), or `0xFFFF_FFFF`.
    pub fun nextFocusable(after currentIndex: u32) -> u32 {
        let count: u32 = self.nodeCount()
        if count == 0 || count > 65_536 {
            return 0xFFFF_FFFF
        }
        let last: u32 = count - 1
        var idx: u32 = currentIndex < last ? (currentIndex + 1) : 0
        for _ in 0..(count as usize) {
            if self.nodeAt(idx).isFocusable() {
                return idx
            }
            idx = idx < last ? (idx + 1) : 0
        }
        0xFFFF_FFFF
    }

    /// Returns the previous keyboard-focusable node before `currentIndex` (Shift-Tab wraparound).
    pub fun previousFocusable(before currentIndex: u32) -> u32 {
        let count: u32 = self.nodeCount()
        if count == 0 || count > 65_536 {
            return 0xFFFF_FFFF
        }
        let last: u32 = count - 1
        var idx: u32 = (currentIndex > 0 && currentIndex < count) ? (currentIndex - 1) : last
        for _ in 0..(count as usize) {
            if self.nodeAt(idx).isFocusable() {
                return idx
            }
            idx = idx > 0 ? (idx - 1) : last
        }
        0xFFFF_FFFF
    }

    /// Counts all accessible (non-hidden) nodes matching `role`.
    pub fun countByRole(_ role: AccessibilityRole) -> u32 {
        let target: u32 = AccessibilityTree.roleToU32(role)
        let count: u32 = self.nodeCount()
        if count == 0 || count > 65_536 {
            return 0
        }
        var total: u32 = 0
        for rawIdx in 0..(count as usize) {
            let node: AccessibilityNode = self.nodeAt(rawIdx as u32)
            if node.isAccessible() && AccessibilityTree.roleToU32(node.role) == target && total < count {
                total += 1
            }
        }
        total
    }
}

suite "al.std.ui.dsl.accessibility_tree VoiceOver hit-testing, focus ring & trait inheritance" {
    test "syncs UIScene roles, skips disabled/hidden nodes in Tab focus ring & hit-tests top element" {
        let scene: UIScene = UIScene(capacity: 64)
        let tree: AccessibilityTree = AccessibilityTree(capacity: 64)
        let _built: u32 = renderScene(scene) {
            let _root: View = VStack(spacing: 8.0) {
                let _title: View = Text("Settings").frame(width: 200.0, height: 28.0)
                let _btn1: View = Button("Save", id: 101) { return }.frame(width: 140.0, height: 36.0)
                let _btnDisabled: View = Button("Locked", id: 102, disabled: true) { return }.frame(width: 140.0, height: 36.0)
                let _btn2: View = Button("Cancel", id: 103) { return }.frame(width: 140.0, height: 36.0)
            }.padding(12.0)
        }
        let _laid: u32 = UISceneEngine.layout(scene, size: Size(width: 320.0, height: 260.0))
        let synced: u32 = tree.sync(from: scene)

        let firstFocus: u32 = tree.firstFocusable()
        let secondFocus: u32 = tree.nextFocusable(after: firstFocus)
        let wrappedFocus: u32 = tree.nextFocusable(after: secondFocus)
        let backFocus: u32 = tree.previousFocusable(before: firstFocus)
        let n1: AccessibilityNode = tree.nodeAt(firstFocus)
        let n2: AccessibilityNode = tree.nodeAt(secondFocus)
        let hitIdx: u32 = tree.hitTest(x: n1.frame.x + 8.0, y: n1.frame.y + 8.0)
        let btnCount: u32 = tree.countByRole(.button)

        synced >= 5
            && n1.hitID == 101 && n2.hitID == 103
            && wrappedFocus == firstFocus && backFocus == secondFocus
            && hitIdx == firstFocus
            && btnCount == 3
    }
}
