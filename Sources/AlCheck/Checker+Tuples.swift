internal import AlParse

/// First-class tuple validation & canonical struct desugaring (`t244`):
/// 1. Validates that every tuple element in any `pub` signature (`pub fun`, `pub struct`,
///    `pub enum`, `pub actor`, `pub protocol`, `pub type`) carries an explicit label (`tuple-label-required`),
///    and that no tuple declares duplicate element labels (`tuple-duplicate-label`).
/// 2. Synthesizes a deterministic nominal `StructDecl` (`__al_tuple_<N>__...`) for each concrete
///    tuple shape, preserving labels (or `f0`, `f1`, ... for positional local tuples) and propagating
///    `isLinear` automatically whenever any element type is linear.
extension Checker {
    struct TupleRewriteState {
        var synthesized: [String: StructDecl] = [:]
        var synthesizedOrder: [String] = []
        var tupleFieldsByStruct: [String: [TupleTypeElement]] = [:]
        var linearTypes: Set<String>
        var fnParamTypes: [String: [TypeExpr]]
        var fnReturnTypes: [String: TypeExpr]
        var structFieldTypes: [String: [String: TypeExpr]]
        var diagnostics: [CheckDiagnostic] = []

        mutating func internTupleStruct(elements: [TupleTypeElement], hasGenerics: Set<String>) -> TypeExpr {
            let loweredElems = elements.map { elem in
                TupleTypeElement(label: elem.label, type: lowerType(elem.type, generics: hasGenerics))
            }
            if loweredElems.contains(where: { containsGenericParam($0.type, generics: hasGenerics) }) {
                return .tuple(loweredElems)
            }
            let structName = Checker.canonicalTupleStructName(loweredElems)
            if synthesized[structName] == nil {
                var fields: [FieldDecl] = []
                var anyLinear = false
                for (idx, el) in loweredElems.enumerated() {
                    let fieldName = el.label ?? "f\(idx)"
                    if Checker.isLinearInnerType(el.type, linearTypes: linearTypes) { anyLinear = true }
                    fields.append(
                        FieldDecl(
                            visibility: .public,
                            isMutable: true,
                            name: fieldName,
                            type: el.type,
                            defaultValue: nil
                        )
                    )
                }
                if anyLinear { linearTypes.insert(structName) }
                let sd = StructDecl(
                    visibility: .public,
                    isLinear: anyLinear,
                    isPacked: false,
                    isObservable: false,
                    isLocal: false,
                    isImportedSpecialization: false,
                    isolation: .inherited,
                    name: structName,
                    genericParams: [],
                    conformances: [],
                    typeAliases: [:],
                    fields: fields,
                    methods: [],
                    invariants: []
                )
                synthesized[structName] = sd
                synthesizedOrder.append(structName)
                tupleFieldsByStruct[structName] = loweredElems
            }
            return .named(name: structName, args: [])
        }

        mutating func lowerType(_ ty: TypeExpr, generics: Set<String>) -> TypeExpr {
            switch ty {
                case .tuple(let elems):
                    return internTupleStruct(elements: elems, hasGenerics: generics)
                case .named(let n, let args):
                    return args.isEmpty ? ty : .named(name: n, args: args.map { lowerType($0, generics: generics) })
                case .optional(let inner):
                    return .optional(lowerType(inner, generics: generics))
                case .secret(let inner):
                    return .secret(lowerType(inner, generics: generics))
                case .untrusted(let inner):
                    return .untrusted(lowerType(inner, generics: generics))
                case .linear(let inner):
                    return .linear(lowerType(inner, generics: generics))
                case .comptimeFun(let ps, let r):
                    return .comptimeFun(
                        params: ps.map { lowerType($0, generics: generics) },
                        result: lowerType(r, generics: generics)
                    )
                case .fnType(let iso, let isA, let isT, let ps, let r):
                    return .fnType(
                        isolation: iso,
                        isAsync: isA,
                        isThrows: isT,
                        params: ps.map { lowerType($0, generics: generics) },
                        result: lowerType(r, generics: generics)
                    )
                case .intConstant:
                    return ty
            }
        }

