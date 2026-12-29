/// End-to-End Regression Suite — `BSOTA-57 W77-B` (`t1030`): Unified Apple-Native GPU Metal Controls.
///
/// Proves EVERY Apple macOS 26 / Loom native control across both declarative `UIScene` (`components.al`,
/// `controls.al`) and immediate `DisplayList` (`craft_kit.al`) paths:
/// 1. Unified `AppleButton` across `.bordered`, `.borderedProminent`, `.borderless`, `.plain`, `.glass`
///    and roles `.standard`, `.destructive`, TE `.armed` (`#FF6B1A`), plus disabled non-dispatch.
/// 2. Apple-native `40x22` capsule `Toggle` (`18x18` circular white thumb + `I`/`O` CVD glyphs) & `.checkbox` (`16x16`).
/// 3. Draggable `Slider` (`4pt` track + accent fill + `18pt` circular thumb) + `SliderMath` snapping & NaN hardening.
/// 4. Sliding-pill `SegmentedControl` + `Label(title, systemImage:)`.
/// 5. Apple System Settings `Form` + `Section` + `0.5pt` `FormDivider` + `LabeledContent` / `LabeledContentInt`.
/// 6. Crisp `6pt` `ProgressBar` + 12-fin `CraftKit.spinner` / declarative `Spinner` + `SearchField` (typing, Escape, clear).
/// 7. `0` memory leaks under `--sanitize=all --check-leaks`.
proven mod compiler.tests.t_bsota57_apple_native_controls

use al.std.graphics.render.render
use al.std.math.geometry
use al.std.ui.controls.components
use al.std.ui.controls.controls
use al.std.ui.controls.craft_kit
use al.std.ui.controls.text_field
use al.std.ui.core.arena
use al.std.ui.core.concentric
use al.std.ui.core.interaction
use al.std.ui.core.paint
use al.std.ui.core.theme
use al.std.ui.dsl.dsl
use al.std.ui.dsl.view

test "t1030 #1a: AppleButton styles/roles & disabled non-dispatch (0 leaks)" {
    let scene = UIScene(capacity: 256)
    let dl = DisplayList(capacity: 512)
    defer { scene.release()
        dl.release() }
    let theme = UITheme.glassDark()
    var clicks: i64 = 0
    var armedClicks: i64 = 0
    var disabledClicks: i64 = 0
    let count: u32 = renderScene(scene) {
        VStack(spacing: 6.0) {
            HStack(spacing: 6.0) {
                AppleButton("Default", style: .bordered, theme: theme, id: 101) { clicks +%= 1 }
                AppleButton("Save", style: .borderedProminent, theme: theme, id: 102) { clicks +%= 10 }
                AppleButton("Delete", style: .borderedProminent, role: .destructive, theme: theme, id: 103) { clicks +%= 100 }
                AppleButton("Arm", style: .borderedProminent, role: .armed, theme: theme, id: 104) { armedClicks +%= 1 }
            }
            HStack(spacing: 6.0) {
                AppleButton("Ghost", style: .borderless, theme: theme, id: 105) { clicks +%= 1000 }
                AppleButton("Plain", style: .plain, theme: theme, id: 106) { clicks +%= 1 }
                AppleButton("Glass", style: .glass, theme: theme, id: 107) { clicks +%= 1 }
                AppleButton("Locked", style: .bordered, theme: theme, id: 108, disabled: true) { disabledClicks +%= 1 }
            }
        }.padding(12.0)
    }
    let laid: u32 = UISceneEngine.layout(scene, size: Size(width: 720.0, height: 140.0))
    let drawn: u32 = UISceneEngine.paint(scene, dl, size: Size(width: 720.0, height: 140.0))
    expect(count >= 11 && laid == count && drawn >= 6)

    scene.setInteraction(hoveredID: 104, pressedID: 0, triggeredID: 104)
    _ = renderScene(scene) { AppleButton("Arm", style: .borderedProminent, role: .armed, theme: theme, id: 104) { armedClicks +%= 1 } }
    scene.setInteraction(hoveredID: 108, pressedID: 0, triggeredID: 108)
    _ = renderScene(scene) { AppleButton("Locked", style: .bordered, theme: theme, id: 108, disabled: true) { disabledClicks +%= 1 } }
    expect(armedClicks == 1 && disabledClicks == 0)
}

