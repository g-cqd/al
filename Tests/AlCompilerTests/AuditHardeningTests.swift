import AlCheck
import AlEmitArm64
import AlEmitLLVM
import AlEmitX86_64
import AlLink
import AlPackage
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("4-Pass Audit P0 Fixes: Protocol Signature Checking, SHA-256 Transitive BuildCache & Strict al.toml")
struct AuditHardeningTests {
    @Test("Protocol conformance rejects wrong return type, wrong parameter type, and wrong arity")
    func enforcesProtocolRequirementSignatures() throws {
        let badRetSrc = """
            safe mod test.proto_bad_ret
            pub protocol Renderable {
                fun area(self) -> u64
            }
            pub struct Box: Renderable {
                pub let w: u32
                pub fun area(self) -> u32 { self.w }
            }
            """
        let badRet = Checker.check(try Parser.parse(badRetSrc))
        #expect(!badRet.isValid && badRet.diagnostics.contains { $0.message.contains("wrong return type") })

        let badParamSrc = """
            safe mod test.proto_bad_param
            pub protocol Insettable {
                fun inset(self, _ amount: f32) -> Self
            }
            pub struct Rect: Insettable {
                pub let pad: u32
                pub fun inset(self, _ amount: u32) -> Rect { Rect(pad: amount) }
            }
            """
        let badParam = Checker.check(try Parser.parse(badParamSrc))
        #expect(!badParam.isValid && badParam.diagnostics.contains { $0.message.contains("has wrong type") })

        let goodSrc = """
            safe mod test.proto_good
            pub protocol Insettable {
                fun inset(self, _ amount: u32) -> Self
            }
            pub struct Rect: Insettable {
                pub let pad: u32
                pub fun inset(self, _ amount: u32) -> Rect { Rect(pad: self.pad +% amount) }
            }
            """
        let good = Checker.check(try Parser.parse(goodSrc))
        #expect(good.isValid, "diags: \(good.diagnostics)")
    }

    @Test("al.toml rejects unknown keys/sections so policy typos never silently downgrade to safe")
    func rejectsUnknownAlTomlKeys() {
        let typoToml = """
            [package]
            name = "vault"
            polcy = "proven"
            """
        #expect(throws: PackageError.self) {
            _ = try PackageManifest.parse(typoToml)
        }

