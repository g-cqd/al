public import AlCheck
internal import AlEmitLLVM
internal import Foundation

#if canImport(Darwin)
    internal import Darwin
#elseif canImport(Glibc)
    internal import Glibc
#endif

/// In-process LLVM 23 ORC LLJIT session for instant `al run` and `al dev` hot-reload execution
/// without any hand-rolled machine-code backend or subprocess fork.
public final class LLVMOrcSession: @unchecked Sendable {
    private struct OrcAPI {
        typealias CtxCreateFn = @convention(c) () -> OpaquePointer?
        typealias CtxDisposeFn = @convention(c) (OpaquePointer?) -> Void
        typealias MemBufFn = @convention(c) (UnsafePointer<CChar>?, Int, UnsafePointer<CChar>?) -> OpaquePointer?
        typealias ParseIRFn =
            @convention(c) (
                OpaquePointer?, OpaquePointer?, UnsafeMutablePointer<OpaquePointer?>?,
                UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
            ) -> Int32
        typealias DisposeMsgFn = @convention(c) (UnsafeMutablePointer<CChar>?) -> Void
        typealias OrcCreateFn = @convention(c) (UnsafeMutablePointer<OpaquePointer?>?, OpaquePointer?) -> OpaquePointer?
        typealias OrcDisposeFn = @convention(c) (OpaquePointer?) -> OpaquePointer?
        typealias OrcMainJDFn = @convention(c) (OpaquePointer?) -> OpaquePointer?
        typealias OrcPrefixFn = @convention(c) (OpaquePointer?) -> CChar
        typealias OrcGenFn =
            @convention(c) (UnsafeMutablePointer<OpaquePointer?>?, CChar, OpaquePointer?, OpaquePointer?) ->
            OpaquePointer?
        typealias OrcAddGenFn = @convention(c) (OpaquePointer?, OpaquePointer?) -> Void
        typealias OrcTSCtxNewFn = @convention(c) () -> OpaquePointer?
        typealias OrcTSCtxGetCtxFn = @convention(c) (OpaquePointer?) -> OpaquePointer?
        typealias OrcTSCtxDisposeFn = @convention(c) (OpaquePointer?) -> Void
        typealias OrcTSCtxFn = @convention(c) (OpaquePointer?) -> OpaquePointer?
        typealias OrcTSModFn = @convention(c) (OpaquePointer?, OpaquePointer?) -> OpaquePointer?
        typealias OrcAddModFn = @convention(c) (OpaquePointer?, OpaquePointer?, OpaquePointer?) -> OpaquePointer?
        typealias OrcLookupFn =
            @convention(c) (OpaquePointer?, UnsafeMutablePointer<UInt64>?, UnsafePointer<CChar>?) -> OpaquePointer?
        typealias OrcGetDataLayoutFn = @convention(c) (OpaquePointer?) -> UnsafePointer<CChar>?
        typealias SetDataLayoutFn = @convention(c) (OpaquePointer?, UnsafePointer<CChar>?) -> Void
        typealias ErrMsgFn = @convention(c) (OpaquePointer?) -> UnsafeMutablePointer<CChar>?
        typealias DisposeErrFn = @convention(c) (UnsafeMutablePointer<CChar>?) -> Void

        let ctxCreate: CtxCreateFn
        let ctxDispose: CtxDisposeFn
        let createMemBuf: MemBufFn
        let parseIR: ParseIRFn
        let disposeMsg: DisposeMsgFn
        let createLLJIT: OrcCreateFn
        let disposeLLJIT: OrcDisposeFn
        let mainJD: OrcMainJDFn
        let globalPrefix: OrcPrefixFn
        let getDataLayoutStr: OrcGetDataLayoutFn?
        let setDataLayout: SetDataLayoutFn?
        let createProcGen: OrcGenFn
        let addGen: OrcAddGenFn
        let tsCtxFromCtx: OrcTSCtxFn?
        let tsCtxNew: OrcTSCtxNewFn?
        let tsCtxGetCtx: OrcTSCtxGetCtxFn?
        let tsCtxDispose: OrcTSCtxDisposeFn?
        let tsMod: OrcTSModFn
        let addMod: OrcAddModFn
        let lookup: OrcLookupFn
        let errMsg: ErrMsgFn
        let disposeErr: DisposeErrFn

