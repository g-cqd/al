internal import AlCheck
internal import AlParse

extension Verifier {
    static func collectProtocolLaws(_ module: ModuleFile) -> [String: [(proto: String, ensures: [Expr])]] {
        var protocols: [String: ProtocolDecl] = [:]
        var conformances: [String: [String]] = [:]
        for decl in module.declarations {
            switch decl {
                case .protocolDecl(let p): protocols[p.name] = p
                case .structDecl(let s):
                    for c in s.conformances {
                        if case .named(let pn, _) = c { conformances[s.name, default: []].append(pn) }
                    }
                case .actorDecl(let a):
                    for c in a.conformances {
                        if case .named(let pn, _) = c { conformances[a.name, default: []].append(pn) }
                    }
                case .extendDecl(let ext):
                    for c in ext.conformances {
                        if case .named(let pn, _) = c { conformances[ext.targetTypeName, default: []].append(pn) }
                    }
                default: break
            }
        }
        var out: [String: [(proto: String, ensures: [Expr])]] = [:]
        func collectReqs(_ protoName: String, visited: inout Set<String>) -> [(String, FunctionDecl)] {
            guard visited.insert(protoName).inserted, let proto = protocols[protoName] else { return [] }
            var reqs = proto.requirements.map { (protoName, $0) }
            for parent in proto.inheritedProtocols {
                if case .named(let parentName, _) = parent {
                    reqs.append(contentsOf: collectReqs(parentName, visited: &visited))
                }
            }
            return reqs
        }
        for (typeName, protoNames) in conformances {
            for protoName in protoNames {
                var visited: Set<String> = []
                for (originProto, req) in collectReqs(protoName, visited: &visited) {
                    guard let ensures = req.spec?.ensures, !ensures.isEmpty else { continue }
                    out["\(typeName).\(req.name)", default: []].append((originProto, ensures))
                }
            }
        }
        return out
    }

    static func gatherObligations(
        fn: FunctionDecl,
        protocolLaws: [(proto: String, ensures: [Expr])],
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) -> [SMTObligation] {
        var obligations = ctx.safetyObligations
        if let ensures = fn.spec?.ensures {
            for (idx, ens) in ensures.enumerated() {
                obligations.append(SMTObligation(name: "ensures[\(idx)]", formula: lowerExpr(ens, env: env, ctx: &ctx)))
            }
        }
        for law in protocolLaws {
            for (idx, ens) in law.ensures.enumerated() {
                obligations.append(
                    SMTObligation(
                        name: "protocol(\(law.proto)).ensures[\(idx)]",
                        formula: lowerExpr(ens, env: env, ctx: &ctx)
                    )
                )
            }
        }
        return obligations
    }

    static func smtSort(for type: AlType) -> String {
        if let width = type.portableBitWidth { return "(_ BitVec \(width))" }
        return "Bool"
    }

    static func bvConst(_ value: Int64, width: Int) -> String {
        let mask: UInt64 = width == 64 ? UInt64.max : ((UInt64(1) << UInt64(width)) - 1)
        let bits = UInt64(bitPattern: value) & mask
        return "(_ bv\(bits) \(width))"
    }

    static func lowerBlock(
        _ block: BlockExpr,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext,
        targetType: AlType
    ) -> String {
        let savedGuardCount = ctx.pathGuard.count
        defer { ctx.pathGuard.removeLast(ctx.pathGuard.count - savedGuardCount) }
        for stmt in block.statements {
            if let returned = lowerStmt(stmt, env: &env, ctx: &ctx, targetType: targetType) {
                return returned
            }
        }
        if let trailing = block.trailingExpr {
            return lowerExpr(trailing, env: env, ctx: &ctx, hint: targetType)
        }
        return bvConst(0, width: targetType.portableBitWidth ?? 32)
    }

