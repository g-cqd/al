/// Value-type generational `View` handle and fluent SwiftUI-ergonomic modifiers (`al.std.ui.view`).
///
/// Each `View` is an 8-byte `(index, generation)` handle fitting in a single ARM64 register.
/// Stale handles from previous frames are rejected automatically; all float arguments are sanitized.
mod al.std.ui.view

use al.std.ui.arena
use al.std.ui.float_math

/// Value-type generational handle to a node inside the active `UIScene` (`8` bytes).
pub struct View {
    pub let index: u32
    pub let generation: u32

    private fun isLive(self, _ header: u64) -> bool
    spec { effects unsafe } {
        if header == 0 || self.index == 0xFFFF_FFFF { return false }
        let gen: u32 = UnsafeRawBuffer.load<u64>(header, at: 9) as u32
        let count: u32 = UnsafeRawBuffer.load<u64>(header, at: 6) as u32
        self.generation == gen && self.index < count
    }

    private fun sanitizeExtent(_ v: f32) -> f32 {
        FloatMath.clamp(FloatMath.sanitize(v, fallback: 0.0), lower: 0.0, upper: 1_000_000.0)
    }

    private fun alignmentCode(_ alignment: Alignment) -> u32 {
        switch alignment {
            case .leading { 0 }
            case .center { 1 }
            case .trailing { 2 }
            case .fill { 3 }
        }
    }

    private fun setFlag(self, bit: u32, enabled: bool) -> View {
        let header: u64 = UISceneStore.activeHeader()
        if self.isLive(header) {
            let flags: u32 = UISceneStore.loadU32(header, self.index, UIColumn.flags())
            let next: u32 = enabled ? (flags | bit) : (flags & (0xFFFF_FFFF ^ bit))
            UISceneStore.storeU32(header, self.index, UIColumn.flags(), next)
        }
        self
    }

    /// Uniform padding on all four sides: `.padding(16.0)`.
    pub fun padding(self, _ all: f32) -> View {
        let header: u64 = UISceneStore.activeHeader()
        if self.isLive(header) {
            let p: f32 = View.sanitizeExtent(all)
            UISceneStore.storeF32(header, self.index, UIColumn.padH(), p)
            UISceneStore.storeF32(header, self.index, UIColumn.padV(), p)
        }
        self
    }

    /// Axis-specific padding: `.padding(.horizontal, 12.0)` or `.padding(.vertical, 8.0)`.
    pub fun padding(self, _ edges: EdgeSet, _ length: f32) -> View {
        let header: u64 = UISceneStore.activeHeader()
        if self.isLive(header) {
            let p: f32 = View.sanitizeExtent(length)
            let setH: bool = switch edges {
                case .vertical { false }
                default { true }
            }
            let setV: bool = switch edges {
                case .horizontal { false }
                default { true }
            }
            if setH { UISceneStore.storeF32(header, self.index, UIColumn.padH(), p) }
            if setV { UISceneStore.storeF32(header, self.index, UIColumn.padV(), p) }
        }
        self
    }

    /// Explicit horizontal and vertical padding: `.padding(horizontal: 12.0, vertical: 8.0)`.
    pub fun padding(self, horizontal: f32 = 0.0, vertical: f32 = 0.0) -> View {
        let header: u64 = UISceneStore.activeHeader()
        if self.isLive(header) {
            UISceneStore.storeF32(header, self.index, UIColumn.padH(), View.sanitizeExtent(horizontal))
            UISceneStore.storeF32(header, self.index, UIColumn.padV(), View.sanitizeExtent(vertical))
        }
        self
    }

