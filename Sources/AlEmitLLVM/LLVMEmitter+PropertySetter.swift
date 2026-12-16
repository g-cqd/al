internal import AlCheck
internal import AlParse

extension LLVMEmitter {
    static func emitPropertySetterAssign(
        receiverPtr: String,
        typeName: String,
        fieldName: String,
        op: AssignOp,
        val: Expr,
        into ir: inout IRBuilder
    ) {
        guard let setterSig = ir.fnSigs["\(typeName).__set_\(fieldName)"] else { return }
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
            ir.emit("\(cur) = call \(valIR) @\(getSym)(ptr \(receiverPtr))")
            finalVal = emitCompoundAssignValue(op: op, type: valTy, lhs: cur, rhs: rhs, into: &ir)
        }
        let setSym = mangleSymbol("\(typeName).__set_\(fieldName)")
        ir.emit("call void @\(setSym)(ptr \(receiverPtr), \(valIR) \(finalVal))")
    }
}
