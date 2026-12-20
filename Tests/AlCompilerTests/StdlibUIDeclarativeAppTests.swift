import AlCheck
import AlEmitLLVM
import AlLink
import AlLint
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("std/ui: Declarative App Host, 4-Bin Subpixel Text, ScrollView, TextField & presentsWithTransaction")
struct StdlibUIDeclarativeAppTests {
    private static let repoRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let declarativeModules: [String] = [
        "std/graphics/sdf/sdf.al",
        "std/ui/core/interaction.al",
        "std/ui/core/text_render.al",
        "std/ui/window/platform.al",
        "std/ui/core/theme.al",
        "std/ui/controls/components.al",
        "std/ui/controls/text_field.al",
        "std/ui/controls/controls.al",
        "std/ui/motion/reactive.al",
        "std/ui/controls/widgets.al",
        "std/ui/core/surface.al",
        "std/ui/dsl/app_loop.al",
        "std/ui/dsl/app.al",
        "examples/ui_mini_counter.al",
        "examples/ui_declarative_app.al",
        "examples/ui_workspace_app.al",
        "examples/ui_command_studio.al"
    ]

    private static let headlessSuites: [String] = [
        "std/math/float_math.al",
        "std/graphics/sdf/sdf.al",
        "std/graphics/render/render.al",
        "std/graphics/render/raster.al",
        "std/ui/core/interaction.al",
        "std/ui/window/platform.al",
        "std/ui/core/theme.al",
        "std/ui/controls/components.al",
        "std/ui/controls/text_field.al",
        "std/ui/controls/controls.al",
        "std/ui/motion/reactive.al",
        "std/ui/controls/widgets.al",
        "std/ui/core/surface.al",
        "std/ui/dsl/app.al"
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

    @Test(
        "Headless declarative suites pass (render, interaction, platform, theme, components, text_field, controls, app)"
    )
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
        let examples = [
            "examples/ui_mini_counter.al",
            "examples/ui_declarative_app.al",
            "examples/ui_workspace_app.al",
            "examples/ui_command_studio.al"
        ]
        for rel in examples {
            let url = Self.repoRoot.appendingPathComponent(rel)
            let src = try String(contentsOf: url, encoding: .utf8)
            let resolved = ModuleLoader.resolve(try Parser.parse(src), filePath: url.path)
            let checked = Checker.check(resolved, target: LLVMEmitter.TargetPlatform.darwinArm64.toTargetFacts())
            #expect(checked.isValid, "\(rel) diagnostics: \(checked.diagnostics)")
            let ir = LLVMEmitter.emit(checked, platform: .darwinArm64)
            #expect(ir.contains("@MTLCreateSystemDefaultDevice"))
            #expect(ir.contains("@__al_attach_resize_delegate"))
            #expect(ir.contains("MTLBinaryArchiveDescriptor"))
            #expect(ir.contains("setPresentsWithTransaction:"))
            #expect(ir.contains("waitUntilScheduled"))
            #expect(ir.contains("CAMetalLayer"))
            #expect(ir.contains("SFNS.ttf"))
        }
    }

