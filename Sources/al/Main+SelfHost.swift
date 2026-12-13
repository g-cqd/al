internal import AlCheck
internal import AlEmitC
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import AlProcess
internal import CAlBootstrap
internal import Foundation

extension AlCLI {
    static let selfHostBootstrapFiles = [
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
        "bootstrap/emit/arm64_ops.al",
        "bootstrap/emit/arm64_general.al",
        "bootstrap/emit/arm64_neon.al",
        "bootstrap/emit/macho_obj.al",
        "bootstrap/emit/elf64_obj.al",
        "bootstrap/driver/pipeline.al"
    ]

    static func runSelfHostCommand(_ args: [String]) {
        guard let sub = args.first else {
            writeStderr(
                "usage: al selfhost <build|check|lint|emit-obj|compile-ir|regen-seed> [file.al] [--target llvm|wasm|arm64] [-o out]\n"
            )
            exit(1)
        }
        let rest = Array(args.dropFirst())
        switch sub {
            case "build":
                let binPath = ensureSelfHostedBinary(forceRebuild: true)
                print("ok: built \(selfHostBootstrapFiles.count)-file pure-al self-hosted compiler at \(binPath)")
            case "regen-seed":
                regenerateBootstrapSeed()
                print("ok: regenerated Sources/CAlBootstrap/ from \(selfHostSeedFiles.count) pure-al bootstrap files")
            case "compile-ir":
                runSelfHostCompileIR(rest)
            case "check", "lint":
                guard let file = rest.first else {
                    writeStderr("usage: al selfhost \(sub) <file.al>\n")
                    exit(1)
                }
                let binPath = ensureSelfHostedBinary(forceRebuild: false)
                let code = runSelfHostProcess(binPath, args: [sub, file])
                exit(code)
            case "emit-obj":
                guard let file = rest.first else {
                    writeStderr("usage: al selfhost emit-obj <file.al> -o <out.o> [--elf64]\n")
                    exit(1)
                }
                let isElf = rest.contains("--elf64")
                let outPath = selfHostFlagValue("-o", in: rest) ?? "\(file).o"
                let binPath = ensureSelfHostedBinary(forceRebuild: false)
                let code = runSelfHostProcess(binPath, args: [isElf ? "emit-elf" : "emit-obj", file, outPath])
                exit(code)
            default:
                writeStderr("unknown selfhost subcommand '\(sub)'\n")
                exit(1)
        }
    }

