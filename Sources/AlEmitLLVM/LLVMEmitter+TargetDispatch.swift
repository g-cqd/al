internal import AlCheck
internal import AlParse
internal import Foundation

/// Multi-target runtime dispatch emitter (`t255`):
/// When a module declares a verified `target(scalar)` reference alongside one or more hardware
/// specializations (`target(neon)`, `target(avx2)`, `target(avx512)`), emits a clean dispatcher
/// symbol `@<baseName>` that selects the fastest supported implementation for `platform`:
/// - `darwinArm64` / `iosArm64`: direct call to `@<baseName>__target_neon` (NEON is mandatory on ARM64).
/// - `linuxX86_64`: cached runtime CPUID feature probe (`__al_has_avx2` / `__al_has_avx512`) so
///   older x86-64 CPUs seamlessly execute `@<baseName>__target_scalar` instead of crashing with `SIGILL`!
extension LLVMEmitter {
    static func emitTargetDispatchers(ctx: inout EmitContext) -> String {
        var groups: [String: [TargetArch: FunctionDecl]] = [:]
        var sigMap: [String: FunctionSignature] = [:]
        for decl in ctx.checked.module.declarations {
            if case .function(let fn) = decl, fn.genericParams.isEmpty, !fn.isNative, let arch = fn.target,
                let range = fn.name.range(of: "__target_")
            {
                let base = String(fn.name[..<range.lowerBound])
                groups[base, default: [:]][arch] = fn
                if let sig = ctx.checked.functionTypes[fn.name] {
                    sigMap[fn.name] = sig
                }
            } else if case .structDecl(let sd) = decl, sd.genericParams.isEmpty {
                for m in sd.methods where m.genericParams.isEmpty && !m.isNative {
                    guard let arch = m.target, let range = m.name.range(of: "__target_") else { continue }
                    let base = "\(sd.name)__\(String(m.name[..<range.lowerBound]))"
                    let qual = "\(sd.name).\(m.name)"
                    var renamed = m
                    // Reuse m's body/params with mangled LLVM symbol name `<Struct>__<m.name>`.
                    renamed = FunctionDecl(
                        visibility: m.visibility,
                        isNative: m.isNative,
                        nativeABI: m.nativeABI,
                        isAsync: m.isAsync,
                        isThrows: m.isThrows,
                        thrownType: m.thrownType,
                        isolation: m.isolation,
                        target: m.target,
                        name: "\(sd.name)__\(m.name)",
                        genericParams: m.genericParams,
                        params: m.params,
                        returnType: m.returnType,
                        spec: m.spec,
                        body: m.body,
                        isStatic: m.isStatic,
                        attributes: m.attributes
                    )
                    groups[base, default: [:]][arch] = renamed
                    if let sig = ctx.checked.functionTypes[qual] {
                        sigMap[renamed.name] = sig
                    }
                }
            }
        }
        var out = ""
        for base in groups.keys.sorted() {
            guard let variants = groups[base], let scalar = variants[.scalar],
                let sig = sigMap[scalar.name]
            else { continue }
            out += emitSingleDispatcher(base: base, scalar: scalar, variants: variants, sig: sig, ctx: &ctx)
        }
        return out
    }

    private struct DispatchCallSig {
        let base: String
        let retIR: String
        let paramsStr: String
        let argsStr: String
    }

