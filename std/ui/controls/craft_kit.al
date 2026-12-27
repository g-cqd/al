/// Dieter Rams × Apple × Teenage Engineering Tactile Craft Component Kit (`al.std.ui.controls.craft_kit` — `BSOTA-52C`).
///
/// Zero-per-frame-allocation Metal `DisplayList` + `ConcentricField` + 6-mode `UITheme` primitives:
/// `glassCard`, `sidebarRow`, `actionButton` (4 semantic roles incl. TE `armedWarning`), `togglePill`
/// (spring-animated sliding knob + `I`/`O` glyphs under `differentiateWithoutColor`), `segmentedTabs`,
/// `statusDot`, and precision hairline `progressBar` with tabular readout.
///
/// ```al
/// let dl = DisplayList(capacity: 32)
/// defer { dl.release() }
/// let cf = ConcentricField(capacity: 16)
/// defer { cf.release() }
/// dl.reset(width: 400.0, height: 300.0)
/// let slot: u32 = CraftKit.glassCard(dl, cf, Rect(x: 16.0, y: 16.0, width: 220.0, height: 120.0), theme: UITheme.glassDark())
/// dl.count >= 2 && slot < 16
/// ```
proven mod al.std.ui.controls.craft_kit

use al.std.graphics.render.glyph
use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.core.concentric
use al.std.ui.core.theme

/// Semantic button role for `CraftKit.actionButton`.
pub enum CraftButtonRole: Equatable, Sendable {
    /// Primary filled action (`theme.accent` + `theme.accentText`).
    case primary
    /// Tactile neutral control (`theme.secondary` + `theme.primaryText` + specular rim).
    case secondary
    /// Teenage Engineering high-signal tactile amber warning (`theme.warning` + AAA `theme.statusText`).
    case armedWarning
    /// Destructive action (`theme.destructive` + `theme.destructiveText`).
    case destructive
}

/// Interactive visual state for CraftKit controls.
pub struct CraftControlState: Sendable {
    pub let hovered: bool
    pub let pressed: bool
    pub let focused: bool
    pub let disabled: bool

    /// Default idle interactive state.
    pub static fun idle() -> CraftControlState
    spec { effects no_alloc, no_recursion } {
        CraftControlState(hovered: false, pressed: false, focused: false, disabled: false)
    }
}

/// Resolved `(fill, foreground)` colors for a CraftKit button.
struct CraftButtonColors: Sendable {
    let fill: u32
    let ink: u32
}

/// Dieter Rams × Apple × Teenage Engineering tactile UI components over `DisplayList` + `ConcentricField`.
pub struct CraftKit: Sendable {
    private static fun withAlpha(_ rgba: u32, alpha: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        (rgba & 0xFFFF_FF00) | (alpha & 0xFF)
    }

    private static fun resolveButtonColors(
        _ role: CraftButtonRole, _ state: CraftControlState, _ theme: UITheme
    ) -> CraftButtonColors
    spec { effects no_alloc, no_recursion } {
        var fill: u32 = theme.accent
        var ink: u32 = theme.accentText
        switch role {
            case .primary {
                fill = state.pressed ? theme.accentPress : (state.hovered ? theme.accentHover : theme.accent)
                ink = theme.accentText
            }
            case .secondary {
                fill = state.pressed ? theme.secondaryPress : (state.hovered ? theme.secondaryHover : theme.secondary)
                ink = theme.primaryText
            }
            case .armedWarning {
                fill = theme.warning
                ink = theme.statusText
            }
            case .destructive {
                fill = state.pressed ? theme.destructivePress : (state.hovered ? theme.destructiveHover : theme.destructive)
                ink = theme.destructiveText
            }
        }
        if state.disabled {
            fill = CraftKit.withAlpha(fill, alpha: 0x55)
            ink = CraftKit.withAlpha(ink, alpha: 0x88)
        }
        CraftButtonColors(fill: fill, ink: ink)
    }

