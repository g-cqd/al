internal import AlCheck
internal import AlEmitArm64
internal import AlEmitC
internal import AlEmitLLVM
internal import AlEmitMetal
internal import AlEmitObject
internal import AlEmitWasm
internal import AlEmitX86_64
internal import AlIR
internal import AlVerify
internal import Foundation

extension AlCLI {
    static func runDirectArm64(checked: CheckedModule) throws {
        #if arch(arm64) && os(macOS)
            let code = try Arm64ModuleRunner.runMain(try Arm64Emitter.emit(checked))
            if code != 0 { exit(code) }
        #else
            writeStderr("al run: direct ARM64 JIT runner requires macOS arm64\n")
            exit(1)
        #endif
    }

    static func emitTarget(_ checked: CheckedModule, filePath: String, args: [String]) throws {
        let target = optionValue(args, flag: "--target") ?? "arm64"
        let outPath = optionValue(args, flag: "-o")
        let debugPath: String? = args.contains("--debug") ? filePath : nil

        switch target {
            case "arm64":
                let armMod =
                    args.contains("--opt")
                    ? try Arm64Emitter.emitOptimized(
                        checked,
                        profile: resolveCPUProfile(arch: optionValue(args, flag: "--arch"), platform: .darwinArm64)
                    )
                    .module
                    : try Arm64Emitter.emit(checked)
                try writeOrPrint(
                    bytes: armMod.functions.flatMap(\.bytes),
                    text: armMod.formatDisassembly(),
                    label: "ARM64+NEON",
                    outPath: outPath
                )
            case "x86_64":
                let x64Mod =
                    args.contains("--opt")
                    ? try X64Emitter.emitOptimized(checked).module
                    : try X64Emitter.emit(checked)
                try writeOrPrint(
                    bytes: x64Mod.functions.flatMap(\.bytes),
                    text: x64Mod.formatDisassembly(),
                    label: "x86-64+AVX2",
                    outPath: outPath
                )
            case "llvm", "llvm-ios", "llvm-ios-sim", "llvm-linux":
                let ir = emitLLVMTarget(checked, target: target, args: args, debugPath: debugPath)
                try writeOrPrint(bytes: Array(ir.utf8), text: ir, label: "LLVM IR (\(target))", outPath: outPath)
            case "macho":
                let obj = MachOObjectEmitter.emit(try Arm64Emitter.emit(checked))
                try writeBinary(obj, defaultPath: "out.o", label: "Mach-O arm64 .o", outPath: outPath)
            case "elf":
                let obj = Elf64ObjectEmitter.emit(try X64Emitter.emit(checked))
                try writeBinary(obj, defaultPath: "out.o", label: "ELF64 x86-64 .o", outPath: outPath)
            case "wasm":
                let wasmBytes = try WasmEmitter.emit(checked)
                try writeBinary(wasmBytes, defaultPath: "out.wasm", label: "WASM", outPath: outPath)
            case "c":
                let cSource = CEmitter.emit(checked)
                try writeOrPrint(bytes: Array(cSource.utf8), text: cSource, label: "C11", outPath: outPath)
            case "metal-air", "metal-air-ios", "metallib", "metallib-ios",
                "agx2", "agx2-ios", "agx3", "agx3-ios", "ane-mil", "ane-hwx":
                try emitAcceleratorTarget(checked, target: target, args: args, outPath: outPath)
            default:
                writeStderr(
                    "al: unknown target '\(target)' (expected arm64|x86_64|llvm|llvm-ios|llvm-ios-sim|llvm-linux|macho|elf|wasm|c|metal-air|metal-air-ios|metallib|metallib-ios|agx2|agx2-ios|agx3|agx3-ios|ane-mil|ane-hwx)\n"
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

    private static func emitLLVMTarget(
        _ checked: CheckedModule,
        target: String,
        args: [String],
        debugPath: String?
    ) -> String {
        let llvmPlatform: LLVMEmitter.TargetPlatform =
            switch target {
                case "llvm-ios": .iosArm64
                case "llvm-ios-sim": .iosArm64Simulator
                case "llvm-linux": .linuxX86_64
                default: .darwinArm64
            }
        guard args.contains("--opt") else {
            return LLVMEmitter.emit(checked, platform: llvmPlatform, debugSourcePath: debugPath)
        }
        let profile = resolveCPUProfile(arch: optionValue(args, flag: "--arch"), platform: llvmPlatform)
        let report = Verifier.verify(checked)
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
            ? LLVMEmitter.emitFromAlIR(optMod, profile: profile, platform: llvmPlatform)
            : LLVMEmitter.emitOptimized(
                checked,
                profile: profile,
                verifiedFunctions: verifiedFns,
                platform: llvmPlatform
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
