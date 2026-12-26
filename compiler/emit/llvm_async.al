/// Structured `async let x: T = { ... }` / `await x` lowering via real POSIX `pthread_create` + `pthread_join`!
///
/// Design:
/// - `AstStmtParser` parses `async let name: T = { block }` as `AstKind.letStatement()` with `aux = 3` and `b = blockNode`.
/// - During parent lowering, `LlvmAsync.lowerAsyncLet` captures the parent's active `lvars` snapshot into a heap `%al_obj`
///   capture box (`calloc(32, 8)` via `__al_async_alloc`), stores the captured values (scalars, pointers, `Span<T>`,
///   or `%al_obj` structs by pointer/value), spawns a real OS pthread via `@__al_async_spawn(fnPtr, ctxPtr) -> i64`,
///   and records the async task in `bst[184..]` so `LlvmBinEmit` outlines `@__al_async_<id>(ptr %ctx) -> ptr` right after
///   the parent function.
/// - `await name` (`LlvmExprP2.lowerIdent` when `si` has bit `0x20000` set) calls `@__al_async_join(handle, ctx) -> i64`
///   once, caching the joined result in an entry alloca so repeated reads or RAII cleanup never double-join.
proven mod compiler.emit.llvm_async

use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_raii
use compiler.parser.cursor

/// `al` structured concurrency (`async let` / `await`) capture & thunk outliner.
pub struct LlvmAsync {
    /// Synthetic `ownerToken` marking an outlined `@__al_async_<id>` worker function reference.
    pub static fun asyncFnOwnerTag() -> u32 { 0xFFFF_FFDD }

    /// Synthetic `nameToken`s under `0xFFFF_FFDF` for async & closure runtime helpers.
    pub static fun synthAsyncAlloc() -> u32 { 0xFFFF_FF30 }
    pub static fun synthAsyncSpawn() -> u32 { 0xFFFF_FF31 }
    pub static fun synthAsyncJoin() -> u32 { 0xFFFF_FF32 }
    pub static fun synthAsyncSpan() -> u32 { 0xFFFF_FF33 }
    pub static fun synthClsSet() -> u32 { 0xFFFF_FF35 }
    pub static fun synthClsGet() -> u32 { 0xFFFF_FF36 }

    /// `lvars[base+1]` flag marking a local as an `async let` handle (auto-joined on first `await x` / read).
    pub static fun asyncHandleFlag() -> u64 { 0x20000 }

    /// Returns `true` iff local `i` in `lvars` is a pointer/slot-backed variable (`Atomic`, `Semaphore`, `var`).
    private static fun isSlotLocal(_ lvars: Span<u64>, at base: usize) -> bool {
        (lvars[base +% 1] & 0x10000) == 0
    }

    /// Returns the number of 64-bit capture words (`0`, `1`, or `2`) for local type `tyId`.
    /// Note: `f32` (`18`) and `f64` (`19`) are captured via raw bitcast to `i64` (1 word each).
    private static fun capturableWords(tyId: u32, isSlot: bool) -> u32 {
        if isSlot {
            return 1
        }
        if tyId == 13 {
            return 1
        }
        if LlvmTy.isSpan(LlvmTy.fromIdentifier(tyId)) {
            return 2
        }
        if tyId == 0 || tyId == 16 || tyId == 17 || (tyId >= 20 && tyId <= 22) {
            return 0
        }
        1
    }

