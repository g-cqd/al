/// Hardware `Mutex<T>.withLock { val in ... }` (Darwin `os_unfair_lock`) and multi-threaded
/// `TaskGroup<T>.run(workers: N) { wid in ... }` (POSIX pthreads) zero-allocation closure lowering.
proven mod compiler.emit.llvm_sync

use compiler.ast.arena
use compiler.emit.llvm_async
use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.lexer.token

pub struct LlvmSync {
    pub static fun synthUnfairLock() -> u32 { 0xFFFF_FF3D }
    pub static fun synthUnfairUnlock() -> u32 { 0xFFFF_FF3E }
    pub static fun synthTgRun() -> u32 { 0xFFFF_FF3F }
    pub static fun withLockTag() -> u32 { 0x2000_0000 }
    pub static fun taskGroupTag() -> u32 { 0x4000_0000 }

    /// Returns `true` iff `ownerToken` is `"Mutex"` and `nameToken` is `"withLock"`.
    pub static fun isMutexWithLock(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, nameToken: u32) -> bool {
        if ownerToken == 0xFFFF_FFFF || (ownerToken as usize) >= tokens.count || (nameToken as usize) >= tokens.count {
            return false
        }
        AstArena.tokenIsWord(src, tokens[ownerToken as usize], 0x786574754D, len: 5)
            && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x6B636F4C68746977, len: 8)
    }

    /// Returns `true` iff `ownerToken` is `"TaskGroup"` and `nameToken` is `"run"`.
    pub static fun isTaskGroupRun(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, nameToken: u32) -> bool {
        if ownerToken == 0xFFFF_FFFF || (ownerToken as usize) >= tokens.count || (nameToken as usize) >= tokens.count {
            return false
        }
        AstArena.tokenIsLongWord(src, tokens[ownerToken as usize], 0x756F72476B736154, 0x70, len: 9)
            && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x6E7572, len: 3)
    }

    /// Extracts the `{` token index from a trailing `AstKind.closureExpression()` argument, or `0xFFFF_FFFF`.
    pub static fun closureLbToken(_ ast: Span<u32>, _ extra: Span<u32>, argOff: usize, argIdx: usize, argc: usize) -> u32 {
        if argIdx >= argc || argOff +% argIdx >= extra.count {
            return 0xFFFF_FFFF
        }
        let vn: u32 = AstArena.nodeA(ast, extra[argOff +% argIdx])
        AstArena.nodeKind(ast, vn) == AstKind.closureExpression() ? AstArena.nodeToken(ast, vn) : 0xFFFF_FFFF
    }

    /// Enqueues a thunk `(id, lbTok, tag, snapN)` into `bst[188..252]` and returns its allocated `id`.
    private static fun enqueueThunk(lbTok: u32, tag: u32, lvarN: usize, bst: inout Span<u32>) -> u32 {
        let qIdx = bst[184] as usize
        let tid: u32 = bst[183]
        bst[183] = tid +% 1
        let cb: usize = 188 +% (qIdx *% 4)
        bst[cb] = tid
        bst[cb +% 1] = lbTok
        bst[cb +% 2] = tag
        bst[cb +% 3] = lvarN as u32
        bst[184] = (qIdx +% 1) as u32
        tid
    }

    /// Lowers `m.withLock { val in ... }` -> `os_unfair_lock_lock(&m); res = thunk(&cap, &m.value); os_unfair_lock_unlock(&m); res`.
    pub static fun lowerMutexWithLock(
        mPtrReg: u32, lbTok: u32, _ lvars: Span<u64>,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if bst.count < 256 || (bst[184] as usize) >= 16 || lbTok == 0xFFFF_FFFF {
            return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0)
        }
        let lvarN = bst[5] as usize
        let cap: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject())
        let _cc: u32 = LlvmAsync.packCapturesIntoCtx(lvars, lvarN: lvarN, ctx: cap, &ir, &bst, &cpool)
        let tid: u32 = LlvmSync.enqueueThunk(lbTok: lbTok, tag: LlvmSync.withLockTag(), lvarN: lvarN, &bst)
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = mPtrReg
        at[0] = LlvmTy.pointerType().id
        let _lk: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: LlvmSync.synthUnfairLock(), ar, at, argc: 1, returnType: LlvmTy.voidType())
        let valPtr: LlvmVal = LlvmBuilder.ptrElementPointer(&ir, &bst, LlvmVal(reg: mPtrReg, ty: LlvmTy(id: 32)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 1))
        ar[0] = cap.reg
        at[0] = LlvmTy.pointerType().id
        ar[1] = valPtr.reg
        at[1] = LlvmTy.pointerType().id
        let res: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: LlvmAsync.asyncFnOwnerTag(), nameToken: tid, ar, at, argc: 2, returnType: LlvmTy.i64())
        ar[0] = mPtrReg
        at[0] = LlvmTy.pointerType().id
        let _ul: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: LlvmSync.synthUnfairUnlock(), ar, at, argc: 1, returnType: LlvmTy.voidType())
        res
    }

    /// Lowers `TaskGroup<T>.run(workers: n) { wid in ... }` -> `__al_tg_run(n, @__al_async_<id>, &cap)`.
    pub static fun lowerTaskGroupRun(
        workersRaw: LlvmVal, lbTok: u32, _ lvars: Span<u64>,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if bst.count < 256 || (bst[184] as usize) >= 16 || lbTok == 0xFFFF_FFFF {
            return LlvmVal(reg: 0xFFFF_FFFF, ty: LlvmTy.voidType())
        }
        let lvarN = bst[5] as usize
        let cap: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject())
        let _cc: u32 = LlvmAsync.packCapturesIntoCtx(lvars, lvarN: lvarN, ctx: cap, &ir, &bst, &cpool)
        let tid: u32 = LlvmSync.enqueueThunk(lbTok: lbTok, tag: LlvmSync.taskGroupTag(), lvarN: lvarN, &bst)
        let fnPtr: LlvmVal = LlvmBuilder.fnRef(&ir, &bst, ownerToken: LlvmAsync.asyncFnOwnerTag(), nameToken: tid)
        let nVal: LlvmVal = LlvmBuilder.coerce(&ir, &bst, workersRaw, to: LlvmTy.i64())
        var ar = Span<u32>(stack: 3)
        var at = Span<u32>(stack: 3)
        ar[0] = nVal.reg
        at[0] = LlvmTy.i64().id
        ar[1] = fnPtr.reg
        at[1] = LlvmTy.pointerType().id
        ar[2] = cap.reg
        at[2] = LlvmTy.pointerType().id
        let _tg: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: LlvmSync.synthTgRun(), ar, at, argc: 3, returnType: LlvmTy.voidType())
        LlvmVal(reg: 0xFFFF_FFFF, ty: LlvmTy.voidType())
    }

    /// Checks whether closure at `lbTok` starts with `{ param in ... }` and returns `param` token (`0xFFFF_FFFF` if none).
    pub static fun singleClosureParam(_ tokens: Span<u64>, lbTok: u32) -> u32 {
        let p = (lbTok as usize) +% 1
        if p +% 1 < tokens.count && tokenKind(tokens[p]) == 25 && tokenKind(tokens[p +% 1]) == 20 {
            return p as u32
        }
        0xFFFF_FFFF
    }

    /// Initializes the worker/closure thunk prologue (`wLvars` captures + closure param binding) and returns `parseStartTok`.
    pub static fun prepareClosureThunkPrologue(
        _ src: Span<u8>, _ tokens: Span<u64>, _ parentLvars: Span<u64>, _ meta: Span<u32>,
        wLvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> u32 {
        let tag: u32 = meta[2]
        let lbTok: u32 = meta[1]
        let snapN = meta[3] as usize
        let pTok: u32 = LlvmSync.singleClosureParam(tokens, lbTok: lbTok)
        if tag == LlvmSync.withLockTag() {
            bst[24] = LlvmTy.i64().id
            let capP: LlvmVal = LlvmBuilder.parameterSSA(parameterIndex: 0, LlvmTy.pointerType())
            let valP: LlvmVal = LlvmBuilder.parameterSSA(parameterIndex: 1, LlvmTy.pointerType())
            LlvmAsync.unpackCapturesIntoWorker(parentLvars, snapCount: snapN, ctxParam: capP, &wLvars, &ir, &bst, &cpool)
            if pTok != 0xFFFF_FFFF {
                LlvmObjOps.lvarBindOwner(src, tokens, pTok, valP, valueType: LlvmTy.i64(), ownerToken: 0xFFFF_FFFF, &wLvars, &bst)
            }
            return pTok != 0xFFFF_FFFF ? (lbTok +% 2) : lbTok
        }
        if tag == LlvmSync.taskGroupTag() {
            bst[24] = LlvmTy.pointerType().id
            let wArg: LlvmVal = LlvmBuilder.parameterSSA(parameterIndex: 0, LlvmTy.pointerType())
            let capP: LlvmVal = LlvmAsync.u64ToPtr(&ir, &bst, &cpool, LlvmAsync.loadCapWord(&ir, &bst, ctx: wArg, wordIdx: 0), target: LlvmTy.pointerType())
            let widV: LlvmVal = LlvmAsync.loadCapWord(&ir, &bst, ctx: wArg, wordIdx: 1)
            LlvmAsync.unpackCapturesIntoWorker(parentLvars, snapCount: snapN, ctxParam: capP, &wLvars, &ir, &bst, &cpool)
            if pTok != 0xFFFF_FFFF {
                LlvmObjOps.lvarBindSSAOwner(src, tokens, pTok, widV, ownerToken: 0xFFFF_FFFF, &wLvars, &bst)
            }
            return pTok != 0xFFFF_FFFF ? (lbTok +% 2) : lbTok
        }
        bst[24] = LlvmTy.voidType().id
        let ctxPtr: LlvmVal = LlvmAsync.loadClosureEnv(clsId: meta[0], &ir, &bst, &cpool)
        LlvmAsync.unpackCapturesIntoWorker(parentLvars, snapCount: snapN, ctxParam: ctxPtr, &wLvars, &ir, &bst, &cpool)
        lbTok
    }

    /// Emits epilogue return for closure/sync thunks and returns `(retId, pCount, packedParamsLo)`.
    pub static fun finishClosureThunkEpilogue(
        tag: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, outSig: inout Span<u64>
    ) {
        if tag == LlvmSync.withLockTag() {
            if bst[3] == 0 {
                LlvmBuilder.ret(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0), expected: LlvmTy.i64())
            }
            outSig[0] = LlvmTy.i64().id as u64
            outSig[1] = 2
            outSig[2] = (LlvmTy.pointerType().id as u64) | ((LlvmTy.pointerType().id as u64) << 8)
            return
        }
        if tag == LlvmSync.taskGroupTag() {
            if bst[3] == 0 {
                let zPtr: LlvmVal = LlvmAsync.u64ToPtr(&ir, &bst, &cpool, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0), target: LlvmTy.pointerType())
                LlvmBuilder.ret(&ir, &bst, zPtr, expected: LlvmTy.pointerType())
            }
            outSig[0] = LlvmTy.pointerType().id as u64
            outSig[1] = 1
            outSig[2] = LlvmTy.pointerType().id as u64
            return
        }
        if bst[3] == 0 {
            LlvmBuilder.returnDefault(&ir, &bst, expected: LlvmTy.voidType())
        }
        outSig[0] = LlvmTy.voidType().id as u64
        outSig[1] = 0
        outSig[2] = 0
    }
}

test "LlvmSync produces expected thunk signatures for withLock, TaskGroup, and plain closures" {
    var ir = Span<u64>(stack: 32)
    var bst = Span<u32>(stack: 32)
    var cpool = Span<u32>(stack: 16)
    var sig = Span<u64>(stack: 4)
    LlvmBuilder.initialize(&bst)
    LlvmSync.finishClosureThunkEpilogue(tag: LlvmSync.withLockTag(), &ir, &bst, &cpool, &sig)
    expect(sig[0] == (LlvmTy.i64().id as u64) && sig[1] == 2)
    LlvmBuilder.initialize(&bst)
    LlvmSync.finishClosureThunkEpilogue(tag: LlvmSync.taskGroupTag(), &ir, &bst, &cpool, &sig)
    expect(sig[0] == (LlvmTy.pointerType().id as u64) && sig[1] == 1)
    LlvmBuilder.initialize(&bst)
    LlvmSync.finishClosureThunkEpilogue(tag: 0, &ir, &bst, &cpool, &sig)
    expect(sig[0] == (LlvmTy.voidType().id as u64) && sig[1] == 0)
}
