/// SwiftUI+ productivity widgets (`al.std.ui.controls.widgets`): `DisclosureGroup`, `SegmentedPicker`,
/// `Chip`, `KeyBadge`, `Toast`, `CommandPalette`, `CodeBlock`, and `MetricBar`.
///
/// Built purely on `al.std.ui.{dsl,view,theme,components,controls,text_field}` with zero heap
/// allocations per frame, crisp SF Pro HIG sizing, and `NaN` hardening.
///
/// ```al
/// let scene = UIScene(capacity: 64)
/// defer { scene.release() }
/// let theme = UITheme.dark()
/// let n: u32 = renderScene(scene) { Badge("New", tint: theme.accent) }
/// n >= 1
/// ```
proven mod al.std.ui.controls.widgets

use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.controls.components
use al.std.ui.controls.controls
use al.std.ui.controls.text_field
use al.std.ui.core.arena
use al.std.ui.core.paint
use al.std.ui.core.theme
use al.std.ui.dsl.dsl
use al.std.ui.dsl.view

/// Compact keyboard shortcut keycap pill (`KeyBadge("Cmd+K", theme: theme)`).
pub fun KeyBadge(_ shortcut: Str, theme: UITheme = UITheme.dark()) -> View {
    Text(shortcut)
        .font(size: 11.0)
        .tracking(0.3)
        .alignment(.center)
        .foregroundColor(theme.secondaryText)
        .padding(horizontal: 7.0, vertical: 3.0)
        .background(theme.elevated, cornerRadius: 6.0)
        .border(theme.cardBorder, width: 1.0)
}

/// Interactive selectable filter chip / tag pill (`Chip("Metal", selected: tag == 1, theme: t) { ... }`).
pub fun Chip(
    _ label: Str,
    selected: bool,
    tint: u32 = 0x0A84_FFFF,
    theme: UITheme = UITheme.dark(),
    id: u32 = 0,
    _ action: () -> void
) -> View {
    let btn: View = Button(label, id: id) { action() }
        .font(size: 13.0)
        .padding(horizontal: 12.0, vertical: 6.0)
    let styled: View = selected
    ? btn.background(tint, cornerRadius: 14.0).foregroundColor(theme.accentText)
    : btn.foregroundColor(theme.primaryText).interactiveBackground(
        base: theme.elevated, hover: theme.secondaryHover, press: theme.secondaryPress, cornerRadius: 14.0
    )
    styled.border(selected ? 0xFFFF_FF44 : theme.cardBorder, width: 1.0)
}

/// Collapsible SwiftUI `DisclosureGroup` accordion (`DisclosureGroup("Details", inout open, theme: t) { ... }`).
pub fun DisclosureGroup(
    _ title: Str,
    isExpanded: inout bool,
    theme: UITheme = UITheme.dark(),
    id: u32 = 0,
    _ content: () -> void
) -> View {
    let chevron: Str = isExpanded ? "▾" : "▸"
    VStack(spacing: 8.0) {
        ZStack {
            Button("", id: id) { isExpanded = !isExpanded }
                .frame(height: 34.0)
                .interactiveBackground(
                base: theme.elevated, hover: theme.secondaryHover, press: theme.secondaryPress, cornerRadius: 10.0
            )
                .border(theme.cardBorder, width: 1.0)
            HStack(spacing: 8.0, alignment: .center) {
                Text(chevron).font(size: 14.0).foregroundColor(theme.mutedText)
                Text(title).font(size: 14.0).foregroundColor(theme.primaryText)
                Spacer()
                Text(isExpanded ? "Hide" : "Show").font(size: 12.0).foregroundColor(theme.mutedText)
            }.padding(horizontal: 12.0, vertical: 0.0)
        }.frame(height: 34.0)
        if isExpanded {
            VStack(spacing: 8.0) { content() }
                .padding(12.0)
                .background(theme.surface, cornerRadius: 12.0)
                .border(theme.cardBorder, width: 1.0)
        }
    }
}

