public import AlCheck
public import AlIR
internal import AlParse

/// Target Apple OS platform for Metal AIR emission and `metal`/`metal-tt` compilation.
public enum MetalPlatform: String, Sendable, Equatable, Hashable {
    case macOS
    case iOS

    public var airTripleOS: String {
        switch self {
            case .macOS: return "macosx"
            case .iOS: return "ios"
        }
    }

    public var sdkName: String {
        switch self {
            case .macOS: return "macosx"
            case .iOS: return "iphoneos"
        }
    }

    public var metalTTPlatform: String {
        switch self {
            case .macOS: return "macos"
            case .iOS: return "ios"
        }
    }

    public var defaultAGX2Arch: String {
        switch self {
            case .macOS: return "applegpu_g14s"
            case .iOS: return "applegpu_g15p"
        }
    }

    public var defaultAGX3Arch: String {
        switch self {
            case .macOS: return "applegpu_g15g"
            case .iOS: return "applegpu_g16p"
        }
    }
}

/// Emits Apple Intermediate Representation (`air64_v29-apple-{macosx,ios}27.2.0` textual LLVM IR)
/// directly from `target(metal)` / `target(agx2)` / `target(agx3)` `al` functions — zero MSL strings.
///
/// The emitted textual `.ll` compiles directly through `xcrun metal -c` -> `xcrun metallib`
/// (portable across M1–M5+ & iOS) and `xcrun metal-tt -arch applegpu_<part>` (AGX2/AGX3).
public enum MetalAIREmitter {
    public struct EmittedModule: Sendable, Equatable {
        public let airIR: String
        public let kernelNames: [String]
    }

    struct AIRParam {
        enum Kind {
            case deviceBuffer(elemType: AlType, writable: Bool, index: Int)
            case constantScalar(scalarType: AlType, index: Int)
            case threadPositionInGrid
            case threadPositionInThreadgroup
            case threadgroupPositionInGrid
            case threadIndexInSimdgroup
        }

        let name: String
        let kind: Kind
        let alType: AlType
    }

    struct AIRBuilder {
        var lines: [String] = []
        var allocas: [String] = []
        var locals: [String: (irName: String, type: AlType, isPtr: Bool)] = [:]
        var buffers: [String: (irName: String, elemType: AlType)] = [:]
        var intrinsics: Set<String> = []
        var nextReg: Int = 0
        var nextLabel: Int = 0
        var terminated: Bool = false

        mutating func fresh(_ prefix: String = "v") -> String {
            nextReg += 1
            return "%\(prefix)\(nextReg)"
        }

        mutating func freshLabel(_ prefix: String) -> String {
            nextLabel += 1
            return "\(prefix)_\(nextLabel)"
        }

        mutating func emit(_ line: String) {
            guard !terminated else { return }
            lines.append("  \(line)")
        }

        mutating func emitAlloca(_ name: String, irType: String) {
            allocas.append("  \(name) = alloca \(irType)")
        }
    }

