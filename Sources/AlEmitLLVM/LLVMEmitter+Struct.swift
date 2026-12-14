internal import AlCheck
internal import AlParse

/// Composite value (`struct` / `actor`) memory layout, constructors, GEP field loads/stores,
/// and `self` / `mut self` instance method lowering for Lane-2 LLVM IR.
extension LLVMEmitter {
    struct StringPool {
        var defs: [String] = []
        var map: [String: String] = [:]

        mutating func intern(_ rawLiteral: String) -> String {
            let decoded = decodeString(rawLiteral)
            if let existing = map[decoded] { return existing }
            let sym = "@.str.\(defs.count)"
            let utf8 = Array(decoded.utf8)
            var escaped = ""
            for b in utf8 {
                if b >= 0x20 && b <= 0x7E && b != 0x22 && b != 0x5C {
                    escaped.append(Character(UnicodeScalar(b)))
                } else {
                    let hex = String(b, radix: 16, uppercase: true)
                    escaped += hex.count == 1 ? "\\0\(hex)" : "\\\(hex)"
                }
            }
            defs.append("\(sym) = private unnamed_addr constant [\(utf8.count + 1) x i8] c\"\(escaped)\\00\", align 1")
            map[decoded] = sym
            return sym
        }

        mutating func internWithLength(_ rawLiteral: String) -> (symbol: String, byteLen: Int) {
            let decoded = decodeString(rawLiteral)
            let sym = intern(rawLiteral)
            return (sym, decoded.utf8.count)
        }

        /// Interns a constant scalar array literal (`[2, 1, 3, ...]`) into deduplicated read-only `.rodata`
        /// (`private unnamed_addr constant [N x T] [...]`), avoiding stack `alloca` and element-by-element stores.
        mutating func internConstArray(elemTy: AlType, values: [Int64]) -> (symbol: String, count: Int) {
            let elemIR = LLVMEmitter.llvmType(elemTy)
            let bits = LLVMEmitter.bitWidth(elemTy)
            let align = AlEmitLLVMContracts.scalarByteStride(bitWidth: bits)
            let key = "__arr_\(elemIR):\(values.map(String.init).joined(separator: ","))"
            if let existing = map[key] { return (existing, values.count) }
            let sym = "@.arr.\(defs.count)"
            let mask: UInt64? =
                bits <= 32 && elemTy.unwrappedSecret != .i32 && elemTy.unwrappedSecret != .f32
                ? AlEmitLLVMContracts.scalarValueMask(bitWidth: bits)
                : nil
            let items =
                values.map { v -> String in
                    if let mask {
                        return "\(elemIR) \(UInt64(bitPattern: v) & mask)"
                    }
                    return "\(elemIR) \(v)"
                }
                .joined(separator: ", ")
            defs.append(
                "\(sym) = private unnamed_addr constant [\(values.count) x \(elemIR)] [\(items)], align \(align)"
            )
            map[key] = sym
            return (sym, values.count)
        }

        private func decodeString(_ raw: String) -> String {
            var s = raw
            if s.hasPrefix("\""), s.hasSuffix("\""), s.count >= 2 {
                s = String(s.dropFirst().dropLast())
            }
            var out = ""
            var iter = s.makeIterator()
            while let ch = iter.next() {
                if ch == "\\", let next = iter.next() {
                    switch next {
                        case "n": out.append("\n")
                        case "r": out.append("\r")
                        case "t": out.append("\t")
                        case "\"": out.append("\"")
                        case "\\": out.append("\\")
                        case "0": out.append("\0")
                        default:
                            out.append("\\")
                            out.append(next)
                    }
                } else {
                    out.append(ch)
                }
            }
            return out
        }
    }

    static func llvmType(
        _ ty: AlType,
        layouts: [String: StructLayout] = [:],
        enumLayouts: [String: EnumLayout] = [:]
    ) -> String {
        switch ty.unwrappedSecret {
            case .void: return "void"
            case .bool: return "i1"
            case .u8: return "i8"
            case .u16: return "i16"
            case .u32, .i32: return "i32"
            case .u64, .i64, .usize: return "i64"
            case .f32: return "float"
            case .f64: return "double"
            case .span: return "ptr"
            case .fnType: return "{ ptr, ptr }"
            case .simd(let lanes, let elem):
                return "<\(lanes) x \(llvmType(elem, layouts: layouts, enumLayouts: enumLayouts))>"
            case .secret(let inner), .untrusted(let inner):
                return llvmType(inner, layouts: layouts, enumLayouts: enumLayouts)
            case .linear(let name), .structType(let name):
                if enumLayouts[name] != nil { return "%enum.\(name)" }
                return isConcreteStruct(name, layouts: layouts) ? "%struct.\(name)" : "ptr"
            case .enumType(let name):
                return enumLayouts[name] != nil ? "%enum.\(name)" : "ptr"
        }
    }

