internal import AlParse

/// Wave 2 compiler protocol foundations:
/// - Primitive type name resolution for `extend i64: Proto { ... }` methods & computed properties.
/// - Transitive protocol inheritance closure (`SignedInteger -> BinaryInteger -> Numeric -> Equatable`).
/// - Protocol extension default methods (`extend Collection { ... }`) propagated to structs, enums & primitives.
/// - Primary associated type constraint validation (`protocol Seq<Element>`, `some Seq<i64>`).
extension Checker {
    /// Resolves `self` parameter type for `enclosingType` — handling primitive `extend` targets (`i64`, `f64`, …),
    /// enums, linear structs, and ordinary structs uniformly.
    static func resolveEnclosingSelfType(
        _ enc: String,
        enumNames: Set<String>,
        linearTypes: Set<String>
    ) -> AlType {
        switch enc {
            case "bool": return .bool
            case "u8": return .u8
            case "u16": return .u16
            case "u32": return .u32
            case "u64": return .u64
            case "usize": return .usize
            case "u128": return .u128
            case "i32": return .i32
            case "i64": return .i64
            case "i128": return .i128
            case "f32": return .f32
            case "f64": return .f64
            default:
                if enumNames.contains(enc) { return .enumType(enc) }
                return linearTypes.contains(enc) ? .linear(enc) : .structType(enc)
        }
    }

    static let primitiveTypeNames: Set<String> = [
        "bool", "u8", "u16", "u32", "u64", "usize", "u128", "i32", "i64", "i128", "f32", "f64"
    ]

    /// Returns the nominal type name of a value receiver — including primitive scalar types (`i64`, `f64`, …)
    /// so `extend` methods and computed properties resolve uniformly on both structs and primitives.
    static func receiverTypeName(_ ty: AlType) -> String? {
        switch ty.unwrappedSecret {
            case .structType(let n), .linear(let n), .enumType(let n): return n
            case .bool: return "bool"
            case .u8: return "u8"
            case .u16: return "u16"
            case .u32: return "u32"
            case .u64: return "u64"
            case .usize: return "usize"
            case .u128: return "u128"
            case .i32: return "i32"
            case .i64: return "i64"
            case .i128: return "i128"
            case .f32: return "f32"
            case .f64: return "f64"
            default: return nil
        }
    }

    /// Collects all transitive ancestor protocol names (including `protoName` itself) in topological order.
    static func inheritedProtocolClosure(
        from roots: [TypeExpr],
        protocols: [String: ProtocolDecl]
    ) -> [String] {
        var visited: Set<String> = []
        var order: [String] = []
        func visit(_ name: String) {
            guard visited.insert(name).inserted else { return }
            order.append(name)
            if let proto = protocols[name] {
                for parent in proto.inheritedProtocols {
                    if case .named(let pn, _) = parent { visit(pn) }
                }
            }
        }
        for r in roots {
            if case .named(let pn, _) = r { visit(pn) }
        }
        return order
    }

    /// Returns `true` iff `typeName` conforms to `protocolName` directly or via protocol inheritance.
    static func conformsTransitively(
        typeName: String,
        to protocolName: String,
        typeConformances: [String: [TypeExpr]],
        protocols: [String: ProtocolDecl]
    ) -> Bool {
        let closure = inheritedProtocolClosure(from: typeConformances[typeName] ?? [], protocols: protocols)
        return closure.contains(protocolName)
    }

    /// Collects all methods from protocol extensions (`extend SomeProtocol { ... }`), keyed by protocol name.
    static func collectProtocolExtensionMethods(
        in declarations: [Decl],
        protocols: [String: ProtocolDecl]
    ) -> [String: [FunctionDecl]] {
        var out: [String: [FunctionDecl]] = [:]
        for case .extendDecl(let ext) in declarations where protocols[ext.targetTypeName] != nil {
            out[ext.targetTypeName, default: []].append(contentsOf: ext.methods)
        }
        return out
    }

