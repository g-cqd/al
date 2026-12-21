internal import AlCheck
internal import AlEmitC
internal import AlEmitLLVM
internal import AlEmitMetal
internal import AlIR
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Foundation

extension AlCLI {
    static func parseSanitizeThread(_ args: [String]) -> Bool {
        var enabled = false
        var i = 0
        while i < args.count {
            let arg = args[i]
            if arg.hasPrefix("--sanitize=") {
                let value = String(arg.dropFirst("--sanitize=".count))
                guard value == "thread" else {
                    writeStderr("al: unknown sanitizer '\(value)' (supported: thread)\n")
                    exit(1)
                }
                enabled = true
                i += 1
            } else if arg == "--sanitize" {
                guard i + 1 < args.count else {
                    writeStderr("al: missing value for --sanitize (supported: thread)\n")
                    exit(1)
                }
                let value = args[i + 1]
                guard value == "thread" else {
                    writeStderr("al: unknown sanitizer '\(value)' (supported: thread)\n")
                    exit(1)
                }
                enabled = true
                i += 2
            } else {
                i += 1
            }
        }
        return enabled
    }

    static func runViaOrcJIT(checked: CheckedModule) throws {
        let code = try LLVMOrcSession.runMain(checked: checked)
        if code != 0 { exit(code) }
    }