    /// Emits Apple AIR LLVM IR for every `target(metal)` / `target(agx2)` / `target(agx3)` function
    /// (or all eligible public functions when `includeUntagged == true`). When `irModule` is supplied,
    /// `FormalSAT`-proven `AlIR` parameter facts (`nonNull`, `noAlias`, `aligned`) are emitted directly
    /// onto AIR buffer parameter attributes.
    public static func emit(
        _ checked: CheckedModule,
        irModule: AlIRModule? = nil,
        platform: MetalPlatform = .macOS,
        deploymentOSVersion: (major: Int, minor: Int) = (27, 2),
        includeUntagged: Bool = false
    ) throws(MetalEmitError) -> EmittedModule {
        let kernels = collectMetalKernels(from: checked, includeUntagged: includeUntagged)
        guard !kernels.isEmpty else {
            throw MetalEmitError(
                "no target(metal)/target(agx2)/target(agx3) functions found in module '\(checked.module.name)'"
            )
        }

        let irFnsByName: [String: AlIRFunction] =
            irModule.map { Dictionary(uniqueKeysWithValues: $0.functions.map { ($0.name, $0) }) } ?? [:]

        var fnBodies: [String] = []
        var kernelMDEntries: [(sig: String, name: String, params: [AIRParam])] = []
        var usedIntrinsics: Set<String> = []

        for (symName, fn, sig) in kernels {
            let params = try classifyParams(fn: fn, sig: sig)
            let irProofs =
                irFnsByName[fn.name]
                .map {
                    Dictionary(uniqueKeysWithValues: $0.params.map { ($0.name, $0.proofs) })
                } ?? [:]
            var builder = AIRBuilder()
            let (paramDecls, fnSigTypes) = bindParams(params, proofsByParam: irProofs, into: &builder)
            emitBlock(fn.body, into: &builder)
            if !builder.terminated { builder.emit("ret void") }
            usedIntrinsics.formUnion(builder.intrinsics)

            var bodyLines = builder.allocas
            bodyLines.append(contentsOf: builder.lines)
            let defLine =
                "define void @\(symName)(\(paramDecls.joined(separator: ", "))) local_unnamed_addr #0 {\n"
                + "entry:\n"
                + bodyLines.joined(separator: "\n")
                + "\n}\n"
            fnBodies.append(defLine)
            kernelMDEntries.append(("void (\(fnSigTypes.joined(separator: ", ")))*", symName, params))
        }

        let ir = assembleAIRModule(
            moduleName: checked.module.name.joined(separator: "."),
            platform: platform,
            osVersion: deploymentOSVersion,
            fnBodies: fnBodies,
            kernelEntries: kernelMDEntries,
            intrinsics: usedIntrinsics
        )
        return EmittedModule(airIR: ir, kernelNames: kernelMDEntries.map(\.name))
    }

    private static func collectMetalKernels(
        from checked: CheckedModule,
        includeUntagged: Bool
    ) -> [(String, FunctionDecl, FunctionSignature)] {
        let start = checked.module.localDeclStartIndex
        var out: [(String, FunctionDecl, FunctionSignature)] = []
        for decl in checked.module.declarations.dropFirst(start) {
            switch decl {
                case .function(let fn) where !fn.isNative && fn.genericParams.isEmpty:
                    if isGPUKernelTarget(fn.target, includeUntagged: includeUntagged),
                        let sig = checked.functionTypes[fn.name]
                    {
                        out.append((fn.name, fn, sig))
                    }
                case .structDecl(let sd) where sd.genericParams.isEmpty:
                    for m in sd.methods where !m.isNative && m.genericParams.isEmpty {
                        if isGPUKernelTarget(m.target, includeUntagged: includeUntagged),
                            let sig = checked.functionTypes["\(sd.name).\(m.name)"]
                        {
                            out.append(("\(sd.name)__\(m.name)", m, sig))
                        }
                    }
                default:
                    continue
            }
        }
        return out
    }

    private static func isGPUKernelTarget(_ target: TargetArch?, includeUntagged: Bool) -> Bool {
        switch target {
            case .metal, .agx2, .agx3: return true
            case nil: return includeUntagged
            default: return false
        }
    }

    private static func classifyParams(
        fn: FunctionDecl,
        sig: FunctionSignature
    ) throws(MetalEmitError) -> [AIRParam] {
        var params: [AIRParam] = []
        var nextBufIdx = 0
        for (p, ty) in zip(fn.params, sig.params) {
            if case .span(let elem) = ty.unwrappedSecret {
                guard airScalarType(elem) != nil else {
                    throw MetalEmitError("unsupported Metal AIR buffer element type in parameter '\(p.name)'")
                }
                params.append(
                    AIRParam(
                        name: p.name,
                        kind: .deviceBuffer(elemType: elem, writable: p.mode == .mut, index: nextBufIdx),
                        alType: ty
                    )
                )
                nextBufIdx += 1
            } else if let builtin = threadBuiltinKind(paramName: p.name, type: ty) {
                params.append(AIRParam(name: p.name, kind: builtin, alType: .u32))
            } else if airScalarType(ty) != nil {
                params.append(
                    AIRParam(
                        name: p.name,
                        kind: .constantScalar(scalarType: ty, index: nextBufIdx),
                        alType: ty
                    )
                )
                nextBufIdx += 1
            } else {
                throw MetalEmitError("unsupported Metal AIR parameter type for '\(p.name)'")
            }
        }
        return params
    }