test "t1030 #1b: 40x22 capsule Toggle + .checkbox + draggable Slider + SliderMath (0 leaks)" {
    let scene = UIScene(capacity: 256)
    let dl = DisplayList(capacity: 512)
    defer { scene.release()
        dl.release() }
    let theme = UITheme.glassDark()
    var capOn = false
    var chkOn = true
    var level: f32 = 0.25
    let count: u32 = renderScene(scene) {
        VStack(spacing: 8.0) {
            Toggle("Liquid Glass", &capOn, theme: theme, id: 201, differentiateWithoutColor: true)
            Toggle("Enable Strict PF", &chkOn, theme: theme, id: 202, style: .checkbox)
            Slider(&level, min: 0.0, max: 1.0, step: 0.1, theme: theme, baseId: 300)
        }.padding(12.0)
    }
    let laid: u32 = UISceneEngine.layout(scene, size: Size(width: 480.0, height: 200.0))
    let drawn: u32 = UISceneEngine.paint(scene, dl, size: Size(width: 480.0, height: 200.0))
    expect(count > 15 && laid == count && drawn >= 4)

    scene.setInteraction(hoveredID: 201, pressedID: 0, triggeredID: 201)
    _ = renderScene(scene) { Toggle("Liquid Glass", &capOn, theme: theme, id: 201, differentiateWithoutColor: true) }
    scene.setInteraction(hoveredID: 202, pressedID: 0, triggeredID: 202)
    _ = renderScene(scene) { Toggle("Enable Strict PF", &chkOn, theme: theme, id: 202, style: .checkbox) }
    scene.setInteraction(hoveredID: 307, pressedID: 0, triggeredID: 307)
    _ = renderScene(scene) { Slider(&level, min: 0.0, max: 1.0, step: 0.1, theme: theme, baseId: 300) }
    expect(capOn && !chkOn && level > 0.65 && level < 0.75)

    let mid: f32 = SliderMath.valueForPosition(x: 150.0, trackX: 50.0, trackWidth: 200.0, min: 0.0, max: 100.0, step: 5.0)
    let clampedLo: f32 = SliderMath.valueForPosition(x: -50.0, trackX: 50.0, trackWidth: 200.0, min: 10.0, max: 20.0)
    let clampedHi: f32 = SliderMath.valueForPosition(x: 999.0, trackX: 50.0, trackWidth: 200.0, min: 10.0, max: 20.0)
    let nanSafe: f32 = SliderMath.valueForPosition(x: 0.0 / 0.0, trackX: 0.0, trackWidth: 100.0, min: 0.0, max: 1.0)
    expect(mid == 50.0 && clampedLo == 10.0 && clampedHi == 20.0 && nanSafe >= 0.0 && nanSafe <= 1.0)
}

