/// Apple macOS 26 Overlays & Productivity Widgets (`al.std.ui.controls.widgets` — `BSOTA-57 W79-B`).
///
/// Dieter Rams × Apple macOS 26 elevated glass/material overlays & widgets with zero per-frame
/// allocations: `Popover`, `Toast`, `CommandPalette`, `DisclosureGroup`, `SegmentedPicker`,
/// `Chip`, `KeyBadge`, `CircularGauge`, `MetricBar`, and `CodeBlock`.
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

/// Compact macOS keyboard shortcut keycap pill (`KeyBadge("Cmd+K", theme: theme)`).
@discardableResult
pub fun KeyBadge(_ shortcut: Str, theme: UITheme = UITheme.dark()) -> View {
    Text(shortcut)
        .font(size: TypographyScale.caption)
        .tracking(0.3)
        .alignment(.center)
        .foregroundColor(theme.secondaryText)
        .padding(horizontal: 6.0, vertical: 2.0)
        .background(theme.elevated, cornerRadius: 5.0)
        .border(theme.cardBorder, width: 1.0)
}

/// Interactive selectable filter chip / tag pill (`Chip("Metal", selected: tag == 1, theme: t) { ... }`).
@discardableResult
pub fun Chip(
    _ label: Str,
    selected: bool,
    tint: u32 = 0x0070_F3FF,
    theme: UITheme = UITheme.dark(),
    id: u32 = 0,
    _ action: () -> void
) -> View {
    let btn: View = Button(label, id: id) { action() }
        .font(size: TypographyScale.callout)
        .padding(horizontal: 11.0, vertical: 5.0)
        .frame(height: 26.0)
    let styled: View = selected
        ? btn.background(tint, cornerRadius: 13.0).foregroundColor(theme.accentText)
        : btn.foregroundColor(theme.primaryText).interactiveBackground(
            base: theme.elevated, hover: theme.secondaryHover, press: theme.secondaryPress, cornerRadius: 13.0
        )
    styled.border(selected ? theme.rimLightTop : theme.cardBorder, width: 1.0)
}

/// Collapsible Apple macOS 26 `DisclosureGroup` accordion (`DisclosureGroup("Details", &open, theme: t) { ... }`).
@discardableResult
pub fun DisclosureGroup(
    _ title: Str,
    isExpanded: inout bool,
    theme: UITheme = UITheme.dark(),
    id: u32 = 0,
    _ content: () -> void
) -> View {
    let chevron: Str = isExpanded ? "▾" : "▸"
    VStack(spacing: 6.0) {
        ZStack {
            Button("", id: id) { isExpanded = !isExpanded }
                .frame(height: 28.0)
                .interactiveBackground(base: theme.elevated, hover: theme.secondaryHover, press: theme.secondaryPress, cornerRadius: 7.0)
                .border(theme.isHighContrast ? theme.cardBorder : theme.rimLightTop, width: 1.0)
            HStack(spacing: 8.0, alignment: .center) {
                Text(chevron).font(size: TypographyScale.callout).foregroundColor(theme.mutedText)
                Text(title).font(size: TypographyScale.callout).foregroundColor(theme.primaryText)
                Spacer()
                Text(isExpanded ? "Hide" : "Show").font(size: TypographyScale.subheadline).foregroundColor(theme.mutedText)
            }.padding(horizontal: 10.0, vertical: 0.0)
        }.frame(height: 28.0)
        if isExpanded {
            VStack(spacing: 8.0) { content() }
                .padding(horizontal: 12.0, vertical: 10.0)
                .background(theme.surface, cornerRadius: 10.0)
                .border(theme.cardBorder, width: 1.0)
        }
    }
}

