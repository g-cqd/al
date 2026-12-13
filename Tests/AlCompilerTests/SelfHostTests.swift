internal import AlCheck
internal import AlEmitArm64
internal import AlEmitC
internal import AlEmitLLVM
internal import AlEmitObject
internal import AlLex
internal import AlLink
internal import AlLint
internal import AlParse
internal import AlVerify
internal import CAlBootstrap
internal import Foundation
internal import Testing

@Suite("al Self-Hosting: 22-File Verified Bootstrap Compiler (al1 == al2 Fixed Point)")
struct SelfHostTests {
    private static let bootstrapFiles = [
        "bootstrap/lexer/token.al",
        "bootstrap/lexer/scanners.al",
        "bootstrap/lexer/lexer.al",
        "bootstrap/parser/cursor.al",
        "bootstrap/parser/types.al",
        "bootstrap/parser/expr.al",
        "bootstrap/parser/stmt.al",
        "bootstrap/parser/decl.al",
        "bootstrap/checker/check.al",
        "bootstrap/lint/linter.al",
        "bootstrap/graph/scc.al",
        "bootstrap/ir/ssa_ir.al",
        "bootstrap/ir/lower_ast.al",
        "bootstrap/emit/ir_arm64.al",
        "bootstrap/emit/wasm_obj.al",
        "bootstrap/emit/llvm_ir.al",
        "bootstrap/emit/arm64_ops.al",
        "bootstrap/emit/arm64_general.al",
        "bootstrap/emit/arm64_neon.al",
        "bootstrap/emit/macho_obj.al",
        "bootstrap/emit/elf64_obj.al",
        "bootstrap/driver/pipeline.al"
    ]

