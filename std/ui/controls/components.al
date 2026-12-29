/// Apple macOS 26 & Loom Native Declarative Controls (`al.std.ui.controls.components` — `BSOTA-57 W77-B`).
///
/// Zero per-frame heap allocations, strict Apple macOS 26 HIG metrics (`13pt` body, `28pt` buttons,
/// `40x22` sliding capsule `Toggle` + `16x16` `.checkbox`, draggable `4pt` track + `18pt` thumb `Slider`,
/// `6pt` `ProgressBar`, 12-fin `Spinner`), and `NaN`/overflow hardening.
///
/// ```al
/// var buf = Span<u8>(stack: 32)
/// let n: usize = ComponentFormat.signed64(-42, out: &buf)
/// n == 3 && buf[0] == '-' && buf[1] == '4' && buf[2] == '2'
/// ```
proven mod al.std.ui.controls.components

use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.core.arena
use al.std.ui.core.paint
use al.std.ui.core.theme
use al.std.ui.dsl.dsl
use al.std.ui.dsl.view

/// Visual style for unified Apple-native `AppleButton`.
pub enum ControlButtonStyle: Equatable, Sendable {
    /// Standard macOS push button (`28pt` height, `12x7` pad, `6pt` radius, hairline border).
    case bordered
    /// Accent-filled prominent button with WCAG auto-ink.
    case borderedProminent
    /// Borderless toolbar/inline button with hover veil.
    case borderless
    /// Unstyled plain button with role/primary ink.
    case plain
    /// Translucent macOS 26 glass pill button with `1px` specular rim.
    case glass
}

/// Semantic role for unified `AppleButton` (`standard`, `destructive`, TE `armed` `#FF6B1A`).
pub enum ControlButtonRole: Equatable, Sendable {
    case standard
    case destructive
    case armed
}

/// Visual style for Apple-native `Toggle` (`40x22` sliding capsule switch or `16x16` checkbox).
pub enum ControlToggleStyle: Equatable, Sendable {
    case capsuleSwitch
    case checkbox
}

/// Internal zero-allocation numeric formatting helpers for declarative UI components.
pub struct ComponentFormat: Sendable {
    /// Formats signed 64-bit integer `value` into `out` (`>= 24` bytes) safely (handles `i64.min`).
    pub static fun signed64(_ value: i64, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if out.count < 24 { return 0 }
        var pos: usize = 0
        var mag: u64 = value < 0 ? (0 -% (value as u64)) : (value as u64)
        if value < 0 {
            out[0] = '-'
            pos = 1
        }
        var rev = Span<u8>(stack: 22)
        var n: usize = 0
        if mag == 0 {
            rev[0] = '0'
            n = 1
        } else {
            while mag > 0 && n < 20 limit 22 {
                rev[n] = '0' + ((mag % 10) as u8)
                mag = mag / 10
                n += 1
            }
        }
        for k in 0..n {
            out[pos] = rev[n - 1 - k]
            pos += 1
        }
        pos
    }
}

/// Pure drag/click-to-seek coordinate math for draggable `Slider` controls.
pub struct SliderMath: Sendable {
    /// Maps pointer X coordinate `x` along `[trackX, trackX + trackWidth]` into `[min, max]` with optional `step` snapping.
    pub static fun valueForPosition(x: f32, trackX: f32, trackWidth: f32, min: f32 = 0.0, max: f32 = 1.0, step: f32 = 0.0) -> f32
    spec { effects no_alloc, no_recursion } {
        let lo: f32 = FloatMath.sanitize(min, fallback: 0.0)
        let hiRaw: f32 = FloatMath.sanitize(max, fallback: 1.0)
        let hi: f32 = hiRaw > lo ? hiRaw : (lo + 1.0)
        let w: f32 = FloatMath.max(FloatMath.sanitize(trackWidth, fallback: 1.0), 1.0)
        let rawT: f32 = (FloatMath.sanitize(x, fallback: trackX) - FloatMath.sanitize(trackX, fallback: 0.0)) / w
        let t: f32 = FloatMath.clamp(rawT, lower: 0.0, upper: 1.0)
        var v: f32 = lo + t * (hi - lo)
        let st: f32 = FloatMath.sanitize(step, fallback: 0.0)
        if st > 0.0001 {
            let steps = FloatMath.roundToInt32((v - lo) / st) as f32
            v = lo + steps * st
        }
        FloatMath.clamp(v, lower: lo, upper: hi)
    }