/// Grouped 3-way macOS `SegmentedPicker` pill control with Apple-native elevated selection thumb.
@discardableResult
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
        AppleButton(label0, style: selected == 0 ? .borderedProminent : .borderless, theme: theme, size: TypographyScale.callout) { selected = 0 }
            .foregroundColor(selected == 0 ? selInk : theme.secondaryText)
            .background(selected == 0 ? selFill : 0x0000_0000, cornerRadius: 5.0)
            .flex(1.0)
        AppleButton(label1, style: selected == 1 ? .borderedProminent : .borderless, theme: theme, size: TypographyScale.callout) { selected = 1 }
            .foregroundColor(selected == 1 ? selInk : theme.secondaryText)
            .background(selected == 1 ? selFill : 0x0000_0000, cornerRadius: 5.0)
            .flex(1.0)
        AppleButton(label2, style: selected == 2 ? .borderedProminent : .borderless, theme: theme, size: TypographyScale.callout) { selected = 2 }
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
@discardableResult
pub fun CircularGauge(
    _ fraction: f32,
    label: Str,
    tint: u32 = 0x0070_F3FF,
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
        Text(label).font(size: TypographyScale.subheadline).alignment(.center).foregroundColor(theme.mutedText)
    }
}

/// Labeled horizontal metric gauge bar (`MetricBar("Frame Budget", fraction: 0.32, detail: "0.4 ms")`).
@discardableResult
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
            Text(label).font(size: TypographyScale.callout).foregroundColor(theme.primaryText)
            Spacer()
            Text(detail).font(size: TypographyScale.subheadline).foregroundColor(theme.mutedText)
        }.frame(height: 20.0)
        ProgressBar(clamped, tint: tint, track: theme.track, height: 6.0)
    }
}

/// Syntax-framed 3-line code snippet card (`CodeBlock("main.al", l0, l1, l2, theme: t)`).
@discardableResult
pub fun CodeBlock(
    _ title: Str,
    _ line0: Str,
    _ line1: Str,
    _ line2: Str,
    theme: UITheme = UITheme.dark()
) -> View {
    VStack(spacing: 6.0) {
        HStack(spacing: 8.0, alignment: .center) {
            Text(title).font(size: TypographyScale.caption).tracking(0.5).foregroundColor(theme.mutedText)
            Spacer()
            Badge("al", tint: theme.accent, textColor: theme.accentText, size: 10.0)
        }.frame(height: 22.0)
        Divider(color: theme.separator)
        VStack(spacing: 4.0) {
            Text(line0).font(size: TypographyScale.subheadline).foregroundColor(theme.primaryText)
            Text(line1).font(size: TypographyScale.subheadline).foregroundColor(theme.secondaryText)
            Text(line2).font(size: TypographyScale.subheadline).foregroundColor(theme.secondaryText)
        }
    }
        .padding(12.0)
        .background(theme.elevated, cornerRadius: 10.0)
        .border(theme.cardBorder, width: 1.0)
}

/// Apple macOS 26 elevated glass/material `Popover` panel with `15 pt` headline, hairline rim, and dismiss action.
pub fun Popover(
    isPresented: bool,
    title: Str,
    width: f32 = 280.0,
    theme: UITheme = UITheme.dark(),
    dismissId: u32 = 0,
    onDismiss: () -> void,
    _ content: () -> void
) {
    if !isPresented { return }
    let popW: f32 = FloatMath.clamp(FloatMath.sanitize(width, fallback: 280.0), lower: 180.0, upper: 560.0)
    let rim: u32 = theme.isHighContrast ? theme.cardBorder : theme.rimLightTop
    VStack(spacing: 10.0) {
        HStack(spacing: 8.0, alignment: .center) {
            Text(title).font(size: TypographyScale.headline).foregroundColor(theme.primaryText)
            Spacer()
            AppleButton("Done", style: .borderless, theme: theme, size: TypographyScale.subheadline, id: dismissId) { onDismiss() }
                .padding(0.0)
                .frame(width: 44.0, height: 22.0)
        }.frame(height: 24.0)
        Divider(color: theme.separator)
        VStack(spacing: 6.0) { content() }
    }
        .padding(14.0)
        .frame(width: popW)
        .background(theme.elevated, cornerRadius: 12.0)
        .border(rim, width: 1.0)
        .shadow(radius: 18.0)
}

