public import AlCheck
public import AlParse
internal import Foundation

/// Lane 2: Direct LLVM IR (`.ll`) emitter — zero C intermediary, `noalias readonly` Span semantics,
/// monomorphized generics, hardware LLVM atomics, Darwin `os_unfair_lock`, and direct `native` C-ABI syscalls.
public enum LLVMEmitter {
    /// Target OS/architecture ABI for Lane-2 LLVM IR emission.
    public enum TargetPlatform: Sendable, Equatable {
        case darwinArm64, iosArm64, iosArm64Simulator, linuxX86_64

        public static var host: TargetPlatform {
            #if os(Linux)
                return .linuxX86_64
            #else
                return .darwinArm64
            #endif
        }
    }

    struct LocalSlot {
        let irName: String
        let type: AlType
        let isPointer: Bool
        let lenName: String?
    }

    struct LoopLabels {
        let continueLabel: String
        let breakLabel: String
        let deferDepth: Int
    }

    struct EmitContext {
        let checked: CheckedModule
        let allSigs: [String: FunctionSignature]
        let constantValues: [String: ConstantEntry]
        let nativeFns: Set<String>
        /// Native functions available only above the deployment minimum (Rule 7): emitted as `extern_weak`.
        var weakNativeFns: Set<String> = []
        /// Functions whose pointer parameters may be captured (directly or transitively through callees,
        /// native FFI, `async let`, `TaskGroup`, closures, `UnsafeRawBuffer.pointerToU64`, or `Span` returns).
        let mayCapturePointerParams: Set<String>
        let impureFunctions: Set<String>
        let allowVerifiedAssumes: Bool
        let ctFunctions: Set<String>
        let provenFieldRanges: [String: ProvenFieldRange]
        /// `requires` of every function that declares one, keyed like `fnSigs` (checked at unproven call sites).
        var calleeRequires: [String: CalleeRequires] = [:]
        let rangeMetadataDefs: [String]
        let platform: TargetPlatform
        let targetFacts: TargetFacts
        var sanitizeThread: Bool = false
        var demoteSingleThreadAtomics: Bool = false
        var splitSecretsForDMP: Bool = false
        var forTestRunner: Bool = false
        var checkLeaks: Bool = false
        var debugInfo: DebugMetadataBuilder?
        var schemaVariants: [String: [MutationSchemaVariant]] = [:]
        var schemaHitSlots: Int = 1
        var pool: StringPool = StringPool()
        var runtime: RuntimeRequirements = RuntimeRequirements()
        var testIdx: Int = 0
        var testDeclIdx: Int = 0
    }

    struct IRBuilder {
        var platform: TargetPlatform = .host
        var sanitizeThread: Bool = false
        var demoteSingleThreadAtomics: Bool = false
        var splitSecretsForDMP: Bool = false
        var isConstantTime: Bool = false
        var isExternABI: Bool = false
        var isDraftModule: Bool = false
        var needsRuntimeInvariantGuards: Bool = false
        var epilogueInvariantChecks: [(localName: String, typeName: String)] = []
        var provenFieldRanges: [String: ProvenFieldRange] = [:]
        var structInvariants: [String: [Expr]] = [:]
        var calleeRequires: [String: CalleeRequires] = [:]
        /// Emit a runtime check of each callee's `requires` at its call sites in this function.
        var checksCalleeRequires: Bool = false
        /// Set when emitting an `internal` `.__al_ct_inner` clone of a `constant_time` function:
        /// skips redundant per-call `timingsafe_enable_if_supported()`/`restore()` because the caller
        /// is already inside an active hardware DIT + `speculative_load_hardening` region!
        var omitDitGuards: Bool = false
        var ctFunctions: Set<String> = []
        var entryAllocas: [String] = []
        var lines: [String] = []
        var locals: [String: LocalSlot] = [:]
        var asyncLetHandles: [String: AsyncLetHandle] = [:]
        var asyncLetScopes: [[AsyncLetHandle]] = []
        var fnSigs: [String: FunctionSignature] = [:]
        var constantValues: [String: ConstantEntry] = [:]
        var nativeFns: Set<String> = []
        var structLayouts: [String: StructLayout] = [:]
        var enumLayouts: [String: EnumLayout] = [:]
        var stringPool: StringPool = StringPool()
        var runtime: RuntimeRequirements = RuntimeRequirements()
        var activeActorLock: String?
        var activeActorLockPtr: String?
        var activeActorInstanceLock: (lockPtr: String, ownerPtr: String, depthPtr: String)?
        var activeDitToken: String?
        var enclosingType: String?
        var loopStack: [LoopLabels] = []
        var deferScopes: [[DeferEntry]] = []
        /// Stack of `(exitLabel, deferDepth)` targets for active executing `defer` bodies so bare
        /// `return` inside `defer` (e.g. `guard let error else { return }`) exits ONLY that `defer` block.
        var deferReturnTargets: [(label: String, deferDepth: Int)] = []
        var catchTargets: [CatchTarget] = []
        var currentReturnType: AlType = .void
        var returnsNullPtrOnVoid: Bool = false
        var currentThrownType: AlType?
        var isTestFunction: Bool = false
        var checkLeaks: Bool = false
        var emitRuntimeChecks: Bool = false
        /// Local `Span` bindings derived from `UnsafeRawBuffer.makeSpan*` (arbitrary address — may be unaligned,
        /// so loads/stores MUST use `align 1` instead of natural scalar alignment!).
        var unalignedSpans: Set<String> = []
        /// Local variable names that appear as the LHS of a `.assign` statement (`v = ...`) anywhere in the function body.
        /// Used to avoid unnecessary `{ ptr, i64 }` stack slots for `var buf: Span<T>` whose handle is never rebound.
        var reassignedBindings: Set<String> = []
        var activeDebugLocID: Int?
        var nextReg: Int = 0
        var nextLabel: Int = 0
        var terminated: Bool = false