    /// Normalizes `value` within `[min, max]` into `[0.0, 1.0]`.
    pub static fun fraction(_ value: f32, min: f32 = 0.0, max: f32 = 1.0) -> f32
    spec { effects no_alloc, no_recursion } {
        let lo: f32 = FloatMath.sanitize(min, fallback: 0.0)
        let hi: f32 = FloatMath.sanitize(max, fallback: 1.0)
        if hi <= lo { return 0.0 }
        FloatMath.clamp((FloatMath.sanitize(value, fallback: lo) - lo) / (hi - lo), lower: 0.0, upper: 1.0)
    }
}

/// Zero-allocation declarative signed integer text label (`TextInt(count, size: 13.0)`).
@discardableResult
pub fun TextInt(_ value: i64, size: f32 = 13.0) -> View {
    var buf = Span<u8>(stack: 24)
    let n: usize = ComponentFormat.signed64(value, &buf)
    TextBytes(buf, count: n).font(size: size)
}

/// Zero-allocation declarative percentage label (`0.0..1.0` formatted as `"0%".."100%"`).
@discardableResult
pub fun TextPercent(_ fraction: f32, size: f32 = 13.0) -> View {
    let clamped: f32 = FloatMath.clamp(FloatMath.sanitize(fraction, fallback: 0.0), lower: 0.0, upper: 1.0)
    let pct = FloatMath.roundToInt32(clamped * 100.0) as i64
    var buf = Span<u8>(stack: 24)
    let n: usize = ComponentFormat.signed64(pct, &buf)
    if n < buf.count {
        buf[n] = '%'
        return TextBytes(buf, count: n + 1).font(size: size)
    }
    TextBytes(buf, count: n).font(size: size)
}

/// Crisp Apple `0.5pt` hairline horizontal separator rule (`Divider()`).
@discardableResult
pub fun Divider(color: u32 = 0xFFFF_FF1E, thickness: f32 = 0.5) -> View {
    let h: f32 = FloatMath.clamp(FloatMath.sanitize(thickness, fallback: 0.5), lower: 0.5, upper: 16.0)
    HStack(spacing: 0.0) {}.frame(height: h).background(color)
}

/// Compact rounded pill badge (`Badge("Metal", tint: theme.accent)`).
@discardableResult
pub fun Badge(_ title: Str, tint: u32 = 0x0070_F3FF, textColor: u32 = 0xFFFF_FFFF, size: f32 = 11.5) -> View {
    Text(title)
        .font(size: size)
        .tracking(0.3)
        .alignment(.center)
        .foregroundColor(textColor)
        .padding(horizontal: 8.0, vertical: 3.0)
        .background(tint, cornerRadius: 9.0)
}

private fun resolveRoleFill(_ role: ControlButtonRole, _ theme: UITheme) -> u32
spec { effects no_alloc, no_recursion } {
    role == .destructive ? theme.destructive : (role == .armed ? theme.warning : theme.accent)
}
private fun resolveRoleHover(_ role: ControlButtonRole, _ theme: UITheme) -> u32
spec { effects no_alloc, no_recursion } {
    role == .destructive ? theme.destructiveHover : (role == .armed ? theme.warning : theme.accentHover)
}
private fun resolveRolePress(_ role: ControlButtonRole, _ theme: UITheme) -> u32
spec { effects no_alloc, no_recursion } {
    role == .destructive ? theme.destructivePress : (role == .armed ? theme.warning : theme.accentPress)
}
private fun resolveRoleInk(_ role: ControlButtonRole, _ theme: UITheme) -> u32
spec { effects no_alloc, no_recursion } {
    role == .destructive ? theme.destructiveText : (role == .armed ? theme.statusText : theme.accentText)
}

