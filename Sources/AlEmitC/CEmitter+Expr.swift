internal import AlCheck
internal import AlParse

extension CEmitter {
    static func cType(_ ty: AlType) -> String {
        switch ty.unwrappedSecret {
            case .void: return "void"
            case .bool: return "bool"
            case .u8: return "uint8_t"
            case .u16: return "uint16_t"
            case .u32: return "uint32_t"
            case .u64: return "uint64_t"
            case .usize: return "size_t"
            case .i32: return "int32_t"
            case .i64: return "int64_t"
            case .f32: return "float"
            case .f64: return "double"
            case .span(let elem):
                switch elem.unwrappedSecret {
                    case .u64: return "al_span_u64"
                    case .u32: return "al_span_u32"
                    default: return "al_span_u8"
                }
            case .simd(let lanes, let elem):
                return "\(cType(elem)) __attribute__((vector_size(\(lanes) * sizeof(\(cType(elem))))))"
            case .secret(let inner), .untrusted(let inner): return cType(inner)
            case .linear(let n), .structType(let n), .enumType(let n): return n
            case .fnType: return "void *"
        }
    }

    static func cTypeFromExpr(_ ty: TypeExpr) -> String {
        switch ty {
            case .secret(let inner), .untrusted(let inner), .linear(let inner), .optional(let inner):
                return cTypeFromExpr(inner)
            case .named(let name, let args):
                switch name {
                    case "bool": return "bool"
                    case "u8": return "uint8_t"
                    case "u16": return "uint16_t"
                    case "u32": return "uint32_t"
                    case "u64": return "uint64_t"
                    case "usize": return "size_t"
                    case "i32": return "int32_t"
                    case "i64": return "int64_t"
                    case "Span":
                        if case .named("u64", _) = args.first { return "al_span_u64" }
                        if case .named("u32", _) = args.first { return "al_span_u32" }
                        return "al_span_u8"
                    default: return name
                }
            default:
                return "int32_t"
        }
    }

    static func emitExpr(_ expr: Expr, isCT: Bool, structNames: Set<String> = []) -> String {
        switch expr {
            case .intLit(let val):
                if val == Int64.min { return "((uint64_t)0x8000000000000000ULL)" }
                return (val < 0 || val > 0x7FFF_FFFF) ? "\(UInt64(bitPattern: val))ULL" : "\(val)"
            case .boolLit(let b): return b ? "true" : "false"
            case .charLit(let c): return "\(c)u"
            case .stringLit(let s): return s
            case .ident(let n): return n
            case .member(.ident(let base), let name) where structNames.contains(base):
                return "\(base)__\(name)"
            case .member(let base, let name):
                return "\(emitExpr(base, isCT: isCT, structNames: structNames)).\(name)"
            case .index(let base, let idx):
                return
                    "\(emitExpr(base, isCT: isCT, structNames: structNames)).ptr[\(emitExpr(idx, isCT: isCT, structNames: structNames))]"
            case .slice(let base, let start, let end, let inc):
                let b = emitExpr(base, isCT: isCT, structNames: structNames)
                let lo = start.map { emitExpr($0, isCT: isCT, structNames: structNames) } ?? "0"
                let hiRaw = end.map { emitExpr($0, isCT: isCT, structNames: structNames) } ?? "(\(b).count)"
                let hi = inc ? "((\(hiRaw)) + 1)" : "(\(hiRaw))"
                return "(__typeof__(\(b))){ .ptr = (\(b).ptr + (\(lo))), .count = ((\(hi)) - (\(lo))) }"
            case .range(let lo, let hi, let inc):
                let l = emitExpr(lo, isCT: isCT, structNames: structNames)
                let h = emitExpr(hi, isCT: isCT, structNames: structNames)
                return inc ? "(((\(h)) + 1) - (\(l)))" : "((\(h)) - (\(l)))"
            case .arrayLit, .dictLit, .spread:
                return "0"
            case .unary(let op, let inner): return emitUnary(op, inner: inner, isCT: isCT, structNames: structNames)
            case .binary(let op, let lhs, let rhs):
                return emitBinary(op, lhs: lhs, rhs: rhs, isCT: isCT, structNames: structNames)
            case .cast(let inner, let ty):
                return "((\(cTypeFromExpr(ty)))(\(emitExpr(inner, isCT: isCT, structNames: structNames))))"
            case .ifExpr(let cond, let thenB, let elseB):
                let cStr = emitExpr(cond, isCT: isCT, structNames: structNames)
                let tStr = thenB.trailingExpr.map { emitExpr($0, isCT: isCT, structNames: structNames) } ?? "0"
                let eStr = elseB?.trailingExpr.map { emitExpr($0, isCT: isCT, structNames: structNames) } ?? "0"
                return "((\(cStr)) ? (\(tStr)) : (\(eStr)))"
            case .call(let callee, _, let args):
                let argStr = args.map { emitExpr($0.value, isCT: isCT, structNames: structNames) }
                    .joined(
                        separator: ", "
                    )
                return "\(emitExpr(callee, isCT: isCT, structNames: structNames))(\(argStr))"
            case .moveExpr(let i), .mutExpr(let i), .tryExpr(let i), .tryPropagate(let i):
                return emitExpr(i, isCT: isCT, structNames: structNames)
            default:
                return "0"
        }
    }

    private static func emitUnary(_ op: UnaryOp, inner: Expr, isCT: Bool, structNames: Set<String>) -> String {
        let val = emitExpr(inner, isCT: isCT, structNames: structNames)
        switch op {
            case .neg: return "(-\(val))"
            case .not: return "(!(\(val)))"
            case .bitNot: return "(~(\(val)))"
        }
    }

    private static func emitBinary(
        _ op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        isCT: Bool,
        structNames: Set<String>
    ) -> String {
        let lStr = emitExpr(lhs, isCT: isCT, structNames: structNames)
        let rStr = emitExpr(rhs, isCT: isCT, structNames: structNames)
        switch op {
            case .add, .addWrap: return "(\(lStr) + \(rStr))"
            case .sub, .subWrap: return "(\(lStr) - \(rStr))"
            case .mul, .mulWrap, .mulSat: return "(\(lStr) * \(rStr))"
            case .addSat: return "al_u32_add_sat((uint32_t)(\(lStr)), (uint32_t)(\(rStr)))"
            case .subSat: return "al_u32_sub_sat((uint32_t)(\(lStr)), (uint32_t)(\(rStr)))"
            case .div: return "(\(lStr) / \(rStr))"
            case .mod: return "(\(lStr) % \(rStr))"
            case .shl: return "(\(lStr) << \(rStr))"
            case .shr: return "(\(lStr) >> \(rStr))"
            case .bitAnd: return "(\(lStr) & \(rStr))"
            case .bitOr: return "(\(lStr) | \(rStr))"
            case .bitXor: return "(\(lStr) ^ \(rStr))"
            case .eq, .equiv: return "(\(lStr) == \(rStr))"
            case .ne: return "(\(lStr) != \(rStr))"
            case .lt: return "(\(lStr) < \(rStr))"
            case .le: return "(\(lStr) <= \(rStr))"
            case .gt: return "(\(lStr) > \(rStr))"
            case .ge: return "(\(lStr) >= \(rStr))"
            case .and: return "(\(lStr) && \(rStr))"
            case .or: return "(\(lStr) || \(rStr))"
            case .imply: return "(!(\(lStr)) || (\(rStr)))"
            case .coalesce: return lStr
        }
    }
}