        private func containsGenericParam(_ ty: TypeExpr, generics: Set<String>) -> Bool {
            guard !generics.isEmpty else { return false }
            switch ty {
                case .named(let n, let args):
                    return generics.contains(n) || args.contains { containsGenericParam($0, generics: generics) }
                case .optional(let i), .secret(let i), .untrusted(let i), .linear(let i):
                    return containsGenericParam(i, generics: generics)
                case .tuple(let elems):
                    return elems.contains { containsGenericParam($0.type, generics: generics) }
                case .comptimeFun(let ps, let r), .fnType(_, _, _, let ps, let r):
                    return ps.contains { containsGenericParam($0, generics: generics) }
                        || containsGenericParam(r, generics: generics)
                case .intConstant:
                    return false
            }
        }
    }

    /// Deterministic nominal struct name for a concrete tuple shape.
    static func canonicalTupleStructName(_ elems: [TupleTypeElement]) -> String {
        let parts = elems.map { el -> String in
            let tName = sanitizeTupleTypeSegment(el.type)
            if let l = el.label { return "\(l)_\(tName)" }
            return tName
        }
        return "__al_tuple_\(elems.count)__" + parts.joined(separator: "__")
    }

    private static func sanitizeTupleTypeSegment(_ ty: TypeExpr) -> String {
        switch ty {
            case .named(let n, let args):
                let clean = n.replacing(".", with: "_")
                if args.isEmpty { return clean }
                return clean + "_" + args.map(sanitizeTupleTypeSegment).joined(separator: "_")
            case .optional(let i): return "Opt_\(sanitizeTupleTypeSegment(i))"
            case .secret(let i): return "Sec_\(sanitizeTupleTypeSegment(i))"
            case .untrusted(let i): return "Unt_\(sanitizeTupleTypeSegment(i))"
            case .linear(let i): return "Lin_\(sanitizeTupleTypeSegment(i))"
            case .tuple(let es): return canonicalTupleStructName(es)
            case .intConstant(let v): return "c\(v)"
            case .comptimeFun: return "CFn"
            case .fnType: return "Fn"
        }
    }

    static func resolveTupleFieldPath(
        target: String,
        fieldPath: String,
        env: [String: AlType],
        ctx: SugarRewriteContext
    ) -> String {
        guard fieldPath.contains("__al_field_"), var curType = env[target] else { return fieldPath }
        let parts = fieldPath.split(separator: ".").map(String.init)
        var resolved: [String] = []
        for part in parts {
            guard let tn = nominalTypeName(curType), let layout = ctx.structLayouts[tn] else {
                resolved.append(part)
                continue
            }
            if part.hasPrefix("__al_field_"),
                let idx = Int(part.dropFirst("__al_field_".count)),
                idx >= 0, idx < layout.fields.count
            {
                let f = layout.fields[idx]
                resolved.append(f.name)
                curType = f.type
            } else if let f = layout.fields.first(where: { $0.name == part }) {
                resolved.append(part)
                curType = f.type
            } else {
                resolved.append(part)
            }
        }
        return resolved.joined(separator: ".")
    }

    /// Audits public signatures for required tuple labels (`t244`) and duplicate labels everywhere.
    static func validateTupleSignatures(_ module: ModuleFile, diagnostics: inout [CheckDiagnostic]) {
        for decl in module.declarations {
            validateDeclTupleLabels(decl, diagnostics: &diagnostics)
        }
    }

    private static func validateDeclTupleLabels(_ decl: Decl, diagnostics: inout [CheckDiagnostic]) {
        switch decl {
            case .function(let fn):
                validateFnTupleLabels(
                    fn,
                    owner: fn.name,
                    requireLabels: fn.visibility == .public,
                    diagnostics: &diagnostics
                )
            case .structDecl(let s):
                validateStructTupleLabels(s, diagnostics: &diagnostics)
            case .enumDecl(let e):
                validateEnumTupleLabels(e, diagnostics: &diagnostics)
            case .actorDecl(let a):
                for m in a.methods {
                    validateFnTupleLabels(
                        m,
                        owner: "\(a.name).\(m.name)",
                        requireLabels: a.isPublic && m.visibility == .public,
                        diagnostics: &diagnostics
                    )
                }
            case .protocolDecl(let p):
                for reqFn in p.requirements {
                    for param in reqFn.params {
                        checkTupleTypeLabels(
                            param.type,
                            owner: "\(p.name).\(reqFn.name)",
                            requireLabels: p.isPublic,
                            diagnostics: &diagnostics
                        )
                    }
                    if let rt = reqFn.returnType {
                        checkTupleTypeLabels(
                            rt,
                            owner: "\(p.name).\(reqFn.name)",
                            requireLabels: p.isPublic,
                            diagnostics: &diagnostics
                        )
                    }
                }
            case .typeAlias(let ta):
                checkTupleTypeLabels(
                    ta.underlying,
                    owner: ta.name,
                    requireLabels: ta.isPublic,
                    diagnostics: &diagnostics
                )
            default:
                break
        }
    }

