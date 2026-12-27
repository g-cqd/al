/// Scope-exit RAII auto-release & heap/mapped `Span<T>` cleanup lowering (`compiler/emit/llvm_raii.al`).
///
/// Closes P0 (silent memory leak in `al` codegen):
/// - Automatically emits LIFO cleanup calls on every scope exit (block end, `return`, tail return,
///   `break`, `continue`, `try` error propagation) for:
///   1. Scope-managed `Span<T>(heap: N)`, `Span<T>(capacity: N)` (dynamic `N`), and `Span<T>(mapped: N)`
///      -> calls `@HeapBuf__free` / `@HeapBuf__munmap` / `@HeapBuf__munmap_u64`.
///   2. `Releasable` `linear struct` locals (0-arg `consuming fun release()`)
///      -> calls `@<Owner>__release(val)`.
/// - Every tracked binding gets a 1-bit `i1` stack liveness flag (`1` = still owned, `0` = transferred/released).
///   Disarming on `return x`, tail `x`, `x.deallocate()`, `consume x`, or consuming method calls
///   (`x.release()`, `x.releaseZeroized()`, etc.) guarantees **zero double-free** and **zero leaks**!
///
/// Layout inside `bst[82..148]` (16-entry RAII table parallel to `bst[32..49]` defers):
/// - `bst[82]`: active RAII entry count (`0..16`), interleaved via `bst[33..48]` synthetic entries
///   `0x4000_0000 | raiiIndex` so user `defer { ... }` and auto-release run in exact LIFO order.
/// - Each RAII entry `r` (`0..15`) occupies 4 `u32` words at `bst[84 + r * 4 .. +4]`:
///   - `[0]`: `kind | (valTyId << 8) | (isAlloca ? 0x10000 : 0)` (`kind`: `1=heapFree`, `2=munmap`, `3=munmap64`, `4=release`)
///   - `[1]`: value register (`slot.reg` if `isAlloca`, else SSA `val.reg`)
///   - `[2]`: live-flag alloca register (`ptr` to `i1`: `1` = owned, `0` = disarmed)
///   - `[3]`: `nameToken` (low 20 bits) | `releaseTag` or `ownerToken` stored in `bst[148 + r]`
/// - `bst[148 + r]` (`r = 0..15`): `ownerToken` for `Releasable` `linear struct` (or `0xFFFF_FFFF` for `Span`).
/// - `bst[164 + r]` (`r = 0..15`): `nameHashLo32` for fast binding disarm matching.
/// - `bst[180]`: last lowered `Span` heap-kind tag (`0` = none, `1` = `heap`/`capacity`, `2` = `mapped`, `3` = `mapped64`).
/// - Total `bst` size: `184` words (`Span<u32>(stack: 184)`).
proven mod compiler.emit.llvm_raii

use compiler.abi.wire
use compiler.ast.arena
use compiler.ast.tok_hash
use compiler.emit.llvm_builder
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_ir_ty
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.sema.symbols_meta

pub struct LlvmRaii {
    /// Synthetic defer marker bit distinguishing an RAII entry (`0x4000_0000 | idx`) from an AST defer block.
    pub static fun raiiDeferBit() -> u32 { 0x4000_0000 }

    /// Restores defer & RAII stack depths when leaving a lexical block.
    pub static fun restoreScope(savedDefers: u32, savedRaii: u32, bst: inout Span<u32>) {
        if bst.count >= 33 {
            bst[32] = savedDefers
        }
        if bst.count >= 184 {
            bst[82] = savedRaii
        }
    }

    /// Resets RAII & loop-label state slots in `bst`.
    pub static fun reset(bst: inout Span<u32>) {
        if bst.count < 184 { return }
        bst[82] = 0
        bst[180] = 0
        if bst.count >= 256 {
            bst[49] = 0
            bst[185] = 0
            bst[186] = 0
            bst[187] = 0
            bst[247] = 0
            bst[248] = 0
            bst[249] = 0
            bst[255] = 0
        }
    }

    /// Records the heap/mapped allocation tag of the just-lowered `Span` constructor in `bst[180]`.
    pub static fun noteSpanAlloc(isMapped: bool, styId: u32, bst: inout Span<u32>) {
        if bst.count < 184 {
            return
        }
        let is64: bool = styId == 9 || styId == 24 || styId == 26
        bst[180] = isMapped ? (is64 ? 3 : 2) : 1
    }

