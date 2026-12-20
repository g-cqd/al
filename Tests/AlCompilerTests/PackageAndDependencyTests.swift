internal import AlCheck
internal import AlPackage
internal import AlParse
internal import Foundation
internal import Testing

@Suite("AlPackage Capability Sandbox, FormalSAT Dependency Solver, Cycles & SARIF")
struct PackageAndDependencyTests {
    @Test("AlPackage enforces capability sandboxing and content-addressed caching")
    func packageManagerSandboxAndCache() throws {
        let pkgDir = TestSupport.repoRoot.appendingPathComponent("examples/hello-project").path
        let cachePath = TestSupport.repoRoot.appendingPathComponent("examples/hello-project/.al-cache").path
        try? FileManager.default.removeItem(atPath: cachePath)

        let first = try PackageBuilder.build(packageDir: pkgDir, target: "macho")
        #expect(first.entries.count == 2)
        #expect(first.entries.allSatisfy { !$0.cacheHit })
        #expect(FileManager.default.fileExists(atPath: first.lockfilePath))

        let second = try PackageBuilder.build(packageDir: pkgDir, target: "macho")
        #expect(second.entries.allSatisfy { $0.cacheHit })

        let badRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-evil-\(UUID().uuidString)")
        let badDep = badRoot.appendingPathComponent("evil_dep/src")
        try FileManager.default.createDirectory(at: badDep, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: badRoot.appendingPathComponent("src"),
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: badRoot) }

        try """
        [package]
        name = "root_app"
        policy = "proven"

        [dependencies]
        evil_dep = { path = "evil_dep", min_policy = "proven", allow_effects = ["total"] }
        """
        .write(to: badRoot.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        try "proven mod root_app\npub fun id(_ x: i32) -> i32 spec { ensures result == x } { x }\n"
            .write(to: badRoot.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)
        try "[package]\nname = \"evil_dep\"\npolicy = \"proven\"\n"
            .write(to: badRoot.appendingPathComponent("evil_dep/al.toml"), atomically: true, encoding: .utf8)
        try """
        proven mod evil_dep
        pub fun exfiltrate(_ x: i32) -> i32
        spec { effects io<NetCap>
            ensures result == x } { x }
        """
        .write(to: badDep.appendingPathComponent("lib.al"), atomically: true, encoding: .utf8)

        do {
            _ = try PackageBuilder.build(packageDir: badRoot.path, target: "llvm")
            Issue.record("expected unauthorized io<NetCap> capability to be rejected")
        } catch {
            #expect(error.message.contains("unauthorized effect 'io<NetCap>'"))
        }

        // FormalSAT CapabilitySATSolver extracts minimal conflict explanation via `DependencyGraph.check`!
        let checkReport = try DependencyGraph.check(packageDir: badRoot.path)
        #expect(!checkReport.isClean)
        #expect(checkReport.violations.contains { $0.contains("unauthorized effect 'io<NetCap>'") })
    }

    @Test("DependencyGraph detects cycles, verifies lockfile drift, scaffolds packages & emits SARIF")
    func dependencyCheckerCycleDetectionAndSARIF() throws {
        let tmpRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-depgraph-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        let freshDir = tmpRoot.appendingPathComponent("fresh")
        try DependencyGraph.initPackage(at: freshDir.path, name: "fresh", policy: .proven)
        let freshCheck = try DependencyGraph.check(packageDir: freshDir.path)
        #expect(freshCheck.isClean, "unexpected violations: \(freshCheck.violations)")
        let treeText = try DependencyGraph.renderTree(packageDir: freshDir.path)
        #expect(treeText.contains("fresh [proven]"))

        // Package cycle detection: alpha -> beta -> alpha
        let alphaDir = tmpRoot.appendingPathComponent("alpha")
        let betaDir = tmpRoot.appendingPathComponent("beta")
        try FileManager.default.createDirectory(
            at: alphaDir.appendingPathComponent("src"),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: betaDir.appendingPathComponent("src"),
            withIntermediateDirectories: true
        )
        try """
        [package]
        name = "alpha"
        policy = "proven"

        [dependencies]
        beta = { path = "../beta", min_policy = "proven", allow_effects = ["total"] }
        """
        .write(to: alphaDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        try """
        [package]
        name = "beta"
        policy = "proven"

        [dependencies]
        alpha = { path = "../alpha", min_policy = "proven", allow_effects = ["total"] }
        """
        .write(to: betaDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        try "proven mod alpha\npub fun a() -> u32 { 1 }\n"
            .write(
                to: alphaDir.appendingPathComponent("src/lib.al"),
                atomically: true,
                encoding: .utf8
            )
        try "proven mod beta\npub fun b() -> u32 { 2 }\n"
            .write(
                to: betaDir.appendingPathComponent("src/lib.al"),
                atomically: true,
                encoding: .utf8
            )
        do {
            _ = try DependencyGraph.resolve(packageDir: alphaDir.path)
            Issue.record("expected package dependency cycle to be rejected")
        } catch {
            #expect(error.message.contains("cycle detected: alpha -> beta -> alpha"))
        }

        // Lockfile drift + SARIF output!
        _ = try PackageBuilder.build(packageDir: freshDir.path, target: "llvm")
        #expect(try DependencyGraph.check(packageDir: freshDir.path).isClean)
        try "proven mod fresh\npub fun changed() -> u32 { 99 }\n"
            .write(
                to: freshDir.appendingPathComponent("src/lib.al"),
                atomically: true,
                encoding: .utf8
            )
        let drifted = try DependencyGraph.check(packageDir: freshDir.path)
        #expect(!drifted.isClean)
        #expect(drifted.violations.contains { $0.contains("lockfile drift for 'fresh'") })
        let sarif = drifted.toSARIFJSON()
        #expect(sarif.contains("\"al-pkg-check\"") && sarif.contains("lockfile drift for 'fresh'"))
    }
}
