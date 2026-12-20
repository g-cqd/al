internal import AlCheck
internal import AlParse

/// Direct Objective-C runtime & Apple Silicon Metal C-ABI lowering (`objc_msgSend`, `objc_getClass`,
/// `sel_registerName`, `MTLCreateSystemDefaultDevice`) — zero Swift bridge, matching Rust's `objc2-metal`.
extension LLVMEmitter {
    static func emitObjCHeader(_ needsObjC: Bool, platform: TargetPlatform = .host) -> String {
        guard needsObjC else { return "" }
        if platform.isLinux {
            return """
                define internal ptr @MTLCreateSystemDefaultDevice() { ret ptr null }
                define internal ptr @objc_getClass(ptr %0) { ret ptr null }
                define internal ptr @sel_registerName(ptr %0) { ret ptr null }
                define internal ptr @objc_msgSend(ptr %0, ptr %1, ...) { ret ptr null }
                define internal ptr @objc_autoreleasePoolPush() { ret ptr null }
                define internal void @objc_autoreleasePoolPop(ptr %0) { ret void }

                """
        }
        return """
            declare ptr @MTLCreateSystemDefaultDevice()
            declare ptr @objc_getClass(ptr)
            declare ptr @sel_registerName(ptr)
            declare ptr @objc_msgSend(ptr, ptr, ...)
            declare ptr @objc_autoreleasePoolPush()
            declare void @objc_autoreleasePoolPop(ptr)

            """
    }

    static func tryEmitObjCCall(method: String, args: [CallArg], into ir: inout IRBuilder) -> String? {
        ir.runtime.needsObjC = true
        if let res = emitObjCCore(method: method, args: args, into: &ir) { return res }
        if let res = emitObjCWindowAndFP(method: method, args: args, into: &ir) { return res }
        return emitObjCDispatchAndMem(method: method, args: args, into: &ir)
    }

    private static func emitObjCCore(method: String, args: [CallArg], into ir: inout IRBuilder) -> String? {
        switch method {
            case "cls":
                guard let nameExpr = args.first?.value else { return "0" }
                let cstr = emitExpr(nameExpr, hint: .span(.u8), into: &ir)
                let cls = ir.fresh("ocls")
                let asInt = ir.fresh("ocls_i")
                ir.emit("\(cls) = call ptr @objc_getClass(ptr \(cstr))")
                ir.emit("\(asInt) = ptrtoint ptr \(cls) to i64")
                return asInt
            case "metal_device":
                let dev = ir.fresh("mtl_dev")
                let asInt = ir.fresh("mtl_dev_i")
                ir.emit("\(dev) = call ptr @MTLCreateSystemDefaultDevice()")
                ir.emit("\(asInt) = ptrtoint ptr \(dev) to i64")
                return asInt
            case "nsstring":
                guard let strExpr = args.first?.value else { return "0" }
                let cstr = emitExpr(strExpr, hint: .span(.u8), into: &ir)
                let clsSym = ir.stringPool.intern("\"NSString\"")
                let selSym = ir.stringPool.intern("\"stringWithUTF8String:\"")
                let cls = ir.fresh("ns_cls")
                let sel = ir.fresh("ns_sel")
                let obj = ir.fresh("ns_str")
                let asInt = ir.fresh("ns_i")
                ir.emit("\(cls) = call ptr @objc_getClass(ptr \(clsSym))")
                ir.emit("\(sel) = call ptr @sel_registerName(ptr \(selSym))")
                ir.emit("\(obj) = call ptr (ptr, ptr, ptr) @objc_msgSend(ptr \(cls), ptr \(sel), ptr \(cstr))")
                ir.emit("\(asInt) = ptrtoint ptr \(obj) to i64")
                return asInt
            case "msg0", "msg1", "msg2", "msg3", "msg4":
                return emitObjCMsgReturningPtr(method: method, args: args, into: &ir)
            case "void0", "void1", "void2", "void3":
                return emitObjCMsgVoid(method: method, args: args, into: &ir)
            default:
                return nil
        }
    }

