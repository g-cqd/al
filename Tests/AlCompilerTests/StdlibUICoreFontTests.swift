import AlCheck
import AlParse
import AlTestRunner
import Foundation
import Testing

@Suite("stdlib/ui: CoreFont RT-17 Hardening & Concentric Corner Propagation")
struct StdlibUICoreFontTests {
    private static let repoRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    @Test("RT-17: linear FontFace/FontAtlas, exact packKey, strict UTF-8")
    func testRT17CoreFontHardening() throws {
        // RT-17 CRITICAL-1: Calling data.release() after FontFace.parse(move data) must be rejected at compile time.
        let uafProbe = """
            mod probe.rt17_uaf
            use al.std.ui.font_io
            use al.std.ui.font
            use al.std.ui.font_raster
            pub fun main() -> i32 {
                let data: FontData = do { try FontCatalog.load(.system) } catch _ { return 1 }
                let face: FontFace = do { try FontFace.parse(move data) } catch _ { return 2 }
                let atlas: FontAtlas = FontAtlas(move face)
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
            use al.std.ui.font_io
            use al.std.ui.font
            use al.std.ui.font_raster
            use al.std.ui.text_layout
            suite "RT-17 runtime" {
                throws test "distinct 24px/25px atlas slots and strict UTF-8 rejection" {
                    let data: FontData = try FontCatalog.load(.system)
                    let face: FontFace = try FontFace.parse(move data)
                    let atlas: FontAtlas = FontAtlas(move face)
                    defer { atlas.release() }
                    let g24: BakedGlyph = atlas.glyph(codePoint: 65, pixelSize: 24)
                    let g25: BakedGlyph = atlas.glyph(codePoint: 65, pixelSize: 25)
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
                    g25.advance > g24.advance && (g24.atlasX != g25.atlasX || g24.atlasY != g25.atlasY)
                        && s1.codePoint == 0xFFFD && s2.codePoint == 0xFFFD && s3.codePoint == 0xFFFD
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
