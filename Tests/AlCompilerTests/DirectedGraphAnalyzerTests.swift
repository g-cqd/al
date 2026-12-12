internal import AlCheck
internal import AlParse
internal import Foundation
internal import Testing

@Suite("DirectedGraphAnalyzer (TarjanSCC + Shortest-Cycle BFS) & ModuleLoader")
struct DirectedGraphAnalyzerTests {
    @Test("Acyclic diamond DAG resolves in reverse topological order (dependencies before dependents)")
    func acyclicDiamondTopologicalOrder() {
        let res = DirectedGraphAnalyzer.analyze(
            nodes: ["app", "auth", "crypto", "core"],
            edges: [
                "app": ["auth", "crypto"],
                "auth": ["core"],
                "crypto": ["core"],
                "core": []
            ]
        )
        #expect(res.isAcyclic)
        #expect(res.shortestCycles.isEmpty)
        let pos = Dictionary(uniqueKeysWithValues: res.topologicalOrder.enumerated().map { ($1, $0) })
        #expect((pos["core"] ?? 99) < (pos["auth"] ?? -1))
        #expect((pos["core"] ?? 99) < (pos["crypto"] ?? -1))
        #expect((pos["auth"] ?? 99) < (pos["app"] ?? -1))
        #expect((pos["crypto"] ?? 99) < (pos["app"] ?? -1))
    }

    @Test("Detects self-loops and every cyclic SCC with canonical minimal shortest elementary cycle")
    func multiSCCAndSelfLoopShortestCycles() {
        let res = DirectedGraphAnalyzer.analyze(
            nodes: ["a", "b", "c", "d", "e", "self_mod"],
            edges: [
                "a": ["b", "c"],
                "b": ["a"],
                "c": ["d"],
                "d": ["e"],
                "e": ["c"],
                "self_mod": ["self_mod"]
            ]
        )
        #expect(!res.isAcyclic)
        #expect(res.shortestCycles.count == 3)
        #expect(res.shortestCycles.contains(["a", "b", "a"]))
        #expect(res.shortestCycles.contains(["c", "d", "e", "c"]))
        #expect(res.shortestCycles.contains(["self_mod", "self_mod"]))
    }

    @Test("ModuleLoader reports unresolved imports and transitive cycles deterministically")
    func moduleLoaderUnresolvedAndCycles() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-modloader-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let missingSrc = "mod demo.bad\nuse does.not.exist\npub fun f() -> u32 { 1 }\n"
        let (_, missingDiags) = ModuleLoader.resolveWithDiagnostics(
            try Parser.parse(missingSrc),
            searchRoots: [tmp.path]
        )
        #expect(missingDiags.contains { $0.message.contains("unresolved module import 'does.not.exist'") })

        let xPath = tmp.appendingPathComponent("x.al").path
        let yPath = tmp.appendingPathComponent("y.al").path
        let zPath = tmp.appendingPathComponent("z.al").path
        try "mod x\nuse y\npub fun fx() -> u32 { 1 }\n".write(toFile: xPath, atomically: true, encoding: .utf8)
        try "mod y\nuse z\npub fun fy() -> u32 { 2 }\n".write(toFile: yPath, atomically: true, encoding: .utf8)
        try "mod z\nuse x\npub fun fz() -> u32 { 3 }\n".write(toFile: zPath, atomically: true, encoding: .utf8)

        let (_, cycleDiags) = ModuleLoader.resolveWithDiagnostics(
            try Parser.parse(try String(contentsOfFile: xPath, encoding: .utf8)),
            filePath: xPath,
            searchRoots: [tmp.path]
        )
        #expect(cycleDiags.contains { $0.message.contains("module import cycle detected: x -> y -> z -> x") })
    }
}