    private static fun drawFocusHalo(_ dl: DisplayList, _ rect: Rect, radius: f32, _ theme: UITheme) {
        let halo = Rect(x: rect.x - 3.0, y: rect.y - 3.0, width: rect.width + 6.0, height: rect.height + 6.0)
        let ringW: f32 = theme.isHighContrast ? 3.0 : 2.5
        let ringCol: u32 = theme.isHighContrast ? theme.primaryText : CraftKit.withAlpha(theme.accent, alpha: 0xCC)
        let _ok: bool = dl.border(halo, color: ringCol, radius: radius + 3.0, width: ringW)
    }

    private static fun drawMicroLabel(_ dl: DisplayList, _ text: Str, at x: f32, y: f32, scale: f32, color: u32) {
        if (text as *u8)[0] == 0 { return }
        let _w: f32 = GlyphAtlas.drawText(dl, text, x: x, y: y, scale: scale, color: color)
    }

    private static fun textWidth(_ text: Str, scale: f32) -> f32 {
        let p: *u8 = text
        var n: usize = 0
        while unsafe { p[n] } != 0 limit 256 { n +%= 1 }
        (n as f32) * 6.0 * scale
    }

    /// 1. Translucent / material card with concentric radius, optional ambient shadow, and `1px` Retina specular rim.
    /// Publishes itself into `field` and returns its concentric slot index for nested children.
    pub static fun glassCard(
        _ dl: DisplayList,
        _ field: ConcentricField,
        _ rect: Rect,
        theme: UITheme,
        elevated: bool = false,
        layer: u32 = 1,
        parentSlot: u32 = 0xFFFF_FFFF,
        defaultRadius: f32 = 14.0,
        backingScale: f32 = 2.0
    ) -> u32 {
        let r: f32 = parentSlot != 0xFFFF_FFFF
            ? field.resolveUniform(inner: rect, layer: layer, parentSlot: parentSlot, minRadius: 8.0)
            : ConcentricMath.clampForRect(defaultRadius, rect)
        if !theme.isHighContrast {
            let shadowRect = Rect(x: rect.x, y: rect.y + 4.0, width: rect.width, height: rect.height)
            let shadowAlpha: u32 = theme.isDark ? 0x3A : 0x1A
            let _s: bool = dl.shadow(shadowRect, color: shadowAlpha, radius: r, blur: 12.0)
        }
        let fill: u32 = elevated ? theme.elevated : theme.surface
        let _f: bool = dl.squircle(rect, color: fill, radius: r)
        if theme.isHighContrast {
            let _b: bool = dl.border(rect, color: theme.cardBorder, radius: r, width: 1.5)
        } else {
            let _rim: bool = dl.glassRim(rect, topColor: theme.rimLightTop, bottomColor: theme.rimLightBottom, radius: r, backingScale: backingScale)
        }
        field.publishUniform(frame: rect, radius: r, layer: layer, parentSlot: parentSlot)
    }

    private static fun drawSidebarBadge(_ dl: DisplayList, _ rect: Rect, count: i64, active: bool, ink: u32, _ theme: UITheme) {
        if count < 0 { return }
        let bw: f32 = count >= 100 ? 32.0 : (count >= 10 ? 24.0 : 18.0)
        let bh: f32 = 16.0
        let bRect = Rect(x: rect.maxX - bw - Spacing.sm, y: rect.y + (rect.height - bh) * 0.5, width: bw, height: bh)
        let bFill: u32 = active ? CraftKit.withAlpha(theme.accent, alpha: 0x55) : theme.track
        let _bf: bool = dl.squircle(bRect, color: bFill, radius: bh * 0.5)
        let _bn: f32 = GlyphAtlas.drawInt(dl, count, x: bRect.x + 5.0, y: bRect.y + 4.0, scale: 1.2, color: ink)
    }