    private static func emitObjCDispatchAndMem(method: String, args: [CallArg], into ir: inout IRBuilder) -> String? {
        switch method {
            case "set_bytes_u32":
                guard args.count >= 3 else { return "0" }
                let enc = emitIntToPtr(args[0].value, into: &ir)
                let rawV = emitExpr(args[1].value, hint: .u32, into: &ir)
                let v32 = coerceValue(rawV, from: inferExprType(args[1].value, ir: ir, hint: .u32), to: .u32, into: &ir)
                let idx = emitU64(args[2].value, into: &ir)
                let slot = ir.fresh("mtl_u32")
                let sel = ir.fresh("sel_sb")
                let selStr = ir.stringPool.intern("\"setBytes:length:atIndex:\"")
                ir.emit("\(slot) = alloca i32, align 4")
                ir.emit("store i32 \(v32), ptr \(slot)")
                ir.emit("\(sel) = call ptr @sel_registerName(ptr \(selStr))")
                ir.emit(
                    "call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr \(enc), ptr \(sel), ptr \(slot), i64 4, i64 \(idx))"
                )
                return "0"
            case "dispatch_1d":
                guard args.count >= 3 else { return "0" }
                let enc = emitIntToPtr(args[0].value, into: &ir)
                let groups = emitU64(args[1].value, into: &ir)
                let threads = emitU64(args[2].value, into: &ir)
                return emitMTLDispatch(enc: enc, gx: groups, gy: "1", tx: threads, ty: "1", into: &ir)
            case "dispatch_2d":
                guard args.count >= 5 else { return "0" }
                let enc = emitIntToPtr(args[0].value, into: &ir)
                let gx = emitU64(args[1].value, into: &ir)
                let gy = emitU64(args[2].value, into: &ir)
                let tx = emitU64(args[3].value, into: &ir)
                let ty = emitU64(args[4].value, into: &ir)
                return emitMTLDispatch(enc: enc, gx: gx, gy: gy, tx: tx, ty: ty, into: &ir)
            case "compile_library":
                guard args.count >= 2 else { return "0" }
                let dev = emitIntToPtr(args[0].value, into: &ir)
                let src = emitU64(args[1].value, into: &ir)
                let errSlot = ir.fresh("mtl_err_slot")
                let selStr = ir.stringPool.intern("\"newLibraryWithSource:options:error:\"")
                let sel = ir.fresh("sel_lib")
                let lib = ir.fresh("mtl_lib")
                let asInt = ir.fresh("mtl_lib_i")
                ir.emit("\(errSlot) = alloca ptr, align 8")
                ir.emit("store ptr null, ptr \(errSlot), align 8")
                ir.emit("\(sel) = call ptr @sel_registerName(ptr \(selStr))")
                ir.emit(
                    "\(lib) = call ptr (ptr, ptr, i64, i64, ptr) @objc_msgSend(ptr \(dev), ptr \(sel), i64 \(src), i64 0, ptr \(errSlot))"
                )
                ir.emit("\(asInt) = ptrtoint ptr \(lib) to i64")
                return asInt
            default:
                return emitObjCMemoryAccess(method: method, args: args, into: &ir)
        }
    }

