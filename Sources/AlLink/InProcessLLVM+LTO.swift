internal import Foundation

#if canImport(Darwin)
    internal import Darwin
#elseif canImport(Glibc)
    internal import Glibc
#endif

/// In-process multi-module LTO bitcode/IR linking & cross-module internalization (`LLVMLinkModules2`).
///
/// Links multiple LLVM IR or `.bc` bitcode modules inside a single `LLVMContextRef` with zero
/// subprocess forks, internalizes all non-exported defined functions (`LLVMInternalLinkage`) so
/// `-O3` inlines cross-module helpers (`String`, `Dictionary`, `ChaCha20`, `SHA256`) and strips
/// dead code across package boundaries, and emits a single native `.o` (or linked `.bc`).
extension InProcessLLVM {
    private struct LTOAPI {
        typealias LinkModulesFn = @convention(c) (OpaquePointer?, OpaquePointer?) -> Int32
        typealias ParseBitcodeFn =
            @convention(c) (OpaquePointer?, OpaquePointer?, UnsafeMutablePointer<OpaquePointer?>?) -> Int32
        typealias FirstFn = @convention(c) (OpaquePointer?) -> OpaquePointer?
        typealias NextFn = @convention(c) (OpaquePointer?) -> OpaquePointer?
        typealias IsDeclFn = @convention(c) (OpaquePointer?) -> Int32
        typealias GetNameFn =
            @convention(c) (OpaquePointer?, UnsafeMutablePointer<Int>?) -> UnsafePointer<CChar>?
        typealias SetLinkageFn = @convention(c) (OpaquePointer?, UInt32) -> Void
        typealias SetVisibilityFn = @convention(c) (OpaquePointer?, UInt32) -> Void
        typealias SetDLLStorageFn = @convention(c) (OpaquePointer?, UInt32) -> Void
        typealias DisposeMemBufFn = @convention(c) (OpaquePointer?) -> Void

        let linkModules: LinkModulesFn
        let parseBitcode: ParseBitcodeFn
        let getFirstFunction: FirstFn
        let getNextFunction: NextFn
        let isDeclaration: IsDeclFn
        let getValueName2: GetNameFn
        let setLinkage: SetLinkageFn
        let setVisibility: SetVisibilityFn?
        let setDLLStorageClass: SetDLLStorageFn?
        let disposeMemBuf: DisposeMemBufFn

        init?(handle: UnsafeMutableRawPointer) {
            func sym<T>(_ name: String, as type: T.Type) -> T? {
                guard let ptr = dlsym(handle, name) else { return nil }
                return unsafeBitCast(ptr, to: type)
            }
            guard
                let linkModules = sym("LLVMLinkModules2", as: LinkModulesFn.self),
                let parseBitcode = sym("LLVMParseBitcodeInContext2", as: ParseBitcodeFn.self),
                let getFirstFunction = sym("LLVMGetFirstFunction", as: FirstFn.self),
                let getNextFunction = sym("LLVMGetNextFunction", as: NextFn.self),
                let isDeclaration = sym("LLVMIsDeclaration", as: IsDeclFn.self),
                let getValueName2 = sym("LLVMGetValueName2", as: GetNameFn.self),
                let setLinkage = sym("LLVMSetLinkage", as: SetLinkageFn.self),
                let disposeMemBuf = sym("LLVMDisposeMemoryBuffer", as: DisposeMemBufFn.self)
            else { return nil }
            self.linkModules = linkModules
            self.parseBitcode = parseBitcode
            self.getFirstFunction = getFirstFunction
            self.getNextFunction = getNextFunction
            self.isDeclaration = isDeclaration
            self.getValueName2 = getValueName2
            self.setLinkage = setLinkage
            self.setVisibility = sym("LLVMSetVisibility", as: SetVisibilityFn.self)
            self.setDLLStorageClass = sym("LLVMSetDLLStorageClass", as: SetDLLStorageFn.self)
            self.disposeMemBuf = disposeMemBuf
        }
    }

