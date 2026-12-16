import AlCheck
import AlEmitLLVM
import AlLink
import AlLint
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("stdlib/ui: Declarative App Host, Component Kit, Theme & presentsWithTransaction Live Resize")
struct StdlibUIDeclarativeAppTests {
    private static let repoRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let declarativeModules: [String] = [
        "stdlib/ui/theme.al",
        "stdlib/ui/components.al",
        "stdlib/ui/app.al",
        "examples/ui_mini_counter.al",
        "examples/ui_declarative_app.al"
    ]

    private static let headlessSuites: [String] = [
        "stdlib/ui/theme.al",
        "stdlib/ui/components.al",
        "stdlib/ui/app.al"
    ]

    @Test("Declarative UI modules and examples pass strict AlLinter, Checker, and FormalSAT Verifier")
    func testDeclarativeModulesLintCheckAndVerify() throws {
        for rel in Self.declarativeModules {
            let url = Self.repoRoot.appendingPathComponent(rel)
            let src = try String(contentsOf: url, encoding: .utf8)
            let parsed = try Parser.parse(src)
            let violations = AlLinter.lint(source: src, module: parsed)
            #expect(violations.isEmpty, "\(rel) lint violations: \(violations)")

            let resolved = ModuleLoader.resolve(parsed, filePath: url.path)
            let checked = Checker.check(resolved)
            #expect(checked.isValid, "\(rel) check diagnostics: \(checked.diagnostics)")

            let report = Verifier.verify(checked)
            #expect(report.allProven, "\(rel) verification failed: \(report.receipts.filter { $0.status != .proven })")
            #expect(!src.contains("RawBuf."), "\(rel) must use UnsafeRawBuffer, not deprecated RawBuf")
        }
    }

    @Test("Headless theme, components, and app stdlib suites execute and pass")
    func testHeadlessDeclarativeSuitesPass() throws {
        for rel in Self.headlessSuites {
            let url = Self.repoRoot.appendingPathComponent(rel)
            let src = try String(contentsOf: url, encoding: .utf8)
            let resolved = ModuleLoader.resolve(try Parser.parse(src), filePath: url.path)
            let checked = Checker.check(resolved)
            #expect(checked.isValid, "\(rel) check failed: \(checked.diagnostics)")
            let outcomes = try AlTestRunner.runTests(checked)
            #expect(!outcomes.isEmpty, "\(rel) must contain at least one test")
            for outcome in outcomes {
                #expect(outcome.passed, "\(rel) test '\(outcome.name)' failed")
            }
        }
    }

    @Test("Declarative examples emit Metal, CoreFont SFNS, live resize delegate, and presentsWithTransaction IR")
    func testDeclarativeExamplesEmitSynchronousResizeAndCoreFontIR() throws {
        for rel in ["examples/ui_mini_counter.al", "examples/ui_declarative_app.al"] {
            let url = Self.repoRoot.appendingPathComponent(rel)
            let src = try String(contentsOf: url, encoding: .utf8)
            let resolved = ModuleLoader.resolve(try Parser.parse(src), filePath: url.path)
            let checked = Checker.check(resolved)
            #expect(checked.isValid, "\(rel) diagnostics: \(checked.diagnostics)")
            let ir = LLVMEmitter.emit(checked, platform: .darwinArm64)
            #expect(ir.contains("@MTLCreateSystemDefaultDevice"))
            #expect(ir.contains("@__al_attach_resize_delegate"))
            #expect(ir.contains("setPresentsWithTransaction:"))
            #expect(ir.contains("waitUntilScheduled"))
            #expect(ir.contains("CAMetalLayer"))
            #expect(ir.contains("SFNS.ttf"))
        }
    }

    @Test("Adversarial probe: i64.min formatting, hostile NaN/Inf controls, and safe-mod headless click dispatch")
    func testAdversarialHostileInputsAndSafeModIsolation() throws {
        let probeSource = """
            safe mod probe.declarative_ui_adversarial

            use al.std.ui.app
            use al.std.ui.components
            use al.std.ui.dsl
            use al.std.ui.theme
            use al.std.ui.view

            suite "adversarial declarative UI" {
                test "i64.min, undersized span, NaN/Inf progress/slider/divider, and safe-mod click dispatch" {
                    var small = Span<u8>(capacity: 4)
                    let smallN: usize = ComponentFormat.signed64(42, mut small)

                    var minBuf = Span<u8>(capacity: 24)
                    let minN: usize = ComponentFormat.signed64(-9_223_372_036_854_775_807 -% 1, mut minBuf)

                    var maxBuf = Span<u8>(capacity: 24)
                    let maxN: usize = ComponentFormat.signed64(9_223_372_036_854_775_807, mut maxBuf)

                    let nanVal: f32 = 0.0 / 0.0
                    let infVal: f32 = 1.0 / 0.0
                    let theme: UITheme = UITheme.forMode(.light)
                    var toggled: bool = false
                    var sliderVal: f32 = nanVal
                    var stepVal: i64 = 0

                    let cmds: u32 = UIApp.renderHeadless(width: 420.0, height: 320.0, clickX: 210.0, clickY: 40.0) {
                        VStack(spacing: 8.0) {
                            PrimaryButton("Trigger", theme: theme) { toggled = true }.frame(height: 60.0)
                            Divider(color: theme.separator, thickness: nanVal)
                            ProgressBar(nanVal, tint: theme.accent, track: theme.track, height: infVal)
                            TextPercent(infVal)
                            SliderBar("Hostile", mut sliderVal, step: nanVal, theme: theme)
                            StepperRow("Step", mut stepVal, min: -10, max: 10, step: 0, theme: theme)
                        }.padding(10.0)
                    }

                    smallN == 0
                        && minN == 20 && minBuf[0] == 45 && minBuf[19] == 56
                        && maxN == 19 && maxBuf[0] == 57 && maxBuf[18] == 55
                        && toggled
                        && cmds >= 5
                }
            }
            """
        let virtualPath = Self.repoRoot.appendingPathComponent("probe_declarative_ui_adversarial.al").path
        let parsed = try Parser.parse(probeSource)
        let resolved = ModuleLoader.resolve(parsed, filePath: virtualPath)
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "Adversarial probe diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1)
        #expect(outcomes[0].passed, "Adversarial declarative UI probe failed")
    }
}
