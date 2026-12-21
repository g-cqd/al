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
    /// 2. `f`'s body contains `UnsafeRawBuffer.pointerToU64` / `UnsafeRawBuffer.makeSpan*` / `.ptr` / `async let` /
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
            "StackBuf", "HeapBuf", "UnsafeRawBuffer", "ConstantTime", "Bits", "Math",
            "Simd2", "Simd4", "Simd16", "Atomic", "Mutex"
        ]
        ExprWalker.visitAll(
            fn.body,
            onStmt: { stmt in
                if case .asyncLetBind = stmt { direct = true }
            },
            onExpr: { expr in
                switch expr {
                    case .closure, .block, .member(.ident("TaskGroup"), _), .member(_, "ptr"):
                        direct = true
                    case .member(.ident("UnsafeRawBuffer"), let m)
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

    /// Whole-module inter-procedural fixpoint computing which functions are impure or may diverge.
    ///
    /// A function `f` is placed in `impure` if ANY of the following holds:
    /// 1. `f` is `native`, `async`, `throws`, actor-isolated, a test wrapper, or has closure params.
    /// 2. `f.spec?.effects` includes `.io`, `.alloc`, `.unsafe`, `.async`, `.div`, or `.constantTime`.
    /// 3. `f`'s body contains unbounded `forCond` loops, `async let`, `throw`, `.closure`,
    ///    runtime/FFI/sync intrinsics (`UnsafeRawBuffer`, `HeapBuf`, `ObjC`, `Atomic`, `Mutex`, `Semaphore`,
    ///    `TaskGroup`, `ConstantTime`), or calls any native/external/unknown function.
    /// 4. `f` calls any function without `effects no_recursion` (could recurse infinitely).
    /// 5. `f` calls any same-module function already in `impure` (fixpoint closure).
    static func computeImpureOrDivergingFunctions(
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

        var impure: Set<String> = nativeFns
        var calleesByFn: [String: Set<String>] = [:]
        for entry in definedFns {
            let sig = checked.functionTypes[entry.name]
            let verifiableSig = sig.map { isFormallyVerifiableSignature($0, layouts: checked.structLayouts) } ?? false
            let keepsTraps = !verifiableSig || Checker.keepsRuntimeChecks(entry.decl, policy: checked.module.policy)
            let (direct, callees) = scanDirectImpurityAndCallees(
                entry.decl,
                owner: entry.owner,
                sig: sig,
                definedNames: definedNames,
                nativeFns: nativeFns
            )
            if direct || keepsTraps { impure.insert(entry.name) }
            if !callees.isEmpty { calleesByFn[entry.name] = callees }
        }
        var changed = true
        while changed {
            changed = false
            for (fnName, callees) in calleesByFn where !impure.contains(fnName) {
                if callees.contains(where: { impure.contains($0) }) {
                    impure.insert(fnName)
                    changed = true
                }
            }
        }
        return impure
    }

    private static func scanDirectImpurityAndCallees(
        _ fn: FunctionDecl,
        owner: String?,
        sig: FunctionSignature?,
        definedNames: Set<String>,
        nativeFns: Set<String>
    ) -> (directImpure: Bool, callees: Set<String>) {
        let effects = Set(fn.spec?.effects ?? [])
        let hasImpureEffect = effects.contains {
            switch $0 {
                case .io, .alloc, .unsafe, .async, .div, .constantTime: return true
                default: return false
            }
        }
        let hasClosureParam =
            sig?.params
            .contains {
                if case .fnType = $0.unwrappedSecret { return true }
                return false
            } ?? false
        if hasImpureEffect || hasClosureParam || fn.isAsync || fn.isThrows
            || fn.isolation.canonicalActorName != nil || fn.name.hasPrefix("__al_test_")
        {
            return (true, [])
        }
        var direct = false
        var callees: Set<String> = []
        let pureStaticBases: Set<String> = ["StackBuf", "Bits", "Math", "Simd2", "Simd4", "Simd16"]
        let impureStaticBases: Set<String> = [
            "UnsafeRawBuffer", "HeapBuf", "ObjC", "Atomic", "Mutex", "Semaphore", "TaskGroup", "ConstantTime"
        ]
        ExprWalker.visitAll(
            fn.body,
            onStmt: { stmt in
                switch stmt {
                    case .forCond, .asyncLetBind, .throwStmt: direct = true
                    default: break
                }
            },
            onExpr: { expr in
                switch expr {
                    case .closure, .block, .tryPropagate, .doCatch:
                        direct = true
                    case .member(.ident(let base), _) where impureStaticBases.contains(base):
                        direct = true
                    case .call(.ident(let name), _, _):
                        let hit = resolveImpureIdentCall(
                            name: name,
                            owner: owner,
                            noRecursion: effects.contains(.noRecursion),
                            definedNames: definedNames,
                            nativeFns: nativeFns
                        )
                        if hit.direct { direct = true }
                        if let c = hit.callee { callees.insert(c) }
                    case .call(.member(.ident(let base), let m), _, _):
                        if impureStaticBases.contains(base) {
                            direct = true
                        } else if pureStaticBases.contains(base) {
                            break
                        } else if !effects.contains(.noRecursion) {
                            direct = true
                        } else if definedNames.contains("\(base).\(m)") {
                            callees.insert("\(base).\(m)")
                        } else if let owner, definedNames.contains("\(owner).\(m)") {
                            callees.insert("\(owner).\(m)")
                        } else {
                            let hasNativeMatch = nativeFns.contains { $0 == m || $0.hasSuffix(".\(m)") }
                            let matches = definedNames.filter { $0.hasSuffix(".\(m)") }
                            if hasNativeMatch || matches.isEmpty { direct = true } else { callees.formUnion(matches) }
                        }
                    case .call(.member(.genericType(let base, _), _), _, _)
                    where pureStaticBases.contains(base):
                        break
                    case .call(.member(let recv, let m), _, _) where m != "store" && isPureSimdMethodChain(recv):
                        break
                    case .call:
                        direct = true
                    default:
                        break
                }
            }
        )
        return (direct, callees)
    }

    private static func resolveImpureIdentCall(
        name: String,
        owner: String?,
        noRecursion: Bool,
        definedNames: Set<String>,
        nativeFns: Set<String>
    ) -> (direct: Bool, callee: String?) {
        if !noRecursion || nativeFns.contains(name) { return (true, nil) }
        if let owner, definedNames.contains("\(owner).\(name)") { return (false, "\(owner).\(name)") }
        if definedNames.contains(name) { return (false, name) }
        return (name.first?.isUppercase != true, nil)
    }

    private static func isPureSimdMethodChain(_ expr: Expr) -> Bool {
        switch expr {
            case .call(.member(.genericType(let b, _), _), _, _):
                return b == "Simd2" || b == "Simd4" || b == "Simd16"
            case .call(.member(let inner, let m), _, _):
                return m != "store" && isPureSimdMethodChain(inner)
            default:
                return false
        }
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
                if param.mode == .move, !isActorSelf {
                    // An owned receiver is the callee's own copy (SE-0377): writes must never reach the caller's storage.
                    let tyIR = llvmType(ty, layouts: layouts, enumLayouts: enums)
                    let slot = ir.fresh("self_owned")
                    let value = ir.fresh("self_value")
                    ir.emit("\(slot) = alloca \(tyIR)")
                    ir.emit("\(value) = load \(tyIR), ptr %self")
                    ir.emit("store \(tyIR) \(value), ptr \(slot)")
                    ir.locals["self"] = LocalSlot(irName: slot, type: ty, isPointer: true, lenName: nil)
                }
            } else if case .span = ty.unwrappedSecret {
                let (pName, lName) = ("%\(param.name).ptr", "%\(param.name).count")
                let mutAttr = param.mode == .mut ? "" : " readonly"
                paramDecls.append("ptr\(capAttr)\(mutAttr) \(pName)")
                paramDecls.append("\(LLVMEmitter.usizeIR) noundef \(lName)")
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
                if param.mode == .move {
                    // An owned scalar may be reassigned locally (SE-0377): give it a writable slot.
                    let slot = ir.fresh("\(param.name)_owned")
                    ir.emit("\(slot) = alloca \(irTy)")
                    ir.emit("store \(irTy) \(pName), ptr \(slot)")
                    ir.locals[param.name] = LocalSlot(irName: slot, type: ty, isPointer: true, lenName: nil)
                }
            }
        }
        return paramDecls
    }
}
