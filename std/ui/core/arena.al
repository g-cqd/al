/// Zero-allocation flat Structure-of-Arrays (SoA) declarative UI node arena & `ScrollStateTable` (`al.std.ui.core.arena`).
///
/// Pre-allocated once per window/session (`linear struct UIScene`) and bump-reset in `O(1)` per frame
/// (`0` heap allocations per frame). Uses strict pre-order parent-before-child ordering so layout,
/// painting, and clip-aware Z-order hit-testing run iteratively in `O(N)` with zero recursion.
///
/// ```al
/// let store = UIScene(capacity: 16, textCapacity: 64)
/// let h: u64 = unsafe { store.headerAddress() }
/// let idx: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.vStack) }
/// let ok: bool = idx == 0 && store.nodeCount() == 1
/// store.release()
/// ok
/// ```
proven mod al.std.ui.core.arena

use al.std.core.protocols
use al.std.graphics.font.font_raster
use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.text.string
use al.std.text.text_stream
/// Node kind identifiers stored in the flat SoA arena.
pub struct UINodeKind: Sendable {
    /// Root scene container node (`0`).
    pub static let root: u32 = 0
    /// Vertical stack container (`1`).
    pub static let vStack: u32 = 1
    /// Horizontal stack container (`2`).
    pub static let hStack: u32 = 2
    /// Depth-layered overlay stack container (`3`).
    pub static let zStack: u32 = 3
    /// Styled card surface container (`4`).
    pub static let card: u32 = 4
    /// Static or dynamic text leaf node (`5`).
    pub static let text: u32 = 5
    /// Interactive pressable button node (`6`).
    pub static let button: u32 = 6
    /// Flexible expanding layout spacer (`7`).
    pub static let spacer: u32 = 7
    /// Clipped scrollable viewport container (`8`).
    pub static let scrollView: u32 = 8
    /// Circular SDF progress/gauge ring node (`9`).
    pub static let gauge: u32 = 9
    /// Automatic responsive multi-column grid container (`10`).
    pub static let grid: u32 = 10
    /// Zero-boilerplate automatic scroll container (`11`, backed by `ScrollStateTable`).
    pub static let autoScroll: u32 = 11
}
/// Cross-axis alignment values for stack and overlay containers.
pub enum Alignment {
    case leading
    case center
    case trailing
    case fill
}
/// Edge selector for overloaded `.padding(.horizontal, 12.0)` / `.padding(.vertical, 8.0)`.
pub enum EdgeSet {
    case all
    case horizontal
    case vertical
}
/// Column offsets (each 4-byte word, `37` columns) inside `UIScene`'s flat SoA storage.
pub struct UIColumn: Sendable {
    /// Node kind (`UINodeKind.*`).
    pub static let kind: u64 = 0
    /// Parent node index (`0xFFFF_FFFF` for root).
    pub static let parent: u64 = 1
    /// First child index (`0xFFFF_FFFF` if none).
    pub static let firstChild: u64 = 2
    /// Last child index (`0xFFFF_FFFF` if none).
    pub static let lastChild: u64 = 3
    /// Next sibling index (`0xFFFF_FFFF` if none).
    pub static let nextSibling: u64 = 4
    /// Bit flags (`bit 0` clipped, `bit 1` disabled, `bit 2` gradient, `bit 4` hidden, `bit 10` autoScrollFlag).
    pub static let flags: u64 = 5
    /// AutoScroll activation flag bit (`1024`, bit 10) for `UIColumn.flags`.
    pub static let autoScrollFlag: u32 = 1024
    /// Cross-axis alignment (`0` leading, `1` center, `2` trailing, `3` fill).
    pub static let alignment: u64 = 6
    /// Stack/grid child spacing (`f32`).
    pub static let spacing: u64 = 7
    /// Horizontal padding (`f32`).
    pub static let padH: u64 = 8
    /// Vertical padding (`f32`).
    pub static let padV: u64 = 9
    /// Explicit fixed width (`f32`, `< 0` means auto; `minColumnWidth` on `UINodeKind.grid`).
    pub static let fixedWidth: u64 = 10
    /// Explicit fixed height (`f32`, `< 0` means auto).
    pub static let fixedHeight: u64 = 11
    /// Flex weight (`f32`, `0` = non-flex, `> 0` shares main-axis slack).
    pub static let flexWeight: u64 = 12
    /// Primary background RGBA8 color (`u32`).
    pub static let backgroundColor: u64 = 13
    /// Secondary gradient bottom RGBA8 color (`u32`).
    pub static let backgroundBottom: u64 = 14
    /// Foreground / text RGBA8 color (`u32`).
    pub static let foregroundColor: u64 = 15
    /// Border RGBA8 color (`u32`).
    pub static let borderColor: u64 = 16
    /// Border thickness in points (`f32`).
    pub static let borderWidth: u64 = 17
    /// Corner radius in points (`f32`).
    pub static let cornerRadius: u64 = 18
    /// Drop-shadow blur radius in points (`f32`).
    pub static let shadowBlur: u64 = 19
    /// Text font scale multiplier (`f32`).
    pub static let fontScale: u64 = 20
    /// Offset into inline UTF-8 text arena (`u32`).
    pub static let textOffset: u64 = 21
    /// Length in bytes inside inline text arena (`u32`).
    pub static let textLength: u64 = 22
    /// Measured intrinsic width (`f32`).
    pub static let measuredWidth: u64 = 23
    /// Measured intrinsic height (`f32`).
    pub static let measuredHeight: u64 = 24
    /// Final laid-out X coordinate (`f32`).
    pub static let frameX: u64 = 25
    /// Final laid-out Y coordinate (`f32`).
    pub static let frameY: u64 = 26
    /// Final laid-out width (`f32`).
    pub static let frameWidth: u64 = 27
    /// Final laid-out height (`f32`).
    pub static let frameHeight: u64 = 28
    /// Interactive hit ID (`u32`, `0` = non-interactive).
    pub static let hitID: u64 = 29
    /// Intersected clip-rect X0 (`f32`).
    pub static let clipX: u64 = 30
    /// Intersected clip-rect Y0 (`f32`).
    pub static let clipY: u64 = 31
    /// Letter-spacing / tracking (`f32`).
    pub static let tracking: u64 = 32
    /// Extra line spacing (`f32`).
    pub static let lineSpacing: u64 = 33
    /// Vertical scroll offset in points (`f32`, used by `scrollView` & `autoScroll`).
    pub static let scrollOffset: u64 = 34
    /// Hierarchical alpha multiplier (`f32`, `0.0..1.0`, default `1.0`).
    pub static let opacity: u64 = 35
    /// Custom classic Lp superellipse exponent (`f32`, `1.0..32.0`, default `4.0`).
    pub static let cornerExponent: u64 = 36
}
/// Snapshot of one `ScrollStateTable` slot for tests, paint, and live-resize telemetry.
pub struct ScrollSlotState: Sendable {
    /// Keyed container ID (`hitID` or `nodeIndex + 1`).
    pub let key: u32
    /// Current clamped vertical scroll offset in `[0.0, maxScroll]`.
    pub let offset: f32
    /// Target vertical scroll offset for smooth stepping.
    pub let targetOffset: f32
    /// Measured total content height of all children in points.
    pub let measuredContentH: f32
    /// Laid-out visible viewport inner height in points.
    pub let viewportH: f32
    /// Current scroll velocity in points/second.
    pub let velocity: f32
    /// Maximum scrollable extent (`max(0.0, measuredContentH - viewportH)`).
    pub var maxScroll: f32 { FloatMath.max(self.measuredContentH - self.viewportH, 0.0) }
    /// `true` when content overflows the viewport and scrolling is active.
    pub var isScrollable: bool { self.measuredContentH > self.viewportH + 0.5 }
}
/// Fixed 256-slot zero-alloc `ScrollStateTable` stored at `header[21]` (`256 x 6 x 4B = 6,144 B`).
/// Slot word layout: `[0]=key(u32), [1]=offset(f32), [2]=target(f32), [3]=contentH(f32), [4]=viewportH(f32), [5]=vel(f32)`.
pub struct ScrollStateTable: Sendable {
    /// Maximum persistent scroll containers tracked per `UIScene` (`256`).
    pub static let capacity: usize = 256
    private static fun findSlot(_ table: u64, key: u32, create: bool) -> usize spec { effects unsafe } {
        if table == 0 || key == 0 { return 256 }
        var uTab: *u32 = table
        var freeSlot: usize = 256
        for s in 0..256 {
            let k: u32 = uTab[(s as u64) * 6]
            if k == key { return s }
            if k == 0 && freeSlot == 256 { freeSlot = s }
        }
        if create && freeSlot < 256 {
            let base: u64 = (freeSlot as u64) * 6
            uTab[base] = key
            for j in 1..6 { uTab[base + (j as u64)] = 0 }
            return freeSlot
        }
        256
    }
    /// Reads the `ScrollSlotState` for `key` inside `header` (returns zeroed state if absent).
    pub static fun read(_ header: u64, key: u32) -> ScrollSlotState spec { effects unsafe } {
        if header == 0 || key == 0 { return ScrollSlotState(key: 0, offset: 0.0, targetOffset: 0.0, measuredContentH: 0.0, viewportH: 0.0, velocity: 0.0) }
        let tbl: u64 = (header as *u64)[21]
        let s: usize = ScrollStateTable.findSlot(tbl, key: key, create: false)
        if s >= 256 { return ScrollSlotState(key: 0, offset: 0.0, targetOffset: 0.0, measuredContentH: 0.0, viewportH: 0.0, velocity: 0.0) }
        let fTab: *f32 = tbl
        let b: u64 = (s as u64) * 6
        ScrollSlotState(key: key, offset: fTab[b + 1], targetOffset: fTab[b + 2], measuredContentH: fTab[b + 3], viewportH: fTab[b + 4], velocity: fTab[b + 5])
    }
    /// Applies a scroll delta (`deltaY`) to `key`, clamps `offset` & `targetOffset` to `[0, max(0, contentH - viewportH)]`,
    /// stores updated metrics, and returns the clamped `offset` (`0.0` automatically when `contentH <= viewportH`).
    pub static fun update(_ header: u64, key: u32, contentH: f32, viewportH: f32, deltaY: f32) -> f32 spec { effects unsafe } {
        if header == 0 || key == 0 { return 0.0 }
        let tbl: u64 = (header as *u64)[21]
        let s: usize = ScrollStateTable.findSlot(tbl, key: key, create: true)
        if s >= 256 { return 0.0 }
        var fTab: *f32 = tbl
        let b: u64 = (s as u64) * 6
        let cH: f32 = FloatMath.max(FloatMath.sanitize(contentH, fallback: 0.0), 0.0)
        let vH: f32 = FloatMath.max(FloatMath.sanitize(viewportH, fallback: 0.0), 0.0)
        let maxS: f32 = FloatMath.max(cH - vH, 0.0)
        let dy: f32 = FloatMath.sanitize(deltaY, fallback: 0.0)
        let nextTgt: f32 = maxS <= 0.0 ? 0.0 : FloatMath.clamp(fTab[b + 2] + dy, lower: 0.0, upper: maxS)
        let nextOff: f32 = maxS <= 0.0 ? 0.0 : FloatMath.clamp(fTab[b + 1] + dy, lower: 0.0, upper: maxS)
        fTab[b + 1] = nextOff
        fTab[b + 2] = nextTgt
        fTab[b + 3] = cH
        fTab[b + 4] = vH
        fTab[b + 5] = maxS <= 0.0 ? 0.0 : dy
        nextOff
    }
    /// Sets an explicit scroll offset for `key` (clamped to current `[0, maxScroll]` on next layout).
    pub static fun setOffset(_ header: u64, key: u32, offset: f32) spec { effects unsafe } {
        if header == 0 || key == 0 { return }
        let tbl: u64 = (header as *u64)[21]
        let s: usize = ScrollStateTable.findSlot(tbl, key: key, create: true)
        if s >= 256 { return }
        var fTab: *f32 = tbl
        let b: u64 = (s as u64) * 6
        let off: f32 = FloatMath.max(FloatMath.sanitize(offset, fallback: 0.0), 0.0)
        fTab[b + 1] = off
        fTab[b + 2] = off
    }
}
/// Linear flat SoA arena holding the active declarative UI tree, inline text buffer, `ScrollStateTable`, and interaction state.
pub linear struct UIScene {
    let header: u64
    let columns: u64
    let clipsHi: u64
    let textBuffer: u64
    let stackBuffer: u64
    /// Maximum number of UI nodes stored in this arena (`16..262_144`).
    pub let capacity: u32
    /// Maximum byte capacity of the inline UTF-8 text arena (`256..4_194_304`).
    pub let textCapacity: u32
    invariant { self.capacity >= 16 && self.capacity <= 262_144 && self.textCapacity >= 256 && self.textCapacity <= 4_194_304 }
    /// Creates a pre-allocated declarative UI scene (`capacity` in `[16, 262_144]`, `0` allocs/frame thereafter).
    pub init(capacity: u32 = 512, textCapacity: u32 = 16_384) {
        let cap: u32 = capacity < 16 ? 16 : (capacity > 262_144 ? 262_144 : capacity)
        let tCap: u32 = textCapacity < 256 ? 256 : (textCapacity > 4_194_304 ? 4_194_304 : textCapacity)
        let hdr: u64 = unsafe { allocateZeroed(24, stride: 8) }
        let cols: u64 = unsafe { allocateZeroed((cap as u64) * 37, stride: 4) }
        let cHi: u64 = unsafe { allocateZeroed((cap as u64) * 2, stride: 4) }
        let txt: u64 = unsafe { allocateZeroed(tCap as u64, stride: 1) }
        let stk: u64 = unsafe { allocateZeroed(1024, stride: 4) }
        let scrTbl: u64 = unsafe { allocateZeroed(256 * 6, stride: 4) }
        unsafe {
            var h64: *u64 = hdr
            var h32: *u32 = hdr
            h64[0] = cols
            h64[1] = cHi
            h64[2] = txt
            h64[3] = stk
            h64[4] = cap as u64
            h64[5] = tCap as u64
            h64[9] = 1
            h64[21] = scrTbl
            h32[36] = 0xFFFF_FFFF
        }
        Self(header: hdr, columns: cols, clipsHi: cHi, textBuffer: txt, stackBuffer: stk, capacity: cap, textCapacity: tCap)
    }
    /// Releases all backing SoA arena and `ScrollStateTable` allocations cleanly.
    pub consuming fun release() {
        if self.header != 0 {
            if unsafe { UnsafeRawBuffer.tlsGet() } == self.header { unsafe { UnsafeRawBuffer.tlsSet(0) } }
            let scrTbl: u64 = unsafe { (self.header as *u64)[21] }
            if scrTbl != 0 { unsafe { UnsafeRawBuffer.free(scrTbl) } }
            unsafe { UnsafeRawBuffer.free(self.header) }
        }
        if self.columns != 0 { unsafe { UnsafeRawBuffer.free(self.columns) } }
        if self.clipsHi != 0 { unsafe { UnsafeRawBuffer.free(self.clipsHi) } }
        if self.textBuffer != 0 { unsafe { UnsafeRawBuffer.free(self.textBuffer) } }
        if self.stackBuffer != 0 { unsafe { UnsafeRawBuffer.free(self.stackBuffer) } }
    }
    /// Returns the opaque header address for internal `al.std.ui.*` modules (`effects unsafe`).
    pub fun headerAddress() -> u64 spec { effects unsafe } { self.header }
    /// Current frame node count (`<= capacity`).
    pub fun nodeCount() -> u32 { self.header == 0 ? 0 : (unsafe { (self.header as *u64)[6] } as u32) }
    /// Current frame generation counter (monotonically increments on every `renderScene`).
    pub fun generation() -> u32 { self.header == 0 ? 0 : (unsafe { (self.header as *u64)[9] } as u32) }
    /// Reads persistent `AutoScroll` state for container `key` (`hitID` or `nodeIndex + 1`).
    pub fun scrollState(key: u32) -> ScrollSlotState { unsafe { ScrollStateTable.read(self.header, key: key) } }
    /// Sets an explicit scroll offset for container `key` (automatically clamped to `[0, maxScroll]` during layout).
    pub fun setScrollOffset(key: u32, offset: f32) { unsafe { ScrollStateTable.setOffset(self.header, key: key, offset: offset) } }
    /// Streams a non-consuming summary `"UIScene(nodes=<n>/<cap>, textCap=<tc>, gen=<g>)"` (`0` allocs on `TextSpanSink`).
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"UIScene(nodes=")
            && TextStreamFmt.writeU64(to: &out, self.nodeCount() as u64)
            && TextStreamFmt.writeByte(to: &out, '/')
            && TextStreamFmt.writeU64(to: &out, self.capacity as u64)
            && TextStreamFmt.writeText(to: &out, b", textCap=")
            && TextStreamFmt.writeU64(to: &out, self.textCapacity as u64)
            && TextStreamFmt.writeText(to: &out, b", gen=")
            && TextStreamFmt.writeU64(to: &out, self.generation() as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }
    /// Formats this scene's capacity & frame summary into an owned `String` without consuming `self`.
    pub fun summaryString() -> String {
        var s = String(capacity: 80)
        _ = self.writeSummary(to: &s)
        s
    }
    /// Attaches a dynamic Retina `FontAtlas` (`backingScale` = 2.0 on Retina for 1:1 physical pixels).
    pub fun setFontAtlas(_ atlas: FontAtlas, backingScale: f32 = 2.0) {
        if self.header == 0 { return }
        let s: f32 = FloatMath.clamp(FloatMath.sanitize(backingScale, fallback: 2.0), lower: 1.0, upper: 4.0)
        unsafe {
            var h64: *u64 = self.header
            var hf: *f32 = self.header
            h64[14] = atlas.headerAddress()
            hf[30] = s
            hf[31] = atlas.ascentRatio
            hf[32] = atlas.descentRatio
            hf[33] = atlas.lineHeightRatio
            hf[34] = atlas.capHeightRatio
        }
    }
    /// Sets the current interactive pointer state (`hoveredID`, `pressedID`, `triggeredID`) for the frame.
    pub fun setInteraction(hoveredID: u32, pressedID: u32, triggeredID: u32) {
        if self.header == 0 { return }
        unsafe {
            var h64: *u64 = self.header
            h64[10] = hoveredID as u64
            h64[11] = pressedID as u64
            h64[12] = triggeredID as u64
        }
    }
    /// Returns the laid-out frame rectangle of node `index` (or zero rect if out of bounds).
    pub fun nodeFrame(_ index: u32) -> Rect {
        let count: u32 = self.nodeCount()
        if self.header == 0 || index >= count {
            return Rect(x: 0.0, y: 0.0, width: 0.0, height: 0.0)
        }
        let cap = self.capacity as u64
        let idx = index as u64
        unsafe {
            let cols: *f32 = self.columns
            Rect(
                x: cols[UIColumn.frameX * cap + idx], y: cols[UIColumn.frameY * cap + idx],
                width: cols[UIColumn.frameWidth * cap + idx], height: cols[UIColumn.frameHeight * cap + idx]
            )
        }
    }
}
/// Low-level checked SoA column accessors operating on an active `UIScene` header (`al.std.ui` internal).
pub struct UISceneStore: Sendable {
    /// Returns the active thread-local scene header (`0` outside a `renderScene` scope).
    pub static fun activeHeader() -> u64 spec { effects unsafe } { UnsafeRawBuffer.tlsGet() }
    /// Installs `header` as the active thread-local scene and returns the previous value.
    pub static fun swapActiveHeader(_ header: u64) -> u64 spec { effects unsafe } {
        let prev: u64 = UnsafeRawBuffer.tlsGet()
        UnsafeRawBuffer.tlsSet(header)
        prev
    }

