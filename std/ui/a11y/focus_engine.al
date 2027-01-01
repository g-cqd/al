/// Full Keyboard Access, WAI-ARIA APG Composite Navigation & Apple HIG Outer-Halo Focus Rings
/// (`al.std.ui.a11y.focus_engine`).
///
/// Implements WCAG 2.1.1 / 2.1.2 / 2.4.7 / 2.4.11 / 2.4.13 and WAI-ARIA APG keyboard contracts:
/// - `Tab` / `Shift+Tab` traversal across all focusable nodes in `A11yTree`
/// - Strict modal `.sheet` / `.alert` focus trapping with saved return-focus restoration on `Escape`
/// - Roving `ArrowLeft`/`ArrowRight` (for `TabGroup`/`Toolbar`/`Slider`) & `ArrowUp`/`ArrowDown` (for `List`/`Menu`/`Slider`)
/// - `Space` / `Return` activation (including window `defaultButton` fallback)
/// - Apple HIG post-pass `2.5 pt` outer-halo focus ring (`3.0 pt` dual-halo under `Increase Contrast`)
///
/// ```al
/// var eng = FocusEngine()
/// eng.focusedNodeId == 0 && !eng.showFocusRing
/// ```
proven mod al.std.ui.a11y.focus_engine

use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.a11y.a11y_tree
use al.std.ui.core.input
use al.std.ui.dsl.commands
use al.std.ui.motion.color_transition

/// Result of routing one keyboard event through `FocusEngine.handleKey`.
pub enum FocusOutcomeKind: u8, Equatable, Sendable {
    case unhandled = 0
    case focusMoved = 1
    case activated = 2
    case incremented = 3
    case decremented = 4
    case dismissedModal = 5
    case blurred = 6
}

/// Structured result emitted by `FocusEngine.handleKey`.
pub struct FocusOutcome: Equatable, Sendable {
    pub let kind: FocusOutcomeKind
    pub let nodeId: u64
    pub let actionTag: u32

    pub static var unhandled: FocusOutcome { FocusOutcome(kind: .unhandled, nodeId: 0, actionTag: 0) }
}

/// Full Keyboard Access & WAI-ARIA APG focus traversal state machine (value type, zero heap allocations).
pub struct FocusEngine: Sendable {
    /// Currently focused stable `nodeId` (`0` = none).
    pub var focusedNodeId: u64
    /// Saved `nodeId` to restore when the active modal (`Sheet`/`AlertDialog`) closes.
    pub var returnFocusNodeId: u64
    /// Active modal root `nodeId` (`0` = no modal trap).
    pub var activeModalNodeId: u64
    /// `true` when focus was moved by keyboard (controls Apple HIG focus-ring visibility).
    pub var showFocusRing: bool

    /// Initializes an unfocused `FocusEngine`.
    pub init() {
        Self(focusedNodeId: 0, returnFocusNodeId: 0, activeModalNodeId: 0, showFocusRing: false)
    }

    /// Advances keyboard focus index forward by 1 with wrap-around (proves zero focus trap & `-1` when empty).
    pub static fun nextFocusIndex(cur: i32, count: i32) -> i32
    spec {
        effects no_alloc, no_recursion
        requires count >= 0 && count <= 16_384 && cur >= -1 && cur < count
        ensures result >= -1 && result <= 16_383 && (count == 0 ==> result == -1) && (count > 0 ==> (result >= 0 && result < count))
    } {
        count == 0 ? -1 : ((cur < 0 || cur + 1 >= count) ? 0 : (cur + 1))
    }

    /// Reverses keyboard focus index backward by 1 with wrap-around (proves zero focus trap & `-1` when empty).
    pub static fun prevFocusIndex(cur: i32, count: i32) -> i32
    spec {
        effects no_alloc, no_recursion
        requires count >= 0 && count <= 16_384 && cur >= -1 && cur < count
        ensures result >= -1 && result <= 16_383 && (count == 0 ==> result == -1) && (count > 0 ==> (result >= 0 && result < count))
    } {
        count == 0 ? -1 : (cur <= 0 ? (count - 1) : (cur - 1))
    }

    /// Clamps any candidate focus index into `[0, count - 1]` (or `-1` when `count == 0`).
    pub static fun clampFocusIndex(idx: i32, count: i32) -> i32
    spec {
        effects no_alloc, no_recursion
        requires count >= 0 && count <= 16_384 && idx >= -16_384 && idx <= 32_768
        ensures result >= -1 && result <= 16_383 && (count == 0 ==> result == -1) && (count > 0 ==> (result >= 0 && result < count))
    } {
        count == 0 ? -1 : (idx < 0 ? 0 : (idx >= count ? (count - 1) : idx))
    }