    /// Consumes and clears the pending `Span` alloc tag (`0` = none, `1` = free, `2` = munmap, `3` = munmap64).
    pub static fun takeSpanAlloc(bst: inout Span<u32>) -> u32 {
        if bst.count < 184 {
            return 0
        }
        let tag: u32 = bst[180]
        bst[180] = 0
        tag
    }

    /// Computes the `ownerPrefixHash` (`"Owner."`) of a newly bound local, falling back to the
    /// initializer's inferred return owner prefix (`let r = returnLinear(...)`) when `ownerToken` is absent.
    private static fun resolveOwnerPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>,
        ownerToken: u32, initializeN: u32
    ) -> u64 {
        if ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count {
            return SemaTable.ownerPrefixHash(src, tokens, ownerToken: ownerToken)
        }
        initializeN != 0 ? LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: initializeN, depth: 0) : 0
    }

    /// Looks up a 0-arg `consuming fun release()` belonging to a `linear struct` (`symLinearReleaseBit`)
    /// for `ownerPrefix` (`"Owner."`), returning its hashed callee key (`0` if not an auto-RAII linear type).
    pub static fun releasableLinearKey(
        _ syms: Span<u64>, symbolCount: u32, ownerPrefix: u64
    ) -> u64 {
        if ownerPrefix == 0 {
            return 0
        }
        let h: u64 = TokHash.fnv64Continue(ownerPrefix, b"release", off: 0, len: 7)
        let r: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, h)
        if r == 0xFFFF_FFFF {
            return 0
        }
        let rb: usize = ((r as usize) *% SemaMeta.symStride(syms)) +% 9
        (rb < syms.count && ((syms[rb] >> Wire.symLinearReleaseBit) & 1) != 0) ? h : 0
    }

    private static fun pushRaiiEntry(
        _ src: Span<u8>, _ tokens: Span<u64>, _ meta: Span<u32>, relKey: u64,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        let r = bst[82] as usize
        let d = bst[32] as usize
        if r >= 16 || d >= 16 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.scopeLimit16(), tok: meta.count > 1 ? meta[1] : 0xFFFF_FFFF)
            return
        }
        let kind: u32 = meta[0]
        let nameToken: u32 = meta[1]
        let valReg: u32 = meta[2]
        let valTyId: u32 = meta[3]
        let isAlloca: bool = meta[4] != 0
        let valTy = LlvmTy.fromIdentifier(valTyId)
        var slotReg: u32 = valReg
        if !isAlloca {
            // Spill SSA value into an entry-block alloca so cleanup blocks always dominate all uses
            // even across conditional branches (`if ... { let r = ... }`).
            let spillSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, valTy)
            LlvmBuilder.store(&ir, &bst, LlvmVal(reg: valReg, ty: valTy), into: spillSlot, ty: valTy)
            slotReg = spillSlot.reg
        }
        let liveSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i1)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 1), into: liveSlot, ty: LlvmTy.i1)
        let base: usize = 84 +% (r *% 4)
        bst[base] = kind | ((valTyId & 0xFF) << 8) | 0x10000
        bst[base +% 1] = slotReg
        bst[base +% 2] = liveSlot.reg
        bst[base +% 3] = kind == 4 ? (((relKey >> 16) & 0xFFFF_FFFF) as u32) : nameToken
        bst[148 +% r] = kind == 4 ? (Wire.calleeTag | ((relKey & Wire.calleeKeyMask) as u32)) : 0xFFFF_FFFF
        bst[164 +% r] = (AstArena.tokenHash(src, tokens[nameToken as usize]) & 0xFFFF_FFFF) as u32
        bst[82] = (r +% 1) as u32
        bst[33 +% d] = LlvmRaii.raiiDeferBit() | (r as u32)
        bst[32] = (d +% 1) as u32
    }

    /// Registers a scope-exit RAII cleanup for a newly bound local (`let` or `var`).
    /// `info = [nameToken, valReg, valTyId, isAlloca, ownerToken, initializeN, spanAllocTag]`.
    pub static fun registerBinding(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ info: Span<u32>,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        if bst.count < 184 || info.count < 7 || (info[0] as usize) >= tokens.count {
            return
        }
        let valTyId: u32 = info[2]
        let spanAllocTag: u32 = info[6]
        var meta = Span<u32>(stack: 5)
        meta[1] = info[0]
        meta[2] = info[1]
        meta[3] = valTyId
        meta[4] = info[3]
        if spanAllocTag != 0 && LlvmExprP1.isSpanType(valTyId) {
            meta[0] = spanAllocTag
            LlvmRaii.pushRaiiEntry(src, tokens, meta, relKey: 0, &ir, &bst)
            return
        }
        if valTyId != 13 {
            return
        }
        let pfx: u64 = LlvmRaii.resolveOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, ownerToken: info[4], initializeN: info[5])
        let relKey: u64 = LlvmRaii.releasableLinearKey(syms, symbolCount: bst[25], ownerPrefix: pfx)
        if relKey != 0 {
            meta[0] = 4
            LlvmRaii.pushRaiiEntry(src, tokens, meta, relKey: relKey, &ir, &bst)
        }
    }

    /// Registers a scope-exit RAII cleanup for an `async let` handle (`__al_async_drop(ctx)` -> idempotent join + `free(ctx)`),
    /// guaranteeing Swift-style structured concurrency even on early `return` or `throw` before `await`!
    pub static fun registerAsyncHandle(
        _ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32, ctxReg: u32,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        if bst.count < 184 || (nameToken as usize) >= tokens.count {
            return
        }
        var meta = Span<u32>(stack: 5)
        meta[0] = 5
        meta[1] = nameToken
        meta[2] = ctxReg
        meta[3] = LlvmTy.pointerType.id
        meta[4] = 0
        LlvmRaii.pushRaiiEntry(src, tokens, meta, relKey: 0, &ir, &bst)
    }

    /// Disarms the innermost active RAII cleanup matching identifier `nameToken` (on `return x`, `x.deallocate()`,
    /// `x.release()`, consuming calls, or reassignment). Safe no-op if `nameToken` is not RAII-tracked.
    pub static fun disarmName(
        _ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        if bst.count < 184 || bst[82] == 0 || (nameToken as usize) >= tokens.count {
            return
        }
        let h32 = (AstArena.tokenHash(src, tokens[nameToken as usize]) & 0xFFFF_FFFF) as u32
        var i = bst[82] as usize
        for _step in 0..16 {
            if i == 0 {
                return
            }
            i -%= 1
            if (bst[84 +% (i *% 4)] & 0xFF) == 5 {
                continue
            }
            if bst[164 +% i] == h32 {
                let liveReg: u32 = bst[84 +% (i *% 4) +% 2]
                LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 0), into: LlvmVal(reg: liveReg, ty: LlvmTy.pointerType), ty: LlvmTy.i1)
                return
            }
        }
    }

    /// Cleans up any live RAII entry for `nameToken` before a reassignment overwrites its slot,
    /// then re-arms its `liveSlot` flag to `1` so the new value will be released at scope exit.
    /// Cleans up any live RAII entry for `nameToken` before a reassignment overwrites its slot,
    /// skipping cleanup if the new pointer matches the old pointer (e.g. `arena = ensureArenaSpace(&arena, ...)`
    /// returning the same buffer unchanged!), then re-arms its `liveSlot` flag to `1`.
    pub static fun cleanupBeforeReassign(
        _ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32, newVal: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        if bst.count < 184 || bst[82] == 0 || (nameToken as usize) >= tokens.count {
            return
        }
        let h32 = (AstArena.tokenHash(src, tokens[nameToken as usize]) & 0xFFFF_FFFF) as u32
        var i = bst[82] as usize
        for _step in 0..16 {
            if i == 0 { return }
            i -%= 1
            let base: usize = 84 +% (i *% 4)
            let kind: u32 = bst[base] & 0xFF
            if kind == 5 { continue }
            if bst[164 +% i] == h32 {
                if kind >= 1 && kind <= 3 && LlvmExprP1.isSpanType(newVal.ty.id) {
                    let oldVal: LlvmVal = LlvmBuilder.load(&ir, &bst, LlvmVal(reg: bst[base +% 1], ty: LlvmTy.pointerType), newVal.ty)
                    let oldPtr: LlvmVal = LlvmBuilder.spanPointer(&ir, &bst, oldVal)
                    let newPtr: LlvmVal = LlvmBuilder.spanPointer(&ir, &bst, newVal)
                    let isDiff: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpNotEquals, oldPtr, newPtr)
                    let lClean: u32 = LlvmBuilder.nextLabel(&bst)
                    let lSkip: u32 = LlvmBuilder.nextLabel(&bst)
                    LlvmBuilder.conditionBranch(&ir, &bst, isDiff, thenL: lClean, elseL: lSkip)
                    LlvmBuilder.label(&ir, &bst, lClean)
                    LlvmRaii.emitCleanup(idx: i as u32, &ir, &bst, &cpool)
                    LlvmBuilder.br(&ir, &bst, to: lSkip)
                    LlvmBuilder.label(&ir, &bst, lSkip)
                } else {
                    LlvmRaii.emitCleanup(idx: i as u32, &ir, &bst, &cpool)
                }
                let liveReg: u32 = bst[base +% 2]
                LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 1), into: LlvmVal(reg: liveReg, ty: LlvmTy.pointerType), ty: LlvmTy.i1)
                return
            }
        }
    }

    /// Disarms RAII if `exprNode` is an identifier or `move`/`consume` wrapping an identifier (e.g., `return s`).
    pub static fun disarmExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        if exprNode == 0 || bst.count < 184 || bst[82] == 0 {
            return
        }
        var cur: u32 = exprNode
        for _step in 0..4 {
            let k: u32 = AstArena.nodeKind(ast, cur)
            if k == AstKind.ident {
                LlvmRaii.disarmName(src, tokens, nameToken: AstArena.nodeToken(ast, cur), &ir, &bst)
                return
            }
            if k == AstKind.tryExpression {
                cur = AstArena.nodeA(ast, cur)
            } else {
                return
            }
        }
    }

    /// Emits the conditional cleanup call (`if live != 0 { free/munmap/release(val) }`) for RAII entry `idx`.
    pub static fun emitCleanup(
        idx: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let r = (idx & 0xF) as usize
        if bst.count < 184 || r >= (bst[82] as usize) {
            return
        }
        let base: usize = 84 +% (r *% 4)
        let packed: u32 = bst[base]
        let kind: u32 = packed & 0xFF
        let valTy = LlvmTy.fromIdentifier((packed >> 8) & 0xFF)
        let liveV: LlvmVal = LlvmBuilder.load(&ir, &bst, LlvmVal(reg: bst[base +% 2], ty: LlvmTy.pointerType), LlvmTy.i1)
        let lDrop: u32 = LlvmBuilder.nextLabel(&bst)
        let lDone: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, liveV, thenL: lDrop, elseL: lDone)
        LlvmBuilder.label(&ir, &bst, lDrop)
        let val: LlvmVal = (packed & 0x10000) != 0
        ? LlvmBuilder.load(&ir, &bst, LlvmVal(reg: bst[base +% 1], ty: LlvmTy.pointerType), valTy)
        : LlvmVal(reg: bst[base +% 1], ty: valTy)
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        ar[0] = val.reg
        at[0] = val.ty.id
        let ot: u32 = kind == 4 ? bst[148 +% r] : 0xFFFF_FFDF
        let nt: u32 = kind == 4 ? bst[base +% 3] : (kind == 5 ? 0xFFFF_FF34 : (kind == 3 ? 0xFFFF_FF44 : (kind == 2 ? 0xFFFF_FF43 : 0xFFFF_FF60)))
        let _c: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: ot, nameToken: nt, ar, at, argc: 1, returnType: LlvmTy.voidType)
        LlvmBuilder.br(&ir, &bst, to: lDone)
        LlvmBuilder.label(&ir, &bst, lDone)
    }
}

test "LlvmRaii emits guarded cleanup branch when an RAII drop slot is registered" {
    var ir = Span<u64>(stack: 64)
    var bst = Span<u32>(stack: 256)
    var cpool = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    let liveSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i1)
    bst[82] = 1
    bst[84] = 1 | (LlvmTy.spanU8.id << 8)
    bst[85] = 1
    bst[86] = liveSlot.reg
    bst[87] = 0
    let before: u32 = bst[0]
    LlvmRaii.emitCleanup(idx: 0, &ir, &bst, &cpool)
    expect(bst[0] > before && bst[2] >= 2)
}
