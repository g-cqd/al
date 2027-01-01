/// Declarative `View` handle and Coffee-ergonomic fluent modifier chain (`al.std.ui.dsl.view`).
///
/// `View` is an 8-byte generational handle (`index` + `generation`) into the active `UIScene` arena.
/// Modifiers clamp and sanitize hostile floats (`NaN`/`±Inf`/negatives) and remain safe no-ops on
/// stale or overflow handles.
///
/// ```al
/// let scene = UIScene(capacity: 8, textCapacity: 64)
/// let h: u64 = unsafe { scene.headerAddress() }
/// let prev: u64 = unsafe { UISceneStore.swapActiveHeader(h) }
/// let idx: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.card) }
/// let gen: u32 = unsafe { (h as *u64)[9] as u32 }
/// let v = View(index: idx, generation: gen).padding(12.0).opacity(0.75)
/// let _restore: u64 = unsafe { UISceneStore.swapActiveHeader(prev) }
/// v.index == idx && unsafe { UISceneStore.loadF32(h, idx, UIColumn.padH) } == 12.0
/// ```
proven mod al.std.ui.dsl.view

use al.std.graphics.render.material
use al.std.graphics.sdf.sdf
use al.std.math.float_math
use al.std.ui.core.arena
use al.std.ui.core.input

/// Main-axis distribution mode for `VStack`/`HStack`/`Row`/`Column` (Coffee-class `.justify(...)`).
pub enum JustifyMode: u32, Equatable, Sendable {
    case start = 0
    case center = 1
    case end = 2
    case spaceBetween = 3
}

/// Platform cursor shape selector for `.cursor(...)`.
pub enum CursorKind: u32, Equatable, Sendable {
    case arrow = 0
    case pointer = 1
    case iBeam = 2
    case resizeH = 3
    case resizeV = 4
    case grab = 5
    case grabbing = 6
    case notAllowed = 7
}

/// Extended bit-flag constants packed into `UIColumn.flags` (bits `11..24`, disjoint from core bits `0..10`).
pub struct ViewFlags: Sendable {
    /// Single-line ellipsis truncation flag (`bit 11 = 2048`).
    pub static let truncate: u32 = 2048
    /// Pointer hit-test passthrough flag (`bit 12 = 4096`).
    pub static let passthrough: u32 = 4096
    /// macOS window titlebar drag region flag (`bit 13 = 8192`).
    pub static let titlebarDrag: u32 = 8192
    /// Dual-color specular glass rim flag (`bit 14 = 16384`).
    pub static let glassRim: u32 = 16384
    /// Vector SF Symbol badge glyph flag (`bit 15 = 32768`, pairs with `SFSymbolDraw`).
    pub static let sfSymbol: u32 = 32768
    /// Bit shift for 2-bit `JustifyMode` (`bits 16..17`).
    pub static let justifyShift: u32 = 16
    /// Bit shift for 3-bit `CursorKind` (`bits 18..20`).
    pub static let cursorShift: u32 = 18
    /// Tooltip attached flag (`bit 21`).
    pub static let hasTooltip: u32 = 2_097_152
    /// Hover handler registered flag (`bit 22`).
    pub static let hasHover: u32 = 4_194_304
    /// Secondary/right-click handler registered flag (`bit 23`).
    pub static let hasRightClick: u32 = 8_388_608
    /// Keyboard chord handler registered flag (`bit 24`).
    pub static let hasKeyChord: u32 = 16_777_216
}

/// Bridges BloodKit-style `PointerCaptureState` into `UIScene` header slots (`h32[39]` hot, `h32[40]` held).
pub struct UISceneCapture: Sendable {
    /// Writes `hotNodeID` and `heldNodeID` into `scene`'s header slots (`0` allocs).
    pub static fun sync(_ scene: UIScene, _ capture: PointerCaptureState) {
        let h: u64 = unsafe { scene.headerAddress() }
        if h == 0 { return }
        unsafe {
            var hu: *u32 = h
            hu[39] = capture.hotNodeID
            hu[40] = capture.heldNodeID
        }
    }
    /// Reads the currently captured (`heldNodeID`) node ID from `scene` (`0` = none).
    pub static fun heldID(_ scene: UIScene) -> u32 {
        let h: u64 = unsafe { scene.headerAddress() }
        h == 0 ? 0 : unsafe { (h as *u32)[40] }
    }
    /// Reads the currently hovered (`hotNodeID`) node ID from `scene` (`0` = none).
    pub static fun hotID(_ scene: UIScene) -> u32 {
        let h: u64 = unsafe { scene.headerAddress() }
        h == 0 ? 0 : unsafe { (h as *u32)[39] }
    }
}