    private static func emitSingleDispatcher(
        base: String,
        scalar: FunctionDecl,
        variants: [TargetArch: FunctionDecl],
        sig: FunctionSignature,
        ctx: inout EmitContext
    ) -> String {
        let retIR = llvmReturnType(
            sig.returnType,
            layouts: ctx.checked.structLayouts,
            enumLayouts: ctx.checked.enumLayouts
        )
        var paramDecls: [String] = []
        var callArgs: [String] = []
        for (p, ty) in zip(scalar.params, sig.params) {
            if p.isGhost { continue }
            if p.name == "self" {
                paramDecls.append("ptr %self")
                callArgs.append("ptr %self")
            } else if case .span = ty.unwrappedSecret {
                let (pName, lName) = ("%\(p.name).ptr", "%\(p.name).count")
                paramDecls.append("ptr \(pName)")
                paramDecls.append("\(LLVMEmitter.usizeIR) \(lName)")
                callArgs.append("ptr \(pName)")
                callArgs.append("\(LLVMEmitter.usizeIR) \(lName)")
            } else if p.mode == .mut {
                paramDecls.append("ptr %\(p.name)")
                callArgs.append("ptr %\(p.name)")
            } else {
                let tyIR = llvmType(ty, layouts: ctx.checked.structLayouts, enumLayouts: ctx.checked.enumLayouts)
                paramDecls.append("\(tyIR) %\(p.name)")
                callArgs.append("\(tyIR) %\(p.name)")
            }
        }
        let callSig = DispatchCallSig(
            base: base,
            retIR: retIR,
            paramsStr: paramDecls.joined(separator: ", "),
            argsStr: callArgs.joined(separator: ", ")
        )
        switch ctx.platform {
            case .darwinArm64, .iosArm64, .iosArm64Simulator, .linuxArm64:
                return emitDirectTailDispatch(callSig, callee: variants[.neon]?.name ?? scalar.name)
            case .linuxX86_64:
                return emitX86CpuidDispatcher(callSig, scalar: scalar, variants: variants)
            case .wasm32:
                return emitDirectTailDispatch(callSig, callee: scalar.name)
        }
    }

    private static func emitDirectTailDispatch(_ sig: DispatchCallSig, callee: String) -> String {
        let retPrefix = sig.retIR == "void" ? "" : "%res = "
        let retStmt = sig.retIR == "void" ? "ret void" : "ret \(sig.retIR) %res"
        return """
            define \(sig.retIR) @\(sig.base)(\(sig.paramsStr)) local_unnamed_addr nounwind {
            entry:
              \(retPrefix)tail call \(sig.retIR) @\(callee)(\(sig.argsStr))
              \(retStmt)
            }

            """
    }