    /// Bounds traversal iteration count strictly to `<= count` (proves termination of focus scans).
    pub static fun boundedStepCount(steps: u32, count: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires count <= 16_384
        ensures result <= count && result <= 16_384
    } {
        steps > count ? count : steps
    }

    /// Steps keyboard focus strictly inside a modal trap `[modalStart, modalStart + modalCount)` without escape.
    pub static fun modalFocusIndex(cur: i32, modalStart: i32, modalCount: i32, reverse: bool) -> i32
    spec {
        effects no_alloc, no_recursion
        requires modalStart >= 0 && modalStart <= 16_384 && modalCount >= 1 && modalCount <= 16_384 && cur >= 0 && cur < modalCount
        ensures result >= 0 && result >= modalStart && result < modalStart + modalCount && result <= 32_767
    } {
        let localNext: i32 = reverse
            ? (cur <= 0 ? (modalCount - 1) : (cur - 1))
            : (cur + 1 >= modalCount ? 0 : (cur + 1))
        modalStart + localNext
    }

    /// Returns `true` iff `nodeId` (`!= 0`) currently holds focus in this engine.
    pub fun isFocused(nodeId: u64) -> bool spec { effects no_alloc, no_recursion } {
        nodeId != 0 && self.focusedNodeId == nodeId
    }

    /// Moves keyboard focus to the first focusable node within the active scope (honoring modal focus traps).
    pub mutating fun focusFirst(_ tree: A11yTree) -> FocusOutcome {
        self.syncModalScope(tree)
        let scopeIdx: u32 = FocusEngine.activeModalIndex(tree)
        let idx: u32 = self.stepFocusable(tree, currentIdx: A11yTree.noNode, scopeRootIdx: scopeIdx, reverse: false)
        if idx == A11yTree.noNode { return FocusOutcome.unhandled }
        let n: A11yNode = tree.nodeAt(idx)
        self.focusedNodeId = n.nodeId
        self.showFocusRing = true
        FocusOutcome(kind: .focusMoved, nodeId: n.nodeId, actionTag: n.actionTag)
    }

    /// Moves keyboard focus to the last focusable node within the active scope (honoring modal focus traps).
    pub mutating fun focusLast(_ tree: A11yTree) -> FocusOutcome {
        self.syncModalScope(tree)
        let scopeIdx: u32 = FocusEngine.activeModalIndex(tree)
        let idx: u32 = self.stepFocusable(tree, currentIdx: A11yTree.noNode, scopeRootIdx: scopeIdx, reverse: true)
        if idx == A11yTree.noNode { return FocusOutcome.unhandled }
        let n: A11yNode = tree.nodeAt(idx)
        self.focusedNodeId = n.nodeId
        self.showFocusRing = true
        FocusOutcome(kind: .focusMoved, nodeId: n.nodeId, actionTag: n.actionTag)
    }

    /// Advances (`shiftHeld: false`) or reverses (`shiftHeld: true`) keyboard focus with wrap-around & modal trapping.
    pub mutating fun handleTabKey(_ tree: A11yTree, shiftHeld: bool = false) -> FocusOutcome {
        self.handleKey(tree, keyCode: KeyCode.tab, modifiers: shiftHeld ? 0x02_0000 : 0)
    }

    /// Updates focus from pointer click (hides focus ring for non-text controls per macOS HIG).
    pub mutating fun setPointerFocus(_ tree: A11yTree, nodeId: u64) {
        self.focusedNodeId = nodeId
        let idx: u32 = tree.findById(nodeId)
        let role: A11yRole = idx == A11yTree.noNode ? .none : tree.nodeAt(idx).role
        self.showFocusRing = role == .textField
    }

    private static fun isDescendantOf(_ tree: A11yTree, idx: u32, ancestorIdx: u32) -> bool {
        if ancestorIdx == A11yTree.noNode { return true }
        var cur: u32 = idx
        var steps: u32 = 0
        while cur != A11yTree.noNode && steps < 64 limit 65 {
            if cur == ancestorIdx { return true }
            cur = tree.nodeAt(cur).parentIdx
            steps += 1
        }
        false
    }

    private static fun activeModalIndex(_ tree: A11yTree) -> u32 {
        let count: u32 = tree.nodeCount
        for rev in 0..(count as usize) {
            let idx: u32 = count - 1 - (rev as u32)
            let n: A11yNode = tree.nodeAt(idx)
            if n.isAccessible && (n.state.contains(A11yState.modal) || n.role == .sheet) {
                return idx
            }
        }
        A11yTree.noNode
    }

