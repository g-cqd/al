/// High-level SwiftUI-grade declarative UI component library (`al.std.ui.controls.components`).
///
/// Built purely on `al.std.ui.{dsl,view,arena,theme}` with zero manual pixel math, zero per-frame
/// heap allocations, crisp Apple HIG SF Pro typography (`.font(size:)`), automatic dark/light
/// `UITheme` support, and `NaN`/overflow hardening:
/// - `TextInt`, `TextPercent` (zero-alloc numeric labels)
/// - `Divider`, `Badge`, `StatCard`
/// - `PrimaryButton`, `SecondaryButton`, `DestructiveButton`, `TabButton`
/// - `Toggle`, `ProgressBar`, `StepperRow`, `SliderBar`
/// - `Section`, `Sheet` (deterministic Z-ordered modal overlay)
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

/// Internal zero-allocation numeric formatting helpers for declarative UI components.
pub struct ComponentFormat: Sendable {
    /// Formats signed 64-bit integer `value` into `out` (`>= 24` bytes) safely (handles `i64.min`).
    pub static fun signed64(_ value: i64, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if out.count < 24 {
            return 0
        }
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
            for mag > 0 && n < 20 limit 22 {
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

/// Zero-allocation declarative signed integer text label (`TextInt(count, size: 28.0)`).
pub fun TextInt(_ value: i64, size: f32 = 16.0) -> View {
    var buf = Span<u8>(stack: 24)
    let n: usize = ComponentFormat.signed64(value, &buf)
    TextBytes(buf, count: n).font(size: size)
}

/// Zero-allocation declarative percentage label (`0.0..1.0` formatted as `"0%".."100%"`).
pub fun TextPercent(_ fraction: f32, size: f32 = 14.0) -> View {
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

/// Hairline horizontal separator rule (`Divider()`).
pub fun Divider(color: u32 = 0xFFFF_FF1E, thickness: f32 = 1.0) -> View {
    let h: f32 = FloatMath.clamp(FloatMath.sanitize(thickness, fallback: 1.0), lower: 1.0, upper: 16.0)
    HStack(spacing: 0.0) {}.frame(height: h).background(color)
}

/// Compact rounded pill badge (`Badge("Metal", tint: theme.accent)`).
pub fun Badge(_ title: Str, tint: u32 = 0x0A84_FFFF, textColor: u32 = 0xFFFF_FFFF, size: f32 = 12.0) -> View {
    Text(title)
        .font(size: size)
        .tracking(0.3)
        .alignment(.center)
        .foregroundColor(textColor)
        .padding(horizontal: 10.0, vertical: 5.0)
        .background(tint, cornerRadius: 10.0)
}

/// Primary accent-filled interactive button (`PrimaryButton("Save") { ... }`).
pub fun PrimaryButton(
    _ title: Str,
    theme: UITheme = UITheme.dark(),
    size: f32 = 15.0,
    id: u32 = 0,
    _ action: () -> void
) -> View {
    let btn: View = Button(title, id: id) { action() }
        .font(size: size)
        .padding(horizontal: 14.0, vertical: 10.0)
        .foregroundColor(theme.accentText)
        .interactiveBackground(
        base: theme.accent, hover: theme.accentHover, press: theme.accentPress, cornerRadius: 12.0
    )
    btn.border(btn.isHovered() ? 0xFFFF_FF55 : 0xFFFF_FF20, width: 1.0)
}

/// Secondary neutral interactive button (`SecondaryButton("Cancel") { ... }`).
pub fun SecondaryButton(
    _ title: Str,
    theme: UITheme = UITheme.dark(),
    size: f32 = 15.0,
    id: u32 = 0,
    _ action: () -> void
) -> View {
    let btn: View = Button(title, id: id) { action() }
        .font(size: size)
        .padding(horizontal: 14.0, vertical: 10.0)
        .foregroundColor(theme.primaryText)
        .interactiveBackground(
        base: theme.secondary, hover: theme.secondaryHover, press: theme.secondaryPress, cornerRadius: 12.0
    )
    btn.border(theme.cardBorder, width: 1.0)
}

/// Destructive red interactive button (`DestructiveButton("Reset") { ... }`).
pub fun DestructiveButton(
    _ title: Str,
    theme: UITheme = UITheme.dark(),
    size: f32 = 15.0,
    id: u32 = 0,
    _ action: () -> void
) -> View {
    let btn: View = Button(title, id: id) { action() }
        .font(size: size)
        .padding(horizontal: 14.0, vertical: 10.0)
        .foregroundColor(theme.accentText)
        .interactiveBackground(
        base: theme.destructive,
        hover: theme.destructiveHover,
        press: theme.destructivePress,
        cornerRadius: 12.0
    )
    btn.border(btn.isHovered() ? 0xFFFF_FF44 : 0xFFFF_FF18, width: 1.0)
}

/// Segmented control / tab pill button (`TabButton("Overview", selected: tab == 0) { tab = 0 }`).
pub fun TabButton(
    _ title: Str,
    selected: bool,
    theme: UITheme = UITheme.dark(),
    size: f32 = 14.0,
    id: u32 = 0,
    _ action: () -> void
) -> View {
    let btn: View = Button(title, id: id) { action() }
        .font(size: size)
        .frame(width: 0.0, height: 34.0)
        .flex(1.0)
    let styled: View = selected
    ? btn.background(theme.accent, cornerRadius: 10.0).foregroundColor(theme.accentText)
    : btn.foregroundColor(theme.primaryText).interactiveBackground(
        base: theme.secondary, hover: theme.secondaryHover, press: theme.secondaryPress, cornerRadius: 10.0
    )
    styled.border(selected ? 0xFFFF_FF44 : theme.cardBorder, width: 1.0)
}

/// Determinate `[0.0..1.0]` rounded progress bar (`ProgressBar(progress, tint: theme.accent)`).
pub fun ProgressBar(_ value: f32, tint: u32 = 0x0A84_FFFF, track: u32 = 0x2E34_48FF, height: f32 = 10.0) -> View {
    let clamped: f32 = FloatMath.clamp(FloatMath.sanitize(value, fallback: 0.0), lower: 0.0, upper: 1.0)
    let barH: f32 = FloatMath.clamp(FloatMath.sanitize(height, fallback: 10.0), lower: 4.0, upper: 48.0)
    let rad: f32 = barH * 0.5
    HStack(spacing: 0.0) {
        if clamped > 0.001 {
            HStack(spacing: 0.0) {}.flex(clamped).background(tint, cornerRadius: rad)
        }
        if clamped < 0.999 {
            Spacer().flex(1.0 - clamped)
        }
    }
        .frame(height: barH)
        .background(track, cornerRadius: rad)
        .clipped(true)
}

/// Interactive SwiftUI-style labeled switch row (`Toggle("Dark Mode", inout darkMode)`).
pub fun Toggle(_ label: Str, isOn: inout bool, theme: UITheme = UITheme.dark(), id: u32 = 0) -> View {
    let pillBase: u32 = isOn ? theme.success : theme.track
    let pillHover: u32 = isOn ? theme.success : theme.secondaryHover
    let pillText: Str = isOn ? "ON" : "OFF"
    let pillFg: u32 = isOn ? theme.accentText : theme.secondaryText
    HStack(spacing: 12.0, alignment: .center) {
        Text(label).font(size: 15.0).foregroundColor(theme.primaryText)
        Spacer()
        Button(pillText, id: id) { isOn = !isOn }
            .font(size: 12.0)
            .tracking(0.4)
            .frame(width: 60.0, height: 30.0)
            .foregroundColor(pillFg)
            .interactiveBackground(base: pillBase, hover: pillHover, press: theme.accentPress, cornerRadius: 15.0)
            .border(theme.cardBorder, width: 1.0)
    }.frame(height: 36.0)
}

/// Interactive SwiftUI-style `Stepper` row (`StepperRow("Volume", inout level, min: 0, max: 10)`).
pub fun StepperRow(
    _ label: Str,
    value: inout i64,
    min: i64 = 0,
    max: i64 = 100,
    step: i64 = 1,
    theme: UITheme = UITheme.dark()
) -> View {
    let safeStep: i64 = step > 0 ? step : 1
    HStack(spacing: 10.0, alignment: .center) {
        Text(label).font(size: 15.0).foregroundColor(theme.primaryText)
        Spacer()
        SecondaryButton("−", theme: theme, size: 18.0) {
            let next: i64 = value -% safeStep
            value = next < min ? min : next
        }.padding(0.0).frame(width: 36.0, height: 32.0)
        TextInt(value, size: 16.0)
            .alignment(.center)
            .foregroundColor(theme.primaryText)
            .frame(width: 44.0, height: 32.0)
        SecondaryButton("+", theme: theme, size: 18.0) {
            let next: i64 = value +% safeStep
            value = next > max ? max : next
        }.padding(0.0).frame(width: 36.0, height: 32.0)
    }.frame(height: 36.0)
}

/// Interactive `[0.0..1.0]` slider bar with live percentage readout and step controls.
pub fun SliderBar(_ label: Str, value: inout f32, step: f32 = 0.1, theme: UITheme = UITheme.dark()) -> View {
    let cur: f32 = FloatMath.clamp(FloatMath.sanitize(value, fallback: 0.0), lower: 0.0, upper: 1.0)
    let safeStep: f32 = FloatMath.clamp(FloatMath.sanitize(step, fallback: 0.1), lower: 0.01, upper: 0.5)
    VStack(spacing: 8.0) {
        HStack(spacing: 8.0, alignment: .center) {
            Text(label).font(size: 15.0).foregroundColor(theme.primaryText)
            Spacer()
            TextPercent(cur, size: 14.0).foregroundColor(theme.secondaryText)
            SecondaryButton("−", theme: theme, size: 16.0) {
                value = FloatMath.clamp(cur - safeStep, lower: 0.0, upper: 1.0)
            }.padding(0.0).frame(width: 30.0, height: 26.0)
            SecondaryButton("+", theme: theme, size: 16.0) {
                value = FloatMath.clamp(cur + safeStep, lower: 0.0, upper: 1.0)
            }.padding(0.0).frame(width: 30.0, height: 26.0)
        }.frame(height: 28.0)
        ProgressBar(cur, tint: theme.accent, track: theme.track, height: 10.0)
    }
}

/// SwiftUI-style grouped settings card with header label (`Section("WORKLOAD", theme: t) { ... }`).
pub fun Section(_ title: Str, theme: UITheme = UITheme.dark(), spacing: f32 = 10.0, _ content: () -> void) -> View {
    VStack(spacing: 8.0) {
        Text(title).font(size: 12.0).tracking(0.6).foregroundColor(theme.mutedText)
        VStack(spacing: spacing) { content() }
            .padding(14.0)
            .background(theme.surface, cornerRadius: 16.0)
            .border(theme.cardBorder, width: 1.0)
            .shadow(radius: 12.0)
    }
}

/// Compact KPI stat card tile (`StatCard("FPS", value: 120, tint: theme.success)`).
pub fun StatCard(_ title: Str, value: i64, tint: u32 = 0x0A84_FFFF, theme: UITheme = UITheme.dark()) -> View {
    VStack(spacing: 6.0) {
        Text(title).font(size: 12.0).tracking(0.6).foregroundColor(theme.mutedText)
        TextInt(value, size: 32.0).tracking(-0.5).foregroundColor(tint)
    }
        .padding(14.0)
        .background(theme.elevated, cornerRadius: 14.0)
        .border(theme.cardBorder, width: 1.0)
}

/// Deterministic Z-ordered modal overlay sheet (zero SwiftUI presentation races).
pub fun Sheet(
    isPresented: bool,
    title: Str,
    theme: UITheme = UITheme.dark(),
    onDismiss: () -> void,
    _ content: () -> void
) {
    if !isPresented {
        return
    }
    ZStack(alignment: .center) {
        HStack(spacing: 0.0) {}.background(theme.scrim)
        VStack(spacing: 14.0) {
            HStack(spacing: 8.0, alignment: .center) {
                Text(title).font(size: 18.0).foregroundColor(theme.primaryText)
                Spacer()
                SecondaryButton("Done", theme: theme, size: 13.0) { onDismiss() }
                    .padding(0.0)
                    .frame(width: 72.0, height: 30.0)
            }.frame(height: 34.0)
            Divider(color: theme.separator)
            VStack(spacing: 10.0) { content() }
        }
            .padding(18.0)
            .frame(width: 340.0)
            .background(theme.surface, cornerRadius: 20.0)
            .border(theme.cardBorder, width: 1.25)
            .shadow(radius: 24.0)
    }
}

suite "al.std.ui.controls.components SwiftUI-grade declarative kit" {
    test "Toggle, ProgressBar, Stepper, Slider, Section, Sheet, and TextInt build, lay out, and dispatch clicks" {
        let scene = UIScene(capacity: 256)
        let dl = DisplayList(capacity: 512)
        let theme = UITheme.dark()
        var darkOn = true
        var count: i64 = 5
        var progress: f32 = 0.5
        var showSheet = false
        let n1: u32 = renderScene(scene) {
            ZStack {
                VStack(spacing: 12.0) {
                    Section("CONTROLS", theme: theme) {
                        Toggle("Dark Mode", &darkOn, theme: theme, id: 401)
                        Divider(color: theme.separator)
                        StepperRow("Count", &count, min: 0, max: 20, theme: theme)
                        SliderBar("Load", &progress, theme: theme)
                    }
                    HStack(spacing: 10.0) {
                        StatCard("ITEMS", value: count, tint: theme.accent, theme: theme).flex(1.0)
                        Badge("READY", tint: theme.success)
                    }
                }.padding(16.0)
                Sheet(isPresented: showSheet, title: "Info", theme: theme, onDismiss: { showSheet = false }) {
                    Text("Modal body").font(size: 14.0)
                }
            }
        }
        let laid: u32 = UISceneEngine.layout(scene, size: Size(width: 480.0, height: 420.0))
        let drawn: u32 = UISceneEngine.paint(scene, dl, size: Size(width: 480.0, height: 420.0))
        scene.setInteraction(hoveredID: 401, pressedID: 0, triggeredID: 401)
        let _n2: u32 = renderScene(scene) { Toggle("Dark Mode", &darkOn, theme: theme, id: 401) }
        expect(n1 > 15)
        expect(laid == n1)
        expect(drawn > 5)
        expect(!darkOn)
    }
}