    private static func lowerStmt(
        _ stmt: Stmt,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext,
        targetType: AlType
    ) -> String? {
        switch stmt {
            case .letBind(let name, let tyExpr, let val), .asyncLetBind(let name, let tyExpr, let val),
                .varBind(let name, let tyExpr, let val):
                let ty = tyExpr.map(resolveScalarType) ?? inferExprType(val, env: env, hint: targetType)
                let lowered = lowerExpr(val, env: env, ctx: &ctx, hint: ty)
                let sym = ctx.fresh(name)
                ctx.decls.append("(declare-const \(sym) \(smtSort(for: ty)))")
                ctx.assumptions.append("(assert (= \(sym) \(lowered)))")
                env[name] = SMTBinding(smt: sym, type: ty)
                return nil
            case .assign(let target, let op, let val):
                guard let prev = env[target] else { return nil }
                let rhs = lowerExpr(val, env: env, ctx: &ctx, hint: prev.type)
                let combined = lowerAssignOp(op, lhs: prev.smt, rhs: rhs)
                let sym = ctx.fresh(target)
                ctx.decls.append("(declare-const \(sym) \(smtSort(for: prev.type)))")
                ctx.assumptions.append("(assert (= \(sym) \(combined)))")
                env[target] = SMTBinding(smt: sym, type: prev.type)
                return nil
            case .returnStmt(let expr):
                return expr.map { lowerExpr($0, env: env, ctx: &ctx, hint: targetType) }
            case .expr(let expr):
                if case .ifExpr(let cond, let thenB, nil) = expr, blockAlwaysExits(thenB) {
                    let condSMT = lowerExpr(cond, env: env, ctx: &ctx, hint: .bool)
                    ctx.pathGuard.append("(not \(condSMT))")
                    return nil
                }
                _ = lowerExpr(expr, env: env, ctx: &ctx, hint: targetType)
                return nil
            case .forCond(let loop):
                emitLoopTerminationCheck(loop, env: env, ctx: &ctx)
                return nil
            case .forRange(let loop):
                emitForRangeBoundsCheck(loop, env: env, ctx: &ctx)
                return nil
            case .indexAssign(let target, let idx, let val):
                let idxSMT = lowerExpr(idx, env: env, ctx: &ctx, hint: .usize)
                if let lenSym = ctx.spanLengths[target] {
                    ctx.addSafety(name: "span_index_in_bounds", condition: "(bvult \(idxSMT) \(lenSym))")
                }
                let elemTy = ctx.spanElemTypes[target] ?? .u8
                _ = lowerExpr(val, env: env, ctx: &ctx, hint: elemTy)
                return nil
            case .deferStmt, .throwStmt, .memberAssign, .breakStmt, .continueStmt:
                return nil
        }
    }

    private static func blockAlwaysExits(_ block: BlockExpr) -> Bool {
        block.statements.contains { stmt in
            switch stmt {
                case .returnStmt, .throwStmt: return true
                default: return false
            }
        }
    }

    private static func lowerAssignOp(_ op: AssignOp, lhs: String, rhs: String) -> String {
        switch op {
            case .set: return rhs
            case .add: return "(bvadd \(lhs) \(rhs))"
            case .sub: return "(bvsub \(lhs) \(rhs))"
            case .mul: return "(bvmul \(lhs) \(rhs))"
            case .bitOr: return "(bvor \(lhs) \(rhs))"
            case .bitAnd: return "(bvand \(lhs) \(rhs))"
            case .bitXor: return "(bvxor \(lhs) \(rhs))"
        }
    }

    static func inferExprType(_ expr: Expr, env: [String: SMTBinding], hint: AlType) -> AlType {
        switch expr {
            case .ident(let name): return env[name]?.type ?? hint
            case .member(.ident(let base), "len"): return env[base] != nil ? .usize : hint
            case .index(.ident(let base), _):
                if case .span(let elem) = env[base]?.type.unwrappedSecret { return elem }
                return .u8
            case .boolLit: return .bool
            case .charLit: return .u8
            case .intLit: return hint.isInt ? hint : .i32
            case .cast(_, let ty): return resolveScalarType(ty)
            case .call(.member(.ident("RawBuf"), let m), let gArgs, _):
                if m == "load", let first = gArgs.first { return resolveScalarType(first) }
                return m == "load_u8" || m == "str_byte" ? .u8 : .u64
            case .call(.member(.ident("ObjC"), let m), _, _):
                return m == "load_u32" ? .u32 : .u64
            case .binary(let op, let lhs, let rhs):
                switch op {
                    case .eq, .ne, .lt, .le, .gt, .ge, .and, .or, .imply, .equiv: return .bool
                    default:
                        if case .intLit = lhs { return inferExprType(rhs, env: env, hint: hint) }
                        return inferExprType(lhs, env: env, hint: hint)
                }
            case .ifExpr(_, let thenB, _):
                return thenB.trailingExpr.map { inferExprType($0, env: env, hint: hint) } ?? hint
            default:
                return hint
        }
    }

