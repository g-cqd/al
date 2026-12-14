import AlMutate
import Foundation
import Testing

@Suite("al mutate runs the tests of modules that import the target")
struct AlMutateDependentTestsTests {
    private func writePackage() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("al-deps-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try "name = \"deps\"\n".write(to: root.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        try """
        mod deps.core
        pub fun double(_ x: u64) -> u64 { x *% 2 }
        """
        .write(to: root.appendingPathComponent("core.al"), atomically: true, encoding: .utf8)
        try """
        mod deps.coreTest
        use deps.core
        test "double" { double(21) == 42 }
        """
        .write(to: root.appendingPathComponent("core_test.al"), atomically: true, encoding: .utf8)
        try """
        mod deps.coreExtras
        use deps.coreExtra
        test "unrelated" { true }
        """
        .write(to: root.appendingPathComponent("extras.al"), atomically: true, encoding: .utf8)
        return root
    }

    @Test("Only files importing exactly the target module and declaring tests are discovered")
    func discovery() throws {
        let root = try writePackage()
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("core.al").path
        let found = AlTestHosts.dependents(ofModule: "deps.core", targetPath: target)
            .map {
                URL(fileURLWithPath: $0).lastPathComponent
            }
        #expect(found == ["core_test.al"], "got \(found)")
    }

    @Test("A target without tests is killed through its importer's tests, and left uncovered when disabled")
    func killsThroughImporter() throws {
        let root = try writePackage()
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("core.al").path
        let withDeps = AlMutationEngine.run(filePaths: [target], config: AlMutationRunConfig(oracle: .test))
        #expect((withDeps.unanalyzed ?? []).isEmpty, "got \(withDeps.unanalyzed ?? [])")
        #expect(withDeps.killedMutants > 0, "got \(withDeps.outcomes.map { "\($0.verdict) \($0.detail ?? "")" })")
        let alone = AlMutationEngine.run(
            filePaths: [target],
            config: AlMutationRunConfig(oracle: .test, dependentTests: false)
        )
        #expect(alone.killedMutants == 0 && !alone.outcomes.isEmpty)
    }
}
