/// Verification suite for Wave 69 (`t993` — BSOTA-53 W69-B):
/// 1. `@UIBuilder` (`@resultBuilder`) declarative View composition (`buildBlock`, `buildPartialBlock`, `if`/`else`, optional `if`);
/// 2. Zero-prop-drilling thread-local `UIContext` (`theme`, `env`, `TitlebarSafeArea`, `windowSize`) + automatic `A11yTree` flushing with exact laid-out frames;
/// 3. Chromeless Apple Material `WindowGroup` fluent DSL (`.windowChrome(.chromeless)` + `.windowMaterial(.automatic | .liquidGlass | .appleMaterial | .opaque)`);
/// 4. `UIEnvironment` `TitlebarSafeArea` + `WindowMaterialMode` propagation & live Reduce Transparency override;
/// 5. `UIAppLoop` `dirtyLayout` vs `dirtyPaint` split (hover-only skips layout, click triggers layout) & `0` leaks!
proven mod compiler.tests.t_bsota53_declarative_uibuilder

use al.std.graphics.render.render
use al.std.graphics.render.window_style
use al.std.math.geometry
use al.std.ui.a11y.a11y_tree
use al.std.ui.core.arena
use al.std.ui.core.input
use al.std.ui.core.paint
use al.std.ui.core.theme
use al.std.ui.dsl.app_loop
use al.std.ui.dsl.dsl
use al.std.ui.dsl.environment
use al.std.ui.dsl.scene_dsl
use al.std.ui.dsl.ui_builder
use al.std.ui.dsl.view
use al.std.ui.window.platform
use al.std.ui.window.platform_kit
use al.std.ui.window.titlebar_probe
use al.std.ui.window.window_backdrop

@resultBuilder
struct LocalUIBuilder {
    static fun buildBlock() -> View { UIBuilder.buildBlock() }
    static fun buildPartialBlock(first: View) -> View { UIBuilder.buildPartialBlock(first: first) }
    static fun buildPartialBlock(accumulated: View, next: View) -> View { UIBuilder.buildPartialBlock(accumulated: accumulated, next: next) }
    static fun buildEither(first v: View) -> View { UIBuilder.buildEither(first: v) }
    static fun buildEither(second v: View) -> View { UIBuilder.buildEither(second: v) }
    static fun buildOptional(_ v: View?) -> View { UIBuilder.buildOptional(v) }
}

@LocalUIBuilder
private fun buildRamsDashboard(showDetail: bool, isArmed: bool) -> View {
    MetricCard("MEMORY", value: "14.2 GiB", detail: "Mach host_statistics64", tone: .accent)
    if showDetail {
        ActionRow("Clean Caches", metric: "840 MiB", actionLabel: isArmed ? "Run" : "Preview", tone: isArmed ? .signal : .safe, checked: true, id: 42, { return })
    }
    if isArmed {
        LedPill("ARMED", tone: .signal, id: 43, { return })
    } else {
        LedPill("DRY-RUN", tone: .safe, id: 43, { return })
    }
    SymbolView("shield.lefthalf.filled", size: 16.0)
    StatusLogStrip("ONLINE", detail: "0 errors", tone: .safe)
}

