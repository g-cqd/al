internal import AlCheck
internal import AlEmitC
internal import AlEmitLLVM
internal import AlLex
internal import AlLint
internal import AlParse
internal import AlProcess
internal import AlVerify
internal import CAlBootstrap
internal import Foundation
internal import Testing

@Suite("al Self-Hosting: Pure-al Bootstrap Seed, Linter, FormalSAT & LLVM/C11 Compiler")
struct SelfHostTests {
    private static let seedFiles = [
        "bootstrap/lexer/token.al",
        "bootstrap/lexer/scanners.al",
        "bootstrap/lexer/lexer.al",
        "bootstrap/parser/cursor.al",
        "bootstrap/checker/check.al",
        "bootstrap/lint/format_helpers.al",
        "bootstrap/lint/style_directives.al",
        "bootstrap/lint/linter.al",
        "bootstrap/graph/scc.al",
        "bootstrap/verify/session_ic3.al",
        "std/formal/sat.al",
        "bootstrap/analyze/cfg.al",
        "bootstrap/analyze/deadcode.al",
        "bootstrap/analyze/clones.al",
        "bootstrap/crypto/sha256.al",
        "std/formal/cdcl_heap.al",
        "std/formal/cdcl_bcp.al",
        "std/formal/cdcl_analyze.al",
        "std/formal/cdcl.al",
        "std/formal/rup.al",
        "std/formal/smt_lexer.al",
        "std/formal/smt_dag.al",
        "std/formal/smt_parser.al",
        "std/formal/smt_blast_gates.al",
        "std/formal/smt_blast_div.al",
        "std/formal/smt_blast.al",
        "std/formal/smt_blast_ops.al",
        "std/formal/smt_blast_dag.al",
        "std/formal/smt_solver.al",
        "std/formal/weak_memory_axioms.al",
        "std/formal/weak_memory.al"
    ]

    private static let seedPublicSymbols = [
        "al_lex_tokenize",
        "al_style_parse_comment",
        "al_lint_module_with_limits",
        "al_graph_kahn_sort",
        "al_graph_tarjan_scc",
        "al_session_verify_safety",
        "al_sat_solve",
        "al_cfg_dominators",
        "al_cfg_liveness",
        "al_cfg_held_exits",
        "al_dead_leveled_reach",
        "al_dead_group_roots",
        "al_clone_normalize_tokens",
        "al_clone_find_pairs",
        "al_sha256_bytes",
        "al_sha256_hex",
        "al_smt_check_certified",
        "al_weak_memory_explore"
    ]