    /// Reads a `u32` column cell (returns `0` if out of bounds).
    pub static fun loadU32(_ header: u64, _ index: u32, _ col: u64) -> u32 spec { effects unsafe } {
        if header == 0 { return 0 }
        let hdr: *u64 = header
        let cap: u64 = hdr[4]
        if (index as u64) >= cap || col >= 37 { return 0 }
        (hdr[0] as *u32)[col * cap + (index as u64)]
    }

    /// Writes a `u32` column cell (no-op if out of bounds).
    pub static fun storeU32(_ header: u64, _ index: u32, _ col: u64, _ value: u32) spec { effects unsafe } {
        if header == 0 { return }
        let hdr: *u64 = header
        let cap: u64 = hdr[4]
        if (index as u64) >= cap || col >= 37 { return }
        var cols: *u32 = hdr[0]
        cols[col * cap + (index as u64)] = value
    }

    /// Reads an `f32` column cell (returns `0.0` if out of bounds).
    pub static fun loadF32(_ header: u64, _ index: u32, _ col: u64) -> f32 spec { effects unsafe } {
        if header == 0 { return 0.0 }
        let hdr: *u64 = header
        let cap: u64 = hdr[4]
        if (index as u64) >= cap || col >= 37 { return 0.0 }
        (hdr[0] as *f32)[col * cap + (index as u64)]
    }