    private static func validateStructTupleLabels(_ s: StructDecl, diagnostics: inout [CheckDiagnostic]) {
        let isPub = s.visibility == .public
        for f in s.fields {
            checkTupleTypeLabels(
                f.type,
                owner: "\(s.name).\(f.name)",
                requireLabels: isPub && f.visibility == .public,
                diagnostics: &diagnostics
            )
        }
        for m in s.methods {
            validateFnTupleLabels(
                m,
                owner: "\(s.name).\(m.name)",
                requireLabels: isPub && m.visibility == .public,
                diagnostics: &diagnostics
            )
        }
    }

    private static func validateEnumTupleLabels(_ e: EnumDecl, diagnostics: inout [CheckDiagnostic]) {
        for c in e.cases {
            for p in c.payload {
                checkTupleTypeLabels(
                    p.type,
                    owner: "\(e.name).\(c.name)",
                    requireLabels: e.isPublic,
                    diagnostics: &diagnostics
                )
            }
        }
        for m in e.methods {
            validateFnTupleLabels(
                m,
                owner: "\(e.name).\(m.name)",
                requireLabels: e.isPublic && m.visibility == .public,
                diagnostics: &diagnostics
            )
        }
    }

    private static func validateFnTupleLabels(
        _ fn: FunctionDecl,
        owner: String,
        requireLabels: Bool,
        diagnostics: inout [CheckDiagnostic]
    ) {
        for p in fn.params {
            checkTupleTypeLabels(p.type, owner: owner, requireLabels: requireLabels, diagnostics: &diagnostics)
        }
        if let rt = fn.returnType {
            checkTupleTypeLabels(rt, owner: owner, requireLabels: requireLabels, diagnostics: &diagnostics)
        }
    }

    private static func checkTupleTypeLabels(
        _ ty: TypeExpr,
        owner: String,
        requireLabels: Bool,
        diagnostics: inout [CheckDiagnostic]
    ) {
        switch ty {
            case .tuple(let elems):
                var seen: Set<String> = []
                for (idx, el) in elems.enumerated() {
                    if let lbl = el.label {
                        if !seen.insert(lbl).inserted {
                            diagnostics.append(
                                CheckDiagnostic(
                                    message: "duplicate tuple element label '\(lbl)' in '\(owner)'",
                                    code: "tuple-duplicate-label"
                                )
                            )
                        }
                    } else if requireLabels {
                        diagnostics.append(
                            CheckDiagnostic(
                                message:
                                    "tuple element at index \(idx) in public signature of '\(owner)' must have a label",
                                code: "tuple-label-required"
                            )
                        )
                    }
                    checkTupleTypeLabels(el.type, owner: owner, requireLabels: requireLabels, diagnostics: &diagnostics)
                }
            case .named(_, let args):
                for a in args {
                    checkTupleTypeLabels(a, owner: owner, requireLabels: requireLabels, diagnostics: &diagnostics)
                }
            case .optional(let i), .secret(let i), .untrusted(let i), .linear(let i):
                checkTupleTypeLabels(i, owner: owner, requireLabels: requireLabels, diagnostics: &diagnostics)
            case .comptimeFun(let ps, let r), .fnType(_, _, _, let ps, let r):
                for p in ps {
                    checkTupleTypeLabels(p, owner: owner, requireLabels: requireLabels, diagnostics: &diagnostics)
                }
                checkTupleTypeLabels(r, owner: owner, requireLabels: requireLabels, diagnostics: &diagnostics)
            case .intConstant:
                break
        }
    }
}