    /// Fixed width and/or height in points (`< 0.0` leaves that axis content-sized).
    pub fun frame(self, width: f32 = -1.0, height: f32 = -1.0) -> View {
        let header: u64 = UISceneStore.activeHeader()
        if self.isLive(header) {
            if FloatMath.isFinite(width) && width >= 0.0 {
                UISceneStore.storeF32(header, self.index, UIColumn.fixedWidth(), View.sanitizeExtent(width))
            }
            if FloatMath.isFinite(height) && height >= 0.0 {
                UISceneStore.storeF32(header, self.index, UIColumn.fixedHeight(), View.sanitizeExtent(height))
            }
        }
        self
    }

    /// Main-axis flexible weight inside `VStack`/`HStack` (e.g., `.flex(1.0)` or `.flex(2.0)`).
    pub fun flex(self, _ weight: f32) -> View {
        let header: u64 = UISceneStore.activeHeader()
        if self.isLive(header) {
            let w: f32 = FloatMath.clamp(FloatMath.sanitize(weight, fallback: 0.0), lower: 0.0, upper: 1024.0)
            UISceneStore.storeF32(header, self.index, UIColumn.flexWeight(), w)
        }
        self
    }

    /// Cross-axis / content alignment (`.leading`, `.center`, `.trailing`, `.fill`).
    pub fun alignment(self, _ alignment: Alignment) -> View {
        let header: u64 = UISceneStore.activeHeader()
        if self.isLive(header) {
            UISceneStore.storeU32(header, self.index, UIColumn.alignment(), View.alignmentCode(alignment))
        }
        self
    }

    /// Solid RGBA8 background fill with optional continuous squircle `cornerRadius`.
    pub fun background(self, _ rgba: u32, cornerRadius: f32 = 0.0) -> View {
        let header: u64 = UISceneStore.activeHeader()
        if self.isLive(header) {
            UISceneStore.storeU32(header, self.index, UIColumn.backgroundColor(), rgba)
            let flags: u32 = UISceneStore.loadU32(header, self.index, UIColumn.flags()) & 0xFFFF_FFFB
            UISceneStore.storeU32(header, self.index, UIColumn.flags(), flags)
            if cornerRadius > 0.0 {
                UISceneStore.storeF32(header, self.index, UIColumn.cornerRadius(), View.sanitizeExtent(cornerRadius))
            }
        }
        self
    }

    /// Vertical linear-gradient background fill with optional continuous squircle `cornerRadius`.
    pub fun gradientBackground(self, top: u32, bottom: u32, cornerRadius: f32 = 0.0) -> View {
        let header: u64 = UISceneStore.activeHeader()
        if self.isLive(header) {
            UISceneStore.storeU32(header, self.index, UIColumn.backgroundColor(), top)
            UISceneStore.storeU32(header, self.index, UIColumn.backgroundBottom(), bottom)
            let flags: u32 = UISceneStore.loadU32(header, self.index, UIColumn.flags()) | 4
            UISceneStore.storeU32(header, self.index, UIColumn.flags(), flags)
            if cornerRadius > 0.0 {
                UISceneStore.storeF32(header, self.index, UIColumn.cornerRadius(), View.sanitizeExtent(cornerRadius))
            }
        }
        self
    }

    /// Sets an explicit TrueType font point size (e.g., `.font(size: 24.0)`).
    pub fun font(self, size: f32) -> View {
        let header: u64 = UISceneStore.activeHeader()
        if self.isLive(header) {
            let pt: f32 = FloatMath.clamp(FloatMath.sanitize(size, fallback: 16.0), lower: 6.0, upper: 256.0)
            UISceneStore.storeF32(header, self.index, UIColumn.fontScale(), pt)
            let flags: u32 = UISceneStore.loadU32(header, self.index, UIColumn.flags()) | 8
            UISceneStore.storeU32(header, self.index, UIColumn.flags(), flags)
        }
        self
    }

    /// Sets horizontal letter-spacing / tracking in points (positive widens, negative tightens).
    pub fun tracking(self, _ points: f32) -> View {
        let header: u64 = UISceneStore.activeHeader()
        if self.isLive(header) {
            let tr: f32 = FloatMath.clamp(FloatMath.sanitize(points, fallback: 0.0), lower: -24.0, upper: 64.0)
            UISceneStore.storeF32(header, self.index, UIColumn.tracking(), tr)
        }
        self
    }

