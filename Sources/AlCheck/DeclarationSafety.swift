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
        isTrustedStdlib: Bool = false,
        specializedStructs: [StructDecl],
        specializedFunctions: [FunctionDecl]
    ) -> [CheckDiagnostic] {
        let local = Array(module.declarations[min(module.localDeclStartIndex, module.declarations.count)...])
        var localStructNames: Set<String> = []
        for decl in module.declarations {
            if case .structDecl(let s) = decl, s.isLocal { localStructNames.insert(s.name) }
        }
        for s in specializedStructs where s.isLocal { localStructNames.insert(s.name) }
        var out: [CheckDiagnostic] = []
        // Security (RT-28 HIGH-1): require verified compiler stdlib provenance (`isTrustedStdlib`),
        // NEVER trusting a user-controlled `mod al.std.intrinsics.*` header alone!
        let isIntrinsicModule =
            (isTrustedStdlib || module.isTrustedStdlib) && module.name.starts(with: ["al", "std", "intrinsics"])
        checkIntrinsicDeclarations(local, isIntrinsicModule: isIntrinsicModule, into: &out)
        for decl in local {
            checkSpanEscape(decl, isIntrinsicModule: isIntrinsicModule, localStructs: localStructNames, into: &out)
        }
        for specialized in specializedStructs {
            checkSpanEscape(
                .structDecl(specialized),
                isIntrinsicModule: isIntrinsicModule,
                localStructs: localStructNames,
                into: &out
            )
        }
        for fn in specializedFunctions {
            checkReturn(
                fn,
                qualifiedName: fn.name,
                isIntrinsicModule: isIntrinsicModule,
                localStructs: localStructNames,
                into: &out
            )
        }
        checkDuplicates(local, into: &out)
        checkFieldLayouts(module: module, local: local, specialized: specializedStructs, into: &out)
        checkKnownTypes(module: module, local: local, into: &out)
        var seen: Set<String> = []
        return out.filter { seen.insert("\($0.functionName ?? "")|\($0.message)").inserted }
    }

    // MARK: - Non-escapable spans & `local struct` borrow bundles

    private static func checkSpanEscape(
        _ decl: Decl,
        isIntrinsicModule: Bool,
        localStructs: Set<String>,
        into out: inout [CheckDiagnostic]
    ) {
        switch decl {
            case .function(let fn):
                checkReturn(
                    fn,
                    qualifiedName: fn.name,
                    isIntrinsicModule: isIntrinsicModule,
                    localStructs: localStructs,
                    into: &out
                )
            case .structDecl(let s):
                if !s.isLocal {
                    checkFields(s.fields, owner: s.name, localStructs: localStructs, into: &out)
                }
                for m in s.methods {
                    checkReturn(
                        m,
                        qualifiedName: "\(s.name).\(m.name)",
                        isIntrinsicModule: isIntrinsicModule,
                        localStructs: localStructs,
                        into: &out
                    )
                }
            case .actorDecl(let a):
                checkFields(a.fields, owner: a.name, localStructs: localStructs, into: &out)
                for m in a.methods {
                    checkReturn(
                        m,
                        qualifiedName: "\(a.name).\(m.name)",
                        isIntrinsicModule: isIntrinsicModule,
                        localStructs: localStructs,
                        into: &out
                    )
                }
            case .enumDecl(let e):
                for c in e.cases {
                    for field in c.payload where containsNonEscapable(field.type, localStructs: localStructs) {
                        out.append(
                            CheckDiagnostic(
                                message: "enum case '\(e.name).\(c.name)' cannot carry \(field.type): "
                                    + "a span or local struct cannot outlive the buffer it points into",
                                functionName: e.name,
                                code: "span-escape"
                            )
                        )
                    }
                }
                for m in e.methods {
                    checkReturn(
                        m,
                        qualifiedName: "\(e.name).\(m.name)",
                        isIntrinsicModule: false,
                        localStructs: localStructs,
                        into: &out
                    )
                }
            case .extendDecl(let ext):
                for m in ext.methods {
                    checkReturn(
                        m,
                        qualifiedName: "\(ext.targetTypeName).\(m.name)",
                        isIntrinsicModule: isIntrinsicModule,
                        localStructs: localStructs,
                        into: &out
                    )
                }
            default:
                break
        }
    }

    private static func isDirectSpanType(_ ty: TypeExpr) -> Bool {
        switch ty {
            case .named("Span", _): return true
            case .secret(let i), .untrusted(let i): return isDirectSpanType(i)
            default: return false
        }
    }

    /// Permits returning a non-escaping `Span<T>` when it unambiguously borrows from either:
    /// 1. A single `Span` parameter, OR
    /// 2. A borrowed `self` receiver (`asSpan()` / container view methods — lifetime tied to receiver via `resolveBorrowRefs`).
    private static func isSingleInputSpanReturn(_ fn: FunctionDecl) -> Bool {
        guard let ret = fn.returnType, isDirectSpanType(ret) else { return false }
        if fn.params.filter({ isDirectSpanType($0.type) }).count == 1 { return true }
        return fn.params.first.map { $0.name == "self" && $0.mode == .borrow } == true
    }

    private static func checkReturn(
        _ fn: FunctionDecl,
        qualifiedName: String,
        isIntrinsicModule: Bool,
        localStructs: Set<String>,
        into out: inout [CheckDiagnostic]
    ) {
        if isIntrinsicModule, fn.isNative, fn.nativeABI == "intrinsic" { return }
        guard let ret = fn.returnType, containsNonEscapable(ret, localStructs: localStructs) else { return }
        if isSingleInputSpanReturn(fn) { return }
        out.append(
            CheckDiagnostic(
                message:
                    "'\(qualifiedName)' cannot return \(ret): a span or local struct cannot outlive the buffer it points into; "
                    + "take a 'mut Span' or 'mut' local struct parameter instead",
                functionName: qualifiedName,
                code: "span-escape"
            )
        )
    }

    private static func checkFields(
        _ fields: [FieldDecl],
        owner: String,
        localStructs: Set<String>,
        into out: inout [CheckDiagnostic]
    ) {
        for field in fields where containsNonEscapable(field.type, localStructs: localStructs) {
            out.append(
                CheckDiagnostic(
                    message: "field '\(owner).\(field.name)' cannot have type \(field.type): "
                        + "a span or local struct cannot be stored in an escapable type (declare 'local struct' instead)",
                    functionName: owner,
                    code: "span-escape"
                )
            )
        }
    }

    static func containsNonEscapable(_ type: TypeExpr, localStructs: Set<String>) -> Bool {
        switch type {
            case .named(let name, let args):
                return name == "Span" || localStructs.contains(name)
                    || args.contains(where: { containsNonEscapable($0, localStructs: localStructs) })
            case .optional(let inner), .secret(let inner), .linear(let inner), .untrusted(let inner):
                return containsNonEscapable(inner, localStructs: localStructs)
            case .fnType(_, _, _, _, let result):
                return containsNonEscapable(result, localStructs: localStructs)
            case .tuple(let es):
                return es.contains { containsNonEscapable($0.type, localStructs: localStructs) }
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
            for field in s.fields
            where !isLayoutable(field.type, structs: structNames, enums: enumNames, allowSpan: s.isLocal) {
                out.append(
                    CheckDiagnostic(
                        message: "field '\(s.name).\(field.name)' has type \(field.type), which struct fields cannot "
                            + "hold yet (only numbers, bool, enums and other structs; or Span in 'local struct')",
                        functionName: s.name,
                        code: "unsupported-field-type"
                    )
                )
            }
        }
    }

    private static let scalarTypeNames: Set<String> = [
        "bool", "u8", "u16", "u32", "u64", "u128", "usize", "i8", "i16", "i32", "i64", "i128", "f32", "f64"
    ]

    private static func isLayoutable(
        _ type: TypeExpr,
        structs: Set<String>,
        enums: Set<String>,
        allowSpan: Bool = false
    ) -> Bool {
        switch type {
            case .named(let name, let args):
                if allowSpan && name == "Span" {
                    return args.first.map { isLayoutable($0, structs: structs, enums: enums, allowSpan: false) }
                        ?? true
                }
                // A generic struct instance (`Background<Leaf>`) is checked through its own specialization.
                if !args.isEmpty { return structs.contains(name) || enums.contains(name) }
                return scalarTypeNames.contains(name) || structs.contains(name) || enums.contains(name)
            case .secret(let inner), .linear(let inner):
                return isLayoutable(inner, structs: structs, enums: enums, allowSpan: allowSpan)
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

extension DeclarationSafety {
    /// Rejects `native "intrinsic"` declarations outside compiler-owned `al.std.intrinsics.*` struct members (RT-27).
    static func checkIntrinsicDeclarations(
        _ local: [Decl],
        isIntrinsicModule: Bool,
        into out: inout [CheckDiagnostic]
    ) {
        let msg = "native \"intrinsic\" declarations are reserved for compiler std/intrinsics type members"
        func rejectMethods(_ methods: [FunctionDecl], owner: String) {
            for m in methods where m.isNative && m.nativeABI == "intrinsic" {
                out.append(
                    CheckDiagnostic(message: msg, functionName: "\(owner).\(m.name)", code: "reserved-intrinsic")
                )
            }
        }
        for decl in local {
            switch decl {
                case .function(let fn) where fn.isNative && fn.nativeABI == "intrinsic":
                    out.append(CheckDiagnostic(message: msg, functionName: fn.name, code: "reserved-intrinsic"))
                case .structDecl(let s) where !isIntrinsicModule: rejectMethods(s.methods, owner: s.name)
                case .enumDecl(let e): rejectMethods(e.methods, owner: e.name)
                case .actorDecl(let a): rejectMethods(a.methods, owner: a.name)
                case .extendDecl(let ext): rejectMethods(ext.methods, owner: ext.targetTypeName)
                default: break
            }
        }
    }
}
