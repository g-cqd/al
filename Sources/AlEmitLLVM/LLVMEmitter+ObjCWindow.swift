internal import AlCheck
internal import AlParse

/// Exact AAPCS64 floating-point / HFA (`CGPoint`, `CGSize`, `CGRect`, `MTLClearColor`) and
/// autorelease-pool `ObjC.*` intrinsics for live macOS/iOS AppKit/UIKit/QuartzCore/Metal windows.
extension LLVMEmitter {
    static func emitObjCWindowAndFP(method: String, args: [CallArg], into ir: inout IRBuilder) -> String? {
        switch method {
            case "autorelease_push":
                let pool = ir.fresh("arp")
                let asInt = ir.fresh("arp_i")
                ir.emit("\(pool) = call ptr @objc_autoreleasePoolPush()")
                ir.emit("\(asInt) = ptrtoint ptr \(pool) to i64")
                return asInt
            case "autorelease_pop":
                guard let first = args.first?.value else { return "0" }
                let pool = emitIntToPtr(first, into: &ir)
                ir.emit("call void @objc_autoreleasePoolPop(ptr \(pool))")
                return "0"
            case "msg_f64_1":
                guard args.count >= 3 else { return "0" }
                let obj = emitIntToPtr(args[0].value, into: &ir)
                let sel = emitObjCSel(args[1].value, into: &ir)
                let d0 = emitF64(args[2].value, into: &ir)
                let res = ir.fresh("of64_p")
                let asInt = ir.fresh("of64_i")
                ir.emit("\(res) = call ptr (ptr, ptr, double) @objc_msgSend(ptr \(obj), ptr \(sel), double \(d0))")
                ir.emit("\(asInt) = ptrtoint ptr \(res) to i64")
                return asInt
            case "msg_f64_0":
                guard args.count >= 2 else { return "0.0" }
                let obj = emitIntToPtr(args[0].value, into: &ir)
                let sel = emitObjCSel(args[1].value, into: &ir)
                let res = ir.fresh("of64")
                ir.emit("\(res) = call double (ptr, ptr) @objc_msgSend(ptr \(obj), ptr \(sel))")
                return res
            case "void_f64_1":
                guard args.count >= 3 else { return "0" }
                let obj = emitIntToPtr(args[0].value, into: &ir)
                let sel = emitObjCSel(args[1].value, into: &ir)
                let d0 = emitF64(args[2].value, into: &ir)
                ir.emit("call void (ptr, ptr, double) @objc_msgSend(ptr \(obj), ptr \(sel), double \(d0))")
                return "0"
            case "void_f64_2":
                guard args.count >= 4 else { return "0" }
                let obj = emitIntToPtr(args[0].value, into: &ir)
                let sel = emitObjCSel(args[1].value, into: &ir)
                let d0 = emitF64(args[2].value, into: &ir)
                let d1 = emitF64(args[3].value, into: &ir)
                ir.emit(
                    "call void (ptr, ptr, double, double) @objc_msgSend(ptr \(obj), ptr \(sel), double \(d0), double \(d1))"
                )
                return "0"
            case "void_f64_4":
                guard args.count >= 6 else { return "0" }
                let obj = emitIntToPtr(args[0].value, into: &ir)
                let sel = emitObjCSel(args[1].value, into: &ir)
                let d0 = emitF64(args[2].value, into: &ir)
                let d1 = emitF64(args[3].value, into: &ir)
                let d2 = emitF64(args[4].value, into: &ir)
                let d3 = emitF64(args[5].value, into: &ir)
                ir.emit(
                    "call void (ptr, ptr, double, double, double, double) @objc_msgSend(ptr \(obj), ptr \(sel), double \(d0), double \(d1), double \(d2), double \(d3))"
                )
                return "0"
            case "msg_rect3":
                return emitObjCMsgRect3(args: args, into: &ir)
            case "msg_point0":
                return emitObjCMsgHFAOut(args: args, count: 2, into: &ir)
            case "msg_rect0":
                return emitObjCMsgHFAOut(args: args, count: 4, into: &ir)
            case "attach_resize_delegate":
                guard let winArg = args.first?.value else { return "0" }
                ir.runtime.needsObjCResizeDelegate = true
                let win = emitIntToPtr(winArg, into: &ir)
                let res = ir.fresh("rdel")
                ir.emit("\(res) = call i64 @__al_attach_resize_delegate(ptr \(win))")
                return res
            case "send_event_with_resize":
                return emitObjCSendEventWithResize(args: args, into: &ir)
            default:
                return nil
        }
    }

