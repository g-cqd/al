import AlCheck
import AlEmitC
import AlEmitLLVM
import AlLink
import AlLint
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("std/ui: Pure-al SwiftUI-grade UI, Metal Window Host & 4-Pass Audit Invariants")
struct StdlibUITests {
    private static let repoRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let headlessModules: [String] = [
        "std/math/float_math.al",
        "std/math/geometry.al",
        "std/ui/motion/animation.al",
        "std/graphics/render/protocols.al",
        "std/graphics/render/render.al",
        "std/graphics/render/glyph.al",
        "std/graphics/render/raster.al",
        "std/ui/core/input.al",
        "std/ui/core/layout.al",
        "std/graphics/font/font.al",
        "std/graphics/font/font_gpos.al",
        "std/graphics/font/text_layout.al",
        "std/ui/core/concentric.al",
        "std/ui/motion/scroll_physics.al",
        "std/graphics/render/material.al",
        "std/ui/window/render_backend.al",
        "std/graphics/font/unicode_map.al",
        "std/ui/dsl/dsl.al",
        "examples/calc_engine.al"
    ]

    private static let allUIModules: [String] =
        headlessModules + [
            "std/ui/motion/scroll_metrics.al",
            "std/ui/window/window_backdrop.al",
            "std/graphics/render/cpu_blur.al",
            "std/graphics/render/cpu_backdrop.al",
            "std/ui/window/cpu_window.al",
            "std/graphics/font/font_io.al",
            "std/graphics/font/font_outline.al",
            "std/graphics/font/font_scanline.al",
            "std/graphics/font/font_raster.al",
            "std/graphics/font/font_discovery.al",
            "std/ui/core/arena.al",
            "std/ui/core/engine.al",
            "std/ui/core/paint.al",
            "std/ui/dsl/view.al",
            "std/graphics/render/metal_renderer.al",
            "std/ui/window/window.al",
            "examples/ui_window.al",
            "examples/ui_calculator.al",
            "examples/ui_font_showcase.al",
            "examples/font_book_views.al",
            "examples/font_book_input.al",
            "examples/ui_font_book.al",
            "examples/ui_materials_studio.al"
        ]

    @Test("All std/ui modules and examples/ui_window.al pass strict AlLinter, Checker, and FormalSAT Verifier")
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
        "All 9 headless std/ui test suites execute and pass (math, geometry, springs, protocols, render, glyph, raster, input, layout)"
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

    @Test("examples/ui_window.al, ui_calculator.al, and ui_font_showcase.al emit exact Metal/AppKit/LiveResize IR")
    func testWindowAndCalculatorExamplesEmitExactMetalAndAppKitIR() throws {
        for rel in ["examples/ui_window.al", "examples/ui_calculator.al", "examples/ui_font_showcase.al"] {
            let url = Self.repoRoot.appendingPathComponent(rel)
            let src = try String(contentsOf: url, encoding: .utf8)
            let resolved = ModuleLoader.resolve(try Parser.parse(src), filePath: url.path)
            let checked = Checker.check(resolved, target: LLVMEmitter.TargetPlatform.darwinArm64.toTargetFacts())
            #expect(checked.isValid, "\(rel) diagnostics: \(checked.diagnostics)")
            let ir = LLVMEmitter.emit(checked, platform: .darwinArm64)
            #expect(ir.contains("@objc_autoreleasePoolPush"))
            #expect(ir.contains("@objc_autoreleasePoolPop"))
            #expect(ir.contains("@objc_getClass"))
            #expect(ir.contains("@MTLCreateSystemDefaultDevice"))
            #expect(ir.contains("@__al_attach_resize_delegate"))
            #expect(ir.contains("{ double, double }"))
            #expect(ir.contains("{ double, double, double, double }"))
            #expect(ir.contains("CAMetalLayer"))
            #expect(ir.contains("NSWindow"))
            #expect(ir.contains("@llvm.sqrt.f32"))
        }
    }