/// Internal extent, alignment, and live-store helpers for `View`.
struct ViewUtil {
    static fun sanitizeExtent(_ v: f32) -> f32 { FloatMath.clamp(FloatMath.sanitize(v, fallback: 0.0), lower: 0.0, upper: 1_000_000.0) }
    static fun alignmentCode(_ alignment: Alignment) -> u32 {
        switch alignment { case .leading { 0 } case .center { 1 } case .trailing { 2 } case .fill { 3 } }
    }
    static fun justifyCode(_ mode: JustifyMode) -> u32 {
        switch mode { case .start { 0 } case .center { 1 } case .end { 2 } case .spaceBetween { 3 } }
    }
    static fun cursorCode(_ kind: CursorKind) -> u32 {
        switch kind {
            case .arrow { 0 } case .pointer { 1 } case .iBeam { 2 } case .resizeH { 3 }
            case .resizeV { 4 } case .grab { 5 } case .grabbing { 6 } case .notAllowed { 7 }
        }
    }
    static fun isLive(_ index: u32, _ generation: u32, _ header: u64) -> bool spec { effects unsafe } {
        if header == 0 || index == 0xFFFF_FFFF { return false }
        let hdr: *u64 = header
        generation == (hdr[9] as u32) && index < (hdr[6] as u32)
    }
    static fun putF32(_ idx: u32, _ gen: u32, _ col: u64, _ val: f32) spec { effects unsafe } {
        let h: u64 = UISceneStore.activeHeader()
        if ViewUtil.isLive(idx, gen, h) { UISceneStore.storeF32(h, idx, col, val) }
    }
    static fun putU32(_ idx: u32, _ gen: u32, _ col: u64, _ val: u32) spec { effects unsafe } {
        let h: u64 = UISceneStore.activeHeader()
        if ViewUtil.isLive(idx, gen, h) { UISceneStore.storeU32(h, idx, col, val) }
    }
    static fun getU32(_ idx: u32, _ gen: u32, _ col: u64) -> u32 spec { effects unsafe } {
        let h: u64 = UISceneStore.activeHeader()
        ViewUtil.isLive(idx, gen, h) ? UISceneStore.loadU32(h, idx, col) : 0
    }
    static fun setFlag(_ idx: u32, _ gen: u32, bit: u32, enabled: bool) spec { effects unsafe } {
        let h: u64 = UISceneStore.activeHeader()
        if ViewUtil.isLive(idx, gen, h) {
            let flags: u32 = UISceneStore.loadU32(h, idx, UIColumn.flags)
            UISceneStore.storeU32(h, idx, UIColumn.flags, enabled ? (flags | bit) : (flags & (0xFFFF_FFFF ^ bit)))
        }
    }
    static fun setFlagBits(_ idx: u32, _ gen: u32, mask: u32, shift: u32, val: u32) spec { effects unsafe } {
        let h: u64 = UISceneStore.activeHeader()
        if ViewUtil.isLive(idx, gen, h) {
            let flags: u32 = UISceneStore.loadU32(h, idx, UIColumn.flags)
            let cleared: u32 = flags & (0xFFFF_FFFF ^ (mask << shift))
            UISceneStore.storeU32(h, idx, UIColumn.flags, cleared | ((val & mask) << shift))
        }
    }
    static fun matchHit(_ idx: u32, _ gen: u32, slot: u64, isU32: bool) -> bool spec { effects unsafe } {
        let h: u64 = UISceneStore.activeHeader()
        if !ViewUtil.isLive(idx, gen, h) { return false }
        let hid: u32 = UISceneStore.loadU32(h, idx, UIColumn.hitID)
        let target: u32 = isU32 ? (h as *u32)[slot] : ((h as *u64)[slot] as u32)
        hid != 0 && hid == target
    }
}