    private static func emitObjCMemoryAccess(method: String, args: [CallArg], into ir: inout IRBuilder) -> String? {
        switch method {
            case "load_u32":
                guard args.count >= 2 else { return "0" }
                let ptr = emitIntToPtr(args[0].value, into: &ir)
                let idx = emitU64(args[1].value, into: &ir)
                let gep = ir.fresh("um_p")
                let val = ir.fresh("um_v")
                ir.emit("\(gep) = getelementptr inbounds i32, ptr \(ptr), i64 \(idx)")
                ir.emit("\(val) = load i32, ptr \(gep), align 4")
                return val
            case "store_u32":
                guard args.count >= 3 else { return "0" }
                let ptr = emitIntToPtr(args[0].value, into: &ir)
                let idx = emitU64(args[1].value, into: &ir)
                let rawV = emitExpr(args[2].value, hint: .u32, into: &ir)
                let v32 = coerceValue(rawV, from: inferExprType(args[2].value, ir: ir, hint: .u32), to: .u32, into: &ir)
                let gep = ir.fresh("um_sp")
                ir.emit("\(gep) = getelementptr inbounds i32, ptr \(ptr), i64 \(idx)")
                ir.emit("store i32 \(v32), ptr \(gep), align 4")
                return "0"
            case "load_f32":
                guard args.count >= 2 else { return "0.0" }
                let ptr = emitIntToPtr(args[0].value, into: &ir)
                let idx = emitU64(args[1].value, into: &ir)
                let gep = ir.fresh("um_fp")
                let val = ir.fresh("um_fv")
                ir.emit("\(gep) = getelementptr inbounds float, ptr \(ptr), i64 \(idx)")
                ir.emit("\(val) = load float, ptr \(gep), align 4")
                return val
            case "store_f32":
                guard args.count >= 3 else { return "0" }
                let ptr = emitIntToPtr(args[0].value, into: &ir)
                let idx = emitU64(args[1].value, into: &ir)
                let rawV = emitExpr(args[2].value, hint: .f32, into: &ir)
                let vf = coerceValue(rawV, from: inferExprType(args[2].value, ir: ir, hint: .f32), to: .f32, into: &ir)
                let gep = ir.fresh("um_sfp")
                ir.emit("\(gep) = getelementptr inbounds float, ptr \(ptr), i64 \(idx)")
                ir.emit("store float \(vf), ptr \(gep), align 4")
                return "0"
            default:
                return nil
        }
    }

    private static func emitObjCMsgReturningPtr(method: String, args: [CallArg], into ir: inout IRBuilder) -> String {
        guard args.count >= 2 else { return "0" }
        let obj = emitIntToPtr(args[0].value, into: &ir)
        let selStr = emitExpr(args[1].value, hint: .span(.u8), into: &ir)
        let sel = ir.fresh("osel")
        ir.emit("\(sel) = call ptr @sel_registerName(ptr \(selStr))")
        let res = ir.fresh("ores")
        let asInt = ir.fresh("oint")
        switch method {
            case "msg0":
                ir.emit("\(res) = call ptr (ptr, ptr) @objc_msgSend(ptr \(obj), ptr \(sel))")
            case "msg1":
                let a = emitU64(args[2].value, into: &ir)
                ir.emit("\(res) = call ptr (ptr, ptr, i64) @objc_msgSend(ptr \(obj), ptr \(sel), i64 \(a))")
            case "msg2":
                let a = emitU64(args[2].value, into: &ir)
                let b = emitU64(args[3].value, into: &ir)
                ir.emit(
                    "\(res) = call ptr (ptr, ptr, i64, i64) @objc_msgSend(ptr \(obj), ptr \(sel), i64 \(a), i64 \(b))"
                )
            case "msg3":
                let a = emitU64(args[2].value, into: &ir)
                let b = emitU64(args[3].value, into: &ir)
                let c = emitU64(args[4].value, into: &ir)
                ir.emit(
                    "\(res) = call ptr (ptr, ptr, i64, i64, i64) @objc_msgSend(ptr \(obj), ptr \(sel), i64 \(a), i64 \(b), i64 \(c))"
                )
            default:
                let a = emitU64(args[2].value, into: &ir)
                let b = emitU64(args[3].value, into: &ir)
                let c = emitU64(args[4].value, into: &ir)
                let d = emitU64(args[5].value, into: &ir)
                ir.emit(
                    "\(res) = call ptr (ptr, ptr, i64, i64, i64, i64) @objc_msgSend(ptr \(obj), ptr \(sel), i64 \(a), i64 \(b), i64 \(c), i64 \(d))"
                )
        }
        ir.emit("\(asInt) = ptrtoint ptr \(res) to i64")
        return asInt
    }