    /// Links multiple LLVM IR modules in-process via `LLVMLinkModules2`, internalizes every defined
    /// function not in `exportedSymbols`, runs `-O3` cross-module optimization, and emits `.o` or `.bc`.
    public static func linkAndCompileModules(
        llvmIRModules: [String],
        outputPath: String,
        exportedSymbols: Set<String> = ["main"],
        optimization: String = "-O3",
        emitKind: EmitKind = .objectFile
    ) throws(LinkError) {
        guard !llvmIRModules.isEmpty else { throw LinkError("linkAndCompileModules requires at least 1 module") }
        guard let api = loadAPI(), let lto = LTOAPI(handle: api.handle) else {
            throw LinkError("in-process libLLVM LTO symbols unavailable on this host")
        }
        guard let ctx = api.contextCreate() else { throw LinkError("LLVMContextCreate failed") }
        defer { api.contextDispose(ctx) }

        let combined = try parseIRModule(api: api, ctx: ctx, ir: llvmIRModules[0])
        defer { api.moduleDispose(combined) }
        for idx in 1 ..< llvmIRModules.count {
            let next = try parseIRModule(api: api, ctx: ctx, ir: llvmIRModules[idx])
            // Note: LLVMLinkModules2 takes ownership of `next` and disposes it unconditionally.
            guard lto.linkModules(combined, next) == 0 else {
                throw LinkError("LLVMLinkModules2 failed linking IR module #\(idx)")
            }
        }
        try finalizeAndEmitLinkedModule(
            api: api,
            lto: lto,
            combined: combined,
            spec: LTOEmitSpec(
                exportedSymbols: exportedSymbols,
                outputPath: outputPath,
                optimization: optimization,
                emitKind: emitKind
            )
        )
    }

    /// Links multiple pre-compiled `.bc` bitcode files in-process via `LLVMParseBitcodeInContext2` +
    /// `LLVMLinkModules2`, internalizes non-exported functions, runs `-O3`, and emits `.o` or `.bc`.
    public static func linkBitcodeFilesAndCompile(
        bitcodePaths: [String],
        outputPath: String,
        exportedSymbols: Set<String> = ["main"],
        optimization: String = "-O3",
        emitKind: EmitKind = .objectFile
    ) throws(LinkError) {
        guard !bitcodePaths.isEmpty else { throw LinkError("linkBitcodeFilesAndCompile requires at least 1 .bc file") }
        guard let api = loadAPI(), let lto = LTOAPI(handle: api.handle) else {
            throw LinkError("in-process libLLVM LTO symbols unavailable on this host")
        }
        guard let ctx = api.contextCreate() else { throw LinkError("LLVMContextCreate failed") }
        defer { api.contextDispose(ctx) }

        let combined = try parseBitcodeFile(api: api, lto: lto, ctx: ctx, path: bitcodePaths[0])
        defer { api.moduleDispose(combined) }
        for idx in 1 ..< bitcodePaths.count {
            let next = try parseBitcodeFile(api: api, lto: lto, ctx: ctx, path: bitcodePaths[idx])
            guard lto.linkModules(combined, next) == 0 else {
                throw LinkError("LLVMLinkModules2 failed linking bitcode '\(bitcodePaths[idx])'")
            }
        }
        try finalizeAndEmitLinkedModule(
            api: api,
            lto: lto,
            combined: combined,
            spec: LTOEmitSpec(
                exportedSymbols: exportedSymbols,
                outputPath: outputPath,
                optimization: optimization,
                emitKind: emitKind
            )
        )
    }

    private struct LTOEmitSpec {
        let exportedSymbols: Set<String>
        let outputPath: String
        let optimization: String
        let emitKind: EmitKind
    }

    private static func parseIRModule(
        api: API,
        ctx: OpaquePointer,
        ir: String
    ) throws(LinkError) -> OpaquePointer {
        let utf8 = Array(ir.utf8)
        let memBuf: OpaquePointer? = utf8.withUnsafeBufferPointer { buf in
            buf.baseAddress?
                .withMemoryRebound(to: CChar.self, capacity: buf.count) { ptr in
                    api.createMemBuf(ptr, buf.count, "al_lto_ir")
                }
        }
        guard let memBuf else { throw LinkError("LLVMCreateMemoryBuffer failed") }
        var mod: OpaquePointer?
        var errMsg: UnsafeMutablePointer<CChar>?
        if api.parseIR(ctx, memBuf, &mod, &errMsg) != 0 {
            let msg = errMsg.map { String(cString: $0) } ?? "unknown IR parse error"
            if let errMsg { api.disposeMessage(errMsg) }
            throw LinkError("LLVMParseIRInContext failed: \(msg)")
        }
        guard let mod else { throw LinkError("LLVMParseIRInContext returned nil module") }
        return mod
    }

