public import AlCheck
internal import AlParse

extension LLVMEmitter {
    /// Emits a full LLVM IR module plus portable C11-ABI wrapper thunks (`al_cabi_<sym>`)
    /// so Swift / C callers across macOS, iOS, iOS Simulator, and Linux never hit LLVM-vs-Clang
    /// aggregate return (`throws(E)` / large struct) ABI mismatches.
    public static func emitWithCABIThunks(
        _ checked: CheckedModule,
        platform: TargetPlatform = .host,
        debugSourcePath: String? = nil
    ) -> String {
        let baseIR = emit(checked, platform: platform, debugSourcePath: debugSourcePath)
        let thunks = emitCABIThunksSection(checked)
        guard !thunks.isEmpty else { return baseIR }
        return baseIR + "\n; === Portable C11 ABI Thunks (AlBindgenSwift) ===\n" + thunks
    }

    private static func emitCABIThunksSection(_ checked: CheckedModule) -> String {
        let layouts = checked.structLayouts
        let enums = checked.enumLayouts
        var out = ""
        let startIdx = checked.module.localDeclStartIndex
        for decl in checked.module.declarations.dropFirst(startIdx) {
            switch decl {
                case .function(let fn)
                where fn.visibility == .public && !fn.isNative && fn.genericParams.isEmpty:
                    if let sig = checked.functionTypes[fn.name] {
                        out += emitOneCABIThunk(
                            internalSym: fn.name,
                            cabiSym: "al_cabi_\(fn.name)",
                            fn: fn,
                            sig: sig,
                            layouts: layouts,
                            enums: enums
                        )
                    }
                case .structDecl(let sd)
                where sd.visibility == .public && sd.genericParams.isEmpty:
                    for m in sd.methods
                    where m.visibility == .public && !m.isNative && m.genericParams.isEmpty
                        && !m.name.hasPrefix("__")
                    {
                        let q = "\(sd.name).\(m.name)"
                        if let sig = checked.functionTypes[q] {
                            let sym = mangleSymbol(q)
                            out += emitOneCABIThunk(
                                internalSym: sym,
                                cabiSym: "al_cabi_\(sym)",
                                fn: m,
                                sig: sig,
                                layouts: layouts,
                                enums: enums
                            )
                        }
                    }
                default:
                    continue
            }
        }
        return out
    }

    private static func emitOneCABIThunk(
        internalSym: String,
        cabiSym: String,
        fn: FunctionDecl,
        sig: FunctionSignature,
        layouts: [String: StructLayout],
        enums: [String: EnumLayout]
    ) -> String {
        guard isCABISupported(fn: fn, sig: sig, layouts: layouts, enums: enums) else { return "" }

        var paramDecls: [String] = []
        var callArgs: [String] = []
        var setupLines: [String] = []

        for (idx, (p, ty)) in zip(fn.params, sig.params).enumerated() {
            let pName = "%p\(idx)"
            if case .span = ty.unwrappedSecret {
                paramDecls.append("ptr \(pName)_ptr")
                paramDecls.append("i64 \(pName)_len")
                callArgs.append("ptr \(pName)_ptr")
                callArgs.append("i64 \(pName)_len")
            } else if p.name == "self", structTypeName(ty) != nil {
                paramDecls.append("ptr \(pName)")
                callArgs.append("ptr \(pName)")
            } else if let sName = structTypeName(ty), isConcreteStruct(sName, layouts: layouts) {
                paramDecls.append("ptr \(pName)")
                let loaded = "%ld\(idx)"
                setupLines.append("  \(loaded) = load %struct.\(sName), ptr \(pName)")
                callArgs.append("%struct.\(sName) \(loaded)")
            } else {
                let irTy = llvmType(ty, layouts: layouts, enumLayouts: enums)
                paramDecls.append("\(irTy) \(pName)")
                callArgs.append("\(irTy) \(pName)")
            }
        }

        if let thrownTy = sig.thrownType {
            return emitThrowingCABIThunk(
                CABIThunkInfo(
                    internalSym: internalSym,
                    cabiSym: cabiSym,
                    paramDecls: paramDecls,
                    callArgs: callArgs,
                    setupLines: setupLines,
                    returnType: sig.returnType,
                    thrownType: thrownTy
                ),
                layouts: layouts,
                enums: enums
            )
        }

        if let retStruct = structTypeName(sig.returnType), isConcreteStruct(retStruct, layouts: layouts) {
            var allParams = paramDecls
            allParams.append("ptr %__out_ret")
            var body = setupLines
            body.append("  %res = call %struct.\(retStruct) @\(internalSym)(\(callArgs.joined(separator: ", ")))")
            body.append("  store %struct.\(retStruct) %res, ptr %__out_ret")
            body.append("  ret void")
            return """
                define void @\(cabiSym)(\(allParams.joined(separator: ", "))) {
                entry:
                \(body.joined(separator: "\n"))
                }

                """
        }

        let retIR = llvmType(sig.returnType, layouts: layouts, enumLayouts: enums)
        var body = setupLines
        if sig.returnType == .void {
            body.append("  call void @\(internalSym)(\(callArgs.joined(separator: ", ")))")
            body.append("  ret void")
        } else {
            body.append("  %res = call \(retIR) @\(internalSym)(\(callArgs.joined(separator: ", ")))")
            body.append("  ret \(retIR) %res")
        }
        return """
            define \(retIR) @\(cabiSym)(\(paramDecls.joined(separator: ", "))) {
            entry:
            \(body.joined(separator: "\n"))
            }

            """
    }