    /// Writes an `f32` column cell (no-op if out of bounds).
    pub static fun storeF32(_ header: u64, _ index: u32, _ col: u64, _ value: f32) spec { effects unsafe } {
        if header == 0 { return }
        let hdr: *u64 = header
        let cap: u64 = hdr[4]
        if (index as u64) >= cap || col >= 37 { return }
        var cols: *f32 = hdr[0]
        cols[col * cap + (index as u64)] = value
    }

    /// Appends a new node under the current stack top; returns `0xFFFF_FFFF` when full.
    pub static fun pushNode(_ header: u64, kind: u32) -> u32 spec { effects unsafe } {
        if header == 0 { return 0xFFFF_FFFF }
        var hdr: *u64 = header
        let cap = hdr[4] as u32
        let count = hdr[6] as u32
        if count >= cap { return 0xFFFF_FFFF }
        let depth = hdr[8] as u32
        let stk: *u32 = hdr[3]
        let parent: u32 = depth > 0 ? stk[(depth - 1) as u64] : 0xFFFF_FFFF
        hdr[6] = (count + 1) as u64
        UISceneStore.initNodeColumns(header, index: count, kind: kind, parent: parent)
        if parent != 0xFFFF_FFFF && parent < count {
            let last: u32 = UISceneStore.loadU32(header, parent, UIColumn.lastChild)
            if last == 0xFFFF_FFFF { UISceneStore.storeU32(header, parent, UIColumn.firstChild, count) }
            else { UISceneStore.storeU32(header, last, UIColumn.nextSibling, count) }
            UISceneStore.storeU32(header, parent, UIColumn.lastChild, count)
        }
        count
    }

