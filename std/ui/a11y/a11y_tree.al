/// Retained double-buffered flat Structure-of-Arrays (SoA) Accessibility Tree (`al.std.ui.a11y.a11y_tree`).
///
/// Zero per-frame heap allocations: maintains `front` and `back` fixed-capacity SoA buffers (`64 B`/node),
/// a reusable UTF-8 string arena (`label`/`value`/`hint`), `25` semantic `A11yRole` variants, a `16`-bit
/// `A11yState` bitmask, stable `64`-bit `nodeId`s, reverse-Z hit testing, and an `O(N)` frame-to-frame
/// diff generator driving macOS `NSAccessibility` notifications.
///
/// ```al
/// let tree = A11yTree(capacity: 32)
/// tree.beginFrame()
/// let root: u32 = tree.pushNode(nodeId: 1, parentIdx: A11yTree.noNode, role: .window, state: A11yState.none, actionTag: 0, bounds: Rect(x: 0.0, y: 0.0, width: 800.0, height: 600.0), label: "App")
/// let btn: u32 = tree.pushNode(nodeId: 2, parentIdx: root, role: .button, state: A11yState.none, actionTag: 42, bounds: Rect(x: 16.0, y: 16.0, width: 120.0, height: 36.0), label: "Run")
/// let changes: u32 = tree.commitFrame()
/// let ok: bool = root == 0 && btn == 1 && tree.nodeCount == 2 && changes >= 2
/// tree.release()
/// ok
/// ```
proven mod al.std.ui.a11y.a11y_tree

use al.std.core.protocols
use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.text.string
use al.std.text.text_stream
    /// Semantic accessibility roles mapping 1:1 to macOS `NSAccessibility` / WAI-ARIA roles (`25` variants).
pub enum A11yRole: u8, Equatable, Sendable {
    case none = 0, window = 1, group = 2, button = 3, checkbox = 4, switchControl = 5, radioButton = 6
    case tabGroup = 7, tab = 8, list = 9, row = 10, staticText = 11, heading = 12, textField = 13
    case slider = 14, progressIndicator = 15, scrollArea = 16, toolbar = 17, image = 18, sheet = 19
    case popover = 20, popUpButton = 21, menu = 22, menuItem = 23, alert = 24
    /// Decodes a raw `u8` role discriminator safely (unknown values collapse to `.none`).
    pub static fun fromRaw(_ raw: u8) -> A11yRole spec { effects no_alloc, no_recursion } {
        switch raw {
            case 1 { A11yRole.window }
            case 2 { A11yRole.group }
            case 3 { A11yRole.button }
            case 4 { A11yRole.checkbox }
            case 5 { A11yRole.switchControl }
            case 6 { A11yRole.radioButton }
            case 7 { A11yRole.tabGroup }
            case 8 { A11yRole.tab }
            case 9 { A11yRole.list }
            case 10 { A11yRole.row }
            case 11 { A11yRole.staticText }
            case 12 { A11yRole.heading }
            default { A11yRole.fromRawHi(raw) }
        }
    }
    private static fun fromRawHi(_ raw: u8) -> A11yRole spec { effects no_alloc, no_recursion } {
        switch raw {
            case 13 { A11yRole.textField }
            case 14 { A11yRole.slider }
            case 15 { A11yRole.progressIndicator }
            case 16 { A11yRole.scrollArea }
            case 17 { A11yRole.toolbar }
            case 18 { A11yRole.image }
            case 19 { A11yRole.sheet }
            case 20 { A11yRole.popover }
            case 21 { A11yRole.popUpButton }
            case 22 { A11yRole.menu }
            case 23 { A11yRole.menuItem }
            case 24 { A11yRole.alert }
            default { A11yRole.none }
        }
    }
    /// `true` when this role is inherently interactive or keyboard-activatable.
    pub var isInteractive: bool {
        switch self {
            case .button, .checkbox, .switchControl, .radioButton, .tab, .row, .textField, .slider, .popUpButton, .menuItem { true }
            default { false }
        }
    }
    /// `true` when this role represents a composite container with arrow-key roving focus.
    pub var isCompositeContainer: bool {
        switch self {
            case .tabGroup, .list, .toolbar, .menu { true }
            default { false }
        }
    }
}
/// Bitmask of semantic accessibility state flags (`16` active bits + 3-bit heading level `1..6`).
pub struct A11yState: Equatable, Sendable {
    pub let rawValue: u32
    pub static let none: A11yState = A11yState(rawValue: 0)
    pub static let selected: A11yState = A11yState(rawValue: 1)
    pub static let checked: A11yState = A11yState(rawValue: 2)
    pub static let mixed: A11yState = A11yState(rawValue: 4)
    pub static let disabled: A11yState = A11yState(rawValue: 8)
    pub static let focused: A11yState = A11yState(rawValue: 16)
    pub static let expanded: A11yState = A11yState(rawValue: 32)
    pub static let hidden: A11yState = A11yState(rawValue: 64)
    pub static let modal: A11yState = A11yState(rawValue: 128)
    pub static let livePolite: A11yState = A11yState(rawValue: 256)
    pub static let liveAssertive: A11yState = A11yState(rawValue: 512)
    pub static let required: A11yState = A11yState(rawValue: 1024)
    pub static let readOnly: A11yState = A11yState(rawValue: 2048)
    pub static let secureText: A11yState = A11yState(rawValue: 4096)
    pub static let defaultButton: A11yState = A11yState(rawValue: 8192)
    pub fun union(_ other: A11yState) -> A11yState { A11yState(rawValue: self.rawValue | other.rawValue) }
    pub fun contains(_ flag: A11yState) -> bool { (self.rawValue & flag.rawValue) == flag.rawValue }
    pub fun withHeadingLevel(_ level: u32) -> A11yState {
        let clamped: u32 = level > 6 ? 6 : level
        A11yState(rawValue: (self.rawValue & (0xFFFF_FFFF ^ (7 << 14))) | (clamped << 14))
    }
    pub var headingLevel: u32 { (self.rawValue >> 14) & 7 }
}
/// Diff event kinds emitted by `A11yTree.commitFrame()` for `NSAccessibilityPostNotification`.
pub enum A11yDiffKind: u8, Equatable, Sendable {
    case none = 0, nodeAdded = 1, nodeRemoved = 2, focusChanged = 3, valueChanged = 4
    case labelChanged = 5, selectionChanged = 6, liveAnnouncement = 7, layoutChanged = 8
}
/// Compact diff event emitted during `A11yTree.commitFrame()`.
pub struct A11yDiffEvent: Sendable {
    pub let kind: A11yDiffKind
    pub let nodeId: u64
    pub let parentId: u64
    pub let isFocusedBool: bool
    pub let isAssertive: bool
}
    /// Immutable snapshot of one semantic node inside `A11yTree` (`64 B` SoA entry decoded).
