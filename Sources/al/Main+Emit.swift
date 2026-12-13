internal import AlCheck
internal import AlEmitArm64
internal import AlEmitC
internal import AlEmitLLVM
internal import AlEmitMetal
internal import AlEmitObject
internal import AlEmitWasm
internal import AlEmitX86_64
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
                let armMod = try Arm64Emitter.emit(checked)
                try writeOrPrint(
                    bytes: armMod.functions.flatMap(\.bytes),
                    text: armMod.formatDisassembly(),
                    label: "ARM64+NEON",
                    outPath: outPath
                )
            case "x86_64":
                let x64Mod = try X64Emitter.emit(checked)
                try writeOrPrint(
                    bytes: x64Mod.functions.flatMap(\.bytes),
                    text: x64Mod.formatDisassembly(),
                    label: "x86-64+AVX2",
                    outPath: outPath
                )
            case "llvm":
                let ir = LLVMEmitter.emit(checked, debugSourcePath: debugPath)
                try writeOrPrint(bytes: Array(ir.utf8), text: ir, label: "LLVM IR", outPath: outPath)
            case "llvm-ios":
                let ir = LLVMEmitter.emit(checked, platform: .iosArm64, debugSourcePath: debugPath)
                try writeOrPrint(bytes: Array(ir.utf8), text: ir, label: "LLVM IR (iOS arm64)", outPath: outPath)
            case "llvm-ios-sim":
                let ir = LLVMEmitter.emit(checked, platform: .iosArm64Simulator, debugSourcePath: debugPath)
                try writeOrPrint(
                    bytes: Array(ir.utf8),
                    text: ir,
                    label: "LLVM IR (iOS Simulator arm64)",
                    outPath: outPath
                )
            case "llvm-linux":
                let ir = LLVMEmitter.emit(checked, platform: .linuxX86_64, debugSourcePath: debugPath)
                try writeOrPrint(bytes: Array(ir.utf8), text: ir, label: "LLVM IR (Linux x86-64)", outPath: outPath)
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
        switch target {
            case "metal-air", "metal-air-ios":
                let plat: MetalPlatform = target == "metal-air-ios" ? .iOS : .macOS
                let emitted = try MetalAIREmitter.emit(checked, platform: plat)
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
            case "agx2", "agx2-ios":
                let plat: MetalPlatform = target == "agx2-ios" ? .iOS : .macOS
                let arch = explicitArch ?? plat.defaultAGX2Arch
                let (bin, _) = try MetalAIRToolchain.compileAGXArchive(checked, arch: arch, platform: plat)
                try writeBinary(
                    Array(bin),
                    defaultPath: plat == .iOS ? "out.agx2.ios.bin" : "out.agx2.bin",
                    label: "AGX2 (\(arch))",
                    outPath: outPath
                )
            case "agx3", "agx3-ios":
                let plat: MetalPlatform = target == "agx3-ios" ? .iOS : .macOS
                let arch = explicitArch ?? plat.defaultAGX3Arch
                let (bin, _) = try MetalAIRToolchain.compileAGXArchive(checked, arch: arch, platform: plat)
                try writeBinary(
                    Array(bin),
                    defaultPath: plat == .iOS ? "out.agx3.ios.bin" : "out.agx3.bin",
                    label: "AGX3 (\(arch))",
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
                let (hwx, mil) = try ANEToolchain.compileHWX(checked, arch: arch)
                try writeBinary(
                    Array(hwx),
                    defaultPath: "out.\(mil.target.name).hwx",
                    label: "ANE HWX (\(mil.target.name))",
                    outPath: outPath
                )
            default:
                break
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
