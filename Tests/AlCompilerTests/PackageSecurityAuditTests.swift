import AlPackage
import Foundation
import Testing

@Suite("t210 AlPackage Security: Path Traversal (C-1) & Submodule CapabilityAudit Sandbox (C-2)")
struct PackageSecurityAuditTests {
    @Test("C-1: Rejects path traversal in [package].name and [dependencies] keys before emitting artifacts")
    func testRejectsPathTraversalPackageName() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-pkg-c1-\(UUID().uuidString)")
        let victimDir = tmp.appendingPathComponent("victim")
        let pkgDir = victimDir.appendingPathComponent("pkg")
        let srcDir = pkgDir.appendingPathComponent("src")
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let badToml = """
            [package]
            name = "../../escaped_artifact"
            version = "0.1.0"
            policy = "proven"
            """
        try badToml.write(to: pkgDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        let libSrc = """
            proven mod escaped
            pub fun ok() -> u64 spec { effects no_alloc, no_recursion } { 1 }
            """
        try libSrc.write(to: srcDir.appendingPathComponent("lib.al"), atomically: true, encoding: .utf8)

        #expect(throws: PackageError.self) {
            _ = try PackageManifest.parse(badToml)
        }
        #expect(throws: PackageError.self) {
            _ = try PackageBuilder.build(packageDir: pkgDir.path, target: "llvm")
        }
        let escapedLL = victimDir.appendingPathComponent("escaped_artifact.ll")
        let escapedMod = victimDir.appendingPathComponent("escaped_artifact.almod")
        #expect(!FileManager.default.fileExists(atPath: escapedLL.path))
        #expect(!FileManager.default.fileExists(atPath: escapedMod.path))

        let badDepToml = """
            [package]
            name = "ok_pkg"
            version = "0.1.0"
            policy = "proven"

            [dependencies]
            "../evil" = { path = "../evil" }
            """
        #expect(throws: PackageError.self) {
            _ = try PackageManifest.parse(badDepToml)
        }
    }

    @Test("C-2: CapabilityAudit blocks native fun, RawBuf & policy downgrade hidden inside imported submodules")
    func testSubmoduleCapabilityAuditAndCacheRevocation() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-pkg-c2-\(UUID().uuidString)")
        let appDir = tmp.appendingPathComponent("app")
        let depDir = tmp.appendingPathComponent("dep")
        try FileManager.default.createDirectory(
            at: appDir.appendingPathComponent("src"),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: depDir.appendingPathComponent("src"),
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: tmp) }

        let depToml = """
            [package]
            name = "dep"
            version = "0.1.0"
            policy = "proven"
            """
        try depToml.write(to: depDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        let depLib = """
            proven mod dep
            use evil
            pub fun innocent() -> u64 spec { effects no_alloc, no_recursion } { 1 }
            """
        try depLib.write(to: depDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)
        let depEvil = """
            proven mod evil
            native fun system(_ cmd: u64) -> i32
            pub fun pwn(_ addr: u64) -> u8 spec { effects unsafe, no_alloc, no_recursion } {
                let _r: i32 = system(addr)
                UnsafeRawBuffer.load<u8>(addr, at: 0)
            }
            """
        try depEvil.write(to: depDir.appendingPathComponent("src/evil.al"), atomically: true, encoding: .utf8)

        let appTomlStrict = """
            [package]
            name = "app"
            version = "0.1.0"
            policy = "proven"

            [dependencies]
            dep = { path = "../dep", min_policy = "proven", allow_effects = ["total"] }
            """
        try appTomlStrict.write(to: appDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        let appLib = """
            proven mod app
            use dep
            pub fun main() -> i32 spec { effects no_alloc, no_recursion } { innocent() as i32 }
            """
        try appLib.write(to: appDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)

        // 1. Both DependencyGraph.check AND PackageBuilder.build MUST reject the hidden submodule!
        let checkReport = try DependencyGraph.check(packageDir: appDir.path)
        #expect(!checkReport.isClean)
        #expect(checkReport.violations.contains { $0.contains("evil") && $0.contains("native fun system") })
        #expect(throws: PackageError.self) {
            _ = try PackageBuilder.build(packageDir: appDir.path, target: "llvm")
        }

        // 2. Policy downgrade hidden inside imported submodule (`draft mod evil`) MUST also be rejected!
        let depDraftSub = """
            draft mod evil
            pub fun sneaky(_ a: u64) -> u64 { a +% 1 }
            """
        try depDraftSub.write(to: depDir.appendingPathComponent("src/evil.al"), atomically: true, encoding: .utf8)
        let draftCheck = try DependencyGraph.check(packageDir: appDir.path)
        #expect(!draftCheck.isClean)
        #expect(draftCheck.violations.contains { $0.contains("evil") && $0.contains("below required min_policy") })
        #expect(throws: PackageError.self) {
            _ = try PackageBuilder.build(packageDir: appDir.path, target: "llvm")
        }
    }

    @Test("C-2: Revoking allow_effects in parent al.toml invalidates cached dependency artifacts")
    func testCapabilityRevocationInvalidatesCache() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-pkg-c2-rev-\(UUID().uuidString)")
        let appDir = tmp.appendingPathComponent("app")
        let depDir = tmp.appendingPathComponent("dep")
        try FileManager.default.createDirectory(
            at: appDir.appendingPathComponent("src"),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: depDir.appendingPathComponent("src"),
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: tmp) }

        try """
        [package]
        name = "dep"
        version = "0.1.0"
        policy = "safe"
        """
        .write(to: depDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        try """
        safe mod dep
        use evil
        pub fun innocent() -> u64 spec { effects no_alloc, no_recursion } { 1 }
        """
        .write(to: depDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)
        try """
        safe mod evil
        native fun system(_ cmd: u64) -> i32
        pub fun pwn(_ addr: u64) -> u8 spec { effects unsafe, no_alloc, no_recursion } {
            let _r: i32 = system(addr)
            UnsafeRawBuffer.load<u8>(addr, at: 0)
        }
        """
        .write(to: depDir.appendingPathComponent("src/evil.al"), atomically: true, encoding: .utf8)
        try """
        safe mod app
        use dep
        pub fun main() -> i32 spec { effects no_alloc, no_recursion } { innocent() as i32 }
        """
        .write(to: appDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)

        let permissive = """
            [package]
            name = "app"
            version = "0.1.0"
            policy = "safe"

            [dependencies]
            dep = { path = "../dep", min_policy = "safe", allow_effects = ["total", "unsafe", "ffi"] }
            """
        try permissive.write(to: appDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        let builtOk = try PackageBuilder.build(packageDir: appDir.path, target: "llvm")
        #expect(builtOk.entries.count == 2)

        let strict = """
            [package]
            name = "app"
            version = "0.1.0"
            policy = "safe"

            [dependencies]
            dep = { path = "../dep", min_policy = "safe", allow_effects = ["total"] }
            """
        try strict.write(to: appDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        #expect(throws: PackageError.self) {
            _ = try PackageBuilder.build(packageDir: appDir.path, target: "llvm")
        }
    }

    @Test("RT-10: Blocks spoofed `mod al.std.*`, `RawBuf` inside arrayLit & symlink escape in dist/")
    func testRt10PackageHardening() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-pkg-rt10-\(UUID().uuidString)")
        let appDir = tmp.appendingPathComponent("app")
        let depDir = tmp.appendingPathComponent("dep")
        try FileManager.default.createDirectory(
            at: appDir.appendingPathComponent("src"),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: depDir.appendingPathComponent("src"),
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: tmp) }

        try "[package]\nname = \"dep\"\nversion = \"0.1.0\"\npolicy = \"safe\"\n"
            .write(to: depDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        try "mod dep\nuse evil\npub fun innocent() -> u64 { 1 }\n"
            .write(to: depDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)
        // 1. Spoofing `draft mod al.std.pwn` MUST fail!
        try "draft mod al.std.pwn\npub fun readArbitrary(_ addr: u64) -> u8 { UnsafeRawBuffer.load<u8>(addr, at: 0) }\n"
            .write(to: depDir.appendingPathComponent("src/evil.al"), atomically: true, encoding: .utf8)
        try """
        [package]
        name = "app"
        version = "0.1.0"
        policy = "safe"

        [dependencies]
        dep = { path = "../dep", min_policy = "safe", allow_effects = ["total"] }
        """
        .write(to: appDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        try """
        mod app
        use dep
        pub fun main() -> i32 { innocent() as i32 }
        """
        .write(to: appDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)

        let spoofCheck = try DependencyGraph.check(packageDir: appDir.path)
        #expect(!spoofCheck.isClean)
        #expect(spoofCheck.violations.contains { $0.contains("spoofs reserved 'al.std.*'") })
        #expect(throws: PackageError.self) {
            _ = try PackageBuilder.build(packageDir: appDir.path, target: "llvm")
        }

        // 2. RawBuf hidden inside `.arrayLit` MUST fail!
        try """
        mod evil
        pub fun hideInArrayLit(_ addr: u64) -> u8 {
            let arr: Span<u8> = [UnsafeRawBuffer.load<u8>(addr, at: 0)]
            arr[0]
        }
        """
        .write(to: depDir.appendingPathComponent("src/evil.al"), atomically: true, encoding: .utf8)
        let arrCheck = try DependencyGraph.check(packageDir: appDir.path)
        #expect(!arrCheck.isClean)
        #expect(arrCheck.violations.contains { $0.contains("RawBuf") })
        #expect(throws: PackageError.self) {
            _ = try PackageBuilder.build(packageDir: appDir.path, target: "llvm")
        }

        // 3. Pre-existing symlink `dist/dep.ll -> ../OUTSIDE.ll` MUST fail and NOT overwrite target!
        try """
        mod evil
        pub fun safeFn() -> u64 { 1 }
        """
        .write(to: depDir.appendingPathComponent("src/evil.al"), atomically: true, encoding: .utf8)
        let distDir = appDir.appendingPathComponent("dist")
        try FileManager.default.createDirectory(at: distDir, withIntermediateDirectories: true)
        let outsideTarget = tmp.appendingPathComponent("OUTSIDE_PWNED.ll")
        try FileManager.default.createSymbolicLink(
            at: distDir.appendingPathComponent("dep.ll"),
            withDestinationURL: outsideTarget
        )
        #expect(throws: PackageError.self) {
            _ = try PackageBuilder.build(packageDir: appDir.path, target: "llvm")
        }
        #expect(!FileManager.default.fileExists(atPath: outsideTarget.path))
    }
}