/// Unified Apple macOS 26 button (`28pt` height, `12x7` pad, `13pt` font, `6pt` radius) supporting
/// `.bordered`, `.borderedProminent`, `.borderless`, `.plain`, `.glass` & `.standard`/`.destructive`/`.armed`.
@discardableResult
pub fun AppleButton(
    _ title: Str,
    style: ControlButtonStyle = .bordered,
    role: ControlButtonRole = .standard,
    theme: UITheme = UITheme.dark(),
    size: f32 = 13.0,
    id: u32 = 0,
    disabled: bool = false,
    _ action: () -> void
) -> View {
    let raw: View = Button(title, id: id, disabled: disabled) { action() }.font(size: size).padding(horizontal: 12.0, vertical: 7.0).frame(height: 28.0)
    let fg: u32 = role == .standard ? theme.primaryText : resolveRoleFill(role, theme)
    var styled: View = raw
    switch style {
        case .borderedProminent {
            styled = raw.foregroundColor(resolveRoleInk(role, theme)).interactiveBackground(base: resolveRoleFill(role, theme), hover: resolveRoleHover(role, theme), press: resolveRolePress(role, theme), cornerRadius: 6.0).border(raw.isHovered ? theme.rimLightTop : theme.rimLightBottom, width: 1.0)
        }
        case .bordered {
            styled = raw.foregroundColor(fg).interactiveBackground(base: theme.secondary, hover: theme.secondaryHover, press: theme.secondaryPress, cornerRadius: 6.0).border(theme.cardBorder, width: 1.0)
        }
        case .borderless {
            styled = raw.foregroundColor(role == .standard ? theme.accent : resolveRoleFill(role, theme)).interactiveBackground(base: 0x0000_0000, hover: theme.secondaryHover, press: theme.secondaryPress, cornerRadius: 6.0)
        }
        case .plain { styled = raw.foregroundColor(fg) }
        case .glass {
            styled = raw.foregroundColor(fg).interactiveBackground(base: theme.elevated, hover: theme.secondaryHover, press: theme.secondaryPress, cornerRadius: 7.0).border(theme.rimLightTop, width: 1.0)
        }
    }
    disabled ? styled.opacity(0.5) : styled
}

/// Compatibility delegator (Wave 77 -> Wave 78 cleanup): delegates to `AppleButton(..., style: .borderedProminent)`.
@discardableResult
pub fun PrimaryButton(_ title: Str, theme: UITheme = UITheme.dark(), size: f32 = 13.0, id: u32 = 0, _ action: () -> void) -> View {
    AppleButton(title, style: .borderedProminent, role: .standard, theme: theme, size: size, id: id) { action() }
}

/// Compatibility delegator (Wave 77 -> Wave 78 cleanup): delegates to `AppleButton(..., style: .bordered)`.
@discardableResult
pub fun SecondaryButton(_ title: Str, theme: UITheme = UITheme.dark(), size: f32 = 13.0, id: u32 = 0, _ action: () -> void) -> View {
    AppleButton(title, style: .bordered, role: .standard, theme: theme, size: size, id: id) { action() }
}

/// Compatibility delegator (Wave 77 -> Wave 78 cleanup): delegates to `AppleButton(..., style: .borderedProminent, role: .destructive)`.
@discardableResult
pub fun DestructiveButton(_ title: Str, theme: UITheme = UITheme.dark(), size: f32 = 13.0, id: u32 = 0, _ action: () -> void) -> View {
    AppleButton(title, style: .borderedProminent, role: .destructive, theme: theme, size: size, id: id) { action() }
}

/// Compatibility delegator (Wave 77 -> Wave 78 cleanup): delegates to Apple-native prominent/bordered pill.
@discardableResult
pub fun TabButton(_ title: Str, selected: bool, theme: UITheme = UITheme.dark(), size: f32 = 13.0, id: u32 = 0, _ action: () -> void) -> View {
    AppleButton(title, style: selected ? .borderedProminent : .bordered, theme: theme, size: size, id: id) { action() }.flex(1.0)
}

/// Crisp Apple macOS 26 / Loom `6pt` rounded determinate `[0.0..1.0]` progress bar.
@discardableResult
pub fun ProgressBar(_ value: f32, tint: u32 = 0x0070_F3FF, track: u32 = 0x3A3A_3CFF, height: f32 = 6.0) -> View {
    let clamped: f32 = FloatMath.clamp(FloatMath.sanitize(value, fallback: 0.0), lower: 0.0, upper: 1.0)
    let barH: f32 = FloatMath.clamp(FloatMath.sanitize(height, fallback: 6.0), lower: 4.0, upper: 32.0)
    let rad: f32 = barH * 0.5
    HStack(spacing: 0.0) {
        if clamped > 0.001 { HStack(spacing: 0.0) {}.flex(clamped).background(tint, cornerRadius: rad) }
        if clamped < 0.999 { Spacer().flex(1.0 - clamped) }
    }
        .frame(height: barH)
        .background(track, cornerRadius: rad)
        .clipped(true)
}