    static func bitWidth(_ ty: AlType) -> Int {
        switch ty.unwrappedSecret {
            case .bool: return 1
            case .u8: return 8
            case .u16: return 16
            case .u32, .i32, .f32: return 32
            case .u64, .i64, .usize, .f64: return 64
            default: return 64
        }
    }

    static func coerceValue(_ val: String, from src: AlType, to dst: AlType, into ir: inout IRBuilder) -> String {
        if structTypeName(src) != nil || structTypeName(dst) != nil { return val }
        if case .enumType = src.unwrappedSecret { return val }
        if case .enumType = dst.unwrappedSecret { return val }
        if case .simd = src.unwrappedSecret { return val }
        if case .simd = dst.unwrappedSecret { return val }
        if case .fnType = dst.unwrappedSecret { return val }
        if case .fnType = src.unwrappedSecret { return val }
        if dst == .void { return val }
        let srcFloat = src.unwrappedSecret == .f32 || src.unwrappedSecret == .f64
        let dstFloat = dst.unwrappedSecret == .f32 || dst.unwrappedSecret == .f64
        if srcFloat || dstFloat {
            if src.unwrappedSecret == dst.unwrappedSecret { return val }
            let res = ir.fresh("fconv")
            let sIR = llvmType(src)
            let dIR = llvmType(dst)
            if srcFloat && dstFloat {
                let op = src.unwrappedSecret == .f32 ? "fpext" : "fptrunc"
                ir.emit("\(res) = \(op) \(sIR) \(val) to \(dIR)")
            } else if srcFloat {
                let op = dst.isSignedInt ? "fptosi" : "fptoui"
                ir.emit("\(res) = \(op) \(sIR) \(val) to \(dIR)")
            } else {
                let op = src.isSignedInt ? "sitofp" : "uitofp"
                ir.emit("\(res) = \(op) \(sIR) \(val) to \(dIR)")
            }
            return res
        }
        let srcW = bitWidth(src)
        let dstW = bitWidth(dst)
        let coercion = AlEmitLLVMContracts.selectIntCoercionKind(
            srcBits: srcW,
            dstBits: dstW,
            srcSigned: src.isSignedInt
        )
        if coercion == 0 { return val }
        let res = ir.fresh("conv")
        switch coercion {
            case 1: ir.emit("\(res) = zext i\(srcW) \(val) to i\(dstW)")
            case 2: ir.emit("\(res) = sext i\(srcW) \(val) to i\(dstW)")
            default: ir.emit("\(res) = trunc i\(srcW) \(val) to i\(dstW)")
        }
        return res
    }

    static func llvmFloatLiteral(_ value: Double, isF32: Bool) -> String {
        let bits = isF32 ? Double(Float(value)).bitPattern : value.bitPattern
        return "0x" + String(bits, radix: 16, uppercase: true)
    }

    static func resolveTypeExpr(_ ty: TypeExpr) -> AlType {
        switch ty {
            case .secret(let inner), .untrusted(let inner), .linear(let inner), .optional(let inner):
                return resolveTypeExpr(inner)
            case .named(let name, let args):
                switch name {
                    case "bool": return .bool
                    case "void", "Void": return .void
                    case "u8": return .u8
                    case "u16": return .u16
                    case "u32": return .u32
                    case "u64": return .u64
                    case "usize": return .usize
                    case "i32": return .i32
                    case "i64": return .i64
                    case "f32": return .f32
                    case "f64": return .f64
                    case "Span":
                        return .span(args.first.map(resolveTypeExpr) ?? .u8)
                    case "Simd2":
                        return .simd(lanes: 2, elem: args.first.map(resolveTypeExpr) ?? .u64)
                    case "Simd4":
                        return .simd(lanes: 4, elem: args.first.map(resolveTypeExpr) ?? .u32)
                    case "Simd16":
                        return .simd(lanes: 16, elem: args.first.map(resolveTypeExpr) ?? .u8)
                    default:
                        if let spec = specializeTypeName(name, args: args) {
                            return .structType(spec)
                        }
                        return .structType(name)
                }
            case .fnType(_, _, _, let params, let result):
                return .fnType(params: params.map(resolveTypeExpr), returnType: resolveTypeExpr(result))
            default:
                return .i32
        }
    }