    static func runWithThreadSanitizer(checked: CheckedModule, filePath: String, args: [String]) throws {
        let debugPath: String? = args.contains("--debug") ? filePath : nil
        let ir = emitLLVMTarget(checked, target: "llvm", args: args, debugPath: debugPath, sanitizeThread: true)
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-tsan-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: tmpDir.path) }
        let llPath = tmpDir.appendingPathComponent("main.ll").path
        let binPath = tmpDir.appendingPathComponent("main_tsan").path
        try ir.write(toFile: llPath, atomically: true, encoding: .utf8)
        let minOS = parseMinOSOverrides(args)[TargetFacts.host.os]
        try LinkerDriver.linkExecutable(
            inputs: [llPath],
            outputPath: binPath,
            optimization: "-O0",
            minimumOS: minOS,
            sanitizeThread: true
        )
        let (status, output) = LinkerDriver.runTool(binPath, [])
        if !output.isEmpty {
            if status == 0 {
                print(output, terminator: "")
            } else {
                writeStderr(output)
            }
        }
        if status != 0 { exit(status) }
    }

    static func emitTarget(
        _ checked: CheckedModule,
        filePath: String,
        args: [String],
        sanitizeThread: Bool = false,
        report: ModuleVerificationReport? = nil
    ) throws {
        let target = optionValue(args, flag: "--target") ?? "llvm"
        let outPath = optionValue(args, flag: "-o")
        let debugPath: String? = args.contains("--debug") ? filePath : nil

        switch target {
            case "llvm", "llvm-ios", "llvm-ios-sim", "llvm-linux", "llvm-wasm32", "wasm32":
                let ir = emitLLVMTarget(
                    checked,
                    target: target,
                    args: args,
                    debugPath: debugPath,
                    sanitizeThread: sanitizeThread,
                    report: report
                )
                try writeOrPrint(bytes: Array(ir.utf8), text: ir, label: "LLVM IR (\(target))", outPath: outPath)
            case "c":
                if sanitizeThread {
                    writeStderr("al: --sanitize=thread is only supported for LLVM targets, not '--target c'\n")
                    exit(1)
                }
                if checked.readsTarget {
                    writeStderr(
                        "al: cannot emit portable C11 ('--target c'): the module reads 'Target' facts and would bake \(checked.target.displayLabel) branches into portable C\n"
                    )
                    exit(1)
                }
                let cSource = CEmitter.emit(checked)
                try writeOrPrint(bytes: Array(cSource.utf8), text: cSource, label: "C11", outPath: outPath)
            case "metal-air", "metal-air-ios", "metallib", "metallib-ios",
                "agx2", "agx2-ios", "agx3", "agx3-ios", "ane-mil", "ane-hwx":
                if sanitizeThread {
                    writeStderr("al: --sanitize=thread is only supported for LLVM targets, not '--target \(target)'\n")
                    exit(1)
                }
                let accelTarget = resolveTarget(forCommand: "build", args: args)
                if let mismatch = checked.targetMismatch(with: accelTarget) {
                    writeStderr("al: cannot emit '\(target)': \(mismatch)\n")
                    exit(1)
                }
                try emitAcceleratorTarget(checked, target: target, args: args, outPath: outPath)
            default:
                writeStderr(
                    "al: unknown target '\(target)' (expected llvm|llvm-ios|llvm-ios-sim|llvm-linux|llvm-wasm32|wasm32|c|metal-air|metal-air-ios|metallib|metallib-ios|agx2|agx2-ios|agx3|agx3-ios|ane-mil|ane-hwx)\n"
                )
                exit(1)
        }
    }

    private static func emitAcceleratorTarget(
        _ checked: CheckedModule,
        target: String,
        args: [String],
        outPath: String?
    ) throws {
        let explicitArch = optionValue(args, flag: "--arch")
        let cacheDir = optionValue(args, flag: "--cache-dir")
        let useOpt = args.contains("--opt")
        let irMod: AlIRModule? = useOpt ? buildOptimizedIR(checked, arch: explicitArch) : nil
        switch target {
            case "metal-air", "metal-air-ios":
                let plat: MetalPlatform = target == "metal-air-ios" ? .iOS : .macOS
                let emitted = try MetalAIREmitter.emit(checked, irModule: irMod, platform: plat)
                try writeOrPrint(
                    bytes: Array(emitted.airIR.utf8),
                    text: emitted.airIR,
                    label: plat == .iOS ? "Metal AIR (iOS)" : "Metal AIR",
                    outPath: outPath
                )
            case "metallib", "metallib-ios":
                let plat: MetalPlatform = target == "metallib-ios" ? .iOS : .macOS
                let (libData, _) = try MetalAIRToolchain.compileMetallib(checked, platform: plat)
                try writeBinary(
                    Array(libData),
                    defaultPath: plat == .iOS ? "out.ios.metallib" : "out.metallib",
                    label: plat == .iOS ? "Metal metallib (iOS)" : "Metal metallib",
                    outPath: outPath
                )
            case "agx2", "agx2-ios", "agx3", "agx3-ios":
                let isIOS = target.hasSuffix("-ios")
                let isAGX2 = target.hasPrefix("agx2")
                let plat: MetalPlatform = isIOS ? .iOS : .macOS
                let arch = explicitArch ?? (isAGX2 ? plat.defaultAGX2Arch : plat.defaultAGX3Arch)
                let bin = try compileCachedAGX(checked, arch: arch, platform: plat, cacheDir: cacheDir)
                let defName = "out.\(isAGX2 ? "agx2" : "agx3")\(isIOS ? ".ios" : "").bin"
                try writeBinary(
                    Array(bin),
                    defaultPath: defName,
                    label: "\(isAGX2 ? "AGX2" : "AGX3") (\(arch))",
                    outPath: outPath
                )
            case "ane-mil":
                let aneTarget = explicitArch.flatMap(ANEArchitecture.named) ?? .defaultMac
                let mil = try ANEMILEmitter.emit(checked, target: aneTarget)
                try writeOrPrint(
                    bytes: Array(mil.text.utf8),
                    text: mil.text,
                    label: "ANE MIL 1.3 (\(aneTarget.name) \(mil.opset.rawValue))",
                    outPath: outPath
                )
            case "ane-hwx":
                let arch = explicitArch ?? "h15g"
                let hwx = try compileCachedANEHWX(checked, arch: arch, cacheDir: cacheDir)
                let resolved = ANEArchitecture.named(arch)?.name ?? arch
                try writeBinary(
                    Array(hwx),
                    defaultPath: "out.\(resolved).hwx",
                    label: "ANE HWX (\(resolved))",
                    outPath: outPath
                )
            default:
                break
        }
    }

    public static func resolveTarget(
        forCommand cmd: String,
        args: [String]
    ) -> TargetFacts {
        let targetName = optionValue(args, flag: "--target") ?? "llvm"
        let isDebug = args.contains("--debug") || cmd == "test"
        let baseFacts: TargetFacts =
            switch targetName {
                case "llvm-ios", "metal-air-ios", "metallib-ios", "agx2-ios", "agx3-ios":
                    TargetFacts(os: .iOS, arch: .arm64, environment: .device, isDebug: isDebug)
                case "llvm-ios-sim":
                    TargetFacts(os: .iOS, arch: .arm64, environment: .simulator, isDebug: isDebug)
                case "llvm-linux":
                    TargetFacts(os: .linux, arch: .x86_64, environment: .device, isDebug: isDebug)
                case "llvm-wasm32", "wasm32":
                    TargetFacts(os: .wasm, arch: .wasm32, environment: .device, isDebug: isDebug)
                case "llvm", "metal-air", "metallib", "agx2", "agx3", "ane-mil", "ane-hwx":
                    TargetFacts(
                        os: TargetFacts.host.os,
                        arch: TargetFacts.host.arch,
                        environment: TargetFacts.host.environment,
                        isDebug: isDebug
                    )
                case "c":
                    TargetFacts(
                        os: TargetFacts.host.os,
                        arch: TargetFacts.host.arch,
                        environment: TargetFacts.host.environment,
                        isDebug: isDebug
                    )
                default:
                    TargetFacts(
                        os: TargetFacts.host.os,
                        arch: TargetFacts.host.arch,
                        environment: TargetFacts.host.environment,
                        isDebug: isDebug
                    )
            }
        let minOSMap = parseMinOSOverrides(args)
        for os in minOSMap.keys.sorted(by: { $0.rawValue < $1.rawValue }) where os != baseFacts.os {
            writeStderr(
                "al: --min-os \(os.rawValue)=\(minOSMap[os]!.description) does not match target '\(targetName)' (OS '\(baseFacts.os.rawValue)')\n"
            )
            exit(1)
        }
        if let minOS = minOSMap[baseFacts.os] {
            return baseFacts.withMinimumOS(minOS, for: baseFacts.os)
        }
        return baseFacts
    }

    static func parseMinOSOverrides(_ args: [String]) -> [TargetFacts.OperatingSystem: TargetFacts.OSVersion] {
        var out: [TargetFacts.OperatingSystem: TargetFacts.OSVersion] = [:]
        var i = 0
        while i < args.count {
            if args[i] == "--min-os", i + 1 < args.count {
                let raw = args[i + 1]
                guard let parsed = TargetFacts.parseMinOSFlag(raw) else {
                    writeStderr(
                        "al: invalid --min-os '\(raw)' (expected <macos|ios|linux>=<major>[.<minor>[.<patch>]])\n"
                    )
                    exit(1)
                }
                out[parsed.os] = parsed.version
                i += 2
            } else {
                i += 1
            }
        }
        return out
    }

    private static func emitLLVMTarget(
        _ checked: CheckedModule,
        target: String,
        args: [String],
        debugPath: String?,
        sanitizeThread: Bool = false,
        report knownReport: ModuleVerificationReport? = nil
    ) -> String {
        let llvmPlatform: LLVMEmitter.TargetPlatform =
            switch target {
                case "llvm-ios": .iosArm64
                case "llvm-ios-sim": .iosArm64Simulator
                case "llvm-linux": .linuxX86_64
                case "llvm-wasm32", "wasm32": .wasm32
                default: .host
            }
        let minOSMap = parseMinOSOverrides(args)
        let targetOS = llvmPlatform.toTargetFacts().os
        for os in minOSMap.keys.sorted(by: { $0.rawValue < $1.rawValue }) where os != targetOS {
            writeStderr(
                "al: --min-os \(os.rawValue)=\(minOSMap[os]!.description) does not match target '\(target)' (OS '\(targetOS.rawValue)')\n"
            )
            exit(1)
        }
        let minOS = minOSMap[targetOS]
        if let mismatch = checked.targetMismatch(
            with: llvmPlatform.toTargetFacts(minimumOS: minOS, isDebug: args.contains("--debug"))
        ) {
            writeStderr("al: cannot emit '\(target)': \(mismatch)\n")
            exit(1)
        }
        let wholeProgram = args.contains("--whole-program")
        let splitSecretsDMP = args.contains("--split-secrets-dmp")
        if args.contains("--opt-notes") {
            let notes = LLVMEmitter.collectOptimizationDeclineNotes(
                checked,
                platform: llvmPlatform,
                wholeProgram: wholeProgram,
                splitSecretsForDMP: splitSecretsDMP
            )
            if let notesPath = optionValue(args, flag: "--opt-notes-json") {
                let json = LLVMEmitter.formatOptimizationNotesJSON(notes)
                try? Data(json.utf8).write(to: URL(fileURLWithPath: notesPath), options: .atomic)
            } else {
                for note in notes {
                    writeStderr("opt-note [\(note.functionName)] \(note.pass): \(note.reason)\n")
                }
            }
        }
        // AX-2 R5: `!range` only for invariant types proven at every construction/mutation site.
        let report = knownReport ?? Verifier.verify(checked)
        let provenTypes = Verifier.provenInvariantTypes(checked, report: report)
        guard args.contains("--opt") else {
            return LLVMEmitter.emit(
                checked,
                platform: llvmPlatform,
                minimumOS: minOS,
                debugSourcePath: debugPath,
                sanitizeThread: sanitizeThread,
                provenInvariantTypes: provenTypes,
                wholeProgram: wholeProgram,
                splitSecretsForDMP: splitSecretsDMP
            )
        }
        let profile = resolveCPUProfile(arch: optionValue(args, flag: "--arch"), platform: llvmPlatform)
        let verifiedFns = Set(report.receipts.filter { $0.status == .proven }.map(\.functionName))
        let (optMod, _) = AlIROptimizer.optimize(
            AlIRLower.lower(checked, verifiedFunctions: verifiedFns),
            for: profile
        )
        let hasContract = optMod.functions.contains { fn in
            fn.instructions.contains {
                if case .contract = $0.op { return true }
                return false
            }
        }
        return hasContract
            ? LLVMEmitter.emitFromAlIR(optMod, profile: profile, platform: llvmPlatform, sanitizeThread: sanitizeThread)
            : LLVMEmitter.emitOptimized(
                checked,
                profile: profile,
                verifiedFunctions: verifiedFns,
                platform: llvmPlatform,
                sanitizeThread: sanitizeThread,
                provenInvariantTypes: provenTypes
            )
            .llvmIR
    }

    private static func resolveCPUProfile(arch: String?, platform: LLVMEmitter.TargetPlatform) -> TargetProfile {
        if let a = arch?.lowercased() {
            if a == "m4" || a == "m5" || a == "m6" || a == "sme" { return .cpuArm64M4Plus }
            if a == "x86_64" || a == "avx2" { return .cpuX86_64AVX2 }
        }
        return platform == .linuxX86_64 ? .cpuX86_64AVX2 : .cpuArm64M1ToM3
    }

    private static func buildOptimizedIR(_ checked: CheckedModule, arch: String?) -> AlIRModule {
        let report = Verifier.verify(checked)
        let verifiedFns = Set(report.receipts.filter { $0.status == .proven }.map(\.functionName))
        let ir = AlIRLower.lower(checked, verifiedFunctions: verifiedFns)
        let profile = TargetProfile.forGPU(arch ?? "m4")
        return AlIROptimizer.optimize(ir, for: profile).module
    }

    private static func compileCachedAGX(
        _ checked: CheckedModule,
        arch: String,
        platform: MetalPlatform,
        cacheDir: String?
    ) throws -> Data {
        guard let cacheDir, let fn = AlIRLower.lower(checked).functions.first else {
            return try MetalAIRToolchain.compileAGXArchive(checked, arch: arch, platform: platform).archiveData
        }
        var cache = TargetArtifactCache(directoryPath: cacheDir)
        let key = TargetArtifactCache.gpuKey(for: fn, arch: arch)
        return try cache.lookupOrInsert(key) {
            try MetalAIRToolchain.compileAGXArchive(checked, arch: arch, platform: platform).archiveData
        }
    }

    private static func compileCachedANEHWX(
        _ checked: CheckedModule,
        arch: String,
        cacheDir: String?
    ) throws -> Data {
        guard let cacheDir, let fn = AlIRLower.lower(checked).functions.first else {
            return try ANEToolchain.compileHWX(checked, arch: arch).hwxData
        }
        var cache = TargetArtifactCache(directoryPath: cacheDir)
        let key = TargetArtifactCache.aneKey(for: fn, arch: arch)
        return try cache.lookupOrInsert(key) {
            try ANEToolchain.compileHWX(checked, arch: arch).hwxData
        }
    }

    private static func writeOrPrint(bytes: [UInt8], text: String, label: String, outPath: String?) throws {
        if let outPath {
            try Data(bytes).write(to: URL(fileURLWithPath: outPath))
            print("emitted \(label) -> \(outPath) (\(bytes.count) bytes)")
        } else {
            print(text)
        }
    }

    private static func writeBinary(_ bytes: [UInt8], defaultPath: String, label: String, outPath: String?) throws {
        let dest = outPath ?? defaultPath
        try Data(bytes).write(to: URL(fileURLWithPath: dest))
        print("emitted \(label) -> \(dest) (\(bytes.count) bytes)")
    }
}
