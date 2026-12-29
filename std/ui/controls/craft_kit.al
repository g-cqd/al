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
        dl.border(halo, color: ringCol, radius: radius + 3.0, width: ringW)
    }

    private static fun drawMicroLabel(_ dl: DisplayList, _ text: Str, at x: f32, y: f32, scale: f32, color: u32) {
        if (text as *u8)[0] == 0 { return }
        _ = GlyphAtlas.drawText(dl, text, x: x, y: y, scale: scale, color: color)
    }

    private static fun textWidth(_ text: Str, scale: f32) -> f32 {
        let p: *u8 = text
        var n: usize = 0
        while unsafe { p[n] } != 0 limit 256 { n +%= 1 }
        (n as f32) * 6.0 * scale
    }

    /// 1. Translucent / material card with concentric radius, optional ambient shadow, and `1px` Retina specular rim.
    /// Publishes itself into `field` and returns its concentric slot index for nested children.
    @discardableResult
    pub static fun glassCard(
        _ dl: DisplayList, _ field: ConcentricField, _ rect: Rect, theme: UITheme,
        elevated: bool = false, layer: u32 = 1, parentSlot: u32 = 0xFFFF_FFFF,
        defaultRadius: f32 = 14.0, backingScale: f32 = 2.0
    ) -> u32 {
        let r: f32 = parentSlot != 0xFFFF_FFFF
            ? field.resolveUniform(inner: rect, layer: layer, parentSlot: parentSlot, minRadius: 8.0)
            : ConcentricMath.clampForRect(defaultRadius, rect)
        if !theme.isHighContrast {
            dl.shadow(Rect(x: rect.x, y: rect.y + 4.0, width: rect.width, height: rect.height), color: theme.isDark ? 0x3A : 0x1A, radius: r, blur: 12.0)
        }
        dl.squircle(rect, color: elevated ? theme.elevated : theme.surface, radius: r)
        if theme.isHighContrast {
            dl.border(rect, color: theme.cardBorder, radius: r, width: 1.5)
        } else {
            dl.glassRim(rect, topColor: theme.rimLightTop, bottomColor: theme.rimLightBottom, radius: r, backingScale: backingScale)
        }
        field.publishUniform(frame: rect, radius: r, layer: layer, parentSlot: parentSlot)
    }

    private static fun drawSidebarBadge(_ dl: DisplayList, _ rect: Rect, count: i64, active: bool, ink: u32, _ theme: UITheme) {
        if count < 0 { return }
        let bw: f32 = count >= 100 ? 32.0 : (count >= 10 ? 24.0 : 18.0)
        let bh: f32 = 16.0
        let bRect = Rect(x: rect.maxX - bw - Spacing.sm, y: rect.y + (rect.height - bh) * 0.5, width: bw, height: bh)
        dl.squircle(bRect, color: active ? CraftKit.withAlpha(theme.accent, alpha: 0x55) : theme.track, radius: bh * 0.5)
        _ = GlyphAtlas.drawInt(dl, count, x: bRect.x + 5.0, y: bRect.y + 4.0, scale: 1.2, color: ink)
    }

    /// 2. Crisp macOS sidebar navigation row with concentric active pill, hover veil, optional leading icon box & badge.
    @discardableResult
    pub static fun sidebarRow(
        _ dl: DisplayList, _ field: ConcentricField, _ rect: Rect, label: Str,
        active: bool, hovered: bool, theme: UITheme,
        parentSlot: u32 = 0xFFFF_FFFF, hasIconBox: bool = true, badgeCount: i64 = -1, backingScale: f32 = 2.0
    ) -> bool {
        let r: f32 = parentSlot != 0xFFFF_FFFF
            ? field.resolveUniform(inner: rect, layer: 2, parentSlot: parentSlot, minRadius: 7.0)
            : ConcentricMath.clampForRect(8.0, rect)
        if active {
            let fill: u32 = theme.isHighContrast ? theme.accent : CraftKit.withAlpha(theme.accent, alpha: theme.isDark ? 0x38 : 0x26)
            dl.squircle(rect, color: fill, radius: r)
            dl.glassRim(rect, topColor: CraftKit.withAlpha(theme.accent, alpha: 0x66), bottomColor: CraftKit.withAlpha(theme.accent, alpha: 0x22), radius: r, backingScale: backingScale)
        } else if hovered {
            dl.squircle(rect, color: theme.secondaryHover, radius: r)
        }
        let ink: u32 = active ? (theme.isHighContrast ? theme.accentText : theme.primaryText) : theme.secondaryText
        var textX: f32 = rect.x + Spacing.md
        if hasIconBox {
            let boxRect = Rect(x: rect.x + Spacing.sm + 2.0, y: rect.y + (rect.height - 14.0) * 0.5, width: 14.0, height: 14.0)
            dl.squircle(boxRect, color: active ? (theme.isHighContrast ? theme.accentText : theme.accent) : theme.mutedText, radius: 4.0)
            textX = boxRect.maxX + Spacing.sm
        }
        CraftKit.drawMicroLabel(dl, label, at: textX, y: rect.y + (rect.height - 10.5) * 0.5, scale: 1.5, color: ink)
        CraftKit.drawSidebarBadge(dl, rect, count: badgeCount, active: active, ink: ink, theme)
        true
    }

    /// 3. Tactile button across 4 semantic roles (`primary`, `secondary`, TE `armedWarning`, `destructive`).
    @discardableResult
    pub static fun actionButton(
        _ dl: DisplayList, _ rect: Rect, label: Str, role: CraftButtonRole,
        state: CraftControlState, theme: UITheme, radius: f32 = 8.0, backingScale: f32 = 2.0
    ) -> bool {
        let colors: CraftButtonColors = CraftKit.resolveButtonColors(role, state, theme)
        let inset: f32 = state.pressed ? 0.5 : 0.0
        let drawR = Rect(x: rect.x + inset, y: rect.y + inset, width: FloatMath.max(rect.width - inset * 2.0, 1.0), height: FloatMath.max(rect.height - inset * 2.0, 1.0))
        let r: f32 = ConcentricMath.clampForRect(radius, drawR)
        dl.squircle(drawR, color: colors.fill, radius: r)
        if theme.isHighContrast {
            dl.border(drawR, color: theme.cardBorder, radius: r, width: 1.5)
        } else {
            dl.glassRim(drawR, topColor: role == .secondary ? theme.rimLightTop : 0xFFFF_FF44, bottomColor: role == .secondary ? theme.rimLightBottom : 0x0000_0028, radius: r, backingScale: backingScale)
        }
        let tx: f32 = drawR.x + FloatMath.max((drawR.width - CraftKit.textWidth(label, scale: 1.5)) * 0.5, Spacing.sm)
        CraftKit.drawMicroLabel(dl, label, at: tx, y: drawR.y + (drawR.height - 10.5) * 0.5, scale: 1.5, color: colors.ink)
        if state.focused { CraftKit.drawFocusHalo(dl, drawR, radius: r, theme) }
        true
    }

    /// 4. Tactile sliding pill switch (`progress` in `0.0..1.0` from spring solver + `I`/`O` glyphs for CVD/a11y).
    @discardableResult
    pub static fun togglePill(
        _ dl: DisplayList, _ rect: Rect, progress: f32, focused: bool,
        differentiateWithoutColor: bool, theme: UITheme, backingScale: f32 = 2.0
    ) -> bool {
        let t: f32 = FloatMath.clamp(FloatMath.sanitize(progress, fallback: 0.0), lower: 0.0, upper: 1.0)
        let trackR: f32 = rect.height * 0.5
        let isOn: bool = t >= 0.5
        dl.squircle(rect, color: isOn ? theme.accent : theme.track, radius: trackR)
        if theme.isHighContrast {
            dl.border(rect, color: theme.cardBorder, radius: trackR, width: 1.5)
        } else {
            dl.glassRim(rect, topColor: theme.rimLightTop, bottomColor: theme.rimLightBottom, radius: trackR, backingScale: backingScale)
        }
        let pad: f32 = 2.0
        let knobSz: f32 = FloatMath.max(rect.height - pad * 2.0, 4.0)
        let travel: f32 = FloatMath.max(rect.width - knobSz - pad * 2.0, 0.0)
        let knobRect = Rect(x: rect.x + pad + travel * t, y: rect.y + pad, width: knobSz, height: knobSz)
        let knobR: f32 = knobSz * 0.5
        dl.shadow(Rect(x: knobRect.x, y: knobRect.y + 1.0, width: knobSz, height: knobSz), color: 0x0000_0038, radius: knobR, blur: 3.0)
        dl.squircle(knobRect, color: (theme.isHighContrast && isOn && theme.isDark) ? 0x0000_00FF : 0xFFFF_FFFF, radius: knobR)
        if differentiateWithoutColor {
            if isOn {
                dl.rect(Rect(x: rect.x + pad + knobSz * 0.35, y: rect.y + rect.height * 0.28, width: 1.5, height: rect.height * 0.44), color: theme.accentText, radius: 0.75)
            } else {
                let ringSz: f32 = FloatMath.max(rect.height * 0.36, 4.0)
                dl.border(Rect(x: rect.maxX - pad - ringSz - 4.0, y: rect.y + (rect.height - ringSz) * 0.5, width: ringSz, height: ringSz), color: theme.secondaryText, radius: ringSz * 0.5, width: 1.5)
            }
        }
        if focused { CraftKit.drawFocusHalo(dl, rect, radius: trackR, theme) }
        true
    }

    /// 5. Concentric spring-thumb segmented control (`activePos` in `0.0..(segmentCount - 1)`).
    @discardableResult
    pub static fun segmentedTabs(
        _ dl: DisplayList, _ field: ConcentricField, _ rect: Rect, segmentCount: u32,
        activePos: f32, theme: UITheme, backingScale: f32 = 2.0
    ) -> bool {
        let count: u32 = segmentCount < 1 ? 1 : segmentCount
        let outerR: f32 = ConcentricMath.clampForRect(9.0, rect)
        dl.squircle(rect, color: theme.secondary, radius: outerR)
        dl.glassRim(rect, topColor: theme.rimLightBottom, bottomColor: theme.rimLightTop, radius: outerR, backingScale: backingScale)
        let slot: u32 = field.publishUniform(frame: rect, radius: outerR, layer: 1)
        let pad: f32 = 2.0
        let segW: f32 = FloatMath.max((rect.width - pad * 2.0) / (count as f32), 4.0)
        let pos: f32 = FloatMath.clamp(FloatMath.sanitize(activePos, fallback: 0.0), lower: 0.0, upper: (count - 1) as f32)
        let thumbRect = Rect(x: rect.x + pad + segW * pos, y: rect.y + pad, width: segW, height: FloatMath.max(rect.height - pad * 2.0, 4.0))
        let thumbR: f32 = field.resolveUniform(inner: thumbRect, layer: 2, parentSlot: slot, minRadius: 5.0)
        if !theme.isHighContrast {
            dl.shadow(Rect(x: thumbRect.x, y: thumbRect.y + 1.0, width: thumbRect.width, height: thumbRect.height), color: 0x0000_0028, radius: thumbR, blur: 4.0)
        }
        dl.squircle(thumbRect, color: theme.isHighContrast ? theme.accent : theme.elevated, radius: thumbR)
        dl.glassRim(thumbRect, topColor: theme.rimLightTop, bottomColor: theme.rimLightBottom, radius: thumbR, backingScale: backingScale)
        true
    }

    /// 6. Rams / Teenage Engineering micro LED indicator dot + optional status pill label.
    @discardableResult
    pub static fun statusDot(
        _ dl: DisplayList, _ rect: Rect, label: Str, dotColor: u32,
        theme: UITheme, backingScale: f32 = 2.0
    ) -> bool {
        let r: f32 = rect.height * 0.5
        let pillFill: u32 = theme.isHighContrast ? theme.surface : CraftKit.withAlpha(dotColor, alpha: theme.isDark ? 0x26 : 0x1E)
        dl.squircle(rect, color: pillFill, radius: r)
        let rimTop: u32 = theme.isHighContrast ? theme.cardBorder : CraftKit.withAlpha(dotColor, alpha: 0x55)
        let rimBot: u32 = theme.isHighContrast ? theme.cardBorder : CraftKit.withAlpha(dotColor, alpha: 0x22)
        dl.glassRim(rect, topColor: rimTop, bottomColor: rimBot, radius: r, backingScale: backingScale)
        let dotRect = Rect(x: rect.x + Spacing.sm, y: rect.y + (rect.height - 6.0) * 0.5, width: 6.0, height: 6.0)
        dl.squircle(dotRect, color: dotColor, radius: 3.0)
        CraftKit.drawMicroLabel(dl, label, at: dotRect.maxX + 6.0, y: rect.y + (rect.height - 9.0) * 0.5, scale: 1.25, color: theme.primaryText)
        true
    }

    /// 7. Precision hairline progress bar with optional right-aligned tabular percentage readout (`0..100`).
    @discardableResult
    pub static fun progressBar(
        _ dl: DisplayList, _ rect: Rect, fraction: f32, theme: UITheme,
        showPercent: bool = true, tint: u32 = 0
    ) -> bool {
        let f: f32 = FloatMath.clamp(FloatMath.sanitize(fraction, fallback: 0.0), lower: 0.0, upper: 1.0)
        let barH: f32 = FloatMath.min(rect.height, 6.0)
        let barW: f32 = showPercent ? FloatMath.max(rect.width - 36.0, 8.0) : rect.width
        let barRect = Rect(x: rect.x, y: rect.y + (rect.height - barH) * 0.5, width: barW, height: barH)
        let r: f32 = barH * 0.5
        dl.squircle(barRect, color: theme.track, radius: r)
        let fillW: f32 = barW * f
        if fillW >= 1.0 {
            dl.squircle(Rect(x: barRect.x, y: barRect.y, width: fillW, height: barH), color: tint != 0 ? tint : theme.accent, radius: r)
        }
        if showPercent {
            let pct = ((f * 100.0) + 0.5) as i64
            _ = GlyphAtlas.drawInt(dl, pct, x: barRect.maxX + Spacing.sm, y: rect.y + (rect.height - 9.0) * 0.5, scale: 1.25, color: theme.secondaryText)
        }
        true
    }

    /// 8. Apple macOS 26 `16x16` rounded checkbox (`4pt` radius, accent fill + crisp 2-stroke check mark + focus halo).
    @discardableResult
    pub static fun checkbox(
        _ dl: DisplayList, _ rect: Rect, checked: bool, focused: bool, theme: UITheme, backingScale: f32 = 2.0
    ) -> bool {
        let sz: f32 = FloatMath.min(rect.width, rect.height)
        let box = Rect(x: rect.x, y: rect.y + (rect.height - sz) * 0.5, width: sz, height: sz)
        let r: f32 = FloatMath.min(4.0, sz * 0.28)
        dl.squircle(box, color: checked ? theme.accent : theme.surface, radius: r)
        if checked {
            if !theme.isHighContrast { dl.glassRim(box, topColor: 0xFFFF_FF44, bottomColor: 0x0000_0028, radius: r, backingScale: backingScale) }
            dl.rect(Rect(x: box.x + sz * 0.24, y: box.y + sz * 0.50, width: sz * 0.22, height: 1.8), color: theme.accentText, radius: 0.9)
            dl.rect(Rect(x: box.x + sz * 0.42, y: box.y + sz * 0.30, width: sz * 0.34, height: 1.8), color: theme.accentText, radius: 0.9)
        } else {
            dl.border(box, color: theme.cardBorder, radius: r, width: 1.25)
        }
        if focused { CraftKit.drawFocusHalo(dl, box, radius: r, theme) }
        true
    }

    /// Pure pointer-X to clamped `[min..max]` slider value mapper for `CraftKit.slider`.
    pub static fun sliderValueForX(x: f32, _ rect: Rect, min: f32 = 0.0, max: f32 = 1.0, step: f32 = 0.0) -> f32
    spec { effects no_alloc, no_recursion } {
        let lo: f32 = FloatMath.sanitize(min, fallback: 0.0)
        let hiRaw: f32 = FloatMath.sanitize(max, fallback: 1.0)
        let hi: f32 = hiRaw > lo ? hiRaw : (lo + 1.0)
        let pad: f32 = 9.0
        let spanW: f32 = FloatMath.max(rect.width - pad * 2.0, 1.0)
        let t: f32 = FloatMath.clamp((FloatMath.sanitize(x, fallback: rect.x) - (rect.x + pad)) / spanW, lower: 0.0, upper: 1.0)
        var v: f32 = lo + t * (hi - lo)
        let st: f32 = FloatMath.sanitize(step, fallback: 0.0)
        if st > 0.0001 { v = lo + (FloatMath.roundToInt32((v - lo) / st) as f32) * st }
        FloatMath.clamp(v, lower: lo, upper: hi)
    }

    /// 9. Apple macOS 26 draggable slider (`4pt` rounded track + accent fill + `18pt` circular white thumb + shadow).
    @discardableResult
    pub static fun slider(
        _ dl: DisplayList, _ rect: Rect, fraction: f32, focused: bool, theme: UITheme
    ) -> bool {
        let t: f32 = FloatMath.clamp(FloatMath.sanitize(fraction, fallback: 0.0), lower: 0.0, upper: 1.0)
        let thumbSz: f32 = 18.0
        let pad: f32 = thumbSz * 0.5
        let trackH: f32 = 4.0
        let trackY: f32 = rect.y + (rect.height - trackH) * 0.5
        let trackW: f32 = FloatMath.max(rect.width - thumbSz, 8.0)
        let trackRect = Rect(x: rect.x + pad, y: trackY, width: trackW, height: trackH)
        dl.squircle(trackRect, color: theme.track, radius: 2.0)
        let fillW: f32 = trackW * t
        if fillW >= 1.0 {
            dl.squircle(Rect(x: trackRect.x, y: trackY, width: fillW, height: trackH), color: theme.accent, radius: 2.0)
        }
        let thumbRect = Rect(x: rect.x + fillW, y: rect.y + (rect.height - thumbSz) * 0.5, width: thumbSz, height: thumbSz)
        dl.shadow(Rect(x: thumbRect.x, y: thumbRect.y + 1.0, width: thumbSz, height: thumbSz), color: 0x0000_003C, radius: 9.0, blur: 4.0)
        dl.squircle(thumbRect, color: 0xFFFF_FFFF, radius: 9.0)
        dl.border(thumbRect, color: theme.cardBorder, radius: 9.0, width: 1.0)
        if focused { CraftKit.drawFocusHalo(dl, thumbRect, radius: 9.0, theme) }
        true
    }

    /// 10. Genuine 12-fin Apple macOS activity `spinner` (`phase` in `0.0..1.0` drives rotating alpha ramp).
    @discardableResult
    pub static fun spinner(_ dl: DisplayList, _ rect: Rect, phase: f32, color: u32) -> bool {
        let cx: f32 = rect.x + rect.width * 0.5
        let cy: f32 = rect.y + rect.height * 0.5
        let rad: f32 = FloatMath.max(FloatMath.min(rect.width, rect.height) * 0.34, 4.0)
        let finSz: f32 = FloatMath.max(rad * 0.36, 2.0)
        let head = ((FloatMath.clamp(FloatMath.sanitize(phase, fallback: 0.0), lower: 0.0, upper: 1.0) * 12.0) as u32) % 12
        let cosT: Span<f32> = [1.0, 0.866, 0.5, 0.0, -0.5, -0.866, -1.0, -0.866, -0.5, 0.0, 0.5, 0.866]
        let sinT: Span<f32> = [0.0, 0.5, 0.866, 1.0, 0.866, 0.5, 0.0, -0.5, -0.866, -1.0, -0.866, -0.5]
        for i in 0..12 {
            let iu = i as u32
            let age: u32 = (head +% 12 -% iu) % 12
            let alpha: u32 = age < 10 ? (245 -% (age *% 21)) : 35
            let fx: f32 = cx + cosT[i] * rad - finSz * 0.5
            let fy: f32 = cy + sinT[i] * rad - finSz * 0.5
            dl.squircle(Rect(x: fx, y: fy, width: finSz, height: finSz), color: CraftKit.withAlpha(color, alpha: alpha), radius: finSz * 0.5)
        }
        true
    }

    /// 11. Apple macOS 26 `28pt` rounded search field with magnifier chrome, query/placeholder text, clear pill & focus ring.
    @discardableResult
    pub static fun searchField(
        _ dl: DisplayList, _ rect: Rect, query: Str, placeholder: Str, focused: bool, theme: UITheme, backingScale: f32 = 2.0
    ) -> bool {
        let r: f32 = ConcentricMath.clampForRect(7.0, rect)
        dl.squircle(rect, color: theme.elevated, radius: r)
        if focused {
            dl.border(rect, color: theme.accent, radius: r, width: 2.0)
        } else if theme.isHighContrast {
            dl.border(rect, color: theme.cardBorder, radius: r, width: 1.5)
        } else {
            dl.glassRim(rect, topColor: theme.rimLightTop, bottomColor: theme.rimLightBottom, radius: r, backingScale: backingScale)
        }
        let lens = Rect(x: rect.x + 8.0, y: rect.y + (rect.height - 9.0) * 0.5 - 1.0, width: 9.0, height: 9.0)
        dl.border(lens, color: theme.mutedText, radius: 4.5, width: 1.4)
        dl.rect(Rect(x: lens.maxX - 1.0, y: lens.maxY - 1.0, width: 3.5, height: 1.4), color: theme.mutedText, radius: 0.7)
        let hasQ: bool = unsafe { *(query as *u8) } != 0
        CraftKit.drawMicroLabel(dl, hasQ ? query : placeholder, at: lens.maxX + 7.0, y: rect.y + (rect.height - 9.5) * 0.5, scale: 1.35, color: hasQ ? theme.primaryText : theme.mutedText)
        if hasQ {
            let clr = Rect(x: rect.maxX - 20.0, y: rect.y + (rect.height - 14.0) * 0.5, width: 14.0, height: 14.0)
            dl.squircle(clr, color: theme.track, radius: 7.0)
            CraftKit.drawMicroLabel(dl, "x", at: clr.x + 4.0, y: clr.y + 3.0, scale: 1.0, color: theme.primaryText)
        }
        true
    }
}
