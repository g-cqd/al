internal import AlCheck
internal import AlParse

/// Direct LLVM literal and constant-aggregate lowering for `let` / `static let` constants (Slice S1 LLVM handoff).
///
/// Whenever a constant's initializer is a literal, negated literal, enum unit case, chain of constants,
/// or memberwise struct construction of constant literals, uses emit the exact LLVM constant value
/// (e.g. `255`, `{ i8 255, i8 0, i8 0 }`) directly at the constant's declared type — eliminating the
/// `call @Owner____const_name()` carrier call completely even at `-O0`. Complex initializers (such as
/// custom `init(...)` bodies) transparently fall back to the `alwaysinline` carrier function.
extension LLVMEmitter {
    struct ConstantEntry {
        let type: AlType
        let expr: Expr
    }

    static func collectConstantInitializers(in checked: CheckedModule) -> [String: ConstantEntry] {
        var out: [String: ConstantEntry] = [:]
        func record(_ fn: FunctionDecl, owner: String?) {
            guard fn.name.hasPrefix(Parser.constantPrefix), fn.params.isEmpty,
                fn.body.statements.isEmpty, let trailing = fn.body.trailingExpr
            else { return }
            let key = owner.map { "\($0).\(fn.name)" } ?? fn.name
            guard let sig = checked.functionTypes[key] else { return }
            out[key] = ConstantEntry(type: sig.returnType, expr: trailing)
        }
        for decl in checked.module.declarations {
            switch decl {
                case .function(let fn): record(fn, owner: nil)
                case .structDecl(let s): for m in s.methods { record(m, owner: s.name) }
                case .enumDecl(let e): for m in e.methods { record(m, owner: e.name) }
                case .actorDecl(let a): for m in a.methods { record(m, owner: a.name) }
                case .extendDecl(let ext): for m in ext.methods { record(m, owner: ext.targetTypeName) }
                default: break
            }
        }
        return out
    }

    /// Emits a use of constant `key` (`__const_x` or `Owner.__const_x`), folding directly to an LLVM
    /// literal or constant struct aggregate whenever possible, else falling back to the `alwaysinline` carrier.
    static func emitConstantUse(
        key: String,
        name: String,
        sig: FunctionSignature,
        into ir: inout IRBuilder
    ) -> String {
        if let entry = ir.constantValues[key],
            let folded = tryFoldConstant(entry.expr, as: entry.type, into: &ir, depth: 0)
        {
            return folded
        }
        let retIR = llvmType(sig.returnType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let sym = mangleSymbol(key)
        let dst = ir.fresh("c_\(name)")
        ir.emit("\(dst) = call \(retIR) @\(sym)()")
        return dst
    }

    private static func tryFoldConstant(
        _ expr: Expr,
        as expectedType: AlType,
        into ir: inout IRBuilder,
        depth: Int
    ) -> String? {
        guard depth < 16 else { return nil }
        let unwrapped = expectedType.unwrappedSecret
        switch expr {
            case .intLit(let val):
                if unwrapped == .f32 || unwrapped == .f64 {
                    return llvmFloatLiteral(Double(val), isF32: unwrapped == .f32)
                }
                return isIntegerType(unwrapped) ? "\(val)" : nil
            case .bigIntLit(let val):
                return isIntegerType(unwrapped) ? val.description : nil
            case .floatLit(let val):
                guard unwrapped == .f32 || unwrapped == .f64 else { return nil }
                return llvmFloatLiteral(val, isF32: unwrapped == .f32)
            case .boolLit(let b):
                return unwrapped == .bool ? (b ? "true" : "false") : nil
            case .charLit(let ch):
                return isIntegerType(unwrapped) ? "\(ch)" : nil
            case .stringLit(let raw):
                return ir.stringPool.intern(raw)
            case .unary(.neg, .intLit(let val)):
                if unwrapped == .f32 || unwrapped == .f64 {
                    return llvmFloatLiteral(-Double(val), isF32: unwrapped == .f32)
                }
                guard isIntegerType(unwrapped), val != Int64.min else { return nil }
                return "\(-val)"
            case .unary(.neg, .floatLit(let val)):
                guard unwrapped == .f32 || unwrapped == .f64 else { return nil }
                return llvmFloatLiteral(-val, isF32: unwrapped == .f32)
            case .unary(.not, .boolLit(let b)):
                return unwrapped == .bool ? (b ? "false" : "true") : nil
            case .ident(let refName):
                // Initializers are closed (sibling constants already qualified); bare ident is a module constant.
                guard let target = ir.constantValues["\(Parser.constantPrefix)\(refName)"],
                    target.type.unwrappedSecret == unwrapped
                else { return nil }
                return tryFoldConstant(target.expr, as: target.type, into: &ir, depth: depth + 1)
            case .member(.ident(let owner), let memberName):
                return tryFoldMemberConstant(owner: owner, member: memberName, as: unwrapped, into: &ir, depth: depth)
            case .call(.ident(let structName), let genArgs, let args) where genArgs.isEmpty:
                return tryFoldStructAggregate(
                    structName: structName,
                    args: args,
                    as: unwrapped,
                    into: &ir,
                    depth: depth
                )
            default:
                return nil
        }
    }

    private static func tryFoldMemberConstant(
        owner: String,
        member: String,
        as unwrapped: AlType,
        into ir: inout IRBuilder,
        depth: Int
    ) -> String? {
        if let eLayout = ir.enumLayouts[owner], let c = eLayout.case(member), c.payloadType == nil,
            case .enumType(owner) = unwrapped
        {
            let words = enumPayloadWords(eLayout, structLayouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            return words == 1 ? "{ i8 \(c.tag), i64 0 }" : "{ i8 \(c.tag), [\(words) x i64] zeroinitializer }"
        }
        guard let target = ir.constantValues["\(owner).\(Parser.constantPrefix)\(member)"],
            target.type.unwrappedSecret == unwrapped
        else { return nil }
        return tryFoldConstant(target.expr, as: target.type, into: &ir, depth: depth + 1)
    }

    private static func tryFoldStructAggregate(
        structName: String,
        args: [CallArg],
        as unwrapped: AlType,
        into ir: inout IRBuilder,
        depth: Int
    ) -> String? {
        guard case .structType(structName) = unwrapped,
            let layout = ir.structLayouts[structName],
            !layout.fields.isEmpty,
            // Only fold pure memberwise literal constructions (never bypass custom `init` bodies!).
            ir.fnSigs["\(structName).init"] == nil,
            args.count == layout.fields.count
        else { return nil }

        var exprByField: [String: Expr] = [:]
        for (idx, arg) in args.enumerated() {
            let fieldName = arg.label ?? layout.fields[idx].name
            guard exprByField[fieldName] == nil else { return nil }
            exprByField[fieldName] = arg.value
        }

        var parts: [String] = []
        parts.reserveCapacity(layout.fields.count)
        for field in layout.fields {
            guard let fExpr = exprByField[field.name],
                let fVal = tryFoldConstant(fExpr, as: field.type, into: &ir, depth: depth + 1)
            else { return nil }
            let fIRTy = llvmType(field.type, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            parts.append("\(fIRTy) \(fVal)")
        }
        return "{ \(parts.joined(separator: ", ")) }"
    }

    private static func isIntegerType(_ ty: AlType) -> Bool {
        switch ty {
            case .u8, .u16, .u32, .u64, .u128, .i32, .i64, .i128, .usize: return true
            default: return false
        }
    }
}
