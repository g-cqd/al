import AlCheck
import AlLink
import AlLint
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("std/ui: CoreFont RT-17 Hardening, Single-Type Modules & U1 Transitions")
struct StdlibUICoreFontTests {
    private static let repoRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let splitUIModules: [String] = [
        "std/crypto/obfuscation.al",
        "std/platform/objc/objc_object.al",
        "std/platform/objc/objc_runtime.al",
        "std/ui/window/appkit_events.al",
        "std/graphics/render/window_style.al",
        "std/graphics/render/glass_style.al",
        "std/graphics/font/sfnt_tables.al",
        "std/graphics/font/font_name.al",
        "std/graphics/font/font_scratch.al",
        "std/graphics/font/font_contour.al",
        "std/graphics/font/font_draw.al",
        "std/graphics/font/utf8_decoder.al",
        "std/graphics/sdf/signed_distance.al",
        "std/observation/undo_history.al",
        "std/ui/motion/transition_identity.al",
        "std/ui/motion/transition_shape.al",
        "std/ui/motion/symbol_transition.al",
        "std/ui/motion/symbol_outline_bridge.al",
        "std/ui/motion/symbol_renderer.al",
        "std/ui/motion/color_transition.al",
        "std/ui/motion/frame_pacer.al",
        "std/ui/window/platform_kit.al",
        "std/ui/dsl/accessibility_tree.al",
        "std/ui/dsl/commands.al",
        "std/ui/dsl/environment.al",
        "std/ui/dsl/kit_bridge.al",
        "std/ui/dsl/menu_dsl.al",
        "std/ui/dsl/scene_dsl.al"
    ]

    private static let u1TransitionModules: [String] = [
        "std/crypto/obfuscation.al",
        "std/ui/motion/transition_identity.al",
        "std/ui/motion/transition_shape.al",
        "std/ui/motion/symbol_transition.al",
        "std/ui/motion/symbol_outline_bridge.al",
        "std/ui/motion/symbol_renderer.al",
        "std/ui/motion/color_transition.al",
        "std/ui/motion/frame_pacer.al",
        "std/ui/window/platform_kit.al",
        "std/ui/dsl/accessibility_tree.al",
        "std/ui/dsl/commands.al",
        "std/ui/dsl/environment.al",
        "std/ui/dsl/menu_dsl.al",
        "std/ui/dsl/scene_dsl.al"
    ]

    @Test("All split single-primary-type & U1 std/ui modules pass strict AlLinter, Checker, and FormalSAT Verifier")
    func testSplitUIModulesClean() throws {
        for rel in Self.splitUIModules {
            let path = Self.repoRoot.appendingPathComponent(rel).path
            let source = try String(contentsOfFile: path, encoding: .utf8)
            let parsed = try Parser.parse(source)
            let violations = AlLinter.lint(source: source, module: parsed)
            #expect(violations.isEmpty, "\(rel) lint violations: \(violations)")
            let checked = Checker.check(ModuleLoader.resolve(parsed, filePath: path))
            #expect(checked.isValid, "\(rel) check failed: \(checked.diagnostics)")
            let report = Verifier.verify(checked)
            #expect(report.allProven, "\(rel) verify failed: \(report.receipts.filter { $0.status != .proven })")
        }
    }

    @Test("U1 symbol- & shape-aware transition suites pass headless execution")
    func testU1TransitionSuitesPass() throws {
        for rel in Self.u1TransitionModules {
            let path = Self.repoRoot.appendingPathComponent(rel).path
            let source = try String(contentsOfFile: path, encoding: .utf8)
            let checked = Checker.check(ModuleLoader.resolve(try Parser.parse(source), filePath: path))
            #expect(checked.isValid, "\(rel) check failed: \(checked.diagnostics)")
            let outcomes = try AlTestRunner.runTests(checked)
            #expect(!outcomes.isEmpty, "\(rel) must contain at least one test")
            for outcome in outcomes {
                #expect(outcome.passed, "\(rel) test '\(outcome.name)' failed")
            }
        }

        // RT-22 CRITICAL-1 regression: importing transition_identity (which imports protocols.Animatable)
        // alongside transition_shape (Interpolatable) and scene_dsl must check cleanly with zero collision.
        let combinedProbe = """
            mod probe.rt22_combined
            use al.std.ui.motion.transition_identity
            use al.std.ui.motion.transition_shape
            use al.std.ui.motion.symbol_transition
            use al.std.ui.dsl.scene_dsl
            pub fun main() -> i32 {
                let _g: WindowGroup = WindowGroup().liquidGlass(.regular)
                0
            }
            """
        let probePath = Self.repoRoot.appendingPathComponent("examples/_rt22_combined_probe.al").path
        let probeChecked = Checker.check(ModuleLoader.resolve(try Parser.parse(combinedProbe), filePath: probePath))
        #expect(probeChecked.isValid, "Combined transition + scene_dsl import failed: \(probeChecked.diagnostics)")
    }

