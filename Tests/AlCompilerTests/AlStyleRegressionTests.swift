internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import Foundation
internal import Testing

@Suite("al-style Mid-line Semicolons & Function-Type Void Preservation")
struct AlStyleRegressionTests {
    @Test("al-style splits mid-line ';' & '{ a; b }' blocks and preserves '() -> void' function types")
    func midLineSemicolonsAndFunctionTypeVoidPreservation() throws {
        #if os(macOS)
            guard InProcessLLVM.isAvailable else { return }
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("al-style-reg-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmp) }

            let entryURL = TestSupport.repoRoot.appendingPathComponent("bootstrap/lint/al_style.al")
            let src = try String(contentsOf: entryURL, encoding: .utf8)
            let mod = ModuleLoader.resolve(try Parser.parse(src), filePath: entryURL.path)
            let checked = Checker.check(mod)
            #expect(checked.isValid, "al_style.al check diagnostics: \(checked.diagnostics)")

            let ir = LLVMEmitter.emit(checked)
            let objPath = tmp.appendingPathComponent("al-style.o").path
            let binPath = tmp.appendingPathComponent("al-style").path
            try InProcessLLVM.compile(llvmIR: ir, outputPath: objPath, optimization: "-O3")
            try LinkerDriver.linkObjectsDirect(objectPaths: [objPath], outputPath: binPath)

            try verifyMidLineSemicolonLintAndFormat(binPath: binPath, tmp: tmp)
            try verifyMidLineSemicolonEdgeCases(binPath: binPath, tmp: tmp)
            try verifyFunctionTypeVoidPreservation(binPath: binPath, tmp: tmp)
            try verifyDirectoryConfigRatchetAndModifierDocs(binPath: binPath, tmp: tmp)
        #endif
    }

    private func verifyMidLineSemicolonLintAndFormat(binPath: String, tmp: URL) throws {
        let semiFile = tmp.appendingPathComponent("midline_semi.al")
        let semiSrc = """
            mod demo.semi

            pub fun f(_ a: bool, _ b: bool) -> u32
            spec { effects no_alloc; ensures result <= 10 } {
                var x: u32 = 1; var y: u32 = 2 // both vars
                if a { x = 3; y = 4 } else { x = 5; y = 6 }
                if a { if b { x = 7; y = 8 }; x = x +% 1 }
                let s1: Str = "keep; semi"; let s2: Str = \"\"\"keep "q"; semi\"\"\"
                let c: u32 = x /* keep /* ; */ semi */ +% y
                c
            }
            """
        try semiSrc.write(to: semiFile, atomically: true, encoding: .utf8)

        let lintBefore = try TestSupport.runProcess(binPath, ["lint", semiFile.path])
        #expect(lintBefore.status == 1)
        for line in [4, 5, 6, 7, 8] {
            #expect(lintBefore.stdout.contains(":\(line): [redundant_semicolon]"))
        }
        #expect(!lintBefore.stdout.contains(":9: [redundant_semicolon]"))

        let fixRes = try TestSupport.runProcess(binPath, ["fix", semiFile.path])
        #expect(fixRes.status == 0, "unexpected fix output: \(fixRes.stdout)")
        let chkAfter = try TestSupport.runProcess(binPath, ["check", semiFile.path])
        #expect(chkAfter.status == 0, "expected clean check after fix: \(chkAfter.stdout)")

        let formatted = try String(contentsOf: semiFile, encoding: .utf8)
        let expected = """
            mod demo.semi

            pub fun f(_ a: bool, _ b: bool) -> u32
            spec {
                effects no_alloc
                ensures result <= 10
            } {
                var x: u32 = 1
                var y: u32 = 2 // both vars
                if a {
                    x = 3
                    y = 4
                } else {
                    x = 5
                    y = 6
                }
                if a {
                    if b {
                        x = 7
                        y = 8
                    }
                    x = x +% 1
                }
                let s1: Str = "keep; semi"
                let s2: Str = \"\"\"keep "q"; semi\"\"\"
                let c: u32 = x /* keep /* ; */ semi */ +% y
                c
            }

            """
        #expect(formatted == expected)
    }

    private func verifyMidLineSemicolonEdgeCases(binPath: String, tmp: URL) throws {
        let unbalFile = tmp.appendingPathComponent("unbal_semi.al")
        let unbalSrc = "mod d\npub fun f(_ a: bool) {\n    if a { let x = 1; let y = 2\n    }\n}\n"
        try unbalSrc.write(to: unbalFile, atomically: true, encoding: .utf8)
        let fmtUnbal = try TestSupport.runProcess(binPath, ["format", unbalFile.path])
        #expect(fmtUnbal.status == 0)
        #expect(fmtUnbal.stdout.contains("if a { let x = 1; let y = 2\n"))
        let lintUnbal = try TestSupport.runProcess(binPath, ["lint", unbalFile.path])
        #expect(lintUnbal.status == 1)
        #expect(lintUnbal.stdout.contains(":3: [redundant_semicolon]"))

        let mlSafe = tmp.appendingPathComponent("ml_safe.al")
        let mlSafeSrc = """
            mod demo.ml
            pub fun ok() -> Str {
                let a: Str = \"\"\"
                // style:disable:file -- fake directive inside triple string
                let notCode = 1; let stillNotCode = 2;
                \"\"\"
                /*
                // style:disable:file -- fake directive inside block comment
                let alsoNotCode = 1; let stillNot = 2;
                */
                let realBad: u32 = 1; let realBad2: u32 = 2
                a
            }
            """
        try mlSafeSrc.write(to: mlSafe, atomically: true, encoding: .utf8)
        let lintMlSafe = try TestSupport.runProcess(binPath, ["lint", mlSafe.path])
        #expect(lintMlSafe.status == 1)
        #expect(!lintMlSafe.stdout.contains(":5:"))
        #expect(!lintMlSafe.stdout.contains(":9:"))
        #expect(lintMlSafe.stdout.contains(":11: [redundant_semicolon]"))

        let allowSemiCfg = tmp.appendingPathComponent("allow_semi.toml")
        try "no_semicolons = false\n".write(to: allowSemiCfg, atomically: true, encoding: .utf8)
        let allowSemiFile = tmp.appendingPathComponent("allow_semi.al")
        try "mod d\npub fun f() -> u32 {\n    let a: u32 = 1; let b: u32 = 2\n    a +% b\n}\n"
            .write(to: allowSemiFile, atomically: true, encoding: .utf8)
        let chkAllow = try TestSupport.runProcess(binPath, ["check", "--config", allowSemiCfg.path, allowSemiFile.path])
        #expect(chkAllow.status == 0, "expected clean check when no_semicolons=false: \(chkAllow.stdout)")
    }

    private func verifyFunctionTypeVoidPreservation(binPath: String, tmp: URL) throws {
        let fnTypeFile = tmp.appendingPathComponent("fn_type_void.al")
        let fnTypeSrc = """
            mod demo.fntype

            typealias Action = () -> void

            pub struct S {
                pub let onTap: () -> void
            }

            pub fun pushContainer(_ kind: u8, _ content: () -> void) -> u32 {
                kind as u32
            }

            pub fun multiParam(
                _ kind: u8,
                _ content: () -> void
            ) -> void {
                let cb: () -> void = content
                let _ = cb
            }

            pub fun genericWithCb<T: Copy>(_ x: T, _ cb: () -> void) -> void {
                let _ = x
            }

            pub fun makeCb(_ cb: () -> void) -> () -> void {
                cb
            }
            """
        try fnTypeSrc.write(to: fnTypeFile, atomically: true, encoding: .utf8)

        let lintRes = try TestSupport.runProcess(binPath, ["lint", fnTypeFile.path])
        #expect(lintRes.status == 1)
        for keepLine in [3, 6, 9, 15, 17, 25] {
            #expect(!lintRes.stdout.contains(":\(keepLine):"))
        }
        #expect(lintRes.stdout.contains(":16: [redundant_void_return]"))
        #expect(lintRes.stdout.contains(":21: [redundant_void_return]"))

        let fixRes = try TestSupport.runProcess(binPath, ["fix", fnTypeFile.path])
        #expect(fixRes.status == 0, "unexpected fix output: \(fixRes.stdout)")
        let chkRes = try TestSupport.runProcess(binPath, ["check", fnTypeFile.path])
        #expect(chkRes.status == 0, "expected clean check after fix: \(chkRes.stdout)")

        let out = try String(contentsOf: fnTypeFile, encoding: .utf8)
        #expect(out.contains("typealias Action = () -> void\n"))
        #expect(out.contains("pub let onTap: () -> void\n"))
        #expect(out.contains("pub fun pushContainer(_ kind: u8, _ content: () -> void) -> u32 {\n"))
        #expect(out.contains("    _ content: () -> void\n) {\n"))
        #expect(out.contains("    let cb: () -> void = content\n"))
        #expect(out.contains("pub fun genericWithCb<T: Copy>(_ x: T, _ cb: () -> void) {\n"))
        #expect(out.contains("pub fun makeCb(_ cb: () -> void) -> () -> void {\n"))
    }

    private func verifyDirectoryConfigRatchetAndModifierDocs(binPath: String, tmp: URL) throws {
        // 1. Per-directory `.al-style.toml` ratchet: enforced dir flags missing docs, sibling dir does not.
        let enforcedDir = tmp.appendingPathComponent("enforced")
        let openDir = tmp.appendingPathComponent("open")
        try FileManager.default.createDirectory(at: enforcedDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: openDir, withIntermediateDirectories: true)
        try "[lint]\nrequire_public_docs = true\n"
            .write(to: enforcedDir.appendingPathComponent(".al-style.toml"), atomically: true, encoding: .utf8)

        let undocSrc = """
            mod demo.docratchet

            /// Documented via standalone modifier line.
            target(scalar)
            pub fun okKernel(_ x: u32) -> u32 {
                x +% 1
            }

            /// Documented via nonisolated modifier line.
            nonisolated
            pub fun okNonIso() -> u32 {
                1
            }

            pub fun missingDoc() -> u32 {
                2
            }

            """
        let enforcedFile = enforcedDir.appendingPathComponent("a.al")
        let openFile = openDir.appendingPathComponent("b.al")
        try undocSrc.write(to: enforcedFile, atomically: true, encoding: .utf8)
        try undocSrc.write(to: openFile, atomically: true, encoding: .utf8)

        let lintEnforced = try TestSupport.runProcess(binPath, ["lint", enforcedFile.path])
        #expect(lintEnforced.status == 1)
        #expect(!lintEnforced.stdout.contains(":5: [missing_doc_comment]"))
        #expect(!lintEnforced.stdout.contains(":11: [missing_doc_comment]"))
        #expect(lintEnforced.stdout.contains(":15: [missing_doc_comment]"))

        let lintOpen = try TestSupport.runProcess(binPath, ["lint", openFile.path])
        #expect(lintOpen.status == 0, "expected open dir clean without require_public_docs: \(lintOpen.stdout)")

        // 2. All 11 enforced std areas pass per-directory `.al-style.toml` with 0 missing_doc_comment!
        let cleanAreas = [
            "core", "testing", "concurrency", "platform", "io",
            "text", "math", "observation", "encoding", "net", "http"
        ]
        let fm = FileManager.default
        for area in cleanAreas {
            let areaURL = TestSupport.repoRoot.appendingPathComponent("std/\(area)")
            #expect(fm.fileExists(atPath: areaURL.appendingPathComponent(".al-style.toml").path))
            let enumerator = fm.enumerator(at: areaURL, includingPropertiesForKeys: nil)
            var alFiles: [String] = []
            while let url = enumerator?.nextObject() as? URL {
                if url.pathExtension == "al" { alFiles.append(url.path) }
            }
            let res = try TestSupport.runProcess(binPath, ["lint"] + alFiles.sorted())
            #expect(
                !res.stdout.contains("[missing_doc_comment]"),
                "std/\(area) has undocumented public APIs:\n\(res.stdout)"
            )
        }
    }
}