/// Grouped 3-way macOS `SegmentedPicker` pill control backed by canonical Apple-native `SegmentedControl`.
pub fun SegmentedPicker(
    _ label0: Str,
    _ label1: Str,
    _ label2: Str,
    selected: inout i32,
    theme: UITheme = UITheme.dark()
) -> View {
    let selFill: u32 = theme.isHighContrast ? theme.accent : theme.elevated
    let selInk: u32 = theme.isHighContrast ? theme.accentText : theme.primaryText
    HStack(spacing: 2.0, alignment: .center) {
        AppleButton(label0, style: selected == 0 ? .borderedProminent : .borderless, theme: theme, size: 13.0) { selected = 0 }
            .foregroundColor(selected == 0 ? selInk : theme.secondaryText)
            .background(selected == 0 ? selFill : 0x0000_0000, cornerRadius: 5.0)
            .flex(1.0)
        AppleButton(label1, style: selected == 1 ? .borderedProminent : .borderless, theme: theme, size: 13.0) { selected = 1 }
            .foregroundColor(selected == 1 ? selInk : theme.secondaryText)
            .background(selected == 1 ? selFill : 0x0000_0000, cornerRadius: 5.0)
            .flex(1.0)
        AppleButton(label2, style: selected == 2 ? .borderedProminent : .borderless, theme: theme, size: 13.0) { selected = 2 }
            .foregroundColor(selected == 2 ? selInk : theme.secondaryText)
            .background(selected == 2 ? selFill : 0x0000_0000, cornerRadius: 5.0)
            .flex(1.0)
    }
        .padding(2.0)
        .frame(height: 28.0)
        .background(theme.secondary, cornerRadius: 7.0)
        .border(theme.cardBorder, width: 1.0)
}

/// Hardware-accelerated anti-aliased SDF circular progress gauge with centered percentage & caption.
pub fun CircularGauge(
    _ fraction: f32,
    label: Str,
    tint: u32 = 0x0A84_FFFF,
    theme: UITheme = UITheme.dark(),
    size: f32 = 88.0,
    thickness: f32 = 8.0
) -> View {
    let dim: f32 = FloatMath.clamp(FloatMath.sanitize(size, fallback: 88.0), lower: 44.0, upper: 240.0)
    let clamped: f32 = FloatMath.clamp(FloatMath.sanitize(fraction, fallback: 0.0), lower: 0.0, upper: 1.0)
    VStack(spacing: 6.0, alignment: .center) {
        ZStack {
            CircularArc(clamped, thickness: thickness, activeColor: tint, trackColor: theme.track)
                .frame(width: dim, height: dim)
            TextPercent(clamped, size: dim * 0.22)
                .alignment(.center)
                .foregroundColor(theme.primaryText)
        }.frame(width: dim, height: dim)
        Text(label).font(size: 12.0).alignment(.center).foregroundColor(theme.mutedText)
    }
}

/// Labeled horizontal metric gauge bar (`MetricBar("Frame Budget", fraction: 0.32, detail: "0.4 ms")`).
pub fun MetricBar(
    _ label: Str,
    fraction: f32,
    detail: Str,
    tint: u32 = 0x30D1_58FF,
    theme: UITheme = UITheme.dark()
) -> View {
    let clamped: f32 = FloatMath.clamp(FloatMath.sanitize(fraction, fallback: 0.0), lower: 0.0, upper: 1.0)
    VStack(spacing: 5.0) {
        HStack(spacing: 8.0, alignment: .center) {
            Text(label).font(size: 13.0).foregroundColor(theme.primaryText)
            Spacer()
            Text(detail).font(size: 12.0).foregroundColor(theme.mutedText)
        }.frame(height: 20.0)
        ProgressBar(clamped, tint: tint, track: theme.track, height: 8.0)
    }
}

/// Syntax-framed 3-line code snippet card (`CodeBlock("main.al", l0, l1, l2, theme: t)`).
pub fun CodeBlock(
    _ title: Str,
    _ line0: Str,
    _ line1: Str,
    _ line2: Str,
    theme: UITheme = UITheme.dark()
) -> View {
    VStack(spacing: 6.0) {
        HStack(spacing: 8.0, alignment: .center) {
            Text(title).font(size: 11.0).tracking(0.5).foregroundColor(theme.mutedText)
            Spacer()
            Badge("al", tint: theme.accent, size: 10.0)
        }.frame(height: 22.0)
        Divider(color: theme.separator)
        VStack(spacing: 4.0) {
            Text(line0).font(size: 12.0).foregroundColor(theme.primaryText)
            Text(line1).font(size: 12.0).foregroundColor(theme.secondaryText)
            Text(line2).font(size: 12.0).foregroundColor(theme.secondaryText)
        }
    }
        .padding(12.0)
        .background(theme.elevated, cornerRadius: 12.0)
        .border(theme.cardBorder, width: 1.0)
}