        init?(handle: UnsafeMutableRawPointer) {
            func sym<T>(_ name: String, as type: T.Type) -> T? {
                guard let ptr = dlsym(handle, name) else { return nil }
                return unsafeBitCast(ptr, to: type)
            }
            let tsCtxFromCtx = sym("LLVMOrcCreateNewThreadSafeContextFromLLVMContext", as: OrcTSCtxFn.self)
            let tsCtxNew = sym("LLVMOrcCreateNewThreadSafeContext", as: OrcTSCtxNewFn.self)
            let tsCtxGetCtx = sym("LLVMOrcThreadSafeContextGetContext", as: OrcTSCtxGetCtxFn.self)
            let tsCtxDispose = sym("LLVMOrcDisposeThreadSafeContext", as: OrcTSCtxDisposeFn.self)
            guard tsCtxFromCtx != nil || (tsCtxNew != nil && tsCtxGetCtx != nil && tsCtxDispose != nil) else {
                return nil
            }
            guard
                let ctxCreate = sym("LLVMContextCreate", as: CtxCreateFn.self),
                let ctxDispose = sym("LLVMContextDispose", as: CtxDisposeFn.self),
                let createMemBuf = sym("LLVMCreateMemoryBufferWithMemoryRangeCopy", as: MemBufFn.self),
                let parseIR = sym("LLVMParseIRInContext", as: ParseIRFn.self),
                let disposeMsg = sym("LLVMDisposeMessage", as: DisposeMsgFn.self),
                let createLLJIT = sym("LLVMOrcCreateLLJIT", as: OrcCreateFn.self),
                let disposeLLJIT = sym("LLVMOrcDisposeLLJIT", as: OrcDisposeFn.self),
                let mainJD = sym("LLVMOrcLLJITGetMainJITDylib", as: OrcMainJDFn.self),
                let globalPrefix = sym("LLVMOrcLLJITGetGlobalPrefix", as: OrcPrefixFn.self),
                let createProcGen = sym("LLVMOrcCreateDynamicLibrarySearchGeneratorForProcess", as: OrcGenFn.self),
                let addGen = sym("LLVMOrcJITDylibAddGenerator", as: OrcAddGenFn.self),
                let tsMod = sym("LLVMOrcCreateNewThreadSafeModule", as: OrcTSModFn.self),
                let addMod = sym("LLVMOrcLLJITAddLLVMIRModule", as: OrcAddModFn.self),
                let lookup = sym("LLVMOrcLLJITLookup", as: OrcLookupFn.self),
                let errMsg = sym("LLVMGetErrorMessage", as: ErrMsgFn.self),
                let disposeErr = sym("LLVMDisposeErrorMessage", as: DisposeErrFn.self)
            else { return nil }
            self.ctxCreate = ctxCreate
            self.ctxDispose = ctxDispose
            self.createMemBuf = createMemBuf
            self.parseIR = parseIR
            self.disposeMsg = disposeMsg
            self.createLLJIT = createLLJIT
            self.disposeLLJIT = disposeLLJIT
            self.mainJD = mainJD
            self.globalPrefix = globalPrefix
            self.getDataLayoutStr = sym("LLVMOrcLLJITGetDataLayoutStr", as: OrcGetDataLayoutFn.self)
            self.setDataLayout = sym("LLVMSetDataLayout", as: SetDataLayoutFn.self)
            self.createProcGen = createProcGen
            self.addGen = addGen
            self.tsCtxFromCtx = tsCtxFromCtx
            self.tsCtxNew = tsCtxNew
            self.tsCtxGetCtx = tsCtxGetCtx
            self.tsCtxDispose = tsCtxDispose
            self.tsMod = tsMod
            self.addMod = addMod
            self.lookup = lookup
            self.errMsg = errMsg
            self.disposeErr = disposeErr
        }

        func consumeError(_ err: OpaquePointer?) -> String {
            guard let err else { return "" }
            guard let cStr = errMsg(err) else { return "unknown LLVM ORC error" }
            let msg = String(cString: cStr)
            disposeErr(cStr)
            return msg
        }
    }

    private let api: OrcAPI
    private let jit: OpaquePointer