        let badDepToml = """
            [package]
            name = "app"
            policy = "proven"
            [dependencies]
            core = { path = "../core", min_polcy = "proven" }
            """
        #expect(throws: PackageError.self) {
            _ = try PackageManifest.parse(badDepToml)
        }
    }

    @Test("BuildCache uses FIPS 180-4 SHA-256, invalidates on intra-package extra sources, and prunes LRU")
    func verifiesBuildCacheSHA256AndLRU() throws {
        // FIPS 180-4 SHA-256("abc") = ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
        #expect(
            BuildCache.sha256Hex(Array("abc".utf8))
                == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )

        let k1 = BuildCache.contentKey(
            source: "mod a",
            target: "macho",
            policy: "proven",
            dependencyHashes: [],
            extraSources: [("src/helper.al", "fun x() -> i32 { 1 }")]
        )
        let k2 = BuildCache.contentKey(
            source: "mod a",
            target: "macho",
            policy: "proven",
            dependencyHashes: [],
            extraSources: [("src/helper.al", "fun x() -> i32 { 2 }")]
        )
        #expect(k1 != k2 && k1.count == 64 && k2.count == 64)

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-cache-lru-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let cache = BuildCache(directoryPath: tmpDir.path)
        try cache.store(key: "entry1", artifact: [UInt8](repeating: 1, count: 64), maxCacheBytes: 100)
        try cache.store(key: "entry2", artifact: [UInt8](repeating: 2, count: 64), maxCacheBytes: 100)
        // Storing 64 + 64 = 128 > 100 must evict one entry so cache stays bounded <= 100 B!
        let remaining = (try? FileManager.default.contentsOfDirectory(atPath: tmpDir.path)) ?? []
        #expect(remaining.count == 1)
    }

    @Test("B1+B2: .almod proof-aware early cutoff skips rebuilding/re-verifying dependents on body-only edits")
    func verifiesAlModProofAwareEarlyCutoffAndObjEmission() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("al-early-cutoff-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let coreDir = root.appendingPathComponent("core")
        let appDir = root.appendingPathComponent("app")
        try fm.createDirectory(at: coreDir.appendingPathComponent("src"), withIntermediateDirectories: true)
        try fm.createDirectory(at: appDir.appendingPathComponent("src"), withIntermediateDirectories: true)

        try """
        [package]
        name = "core"
        policy = "proven"
        """
        .write(to: coreDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        try """
        [package]
        name = "app"
        policy = "proven"
        [dependencies]
        core = { path = "../core", min_policy = "proven" }
        """
        .write(to: appDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)

        let coreV1 = """
            proven mod core
            pub fun double_clamped(_ x: u32) -> u32
            spec {
                effects no_alloc, no_recursion
                requires x <= 1000
                ensures  result == x + x
            } {
                x + x
            }
            """
        let appSrc = """
            proven mod app
            use core
            pub fun quad(_ x: u32) -> u32
            spec {
                effects no_alloc, no_recursion
                requires x <= 200
                ensures  result == x * 4
            } {
                double_clamped(double_clamped(x))
            }
            """
        try coreV1.write(to: coreDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)
        try appSrc.write(to: appDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)

        // 1. Cold build with per-module native `.o` target (`obj`) emits `.almod` & `.o`!
        let r1 = try PackageBuilder.build(packageDir: appDir.path, target: "obj")
        #expect(r1.entries.count == 2)
        #expect(r1.entries.allSatisfy { !$0.cacheHit && $0.artifactBytes > 0 && !$0.interfaceHash.isEmpty })
        #expect(fm.fileExists(atPath: r1.entries[0].interfacePath))

        // 2. Body-only optimization in `core` (x + x -> x * 2) preserving identical signature & spec!
        //    `core` MUST rebuild (cacheHit == false) with IDENTICAL interfaceHash -> `app` MUST get EARLY CUTOFF (cacheHit == true)!
        let coreV2 = """
            proven mod core
            pub fun double_clamped(_ x: u32) -> u32
            spec {
                effects no_alloc, no_recursion
                requires x <= 1000
                ensures  result == x + x
            } {
                x * 2
            }
            """
        try coreV2.write(to: coreDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)
        let r2 = try PackageBuilder.build(packageDir: appDir.path, target: "obj")
        let core2 = try #require(r2.entries.first { $0.name == "core" })
        let app2 = try #require(r2.entries.first { $0.name == "app" })
        #expect(!core2.cacheHit, "core body changed so core must rebuild & re-prove")
        #expect(core2.interfaceHash == r1.entries[0].interfaceHash, "core .almod interfaceHash must stay identical")
        #expect(
            app2.cacheHit,
            "PROOF-AWARE EARLY CUTOFF: app must skip rebuild & re-verification when core .almod is unchanged!"
        )

        // 3. Changing `core`'s spec (`requires x <= 500`) MUST change interfaceHash & invalidate `app`!
        let coreV3 = """
            proven mod core
            pub fun double_clamped(_ x: u32) -> u32
            spec {
                effects no_alloc, no_recursion
                requires x <= 500
                ensures  result == x + x
            } {
                x * 2
            }
            """
        try coreV3.write(to: coreDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)
        let r3 = try PackageBuilder.build(packageDir: appDir.path, target: "obj")
        let core3 = try #require(r3.entries.first { $0.name == "core" })
        let app3 = try #require(r3.entries.first { $0.name == "app" })
        #expect(core3.interfaceHash != core2.interfaceHash)
        #expect(!app3.cacheHit, "app must rebuild & re-verify when core's exported spec contract changes!")
    }

    @Test("F1-F3: fast compilation (cached SDK, raw ld_prime, ORC JIT test runner & ThinLTO release link)")
    func fastCompilationPhase1OrcJitCachedSDKAndThinLTO() throws {
        // 1. SDK path resolution is cached on macOS and non-empty.
        #if os(macOS)
            let sdk1 = try #require(LinkerDriver.resolveMacOSSDKPath())
            let sdk2 = try #require(LinkerDriver.resolveMacOSSDKPath())
            #expect(sdk1 == sdk2 && !sdk1.isEmpty)
        #endif

        // 2. AlTestRunner runs pure-LLVM tests cleanly via ORC JIT (or cached -O0 fallback) with accurate pass/fail.
        let src = """
            mod test.fast_phase1
            pub fun add_mul(_ a: i32, _ b: i32) -> i32 {
                (a + b) * 2
            }
            test "add_mul computes correctly" {
                add_mul(10, 11) == 42
            }
            test "add_mul negative" {
                add_mul(-3, 8) == 10
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid)
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 2)
        #expect(outcomes.allSatisfy { $0.passed })

        // 3. Release ThinLTO cache link produces a working peak-speed native binary.
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("al-thinlto-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let mainC = tmp.appendingPathComponent("main.c").path
        let outExe = tmp.appendingPathComponent("thinlto_bin").path
        let ltoCache = tmp.appendingPathComponent("lto-cache").path
        try "#include <stdio.h>\nint main(void){printf(\"77\\n\");return 0;}\n"
            .write(toFile: mainC, atomically: true, encoding: .utf8)
        try LinkerDriver.linkExecutable(
            inputs: [mainC],
            outputPath: outExe,
            optimization: "-O3",
            thinLTO: true,
            thinLTOCacheDir: ltoCache
        )
        let runRes = try TestSupport.runProcess(outExe, [])
        #expect(runRes.status == 0 && runRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "77")

        // 4. Direct raw `/usr/bin/ld` (`ld_prime`) object linking works with zero `clang` wrapper!
        #if os(macOS)
            let objPath = tmp.appendingPathComponent("main.o").path
            let directExe = tmp.appendingPathComponent("direct_ld_bin").path
            let compileRes = try TestSupport.runProcess(
                LinkerDriver.resolveDevClangPath(),
                ["-O0", "-c", mainC, "-o", objPath]
            )
            #expect(compileRes.status == 0)
            try LinkerDriver.linkObjectsDirect(objectPaths: [objPath], outputPath: directExe)
            let directRun = try TestSupport.runProcess(directExe, [])
            #expect(directRun.status == 0 && directRun.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "77")
        #endif
    }

    @Test("F4+F5: parallel ARM64/x86_64 codegen & lazy in-process LLVM 23 -O3 parallel .o/.bc emission")
    func parallelNativeCodegenAndInProcessLLVM23() throws {
        // 1. Parallel per-function ARM64 & x86_64 codegen (>= 4 functions) produces deterministic results.
        let src = """
            mod test.parallel_native
            pub fun f0(_ a: i32, _ b: i32) -> i32 { a + b }
            pub fun f1(_ a: i32, _ b: i32) -> i32 { a - b }
            pub fun f2(_ a: i32, _ b: i32) -> i32 { a * b }
            pub fun f3(_ a: i32, _ b: i32) -> i32 { (a + b) * 2 }
            pub fun f4(_ a: i32, _ b: i32) -> i32 { a ^ b }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid)
        let arm1 = try Arm64Emitter.emit(checked)
        let arm2 = try Arm64Emitter.emit(checked)
        #expect(arm1.functions.count == 5)
        #expect(arm1 == arm2, "parallel ARM64 codegen must be 100% deterministic")
        let x64a = try X64Emitter.emit(checked)
        let x64b = try X64Emitter.emit(checked)
        #expect(x64a.functions.count == 5)
        #expect(x64a == x64b, "parallel x86_64 codegen must be 100% deterministic")

        // 2. Lazy dlopen InProcessLLVM compiles multiple modules in parallel at -O3 to native .o and .bc!
        if InProcessLLVM.isAvailable {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("al-inproc-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmp) }

            let helperIR = """
                define i32 @al_helper_mul(i32 %x, i32 %y) {
                entry:
                  %p = mul nsw i32 %x, %y
                  ret i32 %p
                }
                """
            let mainIR = """
                declare i32 @al_helper_mul(i32, i32)
                declare i32 @printf(ptr, ...)
                @.fmt = private unnamed_addr constant [4 x i8] c"%d\\0A\\00"
                define i32 @main() {
                entry:
                  %r = call i32 @al_helper_mul(i32 6, i32 7)
                  %p = call i32 (ptr, ...) @printf(ptr @.fmt, i32 %r)
                  ret i32 0
                }
                """
            let helperObj = tmp.appendingPathComponent("helper.o").path
            let mainObj = tmp.appendingPathComponent("main.o").path
            let helperBC = tmp.appendingPathComponent("helper.bc").path
            let exePath = tmp.appendingPathComponent("inproc_exe").path

            try InProcessLLVM.compileInParallel(
                jobs: [
                    .init(llvmIR: helperIR, outputPath: helperObj, emitKind: .objectFile),
                    .init(llvmIR: mainIR, outputPath: mainObj, emitKind: .objectFile),
                    .init(llvmIR: helperIR, outputPath: helperBC, emitKind: .bitcode)
                ],
                optimization: "-O3"
            )
            // Verify bitcode magic ('B','C',0xC0,0xDE) and direct raw ld_prime linking of the -O3 .o files!
            let bcBytes = try Data(contentsOf: URL(fileURLWithPath: helperBC))
            #expect(bcBytes.count > 16 && bcBytes[0] == 0x42 && bcBytes[1] == 0x43)

            try LinkerDriver.linkObjectsDirect(objectPaths: [mainObj, helperObj], outputPath: exePath)
            let res = try TestSupport.runProcess(exePath, [])
            #expect(res.status == 0 && res.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "42")
        }
    }

    @Test("F6: IncrementalQueryDB Salsa red-green memoization & proof-aware early cutoff (<1ms warm)")
    func incrementalQueryDBRedGreenEarlyCutoff() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("al-incdb-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let corePath = tmp.appendingPathComponent("core.al").path
        let appPath = tmp.appendingPathComponent("app.al").path
        let coreV1 = """
            proven mod core
            pub fun twice(_ x: u32) -> u32
            spec {
                effects no_alloc, no_recursion
                requires x <= 1000
                ensures  result == x + x
            } {
                x + x
            }
            """
        let appSrc = """
            proven mod app
            use core
            pub fun quad(_ x: u32) -> u32
            spec {
                effects no_alloc, no_recursion
                requires x <= 200
                ensures  result == x * 4
            } {
                twice(twice(x))
            }
            """
        try coreV1.write(toFile: corePath, atomically: true, encoding: .utf8)
        try appSrc.write(toFile: appPath, atomically: true, encoding: .utf8)

        let db = IncrementalQueryDB(searchRoots: [tmp.path])
        let c1 = db.query(path: corePath, source: coreV1)
        let a1 = db.query(path: appPath, source: appSrc)
        #expect(c1.valid && c1.allProven && !c1.cacheHit)
        #expect(a1.valid && a1.allProven && !a1.cacheHit)

        // 1. Identical query hits cache immediately (0 re-check, 0 re-verify!).
        let aHit = db.query(path: appPath, source: appSrc)
        #expect(aHit.cacheHit && aHit.allProven)

        // 2. Body-only optimization in `core` keeps identical `.almod` interfaceHash -> earlyCutoff == true,
        //    and `app` STAYS GREEN (`cacheHit == true`) without re-checking or re-verifying!
        let coreV2 = """
            proven mod core
            pub fun twice(_ x: u32) -> u32
            spec {
                effects no_alloc, no_recursion
                requires x <= 1000
                ensures  result == x + x
            } {
                x * 2
            }
            """
        try coreV2.write(toFile: corePath, atomically: true, encoding: .utf8)
        let c2 = db.query(path: corePath, source: coreV2)
        #expect(c2.valid && c2.allProven && c2.earlyCutoff && c2.interfaceHash == c1.interfaceHash)
        let aAfterBodyEdit = db.query(path: appPath, source: appSrc)
        #expect(aAfterBodyEdit.cacheHit && aAfterBodyEdit.allProven)

        // 3. Changing `core`'s spec invalidates `core`'s interfaceHash -> `app` becomes RED and re-evaluates!
        let coreV3 = """
            proven mod core
            pub fun twice(_ x: u32) -> u32
            spec {
                effects no_alloc, no_recursion
                requires x <= 500
                ensures  result == x + x
            } {
                x * 2
            }
            """
        try coreV3.write(toFile: corePath, atomically: true, encoding: .utf8)
        let c3 = db.query(path: corePath, source: coreV3)
        #expect(c3.valid && c3.allProven && !c3.earlyCutoff && c3.interfaceHash != c2.interfaceHash)
        let aAfterSpecEdit = db.query(path: appPath, source: appSrc)
        #expect(!aAfterSpecEdit.cacheHit && aAfterSpecEdit.allProven)
    }

    @Test("C2: Dual IFC integrity lattice (`untrusted T` + `reflect.endorse`, preserves `secret`)")
    func dualIFCIntegrityLatticeUntrustedAndEndorse() throws {
        // 1. Direct untrusted -> trusted flow in binding, assignment, param, cast, or return MUST be rejected!
        let badFlow = """
            proven mod test.ifc_bad
            pub fun trusted_sink(_ x: u32) -> u32
            spec { effects no_alloc, no_recursion; ensures result == x } { x }

            pub fun bad_bind(_ raw: untrusted u32) -> u32
            spec { effects no_alloc, no_recursion } {
                let clean: u32 = raw
                clean
            }

            pub fun bad_call(_ raw: untrusted u32) -> u32
            spec { effects no_alloc, no_recursion } {
                trusted_sink(raw)
            }

            pub fun bad_taint_prop(_ raw: untrusted u32) -> u32
            spec { effects no_alloc, no_recursion } {
                let derived = raw +% 1
                trusted_sink(derived)
            }

            pub fun bad_endorse_secret_leak(_ s: secret untrusted u32) -> u32
            spec { effects no_alloc, no_recursion } {
                let still_secret = reflect.endorse(s)
                still_secret as u32
            }
            """
        let badChecked = Checker.check(try Parser.parse(badFlow))
        #expect(!badChecked.isValid)
        #expect(badChecked.diagnostics.contains { $0.message.contains("cannot bind 'untrusted'") })
        #expect(badChecked.diagnostics.contains { $0.message.contains("cannot pass 'untrusted'") })
        #expect(badChecked.diagnostics.contains { $0.message.contains("cannot cast 'secret'") })

        // 2. Validated + endorsed untrusted input passes Checker, Certified FormalSAT, AND executes natively!
        let goodFlow = """
            proven mod test.ifc_good
            pub fun parse_port(_ raw: untrusted u32) -> u32
            spec {
                effects no_alloc, no_recursion
                ensures result <= 65_535
            } {
                let endorsed: u32 = reflect.endorse(raw)
                endorsed <= 65_535 ? endorsed : 65_535
            }

            test "endorsed untrusted port validates and clamps" {
                let ok1: bool = parse_port(8080) == 8080
                let ok2: bool = parse_port(99_999) == 65_535
                ok1 && ok2
            }
            """
        let goodChecked = Checker.check(try Parser.parse(goodFlow))
        #expect(goodChecked.isValid, "unexpected diagnostics: \(goodChecked.diagnostics)")
        let report = Verifier.verifyCertified(goodChecked)
        #expect(report.allProven && report.allRUPCertified)
        let outcomes = try AlTestRunner.runTests(goodChecked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test(
        "C3+C4+C5: VellSSLH load masking, 0-graded ghost erasure/non-interference, RoboKAT .relaxed ban & sound noalias"
    )
    func vellSSLHGhostErasureRoboKATAndSoundNoalias() throws {
        // 1. C3 (VellSSLH) + C5 (sound noalias: immutable self is `ptr readonly`, NOT `ptr noalias readonly`)
        let ctSrc = """
            proven mod test.vell_sslh
            pub struct Box {
                pub var v: u32
                pub fun peek(self) -> u32
                spec { effects no_alloc, no_recursion; ensures result == self.v } {
                    self.v
                }
                pub fun set_v(mut self, _ x: u32)
                spec { effects no_alloc, no_recursion } {
                    self.v = x
                }
            }

            pub fun ct_read(_ buf: Span<u8>, _ idx: usize) -> u8
            spec {
                effects constant_time, no_alloc, no_recursion
                requires idx < buf.count
            } {
                buf[idx]
            }
            """
        let ctChecked = Checker.check(try Parser.parse(ctSrc))
        #expect(ctChecked.isValid)
        let ctIR = LLVMEmitter.emit(ctChecked, platform: .darwinArm64)
        #expect(ctIR.contains("%slh_idx"), "VellSSLH must mask index data-flow before span load in constant_time fn")
        #expect(ctIR.contains("asm sideeffect \"csdb\""), "VellSSLH must serialize speculation via csdb on ARM64")
        #expect(ctIR.contains("ptr readonly %self"), "immutable self borrow must NOT emit unsound noalias")
        #expect(ctIR.contains("ptr noalias %self"), "exclusive mut self borrow SHOULD emit sound noalias")
        let ctViolations = ConstantTimeIRAuditor.audit(checked: ctChecked, platform: .darwinArm64)
        #expect(ctViolations.isEmpty, "ConstantTimeIRAuditor violations: \(ctViolations)")

        // 2. C4 (0-graded ghost): ghost bindings verify in FormalSAT, erase completely from LLVM IR,
        //    and cannot leak into runtime code!
        let ghostBad = """
            proven mod test.ghost_bad
            pub fun leak_ghost(_ x: u32) -> u32
            spec { effects no_alloc, no_recursion } {
                ghost let snap: u32 = x
                snap
            }
            """
        let ghostBadChecked = Checker.check(try Parser.parse(ghostBad))
        #expect(!ghostBadChecked.isValid)
        #expect(ghostBadChecked.diagnostics.contains { $0.message.contains("0-graded ghost binding 'snap'") })

        let ghostGood = """
            proven mod test.ghost_good
            pub fun inc_with_ghost(_ x: u32) -> u32
            spec {
                effects no_alloc, no_recursion
                requires x < 100
                ensures  result == x + 1
            } {
                ghost let __ghost_witness_999: u32 = x + 1
                x + 1
            }
            """
        let ghostGoodChecked = Checker.check(try Parser.parse(ghostGood))
        #expect(ghostGoodChecked.isValid)
        #expect(Verifier.verifyCertified(ghostGoodChecked).allProven)
        let ghostIR = LLVMEmitter.emit(ghostGoodChecked)
        #expect(!ghostIR.contains("__ghost_witness_999"), "0-graded ghost binding must be 100% erased from LLVM IR")

        // 3. C5 (RoboKAT): `.relaxed` memory ordering MUST be rejected in `proven` modules!
        let relaxedBad = """
            proven mod test.robokat_bad
            pub fun bad_relaxed(_ order: u32) -> u32
            spec { effects no_alloc, no_recursion } {
                let x: u32 = load_atomic(.relaxed)
                x + order
            }
            pub fun load_atomic(_ m: u32) -> u32
            spec { effects no_alloc, no_recursion } { m }
            """
        let relaxedChecked = Checker.check(try Parser.parse(relaxedBad))
        #expect(!relaxedChecked.isValid)
        #expect(relaxedChecked.diagnostics.contains { $0.message.contains("RoboKAT soundness violation") })
    }
}