    static func structTypeName(_ ty: AlType) -> String? {
        switch ty.unwrappedSecret {
            case .structType(let n), .linear(let n), .enumType(let n): return n
            default: return nil
        }
    }

    static func isConcreteStruct(
        _ name: String,
        layouts: [String: StructLayout],
        visited: Set<String> = []
    ) -> Bool {
        guard !visited.contains(name), let layout = layouts[name], !layout.fields.isEmpty else { return false }
        var nextVisited = visited
        nextVisited.insert(name)
        return layout.fields.allSatisfy { field in
            switch field.type.unwrappedSecret {
                case .bool, .u8, .u16, .u32, .i32, .u64, .i64, .usize, .f32, .f64, .enumType:
                    return true
                case .structType(let inner), .linear(let inner):
                    return isConcreteStruct(inner, layouts: layouts, visited: nextVisited)
                default:
                    return false
            }
        }
    }

    static func emitStructTypeDefinitions(
        _ layouts: [String: StructLayout],
        enumLayouts: [String: EnumLayout] = [:]
    ) -> String {
        var out = ""
        for name in layouts.keys.sorted() where isConcreteStruct(name, layouts: layouts) {
            guard let layout = layouts[name] else { continue }
            let fieldIRs = layout.fields.map { llvmType($0.type, layouts: layouts, enumLayouts: enumLayouts) }
            let body = fieldIRs.joined(separator: ", ")
            out += layout.isPacked ? "%struct.\(name) = type <{ \(body) }>\n" : "%struct.\(name) = type { \(body) }\n"
        }
        if !out.isEmpty { out += "\n" }
        return out
    }