        mutating func fresh(_ prefix: String = "t") -> String {
            nextReg += 1
            return "%\(prefix)\(nextReg)"
        }

        mutating func freshLabel(_ prefix: String) -> String {
            nextLabel += 1
            return "\(prefix)_\(nextLabel)"
        }

        mutating func emit(_ line: String) {
            guard !terminated else { return }
            if line.contains(" = alloca ") {
                entryAllocas.append("  \(line)")
            } else if let locID = activeDebugLocID, line.contains("call "), !line.contains("!dbg") {
                lines.append("  \(line), !dbg !\(locID)")
            } else {
                lines.append("  \(line)")
            }
        }

        mutating func emitTerminator(_ line: String) {
            if !terminated {
                lines.append("  \(line)")
                terminated = true
            }
        }

        mutating func label(_ name: String) {
            lines.append("\(name):")
            terminated = false
        }
    }

    public static func emit(
        _ checked: CheckedModule,
        externalSignatures: [String: FunctionSignature] = [:],
        platform: TargetPlatform = .host,
        minimumOS: TargetFacts.OSVersion? = nil,
        weakNativeFunctions: Set<String> = [],
        debugSourcePath: String? = nil,
        sanitizeThread: Bool = false,
        forTestRunner: Bool = false,
        checkLeaks: Bool = false,
        provenInvariantTypes: Set<String> = [],
        wholeProgram: Bool = false,
        splitSecretsForDMP: Bool = false
    ) -> String {
        var allSigs = externalSignatures
        for (name, sig) in checked.functionTypes { allSigs[name] = sig }
        let nativeFns = collectNativeFunctions(in: checked.module)
        let facts = platform.toTargetFacts(minimumOS: minimumOS)

        var header = "; Generated by al-0 (Lane 2: Direct LLVM IR — zero C intermediary)\n"
        header += "; module = \"\(checked.module.name.joined(separator: "."))\"\n"
        header += targetHeader(for: platform, minimumOS: minimumOS)
        header += emitStructTypeDefinitions(checked.structLayouts, enumLayouts: checked.enumLayouts)
        header += emitEnumTypeDefinitions(checked.enumLayouts, structLayouts: checked.structLayouts)

        for (name, sig) in externalSignatures.sorted(by: { $0.key < $1.key })
        where checked.functionTypes[name] == nil {
            header += emitExternalDeclaration(
                name: name,
                sig: sig,
                isNative: false,
                isWeak: weakNativeFunctions.contains(name)
            )
        }
        if !externalSignatures.isEmpty { header += "\n" }

        var ctx = makeEmitContext(
            EmitContextBuildParams(
                checked: checked,
                allSigs: allSigs,
                nativeFns: nativeFns,
                weakNativeFunctions: weakNativeFunctions,
                platform: platform,
                facts: facts,
                debugSourcePath: debugSourcePath,
                sanitizeThread: sanitizeThread,
                forTestRunner: forTestRunner,
                checkLeaks: checkLeaks,
                provenInvariantTypes: provenInvariantTypes,
                wholeProgram: wholeProgram,
                splitSecretsForDMP: splitSecretsForDMP
            )
        )
        var body = ""
        for (declIdx, decl) in checked.module.declarations.enumerated() {
            let isImported = declIdx < checked.module.localDeclStartIndex
            body += emitTopDecl(decl, isImported: isImported, ctx: &ctx)
        }
        for specFn in checked.specializedFunctions {
            if let sig = checked.functionTypes[specFn.name] {
                body +=
                    emitFunction(specFn, symbolName: nil, enclosingType: nil, sig: sig, isImported: true, ctx: &ctx)
                    + "\n"
            }
        }
        for specStruct in checked.specializedStructs {
            body += emitTypeMethods(
                specStruct.methods,
                typeName: specStruct.name,
                isImported: specStruct.isImportedSpecialization,
                ctx: &ctx
            )
        }
        body += emitTargetDispatchers(ctx: &ctx)
        header += emitRuntimeHeader(
            ctx.runtime,
            platform: platform,
            sanitizeThread: sanitizeThread,
            nativeFns: nativeFns
        )
        if !ctx.pool.defs.isEmpty {
            header += ctx.pool.defs.joined(separator: "\n") + "\n\n"
        }
        if !ctx.runtime.workerThunks.isEmpty {
            body += "\n" + ctx.runtime.workerThunks.joined(separator: "\n")
        }
        if let dbg = ctx.debugInfo {
            body += "\n" + dbg.emitTrailer()
        }
        if ctx.runtime.needsUnlikelyBranchWeights {
            body += "\n!9 = !{!\"branch_weights\", i32 2000, i32 1}\n"
        }
        if !ctx.rangeMetadataDefs.isEmpty {
            body += "\n" + ctx.rangeMetadataDefs.joined(separator: "\n") + "\n"
        }
        return header + body
    }

