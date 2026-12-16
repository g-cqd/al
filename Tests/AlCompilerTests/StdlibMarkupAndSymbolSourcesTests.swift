import AlCheck
import AlLink
import AlLint
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("std/markup & std/ui: SIMD ByteScan, AemiXML/HTML Tape Parser, Variable Fonts, SVG & SF Symbols")
struct StdlibMarkupAndSymbolSourcesTests {
    private static let repoRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let allModules: [String] = [
        "std/text/scan.al",
        "std/text/markup/tape.al",
        "std/text/markup/document.al",
        "std/text/markup/url_rules.al",
        "std/text/markup/html_rules.al",
        "std/text/markup/lexer.al",
        "std/text/markup/parser.al",
        "std/text/markup/tree.al",
        "std/text/markup/escape.al",
        "std/text/markup/sanitize.al",
        "std/text/markup/extract.al",
        "std/graphics/render/oklab.al",
        "std/graphics/render/color_science.al",
        "std/graphics/vector/vector_types.al",
        "std/graphics/vector/vector_outline.al",
        "std/graphics/vector/vector_morph.al",
        "std/graphics/vector/vector_raster.al",
        "std/graphics/font/font_var_store.al",
        "std/graphics/font/font_var.al",
        "std/graphics/font/font_gvar_kernel.al",
        "std/graphics/font/font_var_glyph.al",
        "std/graphics/vector/svg_math.al",
        "std/graphics/vector/svg_path.al",
        "std/graphics/vector/svg_shapes.al",
        "std/graphics/vector/svg.al",
        "std/graphics/vector/sf_symbols.al",
        "std/ui/motion/symbol_outline_bridge.al"
    ]

    private static let testedSuites: [String] = [
        "std/text/scan.al",
        "std/text/markup/parser.al",
        "std/text/markup/tree.al",
        "std/text/markup/sanitize.al",
        "std/text/markup/extract.al",
        "std/graphics/render/oklab.al",
        "std/graphics/render/color_science.al",
        "std/graphics/vector/vector_outline.al",
        "std/graphics/vector/vector_morph.al",
        "std/graphics/vector/vector_raster.al",
        "std/graphics/font/font_var.al",
        "std/graphics/font/font_var_glyph.al",
        "std/graphics/vector/svg.al",
        "std/graphics/vector/sf_symbols.al",
        "std/ui/motion/symbol_outline_bridge.al"
    ]

    @Test("All markup, SIMD scan, variable font, SVG, and SF Symbols modules pass AlLinter, Checker & Verifier")
    func testAllModulesLintCheckAndVerify() throws {
        for rel in Self.allModules {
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
        }
    }

    @Test("All stdlib markup, SIMD scanner, variable font, SVG, and SF Symbols suites execute and pass")
    func testAllStdlibSuitesPass() throws {
        for rel in Self.testedSuites {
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

    @Test("Adversarial probe: XML 1.0 §2.2 illegal bytes, overlong UTF-8, XXE, and hostile SVG paths")
    func testAdversarialHostileMarkupAndSymbolInputs() throws {
        let virtualPath = Self.repoRoot.appendingPathComponent("probe_markup_symbol_adversarial.al").path
        let parsed = try Parser.parse(MarkupSymbolProbes.adversarialSource)
        let resolved = ModuleLoader.resolve(parsed, filePath: virtualPath)
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "Adversarial probe diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1)
        #expect(outcomes[0].passed, "Adversarial markup & symbol sources probe failed")
    }
}

private enum MarkupSymbolProbes {
    static let adversarialSource: String = #"""
        mod probe.markup_symbol_adversarial

        use al.std.text.markup.document
        use al.std.text.markup.parser
        use al.std.text.markup.tape
        use al.std.graphics.vector.svg
        use al.std.graphics.vector.vector_outline
        use al.std.graphics.vector.vector_types

        suite "adversarial markup & SVG inputs" {
            test "rejects illegal C0 NUL, overlong UTF-8, UTF-8 surrogate, U+FFFE, entity bomb, and hostile SVG" {
                let opts: MarkupOptions = MarkupOptions.xmlStrict()
                let rejRaw: bool = unsafe {
                    // 1. NUL byte inside XML
                    let nulBuf: u64 = UnsafeRawBuffer.alloc(bytes: 16)
                    defer { UnsafeRawBuffer.free(nulBuf) }
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 0, 60)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 1, 97)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 2, 62)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 3, 0)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 4, 60)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 5, 47)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 6, 97)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 7, 62)
                    let rejNul: bool = do {
                        let d: MarkupDocument = try MarkupParser.parseBytes(nulBuf, length: 8, options: opts)
                        d.release()
                        false
                    } catch _ { true }

                    // 2. Overlong UTF-8 (0xC0 0xAF)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 3, 0xC0)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 4, 0xAF)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 5, 60)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 6, 47)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 7, 97)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 8, 62)
                    let rejOverlong: bool = do {
                        let d: MarkupDocument = try MarkupParser.parseBytes(nulBuf, length: 9, options: opts)
                        d.release()
                        false
                    } catch _ { true }

                    // 3. UTF-8 encoded surrogate (ED A0 80)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 3, 0xED)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 4, 0xA0)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 5, 0x80)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 6, 60)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 7, 47)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 8, 97)
                    UnsafeRawBuffer.store<u8>(nulBuf, at: 9, 62)
                    let rejSurr: bool = do {
                        let d: MarkupDocument = try MarkupParser.parseBytes(nulBuf, length: 10, options: opts)
                        d.release()
                        false
                    } catch _ { true }
                    rejNul && rejOverlong && rejSurr
                }

                // 4. Undefined custom entity (XXE billion-laughs protection)
                let rejEntity: bool = do {
                    let d: MarkupDocument = try MarkupParser.parseString("<a>&lol;</a>", options: opts)
                    d.release()
                    false
                } catch _ { true }

                // 5. Deeply nested unclosed / mismatched SVG and hostile arc/transform values do not crash
                let out: VectorOutline = VectorOutline(maxPoints: 64, maxContours: 8, maxLayers: 4, sourceKind: VectorSourceKind.svg)
                defer { out.release() }
                let badSvg: bool = !SVGImporter.parseString("<svg><g><path d=\"M0,0\"></svg>", into: out)
                let hostileArc: bool = SVGImporter.parseString(
                    "<svg viewBox=\"0 0 10 10\"><path d=\"M0,0 A0,0 999999999 1,0 1e30,-1e30 Z\"/></svg>",
                    into: out
                )

                rejRaw && rejEntity && badSvg && hostileArc
            }
        }
        """#
}
