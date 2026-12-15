internal import AlCheck
internal import AlParse

/// Whole-module pointer-capture fixpoint (`nocapture` soundness), native function collection,
/// intra-CT specialization collection, and parameter attribute binding for `LLVMEmitter`.
extension LLVMEmitter {
    static func collectNativeFunctions(in module: ModuleFile) -> Set<String> {
        var nativeFns: Set<String> = []
        for decl in module.declarations {
            switch decl {
                case .function(let fn) where fn.isNative && fn.nativeABI != "al":
                    nativeFns.insert(fn.name)
                case .structDecl(let s):
                    for m in s.methods where m.isNative && m.nativeABI != "al" {
                        nativeFns.insert("\(s.name).\(m.name)")
                    }
                case .enumDecl(let e):
                    for m in e.methods where m.isNative && m.nativeABI != "al" {
                        nativeFns.insert("\(e.name).\(m.name)")
                    }
                case .actorDecl(let a):
                    for m in a.methods where m.isNative && m.nativeABI != "al" {
                        nativeFns.insert("\(a.name).\(m.name)")
                    }
                default: break
            }
        }
        return nativeFns
    }

    static func collectConstantTimeFunctions(in checked: CheckedModule) -> Set<String> {
        var out: Set<String> = []
        func consider(_ fn: FunctionDecl, owner: String?) {
            guard !fn.isNative, fn.genericParams.isEmpty,
                fn.spec?.effects.contains(.constantTime) == true
            else { return }
            let q = owner.map { "\($0).\(fn.name)" } ?? fn.name
            if checked.functionTypes[q] != nil { out.insert(q) }
        }
        for decl in checked.module.declarations {
            switch decl {
                case .function(let fn): consider(fn, owner: nil)
                case .structDecl(let s) where s.genericParams.isEmpty:
                    for m in s.methods { consider(m, owner: s.name) }
                case .enumDecl(let e) where e.genericParams.isEmpty:
                    for m in e.methods { consider(m, owner: e.name) }
                case .extendDecl(let ext) where ext.genericParams.isEmpty && ext.whereConstraints.isEmpty:
                    for m in ext.methods { consider(m, owner: ext.targetTypeName) }
                default: break
            }
        }
        for fn in checked.specializedFunctions { consider(fn, owner: nil) }
        for s in checked.specializedStructs {
            for m in s.methods { consider(m, owner: s.name) }
        }
        return out
    }

    /// Whole-module inter-procedural fixpoint computing which functions may capture a pointer parameter.
    ///
    /// A function `f` is placed in `mayCapture` if ANY of the following holds:
    /// 1. `f` returns a `Span` (single-input Span return tying).
    /// 2. `f`'s body contains `RawBuf.pointerToU64` / `RawBuf.makeSpan*` / `.ptr` / `async let` /
    ///    `TaskGroup` / `.closure`.
    /// 3. `f` calls any `native fun` / `native` method or external (cross-module) function not defined in `checked`.
    /// 4. `f` calls any same-module function `g` already in `mayCapture` (fixpoint closure).
    static func computeMayCapturePointerFunctions(
        in checked: CheckedModule,
        nativeFns: Set<String>
    ) -> Set<String> {
        var definedFns: [(name: String, owner: String?, decl: FunctionDecl)] = []
        var definedNames: Set<String> = []
        func register(_ fn: FunctionDecl, owner: String?) {
            guard !fn.isNative, fn.genericParams.isEmpty else { return }
            let q = owner.map { "\($0).\(fn.name)" } ?? fn.name
            definedFns.append((q, owner, fn))
            definedNames.insert(q)
        }
        for decl in checked.module.declarations {
            switch decl {
                case .function(let fn): register(fn, owner: nil)
                case .structDecl(let s) where s.genericParams.isEmpty:
                    for m in s.methods { register(m, owner: s.name) }
                case .enumDecl(let e) where e.genericParams.isEmpty:
                    for m in e.methods { register(m, owner: e.name) }
                case .actorDecl(let a):
                    for m in a.methods { register(m, owner: a.name) }
                case .extendDecl(let ext) where ext.genericParams.isEmpty && ext.whereConstraints.isEmpty:
                    for m in ext.methods { register(m, owner: ext.targetTypeName) }
                default: break
            }
        }
        for fn in checked.specializedFunctions { register(fn, owner: nil) }
        for s in checked.specializedStructs {
            for m in s.methods { register(m, owner: s.name) }
        }

        var mayCapture: Set<String> = nativeFns
        var calleesByFn: [String: Set<String>] = [:]
        for entry in definedFns {
            let (direct, callees) = scanDirectPointerCaptureAndCallees(
                entry.decl,
                owner: entry.owner,
                sig: checked.functionTypes[entry.name],
                definedNames: definedNames,
                nativeFns: nativeFns
            )
            if direct { mayCapture.insert(entry.name) }
            if !callees.isEmpty { calleesByFn[entry.name] = callees }
        }
        var changed = true
        while changed {
            changed = false
            for (fnName, callees) in calleesByFn where !mayCapture.contains(fnName) {
                if callees.contains(where: { mayCapture.contains($0) }) {
                    mayCapture.insert(fnName)
                    changed = true
                }
            }
        }
        return mayCapture
    }