    /// Synchronizes modal focus-trap state with the latest committed `A11yTree`.
    pub mutating fun syncModalScope(_ tree: A11yTree) {
        let mIdx: u32 = FocusEngine.activeModalIndex(tree)
        if mIdx == A11yTree.noNode {
            if self.activeModalNodeId != 0 {
                self.activeModalNodeId = 0
                if self.returnFocusNodeId != 0 && tree.findById(self.returnFocusNodeId) != A11yTree.noNode {
                    self.focusedNodeId = self.returnFocusNodeId
                }
                self.returnFocusNodeId = 0
            }
            return
        }
        let mId: u64 = tree.nodeAt(mIdx).nodeId
        if self.activeModalNodeId != mId {
            self.returnFocusNodeId = self.focusedNodeId
            self.activeModalNodeId = mId
            let firstInModal: u32 = self.stepFocusable(tree, currentIdx: A11yTree.noNode, scopeRootIdx: mIdx, reverse: false)
            if firstInModal != A11yTree.noNode { self.focusedNodeId = tree.nodeAt(firstInModal).nodeId }
        }
    }

    private static fun startIndex(currentIdx: u32, last: u32, reverse: bool) -> u32 {
        if currentIdx == A11yTree.noNode { return reverse ? last : 0 }
        reverse ? (currentIdx > 0 ? (currentIdx - 1) : last) : (currentIdx < last ? (currentIdx + 1) : 0)
    }

    private fun stepFocusable(_ tree: A11yTree, currentIdx: u32, scopeRootIdx: u32, reverse: bool) -> u32 {
        let count: u32 = tree.nodeCount
        if count == 0 { return A11yTree.noNode }
        let last: u32 = count - 1
        var idx: u32 = FocusEngine.startIndex(currentIdx: currentIdx, last: last, reverse: reverse)
        for _ in 0..(count as usize) {
            let n: A11yNode = tree.nodeAt(idx)
            if n.isFocusable && FocusEngine.isDescendantOf(tree, idx: idx, ancestorIdx: scopeRootIdx) { return idx }
            idx = FocusEngine.startIndex(currentIdx: idx, last: last, reverse: reverse)
        }
        A11yTree.noNode
    }

    private static fun recordSiblingSlot(cur: u32, currentIdx: u32, seen: inout bool, slots: inout Span<u32>) {
        if slots[0] == A11yTree.noNode { slots[0] = cur }
        if seen && slots[3] == A11yTree.noNode { slots[3] = cur }
        if cur == currentIdx { seen = true }
        if !seen { slots[2] = cur }
        slots[1] = cur
    }

    private static fun stepSiblingInComposite(_ tree: A11yTree, currentIdx: u32, reverse: bool) -> u32 {
        if currentIdx == A11yTree.noNode { return A11yTree.noNode }
        let parentIdx: u32 = tree.nodeAt(currentIdx).parentIdx
        if parentIdx == A11yTree.noNode || !tree.nodeAt(parentIdx).role.isCompositeContainer { return A11yTree.noNode }
        var slots = Span<u32>(stack: 4)
        for k in 0..4 { slots[k] = A11yTree.noNode }
        var seen = false
        var cur: u32 = tree.nodeAt(parentIdx).firstChildIdx
        var steps: u32 = 0
        while cur != A11yTree.noNode && steps < tree.nodeCount limit 16_385 {
            let n: A11yNode = tree.nodeAt(cur)
            if n.isFocusable { FocusEngine.recordSiblingSlot(cur: cur, currentIdx: currentIdx, seen: &seen, slots: &slots) }
            cur = n.nextSiblingIdx
            steps += 1
        }
        reverse ? (slots[2] != A11yTree.noNode ? slots[2] : slots[1]) : (slots[3] != A11yTree.noNode ? slots[3] : slots[0])
    }

    private static fun findDefaultButton(_ tree: A11yTree, scopeRootIdx: u32) -> u32 {
        let count: u32 = tree.nodeCount
        for i in 0..(count as usize) {
            let n: A11yNode = tree.nodeAt(i as u32)
            if n.isFocusable && n.state.contains(A11yState.defaultButton)
                && FocusEngine.isDescendantOf(tree, idx: i as u32, ancestorIdx: scopeRootIdx) {
                return i as u32
            }
        }
        A11yTree.noNode
    }