    /// Synthesizes protocol default methods (both inline protocol requirements with bodies AND
    /// `extend Proto { ... }` default methods) for any concrete type (struct, enum, or primitive)
    /// that conforms to one or more protocols, skipping methods already implemented on that type.
    static func synthesizeProtocolDefaultMethods(
        for typeName: String,
        existingMethodNames: Set<String>,
        conformances: [TypeExpr],
        typeAliases: [String: TypeExpr],
        protocols: [String: ProtocolDecl],
        protocolExtMethods: [String: [FunctionDecl]]
    ) -> [FunctionDecl] {
        let allProtos = inheritedProtocolClosure(from: conformances, protocols: protocols)
        var seen = existingMethodNames
        var synthesized: [FunctionDecl] = []

        for protoName in allProtos {
            if let proto = protocols[protoName] {
                for req in proto.requirements where !seen.contains(req.name) {
                    let hasBody = !req.body.statements.isEmpty || req.body.trailingExpr != nil
                    guard hasBody else { continue }
                    seen.insert(req.name)
                    synthesized.append(substituteTypesInFunction(req, selfName: typeName, aliases: typeAliases))
                }
            }
            for extMethod in protocolExtMethods[protoName] ?? [] where !seen.contains(extMethod.name) {
                seen.insert(extMethod.name)
                synthesized.append(substituteTypesInFunction(extMethod, selfName: typeName, aliases: typeAliases))
            }
        }
        return synthesized
    }

    /// Propagates protocol extension default methods (`extend Proto { ... }`) to primitive/enum
    /// `extend T: Proto { ... }` conformers that are not `struct` declarations.
    static func synthesizeNonStructProtocolDefaults(
        extendConformances: [String: [TypeExpr]],
        structConformances: [String: [TypeExpr]],
        methodsByType: [String: Set<String>],
        protocols: [String: ProtocolDecl],
        protocolExtMethods: [String: [FunctionDecl]]
    ) -> [Decl] {
        var out: [Decl] = []
        for (typeName, confs) in extendConformances.sorted(by: { $0.key < $1.key })
        where structConformances[typeName] == nil && protocols[typeName] == nil {
            let extra = synthesizeProtocolDefaultMethods(
                for: typeName,
                existingMethodNames: methodsByType[typeName] ?? [],
                conformances: confs,
                typeAliases: [:],
                protocols: protocols,
                protocolExtMethods: protocolExtMethods
            )
            if !extra.isEmpty {
                out.append(.extendDecl(ExtendDecl(targetTypeName: typeName, methods: extra)))
            }
        }
        return out
    }

    static func collectMethodsByType(
        in declarations: [Decl],
        protocols: [String: ProtocolDecl]
    ) -> [String: Set<String>] {
        var methodsByType: [String: Set<String>] = [:]
        for decl in declarations {
            switch decl {
                case .structDecl(let s): methodsByType[s.name, default: []].formUnion(s.methods.map(\.name))
                case .enumDecl(let e): methodsByType[e.name, default: []].formUnion(e.methods.map(\.name))
                case .extendDecl(let x) where protocols[x.targetTypeName] == nil:
                    methodsByType[x.targetTypeName, default: []].formUnion(x.methods.map(\.name))
                default: break
            }
        }
        return methodsByType
    }

    /// Validates a primary associated type constraint like `Seq<i64>` against `argName`'s `type Element = ...`
    /// binding (matching `protocol Seq<Element>`'s `genericParams` positionally).
    static func checkPrimaryAssociatedTypeBound(
        argName: String,
        constraint: TypeExpr,
        protocols: [String: ProtocolDecl],
        typeAliasesByType: [String: [String: TypeExpr]],
        requiredBy: String
    ) -> CheckDiagnostic? {
        guard case .named(let protoName, let expectedArgs) = constraint,
            !expectedArgs.isEmpty,
            let proto = protocols[protoName],
            !proto.genericParams.isEmpty
        else { return nil }
        let aliases = typeAliasesByType[argName] ?? [:]
        for (gp, expectedTy) in zip(proto.genericParams, expectedArgs) {
            guard let actualTy = aliases[gp.name] else {
                return CheckDiagnostic(
                    message:
                        "type '\(argName)' does not bind primary associated type '\(gp.name)' required by '\(protoName)' in '\(requiredBy)'",
                    functionName: requiredBy
                )
            }
            if actualTy != expectedTy {
                return CheckDiagnostic(
                    message:
                        "type '\(argName)' binds '\(protoName).\(gp.name)' to '\(actualTy)', expected '\(expectedTy)' required by '\(requiredBy)'",
                    functionName: requiredBy
                )
            }
        }
        return nil
    }

