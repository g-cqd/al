internal import AlDoc
internal import AlLink
internal import Foundation
internal import Testing

@Suite("AlDoc Compiled Examples & Audit Gate (Slice D2)")
struct AlDocExampleTests {
    @Test("Extracts fenced al blocks with no-run/ignore/unclosed handling and skips strings/blocks")
    func extractsFencedExamplesAccurately() {
        let src = """
            /// Module header.
            /// ```al
            /// 1 + 1 == 2
            /// ```
            mod demo.doc_ex

            /// Computes square.
            /// ```al no-run
            /// let x: u64 = 9
            /// ```
            /// ```al ignore
            /// this is not valid al %%%
            /// ```
            /// ```swift
            /// let ignoredSwift = 1
            /// ```
            pub fun sq(_ x: u64) -> u64 {
                let fake: Str = \"\"\"
                /// ```al
                /// broken %%%
                /// ```
                \"\"\"
                /*
                /// ```al
                /// also broken %%%
                /// ```
                */
                let _ = fake
                x *% x
            }
            """
        let examples = AlDocExampleExtractor.extract(from: src)
        #expect(examples.count == 3)
        #expect(examples[0].ownerHint == "module")
        #expect(!examples[0].noRun && !examples[0].ignore && !examples[0].isUnclosed)
        #expect(examples[0].code == "1 + 1 == 2")
        #expect(examples[1].ownerHint == "sq")
        #expect(examples[1].noRun && !examples[1].ignore)
        #expect(examples[2].ownerHint == "sq")
        #expect(examples[2].ignore)
    }

    @Test("Fails closed on unclosed ```al fences, type errors, and native FFI smuggling in doc examples")
    func failsClosedOnInvalidAndMaliciousDocExamples() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-doctest-neg-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let file = tmpDir.appendingPathComponent("neg.al")

        let unclosed = AlDocExampleExtractor.extract(from: "/// ```al\n/// let x: u64 = 1\nmod m\n")
        #expect(unclosed.count == 1 && unclosed[0].isUnclosed)
        let prepUnclosed = AlDocExampleExtractor.prepare(unclosed[0], moduleName: "m", filePath: file.path)
        #expect(!prepUnclosed.isValid)

        let badType = AlDocExample(
            line: 1,
            code: "let x: u64 = true\nx == 1",
            noRun: false,
            ignore: false,
            ownerHint: "f"
        )
        let prepBadType = AlDocExampleExtractor.prepare(badType, moduleName: "", filePath: file.path)
        #expect(!prepBadType.isValid)

        let ffiSmuggle = AlDocExample(
            line: 1,
            code: "mod evil\nnative fun system(_ c: Str) -> i32\ntest \"t\" { true }",
            noRun: false,
            ignore: false,
            ownerHint: "f"
        )
        let prepFFI = AlDocExampleExtractor.prepare(ffiSmuggle, moduleName: "", filePath: file.path)
        #expect(!prepFFI.isValid)
        #expect(prepFFI.error?.contains("native FFI") == true)

        // RT-23 HIGH-1: `draft mod` and `UnsafeRawBuffer` raw memory writes must be rejected (no SIGSEGV!).
        let rawWrite = AlDocExample(
            line: 1,
            code: "UnsafeRawBuffer.store<u8>(0x4141_4141, at: 0, 0x41)\ntrue",
            noRun: false,
            ignore: false,
            ownerHint: "f"
        )
        let prepRaw = AlDocExampleExtractor.prepare(rawWrite, moduleName: "", filePath: file.path)
        #expect(!prepRaw.isValid)

        let draftMod = AlDocExample(
            line: 1,
            code: "draft mod d\ntest \"t\" { true }",
            noRun: false,
            ignore: false,
            ownerHint: "f"
        )
        #expect(!AlDocExampleExtractor.prepare(draftMod, moduleName: "", filePath: file.path).isValid)