    static func emitStructConstruct(
        typeName: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String {
        guard let layout = ir.structLayouts[typeName], isConcreteStruct(typeName, layouts: ir.structLayouts) else {
            return "undef"
        }
        var current = "undef"
        for (idx, field) in layout.fields.enumerated() {
            let argExpr: Expr? =
                args.first(where: { $0.label == field.name })?.value
                ?? (idx < args.count ? args[idx].value : nil)
            let fieldVal: String
            if let expr = argExpr {
                let raw = emitExpr(expr, hint: field.type, into: &ir)
                fieldVal = coerceValue(
                    raw,
                    from: inferExprType(expr, ir: ir, hint: field.type),
                    to: field.type,
                    into: &ir
                )
            } else {
                fieldVal = "0"
            }
            let next = ir.fresh("st")
            let fTy = llvmType(field.type, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            ir.emit("\(next) = insertvalue %struct.\(typeName) \(current), \(fTy) \(fieldVal), \(idx)")
            current = next
        }
        return current
    }

    static func ensureStructPointer(slot: LocalSlot, into ir: inout IRBuilder) -> String {
        if slot.isPointer { return slot.irName }
        let tyIR = llvmType(slot.type, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let tmp = ir.fresh("self_tmp")
        ir.emit("\(tmp) = alloca \(tyIR)")
        ir.emit("store \(tyIR) \(slot.irName), ptr \(tmp)")
        return tmp
    }

    static func emitMemberAccess(base: Expr, name: String, into ir: inout IRBuilder) -> String {
        if case .ident(let baseName) = base, let slot = ir.locals[baseName], let owner = structTypeName(slot.type) {
            if ir.structLayouts[owner]?.fieldIndex(name) != nil {
                return emitStructFieldLoad(baseName: baseName, fieldName: name, into: &ir)
            }
            if let getterSig = ir.fnSigs["\(owner).__get_\(name)"] {
                let ptr = ensureStructPointer(slot: slot, into: &ir)
                let sym = mangleSymbol("\(owner).__get_\(name)")
                let retIR = llvmType(getterSig.returnType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
                let dst = ir.fresh("prop")
                ir.emit("\(dst) = call \(retIR) @\(sym)(ptr \(ptr))")
                return dst
            }
            return "0"
        }
        let baseTy = inferExprType(base, ir: ir, hint: .void)
        guard let owner = structTypeName(baseTy) else { return "0" }
        let rawVal = emitExpr(base, hint: baseTy, into: &ir)
        if let layout = ir.structLayouts[owner], let idx = layout.fieldIndex(name),
            isConcreteStruct(owner, layouts: ir.structLayouts)
        {
            let extracted = ir.fresh("ext")
            ir.emit("\(extracted) = extractvalue %struct.\(owner) \(rawVal), \(idx)")
            return extracted
        }
        if let getterSig = ir.fnSigs["\(owner).__get_\(name)"] {
            let tyIR = llvmType(baseTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            let tmpPtr = ir.fresh("prop_self")
            ir.emit("\(tmpPtr) = alloca \(tyIR)")
            ir.emit("store \(tyIR) \(rawVal), ptr \(tmpPtr)")
            let sym = mangleSymbol("\(owner).__get_\(name)")
            let retIR = llvmType(getterSig.returnType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            let dst = ir.fresh("prop")
            ir.emit("\(dst) = call \(retIR) @\(sym)(ptr \(tmpPtr))")
            return dst
        }
        return "0"
    }

    static func emitStructFieldLoad(baseName: String, fieldName: String, into ir: inout IRBuilder) -> String {
        guard let slot = ir.locals[baseName],
            let typeName = structTypeName(slot.type),
            let layout = ir.structLayouts[typeName],
            let idx = layout.fieldIndex(fieldName),
            isConcreteStruct(typeName, layouts: ir.structLayouts)
        else { return "0" }

        let fTy = llvmType(layout.fields[idx].type, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        if slot.isPointer {
            let gep = ir.fresh("gep")
            let loaded = ir.fresh("fld")
            ir.emit("\(gep) = getelementptr inbounds %struct.\(typeName), ptr \(slot.irName), i32 0, i32 \(idx)")
            ir.emit("\(loaded) = load \(fTy), ptr \(gep)")
            return loaded
        }
        let extracted = ir.fresh("ext")
        ir.emit("\(extracted) = extractvalue %struct.\(typeName) \(slot.irName), \(idx)")
        return extracted
    }

    static func emitMemberAssign(
        target: String,
        fieldName: String,
        op: AssignOp,
        val: Expr,
        into ir: inout IRBuilder
    ) {
        guard let slot = ir.locals[target],
            slot.isPointer,
            let typeName = structTypeName(slot.type)
        else { return }

        if ir.structLayouts[typeName]?.fieldIndex(fieldName) == nil,
            let setterSig = ir.fnSigs["\(typeName).__set_\(fieldName)"]
        {
            let valTy = setterSig.params.count >= 2 ? setterSig.params[1] : .i32
            let valIR = llvmType(valTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            let rawRhs = emitExpr(val, hint: valTy, into: &ir)
            let rhs = coerceValue(rawRhs, from: inferExprType(val, ir: ir, hint: valTy), to: valTy, into: &ir)
            let finalVal: String
            if op == .set {
                finalVal = rhs
            } else {
                let getSym = mangleSymbol("\(typeName).__get_\(fieldName)")
                let cur = ir.fresh("pcur")
                ir.emit("\(cur) = call \(valIR) @\(getSym)(ptr \(slot.irName))")
                let upd = ir.fresh("pupd")
                let inst: String
                switch op {
                    case .add: inst = "add"
                    case .sub: inst = "sub"
                    case .mul: inst = "mul"
                    case .bitOr: inst = "or"
                    case .bitAnd: inst = "and"
                    case .bitXor: inst = "xor"
                    case .set: inst = "add"
                }
                ir.emit("\(upd) = \(inst) \(valIR) \(cur), \(rhs)")
                finalVal = upd
            }
            let setSym = mangleSymbol("\(typeName).__set_\(fieldName)")
            ir.emit("call void @\(setSym)(ptr \(slot.irName), \(valIR) \(finalVal))")
            return
        }

        guard let layout = ir.structLayouts[typeName],
            let idx = layout.fieldIndex(fieldName),
            isConcreteStruct(typeName, layouts: ir.structLayouts)
        else { return }

        let fType = layout.fields[idx].type
        let fIR = llvmType(fType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let gep = ir.fresh("gep")
        ir.emit("\(gep) = getelementptr inbounds %struct.\(typeName), ptr \(slot.irName), i32 0, i32 \(idx)")

        let rawRhs = emitExpr(val, hint: fType, into: &ir)
        let rhs = coerceValue(rawRhs, from: inferExprType(val, ir: ir, hint: fType), to: fType, into: &ir)
        let isObsTrack =
            layout.isObservable && fieldName != "__obs_version" && fieldName != "__obs_dirty_mask" && idx < 64
        let prevVal: String?
        if op != .set || isObsTrack {
            let cur = ir.fresh("cur")
            ir.emit("\(cur) = load \(fIR), ptr \(gep)")
            prevVal = cur
        } else {
            prevVal = nil
        }

        let newVal: String
        if op == .set {
            newVal = rhs
        } else {
            let res = ir.fresh("upd")
            let inst = assignInstruction(op: op, type: fType)
            ir.emit("\(res) = \(inst) \(fIR) \(prevVal ?? "0"), \(rhs)")
            newVal = res
        }
        ir.emit("store \(fIR) \(newVal), ptr \(gep)")

        if isObsTrack, let oldV = prevVal {
            emitObservableDirtyUpdate(
                ObsDirtyUpdate(
                    typeName: typeName,
                    slotPtr: slot.irName,
                    layout: layout,
                    fieldIndex: idx,
                    fieldType: fType,
                    oldVal: oldV,
                    newVal: newVal
                ),
                into: &ir
            )
        }
    }

    private struct ObsDirtyUpdate {
        let typeName: String
        let slotPtr: String
        let layout: StructLayout
        let fieldIndex: Int
        let fieldType: AlType
        let oldVal: String
        let newVal: String
    }

    private static func assignInstruction(op: AssignOp, type: AlType) -> String {
        let isFloat = type.unwrappedSecret == .f32 || type.unwrappedSecret == .f64
        switch op {
            case .add: return isFloat ? "fadd" : "add"
            case .sub: return isFloat ? "fsub" : "sub"
            case .mul: return isFloat ? "fmul" : "mul"
            case .bitOr: return "or"
            case .bitAnd: return "and"
            case .bitXor: return "xor"
            case .set: return isFloat ? "fadd" : "add"
        }
    }

    private static func emitObservableDirtyUpdate(_ req: ObsDirtyUpdate, into ir: inout IRBuilder) {
        let fIR = llvmType(req.fieldType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let cmp = ir.fresh("obs_chg")
        let baseTy = req.fieldType.unwrappedSecret
        let isScalarEnum: Bool
        if case .enumType(let eName) = baseTy {
            isScalarEnum = ir.enumLayouts[eName]?.cases.allSatisfy({ $0.payloadType == nil }) == true
        } else {
            isScalarEnum = false
        }
        if baseTy == .f32 || baseTy == .f64 {
            ir.emit("\(cmp) = fcmp one \(fIR) \(req.newVal), \(req.oldVal)")
        } else if baseTy.isInt || baseTy == .bool || isScalarEnum {
            ir.emit("\(cmp) = icmp ne \(fIR) \(req.newVal), \(req.oldVal)")
        } else {
            ir.emit("\(cmp) = icmp ne i1 true, false")
        }
        if let vIdx = req.layout.fieldIndex("__obs_version") {
            let vGep = ir.fresh("obs_vgep")
            let vCur = ir.fresh("obs_vcur")
            let vInc = ir.fresh("obs_vinc")
            let vNext = ir.fresh("obs_vnext")
            ir.emit("\(vGep) = getelementptr inbounds %struct.\(req.typeName), ptr \(req.slotPtr), i32 0, i32 \(vIdx)")
            ir.emit("\(vCur) = load i64, ptr \(vGep)")
            ir.emit("\(vInc) = zext i1 \(cmp) to i64")
            ir.emit("\(vNext) = add i64 \(vCur), \(vInc)")
            ir.emit("store i64 \(vNext), ptr \(vGep)")
        }
        if let mIdx = req.layout.fieldIndex("__obs_dirty_mask") {
            let bitMask = UInt64(1) << UInt64(req.fieldIndex)
            let mGep = ir.fresh("obs_mgep")
            let mCur = ir.fresh("obs_mcur")
            let mAdd = ir.fresh("obs_madd")
            let mNext = ir.fresh("obs_mnext")
            ir.emit("\(mGep) = getelementptr inbounds %struct.\(req.typeName), ptr \(req.slotPtr), i32 0, i32 \(mIdx)")
            ir.emit("\(mCur) = load i64, ptr \(mGep)")
            ir.emit("\(mAdd) = select i1 \(cmp), i64 \(bitMask), i64 0")
            ir.emit("\(mNext) = or i64 \(mCur), \(mAdd)")
            ir.emit("store i64 \(mNext), ptr \(mGep)")
        }
    }
}