    private static func threadBuiltinKind(paramName: String, type: AlType) -> AIRParam.Kind? {
        guard type.unwrappedSecret == .u32 || type.unwrappedSecret == .usize else { return nil }
        switch paramName {
            case "gid": return .threadPositionInGrid
            case "tid": return .threadPositionInThreadgroup
            case "tgid": return .threadgroupPositionInGrid
            case "lane", "simd_lane": return .threadIndexInSimdgroup
            default: return nil
        }
    }

    private static func bindParams(
        _ params: [AIRParam],
        proofsByParam: [String: Set<ProofFact>],
        into b: inout AIRBuilder
    ) -> (decls: [String], sigTypes: [String]) {
        var decls: [String] = []
        var sigTypes: [String] = []
        for (idx, p) in params.enumerated() {
            let argReg = "%p\(idx)"
            let proofs = proofsByParam[p.name] ?? []
            switch p.kind {
                case .deviceBuffer(let elem, let writable, _):
                    let elemIR = airScalarType(elem) ?? "float"
                    let ptrTy = "\(elemIR) addrspace(1)*"
                    let rwAttr = writable ? "writeonly" : "readonly"
                    var extra: [String] = []
                    if proofs.contains(.noAlias) { extra.append("noalias") }
                    if proofs.contains(.nonNull) { extra.append("nonnull") }
                    for f in proofs {
                        if case .aligned(let bytes) = f, bytes >= 4 {
                            extra.append("align \(bytes)")
                            break
                        }
                    }
                    let extraStr = extra.isEmpty ? "" : " " + extra.joined(separator: " ")
                    decls.append("\(ptrTy)\(extraStr) nocapture noundef \(rwAttr) \"air-buffer-no-alias\" \(argReg)")
                    sigTypes.append(ptrTy)
                    b.buffers[p.name] = (argReg, elem)
                case .constantScalar(let scalarTy, _):
                    let scIR = airScalarType(scalarTy) ?? "float"
                    let align = airByteSize(scalarTy)
                    let ptrTy = "\(scIR) addrspace(2)*"
                    decls.append(
                        "\(ptrTy) nocapture noundef readonly align \(align) dereferenceable(\(align)) \"air-buffer-no-alias\" \(argReg)"
                    )
                    sigTypes.append(ptrTy)
                    let loaded = b.fresh("c_\(p.name)")
                    b.emit("\(loaded) = load \(scIR), \(ptrTy) \(argReg), align \(align)")
                    b.locals[p.name] = (loaded, scalarTy, false)
                case .threadPositionInGrid, .threadPositionInThreadgroup,
                    .threadgroupPositionInGrid, .threadIndexInSimdgroup:
                    decls.append("i32 noundef \(argReg)")
                    sigTypes.append("i32")
                    b.locals[p.name] = (argReg, .u32, false)
            }
        }
        return (decls, sigTypes)
    }
}

