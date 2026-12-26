/// Zero-allocation flat Structure-of-Arrays (SoA) Accessibility Semantic Tree
/// (`al.std.ui.dsl.accessibility_tree`) — primary type `AccessibilityTree`.
///
/// Extracts semantic roles (`AccessibilityRole`), state traits (`AccessibilityTraits`), focusability,
/// parent hierarchy, and laid-out hit rectangles directly from a `UIScene` in a single `O(N)` pass
/// with zero per-frame allocations — ready for VoiceOver (`NSAccessibilityElement` /
/// `UIAccessibilityElement`), AT-SPI2 (Linux), touch-exploration hit testing, and Tab / Shift-Tab
/// keyboard focus traversal.
///
/// ```al
/// let inv: AccessibilityNode = AccessibilityNode.invalid()
/// inv.role == 0
/// ```
proven mod al.std.ui.dsl.accessibility_tree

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

    /// `true` when this node is visible to assistive technologies.
    pub var isAccessible: bool {
        self.sceneIndex != 0xFFFF_FFFF && !self.traits.contains(AccessibilityTraits.hidden)
    }

    /// `true` when this node is disabled.
    pub var isDisabled: bool {
        self.traits.contains(AccessibilityTraits.disabled)
    }

    /// `true` when this node can receive keyboard / VoiceOver focus.
    pub var isFocusable: bool {
        if !self.isAccessible || self.isDisabled {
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

    /// `true` when this node meets the Apple HIG / WCAG minimum `44.0 x 44.0` pt touch hit-target size.
    pub var meetsTouchTarget: bool {
        self.frame.width >= 44.0 && self.frame.height >= 44.0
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
        let raw: u64 = unsafe { (self.header as *u64)[0] }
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
        unsafe {
            var du: *u32 = self.data
            var df: *f32 = self.data
            du[base + 0] = index
            du[base + 1] = parent
            du[base + 2] = roleCode
            du[base + 3] = traitsRaw
            du[base + 4] = hitID
            df[base + 5] = frame.x
            df[base + 6] = frame.y
            df[base + 7] = frame.width
            df[base + 8] = frame.height
        }
    }

    /// Synchronizes semantic roles, traits (inheriting ancestor `hidden`/`disabled`), and frames from `scene`.
    pub fun sync(from scene: UIScene) -> u32 {
        if self.header == 0 || self.data == 0 {
            return 0
        }
        let hdr: u64 = unsafe { scene.headerAddress() }
        var hp: *u64 = self.header
        if hdr == 0 {
            unsafe { hp[0] = 0 }
            return 0
        }
        let rawCount: u32 = scene.nodeCount()
        let count: u32 = rawCount <= self.capacity ? rawCount : self.capacity
        let du: *u32 = self.data
        for rawIdx in 0..(count as usize) {
            let idx = rawIdx as u32
            let kind: u32 = unsafe { UISceneStore.loadU32(hdr, idx, UIColumn.kind) }
            let parent: u32 = unsafe { UISceneStore.loadU32(hdr, idx, UIColumn.parent) }
            let flags: u32 = unsafe { UISceneStore.loadU32(hdr, idx, UIColumn.flags) }
            let hitID: u32 = unsafe { UISceneStore.loadU32(hdr, idx, UIColumn.hitID) }
            var traitsRaw: u32 = 0
            if (flags & 2) != 0 {
                traitsRaw |= AccessibilityTraits.disabled.rawValue
            }
            if (flags & 16) != 0 || kind == UINodeKind.spacer {
                traitsRaw |= AccessibilityTraits.hidden.rawValue
            }
            if kind == UINodeKind.gauge {
                traitsRaw |= AccessibilityTraits.updatesFrequently.rawValue
            }
            if parent < idx {
                let pTraits: u32 = unsafe { du[(parent as u64) * AccessibilityTree.strideWords + 3] }
                traitsRaw = traitsRaw | (pTraits & (AccessibilityTraits.disabled.rawValue | AccessibilityTraits.hidden.rawValue))
            }
            let role: AccessibilityRole = AccessibilityTree.inferRole(kind: kind, hitID: hitID)
            self.storeNode(
                index: idx, parent: parent, roleCode: AccessibilityTree.roleToU32(role),
                traitsRaw: traitsRaw, hitID: hitID, frame: scene.nodeFrame(idx)
            )
        }
        unsafe { hp[0] = count as u64 }
        count
    }

    /// Overrides the semantic role and traits for a specific synchronized node (`ViewAccessibility`).
    pub fun applyAccessibility(index: u32, _ descriptor: ViewAccessibility) {
        if self.data == 0 || index >= self.nodeCount() {
            return
        }
        let base: u64 = (index as u64) * AccessibilityTree.strideWords
        unsafe {
            var du: *u32 = self.data
            du[base + 2] = AccessibilityTree.roleToU32(descriptor.role)
            du[base + 3] = descriptor.traits.rawValue
        }
    }

    /// Reads the `AccessibilityNode` snapshot at `index` (or `AccessibilityNode.invalid()` if out of bounds).
    pub fun nodeAt(_ index: u32) -> AccessibilityNode {
        if self.data == 0 || index >= self.nodeCount() {
            return AccessibilityNode.invalid()
        }
        let base: u64 = (index as u64) * AccessibilityTree.strideWords
        unsafe {
            let du: *u32 = self.data
            let df: *f32 = self.data
            AccessibilityNode(
                sceneIndex: du[base + 0],
                parentIndex: du[base + 1],
                role: AccessibilityTree.u32ToRole(du[base + 2]),
                traits: AccessibilityTraits(rawValue: du[base + 3]),
                hitID: du[base + 4],
                frame: Rect(x: df[base + 5], y: df[base + 6], width: df[base + 7], height: df[base + 8])
            )
        }
    }

    private static fun isHitCandidate(_ node: AccessibilityNode) -> bool {
        if !node.isAccessible {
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
            let idx = rawIdx as u32
            if self.nodeAt(idx).isFocusable {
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
            if self.nodeAt(idx).isFocusable {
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
            if self.nodeAt(idx).isFocusable {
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
            if node.isAccessible && AccessibilityTree.roleToU32(node.role) == target && total < count {
                total += 1
            }
        }
        total
    }

    /// Minimum Apple HIG / WCAG 2.1 touch target dimension in logical points (`44.0` pt).
    pub static var minTouchTargetPt: f32 spec { effects no_alloc, no_recursion } { 44.0 }

    /// Minimum WCAG 2.1 AA contrast ratio for normal text (`4.5:1`).
    pub static var wcagAANormalContrast: f32 spec { effects no_alloc, no_recursion } { 4.5 }

    /// Minimum WCAG 2.1 AAA contrast ratio for normal text (`7.0:1`).
    pub static var wcagAAANormalContrast: f32 spec { effects no_alloc, no_recursion } { 7.0 }

    private static fun linearizeSRGB(_ channel8: u32) -> f32
    spec { effects no_alloc, no_recursion } {
        let c: f32 = ((channel8 & 0xFF) as f32) / 255.0
        c <= 0.04045 ? (c / 12.92) : FloatMath.pow((c + 0.055) / 1.055, 2.4)
    }

    /// Computes WCAG 2.1 relative luminance `L in [0.0, 1.0]` for an `0xRRGGBBAA` sRGB color.
    pub static fun relativeLuminance(_ rgba: u32) -> f32
    spec { effects no_alloc, no_recursion } {
        let r: f32 = AccessibilityTree.linearizeSRGB(rgba >> 24)
        let g: f32 = AccessibilityTree.linearizeSRGB(rgba >> 16)
        let b: f32 = AccessibilityTree.linearizeSRGB(rgba >> 8)
        0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// Computes WCAG 2.1 contrast ratio `(L1 + 0.05) / (L2 + 0.05)` in `[1.0, 21.0]` between two `0xRRGGBBAA` colors.
    pub static fun contrastRatio(foreground fgRGBA: u32, background bgRGBA: u32) -> f32
    spec { effects no_alloc, no_recursion } {
        let l1: f32 = AccessibilityTree.relativeLuminance(fgRGBA)
        let l2: f32 = AccessibilityTree.relativeLuminance(bgRGBA)
        let hi: f32 = l1 >= l2 ? l1 : l2
        let lo: f32 = l1 >= l2 ? l2 : l1
        (hi + 0.05) / (lo + 0.05)
    }

    /// Returns `true` iff `(fgRGBA, bgRGBA)` meets WCAG 2.1 AA contrast (`>= 4.5` normal, `>= 3.0` large text).
    pub static fun meetsWCAGAA(foreground fgRGBA: u32, background bgRGBA: u32, largeText: bool = false) -> bool
    spec { effects no_alloc, no_recursion } {
        AccessibilityTree.contrastRatio(foreground: fgRGBA, background: bgRGBA) >= (largeText ? 3.0 : 4.5)
    }

    /// Returns `true` iff `(fgRGBA, bgRGBA)` meets WCAG 2.1 AAA contrast (`>= 7.0` normal, `>= 4.5` large text).
    pub static fun meetsWCAGAAA(foreground fgRGBA: u32, background bgRGBA: u32, largeText: bool = false) -> bool
    spec { effects no_alloc, no_recursion } {
        AccessibilityTree.contrastRatio(foreground: fgRGBA, background: bgRGBA) >= (largeText ? 4.5 : 7.0)
    }

    /// Counts focusable interactive nodes whose laid-out frame is smaller than `44.0 x 44.0` pt (`AL-BUG-35`).
    pub fun countUndersizedTargets() -> u32 {
        let count: u32 = self.nodeCount()
        if count == 0 || count > 65_536 {
            return 0
        }
        var bad: u32 = 0
        for rawIdx in 0..(count as usize) {
            let node: AccessibilityNode = self.nodeAt(rawIdx as u32)
            if node.isFocusable && !node.meetsTouchTarget && bad < count {
                bad += 1
            }
        }
        bad
    }
}

suite "al.std.ui.dsl.accessibility_tree VoiceOver hit-testing, focus ring, WCAG & 44x44 targets" {
    test "syncs UIScene roles, skips disabled/hidden nodes, validates WCAG AA/AAA & 44x44 touch targets" {
        let scene = UIScene(capacity: 64)
        let tree = AccessibilityTree(capacity: 64)
        let _built: u32 = renderScene(scene) {
            let _root: View = VStack(spacing: 8.0) {
                let _title: View = Text("Settings").frame(width: 200.0, height: 28.0)
                let _btn1: View = Button("Save", id: 101) { return }.frame(width: 140.0, height: 44.0)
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

        expect(synced >= 5 && n1.hitID == 101 && n2.hitID == 103 && wrappedFocus == firstFocus)
        expect(backFocus == secondFocus && hitIdx == firstFocus && btnCount == 3)
        // btn1 is 140x44 (meets 44x44), btn2 is 140x36 (undersized -> 1), disabled btn ignored
        expect(n1.meetsTouchTarget && !n2.meetsTouchTarget && tree.countUndersizedTargets() == 1)
        // WCAG 2.1 contrast: black/white == 21.0 (passes AA & AAA), mid-gray on white fails AA normal
        let bw: f32 = AccessibilityTree.contrastRatio(foreground: 0x0000_00FF, background: 0xFFFF_FFFF)
        expect(bw > 20.9 && bw < 21.1)
        expect(AccessibilityTree.meetsWCAGAA(foreground: 0x0000_00FF, background: 0xFFFF_FFFF))
        expect(AccessibilityTree.meetsWCAGAAA(foreground: 0x0000_00FF, background: 0xFFFF_FFFF))
        expect(!AccessibilityTree.meetsWCAGAA(foreground: 0x9999_99FF, background: 0xFFFF_FFFF))
    }
}