/// Apple macOS 26 indeterminate activity `Spinner` (`phase` in `0.0..1.0`, `16-20pt` diameter).
@discardableResult
pub fun Spinner(phase: f32 = 0.25, size: f32 = 18.0, tint: u32 = 0x8E8E_93FF, track: u32 = 0x3A3A_3C55) -> View {
    let d: f32 = FloatMath.clamp(FloatMath.sanitize(size, fallback: 18.0), lower: 12.0, upper: 48.0)
    let frac: f32 = 0.25 + 0.55 * FloatMath.clamp(FloatMath.sanitize(phase, fallback: 0.25), lower: 0.0, upper: 1.0)
    CircularArc(frac, thickness: FloatMath.max(d * 0.14, 2.0), activeColor: tint, trackColor: track)
        .frame(width: d, height: d)
}

private fun toggleCapsuleSwitch(isOn: inout bool, differentiateWithoutColor: bool, theme: UITheme, id: u32) -> View {
    let trackBg: u32 = isOn ? theme.accent : theme.track
    let trackHover: u32 = isOn ? theme.accentHover : theme.secondaryHover
    let knobCol: u32 = (theme.isHighContrast && isOn && theme.isDark) ? 0x0000_00FF : 0xFFFF_FFFF
    ZStack {
        Button("", id: id) { isOn = !isOn }
            .frame(width: 40.0, height: 22.0)
            .interactiveBackground(base: trackBg, hover: trackHover, press: theme.accentPress, cornerRadius: 11.0)
            .border(theme.isHighContrast ? theme.cardBorder : theme.rimLightTop, width: theme.isHighContrast ? 1.5 : 0.75)
        HStack(spacing: 0.0, alignment: .center) {
            if isOn {
                if differentiateWithoutColor {
                    HStack(spacing: 0.0) {}.frame(width: 1.5, height: 8.0).background(theme.accentText, cornerRadius: 0.75).padding(horizontal: 6.0, vertical: 0.0)
                }
                Spacer()
                HStack(spacing: 0.0) {}.frame(width: 18.0, height: 18.0).background(knobCol, cornerRadius: 9.0).shadow(radius: 2.0)
            } else {
                HStack(spacing: 0.0) {}.frame(width: 18.0, height: 18.0).background(knobCol, cornerRadius: 9.0).shadow(radius: 2.0)
                Spacer()
                if differentiateWithoutColor {
                    HStack(spacing: 0.0) {}.frame(width: 6.0, height: 6.0).border(theme.secondaryText, width: 1.5).cornerRadius(3.0).padding(horizontal: 5.0, vertical: 0.0)
                }
            }
        }.padding(2.0).frame(width: 40.0, height: 22.0)
    }.frame(width: 40.0, height: 22.0)
}

private fun toggleCheckbox(_ label: Str, isOn: inout bool, theme: UITheme, id: u32) -> View {
    let boxBg: u32 = isOn ? theme.accent : theme.surface
    let boxHover: u32 = isOn ? theme.accentHover : theme.secondaryHover
    HStack(spacing: 8.0, alignment: .center) {
        Button(isOn ? "✓" : "", id: id) { isOn = !isOn }
            .font(size: 11.0)
            .frame(width: 16.0, height: 16.0)
            .foregroundColor(theme.accentText)
            .interactiveBackground(base: boxBg, hover: boxHover, press: theme.accentPress, cornerRadius: 4.0)
            .border(isOn ? theme.accent : theme.cardBorder, width: 1.0)
        Text(label).font(size: 13.0).foregroundColor(theme.primaryText)
        Spacer()
    }.frame(height: 28.0)
}

/// Apple-native `Toggle`: `40x22` sliding capsule switch + `18x18` circular white thumb (with `I`/`O` CVD glyphs)
/// OR `.checkbox` (`16x16` rounded macOS checkbox).
@discardableResult
pub fun Toggle(
    _ label: Str,
    isOn: inout bool,
    theme: UITheme = UITheme.dark(),
    id: u32 = 0,
    style: ControlToggleStyle = .capsuleSwitch,
    differentiateWithoutColor: bool = false
) -> View {
    if style == .checkbox { return toggleCheckbox(label, &isOn, theme: theme, id: id) }
    HStack(spacing: 12.0, alignment: .center) {
        Text(label).font(size: 13.0).foregroundColor(theme.primaryText)
        Spacer()
        toggleCapsuleSwitch(&isOn, differentiateWithoutColor: differentiateWithoutColor, theme: theme, id: id)
    }.frame(height: 28.0)
}