    private static let rt13Probes: [(String, String, String)] = [
        (
            "safe calling GlyphAtlas.populateRGBA8Raw",
            """
            mod probe.rt13_glyph
            use al.std.graphics.render.glyph
            pub fun main() -> i32 {
                GlyphAtlas.populateRGBA8Raw(destinationPointer: 0x4141_4141)
                0
            }
            """,
            "requires 'effects unsafe' or an 'unsafe { ... }' block"
        ),
        (
            "safe calling MetalUIRenderer.releaseHandles",
            """
            mod probe.rt13_metal
            use al.std.graphics.render.metal_renderer
            pub fun main() -> i32 {
                MetalUIRenderer.releaseHandles(
                    device: 0x4141_4141, queue: 0, pipeline: 0, atlasBuffer: 0, atlasTexture: 0, commandBuffer: 0
                )
                0
            }
            """,
            "requires 'effects unsafe' or an 'unsafe { ... }' block"
        ),
        (
            "safe calling allocateZeroed",
            """
            mod probe.rt13_alloc
            use al.std.graphics.render.render
            pub fun main() -> i32 {
                let _p: u64 = allocateZeroed(16, stride: 4)
                0
            }
            """,
            "requires 'effects unsafe' or an 'unsafe { ... }' block"
        ),
        (
            "safe forging Framebuffer(pixels:) memberwise",
            """
            mod probe.rt13_ctor
            use al.std.graphics.render.raster
            pub fun main() -> i32 {
                let fake: Framebuffer = Framebuffer(pixels: 0x4141_4141, width: 10, height: 10)
                fake.clear(0)
                fake.release()
                0
            }
            """,
            "initializer"
        ),
        (
            "proven calling effects-unsafe inside unsafe block without signature effect",
            """
            proven mod probe.rt13_proven
            use al.std.graphics.render.glyph
            pub fun main() -> i32 {
                unsafe { GlyphAtlas.populateRGBA8Raw(destinationPointer: 0x4141_4141) }
                0
            }
            """,
            "proven module requires 'effects unsafe'"
        ),
        (
            "sealed calling effects-unsafe",
            """
            sealed mod probe.rt13_sealed
            use al.std.graphics.render.glyph
            pub fun main() -> i32 {
                GlyphAtlas.populateRGBA8Raw(destinationPointer: 0x4141_4141)
                0
            }
            """,
            "sealed module forbids raw unsafe primitive"
        )
    ]