    /// 2. Crisp macOS sidebar navigation row with concentric active pill, hover veil, optional leading icon box & badge.
    pub static fun sidebarRow(
        _ dl: DisplayList,
        _ field: ConcentricField,
        _ rect: Rect,
        label: Str,
        active: bool,
        hovered: bool,
        theme: UITheme,
        parentSlot: u32 = 0xFFFF_FFFF,
        hasIconBox: bool = true,
        badgeCount: i64 = -1,
        backingScale: f32 = 2.0
    ) -> bool {
        let r: f32 = parentSlot != 0xFFFF_FFFF
            ? field.resolveUniform(inner: rect, layer: 2, parentSlot: parentSlot, minRadius: 7.0)
            : ConcentricMath.clampForRect(8.0, rect)
        if active {
            let fill: u32 = theme.isHighContrast ? theme.accent : CraftKit.withAlpha(theme.accent, alpha: theme.isDark ? 0x38 : 0x26)
            let _f: bool = dl.squircle(rect, color: fill, radius: r)
            let _rim: bool = dl.glassRim(rect, topColor: CraftKit.withAlpha(theme.accent, alpha: 0x66), bottomColor: CraftKit.withAlpha(theme.accent, alpha: 0x22), radius: r, backingScale: backingScale)
        } else if hovered {
            let _h: bool = dl.squircle(rect, color: theme.secondaryHover, radius: r)
        }
        let ink: u32 = active ? (theme.isHighContrast ? theme.accentText : theme.primaryText) : theme.secondaryText
        var textX: f32 = rect.x + Spacing.md
        if hasIconBox {
            let boxSz: f32 = 14.0
            let boxRect = Rect(x: rect.x + Spacing.sm + 2.0, y: rect.y + (rect.height - boxSz) * 0.5, width: boxSz, height: boxSz)
            let iconCol: u32 = active ? (theme.isHighContrast ? theme.accentText : theme.accent) : theme.mutedText
            let _ib: bool = dl.squircle(boxRect, color: iconCol, radius: 4.0)
            textX = boxRect.maxX + Spacing.sm
        }
        CraftKit.drawMicroLabel(dl, label, at: textX, y: rect.y + (rect.height - 10.5) * 0.5, scale: 1.5, color: ink)
        CraftKit.drawSidebarBadge(dl, rect, count: badgeCount, active: active, ink: ink, theme)
        true
    }

    /// 3. Tactile button across 4 semantic roles (`primary`, `secondary`, TE `armedWarning`, `destructive`).
    pub static fun actionButton(
        _ dl: DisplayList,
        _ rect: Rect,
        label: Str,
        role: CraftButtonRole,
        state: CraftControlState,
        theme: UITheme,
        radius: f32 = 8.0,
        backingScale: f32 = 2.0
    ) -> bool {
        let colors: CraftButtonColors = CraftKit.resolveButtonColors(role, state, theme)
        let inset: f32 = state.pressed ? 0.5 : 0.0
        let drawR = Rect(x: rect.x + inset, y: rect.y + inset, width: FloatMath.max(rect.width - inset * 2.0, 1.0), height: FloatMath.max(rect.height - inset * 2.0, 1.0))
        let r: f32 = ConcentricMath.clampForRect(radius, drawR)
        let _f: bool = dl.squircle(drawR, color: colors.fill, radius: r)
        if theme.isHighContrast {
            let _b: bool = dl.border(drawR, color: theme.cardBorder, radius: r, width: 1.5)
        } else {
            let rimTop: u32 = role == .secondary ? theme.rimLightTop : 0xFFFF_FF44
            let rimBot: u32 = role == .secondary ? theme.rimLightBottom : 0x0000_0028
            let _rim: bool = dl.glassRim(drawR, topColor: rimTop, bottomColor: rimBot, radius: r, backingScale: backingScale)
        }
        let tw: f32 = CraftKit.textWidth(label, scale: 1.5)
        let tx: f32 = drawR.x + FloatMath.max((drawR.width - tw) * 0.5, Spacing.sm)
        CraftKit.drawMicroLabel(dl, label, at: tx, y: drawR.y + (drawR.height - 10.5) * 0.5, scale: 1.5, color: colors.ink)
        if state.focused { CraftKit.drawFocusHalo(dl, drawR, radius: r, theme) }
        true
    }

