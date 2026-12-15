internal import AlCheck
internal import AlParse

/// Arbitrary-size enum payload sizing (`{ i8, i64 }` vs `{ i8, [N x i64] }`) and aggregate payload packing/unpacking.
extension LLVMEmitter {
    static func approxTypeSizeBytes(
        _ ty: AlType,
        structLayouts: [String: StructLayout],
        enumLayouts: [String: EnumLayout],
        visited: Set<String> = []
    ) -> Int {
        switch ty.unwrappedSecret {
            case .bool, .u8, .void: return 1
            case .u16: return 2
            case .u32, .i32, .f32: return 4
            case .u64, .i64, .usize, .f64, .fnType: return 8
            case .u128, .i128: return 16
            case .span: return 16
            case .simd(let lanes, let elem):
                return lanes
                    * approxTypeSizeBytes(
                        elem,
                        structLayouts: structLayouts,
                        enumLayouts: enumLayouts,
                        visited: visited
                    )
            case .enumType(let name):
                guard !visited.contains("E:\(name)"), let layout = enumLayouts[name] else { return 16 }
                var next = visited
                next.insert("E:\(name)")
                return 8 + enumPayloadWords(
                    layout,
                    structLayouts: structLayouts,
                    enumLayouts: enumLayouts,
                    visited: next
                )
                    * 8
            case .structType(let name), .linear(let name):
                if let eLayout = enumLayouts[name] {
                    guard !visited.contains("E:\(name)") else { return 16 }
                    var next = visited
                    next.insert("E:\(name)")
                    return 8
                        + enumPayloadWords(
                            eLayout,
                            structLayouts: structLayouts,
                            enumLayouts: enumLayouts,
                            visited: next
                        )
                        * 8
                }
                guard !visited.contains("S:\(name)"), let layout = structLayouts[name], !layout.fields.isEmpty else {
                    return 8
                }
                var next = visited
                next.insert("S:\(name)")
                var offset = 0
                var maxAlign = 1
                for f in layout.fields {
                    let fSize = approxTypeSizeBytes(
                        f.type,
                        structLayouts: structLayouts,
                        enumLayouts: enumLayouts,
                        visited: next
                    )
                    let align = layout.isPacked ? 1 : min(8, max(1, fSize))
                    maxAlign = max(maxAlign, align)
                    offset = (offset + align - 1) & ~(align - 1)
                    offset += fSize
                }
                return max(8, (offset + maxAlign - 1) & ~(maxAlign - 1))
            case .secret(let inner), .untrusted(let inner):
                return approxTypeSizeBytes(
                    inner,
                    structLayouts: structLayouts,
                    enumLayouts: enumLayouts,
                    visited: visited
                )
        }
    }

    static func enumPayloadWords(
        _ layout: EnumLayout,
        structLayouts: [String: StructLayout],
        enumLayouts: [String: EnumLayout],
        visited: Set<String> = []
    ) -> Int {
        var maxBytes = 8
        for c in layout.cases {
            if let pTy = c.payloadType {
                let sz = approxTypeSizeBytes(
                    pTy,
                    structLayouts: structLayouts,
                    enumLayouts: enumLayouts,
                    visited: visited
                )
                if sz > maxBytes { maxBytes = sz }
            }
        }
        return max(1, (maxBytes + 7) / 8)
    }

    static func isAggregatePayload(_ ty: AlType, ir: IRBuilder) -> Bool {
        if let sName = structTypeName(ty),
            isConcreteStruct(sName, layouts: ir.structLayouts) || ir.enumLayouts[sName] != nil
        {
            return true
        }
        if case .enumType = ty.unwrappedSecret { return true }
        if case .simd = ty.unwrappedSecret { return true }
        return false
    }

    static func bindEnumCasePayload(
        enumName: String,
        subVal: String,
        bindName: String,
        payloadType pTy: AlType,
        into ir: inout IRBuilder
    ) {
        guard let layout = ir.enumLayouts[enumName] else { return }
        let words = enumPayloadWords(layout, structLayouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        if words == 1 && !isAggregatePayload(pTy, ir: ir) {
            let rawPayload = ir.fresh("en_pay")
            ir.emit("\(rawPayload) = extractvalue %enum.\(enumName) \(subVal), 1")
            let typedPayload = coerceValue(rawPayload, from: .i64, to: pTy, into: &ir)
            ir.locals[bindName] = LocalSlot(irName: typedPayload, type: pTy, isPointer: false, lenName: nil)
            return
        }
        let slot = ir.fresh("en_unpk")
        let payPtr = ir.fresh("en_pp")
        ir.emit("\(slot) = alloca %enum.\(enumName), align 8")
        ir.emit("store %enum.\(enumName) \(subVal), ptr \(slot)")
        ir.emit("\(payPtr) = getelementptr inbounds %enum.\(enumName), ptr \(slot), i32 0, i32 1")
        if isAggregatePayload(pTy, ir: ir),
            structTypeName(pTy).map({ isConcreteStruct($0, layouts: ir.structLayouts) || ir.enumLayouts[$0] != nil })
                == true
                || {
                    if case .enumType = pTy.unwrappedSecret { return true }
                    return false
                }()
        {
            ir.locals[bindName] = LocalSlot(irName: payPtr, type: pTy, isPointer: true, lenName: nil)
        } else {
            let pIR = llvmType(pTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            let loaded = ir.fresh("en_pv")
            ir.emit("\(loaded) = load \(pIR), ptr \(payPtr)")
            ir.locals[bindName] = LocalSlot(irName: loaded, type: pTy, isPointer: false, lenName: nil)
        }
    }
}