/// Value-type generational handle to a node inside the active `UIScene` (`8` bytes).
pub struct View: Sendable {
    /// Zero-based node slot index inside the owning `UIScene`.
    pub let index: u32
    /// Monotonic arena generation token used to reject stale handles.
    pub let generation: u32

    private fun setFlag(bit: u32, enabled: bool) -> View {
        unsafe { ViewUtil.setFlag(self.index, self.generation, bit: bit, enabled: enabled) }
        self
    }

    /// Conditional fluent modifier (`view.when(isSelected, opacity: 0.9)` or `view.when(cond) { v in ... }` via `whenBackground`/`whenOpacity`/`whenBorder`).
    pub fun when(_ condition: bool, opacity: f32 = -1.0, bg: u32 = 0, border: u32 = 0, borderWidth: f32 = 1.0, cornerRadius: f32 = 0.0) -> View {
        if !condition { return self }
        var out: View = self
        if bg != 0 { out = out.background(bg, cornerRadius: cornerRadius) }
        else if cornerRadius > 0.0 { out = out.cornerRadius(cornerRadius) }
        if border != 0 { out = out.border(border, width: borderWidth) }
        if FloatMath.isFinite(opacity) && opacity >= 0.0 { out = out.opacity(opacity) }
        out
    }

    /// Uniform padding on all four sides: `.padding(16.0)`.
    pub fun padding(_ all: f32) -> View {
        let p: f32 = ViewUtil.sanitizeExtent(all)
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.padH, p) }
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.padV, p) }
        self
    }

    /// Axis-specific padding: `.padding(.horizontal, 12.0)` or `.padding(.vertical, 8.0)`.
    pub fun padding(_ edges: EdgeSet, _ length: f32) -> View {
        let p: f32 = ViewUtil.sanitizeExtent(length)
        if edges != .vertical { unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.padH, p) } }
        if edges != .horizontal { unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.padV, p) } }
        self
    }

    /// Explicit horizontal and vertical padding: `.padding(horizontal: 12.0, vertical: 8.0)`.
    pub fun padding(horizontal: f32 = 0.0, vertical: f32 = 0.0) -> View {
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.padH, ViewUtil.sanitizeExtent(horizontal)) }
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.padV, ViewUtil.sanitizeExtent(vertical)) }
        self
    }

    /// Concise horizontal padding shortcut: `.paddingH(12.0)`.
    pub fun paddingH(_ h: f32) -> View {
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.padH, ViewUtil.sanitizeExtent(h)) }
        self
    }

    /// Concise vertical padding shortcut: `.paddingV(8.0)`.
    pub fun paddingV(_ v: f32) -> View {
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.padV, ViewUtil.sanitizeExtent(v)) }
        self
    }

    /// Fixed width and/or height in points (`< 0.0` leaves that axis content-sized).
    pub fun frame(width: f32 = -1.0, height: f32 = -1.0) -> View {
        if FloatMath.isFinite(width) && width >= 0.0 { unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.fixedWidth, ViewUtil.sanitizeExtent(width)) } }
        if FloatMath.isFinite(height) && height >= 0.0 { unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.fixedHeight, ViewUtil.sanitizeExtent(height)) } }
        self
    }

    /// Minimum width and/or height floor (`< 0.0` leaves that axis unconstrained).
    pub fun minFrame(width: f32 = -1.0, height: f32 = -1.0) -> View {
        let h: u64 = unsafe { UISceneStore.activeHeader() }
        if !unsafe { ViewUtil.isLive(self.index, self.generation, h) } { return self }
        if FloatMath.isFinite(width) && width >= 0.0 {
            let cur: f32 = unsafe { UISceneStore.loadF32(h, self.index, UIColumn.fixedWidth) }
            let w: f32 = ViewUtil.sanitizeExtent(width)
            if cur < w { unsafe { UISceneStore.storeF32(h, self.index, UIColumn.fixedWidth, w) } }
        }
        if FloatMath.isFinite(height) && height >= 0.0 {
            let cur: f32 = unsafe { UISceneStore.loadF32(h, self.index, UIColumn.fixedHeight) }
            let ht: f32 = ViewUtil.sanitizeExtent(height)
            if cur < ht { unsafe { UISceneStore.storeF32(h, self.index, UIColumn.fixedHeight, ht) } }
        }
        self
    }

    /// Maximum width and/or height ceiling (`< 0.0` leaves that axis unconstrained).
    pub fun maxFrame(width: f32 = -1.0, height: f32 = -1.0) -> View {
        let h: u64 = unsafe { UISceneStore.activeHeader() }
        if !unsafe { ViewUtil.isLive(self.index, self.generation, h) } { return self }
        if FloatMath.isFinite(width) && width >= 0.0 {
            let cur: f32 = unsafe { UISceneStore.loadF32(h, self.index, UIColumn.fixedWidth) }
            let w: f32 = ViewUtil.sanitizeExtent(width)
            if cur < 0.0 || cur > w { unsafe { UISceneStore.storeF32(h, self.index, UIColumn.fixedWidth, w) } }
        }
        if FloatMath.isFinite(height) && height >= 0.0 {
            let cur: f32 = unsafe { UISceneStore.loadF32(h, self.index, UIColumn.fixedHeight) }
            let ht: f32 = ViewUtil.sanitizeExtent(height)
            if cur < 0.0 || cur > ht { unsafe { UISceneStore.storeF32(h, self.index, UIColumn.fixedHeight, ht) } }
        }
        self
    }

    /// Expands this view to fill available width (`flex(1.0)` + `alignment(.fill)`).
    pub fun fillWidth() -> View { self.flex(1.0).alignment(.fill) }
    /// Expands this view to fill available width and height (`flex(1.0)` + `alignment(.fill)`).
    pub fun fillSize() -> View { self.flex(1.0).alignment(.fill) }

    /// Main-axis flexible weight inside `VStack`/`HStack` (e.g., `.flex(1.0)` or `.flex(2.0)`).
    pub fun flex(_ weight: f32) -> View {
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.flexWeight, FloatMath.clamp(FloatMath.sanitize(weight, fallback: 0.0), lower: 0.0, upper: 1024.0)) }
        self
    }

    /// Cross-axis / text alignment (`.leading`, `.center`, `.trailing`, `.fill`).
    pub fun alignment(_ align: Alignment) -> View {
        unsafe { ViewUtil.putU32(self.index, self.generation, UIColumn.alignment, ViewUtil.alignmentCode(align)) }
        self
    }

    /// Main-axis distribution mode (`.start`, `.center`, `.end`, `.spaceBetween`).
    pub fun justify(_ mode: JustifyMode) -> View {
        unsafe { ViewUtil.setFlagBits(self.index, self.generation, mask: 3, shift: ViewFlags.justifyShift, val: ViewUtil.justifyCode(mode)) }
        self
    }

    /// Solid RGBA8 background fill with optional continuous squircle `cornerRadius`.
    pub fun background(_ rgba: u32, cornerRadius: f32 = 0.0) -> View {
        unsafe { ViewUtil.putU32(self.index, self.generation, UIColumn.backgroundColor, rgba) }
        if cornerRadius > 0.0 { unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.cornerRadius, ViewUtil.sanitizeExtent(cornerRadius)) } }
        self.setFlag(bit: 4, enabled: false)
    }

    /// Vertical linear RGBA8 gradient background with optional `cornerRadius`.
    pub fun gradientBackground(top: u32, bottom: u32, cornerRadius: f32 = 0.0) -> View {
        unsafe { ViewUtil.putU32(self.index, self.generation, UIColumn.backgroundColor, top) }
        unsafe { ViewUtil.putU32(self.index, self.generation, UIColumn.backgroundBottom, bottom) }
        if cornerRadius > 0.0 { unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.cornerRadius, ViewUtil.sanitizeExtent(cornerRadius)) } }
        self.setFlag(bit: 4, enabled: true)
    }

    /// Foreground RGBA8 text tint color.
    pub fun foregroundColor(_ rgba: u32) -> View {
        unsafe { ViewUtil.putU32(self.index, self.generation, UIColumn.foregroundColor, rgba) }
        self
    }

    /// Text scale multiplier (`0.5..32.0`) for bitmap glyphs.
    pub fun fontScale(_ scale: f32) -> View {
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.fontScale, FloatMath.clamp(FloatMath.sanitize(scale, fallback: 2.0), lower: 0.5, upper: 32.0)) }
        self.setFlag(bit: 8, enabled: false)
    }

    /// Exact typographic point size (`6.0..180.0` pt) for TrueType vector font rendering.
    pub fun font(size: f32) -> View {
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.fontScale, FloatMath.clamp(FloatMath.sanitize(size, fallback: 16.0), lower: 6.0, upper: 180.0)) }
        self.setFlag(bit: 8, enabled: true)
    }

    /// Letter-spacing / tracking in points (`-4.0..20.0`, like SwiftUI `.tracking(_:)`).
    pub fun tracking(_ points: f32) -> View {
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.tracking, FloatMath.clamp(FloatMath.sanitize(points, fallback: 0.0), lower: -4.0, upper: 20.0)) }
        self
    }

    /// Extra line spacing in points (`0.0..64.0`, like SwiftUI `.lineSpacing(_:)`).
    pub fun lineSpacing(_ points: f32) -> View {
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.lineSpacing, FloatMath.clamp(FloatMath.sanitize(points, fallback: 0.0), lower: 0.0, upper: 64.0)) }
        self
    }

    /// Continuous corner radius in points.
    pub fun cornerRadius(_ radius: f32) -> View {
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.cornerRadius, ViewUtil.sanitizeExtent(radius)) }
        self
    }

    /// Selects corner SDF curve (`CornerCurve.appleContinuous()`, `.circular()`, `.superellipse(n)`, `.chamfer()`).
    pub fun cornerCurve(_ curve: CornerCurve) -> View {
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.cornerExponent, FloatMath.clamp(FloatMath.sanitize(curve.exponent, fallback: 4.0), lower: 1.0, upper: 32.0)) }
        let _a: View = self.setFlag(bit: 256, enabled: curve.mode == 1)
        self.setFlag(bit: 512, enabled: curve.mode == 2)
    }

    /// Uses Apple's exact `CALayerCornerCurveContinuous` curve (default for rounded backgrounds & borders).
    pub fun continuousCorners() -> View { self.cornerCurve(CornerCurve.appleContinuous()) }
    /// Uses Apple `RoundedCornerStyle.circular` quarter-circle L2 SDF.
    pub fun circularCorners() -> View { self.cornerCurve(CornerCurve.circular()) }
    /// Uses classic Lp superellipse SDF with custom `exponent` (`1.0`=chamfer, `2.0`=circle, `4.0`=squircle).
    pub fun superellipseCorners(_ exponent: f32 = 4.0) -> View { self.cornerCurve(CornerCurve.superellipse(exponent)) }

    /// Marks this view's corner radius as concentric (`R_inner = max(minRadius, R_outer - inset)`).
    pub fun concentric(minRadius: f32 = 0.0) -> View {
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.cornerRadius, ViewUtil.sanitizeExtent(minRadius)) }
        self.setFlag(bit: 32, enabled: true)
    }

    /// Crisp analytical SDF border stroke (`rgba`, `width` in points).
    pub fun border(_ rgba: u32, width: f32 = 1.0) -> View {
        unsafe { ViewUtil.putU32(self.index, self.generation, UIColumn.borderColor, rgba) }
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.borderWidth, ViewUtil.sanitizeExtent(width)) }
        self
    }

    /// Dual-tone specular glass rim (`top` highlight stroke + `bottom` rim tint + `ViewFlags.glassRim`).
    pub fun glassRim(top: u32, bottom: u32, width: f32 = 1.0) -> View {
        let _b: View = self.border(top, width: width)
        if (unsafe { ViewUtil.getU32(self.index, self.generation, UIColumn.flags) } & 4) == 0 {
            unsafe { ViewUtil.putU32(self.index, self.generation, UIColumn.backgroundBottom, bottom) }
        }
        self.setFlag(bit: ViewFlags.glassRim, enabled: true)
    }

    /// Soft analytical SDF drop shadow (`radius` blur in points).
    pub fun shadow(radius: f32 = 12.0) -> View {
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.shadowBlur, ViewUtil.sanitizeExtent(radius)) }
        self
    }

    /// Clips descendants and hit-testing strictly to this view's laid-out bounds.
    pub fun clipped(_ enabled: bool = true) -> View { self.setFlag(bit: 1, enabled: enabled) }
    /// Disables pointer hit-testing for this view.
    pub fun disabled(_ isDisabled: bool = true) -> View { self.setFlag(bit: 2, enabled: isDisabled) }
    /// Hides this view from layout, painting, and hit-testing.
    pub fun hidden(_ isHidden: bool = true) -> View { self.setFlag(bit: 16, enabled: isHidden) }
    /// Enables greedy word-wrapping and `\n` line breaks for `Text` labels (`CoreText` parity).
    pub fun multiline(_ enabled: bool = true) -> View { self.setFlag(bit: 128, enabled: enabled) }
    /// Draws an analytical crisp underline rule below `Text` baselines (GPUI `Underline` parity).
    pub fun underline(_ enabled: bool = true) -> View { self.setFlag(bit: 64, enabled: enabled) }
    /// Enables single-line ellipsis truncation (clears `multiline`, clips bounds, sets `ViewFlags.truncate`).
    pub fun truncate(_ enabled: bool = true) -> View {
        let _a: View = enabled ? self.multiline(false).clipped(true) : self
        self.setFlag(bit: ViewFlags.truncate, enabled: enabled)
    }
    /// Marks this view as an Apple SF Symbol vector glyph node (`ViewFlags.sfSymbol`).
    pub fun sfSymbolTag(_ enabled: bool = true) -> View { self.setFlag(bit: ViewFlags.sfSymbol, enabled: enabled) }
    /// Marks this view as transparent to pointer hit-testing (`ViewFlags.passthrough` + `disabled`).
    pub fun passthrough(_ enabled: bool = true) -> View { self.disabled(enabled).setFlag(bit: ViewFlags.passthrough, enabled: enabled) }
    /// Marks this view as a macOS window titlebar drag region (`ViewFlags.titlebarDrag`).
    pub fun titlebarDrag(_ enabled: bool = true) -> View { self.setFlag(bit: ViewFlags.titlebarDrag, enabled: enabled) }
    /// Sets the pointer cursor shape shown while hovering this view.
    pub fun cursor(_ kind: CursorKind) -> View {
        unsafe { ViewUtil.setFlagBits(self.index, self.generation, mask: 7, shift: ViewFlags.cursorShift, val: ViewUtil.cursorCode(kind)) }
        self
    }
    /// Attaches a hover tooltip string to this view (non-empty strings set `ViewFlags.hasTooltip`).
    pub fun tooltip(_ text: Str) -> View {
        let nonEmpty: bool = unsafe { *(text as *u8) } != 0
        self.setFlag(bit: ViewFlags.hasTooltip, enabled: nonEmpty)
    }
    /// Registers a hover target `id` (`ViewFlags.hasHover`).
    pub fun onHover(_ id: u32) -> View {
        if id != 0 && unsafe { ViewUtil.getU32(self.index, self.generation, UIColumn.hitID) } == 0 {
            unsafe { ViewUtil.putU32(self.index, self.generation, UIColumn.hitID, id) }
        }
        self.setFlag(bit: ViewFlags.hasHover, enabled: id != 0)
    }
    /// Registers a secondary/right-click context-menu target `id` (`ViewFlags.hasRightClick`).
    pub fun onRightClick(_ id: u32) -> View {
        if id != 0 && unsafe { ViewUtil.getU32(self.index, self.generation, UIColumn.hitID) } == 0 {
            unsafe { ViewUtil.putU32(self.index, self.generation, UIColumn.hitID, id) }
        }
        self.setFlag(bit: ViewFlags.hasRightClick, enabled: id != 0)
    }
    /// Registers a keyboard shortcut `chord` code (`ViewFlags.hasKeyChord`).
    pub fun onKey(_ chord: u32) -> View {
        if chord != 0 && unsafe { ViewUtil.getU32(self.index, self.generation, UIColumn.hitID) } == 0 {
            unsafe { ViewUtil.putU32(self.index, self.generation, UIColumn.hitID, chord) }
        }
        self.setFlag(bit: ViewFlags.hasKeyChord, enabled: chord != 0)
    }

    /// Hierarchical opacity multiplier in `[0.0, 1.0]` (multiplies with ancestor opacity, like SwiftUI).
    pub fun opacity(_ alpha: f32) -> View {
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.opacity, FloatMath.clamp(FloatMath.sanitize(alpha, fallback: 1.0), lower: 0.0, upper: 1.0)) }
        self
    }

    /// Raw packed `UIColumn.flags` bitmask for this live node (`0` if stale).
    pub var flags: u32 { unsafe { ViewUtil.getU32(self.index, self.generation, UIColumn.flags) } }
    /// Decoded `JustifyMode` for this live node.
    pub var justifyMode: JustifyMode {
        switch (self.flags >> ViewFlags.justifyShift) & 3 {
            case 1 { .center } case 2 { .end } case 3 { .spaceBetween } default { .start }
        }
    }
    /// Decoded `CursorKind` for this live node.
    pub var cursorKind: CursorKind {
        switch (self.flags >> ViewFlags.cursorShift) & 7 {
            case 1 { .pointer } case 2 { .iBeam } case 3 { .resizeH } case 4 { .resizeV }
            case 5 { .grab } case 6 { .grabbing } case 7 { .notAllowed } default { .arrow }
        }
    }
    /// Returns `true` when this interactive view currently holds keyboard focus.
    pub var isFocused: bool { unsafe { ViewUtil.matchHit(self.index, self.generation, slot: 35, isU32: true) } }
    /// Returns `true` when this button/interactive view is currently hovered by the pointer.
    pub var isHovered: bool { unsafe { ViewUtil.matchHit(self.index, self.generation, slot: 10, isU32: false) } }
    /// Returns `true` when this button/interactive view is currently pressed by the pointer.
    pub var isPressed: bool { unsafe { ViewUtil.matchHit(self.index, self.generation, slot: 11, isU32: false) } }
    /// Returns `true` when this control holds active BloodKit pointer drag capture (`heldNodeID`).
    pub var isHeld: bool { unsafe { ViewUtil.matchHit(self.index, self.generation, slot: 40, isU32: true) } }

    /// Applies hover and press background tints automatically for interactive controls.
    pub fun interactiveBackground(base: u32, hover: u32, press: u32, cornerRadius: f32 = 0.0) -> View {
        let col: u32 = (self.isPressed || self.isHeld) ? press : (self.isHovered ? hover : base)
        self.background(col, cornerRadius: cornerRadius)
    }

    /// Applies a Sunset / AemiFX component material style with crisp specular rim border and Apple continuous corners.
    pub fun material(_ style: SurfaceMaterial, cornerRadius: f32 = 14.0) -> View {
        self.background(style.tintRGBA, cornerRadius: cornerRadius)
            .continuousCorners()
            .border(style.borderRGBA, width: style.rimLightStrength > 0.25 ? 1.25 : 1.0)
    }
}