    /// 4. Tactile sliding pill switch (`progress` in `0.0..1.0` from spring solver + `I`/`O` glyphs for CVD/a11y).
    pub static fun togglePill(
        _ dl: DisplayList,
        _ rect: Rect,
        progress: f32,
        focused: bool,
        differentiateWithoutColor: bool,
        theme: UITheme,
        backingScale: f32 = 2.0
    ) -> bool {
        let t: f32 = FloatMath.clamp(FloatMath.sanitize(progress, fallback: 0.0), lower: 0.0, upper: 1.0)
        let trackR: f32 = rect.height * 0.5
        let isOn: bool = t >= 0.5
        let trackFill: u32 = isOn ? theme.accent : theme.track
        let _tf: bool = dl.squircle(rect, color: trackFill, radius: trackR)
        if theme.isHighContrast {
            let _tb: bool = dl.border(rect, color: theme.cardBorder, radius: trackR, width: 1.5)
        } else {
            let _tr: bool = dl.glassRim(rect, topColor: theme.rimLightTop, bottomColor: theme.rimLightBottom, radius: trackR, backingScale: backingScale)
        }
        let pad: f32 = 2.0
        let knobSz: f32 = FloatMath.max(rect.height - pad * 2.0, 4.0)
        let travel: f32 = FloatMath.max(rect.width - knobSz - pad * 2.0, 0.0)
        let knobRect = Rect(x: rect.x + pad + travel * t, y: rect.y + pad, width: knobSz, height: knobSz)
        let knobR: f32 = knobSz * 0.5
        let _ks: bool = dl.shadow(Rect(x: knobRect.x, y: knobRect.y + 1.0, width: knobSz, height: knobSz), color: 0x0000_0038, radius: knobR, blur: 3.0)
        let knobCol: u32 = (theme.isHighContrast && isOn && theme.isDark) ? 0x0000_00FF : 0xFFFF_FFFF
        let _kf: bool = dl.squircle(knobRect, color: knobCol, radius: knobR)
        if differentiateWithoutColor {
            if isOn {
                // Crisp Dieter Rams vertical "I" bar inside the ON half of the track
                let barX: f32 = rect.x + pad + knobSz * 0.35
                let barRect = Rect(x: barX, y: rect.y + rect.height * 0.28, width: 1.5, height: rect.height * 0.44)
                let _bi: bool = dl.rect(barRect, color: theme.accentText, radius: 0.75)
            } else {
                // Crisp circular "O" ring inside the OFF half of the track
                let ringSz: f32 = FloatMath.max(rect.height * 0.36, 4.0)
                let ringX: f32 = rect.maxX - pad - ringSz - 4.0
                let ringRect = Rect(x: ringX, y: rect.y + (rect.height - ringSz) * 0.5, width: ringSz, height: ringSz)
                let _bo: bool = dl.border(ringRect, color: theme.secondaryText, radius: ringSz * 0.5, width: 1.5)
            }
        }
        if focused { CraftKit.drawFocusHalo(dl, rect, radius: trackR, theme) }
        true
    }

    /// 5. Concentric spring-thumb segmented control (`activePos` in `0.0..(segmentCount - 1)`).
    pub static fun segmentedTabs(
        _ dl: DisplayList,
        _ field: ConcentricField,
        _ rect: Rect,
        segmentCount: u32,
        activePos: f32,
        theme: UITheme,
        backingScale: f32 = 2.0
    ) -> bool {
        let count: u32 = segmentCount < 1 ? 1 : segmentCount
        let outerR: f32 = ConcentricMath.clampForRect(9.0, rect)
        let _tf: bool = dl.squircle(rect, color: theme.secondary, radius: outerR)
        let _tr: bool = dl.glassRim(rect, topColor: theme.rimLightBottom, bottomColor: theme.rimLightTop, radius: outerR, backingScale: backingScale)
        let slot: u32 = field.publishUniform(frame: rect, radius: outerR, layer: 1)
        let pad: f32 = 2.0
        let segW: f32 = FloatMath.max((rect.width - pad * 2.0) / (count as f32), 4.0)
        let pos: f32 = FloatMath.clamp(FloatMath.sanitize(activePos, fallback: 0.0), lower: 0.0, upper: (count - 1) as f32)
        let thumbRect = Rect(x: rect.x + pad + segW * pos, y: rect.y + pad, width: segW, height: FloatMath.max(rect.height - pad * 2.0, 4.0))
        let thumbR: f32 = field.resolveUniform(inner: thumbRect, layer: 2, parentSlot: slot, minRadius: 5.0)
        if !theme.isHighContrast {
            let _ts: bool = dl.shadow(Rect(x: thumbRect.x, y: thumbRect.y + 1.0, width: thumbRect.width, height: thumbRect.height), color: 0x0000_0028, radius: thumbR, blur: 4.0)
        }
        let thumbFill: u32 = theme.isHighContrast ? theme.accent : theme.elevated
        let _th: bool = dl.squircle(thumbRect, color: thumbFill, radius: thumbR)
        let _thRim: bool = dl.glassRim(thumbRect, topColor: theme.rimLightTop, bottomColor: theme.rimLightBottom, radius: thumbR, backingScale: backingScale)
        true
    }