    static func emitTopDecl(_ decl: Decl, isImported: Bool = false, ctx: inout EmitContext) -> String {
        switch decl {
            case .function(let fn):
                guard fn.genericParams.isEmpty, let sig = ctx.checked.functionTypes[fn.name] else { return "" }
                if fn.isNative, fn.nativeABI == "intrinsic" { return "" }
                return fn.isNative
                    ? emitExternalDeclaration(
                        name: fn.name,
                        sig: sig,
                        isNative: fn.nativeABI != "al",
                        isWeak: ctx.weakNativeFns.contains(fn.name)
                    )
                    : emitFunction(
                        fn,
                        symbolName: (ctx.forTestRunner && fn.name == "main") ? "__al_user_main" : fn.name,
                        enclosingType: nil,
                        sig: sig,
                        isImported: isImported,
                        ctx: &ctx
                    ) + "\n"
            case .structDecl(let s):
                guard s.genericParams.isEmpty else {
                    guard !Checker.requiresSpecialization(s) else { return "" }
                    let typeOnly = s.methods.filter { m in
                        !m.params.contains { $0.name == "self" }
                            && isNonGenericSignature(m, genericParams: s.genericParams)
                    }
                    return emitTypeMethods(typeOnly, typeName: s.name, isImported: isImported, ctx: &ctx)
                }
                return emitTypeMethods(s.methods, typeName: s.name, isImported: isImported, ctx: &ctx)
            case .enumDecl(let e):
                return emitTypeMethods(e.methods, typeName: e.name, isImported: isImported, ctx: &ctx)
            case .actorDecl(let a):
                return emitTypeMethods(a.methods, typeName: a.name, isImported: isImported, ctx: &ctx)
            case .extendDecl(let ext):
                guard ext.genericParams.isEmpty && ext.whereConstraints.isEmpty else { return "" }
                return emitTypeMethods(ext.methods, typeName: ext.targetTypeName, isImported: isImported, ctx: &ctx)
            case .testDecl(let test): return emitTestFunctions(test, ctx: &ctx)
            case .suiteDecl(let suite):
                return suite.tests.reduce(into: "") { acc, test in acc += emitTestFunctions(test, ctx: &ctx) }
            default:
                return ""
        }
    }