extension MetalAIREmitter {
    private static func assembleAIRModule(
        moduleName: String,
        platform: MetalPlatform,
        osVersion: (major: Int, minor: Int),
        fnBodies: [String],
        kernelEntries: [(sig: String, name: String, params: [AIRParam])],
        intrinsics: Set<String>
    ) -> String {
        var out = """
            ; ModuleID = '\(moduleName)'
            target datalayout = "e-p:64:64:64-i1:8:8-i8:8:8-i16:16:16-i32:32:32-i64:64:64-f32:32:32-f64:64:64-v16:16:16-v24:32:32-v32:32:32-v48:64:64-v64:64:64-v96:128:128-v128:128:128-v192:256:256-v256:256:256-v512:512:512-v1024:1024:1024-n8:16:32"
            target triple = "air64_v29-apple-\(platform.airTripleOS)\(osVersion.major).\(osVersion.minor).0"

            """
        out += fnBodies.joined(separator: "\n")
        for intr in intrinsics.sorted() {
            if let decl = intrinsicDeclaration(for: intr) { out += "\n\(decl)\n" }
        }
        out += """

            attributes #0 = { convergent mustprogress nounwind willreturn "approx-func-fp-math"="true" "frame-pointer"="all" "min-legal-vector-width"="0" "no-builtins" "no-infs-fp-math"="true" "no-nans-fp-math"="true" "no-signed-zeros-fp-math"="true" "no-trapping-math"="true" "unsafe-fp-math"="true" }
            attributes #1 = { mustprogress nofree nosync nounwind readnone willreturn }
            attributes #2 = { convergent mustprogress nounwind willreturn }

            """
        out += emitAIRMetadata(osVersion: osVersion, kernelEntries: kernelEntries)
        return out
    }

    private static func intrinsicDeclaration(for name: String) -> String? {
        switch name {
            case "air.fma.f32": return "declare float @air.fma.f32(float, float, float) local_unnamed_addr #1"
            case "air.simd_sum.f32": return "declare float @air.simd_sum.f32(float) local_unnamed_addr #2"
            case "air.simd_min.f32": return "declare float @air.simd_min.f32(float) local_unnamed_addr #2"
            case "air.simd_max.f32": return "declare float @air.simd_max.f32(float) local_unnamed_addr #2"
            case "air.wg.barrier": return "declare void @air.wg.barrier(i32, i32, i32) local_unnamed_addr #2"
            default: return nil
        }
    }

    private static func emitAIRMetadata(
        osVersion: (major: Int, minor: Int),
        kernelEntries: [(sig: String, name: String, params: [AIRParam])]
    ) -> String {
        var nextID = 20
        var kernelRefs: [String] = []
        var mdLines: [String] = []

        for entry in kernelEntries {
            let kID = nextID
            let emptyID = nextID + 1
            let argsListID = nextID + 2
            nextID += 3
            var argIDs: [String] = []
            for (idx, p) in entry.params.enumerated() {
                let aID = nextID
                nextID += 1
                argIDs.append("!\(aID)")
                mdLines.append("!\(aID) = \(airArgMetadata(index: idx, param: p))")
            }
            mdLines.append("!\(kID) = !{\(entry.sig) @\(entry.name), !\(emptyID), !\(argsListID)}")
            mdLines.append("!\(emptyID) = !{}")
            mdLines.append("!\(argsListID) = !{\(argIDs.joined(separator: ", "))}")
            kernelRefs.append("!\(kID)")
        }

        return """
            !llvm.module.flags = !{!0, !1, !2, !3, !4, !5, !6, !7, !8}
            !air.kernel = !{\(kernelRefs.joined(separator: ", "))}
            !air.compile_options = !{!9, !10}
            !air.version = !{!11}
            !air.language_version = !{!12}

            !0 = !{i32 2, !"SDK Version", [2 x i32] [i32 \(osVersion.major), i32 \(osVersion.minor)]}
            !1 = !{i32 1, !"wchar_size", i32 4}
            !2 = !{i32 7, !"frame-pointer", i32 2}
            !3 = !{i32 7, !"air.max_device_buffers", i32 31}
            !4 = !{i32 7, !"air.max_constant_buffers", i32 31}
            !5 = !{i32 7, !"air.max_threadgroup_buffers", i32 31}
            !6 = !{i32 7, !"air.max_textures", i32 128}
            !7 = !{i32 7, !"air.max_read_write_textures", i32 8}
            !8 = !{i32 7, !"air.max_samplers", i32 16}
            !9 = !{!"air.compile.denorms_disable"}
            !10 = !{!"air.compile.fast_math_enable"}
            !11 = !{i32 2, i32 9, i32 0}
            !12 = !{!"Metal", i32 4, i32 0, i32 0}
            \(mdLines.joined(separator: "\n"))
            """
    }