    private static func scanDirectPointerCaptureAndCallees(
        _ fn: FunctionDecl,
        owner: String?,
        sig: FunctionSignature?,
        definedNames: Set<String>,
        nativeFns: Set<String>
    ) -> (directCapture: Bool, callees: Set<String>) {
        var direct = false
        if let ret = sig?.returnType, case .span = ret.unwrappedSecret { direct = true }
        var callees: Set<String> = []
        let builtinStaticBases: Set<String> = [
            "StackBuf", "HeapBuf", "RawBuf", "ConstantTime", "Bits", "Math",
            "Simd2", "Simd4", "Simd16", "Atomic", "Mutex"
        ]
        ExprWalker.visitAll(
            fn.body,
            onStmt: { stmt in
                if case .asyncLetBind = stmt { direct = true }
            },
            onExpr: { expr in
                switch expr {
                    case .closure, .member(.ident("TaskGroup"), _), .member(_, "ptr"):
                        direct = true
                    case .member(.ident("RawBuf"), let m)
                    where m == "pointerToU64" || m == "makeSpan" || m == "makeSpanU32" || m == "makeSpanU64":
                        direct = true
                    case .call(.ident(let name), _, _):
                        if nativeFns.contains(name) {
                            direct = true
                        } else if let owner, definedNames.contains("\(owner).\(name)") {
                            callees.insert("\(owner).\(name)")
                        } else if definedNames.contains(name) {
                            callees.insert(name)
                        } else if name.first?.isUppercase != true {
                            direct = true
                        }
                    case .call(.member(.ident(let base), let m), _, _):
                        let q = "\(base).\(m)"
                        if builtinStaticBases.contains(base) {
                            break
                        } else if definedNames.contains(q) {
                            callees.insert(q)
                        } else if let owner, definedNames.contains("\(owner).\(m)") {
                            callees.insert("\(owner).\(m)")
                        } else {
                            let hasNativeMatch = nativeFns.contains { $0 == m || $0.hasSuffix(".\(m)") }
                            let matches = definedNames.filter { $0.hasSuffix(".\(m)") }
                            if hasNativeMatch || matches.isEmpty {
                                direct = true
                            } else {
                                callees.formUnion(matches)
                            }
                        }
                    case .call:
                        direct = true
                    default:
                        break
                }
            }
        )
        return (direct, callees)
    }

    static func bindFunctionParams(
        fn: FunctionDecl,
        sig: FunctionSignature,
        layouts: [String: StructLayout],
        enums: [String: EnumLayout],
        mayCapturePointers: Bool,
        into ir: inout IRBuilder
    ) -> [String] {
        var paramDecls: [String] = []
        let capAttr = mayCapturePointers ? "" : " nocapture"
        for (param, ty) in zip(fn.params, sig.params) {
            if param.isGhost { continue }  // 0-graded ghost parameter: erased completely from native ABI!
            if param.name == "self" {
                let isActorSelf = structTypeName(ty).map({ layouts[$0]?.isActor == true }) == true
                let attr =
                    (param.mode == .mut || isActorSelf)
                    ? "ptr noalias nonnull\(capAttr)"
                    : "ptr readonly nonnull\(capAttr)"
                paramDecls.append("\(attr) %self")
                ir.locals["self"] = LocalSlot(irName: "%self", type: ty, isPointer: true, lenName: nil)
            } else if case .span = ty.unwrappedSecret {
                let (pName, lName) = ("%\(param.name).ptr", "%\(param.name).count")
                let mutAttr = param.mode == .mut ? "" : " readonly"
                paramDecls.append("ptr\(capAttr)\(mutAttr) \(pName)")
                paramDecls.append("i64 noundef \(lName)")
                ir.locals[param.name] = LocalSlot(irName: pName, type: ty, isPointer: false, lenName: lName)
            } else if param.mode == .mut {
                let pName = "%\(param.name)"
                paramDecls.append("ptr noalias nonnull\(capAttr) \(pName)")
                ir.locals[param.name] = LocalSlot(irName: pName, type: ty, isPointer: true, lenName: nil)
            } else if let sName = structTypeName(ty), isConcreteStruct(sName, layouts: layouts) || enums[sName] != nil {
                let (pName, tyIR) = ("%\(param.name).arg", llvmType(ty, layouts: layouts, enumLayouts: enums))
                paramDecls.append("\(tyIR) \(pName)")
                let slot = ir.fresh("\(param.name)_slot")
                ir.emit("\(slot) = alloca \(tyIR)")
                ir.emit("store \(tyIR) \(pName), ptr \(slot)")
                ir.locals[param.name] = LocalSlot(irName: slot, type: ty, isPointer: true, lenName: nil)
            } else {
                let pName = "%\(param.name)"
                let irTy = llvmType(ty, layouts: layouts, enumLayouts: enums)
                let scalarAttr = (ty.portableBitWidth != nil || ty.unwrappedSecret == .bool) ? " noundef" : ""
                paramDecls.append("\(irTy)\(scalarAttr) \(pName)")
                ir.locals[param.name] = LocalSlot(irName: pName, type: ty, isPointer: false, lenName: nil)
            }
        }
        return paramDecls
    }
}