    /// 6. Rams / Teenage Engineering micro LED indicator dot + optional status pill label.
    pub static fun statusDot(
        _ dl: DisplayList,
        _ rect: Rect,
        label: Str,
        dotColor: u32,
        theme: UITheme,
        backingScale: f32 = 2.0
    ) -> bool {
        let r: f32 = rect.height * 0.5
        let pillFill: u32 = theme.isHighContrast ? theme.surface : CraftKit.withAlpha(dotColor, alpha: theme.isDark ? 0x26 : 0x1E)
        let _pf: bool = dl.squircle(rect, color: pillFill, radius: r)
        let rimTop: u32 = theme.isHighContrast ? theme.cardBorder : CraftKit.withAlpha(dotColor, alpha: 0x55)
        let rimBot: u32 = theme.isHighContrast ? theme.cardBorder : CraftKit.withAlpha(dotColor, alpha: 0x22)
        let _pr: bool = dl.glassRim(rect, topColor: rimTop, bottomColor: rimBot, radius: r, backingScale: backingScale)
        let dotSz: f32 = 6.0
        let dotRect = Rect(x: rect.x + Spacing.sm, y: rect.y + (rect.height - dotSz) * 0.5, width: dotSz, height: dotSz)
        let _df: bool = dl.squircle(dotRect, color: dotColor, radius: 3.0)
        CraftKit.drawMicroLabel(dl, label, at: dotRect.maxX + 6.0, y: rect.y + (rect.height - 9.0) * 0.5, scale: 1.25, color: theme.primaryText)
        true
    }

    /// 7. Precision hairline progress bar with optional right-aligned tabular percentage readout (`0..100`).
    pub static fun progressBar(
        _ dl: DisplayList,
        _ rect: Rect,
        fraction: f32,
        theme: UITheme,
        showPercent: bool = true,
        tint: u32 = 0
    ) -> bool {
        let f: f32 = FloatMath.clamp(FloatMath.sanitize(fraction, fallback: 0.0), lower: 0.0, upper: 1.0)
        let barH: f32 = FloatMath.min(rect.height, 6.0)
        let barW: f32 = showPercent ? FloatMath.max(rect.width - 36.0, 8.0) : rect.width
        let barRect = Rect(x: rect.x, y: rect.y + (rect.height - barH) * 0.5, width: barW, height: barH)
        let r: f32 = barH * 0.5
        let _tr: bool = dl.squircle(barRect, color: theme.track, radius: r)
        let fillW: f32 = barW * f
        if fillW >= 1.0 {
            let fillCol: u32 = tint != 0 ? tint : theme.accent
            let _fl: bool = dl.squircle(Rect(x: barRect.x, y: barRect.y, width: fillW, height: barH), color: fillCol, radius: r)
        }
        if showPercent {
            let pct = ((f * 100.0) + 0.5) as i64
            let _p: f32 = GlyphAtlas.drawInt(dl, pct, x: barRect.maxX + Spacing.sm, y: rect.y + (rect.height - 9.0) * 0.5, scale: 1.25, color: theme.secondaryText)
        }
        true
    }
}