    private static fun initNodeColumns(_ header: u64, index: u32, kind: u32, parent: u32) spec { effects unsafe } {
        let hdr: *u64 = header
        let cap: u64 = hdr[4]
        var cols: *u32 = hdr[0]
        let idx = index as u64
        for col in 0..37 { cols[(col as u64) * cap + idx] = 0 }
        UISceneStore.storeU32(header, index, UIColumn.kind, kind)
        UISceneStore.storeU32(header, index, UIColumn.parent, parent)
        UISceneStore.storeU32(header, index, UIColumn.firstChild, 0xFFFF_FFFF)
        UISceneStore.storeU32(header, index, UIColumn.lastChild, 0xFFFF_FFFF)
        UISceneStore.storeU32(header, index, UIColumn.nextSibling, 0xFFFF_FFFF)
        UISceneStore.storeU32(header, index, UIColumn.alignment, 3)
        UISceneStore.storeF32(header, index, UIColumn.fixedWidth, -1.0)
        UISceneStore.storeF32(header, index, UIColumn.fixedHeight, -1.0)
        UISceneStore.storeF32(header, index, UIColumn.fontScale, 2.0)
        UISceneStore.storeF32(header, index, UIColumn.opacity, 1.0)
        UISceneStore.storeF32(header, index, UIColumn.cornerExponent, 4.0)
        UISceneStore.storeU32(header, index, UIColumn.foregroundColor, 0xFFFF_FFFF)
        if kind == UINodeKind.spacer { UISceneStore.storeF32(header, index, UIColumn.flexWeight, 1.0) }
        if kind == UINodeKind.autoScroll { UISceneStore.storeU32(header, index, UIColumn.flags, 1 | UIColumn.autoScrollFlag) }
    }

