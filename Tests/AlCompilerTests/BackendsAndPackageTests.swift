internal import AlCheck
internal import AlEmitArm64
internal import AlEmitC
internal import AlEmitLLVM
internal import AlEmitObject
internal import AlEmitWasm
internal import AlEmitX86_64
internal import AlLink
internal import AlPackage
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("al 3-Lane Backends, Native Runner, Test Runner & Package Manager")
struct BackendsAndPackageTests {
    private static let sampleProgram = """
        proven mod aemi.e2e

        pub fun clamp(_ value: i32, from low: i32, to high: i32) -> i32
        spec {
            requires low <= high
            ensures  result >= low && result <= high
        } {
            value < low ? low : (value > high ? high : value)
        }

        pub fun midpoint(_ lo: usize, _ hi: usize) -> usize
        spec {
            requires lo <= hi
            ensures  result >= lo && result <= hi
        } {
            lo + ((hi - lo) >> 1)
        }

        pub fun find_byte(_ buf: Span<u8>, target needle: u8) -> usize
        spec { ensures true } {
            for i in 0..buf.len {
                if buf[i] == needle { return i }
            }
            buf.len
        }

        pub fun ct_eq(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool
        spec {
            effects  constant_time
            requires a.len == b.len
        } {
            var diff: secret u8 = 0
            for i in 0..a.len { diff |= a[i] ^ b[i] }
            diff == 0
        }
        """