/// Non-blocking floating bottom Apple macOS 26 pill `Toast` with elevated surface, status signal bar & dismiss action.
pub fun Toast(
    isPresented: bool,
    message: Str,
    tint: u32 = 0x30D1_58FF,
    theme: UITheme = UITheme.dark(),
    dismissId: u32 = 0,
    onDismiss: () -> void
) {
    if !isPresented { return }
    let rim: u32 = theme.isHighContrast ? theme.cardBorder : theme.rimLightTop
    VStack(spacing: 0.0) {
        Spacer()
        HStack(spacing: 0.0) {
            Spacer()
            HStack(spacing: 10.0, alignment: .center) {
                HStack(spacing: 0.0) {}.frame(width: 4.0, height: 18.0).background(tint, cornerRadius: 2.0)
                Text(message).font(size: TypographyScale.callout).foregroundColor(theme.primaryText)
                AppleButton("OK", style: .bordered, theme: theme, size: TypographyScale.subheadline, id: dismissId) { onDismiss() }
                    .padding(0.0)
                    .frame(width: 42.0, height: 24.0)
            }
                .padding(horizontal: 12.0, vertical: 7.0)
                .background(theme.elevated, cornerRadius: 12.0)
                .border(rim, width: 1.0)
                .shadow(radius: 18.0)
            Spacer()
        }.padding(horizontal: 16.0, vertical: 16.0)
    }
}

/// Spotlight / Zed-style macOS 26 `Cmd+K` `CommandPalette` overlay with `28 pt` `TextField`, `15 pt` headline & glass rim.
pub fun CommandPalette(
    isPresented: bool,
    query: TextBuffer,
    fieldID: u32 = 799,
    theme: UITheme = UITheme.dark(),
    dismissId: u32 = 0,
    onDismiss: () -> void,
    _ results: () -> void
) {
    if !isPresented { return }
    let rim: u32 = theme.isHighContrast ? theme.cardBorder : theme.rimLightTop
    ZStack(alignment: .center) {
        HStack(spacing: 0.0) {}.background(theme.scrim)
        VStack(spacing: 10.0) {
            HStack(spacing: 8.0, alignment: .center) {
                Text("Command Palette").font(size: TypographyScale.headline).foregroundColor(theme.primaryText)
                Spacer()
                KeyBadge("Esc", theme: theme)
                AppleButton("Close", style: .bordered, theme: theme, size: TypographyScale.subheadline, id: dismissId) { onDismiss() }
                    .padding(0.0)
                    .frame(width: 56.0, height: 24.0)
            }.frame(height: 26.0)
            TextField("Type a command...", query, id: fieldID, theme: theme)
            Divider(color: theme.separator)
            VStack(spacing: 6.0) { results() }
        }
            .padding(14.0)
            .frame(width: 420.0)
            .background(theme.elevated, cornerRadius: 14.0)
            .border(rim, width: 1.0)
            .shadow(radius: 26.0)
    }
}

suite "al.std.ui.controls.widgets Apple macOS 26 Popover, Toast, CommandPalette, and DisclosureGroup" {
    test "widgets render, lay out, toggle DisclosureGroup, and present Popover/Toast/CommandPalette cleanly" {
        let scene = UIScene(capacity: 256)
        let dl = DisplayList(capacity: 512)
        let query = TextBuffer(capacity: 64)
        defer { scene.release()
            dl.release()
            query.release() }
        let theme = UITheme.dark()
        var open = false
        var seg: i32 = 1
        var popOn = true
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
                    Popover(isPresented: popOn, title: "Quick Info", theme: theme, onDismiss: { popOn = false }) {
                        Text("Elevated surface").font(size: 13.0).foregroundColor(theme.secondaryText)
                    }
                }.padding(12.0)
                Toast(isPresented: toastOn, message: "Saved", theme: theme, onDismiss: { toastOn = false })
                CommandPalette(isPresented: paletteOn, query: query, theme: theme, onDismiss: { paletteOn = false }) {
                    ListRow("Toggle Dark Mode", theme: theme) {}
                }
            }
        }
        let laid: u32 = UISceneEngine.layout(scene, size: Size(width: 600.0, height: 480.0))
        let drawn: u32 = UISceneEngine.paint(scene, dl, size: Size(width: 600.0, height: 480.0))
        expect(open && n > 20 && laid == n && drawn > 10)
    }
}