/// Non-blocking floating bottom toast banner (`Toast(isPresented:, message:, tint:, onDismiss:)`).
pub fun Toast(
    isPresented: bool,
    message: Str,
    tint: u32 = 0x30D1_58FF,
    theme: UITheme = UITheme.dark(),
    onDismiss: () -> void
) {
    if !isPresented {
        return
    }
    VStack(spacing: 0.0) {
        Spacer()
        HStack(spacing: 0.0) {
            Spacer()
            HStack(spacing: 10.0, alignment: .center) {
                HStack(spacing: 0.0) {}.frame(width: 6.0, height: 22.0).background(tint, cornerRadius: 3.0)
                Text(message).font(size: 13.0).foregroundColor(theme.primaryText)
                AppleButton("OK", style: .bordered, theme: theme, size: 12.0) { onDismiss() }
                    .padding(0.0)
                    .frame(width: 44.0, height: 24.0)
            }
                .padding(horizontal: 14.0, vertical: 8.0)
                .background(theme.surface, cornerRadius: 14.0)
                .border(tint, width: 1.25)
                .shadow(radius: 20.0)
            Spacer()
        }.padding(horizontal: 16.0, vertical: 16.0)
    }
}

/// Zed/Spotlight-style `Cmd+K` Command Palette overlay with live `TextField` filter and action list.
pub fun CommandPalette(
    isPresented: bool,
    query: TextBuffer,
    fieldID: u32 = 799,
    theme: UITheme = UITheme.dark(),
    onDismiss: () -> void,
    _ results: () -> void
) {
    if !isPresented {
        return
    }
    ZStack(alignment: .center) {
        HStack(spacing: 0.0) {}.background(theme.scrim)
        VStack(spacing: 10.0) {
            HStack(spacing: 8.0, alignment: .center) {
                Text("Command Palette").font(size: 15.0).foregroundColor(theme.primaryText)
                Spacer()
                KeyBadge("Esc", theme: theme)
                AppleButton("Close", style: .bordered, theme: theme, size: 12.0) { onDismiss() }
                    .padding(0.0)
                    .frame(width: 58.0, height: 26.0)
            }.frame(height: 28.0)
            TextField("Type a command...", query, id: fieldID, theme: theme)
            Divider(color: theme.separator)
            VStack(spacing: 6.0) { results() }
        }
            .padding(16.0)
            .frame(width: 420.0)
            .background(theme.surface, cornerRadius: 18.0)
            .border(theme.accent, width: 1.25)
            .shadow(radius: 28.0)
    }
}

suite "al.std.ui.controls.widgets DisclosureGroup, SegmentedPicker, Chip, Toast, and CommandPalette" {
    test "widgets render, lay out, toggle DisclosureGroup, and present CommandPalette cleanly" {
        let scene = UIScene(capacity: 256)
        let dl = DisplayList(capacity: 512)
        let query = TextBuffer(capacity: 64)
        let theme = UITheme.dark()
        var open = false
        var seg: i32 = 1
        var toastOn = true
        var paletteOn = true
        scene.setInteraction(hoveredID: 601, pressedID: 0, triggeredID: 601)
        let n: u32 = renderScene(scene) {
            ZStack {
                VStack(spacing: 10.0) {
                    SegmentedPicker("All", "GPU", "Text", &seg, theme: theme)
                    HStack(spacing: 6.0) {
                        Chip("Metal", selected: true, theme: theme) {}
                        KeyBadge("Cmd+K", theme: theme)
                    }
                    DisclosureGroup("Inspector", &open, theme: theme, id: 601) {
                        MetricBar("Frame", fraction: 0.25, detail: "0.4 ms", theme: theme)
                    }
                    CodeBlock("app.al", "UIApp.run(title: \"App\") {", "  Text(\"Hello\")", "}", theme: theme)
                }.padding(12.0)
                Toast(isPresented: toastOn, message: "Saved", theme: theme, onDismiss: { toastOn = false })
                CommandPalette(isPresented: paletteOn, query: query, theme: theme, onDismiss: { paletteOn = false }) {
                    ListRow("Toggle Dark Mode", theme: theme) {}
                }
            }
        }
        let laid: u32 = UISceneEngine.layout(scene, size: Size(width: 600.0, height: 480.0))
        let drawn: u32 = UISceneEngine.paint(scene, dl, size: Size(width: 600.0, height: 480.0))
        expect(open)
        expect(n > 20)
        expect(laid == n)
        expect(drawn > 10)
    }
}
