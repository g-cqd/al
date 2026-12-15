import AlCheck
import AlEmitLLVM
import AlLink
import AlLint
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("stdlib/ui: Pure-al SwiftUI-grade UI, Metal Window Host & 4-Pass Audit Invariants")
struct StdlibUITests {
    private static let repoRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let headlessModules: [String] = [
        "stdlib/ui/float_math.al",
        "stdlib/ui/geometry.al",
        "stdlib/ui/animation.al",
        "stdlib/ui/protocols.al",
        "stdlib/ui/render.al",
        "stdlib/ui/glyph.al",
        "stdlib/ui/raster.al",
        "stdlib/ui/input.al",
        "stdlib/ui/layout.al"
    ]

    private static let allUIModules: [String] =
        headlessModules + [
            "stdlib/ui/metal_renderer.al",
            "stdlib/ui/window.al",
            "examples/ui_window.al"
        ]

    @Test("All stdlib/ui modules and examples/ui_window.al pass strict AlLinter, Checker, and FormalSAT Verifier")
    func testAllUIModulesLintCheckAndVerify() throws {
        for rel in Self.allUIModules {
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

            // Enforce thread-4 naming conventions: 100% UnsafeRawBuffer (zero legacy RawBuf).
            #expect(!src.contains("RawBuf."), "\(rel) must use UnsafeRawBuffer, not deprecated RawBuf")
        }
    }

    @Test(
        "All 9 headless stdlib/ui test suites execute and pass (math, geometry, springs, protocols, render, glyph, raster, input, layout)"
    )
    func testAllHeadlessStdlibUISuitesPass() throws {
        for rel in Self.headlessModules {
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

    @Test("examples/ui_window.al emits exact AAPCS64 AppKit/Metal HFA ABI and autorelease pool IR")
    func testWindowExampleEmitsExactMetalAndAppKitIR() throws {
        let url = Self.repoRoot.appendingPathComponent("examples/ui_window.al")
        let src = try String(contentsOf: url, encoding: .utf8)
        let resolved = ModuleLoader.resolve(try Parser.parse(src), filePath: url.path)
        let checked = Checker.check(resolved)
        #expect(checked.isValid)
        let ir = LLVMEmitter.emit(checked, platform: .darwinArm64)
        #expect(ir.contains("@objc_autoreleasePoolPush"))
        #expect(ir.contains("@objc_autoreleasePoolPop"))
        #expect(ir.contains("@objc_getClass"))
        #expect(ir.contains("@MTLCreateSystemDefaultDevice"))
        #expect(ir.contains("{ double, double }"))
        #expect(ir.contains("{ double, double, double, double }"))
        #expect(ir.contains("CAMetalLayer"))
        #expect(ir.contains("NSWindow"))
    }
}