    static func emitTypeMethods(
        _ methods: [FunctionDecl],
        typeName: String,
        isImported: Bool = false,
        ctx: inout EmitContext
    ) -> String {
        var out = ""
        let concrete =
            isConcreteStruct(typeName, layouts: ctx.checked.structLayouts) || ctx.checked.enumLayouts[typeName] != nil
        for m in methods where m.genericParams.isEmpty && !(m.isNative && m.nativeABI == "intrinsic") {
            let hasSelf = m.params.contains { $0.name == "self" }
            if hasSelf && !concrete { continue }
            let q = "\(typeName).\(m.name)"
            if let sig = ctx.checked.functionTypes[q] {
                out += emitFunction(
                    m,
                    symbolName: mangleSymbol(q),
                    enclosingType: typeName,
                    sig: sig,
                    isImported: isImported,
                    ctx: &ctx
                )
                out += "\n"
            }
        }
        return out
    }
}

extension LLVMEmitter {
    static func llvmLinkagePrefix(
        for fn: FunctionDecl,
        spec: FunctionEmitSpec,
        platform: TargetPlatform
    ) -> String {
        if spec.forceInternalLinkage || fn.visibility == .private { return "internal " }
        if spec.isLinkOnceODR { return "weak_odr " }
        return platform == .linuxX86_64 ? "dso_local " : ""
    }

    static func mangleSymbol(_ qualified: String) -> String {
        qualified.replacing(".", with: "__")
    }

    private static func isScalarStruct(_ ty: AlType, layouts: [String: StructLayout]) -> Bool {
        let name: String
        switch ty.unwrappedSecret {
            case .structType(let n), .linear(let n): name = n
            default: return false
        }
        guard let layout = layouts[name], !layout.fields.isEmpty else { return false }
        return layout.fields.allSatisfy { f in
            f.type.portableBitWidth != nil || f.type.unwrappedSecret == .bool
        }
    }

    static func isFormallyVerifiableSignature(_ sig: FunctionSignature, layouts: [String: StructLayout]) -> Bool {
        for ty in sig.params {
            let ok: Bool =
                switch ty.unwrappedSecret {
                    case .span(let elem): elem.portableBitWidth != nil
                    case .bool: true
                    default: ty.portableBitWidth != nil || isScalarStruct(ty, layouts: layouts)
                }
            if !ok { return false }
        }
        return sig.returnType.portableBitWidth != nil || sig.returnType.unwrappedSecret == .bool
            || sig.returnType == .void || isScalarStruct(sig.returnType, layouts: layouts)
    }

    static func emitExternalDeclaration(
        name: String,
        sig: FunctionSignature,
        isNative: Bool,
        isWeak: Bool = false
    ) -> String {
        let linkage = isWeak ? "extern_weak " : ""
        if isNative, name == "open" {
            return "declare \(linkage)i32 @open(ptr, i32, ...)\n"
        }
        var params: [String] = []
        for (idx, ty) in sig.params.enumerated() {
            let isMut = idx < sig.paramModes.count && sig.paramModes[idx] == .mut
            if case .span = ty.unwrappedSecret {
                params.append("ptr")
                if !isNative { params.append("i64") }
            } else if isMut {
                params.append("ptr")
            } else {
                params.append(llvmType(ty))
            }
        }
        let retAttr = sig.returnType.unwrappedSecret == .bool ? "zeroext " : ""
        return
            "declare \(linkage)\(retAttr)\(llvmReturnType(sig.returnType)) @\(mangleSymbol(name))(\(params.joined(separator: ", ")))\n"
    }

    struct FunctionEmitSpec {
        let symbolName: String
        let enclosingType: String?
        let sig: FunctionSignature
        let forceSchemaSafe: Bool
        let forceInternalLinkage: Bool
        var isLinkOnceODR: Bool = false
        var omitDitGuards: Bool = false
    }

