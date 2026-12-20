internal import AlCheck
internal import AlParse

/// Parallel `TaskGroup<T>.run(workers: W) { wid in ... }` POSIX `pthread` worker pool lowering
/// and automatic outer-variable capture analysis (zero heap allocation, caller-thread worker 0).
extension LLVMEmitter {
    static func emitTaskGroupRun(
        args: [CallArg],
        suspendActorLock: Bool = false,
        into ir: inout IRBuilder
    ) -> String {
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

        // H4 + d77d611 refined (b): release any active actor lock ONLY for `await TaskGroup.run`
        // (guaranteed by Checker whenever the worker closure contains `await` or `async let`).
        // Sync compute-only `TaskGroup.run` inside an actor method keeps the actor lock held so
        // the verifier can preserve `self.*` invariants across pure compute worker pools!
        let suspended = suspendActorLock ? emitActorLockReleaseForAwait(into: &ir) : nil
        emitPooledDispatchOrFallback(
            argTyName: argTyName,
            fnName: fnName,
            workerCount: count,
            captures: captures,
            into: &ir
        )
        if let (desc, savedDepth) = suspended {
            emitActorLockReacquireForAwait(descriptor: desc, savedDepth: savedDepth, into: &ir)
        }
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
        wir.platform = parentIR.platform
        wir.sanitizeThread = parentIR.sanitizeThread
        wir.fnSigs = parentIR.fnSigs
        wir.constantValues = parentIR.constantValues
        wir.nativeFns = parentIR.nativeFns
        wir.structLayouts = parentIR.structLayouts
        wir.enumLayouts = parentIR.enumLayouts
        wir.stringPool = parentIR.stringPool
        wir.runtime = parentIR.runtime
        wir.enclosingType = parentIR.enclosingType
        wir.currentReturnType = .void
        wir.returnsNullPtrOnVoid = true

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

        let tsanAttr = parentIR.sanitizeThread ? " sanitize_thread" : ""
        thunkDef += "define internal ptr \(fnName)(ptr %raw_arg) nounwind\(tsanAttr) {\nentry:\n"
        if !wir.entryAllocas.isEmpty {
            thunkDef += wir.entryAllocas.joined(separator: "\n") + "\n"
        }
        thunkDef += wir.lines.joined(separator: "\n") + "\n}\n"
        parentIR.runtime.workerThunks.append(thunkDef)
    }

    static func emitStoreCaptures(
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
                case .tupleLit(let elems):
                    for el in elems { scanExpr(el.value) }
                case .call(let c, _, let args):
                    scanExpr(c)
                    for a in args { scanExpr(a.value) }
                case .unary(_, let i), .moveExpr(let i), .mutExpr(let i), .awaitExpr(let i), .tryExpr(let i),
                    .tryPropagate(let i), .cast(let i, _), .spread(let i):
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
                    case .deferStmt(_, _, let db): scanBlock(db)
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