    private static func emitX86CpuidDispatcher(
        _ sig: DispatchCallSig,
        scalar: FunctionDecl,
        variants: [TargetArch: FunctionDecl]
    ) -> String {
        let cpuidAsm =
            "\"cpuid\", \"={ax},={bx},={cx},={dx},{ax},{cx},~{dirflag},~{fpsr},~{flags}\"(i32 7, i32 0)"
        let scRet = sig.retIR == "void" ? "" : "%r_sc = "
        let scRetStmt = sig.retIR == "void" ? "ret void" : "ret \(sig.retIR) %r_sc"
        if let avx512 = variants[.avx512] {
            let avx512Ret = sig.retIR == "void" ? "" : "%r_avx512 = "
            let avx512RetStmt = sig.retIR == "void" ? "ret void" : "ret \(sig.retIR) %r_avx512"
            if let avx2 = variants[.avx2] {
                let avx2Ret = sig.retIR == "void" ? "" : "%r_avx2 = "
                let avx2RetStmt = sig.retIR == "void" ? "ret void" : "ret \(sig.retIR) %r_avx2"
                return """
                    define \(sig.retIR) @\(sig.base)(\(sig.paramsStr)) local_unnamed_addr nounwind {
                    entry:
                      %cpuid = call { i32, i32, i32, i32 } asm \(cpuidAsm)
                      %ebx = extractvalue { i32, i32, i32, i32 } %cpuid, 1
                      %avx512_bit = and i32 %ebx, 65536
                      %has_avx512 = icmp ne i32 %avx512_bit, 0
                      br i1 %has_avx512, label %use_avx512, label %check_avx2
                    use_avx512:
                      \(avx512Ret)tail call \(sig.retIR) @\(avx512.name)(\(sig.argsStr))
                      \(avx512RetStmt)
                    check_avx2:
                      %avx2_bit = and i32 %ebx, 32
                      %has_avx2 = icmp ne i32 %avx2_bit, 0
                      br i1 %has_avx2, label %use_avx2, label %use_scalar
                    use_avx2:
                      \(avx2Ret)tail call \(sig.retIR) @\(avx2.name)(\(sig.argsStr))
                      \(avx2RetStmt)
                    use_scalar:
                      \(scRet)tail call \(sig.retIR) @\(scalar.name)(\(sig.argsStr))
                      \(scRetStmt)
                    }

                    """
            }
            return """
                define \(sig.retIR) @\(sig.base)(\(sig.paramsStr)) local_unnamed_addr nounwind {
                entry:
                  %cpuid = call { i32, i32, i32, i32 } asm \(cpuidAsm)
                  %ebx = extractvalue { i32, i32, i32, i32 } %cpuid, 1
                  %avx512_bit = and i32 %ebx, 65536
                  %has_avx512 = icmp ne i32 %avx512_bit, 0
                  br i1 %has_avx512, label %use_avx512, label %use_scalar
                use_avx512:
                  \(avx512Ret)tail call \(sig.retIR) @\(avx512.name)(\(sig.argsStr))
                  \(avx512RetStmt)
                use_scalar:
                  \(scRet)tail call \(sig.retIR) @\(scalar.name)(\(sig.argsStr))
                  \(scRetStmt)
                }

                """
        }
        if let avx2 = variants[.avx2] {
            let avx2Ret = sig.retIR == "void" ? "" : "%r_avx2 = "
            let avx2RetStmt = sig.retIR == "void" ? "ret void" : "ret \(sig.retIR) %r_avx2"
            return """
                define \(sig.retIR) @\(sig.base)(\(sig.paramsStr)) local_unnamed_addr nounwind {
                entry:
                  %cpuid = call { i32, i32, i32, i32 } asm \(cpuidAsm)
                  %ebx = extractvalue { i32, i32, i32, i32 } %cpuid, 1
                  %avx2_bit = and i32 %ebx, 32
                  %has_avx2 = icmp ne i32 %avx2_bit, 0
                  br i1 %has_avx2, label %use_avx2, label %use_scalar
                use_avx2:
                  \(avx2Ret)tail call \(sig.retIR) @\(avx2.name)(\(sig.argsStr))
                  \(avx2RetStmt)
                use_scalar:
                  \(scRet)tail call \(sig.retIR) @\(scalar.name)(\(sig.argsStr))
                  \(scRetStmt)
                }

                """
        }
        return emitDirectTailDispatch(sig, callee: scalar.name)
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
                        isWeak: ctx.weakNativeFns.contains(fn.name),
                        platform: ctx.platform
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
                    return emitTypeMethods(
                        typeOnly,
                        typeName: s.name,
                        ownerIsPublic: s.isPublic,
                        isImported: isImported,
                        ctx: &ctx
                    )
                }
                return emitTypeMethods(
                    s.methods,
                    typeName: s.name,
                    ownerIsPublic: s.isPublic,
                    isImported: isImported,
                    ctx: &ctx
                )
            case .enumDecl(let e):
                return emitTypeMethods(
                    e.methods,
                    typeName: e.name,
                    ownerIsPublic: e.isPublic,
                    isImported: isImported,
                    ctx: &ctx
                )
            case .actorDecl(let a):
                return emitTypeMethods(
                    a.methods,
                    typeName: a.name,
                    ownerIsPublic: a.isPublic,
                    isImported: isImported,
                    ctx: &ctx
                )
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
        ownerIsPublic: Bool = true,
        isImported: Bool = false,
        ctx: inout EmitContext
    ) -> String {
        var out = ""
        let concrete =
            isConcreteStruct(typeName, layouts: ctx.checked.structLayouts)
            || ctx.checked.enumLayouts[typeName] != nil
            || primitiveExtendTypeNames.contains(typeName)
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
                    ownerIsPublic: ownerIsPublic,
                    isImported: isImported,
                    ctx: &ctx
                )
                out += "\n"
            }
        }
        return out
    }
}