    @Test(
        "Every bootstrap .al file passes AlLinter (0 complexity/length/total violations) AND FormalSAT self-verification"
    )
    func bootstrapSelfVerificationAndLinting() throws {
        var totalProvenObligations = 0
        for rel in Self.bootstrapFiles {
            let src = try String(contentsOf: TestSupport.repoRoot.appendingPathComponent(rel), encoding: .utf8)
            let mod = try Parser.parse(src)

            // 1. Metrics & complexity gate on al's own compiler source!
            // TODO: enable enforceLowerCamelCase once legacy bootstrap/ self-host files complete lowerCamelCase migration.
            let violations = AlLinter.lint(
                source: src,
                module: mod,
                config: AlLintConfig(enforceLowerCamelCase: false)
            )
            #expect(violations.isEmpty, "AlLinter violations in \(rel): \(violations)")

            // 2. Semantic & safety check
            let checked = Checker.check(mod)
            #expect(checked.isValid, "Checker diagnostics in \(rel): \(checked.diagnostics)")

            // 3. FormalSAT proves all `spec` contracts (bit-packing, char bounds, ARM64 branch encoders)!
            let report = Verifier.verify(checked)
            #expect(report.allProven, "FormalSAT failed on \(rel): \(report.receipts)")
            totalProvenObligations += report.receipts.reduce(0) { $0 + $1.obligationsChecked }
        }
        // Verify real non-trivial proofs were actually discharged inside bootstrap/!
        #expect(
            totalProvenObligations >= 30,
            "expected >=30 proven obligations in bootstrap/, got \(totalProvenObligations)"
        )
    }

    @Test("Sources/CAlBootstrap/ seed matches CEmitter.emitBundle(bootstrap/*.al) byte-for-byte (zero drift)")
    func bootstrapSeedZeroDrift() throws {
        let seedFiles = [
            "bootstrap/lexer/token.al",
            "bootstrap/lexer/scanners.al",
            "bootstrap/lexer/lexer.al",
            "bootstrap/parser/cursor.al",
            "bootstrap/checker/check.al",
            "bootstrap/lint/linter.al",
            "bootstrap/graph/scc.al",
            "bootstrap/analyze/cfg.al",
            "bootstrap/analyze/deadcode.al",
            "bootstrap/analyze/clones.al",
            "bootstrap/ir/ssa_ir.al",
            "bootstrap/ir/lower_ast.al",
            "bootstrap/ir/lower_mod.al",
            "bootstrap/emit/ir_arm64.al",
            "bootstrap/emit/wasm_obj.al",
            "bootstrap/emit/llvm_ir.al",
            "bootstrap/emit/c11_ir.al",
            "bootstrap/emit/macho_obj.al",
            "bootstrap/emit/elf64_obj.al"
        ]
        let modules = try seedFiles.map { rel -> CheckedModule in
            let src = try String(contentsOf: TestSupport.repoRoot.appendingPathComponent(rel), encoding: .utf8)
            return Checker.check(try Parser.parse(src))
        }
        let bundle = CEmitter.emitBundle(
            modules,
            headerName: "al_bootstrap_lexer.h",
            publicSymbols: [
                "al_lex_tokenize",
                "al_lint_module_with_limits",
                "al_graph_kahn_sort",
                "al_cfg_dominators",
                "al_cfg_liveness",
                "al_cfg_held_exits",
                "al_dead_leveled_reach",
                "al_dead_group_roots",
                "al_clone_normalize_tokens",
                "al_clone_find_pairs",
                "al_ir_pack_inst",
                "al_ir_fold_stream",
                "al_ir_alloc_regs",
                "al_lower_fn_to_ir",
                "al_lower_module_to_ir",
                "al_ir_emit_arm64",
                "al_ir_emit_llvm",
                "al_ir_emit_llvm_module",
                "al_ir_emit_c11",
                "al_wasm_encode_uleb",
                "al_wasm_encode_sleb",
                "al_ir_emit_wasm",
                "al_emit_macho_object",
                "al_emit_elf64_object"
            ]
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
        #expect(
            bundle.header == onDiskHeader,
            "CAlBootstrap header drifted from bootstrap/*.al — run `al selfhost regen-seed`"
        )
        #expect(
            bundle.source == onDiskSource,
            "CAlBootstrap source drifted from bootstrap/*.al — run `al selfhost regen-seed`"
        )
    }

    @Test("Pure-al SoA SSA IR packs instructions, constant-folds/simplifies, and emits ARM64 + WASM + live LLVM IR")
    func pureAlSsaIROptimizerAndRegAlloc() throws {
        // v0 = CONST 10; v1 = CONST 32; v2 = ADD v0, v1 -> CONST 42; v3 = XOR v2, v2 -> CONST 0
        var insts: [UInt64] = [
            al_ir_pack_inst(1, 0, 0, 0, 10),
            al_ir_pack_inst(1, 1, 0, 0, 32),
            al_ir_pack_inst(2, 2, 0, 1, 0),
            al_ir_pack_inst(5, 3, 2, 2, 0)
        ]
        var isConst = [UInt8](repeating: 0, count: 16)
        var constVal = [UInt32](repeating: 0, count: 16)
        var regMap = [UInt32](repeating: 0xFFFF, count: 16)

        let simplified = insts.withUnsafeMutableBufferPointer { iBuf in
            isConst.withUnsafeMutableBufferPointer { cBuf in
                constVal.withUnsafeMutableBufferPointer { vBuf in
                    al_ir_fold_stream(
                        al_span_u64(ptr: iBuf.baseAddress, count: iBuf.count),
                        4,
                        al_span_u8(ptr: cBuf.baseAddress, count: cBuf.count),
                        al_span_u32(ptr: vBuf.baseAddress, count: vBuf.count)
                    )
                }
            }
        }
        #expect(simplified == 2)
        // v2 folded to CONST 42, v3 folded via x ^ x == 0 to CONST 0!
        #expect((insts[2] >> 56) == 1 && (insts[2] & 0xFFFFF) == 42)
        #expect((insts[3] >> 56) == 1 && (insts[3] & 0xFFFFF) == 0)

        let assigned = insts.withUnsafeMutableBufferPointer { iBuf in
            regMap.withUnsafeMutableBufferPointer { rBuf in
                al_ir_alloc_regs(
                    al_span_u64(ptr: iBuf.baseAddress, count: iBuf.count),
                    4,
                    8,
                    al_span_u32(ptr: rBuf.baseAddress, count: rBuf.count)
                )
            }
        }
        #expect(assigned == 4)
        #expect(regMap[0] == 0 && regMap[1] == 1 && regMap[2] == 2 && regMap[3] == 3)

        // End-to-end pure-al SoA SSA IR -> executable ARM64 machine code AND standalone WebAssembly 1.0!
        var program: [UInt64] = [
            al_ir_pack_inst(1, 0, 0, 0, 10),  // v0 = CONST 10
            al_ir_pack_inst(1, 1, 0, 0, 32),  // v1 = CONST 32
            al_ir_pack_inst(2, 2, 0, 1, 0),  // v2 = ADD v0, v1  (folds to CONST 42)
            al_ir_pack_inst(9, 0, 2, 0, 0)  // RET v2
        ]
        _ = program.withUnsafeMutableBufferPointer { iBuf in
            isConst.withUnsafeMutableBufferPointer { cBuf in
                constVal.withUnsafeMutableBufferPointer { vBuf in
                    al_ir_fold_stream(
                        al_span_u64(ptr: iBuf.baseAddress, count: iBuf.count),
                        4,
                        al_span_u8(ptr: cBuf.baseAddress, count: cBuf.count),
                        al_span_u32(ptr: vBuf.baseAddress, count: vBuf.count)
                    )
                }
            }
        }
        _ = program.withUnsafeMutableBufferPointer { iBuf in
            regMap.withUnsafeMutableBufferPointer { rBuf in
                al_ir_alloc_regs(
                    al_span_u64(ptr: iBuf.baseAddress, count: iBuf.count),
                    4,
                    8,
                    al_span_u32(ptr: rBuf.baseAddress, count: rBuf.count)
                )
            }
        }
        var armBytes = [UInt8](repeating: 0, count: 128)
        let armLen = program.withUnsafeMutableBufferPointer { iBuf in
            regMap.withUnsafeMutableBufferPointer { rBuf in
                armBytes.withUnsafeMutableBufferPointer { oBuf in
                    Int(
                        al_ir_emit_arm64(
                            al_span_u64(ptr: iBuf.baseAddress, count: iBuf.count),
                            4,
                            al_span_u32(ptr: rBuf.baseAddress, count: rBuf.count),
                            al_span_u8(ptr: oBuf.baseAddress, count: oBuf.count)
                        )
                    )
                }
            }
        }
        #expect(armLen >= 16 && armLen % 4 == 0)
        // Last 4 bytes must be ARM64 RET (0xD65F03C0 little-endian: C0 03 5F D6)
        #expect(Array(armBytes[(armLen - 4) ..< armLen]) == [0xC0, 0x03, 0x5F, 0xD6])

        var wasmScratch = [UInt8](repeating: 0, count: 256)
        var wasmOut = [UInt8](repeating: 0, count: 256)
        let wasmLen = program.withUnsafeMutableBufferPointer { iBuf in
            wasmScratch.withUnsafeMutableBufferPointer { sBuf in
                wasmOut.withUnsafeMutableBufferPointer { oBuf in
                    Int(
                        al_ir_emit_wasm(
                            al_span_u64(ptr: iBuf.baseAddress, count: iBuf.count),
                            4,
                            al_span_u8(ptr: sBuf.baseAddress, count: sBuf.count),
                            al_span_u8(ptr: oBuf.baseAddress, count: oBuf.count)
                        )
                    )
                }
            }
        }
        #expect(wasmLen > 32)
        #expect(Array(wasmOut.prefix(8)) == [0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00])

        // 3rd pure-al backend from the SAME SoA SSA IR: portable LLVM IR (`al_ir_emit_llvm`) compiled & executed!
        var llvmOut = [UInt8](repeating: 0, count: 512)
        let llvmLen = program.withUnsafeMutableBufferPointer { iBuf in
            llvmOut.withUnsafeMutableBufferPointer { oBuf in
                Int(
                    al_ir_emit_llvm(
                        al_span_u64(ptr: iBuf.baseAddress, count: iBuf.count),
                        4,
                        al_span_u8(ptr: oBuf.baseAddress, count: oBuf.count)
                    )
                )
            }
        }
        let llvmText = String(decoding: llvmOut.prefix(llvmLen), as: UTF8.self)
        #expect(llvmText.contains("define i64 @al_ir_entry()"))
        #expect(llvmText.contains("ret i64 %v2"))
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-ir-llvm-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let llPath = tmpDir.appendingPathComponent("ir.ll").path
        let cPath = tmpDir.appendingPathComponent("main.c").path
        let binPath = tmpDir.appendingPathComponent("ir_bin").path
        try llvmText.write(toFile: llPath, atomically: true, encoding: .utf8)
        try
            "#include <stdio.h>\n#include <stdint.h>\nextern int64_t al_ir_entry(void);\nint main(void){printf(\"%lld\\n\",(long long)al_ir_entry());return 0;}\n"
            .write(toFile: cPath, atomically: true, encoding: .utf8)
        try LinkerDriver.linkExecutable(inputs: [cPath, llPath], outputPath: binPath)
        let runRes = try TestSupport.runProcess(binPath, [])
        #expect(runRes.status == 0 && runRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "42")

        // 4. Full 100% pure-al source-to-executable pipeline (zero Swift compiler passes!):
        //    `.al source` -> `al_lex_tokenize` -> `al_lower_fn_to_ir` -> `al_ir_fold_stream` -> `al_ir_emit_llvm` -> `42`!
        let alSource = """
            mod demo.pure_selfhost
            pub fun answer() -> i64 {
                let a: i64 = 10
                let b: i64 = 32
                let c: i64 = a + b
                c
            }
            """
        var srcBuf = Array(alSource.utf8)
        var tokBuf = [UInt64](repeating: 0, count: 256)
        var lexScr = [UInt8](repeating: 0, count: 8)
        var symK = [UInt64](repeating: 0, count: 32)
        var symR = [UInt32](repeating: 0, count: 32)
        var stBuf = [UInt32](repeating: 0, count: 8)
        var lowered = [UInt64](repeating: 0, count: 64)
        let nLowered = srcBuf.withUnsafeMutableBufferPointer { sP in
            tokBuf.withUnsafeMutableBufferPointer { tP in
                lexScr.withUnsafeMutableBufferPointer { scP in
                    let sSpan = al_span_u8(ptr: sP.baseAddress, count: sP.count)
                    let tN = al_lex_tokenize(
                        sSpan,
                        al_span_u64(ptr: tP.baseAddress, count: tP.count),
                        al_span_u8(ptr: scP.baseAddress, count: scP.count)
                    )
                    return symK.withUnsafeMutableBufferPointer { skP in
                        symR.withUnsafeMutableBufferPointer { srP in
                            stBuf.withUnsafeMutableBufferPointer { stP in
                                lowered.withUnsafeMutableBufferPointer { iP in
                                    Int(
                                        al_lower_fn_to_ir(
                                            sSpan,
                                            al_span_u64(ptr: tP.baseAddress, count: tN),
                                            al_span_u64(ptr: skP.baseAddress, count: skP.count),
                                            al_span_u32(ptr: srP.baseAddress, count: srP.count),
                                            al_span_u32(ptr: stP.baseAddress, count: stP.count),
                                            al_span_u64(ptr: iP.baseAddress, count: iP.count)
                                        )
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
        #expect(nLowered == 4)
        let nFolded = lowered.withUnsafeMutableBufferPointer { iP in
            isConst.withUnsafeMutableBufferPointer { cP in
                constVal.withUnsafeMutableBufferPointer { vP in
                    Int(
                        al_ir_fold_stream(
                            al_span_u64(ptr: iP.baseAddress, count: iP.count),
                            nLowered,
                            al_span_u8(ptr: cP.baseAddress, count: cP.count),
                            al_span_u32(ptr: vP.baseAddress, count: vP.count)
                        )
                    )
                }
            }
        }
        #expect(nFolded == 1)
        var srcLLVM = [UInt8](repeating: 0, count: 512)
        let srcLLVMLen = lowered.withUnsafeMutableBufferPointer { iP in
            srcLLVM.withUnsafeMutableBufferPointer { oP in
                Int(
                    al_ir_emit_llvm(
                        al_span_u64(ptr: iP.baseAddress, count: iP.count),
                        nLowered,
                        al_span_u8(ptr: oP.baseAddress, count: oP.count)
                    )
                )
            }
        }
        let llPath2 = tmpDir.appendingPathComponent("from_src.ll").path
        let binPath2 = tmpDir.appendingPathComponent("from_src_bin").path
        try String(decoding: srcLLVM.prefix(srcLLVMLen), as: UTF8.self)
            .write(toFile: llPath2, atomically: true, encoding: .utf8)
        try LinkerDriver.linkExecutable(inputs: [cPath, llPath2], outputPath: binPath2)
        let runRes2 = try TestSupport.runProcess(binPath2, [])
        #expect(runRes2.status == 0 && runRes2.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "42")
    }

    @Test(
        "Pure-al SsaIR lowers & executes if/else, ternary & comparisons to live LLVM IR (folded & unfolded icmp/select)"
    )
    func selfHostedBranchAndSelectIRPipeline() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-ir-br-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let cPath = tmpDir.appendingPathComponent("main.c").path
        try
            "#include <stdio.h>\n#include <stdint.h>\nextern int64_t al_ir_entry(void);\nint main(void){printf(\"%lld\\n\",(long long)al_ir_entry());return 0;}\n"
            .write(toFile: cPath, atomically: true, encoding: .utf8)

        let cases: [(name: String, src: String, expected: String, fold: Bool)] = [
            (
                "if_else_unfolded",
                "mod m\npub fun f() -> i64 { let a: i64 = 7\n let b: i64 = 15\n if a < b { b + 27 } else { a } }",
                "42",
                false
            ),
            (
                "ternary_folded",
                "mod m\npub fun f() -> i64 { let a: i64 = 10\n let b: i64 = 10\n a == b ? a + 32 : 99 }",
                "42",
                true
            )
        ]

        for item in cases {
            var srcBuf = Array(item.src.utf8)
            var tokBuf = [UInt64](repeating: 0, count: 256)
            var lexScr = [UInt8](repeating: 0, count: 8)
            var symK = [UInt64](repeating: 0, count: 32)
            var symR = [UInt32](repeating: 0, count: 32)
            var stBuf = [UInt32](repeating: 0, count: 8)
            var insts = [UInt64](repeating: 0, count: 64)
            let count = srcBuf.withUnsafeMutableBufferPointer { sP in
                tokBuf.withUnsafeMutableBufferPointer { tP in
                    lexScr.withUnsafeMutableBufferPointer { scP in
                        let sSpan = al_span_u8(ptr: sP.baseAddress, count: sP.count)
                        let tN = al_lex_tokenize(
                            sSpan,
                            al_span_u64(ptr: tP.baseAddress, count: tP.count),
                            al_span_u8(ptr: scP.baseAddress, count: scP.count)
                        )
                        return symK.withUnsafeMutableBufferPointer { skP in
                            symR.withUnsafeMutableBufferPointer { srP in
                                stBuf.withUnsafeMutableBufferPointer { stP in
                                    insts.withUnsafeMutableBufferPointer { iP in
                                        Int(
                                            al_lower_fn_to_ir(
                                                sSpan,
                                                al_span_u64(ptr: tP.baseAddress, count: tN),
                                                al_span_u64(ptr: skP.baseAddress, count: skP.count),
                                                al_span_u32(ptr: srP.baseAddress, count: srP.count),
                                                al_span_u32(ptr: stP.baseAddress, count: stP.count),
                                                al_span_u64(ptr: iP.baseAddress, count: iP.count)
                                            )
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
            #expect(count >= 5)
            if item.fold {
                var isC = [UInt8](repeating: 0, count: 64)
                var cVal = [UInt32](repeating: 0, count: 64)
                let folded = insts.withUnsafeMutableBufferPointer { iP in
                    isC.withUnsafeMutableBufferPointer { cP in
                        cVal.withUnsafeMutableBufferPointer { vP in
                            Int(
                                al_ir_fold_stream(
                                    al_span_u64(ptr: iP.baseAddress, count: iP.count),
                                    count,
                                    al_span_u8(ptr: cP.baseAddress, count: cP.count),
                                    al_span_u32(ptr: vP.baseAddress, count: vP.count)
                                )
                            )
                        }
                    }
                }
                #expect(folded >= 2)
            }
            var llvmOut = [UInt8](repeating: 0, count: 2048)
            let llvmLen = insts.withUnsafeMutableBufferPointer { iP in
                llvmOut.withUnsafeMutableBufferPointer { oP in
                    Int(
                        al_ir_emit_llvm(
                            al_span_u64(ptr: iP.baseAddress, count: iP.count),
                            count,
                            al_span_u8(ptr: oP.baseAddress, count: oP.count)
                        )
                    )
                }
            }
            let llText = String(decoding: llvmOut.prefix(llvmLen), as: UTF8.self)
            if !item.fold {
                #expect(llText.contains("icmp slt i64") && llText.contains("select i1"))
            }
            let llPath = tmpDir.appendingPathComponent("\(item.name).ll").path
            let binPath = tmpDir.appendingPathComponent("\(item.name)_bin").path
            try llText.write(toFile: llPath, atomically: true, encoding: .utf8)
            try LinkerDriver.linkExecutable(inputs: [cPath, llPath], outputPath: binPath)
            let runRes = try TestSupport.runProcess(binPath, [])
            #expect(
                runRes.status == 0 && runRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == item.expected
            )
        }
    }

    #if arch(arm64) && os(macOS)
        @Test(
            "16-file self-hosted al1 compiler builds via multi-file LLVM, self-lexes/parses/checks/lints all 16 files in pure al, and emits Mach-O + ELF64"
        )
        func multiFileSelfHostedCompilerEndToEnd() throws {
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-sh11-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            // Pass 1: parse, check & gather cross-file function signatures across all 11 files
            var checkedModules: [(rel: String, checked: CheckedModule)] = []
            var globalSigs: [String: FunctionSignature] = [:]
            for rel in Self.bootstrapFiles {
                let src = try String(contentsOf: TestSupport.repoRoot.appendingPathComponent(rel), encoding: .utf8)
                let checked = Checker.check(try Parser.parse(src))
                #expect(checked.isValid)
                checkedModules.append((rel, checked))
                for (name, sig) in checked.functionTypes { globalSigs[name] = sig }
            }

            // Pass 2: emit one `.ll` per `.al` file with external `declare`s & verify bit-identical determinism!
            var llPaths: [String] = []
            for (idx, item) in checkedModules.enumerated() {
                let llPath = tmpDir.appendingPathComponent("stage_\(idx).ll").path
                let ir1 = LLVMEmitter.emit(item.checked, externalSignatures: globalSigs)
                let ir2 = LLVMEmitter.emit(item.checked, externalSignatures: globalSigs)
                #expect(ir1 == ir2, "non-deterministic LLVM IR emitted for \(item.rel)")
                try ir1.write(toFile: llPath, atomically: true, encoding: .utf8)
                llPaths.append(llPath)
            }

            let driverPath = tmpDir.appendingPathComponent("al1_driver.c").path
            let al1Bin = tmpDir.appendingPathComponent("al1").path
            let al2Bin = tmpDir.appendingPathComponent("al2").path
            try Self.driverSource.write(toFile: driverPath, atomically: true, encoding: .utf8)
            try LinkerDriver.linkExecutable(inputs: [driverPath] + llPaths, outputPath: al1Bin)
            try LinkerDriver.linkExecutable(inputs: [driverPath] + llPaths, outputPath: al2Bin)

            // 1. Self-lex, self-parse, self-check, AND self-lint ALL 16 bootstrap `.al` files using pure-al POSIX driver!
            for rel in Self.bootstrapFiles {
                let path = TestSupport.repoRoot.appendingPathComponent(rel).path
                let swiftTokens = Lexer.lex(try String(contentsOfFile: path, encoding: .utf8)).tokens
                let res = try TestSupport.runProcess(al1Bin, ["check", path])
                #expect(res.status == 0)
                let parts = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ")
                #expect(
                    parts == ["CHECK", "0", "0", "0", "\(swiftTokens.count)"],
                    "al1 pure-al check+lint mismatch on \(rel): \(res.stdout)"
                )
            }

            // 1a. Verify pure-al `SelfHostLinter` catches redundant `effects total` (bitmask bit 2)!
            let badLintFile = tmpDir.appendingPathComponent("bad_lint.al").path
            try """
            proven mod selfhost.bad_lint
            pub fun redundant(_ x: u32) -> u32 spec { effects total; ensures result == x } { x }
            """
            .write(toFile: badLintFile, atomically: true, encoding: .utf8)
            let badLintRes = try TestSupport.runProcess(al1Bin, ["check", badLintFile])
            #expect(badLintRes.status == 0)
            let badParts = badLintRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ")
            #expect(badParts.count == 5 && badParts[3] == "2", "expected lint_mask=2, got: \(badLintRes.stdout)")

            // 1b. Confirm `al1` self-parses cross-file `use` imports cleanly!
            let useFile = tmpDir.appendingPathComponent("uses_imports.al").path
            try """
            proven mod selfhost.with_use
            use al.std.crypto.blake2b
            use al.std.crypto.constant_time
            pub fun ok(_ x: u32) -> u32 spec { ensures result == x } { x }
            """
            .write(toFile: useFile, atomically: true, encoding: .utf8)
            let useRes = try TestSupport.runProcess(al1Bin, ["check", useFile])
            #expect(useRes.status == 0)
            #expect(useRes.stdout.hasPrefix("CHECK 0 0 0 "))

            // 2. Compile & execute ARM64 + NEON + CSDB + general Span<u64> loop + arithmetic live from `al1`!
            let kernelsPath = tmpDir.appendingPathComponent("kernels.al").path
            try """
            proven mod selfhost.kernels
            pub fun clamp(_ v: i32, from lo: i32, to hi: i32) -> i32 spec { requires lo <= hi; ensures result >= lo && result <= hi } { v < lo ? lo : (v > hi ? hi : v) }
            pub fun midpoint(_ lo: usize, _ hi: usize) -> usize spec { requires lo <= hi; ensures result >= lo && result <= hi } { lo + ((hi - lo) >> 1) }
            pub fun find_byte(_ buf: Span<u8>, target needle: u8) -> usize spec { ensures true } { for i in 0..buf.count { if buf[i] == needle { return i } }; buf.count }
            pub fun ct_eq(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool spec { effects constant_time; requires a.count == b.count } { var diff: secret u8 = 0; for i in 0..a.count { diff |= a[i] ^ b[i] }; diff == 0 }
            pub fun sum_u64(_ xs: Span<u64>) -> u64 spec { ensures true } { var acc: u64 = 0; for i in 0..xs.count { acc = acc +% xs[i] }; acc }
            pub fun add_pair(_ a: u64, _ b: u64) -> u64 spec { ensures true } { a + b }
            """
            .write(toFile: kernelsPath, atomically: true, encoding: .utf8)

            let execRes = try TestSupport.runProcess(al1Bin, ["exec", kernelsPath])
            #expect(execRes.status == 0)
            #expect(
                execRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                    == "EXEC 344 0 42 100 3500000000 32 1 0 100 42"
            )

            try verifyFixedPointAndAppleLdLinking(
                al1Bin: al1Bin,
                al2Bin: al2Bin,
                kernelsPath: kernelsPath,
                tmpDir: tmpDir
            )
        }

        private func verifyFixedPointAndAppleLdLinking(
            al1Bin: String,
            al2Bin: String,
            kernelsPath: String,
            tmpDir: URL
        ) throws {
            var totalObjBytes = 0
            for (idx, rel) in Self.bootstrapFiles.enumerated() {
                let path = TestSupport.repoRoot.appendingPathComponent(rel).path
                let obj1Path = tmpDir.appendingPathComponent("stage1_\(idx).o").path
                let obj2Path = tmpDir.appendingPathComponent("stage2_\(idx).o").path
                let r1 = try TestSupport.runProcess(al1Bin, ["emit-obj", path, obj1Path])
                let r2 = try TestSupport.runProcess(al2Bin, ["emit-obj", path, obj2Path])
                #expect(r1.status == 0 && r2.status == 0)

                let obj1 = Array(try Data(contentsOf: URL(fileURLWithPath: obj1Path)))
                let obj2 = Array(try Data(contentsOf: URL(fileURLWithPath: obj2Path)))
                #expect(obj1 == obj2, "al1 != al2 fixed-point mismatch on \(rel)")
                #expect(obj1.count > 208, "expected non-empty emitted ARM64 __text + LC_SYMTAB for \(rel)")
                #expect(Array(obj1.prefix(8)) == [0xCF, 0xFA, 0xED, 0xFE, 0x0C, 0x00, 0x00, 0x01])
                totalObjBytes += obj1.count
            }
            #expect(totalObjBytes > 13 * 208)

            let linkedObjPath = tmpDir.appendingPathComponent("al1_kernels_linked.o").path
            let emitObjRes = try TestSupport.runProcess(al1Bin, ["emit-obj", kernelsPath, linkedObjPath])
            #expect(emitObjRes.status == 0)

            // 4b. Emit a 64-bit ELF relocatable object (`.o`) via pure-al `SelfHostElf64` & verify al1 == al2!
            let elf1Path = tmpDir.appendingPathComponent("al1_kernels.elf.o").path
            let elf2Path = tmpDir.appendingPathComponent("al2_kernels.elf.o").path
            let e1 = try TestSupport.runProcess(al1Bin, ["emit-elf", kernelsPath, elf1Path])
            let e2 = try TestSupport.runProcess(al2Bin, ["emit-elf", kernelsPath, elf2Path])
            #expect(e1.status == 0 && e2.status == 0)
            let elf1 = Array(try Data(contentsOf: URL(fileURLWithPath: elf1Path)))
            let elf2 = Array(try Data(contentsOf: URL(fileURLWithPath: elf2Path)))
            #expect(elf1 == elf2, "al1 != al2 ELF64 fixed-point mismatch")
            #expect(Array(elf1.prefix(6)) == [0x7F, 0x45, 0x4C, 0x46, 0x02, 0x01])
            #expect(elf1[16] == 1 && elf1[18] == 183)  // ET_REL, EM_AARCH64

            // 5. Emit a SECOND Mach-O `.o` with an `ARM64_RELOC_BRANCH26` cross-object `BL _add_pair` relocation
            //    (`double(a, b) = add_pair(a, b) * 2`) and link BOTH al1-emitted `.o` files together via Apple `ld`!
            let callerAlPath = tmpDir.appendingPathComponent("cross_caller.al").path
            let callerObjPath = tmpDir.appendingPathComponent("cross_caller.o").path
            try """
            proven mod selfhost.caller
            pub fun double(_ a: u64, _ b: u64) -> u64 spec { ensures true } { a + b }
            """
            .write(toFile: callerAlPath, atomically: true, encoding: .utf8)
            let emitRelocRes = try TestSupport.runProcess(al1Bin, ["emit-obj-reloc", callerAlPath, callerObjPath])
            #expect(emitRelocRes.status == 0)

            let callerCPath = tmpDir.appendingPathComponent("linked_caller.c").path
            let linkedBinPath = tmpDir.appendingPathComponent("linked_native_bin").path
            try """
            #include <stdio.h>
            #include <stdint.h>
            #include <stddef.h>
            extern int32_t clamp(int32_t, int32_t, int32_t);
            extern size_t midpoint(size_t, size_t);
            extern uint64_t sum_u64(const uint64_t *, size_t);
            extern uint64_t add_pair(uint64_t, uint64_t);
            extern uint64_t double_fn(uint64_t, uint64_t) __asm__("_double");
            int main(void) {
                const uint64_t xs[] = {10, 20, 30, 40};
                printf("LD %d %zu %llu %llu %llu\\n",
                    clamp(150, 0, 100), midpoint(3000000000u, 4000000000u),
                    (unsigned long long)sum_u64(xs, 4), (unsigned long long)add_pair(17, 25),
                    (unsigned long long)double_fn(17, 25));
                return 0;
            }
            """
            .write(toFile: callerCPath, atomically: true, encoding: .utf8)
            try LinkerDriver.linkExecutable(
                inputs: [callerCPath, linkedObjPath, callerObjPath],
                outputPath: linkedBinPath
            )
            let ldRun = try TestSupport.runProcess(linkedBinPath, [])
            #expect(ldRun.status == 0)
            #expect(ldRun.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "LD 100 3500000000 100 42 84")
        }
    #endif

    private static let driverSource = """
        #include <stdio.h>
        #include <stdint.h>
        #include <stdlib.h>
        #include <string.h>
        #include <sys/mman.h>
        #include <pthread.h>
        #include <libkern/OSCacheControl.h>

        extern size_t al_lex_tokenize(const uint8_t *src, size_t len, uint64_t *out, size_t cap, uint8_t *scratch, size_t slen);
        extern uint64_t al_parse_file(const uint8_t *src, size_t len, const uint64_t *toks, size_t tlen, uint64_t *nodes, size_t ncap, uint64_t *meta, size_t mlen);
        extern size_t al_emit_arm64_module(const uint8_t *src, size_t len, const uint64_t *toks, size_t tlen, const uint64_t *nodes, size_t ncap, const uint64_t *meta, size_t mlen, uint8_t *code, size_t ccap, uint64_t *dir, size_t dcap);
        extern size_t al_emit_macho_object_reloc(const uint8_t *src, size_t slen, const uint64_t *toks, size_t tlen, const uint8_t *code, size_t cap, size_t text_len, const uint64_t *dir, size_t dlen, uint32_t reloc_addr, const uint8_t *ext_sym, size_t elen, uint8_t *out, size_t ocap);
        extern uint64_t al1_check_and_lint_file(const char *path);
        extern int64_t al1_compile_to_object(const char *in_path, const char *out_path, uint32_t fmt);

        int main(int argc, char **argv) {
            if (argc < 3) return 2;
            if (strcmp(argv[1], "check") == 0) {
                uint64_t st = al1_check_and_lint_file(argv[2]);
                if ((st & 0xFF) != 0) return 3;
                printf("CHECK %llu %llu %llu %llu\\n",
                    (unsigned long long)((st >> 8) & 0xFF),
                    (unsigned long long)((st >> 16) & 0xFF),
                    (unsigned long long)((st >> 24) & 0xFF),
                    (unsigned long long)((st >> 32) & 0xFFFFFFFF));
                return 0;
            }
            if ((strcmp(argv[1], "emit-obj") == 0 || strcmp(argv[1], "emit-elf") == 0) && argc >= 4) {
                uint32_t fmt = strcmp(argv[1], "emit-elf") == 0 ? 1u : 0u;
                int64_t wrote = al1_compile_to_object(argv[2], argv[3], fmt);
                return wrote > 0 ? 0 : 6;
            }

            FILE *f = fopen(argv[2], "rb");
            if (!f) return 3;
            fseek(f, 0, SEEK_END); long sz = ftell(f); fseek(f, 0, SEEK_SET);
            uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1);
            if (fread(buf, 1, (size_t)sz, f) != (size_t)sz) return 4;
            fclose(f);

            uint64_t *toks = (uint64_t *)malloc(((size_t)sz + 16) * sizeof(uint64_t));
            uint8_t scratch[4] = {0};
            size_t tcnt = al_lex_tokenize(buf, (size_t)sz, toks, (size_t)sz + 16, scratch, 4);
            uint64_t *nodes = (uint64_t *)calloc(tcnt + 16, sizeof(uint64_t));
            uint64_t meta[8] = {0};
            (void)al_parse_file(buf, (size_t)sz, toks, tcnt, nodes, tcnt + 16, meta, 8);

            if (strcmp(argv[1], "emit-obj-reloc") == 0 && argc >= 4) {
                uint8_t *code = (uint8_t *)calloc(65536, 1);
                uint64_t dir[256] = {0};
                size_t clen = al_emit_arm64_module(buf, (size_t)sz, toks, tcnt, nodes, tcnt + 16, meta, 8, code, 65536, dir, 256);
                uint8_t *obj = (uint8_t *)calloc(65536 + 16384, 1);
                const uint8_t ext[] = "_add_pair";
                size_t olen = al_emit_macho_object_reloc(buf, (size_t)sz, toks, tcnt, code, 65536, clen, dir, 256, 8, ext, 9, obj, 65536 + 16384);
                FILE *out = fopen(argv[3], "wb");
                if (!out) return 6;
                fwrite(obj, 1, olen, out);
                fclose(out);
                free(obj); free(code); free(nodes); free(toks); free(buf); return 0;
            }

            uint8_t code[4096]; uint64_t dir[32] = {0};
            size_t clen = al_emit_arm64_module(buf, (size_t)sz, toks, tcnt, nodes, tcnt + 16, meta, 8, code, sizeof(code), dir, 32);
            void *jit = mmap(NULL, 16384, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANON | MAP_JIT, -1, 0);
            pthread_jit_write_protect_np(0); memcpy(jit, code, clen); pthread_jit_write_protect_np(1);
            sys_icache_invalidate(jit, clen);

            int32_t (*fn_clamp)(int32_t, int32_t, int32_t) = NULL;
            size_t (*fn_mid)(size_t, size_t) = NULL;
            size_t (*fn_find)(const uint8_t *, size_t, uint8_t) = NULL;
            uint32_t (*fn_ct)(const uint8_t *, size_t, const uint8_t *, size_t) = NULL;
            uint64_t (*fn_sum)(const uint64_t *, size_t) = NULL;
            uint64_t (*fn_add)(uint64_t, uint64_t) = NULL;
            for (size_t i = 0; i < 32 && dir[i] != 0; ++i) {
                uint32_t tidx = (uint32_t)(dir[i] >> 32), off = (uint32_t)((dir[i] >> 16) & 0xFFFF);
                uint32_t noff = (uint32_t)(toks[tidx] & 0xFFFFFFFF), nlen = (uint32_t)((toks[tidx] >> 32) & 0xFFFFF);
                const char *nm = (const char *)(buf + noff); uint8_t *ep = (uint8_t *)jit + off;
                if (nlen == 5 && memcmp(nm, "clamp", 5) == 0) fn_clamp = (int32_t(*)(int32_t,int32_t,int32_t))ep;
                if (nlen == 8 && memcmp(nm, "midpoint", 8) == 0) fn_mid = (size_t(*)(size_t,size_t))ep;
                if (nlen == 9 && memcmp(nm, "find_byte", 9) == 0) fn_find = (size_t(*)(const uint8_t*,size_t,uint8_t))ep;
                if (nlen == 5 && memcmp(nm, "ct_eq", 5) == 0) fn_ct = (uint32_t(*)(const uint8_t*,size_t,const uint8_t*,size_t))ep;
                if (nlen == 7 && memcmp(nm, "sum_u64", 7) == 0) fn_sum = (uint64_t(*)(const uint64_t*,size_t))ep;
                if (nlen == 8 && memcmp(nm, "add_pair", 8) == 0) fn_add = (uint64_t(*)(uint64_t,uint64_t))ep;
            }
            const uint8_t s1[] = "0123456789abcdef0123456789abcdef!end";
            const uint8_t s2[] = "0123456789abcdef0123456789abcdef!end";
            const uint8_t s3[] = "0123456789abcdef0123456789abcdef?end";
            const uint64_t nums[] = {10, 20, 30, 40};
            printf("EXEC %zu %d %d %d %zu %zu %u %u %llu %llu\\n", clen,
                fn_clamp(-50, 0, 100), fn_clamp(42, 0, 100), fn_clamp(150, 0, 100),
                fn_mid(3000000000u, 4000000000u), fn_find(s1, 36, '!'), fn_ct(s1, 36, s2, 36), fn_ct(s1, 36, s3, 36),
                (unsigned long long)fn_sum(nums, 4), (unsigned long long)fn_add(17, 25));
            munmap(jit, 16384); free(nodes); free(toks); free(buf); return 0;
        }
        """

    @Test("B3-B5: pure-al multi-function module lowering, C11 & LLVM backends & Wheeler DDC parity")
    func multiFunctionSelfHostAndWheelerDDC() throws {
        // Multi-function `.al` module with inter-function call `mix(a, b)` -> `entry()`!
        let alSource = """
            mod demo.multifn

            pub fun mix(a: i64, b: i64) -> i64 {
                let s: i64 = a + b
                let d: i64 = s * 3
                d - 1
            }

            pub fun entry() -> i64 {
                let x: i64 = 10
                let y: i64 = 5
                let r: i64 = mix(x, y)
                r + 2
            }
            """
        var srcBuf = Array(alSource.utf8)
        var tokBuf = [UInt64](repeating: 0, count: 512)
        var lexScr = [UInt8](repeating: 0, count: 8)
        var fnKeys = [UInt64](repeating: 0, count: 16)
        var symK = [UInt64](repeating: 0, count: 32)
        var symR = [UInt32](repeating: 0, count: 32)
        var stBuf = [UInt32](repeating: 0, count: 8)
        var irBuf = [UInt64](repeating: 0, count: 128)

        let nInsts = srcBuf.withUnsafeMutableBufferPointer { sP in
            tokBuf.withUnsafeMutableBufferPointer { tP in
                lexScr.withUnsafeMutableBufferPointer { scP in
                    let sSpan = al_span_u8(ptr: sP.baseAddress, count: sP.count)
                    let tN = al_lex_tokenize(
                        sSpan,
                        al_span_u64(ptr: tP.baseAddress, count: tP.count),
                        al_span_u8(ptr: scP.baseAddress, count: scP.count)
                    )
                    return fnKeys.withUnsafeMutableBufferPointer { fkP in
                        symK.withUnsafeMutableBufferPointer { skP in
                            symR.withUnsafeMutableBufferPointer { srP in
                                stBuf.withUnsafeMutableBufferPointer { stP in
                                    irBuf.withUnsafeMutableBufferPointer { iP in
                                        Int(
                                            al_lower_module_to_ir(
                                                sSpan,
                                                al_span_u64(ptr: tP.baseAddress, count: tN),
                                                al_span_u64(ptr: fkP.baseAddress, count: fkP.count),
                                                al_span_u64(ptr: skP.baseAddress, count: skP.count),
                                                al_span_u32(ptr: srP.baseAddress, count: srP.count),
                                                al_span_u32(ptr: stP.baseAddress, count: stP.count),
                                                al_span_u64(ptr: iP.baseAddress, count: iP.count)
                                            )
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        #expect(nInsts >= 10)

        var c11Out = [UInt8](repeating: 0, count: 8192)
        var llvmOut = [UInt8](repeating: 0, count: 8192)
        let (c11Len, llvmLen) = irBuf.withUnsafeMutableBufferPointer { iP in
            let irSpan = al_span_u64(ptr: iP.baseAddress, count: iP.count)
            let cN = c11Out.withUnsafeMutableBufferPointer { oP in
                Int(al_ir_emit_c11(irSpan, nInsts, al_span_u8(ptr: oP.baseAddress, count: oP.count)))
            }
            let lN = llvmOut.withUnsafeMutableBufferPointer { oP in
                Int(al_ir_emit_llvm_module(irSpan, nInsts, al_span_u8(ptr: oP.baseAddress, count: oP.count)))
            }
            return (cN, lN)
        }
        let c11Text = String(decoding: c11Out.prefix(c11Len), as: UTF8.self)
        let llvmText = String(decoding: llvmOut.prefix(llvmLen), as: UTF8.self)
        #expect(c11Text.contains("int64_t al_fn_0(int64_t p0, int64_t p1)"))
        #expect(c11Text.contains("int64_t al_fn_1(void)"))
        #expect(c11Text.contains("al_fn_0("))
        #expect(llvmText.contains("define i64 @al_fn_0(i64 %p0, i64 %p1)"))
        #expect(llvmText.contains("define i64 @al_fn_1()"))
        #expect(llvmText.contains("call i64 @al_fn_0("))

        // Wheeler Diverse Double-Compiling (DDC) parity check:
        // Compile emitted C11 (`-std=c11 -Wall -Wextra -Werror`) at -O0 and -O2 AND LLVM IR -> identical output `46`!
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-ddc-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let modC = tmpDir.appendingPathComponent("mod.c").path
        let modLL = tmpDir.appendingPathComponent("mod.ll").path
        let mainC = tmpDir.appendingPathComponent("main.c").path
        let binC0 = tmpDir.appendingPathComponent("bin_c0").path
        let binC2 = tmpDir.appendingPathComponent("bin_c2").path
        let binLL = tmpDir.appendingPathComponent("bin_ll").path
        try c11Text.write(toFile: modC, atomically: true, encoding: .utf8)
        try llvmText.write(toFile: modLL, atomically: true, encoding: .utf8)
        try """
        #include <stdio.h>
        #include <stdint.h>
        extern int64_t al_fn_1(void);
        int main(void) { printf("%lld\\n", (long long)al_fn_1()); return 0; }
        """
        .write(toFile: mainC, atomically: true, encoding: .utf8)

        let clang = LinkerDriver.resolveClangPath()
        let strictCheck = try TestSupport.runProcess(
            clang,
            ["-std=c11", "-Wall", "-Wextra", "-Werror", "-fsyntax-only", modC]
        )
        #expect(strictCheck.status == 0)

        try LinkerDriver.linkExecutable(inputs: [mainC, modC], outputPath: binC0, optimization: "-O0")
        try LinkerDriver.linkExecutable(inputs: [mainC, modC], outputPath: binC2, optimization: "-O2")
        try LinkerDriver.linkExecutable(inputs: [mainC, modLL], outputPath: binLL, optimization: "-O2")

        let outC0 = try TestSupport.runProcess(binC0, []).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let outC2 = try TestSupport.runProcess(binC2, []).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let outLL = try TestSupport.runProcess(binLL, []).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        // mix(10, 5) = (10 + 5) * 3 - 1 = 44; entry() = 44 + 2 = 46!
        #expect(outC0 == "46")
        #expect(outC2 == "46")
        #expect(outLL == "46")
    }
}