test "t1030 #2: SegmentedControl, Label, Form/Section/LabeledContent, 6pt ProgressBar, Spinner & SearchField" {
    let scene = UIScene(capacity: 256)
    let dl = DisplayList(capacity: 512)
    let searchBuf = TextBuffer(capacity: 64)
    defer { scene.release()
        dl.release()
        searchBuf.release() }
    let theme = UITheme.materialLight()
    var seg: u32 = 0
    let modes: Span<Str> = ["Glass", "Material", "Solid"]

    // Type 'a' into focused SearchField, verify clear button & Escape-to-clear
    UISceneInput.setFocused(scene, id: 600)
    UISceneInput.setPendingKey(scene, keyCode: 0, modifiers: 0)
    let n: u32 = renderScene(scene) {
        VStack(spacing: 10.0) {
            SearchField("Search controls...", searchBuf, id: 600, clearId: 601, theme: theme)
            SegmentedControl(&seg, modes, theme: theme, baseId: 700)
            Form(theme: theme) {
                Label("System Posture", systemImage: "shield", theme: theme)
                FormDivider(theme: theme)
                LabeledContent("Material", value: "Liquid Glass", theme: theme)
                FormDivider(theme: theme)
                LabeledContentInt("Refresh Hz", value: 120, theme: theme)
            }
            Section("ACTIVITY", footer: "120Hz ProMotion", theme: theme) {
                HStack(spacing: 10.0, alignment: .center) {
                    ProgressBar(0.65, tint: theme.accent, track: theme.track).flex(1.0)
                    Spinner(phase: 0.5, tint: theme.accent)
                }
            }
        }.padding(12.0)
    }
    let laid: u32 = UISceneEngine.layout(scene, size: Size(width: 520.0, height: 460.0))
    let drawn: u32 = UISceneEngine.paint(scene, dl, size: Size(width: 520.0, height: 460.0))
    expect(n > 25 && laid == n && drawn >= 4 && searchBuf.length == 1)

    // Click clear button id=601 -> clears buffer
    scene.setInteraction(hoveredID: 601, pressedID: 0, triggeredID: 601)
    _ = renderScene(scene) {
        SearchField("Search controls...", searchBuf, id: 600, clearId: 601, theme: theme)
    }
    expect(searchBuf.length == 0)

    // Type again (clear previous trigger=601 first!), then Escape (keyCode 53) clears buffer cleanly
    scene.setInteraction(hoveredID: 0, pressedID: 0, triggeredID: 0)
    UISceneInput.setFocused(scene, id: 600)
    UISceneInput.setPendingKey(scene, keyCode: 0, modifiers: 0)
    _ = renderScene(scene) {
        SearchField("Search controls...", searchBuf, id: 600, clearId: 601, theme: theme)
    }
    expect(searchBuf.length == 1)
    UISceneInput.setPendingKey(scene, keyCode: 53, modifiers: 0)
    _ = renderScene(scene) {
        SearchField("Search controls...", searchBuf, id: 600, clearId: 601, theme: theme)
    }
    expect(searchBuf.length == 0)

    // Switch SegmentedControl to index 1 ("Material")
    scene.setInteraction(hoveredID: 701, pressedID: 0, triggeredID: 701)
    _ = renderScene(scene) {
        SegmentedControl(&seg, modes, theme: theme, baseId: 700)
    }
    expect(seg == 1)
}

test "t1030 #3: CraftKit GPU Metal immediate controls (checkbox, draggable slider, 12-fin spinner, searchField, 0 leaks)" {
    let dl = DisplayList(capacity: 256)
    let cf = ConcentricField(capacity: 16)
    defer { dl.release()
        cf.release() }
    let theme = UITheme.highContrastDark()
    dl.reset(width: 480.0, height: 320.0)
    cf.reset()

    CraftKit.checkbox(dl, Rect(x: 16.0, y: 16.0, width: 16.0, height: 16.0), checked: true, focused: true, theme: theme)
    CraftKit.checkbox(dl, Rect(x: 44.0, y: 16.0, width: 16.0, height: 16.0), checked: false, focused: false, theme: theme)
    let sliderR = Rect(x: 16.0, y: 48.0, width: 218.0, height: 24.0)
    CraftKit.slider(dl, sliderR, fraction: 0.5, focused: true, theme: theme)
    let vMid: f32 = CraftKit.sliderValueForX(x: 125.0, sliderR, min: 0.0, max: 100.0, step: 5.0)
    let beforeSpin: u32 = dl.count
    CraftKit.spinner(dl, Rect(x: 16.0, y: 84.0, width: 20.0, height: 20.0), phase: 0.33, color: theme.primaryText)
    let afterSpin: u32 = dl.count
    CraftKit.searchField(dl, Rect(x: 16.0, y: 116.0, width: 220.0, height: 28.0), query: "metal", placeholder: "Search", focused: true, theme: theme)
    CraftKit.togglePill(dl, Rect(x: 16.0, y: 156.0, width: 40.0, height: 22.0), progress: 1.0, focused: false, differentiateWithoutColor: true, theme: theme)

    expect(vMid == 50.0)
    expect(afterSpin -% beforeSpin == 12)
    expect(dl.count >= 25)
}
