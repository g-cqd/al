internal import AlParse

/// Every type name in a declaration signature (parameters, results, thrown types, fields, enum payloads) must name
/// a built-in type, a type declared in the module or its imports, or a generic parameter in scope. An unknown name
/// used to resolve silently to an opaque struct, which the code generator lowered to a pointer (`i8`, a typo in
/// `Spna<u8>`, or a missing import all compiled).
extension DeclarationSafety {
    static let builtinTypeNames: Set<String> = [
        "bool", "void", "Void", "u8", "u16", "u32", "u64", "usize", "i32", "i64", "f32", "f64",
        "Span", "Simd2", "Simd4", "Simd16", "Str", "Self", "Linear", "ConsoleCap", "RawBuf", "StackBuf", "HeapBuf",
        "Shared", "Arena"
    ]

    static func checkKnownTypes(module: ModuleFile, local: [Decl], into out: inout [CheckDiagnostic]) {
        var known = builtinTypeNames
        for decl in module.declarations {
            switch decl {
                case .structDecl(let s): known.insert(s.name)
                case .enumDecl(let e): known.insert(e.name)
                case .actorDecl(let a): known.insert(a.name)
                case .protocolDecl(let p):
                    known.insert(p.name)
                    for a in p.associatedTypes { known.insert(a.name) }
                case .sessionDecl(let s): known.insert(s.name)
                default: break
            }
        }
        for decl in local { checkDecl(decl, known: known, into: &out) }
    }

    private static func checkDecl(_ decl: Decl, known: Set<String>, into out: inout [CheckDiagnostic]) {
        switch decl {
            case .function(let fn):
                checkSignature(fn, owner: nil, scope: known, into: &out)
            case .structDecl(let s):
                let scope = known.union(s.genericParams.map(\.name))
                for f in s.fields { checkType(f.type, where: "field '\(s.name).\(f.name)'", scope: scope, into: &out) }
                for m in s.methods { checkSignature(m, owner: s.name, scope: scope, into: &out) }
            case .actorDecl(let a):
                for f in a.fields { checkType(f.type, where: "field '\(a.name).\(f.name)'", scope: known, into: &out) }
                for m in a.methods { checkSignature(m, owner: a.name, scope: known, into: &out) }
            case .enumDecl(let e):
                let scope = known.union(e.genericParams.map(\.name))
                for c in e.cases {
                    for p in c.payload {
                        checkType(p.type, where: "case '\(e.name).\(c.name)'", scope: scope, into: &out)
                    }
                }
                for m in e.methods { checkSignature(m, owner: e.name, scope: scope, into: &out) }
            case .extendDecl(let x):
                let scope = known.union(x.genericParams.map(\.name))
                for m in x.methods { checkSignature(m, owner: x.targetTypeName, scope: scope, into: &out) }
            default:
                break
        }
    }

    private static func checkSignature(
        _ fn: FunctionDecl,
        owner: String?,
        scope: Set<String>,
        into out: inout [CheckDiagnostic]
    ) {
        let name = owner.map { "\($0).\(fn.name)" } ?? fn.name
        let inner = scope.union(fn.genericParams.map(\.name))
        for p in fn.params { checkType(p.type, where: "parameter '\(p.name)' of '\(name)'", scope: inner, into: &out) }
        if let r = fn.returnType { checkType(r, where: "the result of '\(name)'", scope: inner, into: &out) }
        if let t = fn.thrownType { checkType(t, where: "the thrown type of '\(name)'", scope: inner, into: &out) }
    }

    private static func checkType(
        _ ty: TypeExpr,
        where context: String,
        scope: Set<String>,
        into out: inout [CheckDiagnostic]
    ) {
        switch ty {
            case .named(let name, let args):
                if !scope.contains(name) {
                    out.append(
                        CheckDiagnostic(
                            message: "unknown type '\(name)' in \(context)",
                            functionName: context,
                            code: "unknown-type"
                        )
                    )
                }
                for a in args { checkType(a, where: context, scope: scope, into: &out) }
            case .optional(let inner), .secret(let inner), .untrusted(let inner), .linear(let inner):
                checkType(inner, where: context, scope: scope, into: &out)
            case .fnType(_, _, _, let params, let result), .comptimeFun(let params, let result):
                for p in params { checkType(p, where: context, scope: scope, into: &out) }
                checkType(result, where: context, scope: scope, into: &out)
            case .intConstant:
                break
        }
    }
}