    @Test(
        "Every active bootstrap seed .al file passes AlLinter (0 violations) AND FormalSAT self-verification"
    )
    func bootstrapSelfVerificationAndLinting() throws {
        var totalProvenObligations = 0
        for rel in Self.seedFiles {
            let fileURL = TestSupport.repoRoot.appendingPathComponent(rel)
            let src = try String(contentsOf: fileURL, encoding: .utf8)
            let rawMod = try Parser.parse(src)
            let requireProven = !rel.hasPrefix("std/formal/")
            if requireProven {
                #expect(rawMod.policy >= .proven, "Active bootstrap seed \(rel) must be 'proven mod'")
            }

            let violations = AlLinter.lint(source: src, module: rawMod)
            #expect(violations.isEmpty, "AlLinter violations in \(rel): \(violations)")

            let mod = ModuleLoader.resolve(rawMod, filePath: fileURL.path)
            let checked = Checker.check(mod)
            #expect(checked.isValid, "Checker diagnostics in \(rel): \(checked.diagnostics)")

            let report = Verifier.verify(checked)
            #expect(report.allProven, "FormalSAT failed on \(rel): \(report.receipts)")
            if requireProven {
                #expect(
                    report.receipts.allSatisfy { $0.status == .proven },
                    "Zero deferred functions allowed in proven bootstrap seed \(rel)"
                )
            }
            totalProvenObligations += report.receipts.reduce(0) { $0 + $1.obligationsChecked }
        }
        #expect(totalProvenObligations >= 500)
    }

    @Test("Sources/CAlBootstrap/ seed matches CEmitter.emitBundle(bootstrap/*.al) byte-for-byte (zero drift)")
    func bootstrapSeedZeroDrift() throws {
        let modules = try Self.seedFiles.map { rel -> CheckedModule in
            let url = TestSupport.repoRoot.appendingPathComponent(rel)
            let src = try String(contentsOf: url, encoding: .utf8)
            let parsed = try Parser.parse(src)
            let resolved =
                parsed.imports.isEmpty
                ? parsed
                : ModuleLoader.resolve(parsed, filePath: url.path, searchRoots: [TestSupport.repoRoot.path])
            return Checker.check(resolved)
        }
        let bundle = CEmitter.emitBundle(
            modules,
            headerName: "al_bootstrap_lexer.h",
            publicSymbols: Set(Self.seedPublicSymbols)
        )
        let onDiskHeader = try String(
            contentsOf: TestSupport.repoRoot.appendingPathComponent(
                "Sources/CAlBootstrap/include/al_bootstrap_lexer.h"
            ),
            encoding: .utf8
        )
        let onDiskSource = try String(
            contentsOf: TestSupport.repoRoot.appendingPathComponent("Sources/CAlBootstrap/al_bootstrap_lexer.c"),
            encoding: .utf8
        )
        #expect(bundle.header == onDiskHeader, "al_bootstrap_lexer.h drifted; run `al selfhost regen-seed`")
        #expect(bundle.source == onDiskSource, "al_bootstrap_lexer.c drifted; run `al selfhost regen-seed`")
    }

    @Test("Pure-al al_pure_cli.al and all bootstrap LLVM/C11 compiler modules pass strict AlLinter (0 violations)")
    func pureAlCompilerPassesStrictLint() throws {
        let root = TestSupport.repoRoot.appendingPathComponent("bootstrap")
        let fm = FileManager.default
        let enumerator = try #require(fm.enumerator(at: root, includingPropertiesForKeys: nil))
        var checkedCount = 0
        for case let url as URL in enumerator where url.pathExtension == "al" {
            let rel = url.path.replacingOccurrences(of: TestSupport.repoRoot.path + "/", with: "")
            if rel.hasPrefix("bootstrap/tests/") { continue }
            let src = try String(contentsOf: url, encoding: .utf8)
            let mod = try Parser.parse(src)
            let violations = AlLinter.lint(source: src, module: mod)
            #expect(violations.isEmpty, "AlLinter violations in \(rel): \(violations)")
            checkedCount += 1
        }
        #expect(checkedCount >= 40)
    }

    @Test("Pure-al CAlBootstrap lexer & Kahn topological sort match expected outputs")
    func bootstrapLexerAndKahnSort() {
        let src = "pub fun add(_ a: i32, _ b: i32) -> i32 { a + b }\n"
        let bytes = Array(src.utf8)
        var toks = [UInt64](repeating: 0, count: 64)
        var scratch = [UInt8](repeating: 0, count: 32)
        let count = bytes.withUnsafeBufferPointer { bPtr in
            toks.withUnsafeMutableBufferPointer { tPtr in
                scratch.withUnsafeMutableBufferPointer { sPtr in
                    al_lex_tokenize(
                        al_span_u8(ptr: UnsafeMutablePointer(mutating: bPtr.baseAddress), count: bPtr.count),
                        al_span_u64(ptr: tPtr.baseAddress, count: tPtr.count),
                        al_span_u8(ptr: sPtr.baseAddress, count: sPtr.count)
                    )
                }
            }
        }
        #expect(count > 10)

        let rowPtr: [UInt32] = [0, 1, 2, 2]
        let colIdx: [UInt32] = [1, 2]
        var indeg = [UInt32](repeating: 0, count: 3)
        var visited = [UInt8](repeating: 0, count: 3)
        var order = [UInt32](repeating: 0, count: 3)
        let sorted = rowPtr.withUnsafeBufferPointer { rPtr in
            colIdx.withUnsafeBufferPointer { cPtr in
                indeg.withUnsafeMutableBufferPointer { iPtr in
                    visited.withUnsafeMutableBufferPointer { vPtr in
                        order.withUnsafeMutableBufferPointer { oPtr in
                            al_graph_kahn_sort(
                                3,
                                al_span_u32(ptr: UnsafeMutablePointer(mutating: rPtr.baseAddress), count: rPtr.count),
                                al_span_u32(ptr: UnsafeMutablePointer(mutating: cPtr.baseAddress), count: cPtr.count),
                                al_span_u32(ptr: iPtr.baseAddress, count: iPtr.count),
                                al_span_u8(ptr: vPtr.baseAddress, count: vPtr.count),
                                al_span_u32(ptr: oPtr.baseAddress, count: oPtr.count)
                            )
                        }
                    }
                }
            }
        }
        #expect(sorted == 3)
        #expect(order == [0, 1, 2])
    }

    private func runInDir(_ executable: String, args: [String], cwd: String) -> AlProcess.Output {
        AlProcess.run(
            "/bin/sh",
            args: ["-c", "cd \"$1\" && shift && exec \"$@\"", "sh", cwd, executable] + args,
            captureStdout: true,
            captureStderr: true
        )
    }

    private static var linuxLinkFlags: [String] {
        #if os(Linux)
            ["-rdynamic", "-lm", "-lpthread", "-ldl"]
        #else
            []
        #endif
    }

    private func buildStage0AndStage1(in tmpDir: URL) throws -> (exe1: String, rootPath: String) {
        let rootPath = TestSupport.repoRoot.path
        let cliPath = TestSupport.repoRoot.appendingPathComponent("bootstrap/driver/al_pure_cli.al").path
        let parsed = try Parser.parse(try String(contentsOfFile: cliPath, encoding: .utf8))
        let checked = Checker.check(ModuleLoader.resolve(parsed, filePath: cliPath, searchRoots: [rootPath]))
        #expect(checked.isValid, "al_pure_cli failed Checker: \(checked.diagnostics)")

        let ll0 = tmpDir.appendingPathComponent("al_pure_0.ll").path
        let exe0 = tmpDir.appendingPathComponent("al_pure_0").path
        try LLVMEmitter.emit(checked).write(toFile: ll0, atomically: true, encoding: .utf8)
        let ccRes = AlProcess.run(
            "/usr/bin/clang",
            args: ["-O2", "-Wno-override-module", ll0, "-o", exe0] + Self.linuxLinkFlags,
            captureStdout: true,
            captureStderr: true
        )
        #expect(ccRes.status == 0, "clang al_pure_0 failed: \(ccRes.combinedOutput)")

        let exe1 = tmpDir.appendingPathComponent("al_pure_1").path
        let b1 = runInDir(
            exe0,
            args: ["build", "--auto", "-O0", "-o", exe1, "bootstrap/driver/al_pure_cli.al"],
            cwd: rootPath
        )
        #expect(b1.status == 0, "Stage 0 -> 1 failed: \(b1.combinedOutput)")
        return (exe1, rootPath)
    }

    private func verifyObjectCacheTamperRefusal(exe1: String, rootPath: String, cacheDir: String, outExe: String) throws
    {
        let b2Cold = runInDir(
            exe1,
            args: ["build", "--auto", "-O0", "--cache", cacheDir, "-o", outExe, "bootstrap/driver/al_pure_cli.al"],
            cwd: rootPath
        )
        #expect(b2Cold.status == 0, "Stage 1 -> 2 (cold cache) failed: \(b2Cold.combinedOutput)")
        let cachePerms = (try? FileManager.default.attributesOfItem(atPath: cacheDir)[.posixPermissions] as? Int) ?? 0
        #expect((cachePerms & 0o777) == 0o700, "object cache dir must be 0o700, got \(String(cachePerms, radix: 8))")

        let b2Warm = runInDir(
            exe1,
            args: ["build", "--auto", "-O0", "--cache", cacheDir, "-o", outExe, "bootstrap/driver/al_pure_cli.al"],
            cwd: rootPath
        )
        #expect(
            b2Warm.status == 0 && b2Warm.combinedOutput.contains("cached ")
                && !b2Warm.combinedOutput.contains("cached 0/"),
            "warm: \(b2Warm.combinedOutput)"
        )

        let firstObj = try #require(
            (try FileManager.default.contentsOfDirectory(atPath: cacheDir)).filter { $0.hasSuffix(".o") }.sorted().first
        )
        let firstObjPath = (cacheDir as NSString).appendingPathComponent(firstObj)
        var objBytes = Array(try Data(contentsOf: URL(fileURLWithPath: firstObjPath)))
        objBytes[0] ^= 0xFF
        try Data(objBytes).write(to: URL(fileURLWithPath: firstObjPath))
        let b2Tamp = runInDir(
            exe1,
            args: ["build", "--auto", "-O0", "--cache", cacheDir, "-o", outExe, "bootstrap/driver/al_pure_cli.al"],
            cwd: rootPath
        )
        #expect(
            b2Tamp.status == 0 && b2Tamp.combinedOutput.contains("cached 7/8 shards"),
            "tamper: \(b2Tamp.combinedOutput)"
        )
    }

    @Test(
        "Slice 0 Gate: Stage-0 -> Stage-1 -> Stage-2 al_pure_cli fixed-point, SHA-256 cache tamper refusal & fail-loud checks"
    )
    func pureAlStage1Stage2AndCacheHardeningGate() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-selfhost-gate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let (exe1, rootPath) = try buildStage0AndStage1(in: tmpDir)
        let exe2 = tmpDir.appendingPathComponent("al_pure_2").path
        try verifyObjectCacheTamperRefusal(
            exe1: exe1,
            rootPath: rootPath,
            cacheDir: tmpDir.appendingPathComponent("obj_cache").path,
            outExe: exe2
        )

        // Stage 1 vs Stage 2 LLVM IR text fixed-point parity (`al_pure_1.ll == al_pure_2.ll`).
        let ll1 = tmpDir.appendingPathComponent("al_pure_1.ll").path
        let ll2 = tmpDir.appendingPathComponent("al_pure_2.ll").path
        let e1 = runInDir(
            exe1,
            args: ["emit-llvm", "--auto", "-o", ll1, "bootstrap/driver/al_pure_cli.al"],
            cwd: rootPath
        )
        let e2 = runInDir(
            exe2,
            args: ["emit-llvm", "--auto", "-o", ll2, "bootstrap/driver/al_pure_cli.al"],
            cwd: rootPath
        )
        #expect(e1.status == 0 && e2.status == 0)
        #expect(try Data(contentsOf: URL(fileURLWithPath: ll1)) == Data(contentsOf: URL(fileURLWithPath: ll2)))

        // SH-5: Non-constant stack Span count rejected cleanly (rc == 22).
        let dynFile = tmpDir.appendingPathComponent("dyn_span.al").path
        try "mod test.dyn\npub fun f(_ n: usize) -> usize { var s = Span<u8>(stack: n)\ns.count }\n"
            .write(toFile: dynFile, atomically: true, encoding: .utf8)
        let dynRes = runInDir(
            exe1,
            args: ["build-obj", "-O0", "-o", tmpDir.appendingPathComponent("dyn.o").path, dynFile],
            cwd: rootPath
        )
        #expect(dynRes.status == 22, "non-constant stack Span must fail with rc=22, got \(dynRes.status)")

        // SH-1 fail-loud: Unresolved callee fails loudly with rc == 21.
        let missFile = tmpDir.appendingPathComponent("miss.al").path
        try "mod test.miss\npub fun main() -> i32 { DoesNotExist.ghost(1) as i32 }\n"
            .write(toFile: missFile, atomically: true, encoding: .utf8)
        let missRes = runInDir(
            exe1,
            args: ["build-obj", "-O0", "-o", tmpDir.appendingPathComponent("miss.o").path, missFile],
            cwd: rootPath
        )
        #expect(missRes.status == 21 && missRes.combinedOutput.contains("unresolved callee: DoesNotExist__ghost"))

        // Wave 1 parity: Stage-1 al_pure compiles & executes Optional<T> (nil, ??, if let, guard let) + Tuples.
        let optTupleFile = tmpDir.appendingPathComponent("opt_tuple.al").path
        let optTupleSrc = """
            mod probe.w1_opt_tuple
            pub fun maybeVal(_ flag: bool) -> i64? {
                if flag { return 42 }
                nil
            }
            pub fun makePair(_ a: i64, _ b: i64) -> (first: i64, second: i64) {
                (first: a, second: b)
            }
            pub fun main() -> i32 {
                let some: i64? = maybeVal(true)
                let none: i64? = maybeVal(false)
                let zero: i64? = 0
                if some == nil || none != nil || zero == nil { return 1 }
                if (some ?? 99) != 42 || (none ?? 77) != 77 || (zero ?? 88) != 0 { return 2 }
                var unwrapped: i64 = 0
                if let x = some { unwrapped = x } else { return 3 }
                guard let y = some else { return 4 }
                let p: (first: i64, second: i64) = makePair(10, 32)
                let (a, b) = p
                if unwrapped != 42 || y != 42 || p.0 +% p.1 != 42 || a +% b != 42 { return 5 }
                0
            }
            """
        try optTupleSrc.write(toFile: optTupleFile, atomically: true, encoding: .utf8)
        let optTupleRun = runInDir(exe1, args: ["run", optTupleFile], cwd: rootPath)
        #expect(optTupleRun.status == 0, "Wave 1 Optional/Tuple ORC JIT failed: \(optTupleRun.combinedOutput)")
    }
}