    /// Creates an in-process LLVM ORC LLJIT session loaded with `llvmIR`.
    public init(llvmIR: String) throws(LinkError) {
        guard let handle = InProcessLLVM.loadedHandle(), let api = OrcAPI(handle: handle) else {
            throw LinkError("in-process LLVM ORC LLJIT unavailable on this host")
        }
        // LLVM 21+ wraps an explicit LLVMContext via LLVMOrcCreateNewThreadSafeContextFromLLVMContext;
        // LLVM 18–20 allocates a ThreadSafeContext first and borrows its LLVMContext via GetContext.
        let ownedRawCtx: OpaquePointer?
        let prebuiltTSCtx: OpaquePointer?
        let ctx: OpaquePointer
        if api.tsCtxFromCtx != nil {
            guard let rawCtx = api.ctxCreate() else { throw LinkError("LLVMContextCreate failed") }
            ownedRawCtx = rawCtx
            prebuiltTSCtx = nil
            ctx = rawCtx
        } else {
            guard let ts = api.tsCtxNew?(), let borrowed = api.tsCtxGetCtx?(ts) else {
                throw LinkError("LLVMOrcCreateNewThreadSafeContext failed")
            }
            ownedRawCtx = nil
            prebuiltTSCtx = ts
            ctx = borrowed
        }
        func disposeUnusedContext() {
            if let raw = ownedRawCtx {
                api.ctxDispose(raw)
            } else if let ts = prebuiltTSCtx {
                api.tsCtxDispose?(ts)
            }
        }

        var modPtr: OpaquePointer?
        var parseErr: UnsafeMutablePointer<CChar>?
        let utf8 = Array(llvmIR.utf8)
        let parseStatus: Int32 = utf8.withUnsafeBytes { raw in
            let base = raw.baseAddress?.assumingMemoryBound(to: CChar.self)
            let memBuf = api.createMemBuf(base, raw.count, "al_orc_module")
            return api.parseIR(ctx, memBuf, &modPtr, &parseErr)
        }
        guard parseStatus == 0, let mod = modPtr else {
            let msg = parseErr.map { String(cString: $0) } ?? "unknown IR parse error"
            if let parseErr { api.disposeMsg(parseErr) }
            disposeUnusedContext()
            throw LinkError("LLVM ORC IR parse failed: \(msg)")
        }

        var jitPtr: OpaquePointer?
        if let err = api.createLLJIT(&jitPtr, nil) {
            disposeUnusedContext()
            throw LinkError("LLVMOrcCreateLLJIT failed: \(api.consumeError(err))")
        }
        guard let jit = jitPtr else {
            disposeUnusedContext()
            throw LinkError("LLVMOrcCreateLLJIT returned null")
        }

        // Align the parsed module's DataLayout with the host LLJIT's exact LLVM-version layout string
        // (LLVM 18/20/23 differ in `-Fn32` / `-p270` suffixes across minor releases).
        if let getDL = api.getDataLayoutStr, let setDL = api.setDataLayout, let jitDL = getDL(jit) {
            setDL(mod, jitDL)
        }

        let jd = api.mainJD(jit)
        let tsCtx = prebuiltTSCtx ?? api.tsCtxFromCtx?(ctx)
        let tsMod = api.tsMod(mod, tsCtx)
        if let err = api.addMod(jit, jd, tsMod) {
            _ = api.disposeLLJIT(jit)
            throw LinkError("LLVMOrcLLJITAddLLVMIRModule failed: \(api.consumeError(err))")
        }

        #if os(macOS)
            if llvmIR.contains("@objc_msgSend") || llvmIR.contains("@MTLCreateSystemDefaultDevice") {
                _ = dlopen("/System/Library/Frameworks/Metal.framework/Metal", RTLD_NOW | RTLD_GLOBAL)
                _ = dlopen("/System/Library/Frameworks/QuartzCore.framework/QuartzCore", RTLD_NOW | RTLD_GLOBAL)
                _ = dlopen("/System/Library/Frameworks/AppKit.framework/AppKit", RTLD_NOW | RTLD_GLOBAL)
            }
        #endif
        var genPtr: OpaquePointer?
        let prefix = api.globalPrefix(jit)
        if api.createProcGen(&genPtr, prefix, nil, nil) == nil, let genPtr {
            api.addGen(jd, genPtr)
        }

        self.api = api
        self.jit = jit
    }

    deinit {
        _ = api.disposeLLJIT(jit)
    }

    /// Looks up a JIT-compiled symbol address in this ORC LLJIT session.
    public func lookup(_ symbol: String) throws(LinkError) -> UnsafeMutableRawPointer {
        var addr: UInt64 = 0
        if let err = api.lookup(jit, &addr, symbol) {
            throw LinkError("LLVM ORC lookup '\(symbol)' failed: \(api.consumeError(err))")
        }
        guard let ptr = UnsafeMutableRawPointer(bitPattern: UInt(addr)) else {
            throw LinkError("LLVM ORC lookup '\(symbol)' returned null")
        }
        return ptr
    }

    /// Compiles `checked` via `LLVMEmitter` and executes `main()` (renamed to avoid host collision) in-process.
    public static func runMain(checked: CheckedModule) throws(LinkError) -> Int32 {
        let rawIR = LLVMEmitter.emit(checked)
        let entryName = "__al_orc_user_main"
        let ir = rawIR.replacingOccurrences(of: "@main(", with: "@\(entryName)(")
        guard
            let line = ir.split(separator: "\n")
                .first(where: { $0.hasPrefix("define ") && $0.contains("@\(entryName)(") })
        else {
            throw LinkError("module defines no 'fun main()' entrypoint")
        }
        let session = try LLVMOrcSession(llvmIR: ir)
        defer {
            if let shutdownPtr = try? session.lookup("__al_tg_pool_shutdown") {
                typealias ShutdownFn = @convention(c) () -> Void
                unsafeBitCast(shutdownPtr, to: ShutdownFn.self)()
            }
        }
        let ptr = try session.lookup(entryName)
        let takesPtr = line.contains("@\(entryName)(ptr ")
        let isVoid = line.contains(" void @\(entryName)(")
        if isVoid {
            if takesPtr {
                typealias Fn = @convention(c) (UnsafeMutableRawPointer?) -> Void
                unsafeBitCast(ptr, to: Fn.self)(nil)
            } else {
                typealias Fn = @convention(c) () -> Void
                unsafeBitCast(ptr, to: Fn.self)()
            }
            return 0
        }
        if takesPtr {
            typealias Fn = @convention(c) (UnsafeMutableRawPointer?) -> Int32
            return unsafeBitCast(ptr, to: Fn.self)(nil)
        }
        typealias Fn = @convention(c) () -> Int32
        return unsafeBitCast(ptr, to: Fn.self)()
    }
}
