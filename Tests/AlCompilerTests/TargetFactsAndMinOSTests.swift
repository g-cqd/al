internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlPackage
internal import AlParse
internal import Foundation
internal import Testing

@Suite("Slice S5 Groundwork: TargetFacts, --min-os, Manifest min_os, Weak Imports & OS.version Runtime")
struct TargetFactsAndMinOSTests {
    @Test("TargetFacts OSVersion parsing, Rule 5 OS-scoped comparison, Rule 7 weak-import & Rule 8 cacheKey")
    func targetFactsRulesAndParsing() throws {
        let v15 = try #require(TargetFacts.OSVersion.parse("15.0"))
        let v152 = try #require(TargetFacts.OSVersion.parse("15.2.1"))
        let v26 = try #require(TargetFacts.OSVersion.parse("26.0"))
        #expect(v15.description == "15.0.0")
        #expect(v152.description == "15.2.1")
        #expect(v15 < v152 && v152 < v26)
        #expect(v152.packedU64 == ((15 << 32) | (2 << 16) | 1))
        #expect(TargetFacts.OSVersion.parse("") == nil)
        #expect(TargetFacts.OSVersion.parse("15.-1") == nil)
        #expect(TargetFacts.OSVersion.parse("1.2.3.4") == nil)

        let flag = try #require(TargetFacts.parseMinOSFlag("macos=15.4"))
        #expect(flag.os == .macOS && flag.version == TargetFacts.OSVersion(major: 15, minor: 4, patch: 0))
        #expect(TargetFacts.parseMinOSFlag("solaris=11") == nil)

        let mac = LLVMEmitter.TargetPlatform.darwinArm64.toTargetFacts(minimumOS: v15)
        #expect(mac.os == .macOS && mac.arch == .arm64 && mac.pointerBits == 64)
        #expect(mac.llvmTriple == "arm64-apple-macosx15.0")
        let mac152 = LLVMEmitter.TargetPlatform.darwinArm64.toTargetFacts(minimumOS: v152)
        #expect(mac152.llvmTriple == "arm64-apple-macosx15.2.1")
        #expect(mac.isAtLeast(os: .macOS, version: v15))
        #expect(!mac.isAtLeast(os: .macOS, version: v26))
        // Rule 5: version comparison on a different OS is ALWAYS false!
        #expect(!mac.isAtLeast(os: .iOS, version: TargetFacts.OSVersion(major: 1)))
        // Rule 7: weak import required strictly when same OS & introduced above deployment minimum!
        #expect(mac.requiresWeakImport(for: .macOS, introducedIn: v26))
        #expect(!mac.requiresWeakImport(for: .macOS, introducedIn: v15))
        #expect(!mac.requiresWeakImport(for: .iOS, introducedIn: v26))

        let iosSim = LLVMEmitter.TargetPlatform.iosArm64Simulator.toTargetFacts(
            minimumOS: TargetFacts.OSVersion(major: 18, minor: 2)
        )
        #expect(iosSim.environment == .simulator && iosSim.llvmTriple == "arm64-apple-ios18.2-simulator")
        #expect(LLVMEmitter.TargetPlatform.from(iosSim) == .iosArm64Simulator)
        #expect(mac.cacheKey != iosSim.cacheKey)
    }

    @Test("PackageManifest parses [package].min_os and rejects invalid OS/version entries")
    func manifestParsesMinOS() throws {
        let toml = """
            [package]
            name = "demo_app"
            version = "1.0.0"
            policy = "safe"
            min_os = { macos = "15.2", ios = "18.1" }
            """
        let manifest = try PackageManifest.parse(toml)
        #expect(manifest.minimumOS[.macOS] == TargetFacts.OSVersion(major: 15, minor: 2, patch: 0))
        #expect(manifest.minimumOS[.iOS] == TargetFacts.OSVersion(major: 18, minor: 1, patch: 0))

        let badOS = "[package]\nname = \"x\"\nmin_os = { plan9 = \"1.0\" }\n"
        #expect(throws: PackageError.self) { _ = try PackageManifest.parse(badOS) }

        let badVer = "[package]\nname = \"x\"\nmin_os = { macos = \"next\" }\n"
        #expect(throws: PackageError.self) { _ = try PackageManifest.parse(badVer) }
    }

    @Test("LLVMEmitter emits deployment triples, extern_weak native imports, and Darwin OS.version runtime")
    func llvmEmitterMinOSTripleWeakImportAndOSVersionRuntime() throws {
        let src = """
            mod demo.s5
            native fun future_darwin_api(_ x: u64) -> u64
            pub fun probe(_ x: u64) -> u64 { x +% 1 }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid)

        let mac152 = TargetFacts.OSVersion(major: 15, minor: 2)
        let macIR = LLVMEmitter.emit(
            checked,
            platform: .darwinArm64,
            minimumOS: mac152,
            weakNativeFunctions: ["future_darwin_api"]
        )
        #expect(macIR.contains("target triple = \"arm64-apple-macosx15.2\""))
        #expect(macIR.contains("declare extern_weak i64 @future_darwin_api(i64)"))

        let ios184 = TargetFacts.OSVersion(major: 18, minor: 4)
        let iosIR = LLVMEmitter.emit(checked, platform: .iosArm64, minimumOS: ios184)
        #expect(iosIR.contains("target triple = \"arm64-apple-ios18.4\""))

        // Compile & run Darwin `@__al_os_version_packed` helper live via InProcessLLVM + LinkerDriver!
        #if os(macOS)
            guard InProcessLLVM.isAvailable else { return }
            let helperIR = """
                target datalayout = "e-m:o-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-n32:64-S128-Fn32"
                \(LLVMEmitter.emitOSVersionRuntimeIR(platform: .darwinArm64))
                define i32 @main() {
                entry:
                  %v1 = call i64 @__al_os_version_packed()
                  %v2 = call i64 @__al_os_version_packed()
                  %same = icmp eq i64 %v1, %v2
                  %maj = lshr i64 %v1, 32
                  %ge14 = icmp uge i64 %maj, 14
                  %ok = and i1 %same, %ge14
                  %rc = select i1 %ok, i32 0, i32 1
                  ret i32 %rc
                }
                """
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("al-s5-osver-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmp) }
            let obj = tmp.appendingPathComponent("osver.o").path
            let bin = tmp.appendingPathComponent("osver").path
            try InProcessLLVM.compile(llvmIR: helperIR, outputPath: obj, optimization: "-O2")
            try LinkerDriver.linkObjectsDirect(
                objectPaths: [obj],
                outputPath: bin,
                minimumOS: TargetFacts.OSVersion(major: 15, minor: 0)
            )
            let run = try TestSupport.runProcess(bin, [])
            #expect(run.status == 0, "Darwin @__al_os_version_packed failed: \(run.stdout)")
        #endif
    }
}
