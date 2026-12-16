public import AlCheck
internal import AlParse

/// Per-type gate for AX-2 `!range` metadata on fields constrained by `invariant { ... }` (R5).
extension Verifier {
    private typealias Item = (qualified: String, enclosing: String?, fn: FunctionDecl)

    /// Names of invariant-bearing structs whose invariant is *proven* at every site that can produce a value of them.
    ///
    /// A type qualifies only when, in a `safe`/`proven` module:
    /// - every function that may produce or change a value of it (see `mayProduceValue`) has a `.proven` receipt —
    ///   functions the module report skipped (unreachable from local code) are verified on demand, and a
    ///   `deferred`, failed, or native function disqualifies the type;
    /// - no `extern` import or FFI-exported signature mentions it, so C can never hand in an unchecked value.
    ///
    /// The LLVM emitter may then attach `!range` to loads of the constrained fields even when the module as a whole
    /// does not qualify for verified assumes.
    public static func provenInvariantTypes(
        _ checked: CheckedModule,
        report: ModuleVerificationReport
    ) -> Set<String> {
        guard checked.module.policy >= .safe, !checked.structInvariants.isEmpty else { return [] }
        let (items, fnTable, _) = collectVerifiableFunctions(checked)
        var status: [String: Bool] = [:]
        for receipt in report.receipts {
            status[receipt.functionName] = receipt.status == .proven && receipt.smtHash != "native-abi"
        }
        let verified = Set(status.filter(\.value).keys)
        let protoLaws = collectProtocolLaws(checked.module)
        let ffiTypes = ffiBoundaryTypes(checked)

        func isProven(_ item: Item) -> Bool {
            if item.fn.isNative || item.fn.nativeABI != nil { return false }
            if let known = status[item.qualified] { return known }
            guard let sig = checked.functionTypes[item.qualified] else { return false }
            let receipt = verifyFunction(
                VerifyRequest(
                    fn: item.fn,
                    qualifiedName: item.qualified,
                    enclosingType: item.enclosing,
                    policy: checked.module.policy,
                    sig: sig,
                    structLayouts: checked.structLayouts,
                    enumLayouts: checked.enumLayouts,
                    structInvariants: checked.structInvariants,
                    fnTable: fnTable,
                    verifiedFunctions: verified,
                    protocolLaws: protoLaws[item.qualified] ?? [],
                    targetCacheKey: checked.target.cacheKey,
                    certifyRUP: false
                )
            )
            let ok = receipt.status == .proven
            status[item.qualified] = ok
            return ok
        }

        var out: Set<String> = []
        for typeName in checked.structInvariants.keys.sorted() {
            guard !(checked.structInvariants[typeName]?.isEmpty ?? true),
                checked.structLayouts[typeName] != nil, !ffiTypes.contains(typeName)
            else { continue }
            // A non-owner `T(...)` resolves to a declared `init` (memberwise construction outside the type is
            // rejected once one exists); when every `init` is requirement-free, the proven `init`s alone
            // establish the invariant, whatever the caller.
            let inits = items.filter { $0.enclosing == typeName && isInitName($0.fn.name) }
            let initsAreUnconditional =
                !inits.isEmpty && inits.allSatisfy { $0.fn.spec?.requires.isEmpty ?? true }
            let producers = items.filter {
                mayProduceValue(
                    of: typeName,
                    $0,
                    sig: checked.functionTypes[$0.qualified],
                    externalConstructionIsSafe: initsAreUnconditional
                )
            }
            if producers.allSatisfy(isProven) { out.insert(typeName) }
        }
        return out
    }

    /// Whether `item` may construct a `typeName` value or change one's fields (conservative: `true` when unsure).
    ///
    /// R3 already confines field writes to the owning type, so a function outside it can only *construct* values.
    /// An owner method is treated as read-only only when it borrows or consumes `self`, mentions the type nowhere
    /// else in its signature, and its body (closures included) has no field assignment, `mut` argument, or
    /// construction.
    private static func mayProduceValue(
        of typeName: String,
        _ item: Item,
        sig: FunctionSignature?,
        externalConstructionIsSafe: Bool
    ) -> Bool {
        let isOwner = item.enclosing == typeName
        if !isOwner && externalConstructionIsSafe { return false }
        if isOwner {
            if isInitName(item.fn.name) { return true }
            for param in item.fn.params {
                if param.name == "self" {
                    if param.mode == .mut || param.mode == .out { return true }
                } else if mentions(typeName, String(describing: param.type)) {
                    return true
                }
            }
            if let ret = item.fn.returnType, mentions(typeName, String(describing: ret)) { return true }
            if let sig, mentions(typeName, String(describing: sig.returnType)) { return true }
        }
        var produces = false
        ExprWalker.visitAll(
            item.fn.body,
            onStmt: { stmt in
                if isOwner, case .memberAssign = stmt { produces = true }
            },
            onExpr: { expr in
                switch expr {
                    case .call(.ident(let callee), _, _):
                        if names(typeName, callee) || (isOwner && callee == "Self") { produces = true }
                    case .call(.member(.ident(let base), let name), _, _):
                        if names(typeName, base) || (isOwner && base == "Self"), isInitName(name) {
                            produces = true
                        }
                    case .mutExpr:
                        if isOwner { produces = true }
                    default:
                        break
                }
            }
        )
        return produces
    }

    /// Whether a source callee names `typeName`, counting a generic base `G` (as in `G<u32>(...)`) as naming
    /// every specialization `G__*`.
    private static func names(_ typeName: String, _ callee: String) -> Bool {
        callee == typeName || typeName.hasPrefix(callee + "__")
    }

    private static func isInitName(_ name: String) -> Bool {
        name == "init" || name.hasPrefix("init__ov")
    }

    private static func mentions(_ typeName: String, _ spelled: String) -> Bool {
        spelled.contains(typeName) || spelled.contains("Self")
    }

    /// Invariant-bearing struct names reachable from an `extern` import or FFI export signature: mentioned directly,
    /// or transitively through the fields and payloads of any struct or enum the signature mentions (by value,
    /// behind a pointer, or nested). Matching is by spelled name, so over-matching only withholds `!range`.
    private static func ffiBoundaryTypes(_ checked: CheckedModule) -> Set<String> {
        var layoutSpelling: [String: String] = [:]
        for (name, layout) in checked.structLayouts { layoutSpelling[name] = String(describing: layout) }
        for (name, layout) in checked.enumLayouts { layoutSpelling[name, default: ""] += String(describing: layout) }
        var reached: Set<String> = []
        var pending: [String] = []
        func scan(_ spelled: String) {
            for name in layoutSpelling.keys where !reached.contains(name) && spelled.contains(name) {
                reached.insert(name)
                pending.append(name)
            }
        }
        func record(_ fn: FunctionDecl, qualified: String) {
            guard fn.isNative || fn.nativeABI != nil, let sig = checked.functionTypes[qualified] else { return }
            for ty in sig.params + [sig.returnType] { scan(String(describing: ty)) }
        }
        for decl in checked.module.declarations {
            switch decl {
                case .function(let fn): record(fn, qualified: fn.name)
                case .structDecl(let s): for m in s.methods { record(m, qualified: "\(s.name).\(m.name)") }
                case .extendDecl(let ext):
                    for m in ext.methods { record(m, qualified: "\(ext.targetTypeName).\(m.name)") }
                default: break
            }
        }
        while let name = pending.popLast() {
            if let spelled = layoutSpelling[name] { scan(spelled) }
        }
        return reached.intersection(checked.structInvariants.keys)
    }
}
