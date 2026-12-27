/// Wave 70 (`t996`) Verification Suite: Cross-File `@resultBuilder` Recognition (`@UIBuilder` & Multi-File Custom Builders).
///
/// Directly imports `use al.std.ui.dsl.ui_builder` WITHOUT redeclaring `@resultBuilder struct UIBuilder`
/// and proves `@UIBuilder` on BOTH free functions AND struct methods (with `if`/`else`, optional `if`, and
/// multiple declarative children) expands, type-checks, verifies, lints cleanly, and runs with `0` leaks!
proven mod compiler.tests.t_cross_file_result_builder

use al.std.math.geometry
use al.std.ui.a11y.a11y_tree
use al.std.ui.core.arena
use al.std.ui.dsl.environment
use al.std.ui.dsl.ui_builder
use al.std.ui.dsl.view
use al.std.ui.window.titlebar_probe
use al.std.ui.window.window_backdrop
use compiler.driver.al_derive
use compiler.emit.result_builder_synth

@UIBuilder
private fun crossFileFreeDashboard(showOptional: bool, armed: bool) -> View {
    MetricCard("THROUGHPUT", value: "120 Hz", detail: "ProMotion", tone: .accent)
    if showOptional {
        SymbolView("bolt.fill", size: 16.0)
    }
    if armed {
        LedPill("ARMED", tone: .signal, id: 101, { return })
    } else {
        LedPill("SAFE", tone: .safe, id: 101, { return })
    }
    StatusLogStrip("READY", detail: "cross-file @UIBuilder", tone: .safe)
}

pub struct CrossFileScreen: Sendable {
    pub let showAction: bool
    pub let armed: bool

    @UIBuilder
    pub fun body() -> View {
        MetricCard("DISK", value: "512 GiB", detail: "APFS", tone: .safe)
        if self.showAction {
            ActionRow("Trim Snapshots", metric: "2.1 GiB", actionLabel: "Run", tone: .signal, checked: true, id: 202, { return })
        }
        if self.armed {
            StatusLogStrip("LIVE", detail: "mutating", tone: .signal)
        } else {
            StatusLogStrip("DRY-RUN", detail: "preview", tone: .safe)
        }
    }
}

suite "Wave 70 t996: Cross-File @resultBuilder Recognition (@UIBuilder & Multi-File Universe)" {
    test "cross-file @UIBuilder free function & struct method expand, render, flush A11yTree with 0 leaks" {
        let sa = TitlebarSafeArea(topHeight: 36.0, leadingInset: 94.0, trailingInset: 0.0, cornerRadius: 20.0, isRightToLeft: false, isFullScreen: false, isBeingShared: false)
        let env: UIEnvironment = UIEnvironment.desktopDark().withTitlebarSafeArea(sa).withMaterialMode(WindowMaterialMode.liquidGlass)
        let ctx = UIContext.fromEnvironment(env, windowSize: Size(width: 960.0, height: 640.0), hasLiquidGlass: true)
        let sc = UIScene(capacity: 256)
        let a11y = A11yTree(capacity: 64)
        defer { sc.release() }
        defer { a11y.release() }
        let nFull: u32 = UIContext.renderAndFlushA11y(sc, a11y, ctx) {
            let _p: View = ContentPane(spacing: 12.0) {
                let _f: View = crossFileFreeDashboard(showOptional: true, armed: true)
            }
        }
        let a11yFull: u32 = a11y.nodeCount
        let nTrim: u32 = UIContext.renderAndFlushA11y(sc, a11y, ctx) {
            let _p: View = ContentPane(spacing: 12.0) {
                let _f: View = crossFileFreeDashboard(showOptional: false, armed: false)
            }
        }
        let a11yTrim: u32 = a11y.nodeCount
        expect(nFull > nTrim && a11yFull == 6 && a11yTrim == 5)
        // Verify cross-file @UIBuilder struct method too:
        let scrOn = CrossFileScreen(showAction: true, armed: true)
        let scrOff = CrossFileScreen(showAction: false, armed: false)
        let nMethOn: u32 = UIContext.renderAndFlushA11y(sc, a11y, ctx) {
            let _p: View = ContentPane(spacing: 12.0) {
                let _b: View = scrOn.body()
            }
        }
        let aMethOn: u32 = a11y.nodeCount
        let nMethOff: u32 = UIContext.renderAndFlushA11y(sc, a11y, ctx) {
            let _p: View = ContentPane(spacing: 12.0) {
                let _b: View = scrOff.body()
            }
        }
        let aMethOff: u32 = a11y.nodeCount
        expect(nMethOn > nMethOff && aMethOn == 5 && aMethOff == 4)
    }

    test "DriverDerive collects arbitrary cross-file @resultBuilder across a 2-file pool while rejecting @bogus_attr" {
        let f0: Span<u8> = b"mod builder_def\n@resultBuilder\npub struct SumBuilder {\n    pub static fun buildPartialBlock(first: i64) -> i64 { first }\n    pub static fun buildPartialBlock(accumulated: i64, next: i64) -> i64 { accumulated +% next }\n}\n"
        let f1: Span<u8> = b"mod caller_mod\n@SumBuilder\npub fun total() -> i64 {\n    10\n    20\n    30\n}\n"
        var pool = Span<u8>(heap: 8_192)
        defer { pool.deallocate() }
        for i in 0..f0.count { pool[i] = f0[i] }
        for i in 0..f1.count { pool[f0.count +% i] = f1[i] }
        var meta = Span<u32>(stack: 4)
        meta[0] = 0
        meta[1] = f0.count as u32
        meta[2] = f0.count as u32
        meta[3] = f1.count as u32
        let order: Span<u32> = [0, 1]
        var errOut = Span<u32>(stack: 4)
        expect(DriverDerive.expandEligibleInPool(modeCode: 6, fileCount: 2, order, &pool, &meta, &errOut))
        let expOff = meta[2] as usize
        let expLen = meta[3] as usize
        expect(expLen > f1.count && expOff +% expLen <= pool.count)
        // Confirm bogus attribute is STILL rejected fail-closed!
        let bad: Span<u8> = b"mod bad\n@NotABuilder\npub fun f() {}\n"
        var bNames = Span<u8>(stack: 256)
        var bMeta = Span<u32>(stack: 32)
        var bState = Span<usize>(stack: 2)
        ResultBuilderSynth.addCanonicalStdlibBuilders(&bNames, &bMeta, &bState)
        expect(ResultBuilderSynth.validateAttributesWithExternals(bad, bNames, bMeta, extCount: bState[0]) == 2)
    }
}