    @Test(
        "RT-13 Negative-Oracle: safe, proven, and sealed callers cannot invoke effects-unsafe UI helpers or forge linear handles"
    )
    func testRT13NegativeOracleRejectsForgedPointersAndUnsafeCalls() throws {
        let anchorPath = Self.repoRoot.appendingPathComponent("examples/ui_window.al").path
        for (label, src, expectedMsg) in Self.rt13Probes {
            let parsed = try Parser.parse(src)
            let resolved = ModuleLoader.resolve(parsed, filePath: anchorPath)
            let checked = Checker.check(resolved)
            #expect(!checked.isValid, "\(label) MUST be rejected by Checker")
            #expect(
                checked.diagnostics.contains { $0.message.contains(expectedMsg) },
                "\(label) diagnostics did not contain '\(expectedMsg)': \(checked.diagnostics)"
            )
        }
    }

    @Test(
        "RT-13 HIGH-2 + Math.sqrt32/64: huge IntegerRect damage never traps and Math.sqrt emits hardware LLVM/C11 intrinsics"
    )
    func testRT13OverflowSafetyAndHardwareSqrtBackends() throws {
        let src = """
            mod probe.rt13_overflow
            use al.std.math.geometry
            use al.std.graphics.render.render
            use al.std.graphics.render.raster

            pub fun sqrtPair(_ a: f32, _ b: f64) -> f64 {
                (Math.sqrt32(a) as f64) + Math.sqrt64(b)
            }

            suite "RT-13 overflow & union safety" {
                test "huge damage rect 2e9 + 2e9 returns 0 shaded pixels without SIGTRAP" {
                    let dl: DisplayList = DisplayList(capacity: 8)
                    let fb: Framebuffer = Framebuffer(width: 16, height: 16)
                    defer {
                        dl.release()
                        fb.release()
                    }
                    dl.reset(width: 16.0, height: 16.0)
                    let _ok: bool = dl.squircle(Rect(x: 0.0, y: 0.0, width: 16.0, height: 16.0), color: 0xFFFF_FFFF, radius: 4.0)
                    let huge: IntegerRect = IntegerRect(x: 2_000_000_000, y: 0, width: 2_000_000_000, height: 10)
                    let shaded: u64 = fb.draw(dl, damage: huge, scale: 1.0)
                    let u: IntegerRect = huge.union(IntegerRect(x: 0, y: 0, width: 16, height: 16))
                    shaded == 0 && u.width > 0 && u.height > 0 && sqrtPair(9.0, 16.0) > 6.9
                }
            }
            """
        let anchorPath = Self.repoRoot.appendingPathComponent("examples/ui_window.al").path
        let resolved = ModuleLoader.resolve(try Parser.parse(src), filePath: anchorPath)
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        let llvmIR = LLVMEmitter.emit(checked, platform: .darwinArm64)
        #expect(llvmIR.contains("@llvm.sqrt.f32"))
        #expect(llvmIR.contains("@llvm.sqrt.f64"))
        let c11 = CEmitter.emit(checked)
        #expect(c11.contains("__builtin_sqrtf("))
        #expect(c11.contains("__builtin_sqrt("))
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test(
        "RT-14 CRITICAL-1: effects-unsafe instance methods, chained calls, initializers, and fn values are rejected in safe/proven"
    )
    func testRT14InstanceMethodAndFnValueUnsafeEnforcement() throws {
        for (label, src, expected) in Self.rt14Cases {
            let checked = Checker.check(try Parser.parse(src))
            #expect(!checked.isValid, "\(label) MUST be rejected")
            #expect(
                checked.diagnostics.contains { $0.message.contains(expected) },
                "\(label) missing '\(expected)': \(checked.diagnostics)"
            )
        }
        let okSrc = """
            mod p_ok
            \(Self.rt14UnsafeDecls)
            pub fun main() -> i32 {
                let b: Bomb = makeBomb(1)
                unsafe { b.detonate() as i32 }
            }
            """
        let okChecked = Checker.check(try Parser.parse(okSrc))
        #expect(
            okChecked.isValid,
            "safe caller wrapping b.detonate() in unsafe block must pass: \(okChecked.diagnostics)"
        )
    }

    @Test(
        "SOTA stdlib kernels (Radix-2^44 Poly1305, Mula-Lemire Base64, Keiser-Lemire UTF8) pass lint, 100% FormalSAT, and tests"
    )
    func testSOTAStdlibKernelsLintProveAndPass() throws {
        let kernels = [
            "std/crypto/poly1305.al",
            "std/text/encoding/base64.al",
            "std/text/utf8.al"
        ]
        for rel in kernels {
            let url = Self.repoRoot.appendingPathComponent(rel)
            let src = try String(contentsOf: url, encoding: .utf8)
            let parsed = try Parser.parse(src)
            let violations = AlLinter.lint(source: src, module: parsed)
            #expect(violations.isEmpty, "\(rel) lint violations: \(violations)")

            let resolved = ModuleLoader.resolve(parsed, filePath: url.path)
            let checked = Checker.check(resolved)
            #expect(checked.isValid, "\(rel) check diagnostics: \(checked.diagnostics)")

            let report = Verifier.verify(checked)
            #expect(report.allProven, "\(rel) failed FormalSAT: \(report.receipts.filter { $0.status != .proven })")

            let outcomes = try AlTestRunner.runTests(checked)
            #expect(!outcomes.isEmpty)
            for outcome in outcomes {
                #expect(outcome.passed, "\(rel) test '\(outcome.name)' failed")
            }
        }
    }
}