    /// Registers built-in protocol conformances for primitive scalar types, `Span`, `HeapBuf`, and `Str`.
    static func registerBuiltInConformances(into typeConformances: inout [String: [TypeExpr]]) {
        func add(_ typeName: String, _ protos: [String]) {
            var list = typeConformances[typeName] ?? []
            let existing = Set(
                list.compactMap { expr -> String? in
                    if case .named(let n, _) = expr { return n }
                    return nil
                }
            )
            for p in protos where !existing.contains(p) { list.append(.named(name: p, args: [])) }
            typeConformances[typeName] = list
        }

        let seqProtos = ["Sequence", "Collection", "RandomAccessCollection"]
        add("Span", seqProtos + ["MutableCollection", "ExpressibleByArrayLiteral"])
        add("HeapBuf", seqProtos + ["MutableCollection"])
        add(
            "Str",
            seqProtos + [
                "Equatable", "Comparable", "Hashable", "CustomStringConvertible",
                "ExpressibleByStringLiteral", "ExpressibleByStringInterpolation"
            ]
        )
        let unsignedIntProtos = [
            "Equatable", "Comparable", "Hashable", "AdditiveArithmetic", "Numeric", "Strideable",
            "BinaryInteger", "FixedWidthInteger", "UnsignedInteger", "ExpressibleByIntegerLiteral"
        ]
        for prim in ["u8", "u16", "u32", "u64", "u128", "usize"] { add(prim, unsignedIntProtos) }
        let signedIntProtos = [
            "Equatable", "Comparable", "Hashable", "AdditiveArithmetic", "Numeric", "SignedNumeric",
            "Strideable", "BinaryInteger", "FixedWidthInteger", "SignedInteger", "ExpressibleByIntegerLiteral"
        ]
        for prim in ["i8", "i16", "i32", "i64", "i128"] { add(prim, signedIntProtos) }
        let floatProtos = [
            "Equatable", "Comparable", "AdditiveArithmetic", "Numeric", "SignedNumeric",
            "Strideable", "FloatingPoint", "BinaryFloatingPoint", "ExpressibleByIntegerLiteral",
            "ExpressibleByFloatLiteral"
        ]
        for prim in ["f32", "f64"] { add(prim, floatProtos) }
        add("bool", ["Equatable", "Hashable", "ExpressibleByBooleanLiteral"])
    }

    static func callReturnsSpan(_ callee: Expr, ctx: FunctionContext) -> Bool {
        if case .member(.ident("UnsafeRawBuffer"), let m) = callee, m.hasPrefix("makeSpan") {
            return true
        }
        let sig: FunctionSignature? =
            switch callee {
                case .ident(let n):
                    ctx.enclosingType.flatMap { ctx.fnSigs["\($0).\(n)"] } ?? ctx.fnSigs[n]
                case .member(.ident(let base), let m):
                    if let baseTy = ctx.env[base], let owner = structTypeName(baseTy) {
                        ctx.fnSigs["\(owner).\(m)"] ?? ctx.fnSigs["\(base).\(m)"]
                    } else {
                        ctx.fnSigs["\(base).\(m)"]
                    }
                default:
                    nil
            }
        if let ret = sig?.returnType, case .span = ret.unwrappedSecret { return true }
        return false
    }

    static func exprDerivesFromInputSpan(_ expr: Expr, ctx: FunctionContext) -> Bool {
        switch expr {
            case .ident(let name):
                return ctx.spanDerivedFromInputParam.contains(name)
            case .slice(let base, _, _, _):
                return exprDerivesFromInputSpan(base, ctx: ctx)
            case .member(let base, _):
                return exprDerivesFromInputSpan(base, ctx: ctx) || (base == .ident("self") && !ctx.ownsSelf)
            case .ifExpr(_, let thenB, let elseB):
                let tOk = thenB.trailingExpr.map { exprDerivesFromInputSpan($0, ctx: ctx) } ?? true
                let eOk = elseB?.trailingExpr.map { exprDerivesFromInputSpan($0, ctx: ctx) } ?? false
                return tOk && eOk
            case .switchExpr(_, let arms):
                return !arms.isEmpty
                    && arms.allSatisfy { arm in
                        arm.body.trailingExpr.map { exprDerivesFromInputSpan($0, ctx: ctx) } ?? true
                    }
            case .block(let b):
                return b.trailingExpr.map { exprDerivesFromInputSpan($0, ctx: ctx) } ?? false
            case .call(let callee, _, let args) where callReturnsSpan(callee, ctx: ctx):
                if case .member(.ident("UnsafeRawBuffer"), let m) = callee, m.hasPrefix("makeSpan"),
                    ctx.env["self"] != nil, !ctx.ownsSelf
                {
                    return true
                }
                if case .member(let base, _) = callee, case .ident("self") = base { return true }
                let spanArgs = args.filter {
                    if case .ident(let n) = $0.value, let t = ctx.env[n], case .span = t.unwrappedSecret {
                        return true
                    }
                    return exprDerivesFromInputSpan($0.value, ctx: ctx)
                }
                return !spanArgs.isEmpty && spanArgs.allSatisfy { exprDerivesFromInputSpan($0.value, ctx: ctx) }
            default:
                return false
        }
    }
}