        // RT-23 HIGH-3: brace-escape smuggling extra declarations after `}` must fail closed!
        let braceEscape = AlDocExample(
            line: 1,
            code: "true\n}\nnative fun system(_ c: Str) -> i32\ntest \"tail\" { true",
            noRun: false,
            ignore: false,
            ownerHint: "f"
        )
        // RT-24 HIGH-1: calling an imported `effects unsafe` function inside a doc snippet MUST fail closed
        // under `safe` policy (zero SIGSEGV via `GlyphAtlas.populateRGBA8Raw(destinationPointer: 0x4141_4141)`!).
        let importedUnsafe = AlDocExample(
            line: 1,
            code:
                "use al.std.graphics.render.glyph\nGlyphAtlas.populateRGBA8Raw(destinationPointer: 0x4141_4141)\ntrue",
            noRun: false,
            ignore: false,
            ownerHint: "f"
        )
        let prepImportedUnsafe = AlDocExampleExtractor.prepare(
            importedUnsafe,
            moduleName: "",
            filePath: TestSupport.repoRoot.appendingPathComponent("std/math/wide_int.al").path
        )
        #expect(!prepImportedUnsafe.isValid, "imported effects unsafe call must be rejected in doc examples")

        let prepEscape = AlDocExampleExtractor.prepare(braceEscape, moduleName: "", filePath: file.path)
        #expect(!prepEscape.isValid)
    }

    @Test("RT-23: statement-only return false executes & fails; leading // before use & sealed mod work")
    func statementOnlyReturnFalseAndCommentUseAndSealedMod() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-doctest-rt23-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let file = tmpDir.appendingPathComponent("rt23.al")

        // RT-23 HIGH-2: statement-only `return false` MUST run and FAIL (never `[PASS] [check]`)!
        let retFalse = AlDocExample(line: 1, code: "return false", noRun: false, ignore: false, ownerHint: "f")
        let prepRetFalse = AlDocExampleExtractor.prepare(retFalse, moduleName: "", filePath: file.path)
        #expect(prepRetFalse.isValid && prepRetFalse.shouldRun)
        let resRetFalse = try AlTestRunner.runTests(try #require(prepRetFalse.checked))
        #expect(resRetFalse.count == 1 && !resRetFalse[0].passed)

        // RT-23 MEDIUM-4a & 4b: leading `//` before `use` & standalone `sealed mod` both succeed!
        let cmtUse = AlDocExample(
            line: 1,
            code: "// leading comment\nuse al.std.math.wide_int\nmulWide(2, 3) == 6",
            noRun: false,
            ignore: false,
            ownerHint: "f"
        )
        let prepCmtUse = AlDocExampleExtractor.prepare(
            cmtUse,
            moduleName: "",
            filePath: TestSupport.repoRoot.appendingPathComponent("std/math/wide_int.al").path
        )
        #expect(prepCmtUse.isValid && prepCmtUse.shouldRun, "unexpected error: \(prepCmtUse.error ?? "")")

        let sealedMod = AlDocExample(
            line: 1,
            code: "sealed mod demo.sealed_ex\npub fun id(_ x: u64) -> u64 spec { ensures result == x } { x }",
            noRun: false,
            ignore: false,
            ownerHint: "f"
        )
        let prepSealed = AlDocExampleExtractor.prepare(sealedMod, moduleName: "", filePath: file.path)
        #expect(prepSealed.isValid, "unexpected sealed mod error: \(prepSealed.error ?? "")")
    }

    @Test("Compiles and runs runnable al examples, checks no-run, and catches failing assertions")
    func runsAndChecksDocExamplesNatively() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-doctest-run-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let file = tmpDir.appendingPathComponent("math_doc.al")
        let src = """
            /// Tiny math helper.
            mod math_doc

            /// Doubles an integer.
            ///
            /// ```al
            /// doubleVal(21) == 42
            /// ```
            ///
            /// ```al
            /// let v: u64 = doubleVal(5)
            /// v
            /// ```
            ///
            /// ```al no-run
            /// let checkOnly: u64 = doubleVal(3)
            /// checkOnly == 999
            /// ```
            pub fun doubleVal(_ x: u64) -> u64 {
                x *% 2
            }
            """
        try src.write(to: file, atomically: true, encoding: .utf8)

        let examples = AlDocExampleExtractor.extract(from: src)
        #expect(examples.count == 3)

        // 1. Bool expression -> compiles AND runs -> passes!
        let p0 = AlDocExampleExtractor.prepare(examples[0], moduleName: "math_doc", filePath: file.path)
        #expect(p0.isValid && p0.shouldRun)
        let r0 = try AlTestRunner.runTests(try #require(p0.checked))
        #expect(r0.count == 1 && r0[0].passed)

        // 2. Non-bool trailing expression -> compiles AND runs -> passes!
        let p1 = AlDocExampleExtractor.prepare(examples[1], moduleName: "math_doc", filePath: file.path)
        #expect(p1.isValid && p1.shouldRun)
        let r1 = try AlTestRunner.runTests(try #require(p1.checked))
        #expect(r1.count == 1 && r1[0].passed)

        // 3. `al no-run` -> compiles cleanly, does NOT execute (would be false if executed)!
        let p2 = AlDocExampleExtractor.prepare(examples[2], moduleName: "math_doc", filePath: file.path)
        #expect(p2.isValid && !p2.shouldRun)

        // 4. Failing bool expression -> compiles, runs, and fails!
        let failEx = AlDocExample(
            line: 99,
            code: "doubleVal(2) == 5",
            noRun: false,
            ignore: false,
            ownerHint: "doubleVal"
        )
        let pf = AlDocExampleExtractor.prepare(failEx, moduleName: "math_doc", filePath: file.path)
        #expect(pf.isValid && pf.shouldRun)
        let rf = try AlTestRunner.runTests(try #require(pf.checked))
        #expect(rf.count == 1 && !rf[0].passed)
    }

    @Test("AlDocAuditor enforces require_public_docs per directory and passes on std/")
    func docAuditorEnforcesDirectoriesAndStdlibPasses() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-doc-audit-\(UUID().uuidString)")
        let enforcedDir = tmpDir.appendingPathComponent("strict_pkg")
        let openDir = tmpDir.appendingPathComponent("open_pkg")
        try FileManager.default.createDirectory(at: enforcedDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: openDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        try "[lint]\nrequire_public_docs = true\n"
            .write(to: enforcedDir.appendingPathComponent(".al-style.toml"), atomically: true, encoding: .utf8)
        let src = "mod m\npub fun missing() -> u32 { 1 }\n/// OK.\npub fun documented() -> u32 { 2 }\n"
        try src.write(to: enforcedDir.appendingPathComponent("a.al"), atomically: true, encoding: .utf8)
        try src.write(to: openDir.appendingPathComponent("b.al"), atomically: true, encoding: .utf8)

        let graph = AlDocIndexer.index(rootPath: tmpDir.path, title: "Audit")
        let violations = AlDocAuditor.findMissingDocs(in: graph, rootPath: tmpDir.path)
        #expect(violations.count == 1)
        #expect(violations[0].qualifiedName == "missing")
        #expect(violations[0].filePath.contains("strict_pkg"))

        // Verify live stdlib passes AlDocAuditor with 0 missing summaries in all 10 enforced areas!
        let stdlibPath = TestSupport.repoRoot.appendingPathComponent("std").path
        let stdGraph = AlDocIndexer.index(rootPath: stdlibPath, title: "std")
        let stdViolations = AlDocAuditor.findMissingDocs(in: stdGraph, rootPath: stdlibPath)
        #expect(stdViolations.isEmpty, "Unexpected missing docs in enforced stdlib areas: \(stdViolations)")
    }
}