    @Test("Safe user modules cannot invoke effects-unsafe ObjC dispatch or SwissLayout.setCtrl")
    func testUnsafeStdlibPrimitivesRejectedInSafeModules() throws {
        let unsafeDispatchProbes: [(String, String)] = [
            (
                "send1UInt",
                """
                mod probe.rt24_send1
                use al.std.platform.objc.objc_object
                use al.std.platform.objc.objc_runtime
                pub fun main() -> i32 {
                    let cls: ObjCClass = ObjCRuntime.lookupClass("NSString", image: .foundation)
                    let _s: ObjCObject = cls.send1UInt("stringWithUTF8String:", 0x4141)
                    0
                }
                """
            ),
            (
                "releaseObject",
                """
                mod probe.rt24_uaf
                use al.std.platform.objc.objc_object
                use al.std.platform.objc.objc_runtime
                pub fun main() -> i32 {
                    let obj: ObjCObject = ObjCRuntime.lookupClass("NSObject").allocInit()
                    obj.releaseObject()
                    0
                }
                """
            ),
            (
                "setUIntIfSupported",
                """
                mod probe.rt24_setuint
                use al.std.platform.objc.objc_object
                use al.std.platform.objc.objc_runtime
                pub fun main() -> i32 {
                    let _ok: bool = ObjCRuntime.setUIntIfSupported(ObjCObject.null(), selector: "addObject:", value: 1)
                    0
                }
                """
            ),
            (
                "swissSetCtrl",
                """
                mod probe.rt_swiss_write
                use al.std.collections.swiss_layout
                pub fun main() -> i32 {
                    SwissLayout.setCtrl(0x4141_4141, slot: 0, bucketCount: 16, tag: 0xAA)
                    0
                }
                """
            )
        ]
        for (label, src) in unsafeDispatchProbes {
            let p = Self.repoRoot.appendingPathComponent("examples/_rt24_\(label).al").path
            let c = Checker.check(ModuleLoader.resolve(try Parser.parse(src), filePath: p))
            #expect(!c.isValid, "safe caller must not invoke \(label)")
        }
    }

    @Test("RT-17: linear FontFace/FontAtlas, exact packKey, strict UTF-8")
    func testRT17CoreFontHardening() throws {
        // RT-17 CRITICAL-1: Calling data.release() after FontFace.parse(move data) must be rejected at compile time.
        let uafProbe = """
            mod probe.rt17_uaf
            use al.std.graphics.font.font_io
            use al.std.graphics.font.font
            use al.std.graphics.font.font_raster
            pub fun main() -> i32 {
                let data: FontData = do { try FontCatalog.load(.system) } catch _ { return 1 }
                let face: FontFace = do { try FontFace.parse(consume data) } catch _ { return 2 }
                let atlas: FontAtlas = FontAtlas(consume face)
                defer { atlas.release() }
                data.release()
                0
            }
            """
        let uafPath = Self.repoRoot.appendingPathComponent("examples/_rt17_uaf_probe.al").path
        let uafChecked = Checker.check(ModuleLoader.resolve(try Parser.parse(uafProbe), filePath: uafPath))
        #expect(!uafChecked.isValid, "Linear ownership must reject data.release() after FontFace.parse(move data)")

        // RT-17 HIGH-4 + HIGH-5 runtime invariants: distinct 24px vs 25px keys + strict UTF-8 decoding.
        let runtimeProbe = """
            mod probe.rt17_runtime
            use al.std.graphics.font.font_io
            use al.std.graphics.font.font
            use al.std.graphics.font.font_raster
            use al.std.graphics.font.utf8_decoder
            suite "RT-17 runtime" {
                throws test "distinct 24px/25px atlas slots and strict UTF-8 rejection" {
                    var overlong = Span<u8>(capacity: 3)
                    overlong[0] = 0xE0
                    overlong[1] = 0x80
                    overlong[2] = 0x80
                    var surr = Span<u8>(capacity: 3)
                    surr[0] = 0xED
                    surr[1] = 0xA0
                    surr[2] = 0x80
                    var high = Span<u8>(capacity: 4)
                    high[0] = 0xF4
                    high[1] = 0x90
                    high[2] = 0x80
                    high[3] = 0x80
                    let s1: UTF8Scalar = UTF8Decoder.nextSpan(overlong, at: 0)
                    let s2: UTF8Scalar = UTF8Decoder.nextSpan(surr, at: 0)
                    let s3: UTF8Scalar = UTF8Decoder.nextSpan(high, at: 0)
                    let utf8Ok: bool = s1.codePoint == 0xFFFD && s2.codePoint == 0xFFFD && s3.codePoint == 0xFFFD
                    let fontOk: bool = do {
                        let data: FontData = try FontCatalog.load(.system)
                        let face: FontFace = try FontFace.parse(consume data)
                        let atlas: FontAtlas = FontAtlas(consume face)
                        defer { atlas.release() }
                        let g24: BakedGlyph = atlas.glyph(codePoint: 65, pixelSize: 24)
                        let g25: BakedGlyph = atlas.glyph(codePoint: 65, pixelSize: 25)
                        g25.advance > g24.advance && (g24.atlasX != g25.atlasX || g24.atlasY != g25.atlasY)
                    } catch _ {
                        Target.os == .linux
                    }
                    fontOk && utf8Ok
                }
            }
            """
        let rtPath = Self.repoRoot.appendingPathComponent("examples/_rt17_rt_probe.al").path
        let rtChecked = Checker.check(ModuleLoader.resolve(try Parser.parse(runtimeProbe), filePath: rtPath))
        #expect(rtChecked.isValid, "RT-17 runtime probe check failed: \(rtChecked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(rtChecked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }
}