/// Interactive SwiftUI-style `Stepper` row (`StepperRow("Volume", inout level, min: 0, max: 10)`).
@discardableResult
pub fun StepperRow(
    _ label: Str, value: inout i64, min: i64 = 0, max: i64 = 100, step: i64 = 1, theme: UITheme = UITheme.dark()
) -> View {
    let safeStep: i64 = step > 0 ? step : 1
    HStack(spacing: 8.0, alignment: .center) {
        Text(label).font(size: 13.0).foregroundColor(theme.primaryText)
        Spacer()
        AppleButton("−", style: .bordered, theme: theme, size: 15.0) {
            let next: i64 = value -% safeStep
            value = next < min ? min : next
        }.padding(0.0).frame(width: 28.0, height: 24.0)
        TextInt(value, size: 13.0).alignment(.center).foregroundColor(theme.primaryText).frame(width: 36.0, height: 24.0)
        AppleButton("+", style: .bordered, theme: theme, size: 15.0) {
            let next: i64 = value +% safeStep
            value = next > max ? max : next
        }.padding(0.0).frame(width: 28.0, height: 24.0)
    }.frame(height: 28.0)
}

/// Real Apple macOS 26 draggable `Slider`: `4pt` rounded track + accent filled range + `18pt` circular white thumb
/// with interactive click/scrub segments (`baseId..baseId+10` when `baseId != 0`).
@discardableResult
pub fun Slider(
    value: inout f32,
    min: f32 = 0.0,
    max: f32 = 1.0,
    step: f32 = 0.0,
    theme: UITheme = UITheme.dark(),
    baseId: u32 = 0
) -> View {
    let lo: f32 = FloatMath.sanitize(min, fallback: 0.0)
    let hiRaw: f32 = FloatMath.sanitize(max, fallback: 1.0)
    let hi: f32 = hiRaw > lo ? hiRaw : (lo + 1.0)
    let frac: f32 = SliderMath.fraction(value, min: lo, max: hi)
    ZStack(alignment: .center) {
        HStack(spacing: 0.0, alignment: .center) {
            if frac > 0.001 { HStack(spacing: 0.0) {}.flex(frac).frame(height: 4.0).background(theme.accent, cornerRadius: 2.0) }
            if frac < 0.999 { Spacer().flex(1.0 - frac) }
        }.frame(height: 4.0).background(theme.track, cornerRadius: 2.0).clipped(true)
        HStack(spacing: 0.0, alignment: .center) {
            if frac > 0.001 { Spacer().flex(frac) }
            HStack(spacing: 0.0) {}
                .frame(width: 18.0, height: 18.0)
                .background(0xFFFF_FFFF, cornerRadius: 9.0)
                .border(theme.cardBorder, width: 1.0)
                .shadow(radius: 3.0)
            if frac < 0.999 { Spacer().flex(1.0 - frac) }
        }.frame(height: 20.0)
        if baseId != 0 {
            HStack(spacing: 0.0) {
                for s in 0..11 {
                    let segVal: f32 = SliderMath.valueForPosition(x: s as f32, trackX: 0.0, trackWidth: 10.0, min: lo, max: hi, step: step)
                    Button("", id: baseId +% (s as u32)) { value = segVal }.frame(height: 28.0).flex(1.0)
                }
            }.frame(height: 28.0)
        }
    }.frame(height: 28.0)
}

/// Compatibility delegator (Wave 77 -> Wave 78 cleanup): labeled Apple `Slider` + tabular percentage readout.
@discardableResult
pub fun SliderBar(_ label: Str, value: inout f32, step: f32 = 0.1, theme: UITheme = UITheme.dark(), baseId: u32 = 0) -> View {
    let cur: f32 = FloatMath.clamp(FloatMath.sanitize(value, fallback: 0.0), lower: 0.0, upper: 1.0)
    VStack(spacing: 4.0) {
        HStack(spacing: 8.0, alignment: .center) {
            Text(label).font(size: 13.0).foregroundColor(theme.primaryText)
            Spacer()
            TextPercent(cur, size: 12.0).foregroundColor(theme.secondaryText)
        }.frame(height: 20.0)
        Slider(&value, min: 0.0, max: 1.0, step: step, theme: theme, baseId: baseId)
    }
}