    @Test("Inline al test runner executes examples/clamp.al tests natively after FormalSAT proof")
    func nativeAlTestRunner() throws {
        let src = try String(
            contentsOf: TestSupport.repoRoot.appendingPathComponent("examples/clamp.al"),
            encoding: .utf8
        )
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid)
        #expect(Verifier.verify(checked).allProven)
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 2)
        #expect(outcomes.allSatisfy { $0.passed })
    }

    @Test("Lane 3 C11 and Lane 1 WebAssembly binary execute identically")
    func c11AndWasmExecution() throws {
        let checked = Checker.check(try Parser.parse(Self.sampleProgram))
        #expect(checked.isValid)
        #expect(Verifier.verify(checked).allProven)

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-e2e-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let hPath = tmpDir.appendingPathComponent("e2e.h")
        let cPath = tmpDir.appendingPathComponent("driver.c")
        let binPath = tmpDir.appendingPathComponent("driver")
        try CEmitter.emit(checked).write(to: hPath, atomically: true, encoding: .utf8)
        try """
        #include <stdio.h>
        #include "e2e.h"
        int main(void) {
            const uint8_t s1[] = "hello\\nworld", s2[] = "hello\\nworld", s3[] = "hello\\nworlX";
            al_span_u8 a = { s1, 11 }, b = { s2, 11 }, c = { s3, 11 };
            printf("%d %zu %zu %d %d\\n", clamp(150, 0, 100), midpoint(3000000000u, 4000000000u), find_byte(a, '\\n'), ct_eq(a, b) ? 1 : 0, ct_eq(a, c) ? 1 : 0);
            return 0;
        }
        """
        .write(to: cPath, atomically: true, encoding: .utf8)

        #expect(
            try TestSupport.runProcess("/usr/bin/clang", ["-O2", "-std=c11", cPath.path, "-o", binPath.path]).status
                == 0
        )
        let nativeRun = try TestSupport.runProcess(binPath.path, [])
        #expect(nativeRun.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "100 3500000000 5 1 0")

        let wasmPath = tmpDir.appendingPathComponent("e2e.wasm")
        try Data(try WasmEmitter.emit(checked)).write(to: wasmPath)
        let js = """
            const fs = require('fs');
            WebAssembly.instantiate(fs.readFileSync(\(String(reflecting: wasmPath.path)))).then(({ instance }) => {
                const { memory, clamp, midpoint, find_byte, ct_eq } = instance.exports;
                const mem = new Uint8Array(memory.buffer);
                const enc = new TextEncoder();
                mem.set(enc.encode("hello\\nworld"), 0);
                mem.set(enc.encode("hello\\nworld"), 32);
                mem.set(enc.encode("hello\\nworlX"), 64);
                console.log(`${clamp(150, 0, 100)} ${midpoint(3000000000, 4000000000) >>> 0} ${find_byte(0, 11, 10)} ${ct_eq(0, 11, 32, 11)} ${ct_eq(0, 11, 64, 11)}`);
            });
            """
        let wasmRun = try TestSupport.runProcess("/opt/homebrew/bin/node", ["-e", js])
        #expect(wasmRun.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "100 3500000000 5 1 0")
    }

    #if arch(arm64) && os(macOS)
        @Test("Lane 1 Direct ARM64+NEON+CSDB, hot reload, Mach-O/ELF64 .o, Lane 2 LLVM IR & hello-project runner")
        func nativeSiliconLanesAndObjects() throws {
            let checked = Checker.check(try Parser.parse(Self.sampleProgram))
            let armMod = try Arm64Emitter.emit(checked)
            let jit = Arm64JitExecutor()

            let pClamp = try jit.load(try #require(armMod.function(named: "clamp")))
            let pMid = try jit.load(try #require(armMod.function(named: "midpoint")))
            let pFind = try jit.load(try #require(armMod.function(named: "find_byte")))
            let pCt = try jit.load(try #require(armMod.function(named: "ct_eq")))

            #expect(jit.callI32x3(pClamp, -50, 0, 100) == 0)
            #expect(jit.callI32x3(pClamp, 999, 0, 100) == 100)
            #expect(jit.callUsize2(pMid, 3_000_000_000, 4_000_000_000) == 3_500_000_000)
            let big = Array(repeating: UInt8(ascii: "a"), count: 73) + [UInt8(ascii: "!")] + Array("tail".utf8)
            #expect(jit.callFindByte(pFind, bytes: big, needle: UInt8(ascii: "!")) == 73)
            let secret = Array("0123456789abcdef0123456789abcdef_secret!".utf8)
            var flipped = secret
            flipped[flipped.count - 1] ^= 1
            #expect(jit.callCtEq(pCt, lhs: secret, rhs: secret) == true)
            #expect(jit.callCtEq(pCt, lhs: secret, rhs: flipped) == false)

            // Live 2-generation ARM64 hot-reload seam swap
            let v1 = try #require(
                try Arm64Emitter.emit(
                    Checker.check(
                        try Parser.parse("mod h\npub fun c(_ a: i32, _ b: i32, _ c: i32) -> i32 { a + b + c }")
                    )
                )
                .function(named: "c")
            )
            let v2 = try #require(
                try Arm64Emitter.emit(
                    Checker.check(
                        try Parser.parse("mod h\npub fun c(_ a: i32, _ b: i32, _ c: i32) -> i32 { (a * b) + c }")
                    )
                )
                .function(named: "c")
            )
            let seam = Arm64SeamSlot()
            try seam.swap(to: v1)
            #expect(seam.callI32x3(3, 4, 5) == 12)
            try seam.swap(to: v2)
            #expect(seam.callI32x3(3, 4, 5) == 17)

            // Mach-O .a archive + Lane 2 LLVM IR + ELF64 x86-64 AVX2 objdump verification
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-lanes-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            let archivePath = tmpDir.appendingPathComponent("libal.a").path
            let llPath = tmpDir.appendingPathComponent("kernels.ll").path
            let elfPath = tmpDir.appendingPathComponent("x64.o").path
            try LinkerDriver.buildStaticLibrary(armMod, outputArchivePath: archivePath)
            try LLVMEmitter.emit(checked).write(toFile: llPath, atomically: true, encoding: .utf8)
            try Data(Elf64ObjectEmitter.emit(try X64Emitter.emit(checked))).write(to: URL(fileURLWithPath: elfPath))

            let disasm = try TestSupport.runProcess("/usr/bin/objdump", ["-d", "--x86-asm-syntax=intel", elfPath])
            #expect(disasm.status == 0)
            #expect(disasm.stdout.contains("vpbroadcastb") && disasm.stdout.contains("lfence"))

            // Direct `hello-project` execution on Apple Silicon
            let helloSrc = try String(
                contentsOf: TestSupport.repoRoot.appendingPathComponent("examples/hello-project/src/lib.al"),
                encoding: .utf8
            )
            let helloChecked = Checker.check(try Parser.parse(helloSrc))
            #expect(try Arm64ModuleRunner.runMain(try Arm64Emitter.emit(helloChecked)) == 0)
        }
    #endif

    @Test("AlPackage enforces capability sandboxing and content-addressed caching")
    func packageManagerSandboxAndCache() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("al-pkg-\(UUID().uuidString)")
        let depDir = root.appendingPathComponent("deps/math-core")
        let appDir = root.appendingPathComponent("app")
        try FileManager.default.createDirectory(
            at: depDir.appendingPathComponent("src"),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: appDir.appendingPathComponent("src"),
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }

        try "[package]\nname = \"math-core\"\nversion = \"1.0.0\"\npolicy = \"proven\"\n"
            .write(to: depDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        try
            "proven mod math.core\npub fun clamp(_ v: i32, _ lo: i32, _ hi: i32) -> i32 spec { requires lo <= hi; ensures result >= lo && result <= hi } { v < lo ? lo : (v > hi ? hi : v) }\n"
            .write(to: depDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)
        try
            "[package]\nname = \"my-app\"\nversion = \"0.1.0\"\npolicy = \"safe\"\n[dependencies]\nmath-core = { path = \"../deps/math-core\", min_policy = \"proven\", allow_effects = [\"total\"] }\n"
            .write(to: appDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        try "mod my.app\npub fun entry(_ x: i32) -> i32 { x }\n"
            .write(to: appDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)

        let cold = try PackageBuilder.build(packageDir: appDir.path, target: "macho")
        #expect(cold.entries.allSatisfy { !$0.cacheHit })
        let warm = try PackageBuilder.build(packageDir: appDir.path, target: "macho")
        #expect(warm.entries.allSatisfy { $0.cacheHit })

        // Supply-chain attack rejected!
        try "proven mod math.core\npub fun leak(_ x: i32) -> i32 spec { effects io<NetCap> } { x }\n"
            .write(to: depDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)
        do {
            _ = try PackageBuilder.build(packageDir: appDir.path, target: "macho")
            Issue.record("expected capability sandbox rejection")
        } catch {
            #expect(error.message.contains("unauthorized effect 'io<NetCap>'"))
        }
    }

    @Test(
        "Built-in DependencyGraph detects package & module cycles, audits transitive deps, verifies lockfile & renders tree"
    )
    func dependencyCheckerCycleDetectionAndTree() throws {
        let tmpRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-depgraph-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        // 1. Scaffold & check a fresh package via initPackage
        let freshDir = tmpRoot.appendingPathComponent("fresh")
        try DependencyGraph.initPackage(at: freshDir.path, name: "fresh", policy: .proven)
        let freshCheck = try DependencyGraph.check(packageDir: freshDir.path)
        #expect(freshCheck.isClean, "unexpected violations: \(freshCheck.violations)")
        let treeText = try DependencyGraph.renderTree(packageDir: freshDir.path)
        #expect(treeText.contains("fresh [proven]"))

        // 2. Package cycle detection: alpha -> beta -> alpha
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

        // 3. Module-level `use` import cycle detection: mod_a -> mod_b -> mod_a
        let modDir = tmpRoot.appendingPathComponent("mods")
        try FileManager.default.createDirectory(at: modDir, withIntermediateDirectories: true)
        let modAPath = modDir.appendingPathComponent("mod_a.al").path
        let modBPath = modDir.appendingPathComponent("mod_b.al").path
        let modASrc = "mod mod_a\nuse mod_b\npub fun f() -> u32 { 1 }\n"
        let modBSrc = "mod mod_b\nuse mod_a\npub fun g() -> u32 { 2 }\n"
        try modASrc.write(toFile: modAPath, atomically: true, encoding: .utf8)
        try modBSrc.write(toFile: modBPath, atomically: true, encoding: .utf8)
        let parsedA = try Parser.parse(modASrc)
        let (_, importDiags) = ModuleLoader.resolveWithDiagnostics(
            parsedA,
            filePath: modAPath,
            searchRoots: [modDir.path]
        )
        #expect(importDiags.contains { $0.message.contains("module import cycle detected: mod_a -> mod_b -> mod_a") })

        // 4. Lockfile drift detection: build -> modify src/lib.al -> check detects drift!
        _ = try PackageBuilder.build(packageDir: freshDir.path, target: "llvm")
        let cleanAfterBuild = try DependencyGraph.check(packageDir: freshDir.path)
        #expect(cleanAfterBuild.isClean)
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

        // 5. TarjanSCC + deterministic shortest-cycle BFS finds EVERY cycle in multi-SCC graphs!
        let graphAnalysis = DirectedGraphAnalyzer.analyze(
            nodes: ["a", "b", "c", "d", "e"],
            edges: [
                "a": ["b", "c"],
                "b": ["a"],
                "c": ["d"],
                "d": ["e"],
                "e": ["c"]
            ]
        )
        #expect(!graphAnalysis.isAcyclic)
        #expect(graphAnalysis.shortestCycles.count == 2)
        #expect(graphAnalysis.shortestCycles.contains(["a", "b", "a"]))
        #expect(graphAnalysis.shortestCycles.contains(["c", "d", "e", "c"]))
    }

    #if arch(arm64) && os(macOS)
        @Test("SeamDispatchTable performs 2-generation MAP_JIT hot reload, enforces schema migrate lenses & --freeze")
        func seamTwoGenHotReloadAndFreeze() throws {
            let gen0Src = """
                proven seam mod demo.seam
                pub struct State { let count: i32 }
                pub fun compute(_ a: i32, _ b: i32, _ c: i32) -> i32 {
                    a + b + c
                }
                """
            let gen1SameSchemaSrc = """
                proven seam mod demo.seam
                pub struct State { let count: i32 }
                pub fun compute(_ a: i32, _ b: i32, _ c: i32) -> i32 {
                    (a * 2) + b + c
                }
                """
            let gen2SchemaChangeSrc = """
                proven seam mod demo.seam
                pub struct State { let count: i32; let extra: i64 }
                pub fun compute(_ a: i32, _ b: i32, _ c: i32) -> i32 {
                    a + b + c
                }
                """

            let gen0Checked = Checker.check(try Parser.parse(gen0Src))
            let table = SeamDispatchTable()
            let r0 = try table.patch(checked: gen0Checked)
            #expect(r0.generation == 0)
            #expect(try table.callI32x3("compute", 10, 5, 2) == 17)

            let r1 = try table.patch(checked: Checker.check(try Parser.parse(gen1SameSchemaSrc)))
            #expect(r1.generation == 1)
            #expect(r1.compatibility == .identical)
            #expect(r1.patchMicros < 15_000)
            #expect(try table.callI32x3("compute", 10, 5, 2) == 27)

            // Schema change without migrate lens is rejected; with migrate lens succeeds!
            let changedChecked = Checker.check(try Parser.parse(gen2SchemaChangeSrc))
            do {
                _ = try table.patch(checked: changedChecked, hasMigrateLens: false)
                Issue.record("expected schema change without migrate lens to fail")
            } catch {
                #expect(error.message.contains("State") && error.message.contains("migrate lens"))
            }
            let r2 = try table.patch(checked: changedChecked, hasMigrateLens: true)
            #expect(r2.generation == 0)
            #expect(r2.compatibility == .requiresMigrateLens(changedStructs: ["State"]))

            // Freezing (`--freeze`) locks the active generation permanently.
            table.freeze()
            #expect(table.isFrozen)
            do {
                _ = try table.patch(checked: gen0Checked)
                Issue.record("expected frozen seam table to reject patch")
            } catch {
                #expect(error.message.contains("--freeze"))
            }
        }
    #endif
}
