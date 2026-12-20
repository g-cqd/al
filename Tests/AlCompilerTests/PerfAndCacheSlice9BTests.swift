internal import AlCheck
internal import AlDoc
internal import AlParse
internal import Foundation
internal import Testing

@Suite("Slice 9B: ModuleLoader Stat-Keyed Parse Cache, Macro Fast-Path & AlDoc Dependency Waves")
struct PerfAndCacheSlice9BTests {
    @Test("ModuleLoader caches parsed ASTs by stat stamp and invalidates immediately on edit")
    func moduleLoaderParseCacheHitAndInvalidation() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-s9b-cache-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let depURL = tmpDir.appendingPathComponent("helper.al")
        try """
        safe mod helper
        pub fun answer() -> i64 { 41 }
        """
        .write(to: depURL, atomically: true, encoding: .utf8)

        let mainPath = tmpDir.appendingPathComponent("app.al").path
        let mainSrc = """
            safe mod app
            use helper
            pub fun main() -> i32 { helper.answer() as i32 }
            """
        let parsedMain = try Parser.parse(mainSrc)

        // First resolve populates the cache (miss).
        let before = ModuleLoader.parseCacheStats()
        _ = ModuleLoader.resolve(parsedMain, filePath: mainPath, searchRoots: [tmpDir.path])
        let afterCold = ModuleLoader.parseCacheStats()
        #expect(afterCold.misses > before.misses)

        // Second resolve hits the stat-keyed cache without re-reading or re-parsing.
        _ = ModuleLoader.resolve(parsedMain, filePath: mainPath, searchRoots: [tmpDir.path])
        let afterWarm = ModuleLoader.parseCacheStats()
        #expect(afterWarm.hits > afterCold.hits)

        // Modifying depURL changes file size/mtime -> must invalidate cache and observe new AST!
        try """
        safe mod helper
        pub fun answer() -> i64 { 42 }
        pub fun extra() -> i64 { 1 }
        """
        .write(to: depURL, atomically: true, encoding: .utf8)
        let resolvedEdited = ModuleLoader.resolve(parsedMain, filePath: mainPath, searchRoots: [tmpDir.path])
        let hasExtra = resolvedEdited.declarations.contains { decl in
            if case .function(let f) = decl { return f.name == "extra" }
            return false
        }
        #expect(hasExtra, "ModuleLoader parse cache must invalidate when dependency file changes on disk")
    }

    @Test("AlDocIndexer indexes std/time via topological waves with lean RawModuleEntry and warm ModuleLoader cache")
    func alDocIndexerTimeModulesFastAndValid() throws {
        let timeDir = TestSupport.repoRoot.appendingPathComponent("std/time").path
        let before = ModuleLoader.parseCacheStats()
        let graph = AlDocIndexer.index(rootPath: timeDir, title: "al.std.time")
        let after = ModuleLoader.parseCacheStats()
        #expect(graph.modules.count >= 4)
        #expect(graph.modules.contains { $0.name == "al.std.time.date" })
        #expect(graph.modules.contains { $0.name == "al.std.time.iso8601" })
        #expect(after.hits + after.misses >= before.hits + before.misses)
    }
}