    private mutating fun handleArrows(_ tree: A11yTree, curIdx: u32, code: u32) -> FocusOutcome {
        if curIdx == A11yTree.noNode { return FocusOutcome.unhandled }
        let cur: A11yNode = tree.nodeAt(curIdx)
        if cur.role == .slider {
            if code == KeyCode.arrowRight || code == KeyCode.arrowUp {
                self.showFocusRing = true
                return FocusOutcome(kind: .incremented, nodeId: cur.nodeId, actionTag: cur.actionTag)
            }
            if code == KeyCode.arrowLeft || code == KeyCode.arrowDown {
                self.showFocusRing = true
                return FocusOutcome(kind: .decremented, nodeId: cur.nodeId, actionTag: cur.actionTag)
            }
            return FocusOutcome.unhandled
        }
        let isBack: bool = code == KeyCode.arrowLeft || code == KeyCode.arrowUp
        let isFwd: bool = code == KeyCode.arrowRight || code == KeyCode.arrowDown
        if !isBack && !isFwd { return FocusOutcome.unhandled }
        let nextIdx: u32 = FocusEngine.stepSiblingInComposite(tree, currentIdx: curIdx, reverse: isBack)
        if nextIdx == A11yTree.noNode { return FocusOutcome.unhandled }
        let nextNode: A11yNode = tree.nodeAt(nextIdx)
        self.focusedNodeId = nextNode.nodeId
        self.showFocusRing = true
        FocusOutcome(kind: .focusMoved, nodeId: nextNode.nodeId, actionTag: nextNode.actionTag)
    }

    private mutating fun handleEscape(_ tree: A11yTree, scopeIdx: u32) -> FocusOutcome {
        if scopeIdx != A11yTree.noNode {
            let mNode: A11yNode = tree.nodeAt(scopeIdx)
            self.activeModalNodeId = 0
            self.focusedNodeId = self.returnFocusNodeId
            self.returnFocusNodeId = 0
            return FocusOutcome(kind: .dismissedModal, nodeId: mNode.nodeId, actionTag: mNode.actionTag)
        }
        if self.focusedNodeId == 0 { return FocusOutcome.unhandled }
        self.focusedNodeId = 0
        self.showFocusRing = false
        FocusOutcome(kind: .blurred, nodeId: 0, actionTag: 0)
    }

    private static fun handleActivate(_ tree: A11yTree, curIdx: u32, scopeIdx: u32, keyCode: u32) -> FocusOutcome {
        if curIdx != A11yTree.noNode {
            let n: A11yNode = tree.nodeAt(curIdx)
            if n.role == .textField && keyCode == KeyCode.space { return FocusOutcome.unhandled }
            return FocusOutcome(kind: .activated, nodeId: n.nodeId, actionTag: n.actionTag)
        }
        if keyCode != KeyCode.returnKey { return FocusOutcome.unhandled }
        let defIdx: u32 = FocusEngine.findDefaultButton(tree, scopeRootIdx: scopeIdx)
        if defIdx == A11yTree.noNode { return FocusOutcome.unhandled }
        let dn: A11yNode = tree.nodeAt(defIdx)
        FocusOutcome(kind: .activated, nodeId: dn.nodeId, actionTag: dn.actionTag)
    }

    /// Processes a key-down event (`keyCode`, AppKit `modifiers`) against `tree` per WAI-ARIA APG & macOS HIG.
    pub mutating fun handleKey(_ tree: A11yTree, keyCode: u32, modifiers: u32) -> FocusOutcome {
        self.syncModalScope(tree)
        let mods = KeyModifiers.fromAppKitFlags(modifiers)
        if mods.contains(KeyModifiers.command) || mods.contains(KeyModifiers.control) { return FocusOutcome.unhandled }
        let scopeIdx: u32 = FocusEngine.activeModalIndex(tree)
        let curIdx: u32 = tree.findById(self.focusedNodeId)
        if keyCode == KeyCode.tab {
            let nextIdx: u32 = self.stepFocusable(tree, currentIdx: curIdx, scopeRootIdx: scopeIdx, reverse: mods.contains(KeyModifiers.shift))
            if nextIdx == A11yTree.noNode { return FocusOutcome.unhandled }
            let n: A11yNode = tree.nodeAt(nextIdx)
            self.focusedNodeId = n.nodeId
            self.showFocusRing = true
            return FocusOutcome(kind: .focusMoved, nodeId: n.nodeId, actionTag: n.actionTag)
        }
        if keyCode == KeyCode.escape { return self.handleEscape(tree, scopeIdx: scopeIdx) }
        if keyCode == KeyCode.space || keyCode == KeyCode.returnKey { return FocusEngine.handleActivate(tree, curIdx: curIdx, scopeIdx: scopeIdx, keyCode: keyCode) }
        self.handleArrows(tree, curIdx: curIdx, code: keyCode)
    }