    static let selfHostSeedFiles = [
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

    private static func regenerateBootstrapSeed() {
        let root = locateBootstrapRoot()
        do {
            let modules = try selfHostSeedFiles.map { rel -> CheckedModule in
                let src = try String(contentsOfFile: "\(root)/\(rel)", encoding: .utf8)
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
            let baseDir = "\(root)/Sources/CAlBootstrap"
            let incDir = "\(baseDir)/include"
            try FileManager.default.createDirectory(atPath: incDir, withIntermediateDirectories: true)
            try bundle.header.write(toFile: "\(incDir)/al_bootstrap_lexer.h", atomically: true, encoding: .utf8)
            try bundle.source.write(toFile: "\(baseDir)/al_bootstrap_lexer.c", atomically: true, encoding: .utf8)
        } catch {
            writeStderr("al selfhost regen-seed error: \(error)\n")
            exit(1)
        }
    }

    private struct LoweredIRResult {
        var insts: [UInt64]
        let count: Int
        let folded: Int
        var regMap: [UInt32]
    }

    private static func lowerAndOptimizeIR(src: String) -> LoweredIRResult {
        var srcBytes = Array(src.utf8)
        var toks = [UInt64](repeating: 0, count: max(32, srcBytes.count + 16))
        var lexScratch = [UInt8](repeating: 0, count: 8)
        var symKeys = [UInt64](repeating: 0, count: 64)
        var symRegs = [UInt32](repeating: 0, count: 64)
        var lowerState = [UInt32](repeating: 0, count: 8)
        var insts = [UInt64](repeating: 0, count: 256)

        let instCount: Int = srcBytes.withUnsafeMutableBufferPointer { sBuf in
            toks.withUnsafeMutableBufferPointer { tBuf in
                lexScratch.withUnsafeMutableBufferPointer { scBuf in
                    let srcSpan = al_span_u8(ptr: sBuf.baseAddress, count: sBuf.count)
                    let tCount = al_lex_tokenize(
                        srcSpan,
                        al_span_u64(ptr: tBuf.baseAddress, count: tBuf.count),
                        al_span_u8(ptr: scBuf.baseAddress, count: scBuf.count)
                    )
                    let exactToks = al_span_u64(ptr: tBuf.baseAddress, count: tCount)
                    return symKeys.withUnsafeMutableBufferPointer { skBuf in
                        symRegs.withUnsafeMutableBufferPointer { srBuf in
                            lowerState.withUnsafeMutableBufferPointer { stBuf in
                                insts.withUnsafeMutableBufferPointer { iBuf in
                                    Int(
                                        al_lower_fn_to_ir(
                                            srcSpan,
                                            exactToks,
                                            al_span_u64(ptr: skBuf.baseAddress, count: skBuf.count),
                                            al_span_u32(ptr: srBuf.baseAddress, count: srBuf.count),
                                            al_span_u32(ptr: stBuf.baseAddress, count: stBuf.count),
                                            al_span_u64(ptr: iBuf.baseAddress, count: iBuf.count)
                                        )
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
        var isConst = [UInt8](repeating: 0, count: 256)
        var constVal = [UInt32](repeating: 0, count: 256)
        var regMap = [UInt32](repeating: 0xFFFF, count: 256)
        let folded = insts.withUnsafeMutableBufferPointer { iBuf in
            isConst.withUnsafeMutableBufferPointer { cBuf in
                constVal.withUnsafeMutableBufferPointer { vBuf in
                    Int(
                        al_ir_fold_stream(
                            al_span_u64(ptr: iBuf.baseAddress, count: iBuf.count),
                            instCount,
                            al_span_u8(ptr: cBuf.baseAddress, count: cBuf.count),
                            al_span_u32(ptr: vBuf.baseAddress, count: vBuf.count)
                        )
                    )
                }
            }
        }
        _ = insts.withUnsafeMutableBufferPointer { iBuf in
            regMap.withUnsafeMutableBufferPointer { rBuf in
                al_ir_alloc_regs(
                    al_span_u64(ptr: iBuf.baseAddress, count: iBuf.count),
                    instCount,
                    8,
                    al_span_u32(ptr: rBuf.baseAddress, count: rBuf.count)
                )
            }
        }
        return LoweredIRResult(insts: insts, count: instCount, folded: folded, regMap: regMap)
    }

    private static func runSelfHostCompileIR(_ args: [String]) {
        guard let file = args.first, let src = try? String(contentsOfFile: file, encoding: .utf8) else {
            writeStderr("usage: al selfhost compile-ir <file.al> [--target llvm|wasm|arm64] [-o out]\n")
            exit(1)
        }
        let target = selfHostFlagValue("--target", in: args) ?? "llvm"
        let outPath = selfHostFlagValue("-o", in: args)
        var lowered = lowerAndOptimizeIR(src: src)
        let instCount = lowered.count
        let folded = lowered.folded
        guard instCount > 0 else {
            writeStderr("al selfhost compile-ir: no lowerable function found in \(file)\n")
            exit(1)
        }

        var output = [UInt8](repeating: 0, count: 4096)
        var scratch = [UInt8](repeating: 0, count: 2048)
        let outLen: Int = lowered.insts.withUnsafeMutableBufferPointer { iBuf in
            let iSpan = al_span_u64(ptr: iBuf.baseAddress, count: iBuf.count)
            return output.withUnsafeMutableBufferPointer { oBuf in
                let oSpan = al_span_u8(ptr: oBuf.baseAddress, count: oBuf.count)
                switch target {
                    case "wasm":
                        return scratch.withUnsafeMutableBufferPointer { scBuf in
                            Int(
                                al_ir_emit_wasm(
                                    iSpan,
                                    instCount,
                                    al_span_u8(ptr: scBuf.baseAddress, count: scBuf.count),
                                    oSpan
                                )
                            )
                        }
                    case "arm64":
                        return lowered.regMap.withUnsafeMutableBufferPointer { rBuf in
                            Int(
                                al_ir_emit_arm64(
                                    iSpan,
                                    instCount,
                                    al_span_u32(ptr: rBuf.baseAddress, count: rBuf.count),
                                    oSpan
                                )
                            )
                        }
                    default:
                        return Int(al_ir_emit_llvm(iSpan, instCount, oSpan))
                }
            }
        }
        let bytes = Array(output.prefix(outLen))
        if let outPath {
            do {
                try Data(bytes).write(to: URL(fileURLWithPath: outPath))
                print(
                    "ok: pure-al SsaIR (\(instCount) insts, \(folded) folded) -> \(target) (\(outLen) bytes) at \(outPath)"
                )
            } catch {
                writeStderr("al selfhost compile-ir write error: \(error)\n")
                exit(1)
            }
        } else if target == "llvm" {
            print(String(decoding: bytes, as: UTF8.self), terminator: "")
        } else {
            print("ok: pure-al SsaIR (\(instCount) insts, \(folded) folded) -> \(target) (\(outLen) bytes)")
        }
    }

    private static func selfHostFlagValue(_ flag: String, in args: [String]) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }

    private static func locateBootstrapRoot() -> String {
        let cwd = FileManager.default.currentDirectoryPath
        if FileManager.default.fileExists(atPath: "\(cwd)/bootstrap/driver/pipeline.al") {
            return cwd
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let devRoot = "\(home)/Developer/al"
        if FileManager.default.fileExists(atPath: "\(devRoot)/bootstrap/driver/pipeline.al") {
            return devRoot
        }
        writeStderr("al selfhost: cannot locate bootstrap/ directory\n")
        exit(1)
    }

    private static func ensureSelfHostedBinary(forceRebuild: Bool) -> String {
        let cacheDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cache/al/selfhost")
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let binPath = cacheDir.appendingPathComponent("al1").path
        if !forceRebuild, FileManager.default.isExecutableFile(atPath: binPath) {
            return binPath
        }
        let root = locateBootstrapRoot()
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-selfhost-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }
            var checkedModules: [(rel: String, checked: CheckedModule)] = []
            var globalSigs: [String: FunctionSignature] = [:]
            for rel in selfHostBootstrapFiles {
                let src = try String(contentsOfFile: "\(root)/\(rel)", encoding: .utf8)
                let checked = Checker.check(try Parser.parse(src))
                guard checked.isValid else {
                    writeStderr("al selfhost: check failed for \(rel): \(checked.diagnostics)\n")
                    exit(1)
                }
                checkedModules.append((rel, checked))
                for (name, sig) in checked.functionTypes { globalSigs[name] = sig }
            }
            var llPaths: [String] = []
            for (idx, item) in checkedModules.enumerated() {
                let llPath = tmpDir.appendingPathComponent("stage_\(idx).ll").path
                let ir = LLVMEmitter.emit(item.checked, externalSignatures: globalSigs)
                try ir.write(toFile: llPath, atomically: true, encoding: .utf8)
                llPaths.append(llPath)
            }
            let shimPath = tmpDir.appendingPathComponent("al1_shim.c").path
            try selfHostEntryShim.write(toFile: shimPath, atomically: true, encoding: .utf8)
            try LinkerDriver.linkExecutable(inputs: [shimPath] + llPaths, outputPath: binPath)
            return binPath
        } catch {
            writeStderr("al selfhost build error: \(error)\n")
            exit(1)
        }
    }

    private static func runSelfHostProcess(_ exe: String, args: [String]) -> Int32 {
        let out = AlProcess.run(exe, args: args, captureStdout: true, captureStderr: true)
        if !out.stdout.isEmpty { print(out.stdout, terminator: "") }
        if !out.stderr.isEmpty { writeStderr(out.stderr) }
        return out.status
    }

    /// Minimal 24-line C `main(argc, argv)` argv-forwarding shim — ALL file I/O, lexing,
    /// parsing, checking, linting, ARM64 emission & Mach-O/ELF64 writing execute in pure `al`!
    private static let selfHostEntryShim = """
        #include <stdio.h>
        #include <stdint.h>
        #include <string.h>

        extern uint64_t al1_check_and_lint_file(const char *path);
        extern int64_t al1_compile_to_object(const char *in_path, const char *out_path, uint32_t fmt);

        int main(int argc, char **argv) {
            if (argc < 3) return 2;
            if (strcmp(argv[1], "check") == 0 || strcmp(argv[1], "lint") == 0) {
                uint64_t st = al1_check_and_lint_file(argv[2]);
                uint64_t io = st & 0xFF, pe = (st >> 8) & 0xFF, ce = (st >> 16) & 0xFF, lm = (st >> 24) & 0xFF;
                uint64_t tc = (st >> 32) & 0xFFFFFFFF;
                if (io != 0) { fprintf(stderr, "al1: cannot read '%s' (io=%llu)\\n", argv[2], io); return 3; }
                printf("SELFHOST %s parse=%llu check=%llu lint=%llu tokens=%llu\\n", argv[1], pe, ce, lm, tc);
                return (strcmp(argv[1], "lint") == 0) ? (lm == 0 ? 0 : 1) : ((pe == 0 && ce == 0) ? 0 : 1);
            }
            if ((strcmp(argv[1], "emit-obj") == 0 || strcmp(argv[1], "emit-elf") == 0) && argc >= 4) {
                uint32_t fmt = strcmp(argv[1], "emit-elf") == 0 ? 1u : 0u;
                int64_t n = al1_compile_to_object(argv[2], argv[3], fmt);
                if (n <= 0) { fprintf(stderr, "al1: emit failed (%lld)\\n", (long long)n); return 4; }
                printf("SELFHOST %s %lld bytes -> %s\\n", argv[1], (long long)n, argv[3]);
                return 0;
            }
            return 2;
        }
        """
}
