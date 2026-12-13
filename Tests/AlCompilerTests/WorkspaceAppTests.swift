internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlLint
internal import AlPackage
internal import AlParse
internal import Foundation
internal import Testing

@Suite("Multi-Package al.toml Workspace App (examples/log-indexer)")
struct WorkspaceAppTests {
    @Test("examples/log-indexer passes DependencyGraph check, SARIF, tree, build & executes cross-package SIMD tests")
    func logIndexerWorkspaceCheckBuildAndTest() throws {
        let wsDir = TestSupport.repoRoot.appendingPathComponent("examples/log-indexer").path
        let cacheDir = TestSupport.repoRoot.appendingPathComponent("examples/log-indexer/.al-cache").path
        let distDir = TestSupport.repoRoot.appendingPathComponent("examples/log-indexer/dist").path
        let lockFile = TestSupport.repoRoot.appendingPathComponent("examples/log-indexer/al.lock").path
        defer {
            try? FileManager.default.removeItem(atPath: cacheDir)
            try? FileManager.default.removeItem(atPath: distDir)
            try? FileManager.default.removeItem(atPath: lockFile)
        }

        // 1. DependencyGraph.check (TarjanSCC + FormalSAT capability solver) + SARIF + tree!
        let report = try DependencyGraph.check(packageDir: wsDir)
        #expect(report.isClean, "unexpected violations: \(report.violations)")
        #expect(report.topologicalOrder.map(\.name) == ["scanner", "log_indexer"])
        let sarif = report.toSARIFJSON()
        #expect(sarif.contains("\"al-pkg-check\""))

        let tree = try DependencyGraph.renderTree(packageDir: wsDir)
        #expect(tree.contains("log_indexer [proven]") && tree.contains("scanner [proven"))

        // 2. PackageBuilder builds the workspace cleanly into LLVM IR with content-addressed caching!
        let built = try PackageBuilder.build(packageDir: wsDir, target: "llvm")
        #expect(built.entries.count == 2)
        #expect(try DependencyGraph.check(packageDir: wsDir).isClean)

        // 3. Execute inline tests on log_indexer resolving `use scanner` across workspace packages!
        let libPath = TestSupport.repoRoot.appendingPathComponent("examples/log-indexer/src/lib.al").path
        let depSrcRoot = TestSupport.repoRoot.appendingPathComponent("examples/log-indexer/deps/scanner/src").path
        let parsed = try Parser.parse(try String(contentsOfFile: libPath, encoding: .utf8))
        let (resolved, diags) = ModuleLoader.resolveWithDiagnostics(
            parsed,
            filePath: libPath,
            searchRoots: [depSrcRoot]
        )
        #expect(diags.isEmpty, "import diags: \(diags)")
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "check diags: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("examples/http-server passes AlLinter, FormalSAT, and serves 4 live HTTP/1.1 loopback requests")
    func httpServerLoopbackApp() throws {
        let srcPath = TestSupport.repoRoot.appendingPathComponent("examples/http-server/src/lib.al").path
        let src = try String(contentsOfFile: srcPath, encoding: .utf8)
        let parsed = try Parser.parse(src)
        #expect(AlLinter.lint(source: src, module: parsed).isEmpty)
        let (resolved, diags) = ModuleLoader.resolveWithDiagnostics(parsed, filePath: srcPath)
        #expect(diags.isEmpty)
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "check diags: \(checked.diagnostics)")
        #if os(macOS)
            let outcomes = try AlTestRunner.runTests(checked)
            #expect(outcomes.count == 1 && outcomes[0].passed)
        #endif
    }

    @Test("AlTestRunner --filter selects matching tests and LLVMEmitter --debug emits DWARF metadata")
    func testFilterAndDwarfDebugMetadata() throws {
        let src = """
            mod test.filter_dbg
            pub fun add1(_ x: i32) -> i32 { x +% 1 }
            test "alpha test" { add1(1) == 2 }
            test "beta test" { add1(2) == 3 }
            """
        let checked = Checker.check(try Parser.parse(src))
        let onlyBeta = try AlTestRunner.runTests(checked, filter: "beta")
        #expect(onlyBeta.count == 1 && onlyBeta[0].name == "beta test" && onlyBeta[0].passed)

        let debugIR = LLVMEmitter.emit(checked, debugSourcePath: "/tmp/filter_dbg.al")
        #expect(debugIR.contains("!llvm.dbg.cu = !{!0}"))
        #expect(debugIR.contains("!DIFile(filename: \"filter_dbg.al\""))
        #expect(debugIR.contains("!DISubprogram(name: \"add1\""))
        #expect(debugIR.contains("!dbg !10"))
    }
}