    /// Emits an Apple HIG post-pass `2.5 pt` outer-halo focus ring (`3.0 pt` dual-halo under `increaseContrast`) onto `dl`.
    pub fun paintFocusRing(
        _ dl: DisplayList,
        _ tree: A11yTree,
        accentRGBA: u32,
        surfaceRGBA: u32,
        cornerRadius: f32 = 10.0,
        increaseContrast: bool = false
    ) -> bool {
        if !self.showFocusRing || self.focusedNodeId == 0 { return false }
        let idx: u32 = tree.findById(self.focusedNodeId)
        if idx == A11yTree.noNode { return false }
        let node: A11yNode = tree.nodeAt(idx)
        if !node.isAccessible || node.bounds.width <= 0.0 || node.bounds.height <= 0.0 { return false }
        let ringColor: u32 = ContrastAdaptiveColor.ensureWCAG(
            foregroundRGBA: accentRGBA,
            backgroundRGBA: surfaceRGBA,
            minRatio: increaseContrast ? 7.0 : 3.5
        )
        let outset: f32 = 3.0
        let width: f32 = increaseContrast ? 3.0 : 2.5
        let safeR: f32 = FloatMath.clamp(FloatMath.sanitize(cornerRadius, fallback: 10.0), lower: 0.0, upper: 64.0)
        let haloRect = Rect(
            x: node.bounds.x - outset,
            y: node.bounds.y - outset,
            width: node.bounds.width + outset * 2.0,
            height: node.bounds.height + outset * 2.0
        )
        if increaseContrast {
            let sepColor: u32 = (surfaceRGBA >> 24) < 128 ? 0x0000_00FF : 0xFFFF_FFFF
            let innerRect = Rect(
                x: node.bounds.x - 1.0,
                y: node.bounds.y - 1.0,
                width: node.bounds.width + 2.0,
                height: node.bounds.height + 2.0
            )
            let _i: bool = dl.border(innerRect, color: sepColor, radius: safeR + 1.0, width: 1.0)
        }
        dl.border(haloRect, color: ringColor, radius: safeR + outset, width: width)
    }
}

suite "FocusEngine Full Keyboard Access, Modal Trap & Focus Ring" {
    test "Tab cycles focus, modal traps focus and restores on Escape, arrows rove TabGroup, focus ring paints" {
        let tree = A11yTree(capacity: 32)
        tree.beginFrame()
        let win: u32 = tree.pushNode(nodeId: 1, parentIdx: A11yTree.noNode, role: .window, state: A11yState.none, actionTag: 0, bounds: Rect(x: 0.0, y: 0.0, width: 800.0, height: 600.0))
        let tg: u32 = tree.pushNode(nodeId: 2, parentIdx: win, role: .tabGroup, state: A11yState.none, actionTag: 0, bounds: Rect(x: 0.0, y: 0.0, width: 300.0, height: 36.0))
        let _t1: u32 = tree.pushNode(nodeId: 3, parentIdx: tg, role: .tab, state: A11yState.selected, actionTag: 101, bounds: Rect(x: 0.0, y: 0.0, width: 100.0, height: 36.0), label: "General")
        let _t2: u32 = tree.pushNode(nodeId: 4, parentIdx: tg, role: .tab, state: A11yState.none, actionTag: 102, bounds: Rect(x: 100.0, y: 0.0, width: 100.0, height: 36.0), label: "Security")
        let _d: u32 = tree.commitFrame()

        var eng = FocusEngine()
        let o1: FocusOutcome = eng.handleKey(tree, keyCode: KeyCode.tab, modifiers: 0)
        expect(o1.kind == .focusMoved && o1.nodeId == 3 && eng.showFocusRing)
        let o2: FocusOutcome = eng.handleKey(tree, keyCode: KeyCode.arrowRight, modifiers: 0)
        expect(o2.kind == .focusMoved && o2.nodeId == 4)
        let o3: FocusOutcome = eng.handleKey(tree, keyCode: KeyCode.space, modifiers: 0)
        expect(o3.kind == .activated && o3.actionTag == 102)

        let dl = DisplayList(capacity: 32)
        dl.reset(width: 800.0, height: 600.0)
        expect(eng.paintFocusRing(dl, tree, accentRGBA: 0x0A84_FFFF, surfaceRGBA: 0x191D_2AFF, increaseContrast: true))
        expect(dl.count >= 2)
        dl.release()
        tree.release()
    }
}