    /// Copies ASCII bytes of `text` into the inline text arena for node `index` (clamped to capacity).
    pub static fun storeText(_ header: u64, _ index: u32, _ text: Str) spec { effects unsafe } {
        if header == 0 || index == 0xFFFF_FFFF { return }
        var hdr: *u64 = header
        let tCap = hdr[5] as u32
        let tUsed = hdr[7] as u32
        var dst: *u8 = hdr[2]
        let src = text as *u8
        var written: u32 = 0
        for pos in 0..1024 {
            let byte: u8 = src[pos]
            if byte == 0 { break }
            if tUsed + written < tCap { dst[(tUsed + written) as u64] = byte
                written += 1 }
        }
        hdr[7] = (tUsed + written) as u64
        UISceneStore.storeU32(header, index, UIColumn.textOffset, tUsed)
        UISceneStore.storeU32(header, index, UIColumn.textLength, written)
    }

    /// Copies `count` bytes from `bytes` into the inline text arena for node `index` (zero heap allocation).
    pub static fun storeBytes(_ header: u64, _ index: u32, _ bytes: Span<u8>, count: usize) spec { effects unsafe } {
        if header == 0 || index == 0xFFFF_FFFF { return }
        var hdr: *u64 = header
        let tCap = hdr[5] as u32
        let tUsed = hdr[7] as u32
        var dst: *u8 = hdr[2]
        let lim: usize = count <= bytes.count ? (count <= 1024 ? count : 1024) : bytes.count
        var written: u32 = 0
        for pos in 0..lim {
            if tUsed + written < tCap { dst[(tUsed + written) as u64] = bytes[pos]
                written += 1 }
        }
        hdr[7] = (tUsed + written) as u64
        UISceneStore.storeU32(header, index, UIColumn.textOffset, tUsed)
        UISceneStore.storeU32(header, index, UIColumn.textLength, written)
    }
}

suite "UIScene, UISceneStore & ScrollStateTable" {
    test "creates scene store, pushes nodes, tracks ScrollStateTable clamping, and releases cleanly" {
        let store = UIScene(capacity: 32, textCapacity: 128)
        let h: u64 = unsafe { store.headerAddress() }
        require(h != 0)
        let n0: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.autoScroll) }
        let n1: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.text) }
        unsafe { UISceneStore.storeText(h, n1, "hello") }
        let off1: f32 = unsafe { ScrollStateTable.update(h, key: 1, contentH: 800.0, viewportH: 300.0, deltaY: 120.0) }
        let st1: ScrollSlotState = store.scrollState(key: 1)
        let off2: f32 = unsafe { ScrollStateTable.update(h, key: 1, contentH: 800.0, viewportH: 900.0, deltaY: 0.0) }
        expect(n0 == 0 && n1 == 1 && store.nodeCount() == 2)
        expect(off1 == 120.0 && st1.maxScroll == 500.0 && st1.isScrollable && off2 == 0.0)
        store.release()
    }
}