    /// Sets additional vertical line spacing (leading) in points for text labels.
    pub fun lineSpacing(self, _ points: f32) -> View {
        let header: u64 = UISceneStore.activeHeader()
        if self.isLive(header) {
            let ls: f32 = FloatMath.clamp(FloatMath.sanitize(points, fallback: 0.0), lower: -16.0, upper: 128.0)
            UISceneStore.storeF32(header, self.index, UIColumn.lineSpacing(), ls)
        }
        self
    }

    /// Foreground / text RGBA8 color.
    pub fun foregroundColor(self, _ rgba: u32) -> View {
        let header: u64 = UISceneStore.activeHeader()
        if self.isLive(header) { UISceneStore.storeU32(header, self.index, UIColumn.foregroundColor(), rgba) }
        self
    }

    /// Continuous squircle corner radius in points.
    pub fun cornerRadius(self, _ radius: f32) -> View {
        let header: u64 = UISceneStore.activeHeader()
        if self.isLive(header) {
            UISceneStore.storeF32(header, self.index, UIColumn.cornerRadius(), View.sanitizeExtent(radius))
        }
        self
    }

    /// Crisp analytical SDF border stroke (`rgba`, `width` in points).
    pub fun border(self, _ rgba: u32, width: f32 = 1.0) -> View {
        let header: u64 = UISceneStore.activeHeader()
        if self.isLive(header) {
            UISceneStore.storeU32(header, self.index, UIColumn.borderColor(), rgba)
            UISceneStore.storeF32(header, self.index, UIColumn.borderWidth(), View.sanitizeExtent(width))
        }
        self
    }

    /// Soft analytical SDF drop shadow (`radius` blur in points).
    pub fun shadow(self, radius: f32 = 12.0) -> View {
        let header: u64 = UISceneStore.activeHeader()
        if self.isLive(header) {
            UISceneStore.storeF32(header, self.index, UIColumn.shadowBlur(), View.sanitizeExtent(radius))
        }
        self
    }

    /// Clips descendants and hit-testing strictly to this view's laid-out bounds.
    pub fun clipped(self, _ enabled: bool = true) -> View { self.setFlag(bit: 1, enabled: enabled) }

    /// Disables pointer hit-testing for this view.
    pub fun disabled(self, _ isDisabled: bool = true) -> View { self.setFlag(bit: 2, enabled: isDisabled) }

    /// Hides this view from layout, painting, and hit-testing.
    pub fun hidden(self, _ isHidden: bool = true) -> View { self.setFlag(bit: 16, enabled: isHidden) }

    /// Returns `true` when this button/interactive view is currently hovered by the pointer.
    pub fun isHovered(self) -> bool {
        let header: u64 = UISceneStore.activeHeader()
        if !self.isLive(header) { return false }
        let hid: u32 = UISceneStore.loadU32(header, self.index, UIColumn.hitID())
        hid != 0 && hid == (UnsafeRawBuffer.load<u64>(header, at: 10) as u32)
    }

    /// Returns `true` when this button/interactive view is currently pressed by the pointer.
    pub fun isPressed(self) -> bool {
        let header: u64 = UISceneStore.activeHeader()
        if !self.isLive(header) { return false }
        let hid: u32 = UISceneStore.loadU32(header, self.index, UIColumn.hitID())
        hid != 0 && hid == (UnsafeRawBuffer.load<u64>(header, at: 11) as u32)
    }

    /// Applies hover and press background tints automatically for interactive controls.
    pub fun interactiveBackground(self, base: u32, hover: u32, press: u32, cornerRadius: f32 = 0.0) -> View {
        let col: u32 = self.isPressed() ? press : (self.isHovered() ? hover : base)
        self.background(col, cornerRadius: cornerRadius)
    }
}