    static func emitFunction(
        _ fn: FunctionDecl,
        symbolName: String?,
        enclosingType: String?,
        sig: FunctionSignature,
        isImported: Bool = false,
        ctx: inout EmitContext
    ) -> String {
        let qualifiedName = enclosingType.map { "\($0).\(fn.name)" } ?? fn.name
        let llvmSym = symbolName ?? fn.name
        if let variants = ctx.schemaVariants[qualifiedName], !variants.isEmpty {
            return emitSchemaFunctionFamily(
                original: fn,
                variants: variants,
                symbolName: llvmSym,
                enclosingType: enclosingType,
                sig: sig,
                ctx: &ctx
            )
        }
        var out = emitFunctionBodyCore(
            fn,
            spec: FunctionEmitSpec(
                symbolName: llvmSym,
                enclosingType: enclosingType,
                sig: sig,
                forceSchemaSafe: false,
                forceInternalLinkage: false,
                isLinkOnceODR: isImported
            ),
            ctx: &ctx
        )
        if ctx.ctFunctions.contains(qualifiedName) {
            out += "\n"
            out += emitFunctionBodyCore(
                fn,
                spec: FunctionEmitSpec(
                    symbolName: "\(llvmSym)__al_ct_inner",
                    enclosingType: enclosingType,
                    sig: sig,
                    forceSchemaSafe: false,
                    forceInternalLinkage: true,
                    omitDitGuards: true
                ),
                ctx: &ctx
            )
        }
        return out
    }

    static func emitFunctionBodyCore(
        _ fn: FunctionDecl,
        spec: FunctionEmitSpec,
        ctx: inout EmitContext
    ) -> String {
        let sig = spec.sig
        let layouts = ctx.checked.structLayouts
        let enums = ctx.checked.enumLayouts
        var (ir, dbgTag) = makeFunctionIRBuilder(fn: fn, spec: spec, ctx: &ctx)
        let llvmSym = spec.symbolName
        let qualifiedName = spec.enclosingType.map { "\($0).\(fn.name)" } ?? fn.name
        let fnMayCapture = ctx.mayCapturePointerParams.contains(qualifiedName)
        let paramDecls = bindFunctionParams(
            fn: fn,
            sig: sig,
            layouts: layouts,
            enums: enums,
            mayCapturePointers: fnMayCapture,
            into: &ir
        )
        emitFunctionPrologueGuards(fn, into: &ir)
        emitVerifiedRequiresAssumes(fn, moduleAllowsAssumes: ctx.allowVerifiedAssumes, into: &ir)

        let retTy: String =
            if let thrownTy = sig.thrownType {
                throwingReturnIRType(
                    returnType: sig.returnType,
                    thrownType: thrownTy,
                    layouts: layouts,
                    enumLayouts: enums
                )
            } else {
                llvmReturnType(sig.returnType, layouts: layouts, enumLayouts: enums)
            }
        let retAttrs: String
        if sig.isThrows {
            retAttrs = ""
        } else if spec.forceSchemaSafe || ir.emitRuntimeChecks {
            retAttrs = sig.returnType.unwrappedSecret == .bool ? "noundef zeroext " : ""
        } else {
            retAttrs = returnAttributes(for: fn, returnType: sig.returnType, policy: ctx.checked.module.policy)
        }
        let linkage = llvmLinkagePrefix(for: fn, spec: spec, platform: ctx.platform)
        let fnAttrs =
            spec.forceSchemaSafe
            ? (ctx.sanitizeThread ? "nounwind noinline sanitize_thread" : "nounwind noinline")
            : functionAttributes(
                for: fn,
                sig: sig,
                emitRuntimeChecks: ir.emitRuntimeChecks,
                isImpure: ctx.impureFunctions.contains(qualifiedName),
                layouts: layouts,
                enumLayouts: enums,
                sanitizeThread: ctx.sanitizeThread
            )
        var out =
            "define \(linkage)\(retAttrs)\(retTy) @\(llvmSym)(\(paramDecls.joined(separator: ", "))) local_unnamed_addr \(fnAttrs)\(dbgTag) {\n"
        out += "__al_entry:\n"

        let resultVal = emitBlock(fn.body, targetType: sig.returnType, scoped: false, into: &ir)
        if !ir.terminated {
            if sig.returnType == .void {
                emitReturnSuccess(value: nil, into: &ir)
            } else {
                let coerced = coerceValue(
                    resultVal,
                    from: inferTrailingType(fn.body, ir: ir, fallback: sig.returnType),
                    to: sig.returnType,
                    into: &ir
                )
                emitReturnSuccess(value: coerced, into: &ir)
            }
        }
        ctx.pool = ir.stringPool
        ctx.runtime = ir.runtime
        if !ir.entryAllocas.isEmpty {
            out += ir.entryAllocas.joined(separator: "\n") + "\n"
        }
        out += ir.lines.joined(separator: "\n") + "\n}\n"
        return out
    }
}
