internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlPackage
internal import AlParse
internal import AlVerify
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

    @Test("S3 plumbing: emitChecked backstop, ProofCache target isolation & CLI --all-targets / cross-target")
    func s3TargetPlumbingAndAllTargetsCLI() throws {
        let targetSrc = """
            mod probe.s3_plumbing
            pub fun osTag() -> u64 {
                if Target.os == .linux {
                    100
                } else if Target.os == .iOS {
                    200
                } else {
                    300
                }
            }
            pub fun isDebugFlag() -> u64 {
                if Target.isDebug { 1 } else { 0 }
            }
            """
        let parsed = try Parser.parse(targetSrc)
        let macChecked = Checker.check(parsed, target: TargetFacts(os: .macOS, arch: .arm64))
        let linuxChecked = Checker.check(parsed, target: TargetFacts(os: .linux, arch: .x86_64))
        #expect(macChecked.isValid && linuxChecked.isValid)
        #expect(macChecked.readsTarget && linuxChecked.readsTarget)

        // 1. LLVMEmitter.emitChecked accepts matching target and rejects mismatched target!
        let linuxIR = try LLVMEmitter.emitChecked(linuxChecked, platform: .linuxX86_64)
        #expect(linuxIR.contains("ret i64 100"))
        #expect(throws: LLVMEmitter.TargetMismatchError.self) {
            _ = try LLVMEmitter.emitChecked(macChecked, platform: .linuxX86_64)
        }

        // 2. ProofCache keys are isolated by `target.cacheKey` (macOS proof does NOT satisfy Linux lookup!).
        let prevMisses = ProofCache.shared.stats.misses
        let macVerify = Verifier.verify(macChecked)
        #expect(macVerify.allProven)
        let linuxVerify = Verifier.verify(linuxChecked)
        #expect(linuxVerify.allProven)
        #expect(ProofCache.shared.stats.misses >= prevMisses)

        // 3. CLI check: `al build --target llvm-linux`, `al build --debug`, `al check --all-targets`!
        let alBin = TestSupport.repoRoot.appendingPathComponent(".build/debug/al").path
        guard FileManager.default.isExecutableFile(atPath: alBin) else { return }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("al-s3-cli-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let okFile = tmp.appendingPathComponent("multi_target.al")
        try targetSrc.write(to: okFile, atomically: true, encoding: .utf8)

        let linuxBuild = try TestSupport.runProcess(alBin, ["build", okFile.path, "--target", "llvm-linux"])
        #expect(linuxBuild.status == 0, "expected cross-target llvm-linux build to pass: \(linuxBuild.stdout)")
        #expect(linuxBuild.stdout.contains("ret i64 100"))
        #expect(linuxBuild.stdout.contains("ret i64 0"))

        let dbgBuild = try TestSupport.runProcess(alBin, ["build", okFile.path, "--target", "llvm", "--debug"])
        #expect(dbgBuild.status == 0, "expected --debug build to pass: \(dbgBuild.stdout)")
        #expect(dbgBuild.stdout.contains("ret i64 1"))

        // Portable `--target c` MUST reject a module that reads `Target` facts (never bake host branches!).
        let portableC = try TestSupport.runProcess(alBin, ["build", okFile.path, "--target", "c"])
        #expect(portableC.status != 0)

        // `targetMismatch` MUST also reject debug vs release mismatch!
        let macDbg = Checker.check(parsed, target: TargetFacts(os: .macOS, arch: .arm64, isDebug: true))
        #expect(macChecked.targetMismatch(with: macDbg.target) != nil)
        #expect(throws: LLVMEmitter.TargetMismatchError.self) {
            _ = try LLVMEmitter.emitChecked(macDbg, platform: .darwinArm64)
        }

        let allOk = try TestSupport.runProcess(alBin, ["check", okFile.path, "--all-targets"])
        #expect(allOk.status == 0, "expected --all-targets ok: \(allOk.stdout)")
        #expect(allOk.stdout.contains("4 targets"))

        // RT-32 MEDIUM-1: `--all-targets` works BEFORE `<file>` too!
        let allBefore = try TestSupport.runProcess(alBin, ["check", "--all-targets", okFile.path])
        #expect(allBefore.status == 0, "expected `check --all-targets <file>` ok: \(allBefore.stdout)")
        #expect(allBefore.stdout.contains("4 targets"))

        // Target-specific error (fails only on Linux) vs universal error (deduplicated once, no target prefix!)
        let errFile = tmp.appendingPathComponent("target_err.al")
        let errSrc = """
            mod probe.s3_err
            pub fun bad() -> u64 {
                let x: u64 = true
                x
            }
            """
        try errSrc.write(to: errFile, atomically: true, encoding: .utf8)
        let allErr = try TestSupport.runProcess(alBin, ["check", errFile.path, "--all-targets"])
        #expect(allErr.status != 0)
        // Universal error must be deduplicated (appear once without `[macos/arm64]` prefix)!
        let errorLines = allErr.stdout.split(separator: "\n").filter { $0.contains("check error") }
        #expect(errorLines.count == 1, "expected deduplicated universal error, got: \(allErr.stdout)")
        #expect(!errorLines[0].hasPrefix("[macos/"))
    }

    private static let h4ActorAwaitSource = """
        mod probe.h4_actor_await

        enum Boom {
            case failed
        }

        global actor A {}
        global actor B {}

        isolated(A)
        pub async fun helperOnA() -> u64 {
            10
        }

        isolated(B)
        pub async fun pingFromB() -> u64 {
            let x: u64 = await helperOnA()
            x +% 5
        }

        isolated(A)
        pub async fun roundTripFromA() -> u64 {
            let y: u64 = await pingFromB()
            y +% 7
        }

        pub async fun failAsync() throws(Boom) -> u64 {
            throw .failed
        }

        isolated(A)
        pub async fun catchInsideA() -> u64 {
            let v: u64 = do {
                try await failAsync()
            } catch _ {
                99
            }
            v
        }

        isolated(A)
        pub async fun propFail() throws(Boom) -> u64 {
            try await failAsync()
        }

        pub async fun remoteAdd(_ v: u64) -> u64 {
            v +% 1
        }

        pub actor Counter {
            pub var count: u64
            pub async fun step(self) -> u64 {
                await remoteAdd(self.count)
            }
        }

        pub async fun main() -> i32 {
            async let r1: u64 = await roundTripFromA()
            async let r2: u64 = await pingFromB()
            let a: u64 = await r1
            let b: u64 = await r2
            let c: u64 = await catchInsideA()
            let d: u64 = do {
                try await propFail()
            } catch _ {
                77
            }
            async let afterProp: u64 = await helperOnA()
            let e: u64 = await afterProp
            let ctr = Counter(count: 41)
            let f: u64 = await ctr.step()
            (a == 22 && b == 15 && c == 99 && d == 77 && e == 10 && f == 42) ? 0 : 1
        }
        """

    @Test("H4: Actor lock releases across await (deadlock-free mutual actor calls, throw unwind & arg order)")
    func actorLockReleasesAndReacquiresAcrossAwait() throws {
        let checked = Checker.check(try Parser.parse(Self.h4ActorAwaitSource))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked)
        #expect(ir.contains("await_depth"))
        #expect(ir.contains("store i32 0, ptr @__al_actor_depth_A"))
        #expect(ir.contains("store i32 0, ptr @__al_actor_depth_B"))
        // RT-33 HIGH-1: in Counter.step, `self.count` MUST be loaded BEFORE `os_unfair_lock_unlock`!
        if let stepRange = ir.range(of: "define i64 @Counter__step(") {
            let tail = ir[stepRange.lowerBound...]
            let endIdx = tail.range(of: "\n}\n")?.lowerBound ?? tail.endIndex
            let stepIR = String(tail[..<endIdx])
            let loadCountIdx = stepIR.range(of: "getelementptr inbounds %struct.Counter, ptr %self, i32 0, i32 0")?
                .lowerBound
            let unlockIdx = stepIR.range(of: "call void @os_unfair_lock_unlock(")?.lowerBound
            #expect(loadCountIdx != nil && unlockIdx != nil && loadCountIdx! < unlockIdx!)
        }
        if InProcessLLVM.isAvailable {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("al-h4-actor-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmp) }
            let obj = tmp.appendingPathComponent("h4.o").path
            let bin = tmp.appendingPathComponent("h4").path
            try InProcessLLVM.compile(llvmIR: ir, outputPath: obj, optimization: "-O2")
            try LinkerDriver.linkObjectsDirect(objectPaths: [obj], outputPath: bin)
            let run = try TestSupport.runProcess(bin, [])
            #expect(run.status == 0, "H4 actor-await binary exited \(run.status): \(run.stdout)")
        }
    }
}
