internal import AemiLSP
internal import AemiText
internal import AlCheck
internal import AlDoc
internal import AlEmitC
internal import AlEmitLLVM
internal import AlLSP
internal import AlLink
internal import AlParse
internal import Foundation
internal import Testing

@Suite("S1 Handoffs: LLVM Constant Folding, C11 Constant Lowering & AlDoc/AlLSP Constant Rendering")
struct StaticConstantCodegenAndDocTests {
    @Test("LLVM folds literal & memberwise struct constants directly at their declared type (zero carrier calls)")
    func llvmFoldsLiteralAndStructAggregateConstants() throws {
        let src = """
            mod demo.llvm_const_fold

            /// Maximum byte mask.
            pub let mask: u8 = 0xFF

            /// RGB color triple.
            pub struct Color {
                pub let r: u8
                pub let g: u8
                pub let b: u8

                /// Pure red constant.
                pub static let red: Color = Color(r: 255, g: 0, b: 0)
                /// Pure white constant.
                pub static let white: Color = Color(r: mask, g: mask, b: mask)
            }

            /// Theme pairing two colors.
            pub struct Theme {
                pub let bg: Color
                pub let fg: Color

                /// Default theme built from Color constants.
                pub static let base: Theme = Theme(bg: Color.red, fg: Color.white)
            }

            pub fun probeMaskWrap() -> u8 {
                mask +% 1
            }

            pub fun probeThemeRed() -> u8 {
                let t: Theme = Theme.base
                t.bg.r
            }

            pub fun main() -> i32 {
                if probeMaskWrap() != 0 { return 1 }
                if probeThemeRed() != 255 { return 2 }
                let w: Color = Color.white
                if w.g != 255 || w.b != 255 { return 3 }
                0
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        let ir = LLVMEmitter.emit(checked)
        // Literal & memberwise struct constants MUST fold directly — zero carrier calls in callers!
        #expect(!ir.contains("call i8 @__const_mask()"))
        #expect(!ir.contains("call %Color @Color____const_red()"))
        #expect(!ir.contains("call %Color @Color____const_white()"))
        #expect(!ir.contains("call %Theme @Theme____const_base()"))
        #expect(ir.contains("{ i8 255, i8 255, i8 255 }"))

        if InProcessLLVM.isAvailable {
            #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
        }
    }

    @Test("C11 backend lowers module let, static let, sibling & struct constants and runs under clang -std=c11")
    func c11BackendCompilesAndRunsConstants() throws {
        let src = """
            mod demo.c11_consts

            pub let forwardLimit: u32 = limit +% 2
            pub let limit: u32 = 40

            pub struct Color {
                pub let r: u8
                pub let g: u8
                pub let b: u8

                pub static let red: Color = Color(r: 255, g: 0, b: 0)
                pub static let bonus: u32 = 2

                pub static fun total() -> u32 {
                    bonus +% (red.r as u32)
                }
            }

            pub fun compute() -> u32 {
                forwardLimit +% Color.total()
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        let cHeader = CEmitter.emit(checked)
        #expect(cHeader.contains("typedef struct"))
        #expect(cHeader.contains("__const_limit(void)"))
        #expect(cHeader.contains("Color____const_red(void)"))
        #expect(cHeader.contains("Color____const_bonus(void)"))

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("al-c11-const-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let hdrPath = tmp.appendingPathComponent("consts.h").path
        let mainPath = tmp.appendingPathComponent("main.c").path
        let binPath = tmp.appendingPathComponent("consts_bin").path
        try cHeader.write(toFile: hdrPath, atomically: true, encoding: .utf8)
        try """
        #include "consts.h"
        int main(void) {
            uint32_t v = compute();
            return (v == 299u && Color____const_red().r == 255u) ? 0 : 1;
        }
        """
        .write(toFile: mainPath, atomically: true, encoding: .utf8)

        let compile = try TestSupport.runProcess(
            "/usr/bin/clang",
            ["-std=c11", "-Wall", "-Werror", mainPath, "-o", binPath]
        )
        #expect(compile.status == 0, "clang failed: \(compile.stdout)")
        let run = try TestSupport.runProcess(binPath, [])
        #expect(run.status == 0)
    }

    @Test("AlDoc and AlLSP render let / static let constants with clean names, kind=constant, values & /// docs")
    func alDocAndLSPRenderConstantsCleanly() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("al-doc-const-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let src = """
            /// Constants showcase module.
            mod demo.const_docs

            /// Maximum retry count.
            pub let maxRetries: u32 = 5

            /// RGB color type.
            pub struct Color {
                /// Red channel.
                pub let r: u8
                /// Green channel.
                pub let g: u8
                /// Blue channel.
                pub let b: u8

                /// Pure red constant (explicit type).
                pub static let red: Color = Color(r: 255, g: 0, b: 0)
                /// Pure green constant (evident inferred type via Checker.constantTypes).
                pub static let green = Color(r: 0, g: 255, b: 0)
            }
            """
        let fileURL = tmp.appendingPathComponent("const_docs.al")
        try src.write(to: fileURL, atomically: true, encoding: .utf8)

        // 1. AlDocIndexer renders `constant` kind, clean names (NO `__const_`), values, inferred types, and `///` docs!
        let graph = AlDocIndexer.index(rootPath: tmp.path, title: "Const Docs")
        let mod = try #require(graph.modules.first)
        #expect(!mod.symbols.contains { $0.name.contains("__const_") || $0.signature.contains("__const_") })

        let maxRetries = try #require(mod.symbols.first { $0.qualifiedName == "maxRetries" })
        #expect(maxRetries.kind == "constant")
        #expect(maxRetries.signature == "pub let maxRetries: u32 = 5")
        #expect(maxRetries.doc.summary == "Maximum retry count.")

        let red = try #require(mod.symbols.first { $0.qualifiedName == "Color.red" })
        #expect(red.kind == "constant")
        #expect(red.signature == "pub static let red: Color = Color(r: 255, g: 0, b: 0)")
        #expect(red.doc.summary == "Pure red constant (explicit type).")

        let green = try #require(mod.symbols.first { $0.qualifiedName == "Color.green" })
        #expect(green.kind == "constant")
        #expect(green.signature == "pub static let green: Color = Color(r: 0, g: 255, b: 0)")
        #expect(green.doc.summary == "Pure green constant (evident inferred type via Checker.constantTypes).")

        // 2. AlDocumentIndex (LSP) renders `SymbolKind.constant`, clean names/inferred signatures & `///` hover docs!
        let doc = TextDocument(
            uri: DocumentURI(fileURL.absoluteString),
            languageID: "al",
            version: 1,
            bytes: Array(src.utf8),
            encoding: .utf16
        )
        let snapshot = AlDocumentIndex.analyze(doc, includeVerify: false)
        #expect(!snapshot.symbols.contains { $0.name.contains("__const_") || $0.signature.contains("__const_") })

        let lspMax = try #require(snapshot.symbols.first { $0.qualifiedName == "maxRetries" })
        #expect(lspMax.kind == .constant)
        #expect(lspMax.signature == "let maxRetries: u32")
        #expect(lspMax.documentation == "Maximum retry count.")

        let lspRed = try #require(snapshot.symbols.first { $0.qualifiedName == "Color.red" })
        #expect(lspRed.kind == .constant)
        #expect(lspRed.signature == "static let Color.red: Color")
        #expect(lspRed.documentation == "Pure red constant (explicit type).")

        let lspGreen = try #require(snapshot.symbols.first { $0.qualifiedName == "Color.green" })
        #expect(lspGreen.kind == .constant)
        #expect(lspGreen.signature == "static let Color.green: Color")
        #expect(lspGreen.documentation == "Pure green constant (evident inferred type via Checker.constantTypes).")
    }
}