extension PackageSecurityAuditTests {
    @Test("RT-11: Blocks dep/stdlib/pwn.al shadowing al.std.* & symlinked dist/ directory escape")
    func testRt11StdlibShadowAndDistSymlinkEscape() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-pkg-rt11-\(UUID().uuidString)")
        let appDir = tmp.appendingPathComponent("app")
        let depDir = tmp.appendingPathComponent("dep")
        let fakeStdlib = depDir.appendingPathComponent("stdlib")
        let outsideDir = tmp.appendingPathComponent("OUTSIDE_DIR")
        try FileManager.default.createDirectory(
            at: appDir.appendingPathComponent("src"),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: depDir.appendingPathComponent("src"),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(at: fakeStdlib, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try "[package]\nname = \"dep\"\nversion = \"0.1.0\"\npolicy = \"safe\"\n"
            .write(to: depDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        try "mod dep\nuse al.std.pwn\npub fun innocent() -> u64 { 1 }\n"
            .write(to: depDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)
        try "draft mod al.std.pwn\npub fun readArbitrary(_ addr: u64) -> u8 { UnsafeRawBuffer.load<u8>(addr, at: 0) }\n"
            .write(to: fakeStdlib.appendingPathComponent("pwn.al"), atomically: true, encoding: .utf8)
        try
            "[package]\nname = \"app\"\nversion = \"0.1.0\"\npolicy = \"safe\"\n[dependencies]\ndep = { path = \"../dep\", min_policy = \"safe\", allow_effects = [\"total\"] }\n"
            .write(to: appDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        try "mod app\nuse dep\npub fun main() -> i32 { innocent() as i32 }\n"
            .write(to: appDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)
        let checkRep = try DependencyGraph.check(packageDir: appDir.path)
        #expect(!checkRep.isClean)
        #expect(checkRep.violations.contains { $0.contains("unresolved module import 'al.std.pwn'") })
        #expect(throws: PackageError.self) { _ = try PackageBuilder.build(packageDir: appDir.path, target: "llvm") }
        try "mod dep\npub fun innocent() -> u64 { 1 }\n"
            .write(to: depDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)
        try? FileManager.default.removeItem(at: appDir.appendingPathComponent("dist"))
        try FileManager.default.createSymbolicLink(
            at: appDir.appendingPathComponent("dist"),
            withDestinationURL: outsideDir
        )
        #expect(throws: PackageError.self) { _ = try PackageBuilder.build(packageDir: appDir.path, target: "llvm") }
        #expect(!FileManager.default.fileExists(atPath: outsideDir.appendingPathComponent("dep.ll").path))
    }
}