    private struct CABIThunkInfo {
        let internalSym: String
        let cabiSym: String
        let paramDecls: [String]
        let callArgs: [String]
        let setupLines: [String]
        let returnType: AlType
        let thrownType: AlType
    }

    private static func emitThrowingCABIThunk(
        _ info: CABIThunkInfo,
        layouts: [String: StructLayout],
        enums: [String: EnumLayout]
    ) -> String {
        var allParams = info.paramDecls
        let hasOkOut = info.returnType != .void
        if hasOkOut { allParams.append("ptr %__out_ok") }
        allParams.append("ptr %__out_err")

        let aggTy = throwingReturnIRType(
            returnType: info.returnType,
            thrownType: info.thrownType,
            layouts: layouts,
            enumLayouts: enums
        )
        let errIR = llvmType(info.thrownType, layouts: layouts, enumLayouts: enums)
        var body = info.setupLines
        body.append("  %agg = call \(aggTy) @\(info.internalSym)(\(info.callArgs.joined(separator: ", ")))")
        body.append("  %tag = extractvalue \(aggTy) %agg, 0")
        body.append("  %is_err = icmp ne i8 %tag, 0")
        body.append("  br i1 %is_err, label %on_err, label %on_ok")
        body.append("on_ok:")
        if hasOkOut {
            let okIR = llvmType(info.returnType, layouts: layouts, enumLayouts: enums)
            body.append("  %okv = extractvalue \(aggTy) %agg, 1")
            body.append("  store \(okIR) %okv, ptr %__out_ok")
        }
        body.append("  ret i8 0")
        body.append("on_err:")
        let errIdx = hasOkOut ? 2 : 1
        body.append("  %errv = extractvalue \(aggTy) %agg, \(errIdx)")
        if case .enumType(let eName) = info.thrownType.unwrappedSecret, enums[eName] != nil {
            body.append("  %etag = extractvalue %enum.\(eName) %errv, 0")
            body.append("  store i8 %etag, ptr %__out_err")
        } else {
            body.append("  store \(errIR) %errv, ptr %__out_err")
        }
        body.append("  ret i8 1")

        return """
            define i8 @\(info.cabiSym)(\(allParams.joined(separator: ", "))) {
            entry:
            \(body.joined(separator: "\n"))
            }

            """
    }

    private static func isCABISupported(
        fn: FunctionDecl,
        sig: FunctionSignature,
        layouts: [String: StructLayout],
        enums: [String: EnumLayout]
    ) -> Bool {
        if fn.isAsync { return false }
        for ty in sig.params where !isCABIType(ty, layouts: layouts, enums: enums, allowSpan: true) {
            return false
        }
        if sig.returnType != .void, !isCABIType(sig.returnType, layouts: layouts, enums: enums, allowSpan: false) {
            return false
        }
        if let thrown = sig.thrownType, !isCABIType(thrown, layouts: layouts, enums: enums, allowSpan: false) {
            return false
        }
        return true
    }

    private static func isCABIType(
        _ ty: AlType,
        layouts: [String: StructLayout],
        enums: [String: EnumLayout],
        allowSpan: Bool
    ) -> Bool {
        switch ty.unwrappedSecret {
            case .bool, .u8, .u16, .u32, .i32, .u64, .i64, .usize, .u128, .i128, .f32, .f64:
                return true
            case .structType("Str"):
                return true
            case .span(let elem):
                return allowSpan && (elem.unwrappedSecret.isInt || elem.unwrappedSecret == .f32)
            case .structType(let n), .linear(let n):
                return isConcreteStruct(n, layouts: layouts)
            case .enumType(let n):
                return enums[n] != nil
            default:
                return false
        }
    }
}