/// Apple inset-grouped `Section` container with header label, optional footer, and `10pt` radius.
@discardableResult
pub fun Section(
    _ title: Str, footer: Str = "", theme: UITheme = UITheme.dark(), spacing: f32 = 8.0, _ content: () -> void
) -> View {
    VStack(spacing: 6.0) {
        Text(title).font(size: 11.5).tracking(0.5).foregroundColor(theme.mutedText)
        VStack(spacing: spacing) { content() }
            .padding(horizontal: 14.0, vertical: 10.0)
            .background(theme.surface, cornerRadius: 10.0)
            .border(theme.cardBorder, width: 1.0)
        if unsafe { *(footer as *u8) } != 0 {
            Text(footer).font(size: 11.0).foregroundColor(theme.mutedText)
        }
    }
}

/// Compact KPI stat card tile (`StatCard("FPS", value: 120, tint: theme.success)`).
@discardableResult
pub fun StatCard(_ title: Str, value: i64, tint: u32 = 0x0070_F3FF, theme: UITheme = UITheme.dark()) -> View {
    VStack(spacing: 4.0) {
        Text(title).font(size: 11.5).tracking(0.5).foregroundColor(theme.mutedText)
        TextInt(value, size: 26.0).tracking(-0.4).foregroundColor(tint)
    }
        .padding(12.0)
        .background(theme.elevated, cornerRadius: 10.0)
        .border(theme.cardBorder, width: 1.0)
}

/// Deterministic Z-ordered modal overlay sheet (zero SwiftUI presentation races).
pub fun Sheet(isPresented: bool, title: Str, theme: UITheme = UITheme.dark(), onDismiss: () -> void, _ content: () -> void) {
    if !isPresented { return }
    ZStack(alignment: .center) {
        HStack(spacing: 0.0) {}.background(theme.scrim)
        VStack(spacing: 12.0) {
            HStack(spacing: 8.0, alignment: .center) {
                Text(title).font(size: 16.0).foregroundColor(theme.primaryText)
                Spacer()
                AppleButton("Done", style: .bordered, theme: theme) { onDismiss() }
            }.frame(height: 30.0)
            Divider(color: theme.separator)
            VStack(spacing: 8.0) { content() }
        }
            .padding(16.0)
            .frame(width: 340.0)
            .background(theme.surface, cornerRadius: 14.0)
            .border(theme.cardBorder, width: 1.0)
            .shadow(radius: 22.0)
    }
}

suite "al.std.ui.controls.components Apple macOS 26 native kit" {
    test "AppleButton, 40x22 Toggle + checkbox, draggable Slider, 6pt ProgressBar, Spinner & Section dispatch cleanly" {
        let scene = UIScene(capacity: 256)
        let dl = DisplayList(capacity: 512)
        defer { scene.release()
            dl.release() }
        let theme = UITheme.dark()
        var darkOn = true
        var dryRun = false
        var count: i64 = 5
        var load: f32 = 0.5
        let n1: u32 = renderScene(scene) {
            VStack(spacing: 10.0) {
                Section("CONTROLS", footer: "Apple macOS 26 defaults", theme: theme) {
                    Toggle("Dark Mode", &darkOn, theme: theme, id: 401, differentiateWithoutColor: true)
                    Divider(color: theme.separator)
                    Toggle("Dry Run", &dryRun, theme: theme, id: 402, style: .checkbox)
                    StepperRow("Count", &count, min: 0, max: 20, theme: theme)
                    Slider(&load, min: 0.0, max: 1.0, step: 0.1, theme: theme, baseId: 420)
                }
                HStack(spacing: 8.0) {
                    AppleButton("Save", style: .borderedProminent, theme: theme) {}
                    AppleButton("Arm", style: .borderedProminent, role: .armed, theme: theme) {}
                    ProgressBar(load, tint: theme.accent, track: theme.track).flex(1.0)
                    Spinner(phase: 0.4, tint: theme.mutedText)
                }
            }.padding(12.0)
        }
        let laid: u32 = UISceneEngine.layout(scene, size: Size(width: 480.0, height: 420.0))
        let drawn: u32 = UISceneEngine.paint(scene, dl, size: Size(width: 480.0, height: 420.0))
        scene.setInteraction(hoveredID: 401, pressedID: 0, triggeredID: 401)
        _ = renderScene(scene) { Toggle("Dark Mode", &darkOn, theme: theme, id: 401) }
        scene.setInteraction(hoveredID: 428, pressedID: 0, triggeredID: 428)
        _ = renderScene(scene) { Slider(&load, min: 0.0, max: 1.0, step: 0.1, theme: theme, baseId: 420) }
        expect(n1 > 20 && laid == n1 && drawn > 5 && !darkOn)
        expect(load > 0.75 && load < 0.85)
    }
}