    private static func parseBitcodeFile(
        api: API,
        lto: LTOAPI,
        ctx: OpaquePointer,
        path: String
    ) throws(LinkError) -> OpaquePointer {
        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: path))
        } catch {
            throw LinkError("failed to read bitcode '\(path)': \(error)")
        }
        let memBuf: OpaquePointer? = data.withUnsafeBytes { raw in
            raw.bindMemory(to: CChar.self).baseAddress
                .flatMap { ptr in
                    api.createMemBuf(ptr, data.count, "al_lto_bc")
                }
        }
        guard let memBuf else { throw LinkError("LLVMCreateMemoryBuffer failed for '\(path)'") }
        defer { lto.disposeMemBuf(memBuf) }
        var mod: OpaquePointer?
        if lto.parseBitcode(ctx, memBuf, &mod) != 0 || mod == nil {
            throw LinkError("LLVMParseBitcodeInContext2 failed for '\(path)'")
        }
        guard let mod else { throw LinkError("LLVMParseBitcodeInContext2 returned nil") }
        return mod
    }

    private static func internalizeNonExported(
        lto: LTOAPI,
        module: OpaquePointer,
        exportedSymbols: Set<String>
    ) {
        let llvmInternalLinkage: UInt32 = 8
        var cur = lto.getFirstFunction(module)
        while let fn = cur {
            cur = lto.getNextFunction(fn)
            guard lto.isDeclaration(fn) == 0 else { continue }
            var nameLen = 0
            if let namePtr = lto.getValueName2(fn, &nameLen), nameLen > 0 {
                let bytes = UnsafeBufferPointer(
                    start: UnsafeRawPointer(namePtr).assumingMemoryBound(to: UInt8.self),
                    count: nameLen
                )
                let name = String(decoding: bytes, as: UTF8.self)
                if exportedSymbols.contains(name) || name.hasPrefix("llvm.") { continue }
            }
            // LLVM requires local-linkage symbols to have default visibility and default DLL storage class.
            lto.setVisibility?(fn, 0)
            lto.setDLLStorageClass?(fn, 0)
            lto.setLinkage(fn, llvmInternalLinkage)
        }
    }

    private static func finalizeAndEmitLinkedModule(
        api: API,
        lto: LTOAPI,
        combined: OpaquePointer,
        spec: LTOEmitSpec
    ) throws(LinkError) {
        internalizeNonExported(lto: lto, module: combined, exportedSymbols: spec.exportedSymbols)
        guard let rawTriple = api.getDefaultTriple() else {
            throw LinkError("LLVMGetDefaultTargetTriple failed")
        }
        defer { api.disposeMessage(rawTriple) }

        var target: OpaquePointer?
        var targetErr: UnsafeMutablePointer<CChar>?
        if api.getTargetFromTriple(rawTriple, &target, &targetErr) != 0 || target == nil {
            let msg = targetErr.map { String(cString: $0) } ?? "unknown target error"
            if let targetErr { api.disposeMessage(targetErr) }
            throw LinkError("LLVMGetTargetFromTriple failed: \(msg)")
        }
        let (optLevel, passPipeline) = mapOptimization(spec.optimization)
        let (cpuName, featureStr) = resolveTargetCPUAndFeatures(api: api)
        let tm: OpaquePointer? = cpuName.withCString { cpuPtr in
            featureStr.withCString { featPtr in
                api.createTargetMachine(target, rawTriple, cpuPtr, featPtr, optLevel, 2, 0)
            }
        }
        guard let tm else { throw LinkError("LLVMCreateTargetMachine(cpu=\(cpuName)) failed") }
        defer { api.disposeTargetMachine(tm) }

        try runPassesIfNeeded(api: api, module: combined, targetMachine: tm, pipeline: passPipeline, optLevel: optLevel)
        try emitModuleOutput(
            api: api,
            module: combined,
            targetMachine: tm,
            job: CompileJob(llvmIR: "", outputPath: spec.outputPath, emitKind: spec.emitKind)
        )
    }
}