    private static let adversarialProbeSource: String = """
        safe mod probe.declarative_ui_adversarial

        use al.std.ui.dsl.app
        use al.std.ui.core.arena
        use al.std.ui.controls.components
        use al.std.ui.controls.controls
        use al.std.ui.dsl.dsl
        use al.std.math.geometry
        use al.std.ui.core.interaction
        use al.std.ui.core.paint
        use al.std.graphics.render.render
        use al.std.ui.controls.text_field
        use al.std.ui.core.theme
        use al.std.ui.dsl.view

        suite "adversarial declarative UI & pipeline invariants" {
            test "i64.min, NaN controls, DisplayList hash skip, hierarchical opacity, ScrollView, and TextField" {
                var small = Span<u8>(capacity: 4)
                let smallN: usize = ComponentFormat.signed64(42, inout small)

                var minBuf = Span<u8>(capacity: 24)
                let minN: usize = ComponentFormat.signed64(-9_223_372_036_854_775_807 -% 1, inout minBuf)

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
                        SliderBar("Hostile", inout sliderVal, step: nanVal, theme: theme)
                        StepperRow("Step", inout stepVal, min: -10, max: 10, step: 0, theme: theme)
                    }.padding(10.0)
                }

                let dlA: DisplayList = DisplayList(capacity: 16)
                let dlB: DisplayList = DisplayList(capacity: 16)
                let scene: UIScene = UIScene(capacity: 64)
                let buf: TextBuffer = TextBuffer(capacity: 32)
                defer {
                    buf.release()
                    scene.release()
                    dlB.release()
                    dlA.release()
                }
                let _r1: bool = dlA.rect(Rect(x: 0.0, y: 0.0, width: 10.0, height: 10.0), color: 0xFF00_00FF)
                let _r2: bool = dlB.rect(Rect(x: 0.0, y: 0.0, width: 10.0, height: 10.0), color: 0xFF00_00FF)
                let sameHash: bool = dlA.contentHash() == dlB.contentHash()
                let _r3: bool = dlB.rect(Rect(x: 1.0, y: 0.0, width: 10.0, height: 10.0), color: 0x00FF_00FF)
                let diffHash: bool = dlA.contentHash() != dlB.contentHash()

                let _n0: u32 = renderScene(scene) {
                    VStack(spacing: 4.0) {
                        PrimaryButton("HiddenByOpacity", theme: theme) {}.frame(height: 40.0)
                    }.opacity(0.0)
                }
                let _l0: u32 = UISceneEngine.layout(scene, size: Size(width: 200.0, height: 100.0))
                let _p0: u32 = UISceneEngine.paint(scene, dlA, size: Size(width: 200.0, height: 100.0))
                let zeroOpacitySkipped: bool = dlA.count() == 0

                var scrollY: f32 = 0.0
                UISceneInput.setFocused(scene, id: 701)
                UISceneInput.setPendingKey(scene, keyCode: 0, modifiers: 0)
                UISceneInput.setPendingScroll(scene, targetHitID: 901, deltaY: -3.0)
                let _n1: u32 = renderScene(scene) {
                    VStack(spacing: 6.0) {
                        TextField("Search", buf, id: 701, theme: theme)
                        ScrollView(inout scrollY, contentHeight: 400.0, viewportHeight: 100.0, id: 901, theme: theme) {
                            ListRow("Alpha", theme: theme) {}
                        }.frame(height: 100.0)
                    }
                }

                smallN == 0
                    && minN == 20 && minBuf[0] == 45 && minBuf[19] == 56
                    && toggled && cmds >= 5
                    && sameHash && diffHash && zeroOpacitySkipped
                    && buf.matchesText("Alpha") && scrollY > 30.0
            }
        }
        """

    @Test(
        "Adversarial probe: i64.min, NaN controls, DisplayList hash, hierarchical opacity, ScrollView, and TextField"
    )
    func testAdversarialHostileInputsAndPipelineInvariants() throws {
        let virtualPath = Self.repoRoot.appendingPathComponent("probe_declarative_ui_adversarial.al").path
        let parsed = try Parser.parse(Self.adversarialProbeSource)
        let resolved = ModuleLoader.resolve(parsed, filePath: virtualPath)
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "Adversarial probe diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1)
        #expect(outcomes[0].passed, "Adversarial declarative UI probe failed")
    }

    @Test("4-bin subpixel glyph quantization caches distinct subpixel bins without even/odd pixelSize collisions")
    func testSubpixelGlyphQuantizationAtlasBins() throws {
        let subpixelProbe = """
            mod probe.subpixel_glyph_bins
            use al.std.graphics.font.font
            use al.std.graphics.font.font_io
            use al.std.graphics.font.font_raster

            suite "4-bin subpixel glyph cache" {
                test "distinct subpixel bins 0..3 and adjacent pixel sizes 24 vs 25 occupy distinct atlas positions" {
                    let data: FontData = do { try FontCatalog.load(.system) } catch _ { return true }
                    defer { data.release() }
                    let face: FontFace = do { try FontFace.parse(data) } catch _ { return false }
                    let atlas: FontAtlas = FontAtlas(consume face, width: 512, height: 512)
                    defer { atlas.release() }
                    let h: u64 = atlas.headerAddress()
                    unsafe {
                        let b0: BakedGlyph = FontAtlasStore.ensureSubpixel(h, 65, pixelSize: 24, subpixelBin: 0)
                        let b1: BakedGlyph = FontAtlasStore.ensureSubpixel(h, 65, pixelSize: 24, subpixelBin: 1)
                        let b2: BakedGlyph = FontAtlasStore.ensureSubpixel(h, 65, pixelSize: 24, subpixelBin: 2)
                        let b3: BakedGlyph = FontAtlasStore.ensureSubpixel(h, 65, pixelSize: 24, subpixelBin: 3)
                        let p25: BakedGlyph = FontAtlasStore.ensureSubpixel(h, 65, pixelSize: 25, subpixelBin: 0)
                        let b0Hit: BakedGlyph = FontAtlasStore.ensureSubpixel(h, 65, pixelSize: 24, subpixelBin: 0)
                        b0.pixelWidth > 0 && b1.pixelWidth > 0 && b2.pixelWidth > 0 && b3.pixelWidth > 0
                            && b0.atlasX != b1.atlasX && b1.atlasX != b2.atlasX && b2.atlasX != b3.atlasX
                            && p25.atlasX != b0.atlasX
                            && b0Hit.atlasX == b0.atlasX && b0Hit.atlasY == b0.atlasY
                    }
                }
            }
            """
        let virtualPath = Self.repoRoot.appendingPathComponent("probe_subpixel_glyph_bins.al").path
        let parsed = try Parser.parse(subpixelProbe)
        let resolved = ModuleLoader.resolve(parsed, filePath: virtualPath)
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "Subpixel probe diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1)
        #expect(outcomes[0].passed, "4-bin subpixel glyph quantization probe failed")
    }