    private static func airArgMetadata(index: Int, param: AIRParam) -> String {
        switch param.kind {
            case .deviceBuffer(let elem, let writable, let loc):
                let rw = writable ? "air.read_write" : "air.read"
                let sz = airByteSize(elem)
                let tn = airMetalTypeName(elem)
                return
                    "!{i32 \(index), !\"air.buffer\", !\"air.location_index\", i32 \(loc), i32 1, !\"\(rw)\", !\"air.address_space\", i32 1, !\"air.arg_type_size\", i32 \(sz), !\"air.arg_type_align_size\", i32 \(sz), !\"air.arg_type_name\", !\"\(tn)\", !\"air.arg_name\", !\"\(param.name)\"}"
            case .constantScalar(let scalarTy, let loc):
                let sz = airByteSize(scalarTy)
                let tn = airMetalTypeName(scalarTy)
                return
                    "!{i32 \(index), !\"air.buffer\", !\"air.buffer_size\", i32 \(sz), !\"air.location_index\", i32 \(loc), i32 1, !\"air.read\", !\"air.address_space\", i32 2, !\"air.arg_type_size\", i32 \(sz), !\"air.arg_type_align_size\", i32 \(sz), !\"air.arg_type_name\", !\"\(tn)\", !\"air.arg_name\", !\"\(param.name)\"}"
            case .threadPositionInGrid:
                return
                    "!{i32 \(index), !\"air.thread_position_in_grid\", !\"air.arg_type_name\", !\"uint\", !\"air.arg_name\", !\"\(param.name)\"}"
            case .threadPositionInThreadgroup:
                return
                    "!{i32 \(index), !\"air.thread_position_in_threadgroup\", !\"air.arg_type_name\", !\"uint\", !\"air.arg_name\", !\"\(param.name)\"}"
            case .threadgroupPositionInGrid:
                return
                    "!{i32 \(index), !\"air.threadgroup_position_in_grid\", !\"air.arg_type_name\", !\"uint\", !\"air.arg_name\", !\"\(param.name)\"}"
            case .threadIndexInSimdgroup:
                return
                    "!{i32 \(index), !\"air.thread_index_in_simdgroup\", !\"air.arg_type_name\", !\"uint\", !\"air.arg_name\", !\"\(param.name)\"}"
        }
    }

    static func airScalarType(_ ty: AlType) -> String? {
        switch ty.unwrappedSecret {
            case .bool: return "i1"
            case .u8: return "i8"
            case .u16: return "i16"
            case .u32, .i32: return "i32"
            case .u64, .i64, .usize: return "i64"
            case .f32: return "float"
            case .f64: return "double"
            default: return nil
        }
    }

    static func airByteSize(_ ty: AlType) -> Int {
        switch ty.unwrappedSecret {
            case .bool, .u8: return 1
            case .u16: return 2
            case .u32, .i32, .f32: return 4
            case .u64, .i64, .usize, .f64: return 8
            default: return 4
        }
    }

    static func airMetalTypeName(_ ty: AlType) -> String {
        switch ty.unwrappedSecret {
            case .bool: return "bool"
            case .u8: return "uchar"
            case .u16: return "ushort"
            case .u32: return "uint"
            case .i32: return "int"
            case .u64, .usize: return "ulong"
            case .i64: return "long"
            case .f32: return "float"
            case .f64: return "double"
            default: return "uint"
        }
    }
}
