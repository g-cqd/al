internal import AlParse

/// Declaration-level safety rules, checked once per module.
///
/// - `Span<T>` is non-escapable (like Swift's `~Escapable` `Span`): no function or method may return one,
///   and no struct, actor or enum may store one, including through a generic specialization. A span may
///   only be passed down as a parameter, so it can never outlive the buffer it points into.
/// - A module may not define the same function, method or type twice (same name and same parameters).
enum DeclarationSafety {
    static func check(
        module: ModuleFile,
        specializedStructs: [StructDecl],
        specializedFunctions: [FunctionDecl]
    ) -> [CheckDiagnostic] {
        let local = Array(module.declarations[min(module.localDeclStartIndex, module.declarations.count)...])
        var out: [CheckDiagnostic] = []
        for decl in local { checkSpanEscape(decl, into: &out) }
        for specialized in specializedStructs { checkSpanEscape(.structDecl(specialized), into: &out) }
        for fn in specializedFunctions { checkReturn(fn, qualifiedName: fn.name, into: &out) }
        checkDuplicates(local, into: &out)
        checkFieldLayouts(module: module, local: local, specialized: specializedStructs, into: &out)
        var seen: Set<String> = []
        return out.filter { seen.insert("\($0.functionName ?? "")|\($0.message)").inserted }
    }

    // MARK: - Non-escapable spans

    private static func checkSpanEscape(_ decl: Decl, into out: inout [CheckDiagnostic]) {
        switch decl {
            case .function(let fn):
                checkReturn(fn, qualifiedName: fn.name, into: &out)
            case .structDecl(let s):
                checkFields(s.fields, owner: s.name, into: &out)
                for m in s.methods { checkReturn(m, qualifiedName: "\(s.name).\(m.name)", into: &out) }
            case .actorDecl(let a):
                checkFields(a.fields, owner: a.name, into: &out)
                for m in a.methods { checkReturn(m, qualifiedName: "\(a.name).\(m.name)", into: &out) }
            case .enumDecl(let e):
                for c in e.cases {
                    for field in c.payload where containsSpan(field.type) {
                        out.append(
                            CheckDiagnostic(
                                message: "enum case '\(e.name).\(c.name)' cannot carry \(field.type): "
                                    + "a span cannot outlive the buffer it points into",
                                functionName: e.name,
                                code: "span-escape"
                            )
                        )
                    }
                }
                for m in e.methods { checkReturn(m, qualifiedName: "\(e.name).\(m.name)", into: &out) }
            case .extendDecl(let ext):
                for m in ext.methods { checkReturn(m, qualifiedName: "\(ext.targetTypeName).\(m.name)", into: &out) }
            default:
                break
        }
    }

    private static func checkReturn(_ fn: FunctionDecl, qualifiedName: String, into out: inout [CheckDiagnostic]) {
        guard let ret = fn.returnType, containsSpan(ret) else { return }
        out.append(
            CheckDiagnostic(
                message: "'\(qualifiedName)' cannot return \(ret): a span cannot outlive the buffer it points into; "
                    + "take a 'mut Span' parameter and write into it instead",
                functionName: qualifiedName,
                code: "span-escape"
            )
        )
    }

    private static func checkFields(_ fields: [FieldDecl], owner: String, into out: inout [CheckDiagnostic]) {
        for field in fields where containsSpan(field.type) {
            out.append(
                CheckDiagnostic(
                    message: "field '\(owner).\(field.name)' cannot have type \(field.type): "
                        + "a span cannot be stored, because it cannot outlive the buffer it points into",
                    functionName: owner,
                    code: "span-escape"
                )
            )
        }
    }

    static func containsSpan(_ type: TypeExpr) -> Bool {
        switch type {
            case .named(let name, let args):
                return name == "Span" || args.contains(where: containsSpan)
            case .optional(let inner), .secret(let inner), .linear(let inner), .untrusted(let inner):
                return containsSpan(inner)
            case .fnType(_, _, _, _, let result):
                return containsSpan(result)
            case .comptimeFun, .intConstant:
                return false
        }
    }

    // MARK: - Field layouts