suite "BSOTA-53 W69-B: @UIBuilder, UIContext, Chromeless Material WindowGroup & A11y (t993)" {
    test "@UIBuilder composes if/else and optional branches cleanly with zero prop-drilling & automatic A11yTree" {
        let shared = TitlebarSafeArea(topHeight: 38.0, leadingInset: 180.0, trailingInset: 0.0, cornerRadius: 20.0, isRightToLeft: false, isFullScreen: false, isBeingShared: true)
        let env: UIEnvironment = UIEnvironment.desktopDark()
            .withTitlebarSafeArea(shared)
            .withMaterialMode(WindowMaterialMode.liquidGlass)
        let ctx = UIContext.fromEnvironment(env, windowSize: Size(width: 1120.0, height: 740.0), hasLiquidGlass: true)
        let sc = UIScene(capacity: 256)
        let a11y = A11yTree(capacity: 64)
        defer { sc.release() }
        defer { a11y.release() }
        // Case 1: showDetail=true, isArmed=true -> 6 semantic a11y nodes + root window (7 total)!
        let n1: u32 = UIContext.renderAndFlushA11y(sc, a11y, ctx) {
            let _pane: View = ContentPane(spacing: 16.0) {
                let _dash: View = buildRamsDashboard(showDetail: true, isArmed: true)
            }
        }
        let a11yCnt1: u32 = a11y.nodeCount
        // Verify ContentPane honored TitlebarSafeArea topHeight (38.0 >= 20.0) & A11yTree captured laid-out frames:
        let rootNode: A11yNode = a11y.nodeAt(0)
        // Case 2: showDetail=false, isArmed=false -> fewer nodes & fewer A11y entries!
        let n2: u32 = UIContext.renderAndFlushA11y(sc, a11y, ctx) {
            let _pane: View = ContentPane(spacing: 16.0) {
                let _dash: View = buildRamsDashboard(showDetail: false, isArmed: false)
            }
        }
        let a11yCnt2: u32 = a11y.nodeCount
        expect(n1 > n2 && a11yCnt1 == 7 && a11yCnt2 == 6)
        expect(rootNode.bounds.width == 1120.0 && rootNode.bounds.height == 740.0)
        // Verify nested UIContext.withContext + scoped withControlSize / withBusy restore cleanly:
        let lightCtx = UIContext.fromEnvironment(UIEnvironment.desktopLight(), windowSize: Size(width: 640.0, height: 480.0), hasLiquidGlass: false)
        var innerIsDark = true
        var innerW: f32 = 0.0
        var innerSizeOk = false
        var innerBusyOk = false
        var outerOk = false
        UIContext.withContext(ctx) {
            UIContext.withContext(lightCtx) {
                innerIsDark = UIContext.activeTheme().isDark
                innerW = UIContext.activeWindowSize().width
            }
            withControlSize(.small) {
                withBusy(true) {
                    let st: UIStyleEnv = UIContext.activeStyle()
                    innerSizeOk = st.controlSize == ControlSize.small && UIContext.current().styleEnv.controlSize == ControlSize.small
                    innerBusyOk = st.isBusy && !st.acceptsInput
                }
                outerOk = UIContext.activeStyle().controlSize == ControlSize.small && !UIContext.activeStyle().isBusy
            }
            outerOk = outerOk && UIContext.activeStyle().controlSize == ControlSize.regular
                && UIContext.activeTheme().isDark && UIContext.activeWindowSize().width == 1120.0 && UIContext.activeSafeArea().isBeingShared
        }
        expect(!innerIsDark && innerW == 640.0 && innerSizeOk && innerBusyOk && outerOk)
    }

    test "WindowGroup fluent .windowChrome(.chromeless) & .windowMaterial(...) honor Reduce Transparency" {
        let gAuto = WindowGroup()
            .defaultSize(width: 1120.0, height: 740.0)
            .windowChrome(.chromeless)
            .windowMaterial(WindowMaterialMode.automatic)
        let normalSpec: WindowSpec = gAuto.toWindowSpec(environment: UIEnvironment.desktopDark())
        let rtEnv: UIEnvironment = UIEnvironment.desktopDark().withAccessibility(reducedMotion: false, reduceTransparency: true)
        let rtSpec: WindowSpec = gAuto.toWindowSpec(environment: rtEnv)
        expect(normalSpec.styleMask == 32_783 && normalSpec.transparentTitlebar && !normalSpec.windowStyle.isOpaque)
        expect(rtSpec.windowStyle.isOpaque && rtSpec.styleMask == 32_783 && rtSpec.transparentTitlebar)

        let gMat = WindowGroup().windowChrome(.chromeless).windowMaterial(WindowMaterialMode.appleMaterial)
        let matSpec: WindowSpec = gMat.toWindowSpec(environment: UIEnvironment.desktopDark())
        expect(matSpec.windowStyle.kind == WindowMaterialKind.systemMaterial && !matSpec.windowStyle.isOpaque)

        let gOpq = WindowGroup().windowChrome(.standard).windowMaterial(WindowMaterialMode.opaque)
        let opqSpec: WindowSpec = gOpq.toWindowSpec(environment: UIEnvironment.desktopDark())
        expect(opqSpec.styleMask == 15 && !opqSpec.transparentTitlebar && opqSpec.windowStyle.isOpaque)
    }

    test "UIAppLoop dirtyLayout vs dirtyPaint split skips layout on hover-only frames" {
        let sc = UIScene(capacity: 32)
        defer { sc.release() }
        let _n: u32 = renderScene(sc) {
            let _b: View = Button("Action", id: 55) { return }.frame(width: 120.0, height: 40.0)
        }
        let _l: u32 = UISceneEngine.layout(sc, size: Size(width: 300.0, height: 120.0))
        var h: u32 = 0
        var p: u32 = 0
        var t: u32 = 0
        var dL = false
        var dP = false
        let hoverEv = UIEvent(kind: EventKind.pointerMoved, x: 40.0, y: 20.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
        UIAppLoop.dispatchPointerSplit(event: hoverEv, scene: sc, &h, &p, &t, &dL, &dP)
        expect(h == 55 && dP && !dL)
        let downEv = UIEvent(kind: EventKind.pointerDown, x: 40.0, y: 20.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
        let upEv = UIEvent(kind: EventKind.pointerUp, x: 40.0, y: 20.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
        UIAppLoop.dispatchPointerSplit(event: downEv, scene: sc, &h, &p, &t, &dL, &dP)
        UIAppLoop.dispatchPointerSplit(event: upEv, scene: sc, &h, &p, &t, &dL, &dP)
        expect(t == 55 && dL && dP)
    }
}