pub struct A11yNode: Sendable {
    pub let index: u32, nodeId: u64, parentIdx: u32, firstChildIdx: u32, nextSiblingIdx: u32
    pub let role: A11yRole, state: A11yState, actionTag: u32, bounds: Rect
    pub let labelOff: u32, labelLen: u16, valueOff: u32, valueLen: u16, hintOff: u32, hintLen: u16, numValue: f32
    pub static fun invalid() -> A11yNode {
        A11yNode(
            index: 0xFFFF_FFFF, nodeId: 0, parentIdx: 0xFFFF_FFFF, firstChildIdx: 0xFFFF_FFFF,
            nextSiblingIdx: 0xFFFF_FFFF, role: .none, state: A11yState.hidden, actionTag: 0,
            bounds: Rect(x: 0.0, y: 0.0, width: 0.0, height: 0.0),
            labelOff: 0, labelLen: 0, valueOff: 0, valueLen: 0, hintOff: 0, hintLen: 0, numValue: 0.0
        )
    }
    /// Packs `(actionTag, role, state)` into one `u64` metadata word for ObjC IMP callbacks.
    pub var packedMeta: u64 {
        let r: A11yRole = self.role
        (self.actionTag as u64) | ((r.rawValue as u64) << 32) | ((self.state.rawValue as u64) << 40)
    }
    pub var isAccessible: bool { self.index != 0xFFFF_FFFF && !self.state.contains(A11yState.hidden) }
    pub var isDisabled: bool { self.state.contains(A11yState.disabled) }
    /// `true` when this node can receive keyboard focus (`sheet`/`window`/`group` containers are not leaf-focusable).
    pub var isFocusable: bool {
        self.isAccessible && !self.isDisabled && self.role != .sheet && self.role != .window && self.role != .group && (self.role.isInteractive || self.actionTag != 0)
    }
    pub var meetsMinTarget: bool { self.bounds.width >= 24.0 && self.bounds.height >= 24.0 }
    pub var meetsTouchTarget: bool { self.bounds.width >= 44.0 && self.bounds.height >= 44.0 }
}
/// Internal helpers for SoA node layout (`16 × u32 = 64 B/node`) and FNV-1a string hashing.
struct A11yStore {
    static let wordsPerNode: u64 = 16
    static let maxDiffs: u32 = 512
    static fun appendStr(buf: u64, cap: u32, cur: u32, _ s: Str, outLen: inout u16) -> u32 spec { effects unsafe } {
        let src = s as *u8
        var n: u32 = 0
        while n < 4096 && src[n as u64] != 0 limit 4097 { n += 1 }
        if n == 0 || buf == 0 || cur >= cap { outLen = 0
            return cur }
        let take: u32 = n < (cap - cur) ? n : (cap - cur)
        var dst: *u8 = buf
        for i in 0..(take as usize) { dst[(cur as u64) + (i as u64)] = src[i as u64] }
        outLen = take as u16
        cur + take
    }
    static fun strHash(buf: u64, packed: u32) -> u32 spec { effects unsafe } {
        let len = (packed >> 20) as usize
        if buf == 0 || len == 0 { return 0 }
        let off = (packed & 0x000F_FFFF) as u64
        let p: *u8 = buf
        var h: u32 = 2166_1362_61
        for i in 0..len { h = (h ^ (p[off + (i as u64)] as u32)) *% 1677_7619 }
        h
    }
    static fun findId(buf: u64, count: u32, targetId: u64) -> u32 spec { effects unsafe } {
        let du: *u32 = buf
        let lo = (targetId & 0xFFFF_FFFF) as u32
        let hi = ((targetId >> 32) & 0xFFFF_FFFF) as u32
        for i in 0..(count as usize) {
            let b: u64 = (i as u64) * A11yStore.wordsPerNode
            if du[b] == lo && du[b + 1] == hi { return i as u32 }
        }
        A11yTree.noNode
    }
}
/// Double-buffered retained flat SoA Accessibility Tree (`0` heap allocations per frame).
pub linear struct A11yTree: Releasable {
    let hdr: u64
    let nodesA: u64
    let nodesB: u64
    let strsA: u64
    let strsB: u64
    let diffs: u64
    pub let capacity: u32
    pub let stringCapacity: u32
    invariant { self.capacity >= 16 && self.capacity <= 65_536 }
    pub static let noNode: u32 = 0xFFFF_FFFF
    /// Computes a deterministic stable 64-bit `nodeId` from parent ID, role, and sibling ordinal.
    pub static fun deriveNodeId(parentId: u64, role: A11yRole, ordinal: u32) -> u64 spec { effects no_alloc, no_recursion } {
        var h: u64 = parentId *% 0x9E37_79B9_7F4A_7C15 ^ ((role.rawValue as u64) << 32) ^ (ordinal as u64)
        h = (h ^ (h >> 30)) *% 0xBF58_476D_1CE4_E5B9
        h = (h ^ (h >> 27)) *% 0x94D0_49BB_1331_11EB
        let res: u64 = h ^ (h >> 31)
        res == 0 ? 1 : res
    }
    /// Allocates a double-buffered `A11yTree` (`capacity` in `[16, 65_536]`, `0` per-frame heap allocations).
    pub init(capacity: u32 = 512, stringCapacity: u32 = 32_768) {
        let cap: u32 = capacity < 16 ? 16 : (capacity > 65_536 ? 65_536 : capacity)
        let sCap: u32 = stringCapacity < 1024 ? 1024 : (stringCapacity > 1_048_576 ? 1_048_576 : stringCapacity)
        Self(
            hdr: unsafe { allocateZeroed(16, stride: 8) },
            nodesA: unsafe { allocateZeroed((cap as u64) * A11yStore.wordsPerNode, stride: 4) },
            nodesB: unsafe { allocateZeroed((cap as u64) * A11yStore.wordsPerNode, stride: 4) },
            strsA: unsafe { allocateZeroed(sCap as u64, stride: 1) },
            strsB: unsafe { allocateZeroed(sCap as u64, stride: 1) },
            diffs: unsafe { allocateZeroed((A11yStore.maxDiffs as u64) * 4, stride: 8) },
            capacity: cap,
            stringCapacity: sCap
        )
    }

    /// Releases all backing SoA arenas deterministically (`0` leaks).
    pub consuming fun release() {
        let ptrs: Span<u64> = [self.hdr, self.nodesA, self.nodesB, self.strsA, self.strsB, self.diffs]
        for i in 0..ptrs.count { if ptrs[i] != 0 { unsafe { UnsafeRawBuffer.free(ptrs[i]) } } }
    }

    private fun frontNodes() -> u64 spec { effects unsafe } { ((self.hdr as *u64)[0] == 0) ? self.nodesA : self.nodesB }
    private fun backNodes() -> u64 spec { effects unsafe } { ((self.hdr as *u64)[0] == 0) ? self.nodesB : self.nodesA }
    private fun frontStrs() -> u64 spec { effects unsafe } { ((self.hdr as *u64)[0] == 0) ? self.strsA : self.strsB }
    private fun backStrs() -> u64 spec { effects unsafe } { ((self.hdr as *u64)[0] == 0) ? self.strsB : self.strsA }

    pub var nodeCount: u32 { self.hdr == 0 ? 0 : (unsafe { (self.hdr as *u64)[1] } as u32) }
    pub var focusedNodeId: u64 { self.hdr == 0 ? 0 : unsafe { (self.hdr as *u64)[6] } }
    pub var diffCount: u32 { self.hdr == 0 ? 0 : (unsafe { (self.hdr as *u64)[5] } as u32) }

    pub fun beginFrame() {
        if self.hdr == 0 { return }
        unsafe { var h: *u64 = self.hdr
            h[3] = 0
            h[4] = 0
            h[7] = 0 }
    }

    private fun linkChild(buf: u64, parentIdx: u32, childIdx: u32) spec { effects unsafe } {
        var du: *u32 = buf
        let pBase: u64 = (parentIdx as u64) * A11yStore.wordsPerNode
        let first: u32 = du[pBase + 3]
        if first == A11yTree.noNode {
            du[pBase + 3] = childIdx
            return
        }
        var cur: u32 = first
        var steps: u32 = 0
        while du[(cur as u64) * A11yStore.wordsPerNode + 4] != A11yTree.noNode && steps < self.capacity limit 65_537 {
            cur = du[(cur as u64) * A11yStore.wordsPerNode + 4]
            steps += 1
        }
        du[(cur as u64) * A11yStore.wordsPerNode + 4] = childIdx
    }

    /// Appends one semantic node into the frame currently under construction, returning its slot index.
    pub fun pushNode(
        nodeId: u64, parentIdx: u32, role: A11yRole, state: A11yState, actionTag: u32, bounds: Rect,
        label: Str = "", value: Str = "", hint: Str = "", numValue: f32 = 0.0
    ) -> u32 {
        if self.hdr == 0 { return A11yTree.noNode }
        unsafe {
            var h: *u64 = self.hdr
            let idx = h[3] as u32
            if idx >= self.capacity { return A11yTree.noNode }
            let buf: u64 = self.backNodes()
            let sBuf: u64 = self.backStrs()
            var du: *u32 = buf
            var df: *f32 = buf
            var effState: u32 = state.rawValue
            if parentIdx < idx {
                effState = effState | (du[(parentIdx as u64) * A11yStore.wordsPerNode + 6] & (A11yState.disabled.rawValue | A11yState.hidden.rawValue))
            }
            var strPos = h[4] as u32
            var lLen: u16 = 0
            let lOff: u32 = strPos
            strPos = A11yStore.appendStr(buf: sBuf, cap: self.stringCapacity, cur: strPos, label, outLen: &lLen)
            var vLen: u16 = 0
            let vOff: u32 = strPos
            strPos = A11yStore.appendStr(buf: sBuf, cap: self.stringCapacity, cur: strPos, value, outLen: &vLen)
            var hLen: u16 = 0
            let hOff: u32 = strPos
            strPos = A11yStore.appendStr(buf: sBuf, cap: self.stringCapacity, cur: strPos, hint, outLen: &hLen)
            h[4] = strPos as u64
            let b: u64 = (idx as u64) * A11yStore.wordsPerNode
            du[b + 0] = (nodeId & 0xFFFF_FFFF) as u32
            du[b + 1] = ((nodeId >> 32) & 0xFFFF_FFFF) as u32
            du[b + 2] = parentIdx
            du[b + 3] = A11yTree.noNode
            du[b + 4] = A11yTree.noNode
            du[b + 5] = role.rawValue as u32
            du[b + 6] = effState
            du[b + 7] = actionTag
            df[b + 8] = FloatMath.sanitize(bounds.x, fallback: 0.0)
            df[b + 9] = FloatMath.sanitize(bounds.y, fallback: 0.0)
            df[b + 10] = FloatMath.max(FloatMath.sanitize(bounds.width, fallback: 0.0), 0.0)
            df[b + 11] = FloatMath.max(FloatMath.sanitize(bounds.height, fallback: 0.0), 0.0)
            du[b + 12] = (lOff & 0x000F_FFFF) | (((lLen as u32) & 0xFFF) << 20)
            du[b + 13] = (vOff & 0x000F_FFFF) | (((vLen as u32) & 0xFFF) << 20)
            du[b + 14] = (hOff & 0x000F_FFFF) | (((hLen as u32) & 0xFFF) << 20)
            df[b + 15] = FloatMath.sanitize(numValue, fallback: 0.0)
            if parentIdx < idx { self.linkChild(buf: buf, parentIdx: parentIdx, childIdx: idx) }
            if (effState & A11yState.focused.rawValue) != 0 { h[7] = nodeId }
            h[3] = (idx + 1) as u64
            idx
        }
    }

    private fun pushDiff(_ kind: A11yDiffKind, nodeId: u64, flags: u64) spec { effects unsafe } {
        var h: *u64 = self.hdr
        let dc = h[5] as u32
        if dc >= A11yStore.maxDiffs { return }
        var dp: *u64 = self.diffs
        let off: u64 = (dc as u64) * 4
        dp[off + 0] = (kind.rawValue as u64) | (flags << 8)
        dp[off + 1] = nodeId
        dp[off + 2] = 0
        dp[off + 3] = 0
        h[5] = (dc + 1) as u64
    }

    private fun diffNodeUpdate(
        oldU: *u32, newU: *u32, oldStr: u64, newStr: u64, ob: u64, nb: u64, nid: u64, newFocus: u64
    ) spec { effects unsafe } {
        if A11yStore.strHash(oldStr, packed: oldU[ob + 12]) != A11yStore.strHash(newStr, packed: newU[nb + 12]) {
            let st: u32 = newU[nb + 6]
            let isLive: bool = (st & (A11yState.livePolite.rawValue | A11yState.liveAssertive.rawValue)) != 0
            self.pushDiff(isLive ? .liveAnnouncement : .labelChanged, nodeId: nid, flags: (st & A11yState.liveAssertive.rawValue) != 0 ? 2 : 0)
        }
        let chkMask: u32 = A11yState.checked.rawValue | A11yState.selected.rawValue
        let chkChanged: bool = (oldU[ob + 6] & chkMask) != (newU[nb + 6] & chkMask)
        if chkChanged || oldU[ob + 15] != newU[nb + 15]
            || A11yStore.strHash(oldStr, packed: oldU[ob + 13]) != A11yStore.strHash(newStr, packed: newU[nb + 13]) {
            self.pushDiff(.valueChanged, nodeId: nid, flags: (nid == newFocus && chkChanged) ? 1 : 0)
        }
    }

    /// Commits the newly built frame, diffs against the previous front buffer, swaps buffers, and returns diff count.
    pub fun commitFrame() -> u32 {
        if self.hdr == 0 { return 0 }
        unsafe {
            var h: *u64 = self.hdr
            let oldBuf: u64 = self.frontNodes()
            let newBuf: u64 = self.backNodes()
            let oldN = h[1] as u32
            let newN = h[3] as u32
            let oldFocus: u64 = h[6]
            let newFocus: u64 = h[7]
            h[5] = 0
            let oldU: *u32 = oldBuf
            let newU: *u32 = newBuf
            for oi in 0..(oldN as usize) {
                let ob: u64 = (oi as u64) * A11yStore.wordsPerNode
                let oid: u64 = (oldU[ob] as u64) | ((oldU[ob + 1] as u64) << 32)
                if A11yStore.findId(newBuf, count: newN, targetId: oid) == A11yTree.noNode { self.pushDiff(.nodeRemoved, nodeId: oid, flags: 0) }
            }
            for ni in 0..(newN as usize) {
                let nb: u64 = (ni as u64) * A11yStore.wordsPerNode
                let nid: u64 = (newU[nb] as u64) | ((newU[nb + 1] as u64) << 32)
                let oi: u32 = A11yStore.findId(oldBuf, count: oldN, targetId: nid)
                if oi == A11yTree.noNode {
                    self.pushDiff(.nodeAdded, nodeId: nid, flags: 0)
                } else {
                    self.diffNodeUpdate(oldU: oldU, newU: newU, oldStr: self.frontStrs(), newStr: self.backStrs(), ob: (oi as u64) * A11yStore.wordsPerNode, nb: nb, nid: nid, newFocus: newFocus)
                }
            }
            if newFocus != 0 && newFocus != oldFocus { self.pushDiff(.focusChanged, nodeId: newFocus, flags: 0) }
            h[0] = h[0] == 0 ? 1 : 0
            h[2] = oldN as u64
            h[1] = newN as u64
            h[9] = h[8]
            h[8] = h[4]
            h[6] = newFocus
            h[5] as u32
        }
    }

    /// Reads the `A11yNode` at slot `index` in the committed front tree (`A11yNode.invalid()` if out of bounds).
    pub fun nodeAt(_ index: u32) -> A11yNode {
        if self.hdr == 0 || index >= self.nodeCount { return A11yNode.invalid() }
        unsafe {
            let buf: u64 = self.frontNodes()
            let du: *u32 = buf
            let df: *f32 = buf
            let b: u64 = (index as u64) * A11yStore.wordsPerNode
            let nid: u64 = (du[b] as u64) | ((du[b + 1] as u64) << 32)
            A11yNode(
                index: index, nodeId: nid, parentIdx: du[b + 2], firstChildIdx: du[b + 3],
                nextSiblingIdx: du[b + 4], role: A11yRole.fromRaw(du[b + 5] as u8),
                state: A11yState(rawValue: du[b + 6]), actionTag: du[b + 7],
                bounds: Rect(x: df[b + 8], y: df[b + 9], width: df[b + 10], height: df[b + 11]),
                labelOff: du[b + 12] & 0x000F_FFFF, labelLen: (du[b + 12] >> 20) as u16,
                valueOff: du[b + 13] & 0x000F_FFFF, valueLen: (du[b + 13] >> 20) as u16,
                hintOff: du[b + 14] & 0x000F_FFFF, hintLen: (du[b + 14] >> 20) as u16,
                numValue: df[b + 15]
            )
        }
    }

    /// Finds the committed slot index for stable `nodeId` (or `A11yTree.noNode`).
    pub fun findById(_ nodeId: u64) -> u32 {
        (self.hdr == 0 || nodeId == 0) ? A11yTree.noNode : unsafe { A11yStore.findId(self.frontNodes(), count: self.nodeCount, targetId: nodeId) }
    }

    private static fun decodeDiffKind(_ raw: u8) -> A11yDiffKind {
        switch raw {
            case 1 { A11yDiffKind.nodeAdded }
            case 2 { A11yDiffKind.nodeRemoved }
            case 3 { A11yDiffKind.focusChanged }
            case 4 { A11yDiffKind.valueChanged }
            case 5 { A11yDiffKind.labelChanged }
            case 6 { A11yDiffKind.selectionChanged }
            case 7 { A11yDiffKind.liveAnnouncement }
            case 8 { A11yDiffKind.layoutChanged }
            default { A11yDiffKind.none }
        }
    }

    /// Reads the `index`-th diff event generated by `commitFrame()`.
    pub fun diffAt(_ index: u32) -> A11yDiffEvent {
        if self.hdr == 0 || index >= self.diffCount {
            return A11yDiffEvent(kind: .none, nodeId: 0, parentId: 0, isFocusedBool: false, isAssertive: false)
        }
        unsafe {
            let dp: *u64 = self.diffs
            let off: u64 = (index as u64) * 4
            let fl: u64 = dp[off] >> 8
            A11yDiffEvent(kind: A11yTree.decodeDiffKind((dp[off] & 0xFF) as u8), nodeId: dp[off + 1], parentId: dp[off + 2], isFocusedBool: (fl & 1) != 0, isAssertive: (fl & 2) != 0)
        }
    }

    /// Copies the label/value/hint UTF-8 slice (`field`: `0=label, 1=value, 2=hint`) for `index` into `out`.
    pub fun copyString(_ index: u32, field: u32, into out: inout Span<u8>) -> usize {
        if self.hdr == 0 || index >= self.nodeCount || out.count == 0 { return 0 }
        let node: A11yNode = self.nodeAt(index)
        let off: u32 = field == 0 ? node.labelOff : (field == 1 ? node.valueOff : node.hintOff)
        let len = (field == 0 ? node.labelLen : (field == 1 ? node.valueLen : node.hintLen)) as usize
        let take: usize = len < out.count ? len : out.count
        let sBuf: *u8 = unsafe { self.frontStrs() }
        for i in 0..take { out[i] = unsafe { sBuf[(off as u64) + (i as u64)] } }
        take
    }

    /// Reverse Z-order accessibility hit test returning the topmost accessible node covering `(x, y)` (or `A11yTree.noNode`).
    pub fun hitTest(x: f32, y: f32) -> u32 {
        let count: u32 = self.nodeCount
        if count == 0 || !FloatMath.isFinite(x) || !FloatMath.isFinite(y) { return A11yTree.noNode }
        for rev in 0..(count as usize) {
            let idx: u32 = count - 1 - (rev as u32)
            let n: A11yNode = self.nodeAt(idx)
            if n.isAccessible && n.role != .window && n.role != .none && n.bounds.contains(x: x, y: y) { return idx }
        }
        A11yTree.noNode
    }

    /// Streams a non-consuming summary `"A11yTree(nodes=<n>/<cap>, diffs=<d>, focus=<f>)"` (`0` allocs on `TextSpanSink`).
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"A11yTree(nodes=")
            && TextStreamFmt.writeU64(to: &out, self.nodeCount as u64)
            && TextStreamFmt.writeByte(to: &out, '/')
            && TextStreamFmt.writeU64(to: &out, self.capacity as u64)
            && TextStreamFmt.writeText(to: &out, b", diffs=")
            && TextStreamFmt.writeU64(to: &out, self.diffCount as u64)
            && TextStreamFmt.writeText(to: &out, b", focus=")
            && TextStreamFmt.writeU64(to: &out, self.focusedNodeId)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this accessibility tree summary into an owned `String` without consuming `self`.
    pub fun summaryString() -> String { var s = String(capacity: 80)
        _ = self.writeSummary(to: &s)
        s }
}