    /// Struct fields the code generator can lay out: numbers, `bool`, enums, and other structs (optionally `secret`).
    /// Anything else (`Str`, optionals, closures) is rejected here with a clear message instead.
    private static func checkFieldLayouts(
        module: ModuleFile,
        local: [Decl],
        specialized: [StructDecl],
        into out: inout [CheckDiagnostic]
    ) {
        var structNames = Set(specialized.map(\.name))
        var enumNames: Set<String> = []
        for decl in module.declarations {
            if case .structDecl(let s) = decl { structNames.insert(s.name) }
            if case .enumDecl(let e) = decl { enumNames.insert(e.name) }
        }
        var candidates = specialized
        for decl in local {
            if case .structDecl(let s) = decl, s.genericParams.isEmpty { candidates.append(s) }
        }
        for s in candidates {
            for field in s.fields where !isLayoutable(field.type, structs: structNames, enums: enumNames) {
                out.append(
                    CheckDiagnostic(
                        message: "field '\(s.name).\(field.name)' has type \(field.type), which struct fields cannot "
                            + "hold yet (only numbers, bool, enums and other structs); store an index or a scalar instead",
                        functionName: s.name,
                        code: "unsupported-field-type"
                    )
                )
            }
        }
    }

    private static let scalarTypeNames: Set<String> = [
        "bool", "u8", "u16", "u32", "u64", "usize", "i8", "i16", "i32", "i64", "f32", "f64"
    ]

    private static func isLayoutable(_ type: TypeExpr, structs: Set<String>, enums: Set<String>) -> Bool {
        switch type {
            case .named(let name, let args):
                // A generic struct instance (`Background<Leaf>`) is checked through its own specialization.
                if !args.isEmpty { return structs.contains(name) || enums.contains(name) }
                return scalarTypeNames.contains(name) || structs.contains(name) || enums.contains(name)
            case .secret(let inner), .linear(let inner):
                return isLayoutable(inner, structs: structs, enums: enums)
            default:
                return false
        }
    }

    // MARK: - Duplicate definitions

    private static func checkDuplicates(_ decls: [Decl], into out: inout [CheckDiagnostic]) {
        var typeNames: [String: Int] = [:]
        var functions: [FunctionDecl] = []
        for decl in decls {
            switch decl {
                case .function(let fn):
                    functions.append(fn)
                case .structDecl(let s):
                    typeNames[s.name, default: 0] += 1
                    reportDuplicateMethods(s.methods, owner: s.name, into: &out)
                case .enumDecl(let e):
                    typeNames[e.name, default: 0] += 1
                    reportDuplicateMethods(e.methods, owner: e.name, into: &out)
                case .actorDecl(let a):
                    typeNames[a.name, default: 0] += 1
                    reportDuplicateMethods(a.methods, owner: a.name, into: &out)
                case .protocolDecl(let p):
                    typeNames[p.name, default: 0] += 1
                default:
                    break
            }
        }
        for (name, count) in typeNames.sorted(by: { $0.key < $1.key }) where count > 1 {
            out.append(
                CheckDiagnostic(
                    message: "type '\(name)' is defined \(count) times",
                    functionName: name,
                    code: "duplicate-definition"
                )
            )
        }
        reportDuplicateMethods(functions, owner: nil, into: &out)
    }

    private static func reportDuplicateMethods(_ fns: [FunctionDecl], owner: String?, into out: inout [CheckDiagnostic])
    {
        var seen: [String: Int] = [:]
        for fn in fns { seen[signatureKey(fn), default: 0] += 1 }
        for fn in fns where (seen[signatureKey(fn)] ?? 0) > 1 {
            let qualified = owner.map { "\($0).\(fn.name)" } ?? fn.name
            out.append(
                CheckDiagnostic(
                    message: "'\(qualified)' is defined more than once with the same parameters",
                    functionName: qualified,
                    code: "duplicate-definition"
                )
            )
        }
    }

    /// Name plus argument labels and parameter types: two declarations with the same key cannot be told apart
    /// by overload resolution.
    private static func signatureKey(_ fn: FunctionDecl) -> String {
        let params = fn.params.filter { $0.name != "self" }
            .map { "\($0.externalLabel ?? $0.name):\($0.type)" }
        return "\(fn.name)(\(params.joined(separator: ",")))"
    }
}