    static func lowerExpr(
        _ expr: Expr,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType = .i32
    ) -> String {
        let width = hint.portableBitWidth ?? 32
        switch expr {
            case .intLit(let val): return bvConst(val, width: width)
            case .boolLit(let b): return b ? "true" : "false"
            case .charLit(let c): return bvConst(Int64(c), width: 8)
            case .ident(let name): return env[name]?.smt ?? name
            case .member(.ident(let base), "len"):
                return ctx.spanLengths[base] ?? bvConst(0, width: width)
            case .index(.ident(let base), let idx):
                let idxSMT = lowerExpr(idx, env: env, ctx: &ctx, hint: .usize)
                if let lenSym = ctx.spanLengths[base] {
                    ctx.addSafety(name: "span_index_in_bounds", condition: "(bvult \(idxSMT) \(lenSym))")
                }
                let elemTy = ctx.spanElemTypes[base] ?? hint
                let sym = ctx.fresh("elem")
                ctx.decls.append("(declare-const \(sym) \(smtSort(for: elemTy)))")
                return sym
            case .unary(let op, let inner):
                let lowered = lowerExpr(inner, env: env, ctx: &ctx, hint: hint)
                switch op {
                    case .neg: return "(bvneg \(lowered))"
                    case .not: return "(not \(lowered))"
                    case .bitNot: return "(bvnot \(lowered))"
                }
            case .cast(let inner, let targetTy):
                return lowerCast(inner: inner, targetTy: targetTy, env: env, ctx: &ctx, hint: hint)
            case .binary(let op, let lhs, let rhs):
                return lowerBinary(op: op, lhs: lhs, rhs: rhs, env: env, ctx: &ctx, hint: hint)
            case .ifExpr(let cond, let thenB, let elseB):
                return lowerIf(cond: cond, thenB: thenB, elseB: elseB, env: env, ctx: &ctx, hint: hint)
            case .call(let callee, let gArgs, let args):
                return lowerCall(callee: callee, genericArgs: gArgs, args: args, env: env, ctx: &ctx, hint: hint)
            case .awaitExpr(let inner), .moveExpr(let inner), .mutExpr(let inner), .tryExpr(let inner),
                .tryPropagate(let inner):
                return lowerExpr(inner, env: env, ctx: &ctx, hint: hint)
            default:
                return bvConst(0, width: width)
        }
    }

    private static func lowerCall(
        callee: Expr,
        genericArgs: [TypeExpr],
        args: [CallArg],
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String {
        if case .member(.ident("reflect"), "declassify") = callee, let first = args.first {
            return lowerExpr(first.value, env: env, ctx: &ctx, hint: hint)
        }
        if case .member(.ident("RawBuf"), let m) = callee {
            let w: Int
            if m == "load", let first = genericArgs.first {
                w = resolveScalarType(first).portableBitWidth ?? 64
            } else {
                w = (m == "load_u8" || m == "str_byte") ? 8 : 64
            }
            let sym = ctx.fresh("rb")
            ctx.decls.append("(declare-const \(sym) (_ BitVec \(w)))")
            return sym
        }
        let key: String?
        if case .ident(let fnName) = callee {
            if let enc = ctx.enclosingType, ctx.functions["\(enc).\(fnName)"] != nil {
                key = "\(enc).\(fnName)"
            } else {
                key = fnName
            }
        } else if case .member(.ident(let typeName), let methodName) = callee {
            key = "\(typeName).\(methodName)"
        } else if case .member(.genericType(let typeName, let gArgs), let methodName) = callee {
            let parts = gArgs.compactMap { arg -> String? in
                switch arg {
                    case .intConstant(let v): return "\(v)"
                    case .named(let n, let inner) where inner.isEmpty: return n
                    default: return nil
                }
            }
            let spec =
                parts.count == gArgs.count && !parts.isEmpty
                ? "\(typeName)__\(parts.joined(separator: "__"))" : typeName
            key = ctx.functions["\(spec).\(methodName)"] != nil ? "\(spec).\(methodName)" : "\(typeName).\(methodName)"
        } else {
            key = nil
        }
        if let key, let entry = ctx.functions[key], !entry.decl.isNative, ctx.inlineDepth < 4 {
            var subEnv: [String: SMTBinding] = [:]
            for (param, (arg, pTy)) in zip(entry.decl.params, zip(args, entry.sig.params)) {
                let lowered = lowerExpr(arg.value, env: env, ctx: &ctx, hint: pTy)
                subEnv[param.name] = SMTBinding(smt: lowered, type: pTy)
            }
            let prevEnc = ctx.enclosingType
            if key.contains(".") { ctx.enclosingType = String(key.split(separator: ".").first ?? "") }
            ctx.inlineDepth += 1
            let res = lowerBlock(entry.decl.body, env: &subEnv, ctx: &ctx, targetType: entry.sig.returnType)
            ctx.inlineDepth -= 1
            ctx.enclosingType = prevEnc
            return res
        }
        return bvConst(0, width: hint.portableBitWidth ?? 32)
    }
}