suite "View Fluent Modifiers & Generational Safety" {
    test "applies padding, background, cornerRadius, opacity, font, justify, cursor, glassRim & truncate cleanly" {
        let scene = UIScene(capacity: 8, textCapacity: 64)
        defer { scene.release() }
        let h: u64 = unsafe { scene.headerAddress() }
        require(h != 0)
        let prev: u64 = unsafe { UISceneStore.swapActiveHeader(h) }
        let idx: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.card) }
        let gen: u32 = unsafe { (h as *u64)[9] as u32 }
        let v = View(index: idx, generation: gen)
            .paddingH(14.0).paddingV(6.0)
            .background(0x1122_33FF, cornerRadius: 8.0)
            .glassRim(top: 0xFFFF_FF44, bottom: 0x0000_0044)
            .opacity(0.75).font(size: 18.0)
            .justify(.spaceBetween).cursor(.pointer)
            .truncate().tooltip("Save").titlebarDrag()
        let fl: u32 = v.flags
        let jm: JustifyMode = v.justifyMode
        let ck: CursorKind = v.cursorKind
        let _restore: u64 = unsafe { UISceneStore.swapActiveHeader(prev) }
        expect(v.index == idx && unsafe { UISceneStore.loadF32(h, idx, UIColumn.padH) } == 14.0 && unsafe { UISceneStore.loadF32(h, idx, UIColumn.padV) } == 6.0)
        expect(jm == .spaceBetween && ck == .pointer)
        expect((fl & ViewFlags.truncate) != 0 && (fl & ViewFlags.glassRim) != 0 && (fl & ViewFlags.hasTooltip) != 0 && (fl & ViewFlags.titlebarDrag) != 0)
    }
}