    /// Emits a store of `val` into capture buffer `ctx` at `i64` slot `wordIdx`.
    private static fun storeCapWord(
        ir: inout Span<u64>, bst: inout Span<u32>, ctx: LlvmVal, wordIdx: u32, _ val: LlvmVal
    ) {
        let ep: LlvmVal = LlvmBuilder.ptrElementPointer(&ir, &bst, LlvmVal(reg: ctx.reg, ty: LlvmTy(id: 32)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), wordIdx as u64))
        LlvmBuilder.store(&ir, &bst, val, into: ep, ty: LlvmTy.i64())
    }

    /// Emits a load of `i64` from capture buffer `ctx` at `i64` slot `wordIdx`.
    pub static fun loadCapWord(
        ir: inout Span<u64>, bst: inout Span<u32>, ctx: LlvmVal, wordIdx: u32
    ) -> LlvmVal {
        let ep: LlvmVal = LlvmBuilder.ptrElementPointer(&ir, &bst, LlvmVal(reg: ctx.reg, ty: LlvmTy(id: 32)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), wordIdx as u64))
        LlvmBuilder.load(&ir, &bst, ep, LlvmTy.i64())
    }

    private static fun packSingleCapture(
        _ lvars: Span<u64>, base: usize, ctx: LlvmVal, wordOff: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> u32 {
        let isSlot: bool = LlvmAsync.isSlotLocal(lvars, at: base)
        let reg = (lvars[base +% 1] & 0xFFFF) as u32
        let tyId = (lvars[base +% 2] & 0x00FF_FFFF) as u32
        let nw: u32 = LlvmAsync.capturableWords(tyId: tyId, isSlot: isSlot)
        if nw == 0 || wordOff +% nw > 63 {
            return 0
        }
        if isSlot {
            let addr: LlvmVal = LlvmAsync.ptrToU64(&ir, &bst, &cpool, LlvmVal(reg: reg, ty: LlvmTy.pointerType()))
            LlvmAsync.storeCapWord(&ir, &bst, ctx: ctx, wordIdx: wordOff, addr)
            return 1
        }
        let ty = LlvmTy.fromIdentifier(tyId)
        let v = LlvmVal(reg: reg, ty: ty)
        if tyId == 13 {
            let slot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject())
            LlvmBuilder.store(&ir, &bst, v, into: slot, ty: LlvmTy.userObject())
            let addr: LlvmVal = LlvmAsync.ptrToU64(&ir, &bst, &cpool, slot)
            LlvmAsync.storeCapWord(&ir, &bst, ctx: ctx, wordIdx: wordOff, addr)
            return 1
        }
        if LlvmTy.isSpan(ty) {
            let pU64: LlvmVal = LlvmAsync.ptrToU64(&ir, &bst, &cpool, LlvmBuilder.spanPointer(&ir, &bst, v))
            let lU64: LlvmVal = LlvmBuilder.spanLength(&ir, &bst, v)
            LlvmAsync.storeCapWord(&ir, &bst, ctx: ctx, wordIdx: wordOff, pU64)
            LlvmAsync.storeCapWord(&ir, &bst, ctx: ctx, wordIdx: wordOff +% 1, lU64)
            return 2
        }
        let w64: LlvmVal = LlvmAsync.valToWord64(&ir, &bst, &cpool, v)
        LlvmAsync.storeCapWord(&ir, &bst, ctx: ctx, wordIdx: wordOff, w64)
        1
    }

    private static fun ptrToU64(ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, _ p: LlvmVal) -> LlvmVal {
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        ar[0] = p.reg
        at[0] = LlvmTy.pointerType().id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF47, ar, at, argc: 1, returnType: LlvmTy.i64())
    }

    pub static fun u64ToPtr(ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, _ w: LlvmVal, target: LlvmTy) -> LlvmVal {
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        ar[0] = w.reg
        at[0] = LlvmTy.i64().id
        let p: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF99, ar, at, argc: 1, returnType: LlvmTy.pointerType())
        LlvmVal(reg: p.reg, ty: target)
    }

    pub static fun valToWord64(ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, _ v: LlvmVal) -> LlvmVal {
        if LlvmTy.isAnyPtr(v.ty) {
            return LlvmAsync.ptrToU64(&ir, &bst, &cpool, v)
        }
        if v.ty.id == 18 {
            return LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.bitcast(&ir, &bst, v, to: LlvmTy.i32()), to: LlvmTy.i64())
        }
        if v.ty.id == 19 {
            return LlvmBuilder.bitcast(&ir, &bst, v, to: LlvmTy.i64())
        }
        LlvmBuilder.coerce(&ir, &bst, v, to: LlvmTy.i64())
    }

    pub static fun word64ToVal(ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, _ w: LlvmVal, to ty: LlvmTy) -> LlvmVal {
        if LlvmTy.isAnyPtr(ty) {
            return LlvmAsync.u64ToPtr(&ir, &bst, &cpool, w, target: ty)
        }
        if ty.id == 18 {
            return LlvmBuilder.bitcast(&ir, &bst, LlvmBuilder.coerce(&ir, &bst, w, to: LlvmTy.i32()), to: LlvmTy.f32())
        }
        if ty.id == 19 {
            return LlvmBuilder.bitcast(&ir, &bst, w, to: LlvmTy.f64())
        }
        LlvmBuilder.coerce(&ir, &bst, w, to: ty)
    }

    /// Packs all capturable `lvars[0..lvarN)` into a 256B `ctx` frame starting at word 2.
    pub static fun packCapturesIntoCtx(
        _ lvars: Span<u64>, lvarN: usize, ctx: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> u32 {
        var wordOff: u32 = 2
        var cCnt: u32 = 0
        for i in 0..lvarN {
            let base: usize = i *% 3
            if base +% 2 >= lvars.count {
                break
            }
            if (lvars[base +% 1] & LlvmAsync.asyncHandleFlag()) != 0 {
                continue
            }
            let nw: u32 = LlvmAsync.packSingleCapture(lvars, base: base, ctx: ctx, wordOff: wordOff, &ir, &bst, &cpool)
            if nw == 0 {
                continue
            }
            wordOff +%= nw
            cCnt +%= 1
        }
        cCnt
    }

    /// Returns `true` iff the `{ ... }` closure starting at `lbTok` has an explicit parameter list (`{ x, y in ... }`).
    private static fun hasClosureParams(_ tokens: Span<u64>, lbTok: u32) -> bool {
        var j = (lbTok as usize) +% 1
        for j < tokens.count limit 12 {
            let tk: u8 = tokenKind(tokens[j])
            if tk == 20 {
                return true
            }
            if tk != 25 && tk != 39 {
                return false
            }
            j +%= 1
        }
        false
    }

    /// Lowers a `() -> void` closure expression (`AstKind.closureExpression()`, `tok = lbTok`) into an outlined
    /// `@__al_async_<id>() -> void` thunk backed by a stack capture box (`__al_cls_set(id, &capBox)`).
    pub static fun lowerClosureExpr(
        _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let lbTok: u32 = AstArena.nodeToken(ast, node)
        if bst.count < 256 || (bst[184] as usize) >= 16 || LlvmAsync.hasClosureParams(tokens, lbTok: lbTok) {
            return LlvmBuilder.fnRef(&ir, &bst, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF40)
        }
        let qIdx = bst[184] as usize
        let clsId: u32 = bst[183]
        bst[183] = clsId +% 1
        let lvarN = bst[5] as usize
        let ctx: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject())
        let _cCnt: u32 = LlvmAsync.packCapturesIntoCtx(lvars, lvarN: lvarN, ctx: ctx, &ir, &bst, &cpool)
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), clsId as u64).reg
        at[0] = LlvmTy.i64().id
        ar[1] = ctx.reg
        at[1] = LlvmTy.pointerType().id
        let _s: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: LlvmAsync.synthClsSet(), ar, at, argc: 2, returnType: LlvmTy.voidType())
        let cb: usize = 188 +% (qIdx *% 4)
        bst[cb] = clsId
        bst[cb +% 1] = lbTok
        bst[cb +% 2] = 0x8000_0000
        bst[cb +% 3] = lvarN as u32
        bst[184] = (qIdx +% 1) as u32
        LlvmBuilder.fnRef(&ir, &bst, ownerToken: LlvmAsync.asyncFnOwnerTag(), nameToken: clsId)
    }

    /// Lowers `async let name: T = { block }` in the parent function:
    /// packs active locals into a 256B capture frame, spawns a real pthread running `@__al_async_<id>`,
    /// and binds `name` as an async handle (auto-joined on `await name`!).
    pub static fun lowerAsyncLet(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ node: u32,
        declarationType: LlvmTy, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        if bst.count < 256 {
            return
        }
        let qIdx = bst[184] as usize
        if qIdx >= 16 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.scopeLimit16(), tok: AstArena.nodeToken(ast, node))
            return
        }
        let asyncId: u32 = bst[183]
        bst[183] = asyncId +% 1
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        let ctx: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: LlvmAsync.synthAsyncAlloc(), ar, at, argc: 0, returnType: LlvmTy.pointerType())
        let lvarN = bst[5] as usize
        let _cCnt: u32 = LlvmAsync.packCapturesIntoCtx(lvars, lvarN: lvarN, ctx: ctx, &ir, &bst, &cpool)
        let fnPtr: LlvmVal = LlvmBuilder.fnRef(&ir, &bst, ownerToken: LlvmAsync.asyncFnOwnerTag(), nameToken: asyncId)
        ar[0] = fnPtr.reg
        at[0] = LlvmTy.pointerType().id
        ar[1] = ctx.reg
        at[1] = LlvmTy.pointerType().id
        let _sp: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: LlvmAsync.synthAsyncSpawn(), ar, at, argc: 2, returnType: LlvmTy.voidType())
        let capBase: usize = 188 +% (qIdx *% 4)
        bst[capBase] = asyncId
        bst[capBase +% 1] = AstArena.nodeB(ast, node)
        bst[capBase +% 2] = declarationType.id
        bst[capBase +% 3] = lvarN as u32
        bst[184] = (qIdx +% 1) as u32
        let nt: u32 = AstArena.nodeToken(ast, node)
        if (nt as usize) < tokens.count {
            let n = bst[5] as usize
            let base: usize = n *% 3
            if base +% 2 < lvars.count {
                lvars[base] = AstArena.tokenHash(src, tokens[nt as usize])
                lvars[base +% 1] = (ctx.reg as u64) | 0x10000 | LlvmAsync.asyncHandleFlag()
                lvars[base +% 2] = (declarationType.id as u64) | ((0xFFFF_FFFF as u64) << 32)
                bst[5] = (n +% 1) as u32
            }
            LlvmRaii.registerAsyncHandle(src, tokens, nameToken: nt, ctxReg: ctx.reg, &ir, &bst)
        }
    }

    /// Emits `let ctx = __al_cls_get(clsId)` inside an outlined `() -> void` closure thunk.
    pub static fun loadClosureEnv(clsId: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        ar[0] = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), clsId as u64).reg
        at[0] = LlvmTy.i64().id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: LlvmAsync.synthClsGet(), ar, at, argc: 1, returnType: LlvmTy.pointerType())
    }

    /// Unpacks captured parent `lvars[0..snapCount)` from worker param `%0` (`ptr %ctx`) into `wLvars`.
    pub static fun unpackCapturesIntoWorker(
        _ parentLvars: Span<u64>, snapCount: usize, ctxParam: LlvmVal,
        wLvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        var wordOff: u32 = 2
        for i in 0..snapCount {
            let base: usize = i *% 3
            if base +% 2 >= parentLvars.count {
                break
            }
            if (parentLvars[base +% 1] & LlvmAsync.asyncHandleFlag()) != 0 {
                continue
            }
            let isSlot: bool = LlvmAsync.isSlotLocal(parentLvars, at: base)
            let tyId = (parentLvars[base +% 2] & 0x00FF_FFFF) as u32
            let nw: u32 = LlvmAsync.capturableWords(tyId: tyId, isSlot: isSlot)
            if nw == 0 || wordOff +% nw > 63 {
                continue
            }
            let wb: usize = (bst[5] as usize) *% 3
            if wb +% 2 >= wLvars.count {
                break
            }
            wLvars[wb] = parentLvars[base]
            wLvars[wb +% 2] = parentLvars[base +% 2]
            if isSlot || tyId == 13 {
                let pVal: LlvmVal = LlvmAsync.u64ToPtr(&ir, &bst, &cpool, LlvmAsync.loadCapWord(&ir, &bst, ctx: ctxParam, wordIdx: wordOff), target: LlvmTy.pointerType())
                wLvars[wb +% 1] = pVal.reg as u64
            } else if LlvmTy.isSpan(LlvmTy.fromIdentifier(tyId)) {
                let ptrV: LlvmVal = LlvmAsync.u64ToPtr(&ir, &bst, &cpool, LlvmAsync.loadCapWord(&ir, &bst, ctx: ctxParam, wordIdx: wordOff), target: LlvmTy.pointerType())
                let lenV: LlvmVal = LlvmAsync.loadCapWord(&ir, &bst, ctx: ctxParam, wordIdx: wordOff +% 1)
                var ar = Span<u32>(stack: 2)
                var at = Span<u32>(stack: 2)
                ar[0] = ptrV.reg
                at[0] = LlvmTy.pointerType().id
                ar[1] = lenV.reg
                at[1] = LlvmTy.i64().id
                let spV: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: LlvmAsync.synthAsyncSpan(), ar, at, argc: 2, returnType: LlvmTy.fromIdentifier(tyId))
                wLvars[wb +% 1] = (spV.reg as u64) | 0x10000
            } else {
                let v: LlvmVal = LlvmAsync.word64ToVal(&ir, &bst, &cpool, LlvmAsync.loadCapWord(&ir, &bst, ctx: ctxParam, wordIdx: wordOff), to: LlvmTy.fromIdentifier(tyId))
                wLvars[wb +% 1] = (v.reg as u64) | 0x10000
            }
            bst[5] +%= 1
            wordOff +%= nw
        }
    }

    /// Emits `await handle` -> calls `@__al_async_join(ptr %ctx) -> i64` and converts to `targetTy`.
    pub static fun emitJoin(
        ctxReg: u32, targetTy: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        ar[0] = ctxReg
        at[0] = LlvmTy.pointerType().id
        let raw: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: LlvmAsync.synthAsyncJoin(), ar, at, argc: 1, returnType: LlvmTy.i64())
        LlvmAsync.word64ToVal(&ir, &bst, &cpool, raw, to: targetTy)
    }

    /// Emits worker epilogue: stores `resultVal` into `ctx[1]` and returns `null` (`ptr`).
    pub static fun emitWorkerReturn(
        ctxParam: LlvmVal, resultVal: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        if resultVal.ty.id != 0 {
            let w64: LlvmVal = LlvmAsync.valToWord64(&ir, &bst, &cpool, resultVal)
            LlvmAsync.storeCapWord(&ir, &bst, ctx: ctxParam, wordIdx: 1, w64)
        }
        let zPtr: LlvmVal = LlvmAsync.u64ToPtr(&ir, &bst, &cpool, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0), target: LlvmTy.pointerType())
        LlvmBuilder.ret(&ir, &bst, zPtr, expected: LlvmTy.pointerType())
    }
}

test "LlvmAsync synthetic async & closure tokens are distinct and emitWorkerReturn emits ret" {
    expect(LlvmAsync.synthAsyncAlloc() != LlvmAsync.synthAsyncSpawn())
    expect(LlvmAsync.synthAsyncSpawn() != LlvmAsync.synthAsyncJoin())
    expect(LlvmAsync.synthClsSet() != LlvmAsync.synthClsGet())
    var ir = Span<u64>(stack: 64)
    var bst = Span<u32>(stack: 32)
    var cpool = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    LlvmAsync.emitWorkerReturn(ctxParam: LlvmVal(reg: 0x8000, ty: LlvmTy.pointerType()), resultVal: LlvmVal(reg: 0, ty: LlvmTy.voidType()), &ir, &bst, &cpool)
    expect(bst[0] >= 2)
}