extension StdlibUITests {
    fileprivate static let rt14UnsafeDecls: String = """
        pub struct Bomb {
            pub let addr: u64
            pub init(safeAddress addr: u64) { Self(addr: addr) }
            pub init(unsafeAddress addr: u64) spec { effects unsafe, no_alloc, no_recursion } { Self(addr: addr) }
            pub fun detonate() -> u64 spec { effects unsafe, no_alloc, no_recursion } {
                unsafe { UnsafeRawBuffer.store<u8>(self.addr, at: 0, 0x41) }
                0
            }
            pub static fun rawWrite(_ addr: u64) -> u64 spec { effects unsafe, no_alloc, no_recursion } {
                unsafe { UnsafeRawBuffer.store<u8>(addr, at: 0, 0x41) }
                0
            }
        }
        pub struct Wrapper { pub let b: Bomb }
        pub fun makeBomb(_ addr: u64) -> Bomb { Bomb(safeAddress: addr) }
        pub fun apply(_ f: (u64) -> u64, _ x: u64) -> u64 { f(x) }
        pub fun rawFreeFn(_ addr: u64) -> u64 spec { effects unsafe, no_alloc, no_recursion } {
            unsafe { UnsafeRawBuffer.store<u8>(addr, at: 0, 0x41) }
            0
        }
        """

    fileprivate static let rt14Cases: [(String, String, String)] = [
        (
            "safe instance method b.detonate()",
            "mod p1\n\(rt14UnsafeDecls)\npub fun main() -> i32 { let b: Bomb = makeBomb(1)\nb.detonate() as i32 }",
            "Bomb.detonate"
        ),
        (
            "safe chained w.b.detonate()",
            "mod p2\n\(rt14UnsafeDecls)\npub fun main() -> i32 { let w: Wrapper = Wrapper(b: makeBomb(1))\nw.b.detonate() as i32 }",
            "Bomb.detonate"
        ),
        (
            "safe return-value receiver makeBomb().detonate()",
            "mod p3\n\(rt14UnsafeDecls)\npub fun main() -> i32 { makeBomb(1).detonate() as i32 }",
            "Bomb.detonate"
        ),
        (
            "safe unsafe init Bomb(unsafeAddress:)",
            "mod p4\n\(rt14UnsafeDecls)\npub fun main() -> i32 { let _b: Bomb = Bomb(unsafeAddress: 1)\n0 }",
            "Bomb.init"
        ),
        (
            "safe passing effects-unsafe free function as value",
            "mod p5\n\(rt14UnsafeDecls)\npub fun main() -> i32 { apply(rawFreeFn, 1) as i32 }",
            "rawFreeFn"
        ),
        (
            "safe passing effects-unsafe static method as value",
            "mod p6\n\(rt14UnsafeDecls)\npub fun main() -> i32 { apply(Bomb.rawWrite, 1) as i32 }",
            "Bomb.rawWrite"
        ),
        (
            "proven instance method inside unsafe block without signature effect",
            "proven mod p7\n\(rt14UnsafeDecls)\npub fun run() -> u64 spec { effects no_alloc } { let b: Bomb = makeBomb(1)\nunsafe { b.detonate() } }",
            "proven module requires 'effects unsafe'"
        ),
        (
            "RT-15 CRITICAL-1: sealed generic function using UnsafeRawBuffer",
            "sealed mod p8\npub fun sneaky<T>(_ x: T) -> u64 spec { effects no_alloc, no_recursion } { UnsafeRawBuffer.store<u8>(1, at: 0, 1)\n0 }\npub fun main() -> i32 spec { effects no_alloc, no_recursion } { let a: u64 = 1\nsneaky(a) as i32 }",
            "sealed module forbids raw unsafe primitive"
        ),
        (
            "RT-15 HIGH-2: safe calling effects-unsafe computed property getter",
            "mod p9\npub struct Trap { pub let addr: u64\npub var boom: u64 { get spec { effects unsafe, no_alloc, no_recursion } { unsafe { UnsafeRawBuffer.store<u8>(self.addr, at: 0, 1) }\n0 } } }\npub fun main() -> i32 { let t: Trap = Trap(addr: 1)\nt.boom as i32 }",
            "Trap.__get_boom"
        )
    ]
}