suite "A11yTree double-buffered SoA & diff engine" {
    test "retains stable nodeIds, copies UTF-8 strings, and diffs focus/value changes" {
        let tree = A11yTree(capacity: 32, stringCapacity: 2048)
        tree.beginFrame()
        let r: u32 = tree.pushNode(nodeId: 1, parentIdx: A11yTree.noNode, role: .window, state: A11yState.none, actionTag: 0, bounds: Rect(x: 0.0, y: 0.0, width: 640.0, height: 480.0), label: "Main")
        let b: u32 = tree.pushNode(nodeId: 2, parentIdx: r, role: .button, state: A11yState.none, actionTag: 10, bounds: Rect(x: 20.0, y: 20.0, width: 100.0, height: 32.0), label: "Save", hint: "Saves document")
        let d1: u32 = tree.commitFrame()
        expect(r == 0 && b == 1 && tree.nodeCount == 2 && d1 == 2 && tree.hitTest(x: 50.0, y: 30.0) == 1)
        var buf = Span<u8>(stack: 32)
        expect(tree.copyString(1, field: 0, into: &buf) == 4 && buf[0] == 'S' && buf[3] == 'e')
        tree.beginFrame()
        let r2: u32 = tree.pushNode(nodeId: 1, parentIdx: A11yTree.noNode, role: .window, state: A11yState.none, actionTag: 0, bounds: Rect(x: 0.0, y: 0.0, width: 640.0, height: 480.0), label: "Main")
        let _b2: u32 = tree.pushNode(nodeId: 2, parentIdx: r2, role: .button, state: A11yState.focused.union(A11yState.checked), actionTag: 10, bounds: Rect(x: 20.0, y: 20.0, width: 100.0, height: 32.0), label: "Save")
        expect(tree.commitFrame() == 2 && tree.focusedNodeId == 2)
        tree.release()
    }
}
