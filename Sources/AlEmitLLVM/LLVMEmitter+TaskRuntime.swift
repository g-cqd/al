internal import AlCheck
internal import AlParse

/// Parallel `TaskGroup<T>.run(workers: W) { wid in ... }` POSIX `pthread` worker pool lowering
/// and automatic outer-variable capture analysis (zero heap allocation, caller-thread worker 0).
extension LLVMEmitter {
    static func emitTaskGroupRun(args: [CallArg], into ir: inout IRBuilder) -> String {
        guard let closureArg = args.last?.value, case .closure(let params, let body) = closureArg else {
            return "0"
        }
        ir.runtime.needsPthread = true

        let workerExpr = args.first(where: { $0.label == "workers" })?.value ?? args.first?.value
        let rawWorkers: String
        if let workerExpr {
            let emitted = emitExpr(workerExpr, hint: .i64, into: &ir)
            rawWorkers = coerceValue(emitted, from: inferExprType(workerExpr, ir: ir, hint: .i64), to: .i64, into: &ir)
        } else {
            rawWorkers = "1"
        }

        // Clamp worker count safely into [1, 64] so stack arrays never overflow.
        let isLow = ir.fresh("w_low")
        let c1 = ir.fresh("w_c1")
        let isHigh = ir.fresh("w_hi")
        let count = ir.fresh("w_cnt")
        ir.emit("\(isLow) = icmp slt i64 \(rawWorkers), 1")
        ir.emit("\(c1) = select i1 \(isLow), i64 1, i64 \(rawWorkers)")
        ir.emit("\(isHigh) = icmp sgt i64 \(c1), 64")
        ir.emit("\(count) = select i1 \(isHigh), i64 64, i64 \(c1)")

        let widParam = params.first ?? "_wid"
        let captures = collectCaptures(in: body, excluding: [widParam], locals: ir.locals)

        ir.runtime.nextWorkerId += 1
        let workerId = ir.runtime.nextWorkerId
        let argTyName = "%task_arg.\(workerId)"
        let fnName = "@__al_task_worker_\(workerId)"
        emitWorkerThunk(
            argTyName: argTyName,
            fnName: fnName,
            widParam: widParam,
            captures: captures,
            body: body,
            parentIR: &ir
        )

        emitPthreadSpawnJoin(
            argTyName: argTyName,
            fnName: fnName,
            workerCount: count,
            captures: captures,
            into: &ir
        )
        return "0"
    }

    private static func emitWorkerThunk(
        argTyName: String,
        fnName: String,
        widParam: String,
        captures: [(name: String, slot: LocalSlot)],
        body: BlockExpr,
        parentIR: inout IRBuilder
    ) {
        var fieldTypes = ["i64"]
        for cap in captures {
            if cap.slot.isPointer {
                fieldTypes.append("ptr")
            } else {
                fieldTypes.append(
                    llvmType(cap.slot.type, layouts: parentIR.structLayouts, enumLayouts: parentIR.enumLayouts)
                )
                if cap.slot.lenName != nil { fieldTypes.append("i64") }
            }
        }
        parentIR.runtime.workerTypeDefs.append("\(argTyName) = type { \(fieldTypes.joined(separator: ", ")) }")
        var thunkDef = ""

        var wir = IRBuilder()
        wir.fnSigs = parentIR.fnSigs
        wir.nativeFns = parentIR.nativeFns
        wir.structLayouts = parentIR.structLayouts
        wir.enumLayouts = parentIR.enumLayouts
        wir.stringPool = parentIR.stringPool
        wir.runtime = parentIR.runtime
        wir.enclosingType = parentIR.enclosingType
        wir.currentReturnType = .void

        let widPtr = wir.fresh("wid_p")
        let widVal = wir.fresh("wid")
        wir.emit("\(widPtr) = getelementptr inbounds \(argTyName), ptr %raw_arg, i32 0, i32 0")
        wir.emit("\(widVal) = load i64, ptr \(widPtr)")
        wir.locals[widParam] = LocalSlot(irName: widVal, type: .usize, isPointer: false, lenName: nil)

        var fieldIdx = 1
        for cap in captures {
            let ptr = wir.fresh("cap_p")
            let loaded = wir.fresh("cap_v")
            let fTy =
                cap.slot.isPointer
                ? "ptr"
                : llvmType(cap.slot.type, layouts: parentIR.structLayouts, enumLayouts: parentIR.enumLayouts)
            wir.emit("\(ptr) = getelementptr inbounds \(argTyName), ptr %raw_arg, i32 0, i32 \(fieldIdx)")
            wir.emit("\(loaded) = load \(fTy), ptr \(ptr)")
            fieldIdx += 1
            var loadedLen: String?
            if !cap.slot.isPointer, cap.slot.lenName != nil {
                let lenPtr = wir.fresh("cap_lp")
                let lenVal = wir.fresh("cap_lv")
                wir.emit("\(lenPtr) = getelementptr inbounds \(argTyName), ptr %raw_arg, i32 0, i32 \(fieldIdx)")
                wir.emit("\(lenVal) = load i64, ptr \(lenPtr)")
                loadedLen = lenVal
                fieldIdx += 1
            }
            wir.locals[cap.name] = LocalSlot(
                irName: loaded,
                type: cap.slot.type,
                isPointer: cap.slot.isPointer,
                lenName: loadedLen
            )
        }

        _ = emitBlock(body, targetType: .void, into: &wir)
        wir.emitTerminator("ret ptr null")

        parentIR.stringPool = wir.stringPool
        parentIR.runtime = wir.runtime

        thunkDef += "define internal ptr \(fnName)(ptr %raw_arg) nounwind {\nentry:\n"
        if !wir.entryAllocas.isEmpty {
            thunkDef += wir.entryAllocas.joined(separator: "\n") + "\n"
        }
        thunkDef += wir.lines.joined(separator: "\n") + "\n}\n"
        parentIR.runtime.workerThunks.append(thunkDef)
    }