    /// Invokes `[app sendEvent:event]` while routing `windowDidResize:` synchronously to `onResize: () -> void`.
    private static func emitObjCSendEventWithResize(args: [CallArg], into ir: inout IRBuilder) -> String {
        guard args.count >= 3 else { return "0" }
        ir.runtime.needsObjCResizeDelegate = true
        let app = emitIntToPtr(args[0].value, into: &ir)
        let ev = emitIntToPtr(args[1].value, into: &ir)
        let clVal = emitExpr(args[2].value, hint: .fnType(params: [], returnType: .void), into: &ir)
        let fnPtr = ir.fresh("rfn")
        let envPtr = ir.fresh("renv")
        let prevFn = ir.fresh("rpfn")
        let prevEnv = ir.fresh("rpenv")
        let sel = ir.fresh("rsel")
        ir.emit("\(fnPtr) = extractvalue { ptr, ptr } \(clVal), 0")
        ir.emit("\(envPtr) = extractvalue { ptr, ptr } \(clVal), 1")
        ir.emit("\(prevFn) = load ptr, ptr @__al_resize_fn, align 8")
        ir.emit("\(prevEnv) = load ptr, ptr @__al_resize_env, align 8")
        ir.emit("store ptr \(fnPtr), ptr @__al_resize_fn, align 8")
        ir.emit("store ptr \(envPtr), ptr @__al_resize_env, align 8")
        ir.emit("\(sel) = call ptr @sel_registerName(ptr @__al_resize_send_sel)")
        ir.emit("call void (ptr, ptr, ptr) @objc_msgSend(ptr \(app), ptr \(sel), ptr \(ev))")
        ir.emit("store ptr \(prevFn), ptr @__al_resize_fn, align 8")
        ir.emit("store ptr \(prevEnv), ptr @__al_resize_env, align 8")
        return "0"
    }

    private static func emitObjCSel(_ expr: Expr, into ir: inout IRBuilder) -> String {
        let selStr = emitExpr(expr, hint: .span(.u8), into: &ir)
        let sel = ir.fresh("wsel")
        ir.emit("\(sel) = call ptr @sel_registerName(ptr \(selStr))")
        return sel
    }

    private static func emitF64(_ expr: Expr, into ir: inout IRBuilder) -> String {
        let raw = emitExpr(expr, hint: .f64, into: &ir)
        return coerceValue(raw, from: inferExprType(expr, ir: ir, hint: .f64), to: .f64, into: &ir)
    }

    /// Invokes `[obj initWithContentRect:(x,y,w,h) styleMask:a backing:b defer:c]` with exact AAPCS64 HFA ABI.
    private static func emitObjCMsgRect3(args: [CallArg], into ir: inout IRBuilder) -> String {
        guard args.count >= 9 else { return "0" }
        let obj = emitIntToPtr(args[0].value, into: &ir)
        let sel = emitObjCSel(args[1].value, into: &ir)
        let x = emitF64(args[2].value, into: &ir)
        let y = emitF64(args[3].value, into: &ir)
        let w = emitF64(args[4].value, into: &ir)
        let h = emitF64(args[5].value, into: &ir)
        let a = emitU64(args[6].value, into: &ir)
        let b = emitU64(args[7].value, into: &ir)
        let c = emitU64(args[8].value, into: &ir)
        let res = ir.fresh("wrect_res")
        let asInt = ir.fresh("wrect_i")
        ir.emit(
            "\(res) = call ptr (ptr, ptr, double, double, double, double, i64, i64, i64) @objc_msgSend(ptr \(obj), ptr \(sel), double \(x), double \(y), double \(w), double \(h), i64 \(a), i64 \(b), i64 \(c))"
        )
        ir.emit("\(asInt) = ptrtoint ptr \(res) to i64")
        return asInt
    }

    /// Invokes a zero-arg ObjC method returning a 2-double (`CGPoint`/`CGSize`) or 4-double (`CGRect`) HFA
    /// and writes the returned lanes into caller-provided `outPtr` (if non-null).
    private static func emitObjCMsgHFAOut(args: [CallArg], count: Int, into ir: inout IRBuilder) -> String {
        guard args.count >= 3 else { return "0" }
        let obj = emitIntToPtr(args[0].value, into: &ir)
        let sel = emitObjCSel(args[1].value, into: &ir)
        let outInt = emitU64(args[2].value, into: &ir)
        let aggTy = count == 2 ? "{ double, double }" : "{ double, double, double, double }"
        let agg = ir.fresh("hfa_ret")
        ir.emit("\(agg) = call \(aggTy) (ptr, ptr) @objc_msgSend(ptr \(obj), ptr \(sel))")
        let nonNull = ir.fresh("hfa_ok")
        let storeLbl = ir.freshLabel("hfa_store")
        let doneLbl = ir.freshLabel("hfa_done")
        ir.emit("\(nonNull) = icmp ne i64 \(outInt), 0")
        ir.emit("br i1 \(nonNull), label %\(storeLbl), label %\(doneLbl)")
        ir.label(storeLbl)
        let outPtr = ir.fresh("hfa_ptr")
        ir.emit("\(outPtr) = inttoptr i64 \(outInt) to ptr")
        for idx in 0 ..< count {
            let v = ir.fresh("hfa_v\(idx)")
            let gep = ir.fresh("hfa_p\(idx)")
            ir.emit("\(v) = extractvalue \(aggTy) \(agg), \(idx)")
            ir.emit("\(gep) = getelementptr inbounds double, ptr \(outPtr), i64 \(idx)")
            ir.emit("store double \(v), ptr \(gep), align 8")
        }
        ir.emit("br label %\(doneLbl)")
        ir.label(doneLbl)
        return "0"
    }
}