    @Test("Cross-platform SoftwareSurface renders SDF CircularArc (op=7) and Apple/Circular/Custom-Lp corner parity")
    func testSoftwareSurfaceCircularArcAndSquircleCornerParity() throws {
        let virtualPath = Self.repoRoot.appendingPathComponent("probe_software_arc_and_corner_parity.al").path
        let parsed = try Parser.parse(DeclarativeUIProbes.arcAndCornerParity)
        let resolved = ModuleLoader.resolve(parsed, filePath: virtualPath)
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "Arc & corner parity probe diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1)
        #expect(outcomes[0].passed, "SoftwareSurface CircularArc & corner curve parity probe failed")
    }
}

private enum DeclarativeUIProbes {
    static let arcAndCornerParity: String = """
        safe mod probe.software_arc_and_corner_parity
        use al.std.ui.dsl.dsl
        use al.std.graphics.sdf.sdf
        use al.std.ui.core.surface
        use al.std.ui.dsl.view

        suite "SoftwareSurface circular arc and corner curve parity" {
            test "50% arc paints active/track quadrants and fill+border share exact Apple, Circular, and Chamfer curves" {
                let surf: SoftwareSurface = SoftwareSurface(width: 100, height: 100, scale: 1.0)
                defer { surf.release() }
                let drewArc: bool = surf.renderFrame(clearColor: 0x0000_00FF) {
                    CircularArc(0.5, thickness: 10.0, activeColor: 0x00FF_00FF, trackColor: 0xFF00_00FF)
                        .frame(width: 100.0, height: 100.0)
                }
                let arcOK: bool = drewArc
                    && surf.pixelRGBA(x: 95, y: 50) == 0x00FF_00FF
                    && surf.pixelRGBA(x: 5, y: 50) == 0xFF00_00FF
                    && surf.pixelRGBA(x: 50, y: 50) == 0x0000_00FF
                    && surf.pixelWaylandARGB(x: 95, y: 50) == 0xFF00_FF00

                let drewChamfer: bool = surf.renderFrame(clearColor: 0x0000_00FF) {
                    HStack(spacing: 0.0) {}
                        .frame(width: 100.0, height: 100.0)
                        .background(0x0A84_FFFF, cornerRadius: 24.0)
                        .superellipseCorners(1.0)
                        .border(0xFFFF_FFFF, width: 2.0)
                }
                let chamferCornerEmpty: bool = surf.pixelRGBA(x: 8, y: 8) == 0x0000_00FF
                    && surf.pixelRGBA(x: 50, y: 50) == 0x0A84_FFFF

                let drewApple: bool = surf.renderFrame(clearColor: 0x0000_00FF) {
                    HStack(spacing: 0.0) {}
                        .frame(width: 100.0, height: 100.0)
                        .background(0x0A84_FFFF, cornerRadius: 24.0)
                        .continuousCorners()
                        .border(0xFFFF_FFFF, width: 2.0)
                }
                let appleCornerMatches: bool = surf.pixelRGBA(x: 2, y: 2) == 0x0000_00FF
                    && surf.pixelRGBA(x: 8, y: 8) != 0x0000_00FF
                    && surf.pixelRGBA(x: 50, y: 50) == 0x0A84_FFFF

                let drewCircular: bool = surf.renderFrame(clearColor: 0x0000_00FF) {
                    HStack(spacing: 0.0) {}
                        .frame(width: 100.0, height: 100.0)
                        .background(0x0A84_FFFF, cornerRadius: 24.0)
                        .circularCorners()
                        .border(0xFFFF_FFFF, width: 2.0)
                }
                let circOK: bool = drewCircular
                    && surf.pixelRGBA(x: 2, y: 2) == 0x0000_00FF
                    && surf.pixelRGBA(x: 50, y: 50) == 0x0A84_FFFF

                arcOK && drewChamfer && chamferCornerEmpty && drewApple && appleCornerMatches && circOK
            }
        }
        """
}
