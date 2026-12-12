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
            case .span: return "al_span_u8"
            case .simd(let lanes, let elem):
                return "\(cType(elem)) __attribute__((vector_size(\(lanes) * sizeof(\(cType(elem))))))"
            case .secret(let inner): return cType(inner)
            case .linear(let n), .structType(let n), .enumType(let n): return n
            case .fnType: return "void *"
        }
    }

    static func cTypeFromExpr(_ ty: TypeExpr) -> String {
        switch ty {
            case .secret(let inner), .linear(let inner), .optional(let inner):
                return cTypeFromExpr(inner)
            case .named(let name, _):
                switch name {
                    case "bool": return "bool"
                    case "u8": return "uint8_t"
                    case "u16": return "uint16_t"
                    case "u32": return "uint32_t"
                    case "u64": return "uint64_t"
                    case "usize": return "size_t"
                    case "i32": return "int32_t"
                    case "i64": return "int64_t"
                    case "Span": return "al_span_u8"
                    default: return name
                }
            default:
                return "int32_t"
        }
    }

    static func emitExpr(_ expr: Expr, isCT: Bool) -> String {
        switch expr {
            case .intLit(let val): return "\(val)"
            case .boolLit(let b): return b ? "true" : "false"
            case .charLit(let c): return "\(c)u"
            case .stringLit(let s): return s
            case .ident(let n): return n
            case .member(let base, let name): return "\(emitExpr(base, isCT: isCT)).\(name)"
            case .index(let base, let idx): return "\(emitExpr(base, isCT: isCT)).ptr[\(emitExpr(idx, isCT: isCT))]"
            case .unary(let op, let inner): return emitUnary(op, inner: inner, isCT: isCT)
            case .binary(let op, let lhs, let rhs): return emitBinary(op, lhs: lhs, rhs: rhs, isCT: isCT)
            case .cast(let inner, let ty): return "((\(cTypeFromExpr(ty)))(\(emitExpr(inner, isCT: isCT))))"
            case .ifExpr(let cond, let thenB, let elseB):
                let cStr = emitExpr(cond, isCT: isCT)
                let tStr = thenB.trailingExpr.map { emitExpr($0, isCT: isCT) } ?? "0"
                let eStr = elseB?.trailingExpr.map { emitExpr($0, isCT: isCT) } ?? "0"
                return "((\(cStr)) ? (\(tStr)) : (\(eStr)))"
            case .call(let callee, _, let args):
                let argStr = args.map { emitExpr($0.value, isCT: isCT) }.joined(separator: ", ")
                return "\(emitExpr(callee, isCT: isCT))(\(argStr))"
            case .moveExpr(let i), .mutExpr(let i), .tryExpr(let i), .tryPropagate(let i):
                return emitExpr(i, isCT: isCT)
            default:
                return "0"
        }
    }

    private static func emitUnary(_ op: UnaryOp, inner: Expr, isCT: Bool) -> String {
        let val = emitExpr(inner, isCT: isCT)
        switch op {
            case .neg: return "(-\(val))"
            case .not: return "(!(\(val)))"
            case .bitNot: return "(~(\(val)))"
        }
    }

    private static func emitBinary(_ op: BinaryOp, lhs: Expr, rhs: Expr, isCT: Bool) -> String {
        let lStr = emitExpr(lhs, isCT: isCT)
        let rStr = emitExpr(rhs, isCT: isCT)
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