    private static func emitStoreCaptures(
        into argSlot: String,
        argTyName: String,
        widValue: String,
        captures: [(name: String, slot: LocalSlot)],
        ir: inout IRBuilder
    ) {
        let widField = ir.fresh("wid_fld")
        ir.emit("\(widField) = getelementptr inbounds \(argTyName), ptr \(argSlot), i32 0, i32 0")
        ir.emit("store i64 \(widValue), ptr \(widField)")
        var storeIdx = 1
        for cap in captures {
            let fld = ir.fresh("cap_fld")
            let fTy =
                cap.slot.isPointer
                ? "ptr"
                : llvmType(cap.slot.type, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            ir.emit("\(fld) = getelementptr inbounds \(argTyName), ptr \(argSlot), i32 0, i32 \(storeIdx)")
            ir.emit("store \(fTy) \(cap.slot.irName), ptr \(fld)")
            storeIdx += 1
            if !cap.slot.isPointer, let lenName = cap.slot.lenName {
                let lfld = ir.fresh("cap_lfld")
                ir.emit("\(lfld) = getelementptr inbounds \(argTyName), ptr \(argSlot), i32 0, i32 \(storeIdx)")
                ir.emit("store i64 \(lenName), ptr \(lfld)")
                storeIdx += 1
            }
        }
    }

    private static func emitPthreadSpawnJoin(
        argTyName: String,
        fnName: String,
        workerCount: String,
        captures: [(name: String, slot: LocalSlot)],
        into ir: inout IRBuilder
    ) {
        let threadsArr = ir.fresh("tg_threads")
        let argsArr = ir.fresh("tg_args")
        let idxSlot = ir.fresh("tg_i")
        ir.emit("\(threadsArr) = alloca [64 x ptr], align 8")
        ir.emit("\(argsArr) = alloca [64 x \(argTyName)], align 8")
        ir.emit("\(idxSlot) = alloca i64")

        // Spawn workers 1 ..< workerCount on pthreads, then run worker 0 inline on calling thread!
        let spHead = ir.freshLabel("tg_sp_head")
        let spBody = ir.freshLabel("tg_sp_body")
        let spDone = ir.freshLabel("tg_sp_done")
        ir.emit("store i64 1, ptr \(idxSlot)")
        ir.emitTerminator("br label %\(spHead)")
        ir.label(spHead)
        let si = ir.fresh("si")
        let scmp = ir.fresh("scmp")
        ir.emit("\(si) = load i64, ptr \(idxSlot)")
        ir.emit("\(scmp) = icmp slt i64 \(si), \(workerCount)")
        ir.emitTerminator("br i1 \(scmp), label %\(spBody), label %\(spDone)")

        ir.label(spBody)
        let argSlot = ir.fresh("arg_slot")
        ir.emit("\(argSlot) = getelementptr inbounds [64 x \(argTyName)], ptr \(argsArr), i64 0, i64 \(si)")
        emitStoreCaptures(into: argSlot, argTyName: argTyName, widValue: si, captures: captures, ir: &ir)
        let thSlot = ir.fresh("th_slot")
        let rc = ir.fresh("pth_rc")
        ir.emit("\(thSlot) = getelementptr inbounds [64 x ptr], ptr \(threadsArr), i64 0, i64 \(si)")
        ir.emit("\(rc) = call i32 @pthread_create(ptr \(thSlot), ptr null, ptr \(fnName), ptr \(argSlot))")
        let nextS = ir.fresh("si_next")
        ir.emit("\(nextS) = add i64 \(si), 1")
        ir.emit("store i64 \(nextS), ptr \(idxSlot)")
        ir.emitTerminator("br label %\(spHead)")

        ir.label(spDone)
        let arg0 = ir.fresh("arg0_slot")
        ir.emit("\(arg0) = getelementptr inbounds [64 x \(argTyName)], ptr \(argsArr), i64 0, i64 0")
        emitStoreCaptures(into: arg0, argTyName: argTyName, widValue: "0", captures: captures, ir: &ir)
        let w0Res = ir.fresh("w0_ret")
        ir.emit("\(w0Res) = call ptr \(fnName)(ptr \(arg0))")

        let jnHead = ir.freshLabel("tg_jn_head")
        let jnBody = ir.freshLabel("tg_jn_body")
        let jnDone = ir.freshLabel("tg_jn_done")
        ir.emit("store i64 1, ptr \(idxSlot)")
        ir.emitTerminator("br label %\(jnHead)")
        ir.label(jnHead)
        let ji = ir.fresh("ji")
        let jcmp = ir.fresh("jcmp")
        ir.emit("\(ji) = load i64, ptr \(idxSlot)")
        ir.emit("\(jcmp) = icmp slt i64 \(ji), \(workerCount)")
        ir.emitTerminator("br i1 \(jcmp), label %\(jnBody), label %\(jnDone)")

        ir.label(jnBody)
        let jThPtr = ir.fresh("jth_ptr")
        let jTh = ir.fresh("jth")
        let jrc = ir.fresh("jn_rc")
        ir.emit("\(jThPtr) = getelementptr inbounds [64 x ptr], ptr \(threadsArr), i64 0, i64 \(ji)")
        ir.emit("\(jTh) = load ptr, ptr \(jThPtr)")
        ir.emit("\(jrc) = call i32 @pthread_join(ptr \(jTh), ptr null)")
        let nextJ = ir.fresh("ji_next")
        ir.emit("\(nextJ) = add i64 \(ji), 1")
        ir.emit("store i64 \(nextJ), ptr \(idxSlot)")
        ir.emitTerminator("br label %\(jnHead)")

        ir.label(jnDone)
    }

    static func collectCaptures(
        in block: BlockExpr,
        excluding: Set<String>,
        locals: [String: LocalSlot]
    ) -> [(name: String, slot: LocalSlot)] {
        var names: [String] = []
        var seen = excluding
        func record(_ name: String) {
            if !seen.contains(name), locals[name] != nil {
                seen.insert(name)
                names.append(name)
            }
        }
        func scanExpr(_ e: Expr) {
            switch e {
                case .ident(let n): record(n)
                case .member(let b, _): scanExpr(b)
                case .index(let a, let b), .binary(_, let a, let b), .range(let a, let b, _):
                    scanExpr(a)
                    scanExpr(b)
                case .slice(let b, let s, let e, _):
                    for sub in [b, s, e].compactMap({ $0 }) { scanExpr(sub) }
                case .arrayLit(let elems):
                    for e in elems { scanExpr(e) }
                case .dictLit(let entries):
                    for entry in entries {
                        scanExpr(entry.key)
                        scanExpr(entry.value)
                    }
                case .call(let c, _, let args):
                    scanExpr(c)
                    for a in args { scanExpr(a.value) }
                case .unary(_, let i), .moveExpr(let i), .mutExpr(let i), .awaitExpr(let i), .tryExpr(let i),
                    .tryPropagate(let i),
                    .cast(let i, _):
                    scanExpr(i)
                case .ifExpr(let c, let t, let e):
                    scanExpr(c)
                    scanBlock(t)
                    if let e { scanBlock(e) }
                case .switchExpr(let s, let arms):
                    scanExpr(s)
                    for arm in arms { scanBlock(arm.body) }
                case .block(let b), .closure(_, let b): scanBlock(b)
                case .doCatch(let b, _, let c):
                    scanBlock(b)
                    scanBlock(c)
                default: break
            }
        }
        func scanBlock(_ b: BlockExpr) {
            for stmt in b.statements {
                switch stmt {
                    case .letBind(_, _, let v), .asyncLetBind(_, _, let v), .varBind(_, _, let v), .expr(let v):
                        scanExpr(v)
                    case .ghostBind:
                        break
                    case .assign(let t, _, let v), .memberAssign(let t, _, _, let v):
                        record(t)
                        scanExpr(v)
                    case .indexAssign(let t, let i, let v):
                        record(t)
                        scanExpr(i)
                        scanExpr(v)
                    case .returnStmt(let v): if let v { scanExpr(v) }
                    case .forRange(let fr):
                        scanExpr(fr.start)
                        scanExpr(fr.end)
                        scanBlock(fr.body)
                    case .forIn(let fi):
                        scanExpr(fi.collection)
                        scanBlock(fi.body)
                    case .forCond(let fc):
                        scanExpr(fc.cond)
                        scanBlock(fc.body)
                    case .deferStmt(_, let db): scanBlock(db)
                    case .throwStmt(let e): scanExpr(e)
                    case .breakStmt, .continueStmt: break
                }
            }
            if let t = b.trailingExpr { scanExpr(t) }
        }
        scanBlock(block)
        return names.compactMap { n in locals[n].map { (n, $0) } }
    }
}
