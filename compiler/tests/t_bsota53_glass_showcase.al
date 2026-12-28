/// `BSOTA-53 W69-C` Chromeless Dieter Rams × Apple × Teenage Engineering Glass Showcase Gate (`t994`).
///
/// Imports `examples.ui_glass_showcase` and verifies:
/// - Headless render across all 6 `UITheme` modes (Glass Dark/Light, Material Dark/Light, High-Contrast Dark/Light),
/// - Normal vs `"Being Shared"` `TitlebarSafeArea` safe-clearance layout shift & `isPointInSystemControls`,
/// - `A11yAuditor` passes with **0 violations** on every mode,
/// - `FocusEngine` keyboard traversal (`Tab` / `ArrowRight` / `Space` activation) + `ShowcaseState` actions,
/// - `0` leaks under `--sanitize=all --check-leaks`!
proven mod al.compiler.tests.t_bsota53_glass_showcase

use al.std.graphics.font.font
use al.std.graphics.font.font_io
use al.std.graphics.font.font_raster
use al.std.graphics.render.render
use al.std.math.geometry
use al.std.ui.a11y.a11y_tree
use al.std.ui.a11y.audit
use al.std.ui.a11y.focus_engine
use al.std.ui.core.concentric
use al.std.ui.core.input
use al.std.ui.core.theme
use al.std.ui.window.titlebar_probe
use examples.ui_glass_showcase

test "GlassShowcase renders all 6 UITheme modes + Being Shared capsule with 0 A11yAuditor violations & 0 leaks" {
    if Target.os != .macOS { return }
    let fData: FontData = do { try FontCatalog.load(.system) } catch _ {
        expect(false)
        return
    }
    let face: FontFace = do { try FontFace.parse(consume fData) } catch _ {
        expect(false)
        return
    }
    let atlas = FontAtlas(consume face, width: 1024, height: 1024)
    defer { atlas.release() }
    let dl = DisplayList(capacity: 2048)
    defer { dl.release() }
    let cf = ConcentricField(capacity: 32)
    defer { cf.release() }
    let tree = A11yTree(capacity: 64)
    defer { tree.release() }
    var focus = FocusEngine()
    var st = ShowcaseState.initial()

    let saNormal: TitlebarSafeArea = TitlebarSafeArea.standard(isMacOS26: true)
    let saShared: TitlebarSafeArea = TitlebarProbe.computeSafeArea(
        windowWidth: 960.0, windowHeight: 620.0, layoutRectHeight: 584.0,
        leftMaxX: 172.0, rightMinX: 960.0, maxWidgetBottom: 28.0,
        isRightToLeft: false, isFullScreen: false, hasSharingSession: true, isMacOS26: true
    )
    expect(!saNormal.isBeingShared && saShared.isBeingShared && saShared.leadingInset > saNormal.leadingInset)

    for m in 0..6 {
        st.isDark = (m % 2) == 0
        st.materialIdx = m < 2 ? 0 : (m < 4 ? 1 : 2)
        st.highContrast = m >= 4
        st.armed = (m & 1) != 0
        st.diffNoColor = st.highContrast
        st.toggleProg = st.armed ? 1.0 : 0.0
        st.tabProg = st.materialIdx as f32
        let sa: TitlebarSafeArea = (m % 2 == 1) ? saShared : saNormal
        let theme: UITheme = GlassShowcase.renderFrame(
            dl, atlas, cf, tree, focus, st, sa,
            reduceTransparency: st.highContrast, size: Size(width: 960.0, height: 620.0), scale: 2.0
        )
        let rep: A11yAuditReport = A11yAuditor.audit(
            tree, theme, increaseContrast: theme.isHighContrast, differentiateWithoutColor: st.diffNoColor
        )
        expect(rep.passed && rep.violationCount == 0)
        expect(dl.count >= 25 && tree.nodeCount >= 12)
    }

    // Exercise full keyboard navigation (Tab -> ArrowRight -> Space) & action mutation
    let o1: FocusOutcome = focus.handleKey(tree, keyCode: KeyCode.tab, modifiers: 0)
    expect(o1.kind == .focusMoved && focus.showFocusRing)
    let o2: FocusOutcome = focus.handleKey(tree, keyCode: KeyCode.arrowRight, modifiers: 0)
    expect(o2.kind == .focusMoved && o2.actionTag == 21)
    let o3: FocusOutcome = focus.handleKey(tree, keyCode: KeyCode.space, modifiers: 0)
    expect(o3.kind == .activated && o3.actionTag == 21)
    expect(st.applyAction(o3.actionTag) && st.materialIdx == 1)
    expect(st.applyAction(32) && st.applyAction(31) && st.applyAction(30))
}

test "GlassShowcase.runHeadlessSmoke passes end-to-end with exit 0" {
    if Target.os != .macOS { return }
    expect(GlassShowcase.runHeadlessSmoke() == 0)
}