    private static func emitObjCMsgVoid(method: String, args: [CallArg], into ir: inout IRBuilder) -> String {
        guard args.count >= 2 else { return "0" }
        let obj = emitIntToPtr(args[0].value, into: &ir)
        let selStr = emitExpr(args[1].value, hint: .span(.u8), into: &ir)
        let sel = ir.fresh("vsel")
        ir.emit("\(sel) = call ptr @sel_registerName(ptr \(selStr))")
        switch method {
            case "void0":
                ir.emit("call void (ptr, ptr) @objc_msgSend(ptr \(obj), ptr \(sel))")
            case "void1":
                let a = emitU64(args[2].value, into: &ir)
                ir.emit("call void (ptr, ptr, i64) @objc_msgSend(ptr \(obj), ptr \(sel), i64 \(a))")
            case "void2":
                let a = emitU64(args[2].value, into: &ir)
                let b = emitU64(args[3].value, into: &ir)
                ir.emit("call void (ptr, ptr, i64, i64) @objc_msgSend(ptr \(obj), ptr \(sel), i64 \(a), i64 \(b))")
            default:
                let a = emitU64(args[2].value, into: &ir)
                let b = emitU64(args[3].value, into: &ir)
                let c = emitU64(args[4].value, into: &ir)
                ir.emit(
                    "call void (ptr, ptr, i64, i64, i64) @objc_msgSend(ptr \(obj), ptr \(sel), i64 \(a), i64 \(b), i64 \(c))"
                )
        }
        return "0"
    }

    private static func emitMTLDispatch(
        enc: String,
        gx: String,
        gy: String,
        tx: String,
        ty: String,
        into ir: inout IRBuilder
    ) -> String {
        let selStr = ir.stringPool.intern("\"dispatchThreadgroups:threadsPerThreadgroup:\"")
        let sel = ir.fresh("sel_disp")
        ir.emit("\(sel) = call ptr @sel_registerName(ptr \(selStr))")
        // AAPCS64 ABI: MTLSize = { i64 width, i64 height, i64 depth } (24 bytes > 16B)
        // is passed indirectly via caller-allocated stack pointers in x2 & x3!
        let gBuf = ir.fresh("mtl_grp")
        let tBuf = ir.fresh("mtl_thr")
        let g1 = ir.fresh("mtl_g1")
        let g2 = ir.fresh("mtl_g2")
        let t1 = ir.fresh("mtl_t1")
        let t2 = ir.fresh("mtl_t2")
        ir.emit("\(gBuf) = alloca [3 x i64], align 8")
        ir.emit("store i64 \(gx), ptr \(gBuf), align 8")
        ir.emit("\(g1) = getelementptr inbounds i64, ptr \(gBuf), i64 1")
        ir.emit("store i64 \(gy), ptr \(g1), align 8")
        ir.emit("\(g2) = getelementptr inbounds i64, ptr \(gBuf), i64 2")
        ir.emit("store i64 1, ptr \(g2), align 8")
        ir.emit("\(tBuf) = alloca [3 x i64], align 8")
        ir.emit("store i64 \(tx), ptr \(tBuf), align 8")
        ir.emit("\(t1) = getelementptr inbounds i64, ptr \(tBuf), i64 1")
        ir.emit("store i64 \(ty), ptr \(t1), align 8")
        ir.emit("\(t2) = getelementptr inbounds i64, ptr \(tBuf), i64 2")
        ir.emit("store i64 1, ptr \(t2), align 8")
        ir.emit(
            "call void (ptr, ptr, ptr, ptr) @objc_msgSend(ptr \(enc), ptr \(sel), ptr nonnull \(gBuf), ptr nonnull \(tBuf))"
        )
        return "0"
    }

    static func emitU64(_ expr: Expr, into ir: inout IRBuilder) -> String {
        let raw = emitExpr(expr, hint: .u64, into: &ir)
        return coerceValue(raw, from: inferExprType(expr, ir: ir, hint: .u64), to: .u64, into: &ir)
    }

    static func emitIntToPtr(_ expr: Expr, into ir: inout IRBuilder) -> String {
        let intVal = emitU64(expr, into: &ir)
        let ptr = ir.fresh("optr")
        ir.emit("\(ptr) = inttoptr i64 \(intVal) to ptr")
        return ptr
    }
}
