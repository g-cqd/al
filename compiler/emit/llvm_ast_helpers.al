/// Strongly-Typed AST -> `LlvmBuilder` Statement, Module & Test Lowering (Zero Strings).
///
/// Lowers full functions, structs, `if`/`else if`/`else`, `switch`/`case`/`default`, `for i in lo..hi`,
/// `for cond`, `break`/`continue`, compound assigns, `return`, and inline `test` blocks strictly
/// into nominal `LlvmBuilder` SSA IR, then serializes via `LlvmRender`.
/// `bst[24]=ret_ty_id`, `bst[25]=sym_cnt`.
proven mod compiler.emit.llvm_ast_helpers

use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.emit.llvm_builder
use compiler.emit.llvm_collections
use compiler.emit.llvm_computed
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_expr_init
use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_expr_p2
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_lower_expr
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_proto
use compiler.emit.llvm_raii
use compiler.emit.llvm_str_ops
use compiler.emit.llvm_str_ops2
use compiler.emit.llvm_text_opt
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.target_facts
/// Strongly-typed statement & module lowering engine (zero text generation during lowering).
pub struct LlvmAstHelpers {
    pub static fun bindSwitchArmPayload(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        patN: u32, scrut: LlvmVal, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        if AstArena.nodeKind(ast, patN) != AstKind.call {
            return
        }
        let aCnt = AstArena.nodeAux(ast, patN) as usize
        let aOff = AstArena.nodeB(ast, patN) as usize
        for ai in 0..aCnt {
            if aOff +% ai >= extra.count {
                break
            }
            let argN: u32 = extra[aOff +% ai]
            let valN: u32 = AstArena.nodeKind(ast, argN) == AstKind.callArgument ? AstArena.nodeA(ast, argN) : argN
            if AstArena.nodeKind(ast, valN) == AstKind.ident {
                let pv: LlvmVal = scrut.ty.id == 13
                ? LlvmObjOps.objectGet(&ir, &bst, scrut, fieldIndex: (ai +% 1) as u32, fieldType: LlvmTy.i64)
                : LlvmBuilder.coerce(&ir, &bst, scrut, to: LlvmTy.i64)
                LlvmObjOps.lvarBindSSAOwner(src, tokens, AstArena.nodeToken(ast, valN), pv, ownerToken: 0xFFFF_FFFF, &lvars, &bst)
            }
        }
    }
    /// Returns `true` iff `patN` is a `.variant` or `.variant(args)` enum pattern.
    private static fun isDotVariantPat(_ ast: Span<u32>, patN: u32) -> bool {
        let pk: u32 = AstArena.nodeKind(ast, patN)
        let targetNode: u32 = pk == AstKind.call ? AstArena.nodeA(ast, patN) : patN
        let tk: u32 = AstArena.nodeKind(ast, targetNode)
        (tk == AstKind.ident && AstArena.nodeAux(ast, targetNode) == 1)
            || (tk == AstKind.member && AstArena.nodeA(ast, targetNode) == 0)
    }
    /// Lowers a single `case` pattern expression (supporting `.variant`, `.variant(let x)`, and `Enum.variant(let x)`!).
    pub static fun lowerSwitchPattern(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, patN: u32, scrutOwner: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let pk: u32 = AstArena.nodeKind(ast, patN)
        let targetNode: u32 = pk == AstKind.call ? AstArena.nodeA(ast, patN) : patN
        let isDot: bool = LlvmAstHelpers.isDotVariantPat(ast, patN: patN)
        if isDot && scrutOwner != 0xFFFF_FFFF {
            let es: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: scrutOwner, nameToken: AstArena.nodeToken(ast, targetNode)))
            if es != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, es) == 0x80 {
                return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32, SemaTable.symbolParameterCount(syms, es) as u64)
            }
        }
        if pk == AstKind.call && (isDot || AstArena.nodeKind(ast, targetNode) == AstKind.member) {
            return LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, targetNode, &ir, &bst, &cpool)
        }
        LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, patN, &ir, &bst, &cpool)
    }
    pub static fun resolveMemberFieldOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, scrutN: u32, _ bst: Span<u32>
    ) -> u32 {
        let baseN: u32 = AstArena.nodeA(ast, scrutN)
        if AstArena.nodeKind(ast, baseN) != AstKind.ident {
            return 0xFFFF_FFFF
        }
        let lo: u32 = LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, baseN), lvars, bst)
        if lo == 0xFFFF_FFFF {
            return 0xFFFF_FFFF
        }
        let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: lo, nameToken: AstArena.nodeToken(ast, scrutN)))
        if fs == 0xFFFF_FFFF || SemaTable.symbolFileIdentifier(syms, fs) != bst[78] {
            return 0xFFFF_FFFF
        }
        let fNode: u32 = SemaTable.symbolNode(syms, fs)
        let ftn: u32 = fNode != 0 ? AstArena.nodeA(ast, fNode) : 0
        ftn != 0 ? AstArena.nodeToken(ast, ftn) : 0xFFFF_FFFF
    }
    /// Scans the current module (`bst[23]`) for its single local `enum` declaration (e.g. `NetError` in `std/net/tcp.al`),
    /// returning its name token if unique — used as fallback enum owner for untyped `catch error` / `.sendFailed` switches.
    pub static fun findSingleLocalEnumTok(_ ast: Span<u32>, _ extra: Span<u32>, _ bst: Span<u32>) -> u32 {
        let modRoot: u32 = bst.count >= 24 ? bst[23] : 0
        if modRoot == 0 {
            return 0xFFFF_FFFF
        }
        let dOff = AstArena.nodeA(ast, modRoot) as usize
        let dCnt = AstArena.nodeB(ast, modRoot) as usize
        var found: u32 = 0xFFFF_FFFF
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.enumDeclaration {
                if found != 0xFFFF_FFFF {
                    return 0xFFFF_FFFF
                }
                found = AstArena.nodeToken(ast, d)
            }
        }
        found
    }
    pub static fun resolveScrutOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, scrutN: u32, _ bst: Span<u32>
    ) -> u32 {
        if LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: scrutN, depth: 0) == LlvmCollections.stringPrefixHash() {
            return LlvmStrOps2.synthStringOwner()
        }
        let sk: u32 = AstArena.nodeKind(ast, scrutN)
        if sk == AstKind.ident { let lo: u32 = LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, scrutN), lvars, bst)
            return lo != 0xFFFF_FFFF ? lo : LlvmAstHelpers.findSingleLocalEnumTok(ast, extra, bst) }
        if sk == AstKind.member { return LlvmAstHelpers.resolveMemberFieldOwner(src, tokens, ast, syms, lvars, scrutN: scrutN, bst) }
        0xFFFF_FFFF
    }
    pub static fun matchSwitchArmPatterns(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, scrut: LlvmVal, arm: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let pn = AstArena.nodeAux(ast, arm) as usize
        let poff = AstArena.nodeA(ast, arm) as usize
        let scrutOwner: u32 = bst[20]
        var cond: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 0)
        for j in 0..pn {
            if poff +% j >= extra.count {
                break
            }
            let patN: u32 = extra[poff +% j]
            let pv: LlvmVal = LlvmAstHelpers.lowerSwitchPattern(src, tokens, ast, extra, syms, lvars, patN: patN, scrutOwner: scrutOwner, &ir, &bst, &cpool)
            var swI = Span<u32>(stack: 2)
            swI[0] = scrutOwner
            swI[1] = patN
            let eq: LlvmVal = LlvmStrOps2.emitSwitchTextEq(src, tokens, ast, extra, syms, lvars, scrut: scrut, pv: pv, swI, &ir, &bst, &cpool)
            cond = j == 0 ? eq : LlvmBuilder.binop(&ir, &bst, LlvmOp.bitOr, cond, eq)
        }
        cond
    }
    pub static fun checkReservedTarget(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32, bst: inout Span<u32>) {
        if (tok as usize) < tokens.count && TargetFactsEval.isTargetWord(src, tokens[tok as usize]) {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.runtimeTargetFact(), tok: tok)
        }
    }
    pub static fun pushDefer(_ ast: Span<u32>, deferNode: u32, bst: inout Span<u32>) {
        if bst.count < 64 {
            return
        }
        let d = bst[32] as usize
        if d >= 16 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.scopeLimit16(), tok: AstArena.nodeToken(ast, deferNode))
            return
        }
        bst[33 +% d] = (AstArena.nodeA(ast, deferNode) & 0x7FFF_FFFF) | ((AstArena.nodeAux(ast, deferNode) & 1) << 31)
        if bst.count >= 232 {
            bst[216 +% d] = AstArena.nodeB(ast, deferNode)
        }
        bst[32] = (d +% 1) as u32
    }
    /// Auto-DIT prologue for `effects constant_time` functions (`nodeAux & 1024`): saves `PSTATE.DIT` token in `bst[81]`.
    pub static fun emitCtPrologue(_ ast: Span<u32>, functionNode: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        if bst.count < 82 {
            return
        }
        bst[81] = 0
        if (AstArena.nodeAux(ast, functionNode) & 1024) == 0 {
            return
        }
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        let tok: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF41, ar, at, argc: 0, returnType: LlvmTy.i64)
        bst[81] = tok.reg +% 1
    }
    /// Auto-DIT epilogue for `effects constant_time` functions: restores `PSTATE.DIT` + `csdb` before every return.
    pub static fun emitCtEpilogue(ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        if bst.count < 82 || bst[81] == 0 {
            return
        }
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        ar[0] = bst[81] -% 1
        at[0] = LlvmTy.i64.id
        let _r: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF42, ar, at, argc: 1, returnType: LlvmTy.voidType)
    }
    pub static fun emitCtEpilogueIfOpen(ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        if bst[3] == 0 {
            LlvmAstHelpers.emitCtEpilogue(&ir, &bst, &cpool)
        }
    }
    /// Emits CT epilogue + return value (converting `%al_span` interp results to owned `String` when returning into `-> String`/`String?`).
    pub static fun emitCtAndReturn(_ v: LlvmVal, isVoidVal: bool, expected: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        var retV: LlvmVal = v
        if !isVoidVal && expected.id == 13 && v.ty.id == 7 {
            retV = LlvmStrOps2.spanToOwnedString(sp: v, &ir, &bst, &cpool)
        }
        LlvmAstHelpers.emitCtEpilogue(&ir, &bst, &cpool)
        LlvmAstHelpers.emitTestReturn(retV, isVoidVal: isVoidVal, expected: expected, &ir, &bst)
    }
    pub static fun initTestFailSlot(ir: inout Span<u64>, bst: inout Span<u32>) {
        if bst.count < 77 {
            return
        }
        let slot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i1)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 0), into: slot, ty: LlvmTy.i1)
        bst[75] = slot.reg
        bst[76] = 0
    }
    /// Emits a return value, combining with the per-test assertion failure slot when inside a `test` body.
    pub static fun emitTestReturn(_ v: LlvmVal, isVoidVal: bool, expected: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>) {
        if bst.count < 77 || bst[75] == 0 {
            if isVoidVal {
                if expected.id == 0 { LlvmBuilder.returnVoid(&ir, &bst) }
                else { LlvmBuilder.returnDefault(&ir, &bst, expected: expected) }
                return
            }
            LlvmBuilder.ret(&ir, &bst, v, expected: expected)
            return
        }
        if isVoidVal {
            if bst[76] == 0 {
                LlvmBuilder.ret(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 1), expected: LlvmTy.i1)
                return
            }
            let failed: LlvmVal = LlvmBuilder.load(&ir, &bst, LlvmVal(reg: bst[75], ty: LlvmTy.pointerType), LlvmTy.i1)
            let ok: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpEquals, failed, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 0))
            LlvmBuilder.ret(&ir, &bst, ok, expected: LlvmTy.i1)
            return
        }
        let tv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, v, to: LlvmTy.i1)
        if bst[76] == 0 {
            LlvmBuilder.ret(&ir, &bst, tv, expected: LlvmTy.i1)
            return
        }
        let failed: LlvmVal = LlvmBuilder.load(&ir, &bst, LlvmVal(reg: bst[75], ty: LlvmTy.pointerType), LlvmTy.i1)
        let noFail: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpEquals, failed, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 0))
        let comb: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd, tv, noFail)
        LlvmBuilder.ret(&ir, &bst, comb, expected: LlvmTy.i1)
    }
    pub static fun isRequireAssertionCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, exprN: u32, _ bst: Span<u32>) -> bool {
        if bst.count < 78 || bst[75] == 0 || AstArena.nodeKind(ast, exprN) != AstKind.call {
            return false
        }
        let callee: u32 = AstArena.nodeA(ast, exprN)
        if AstArena.nodeKind(ast, callee) != AstKind.ident {
            return false
        }
        let tokIdx: u32 = AstArena.nodeToken(ast, callee)
        if !AstArena.tokenIsWord(src, tokens[tokIdx as usize], 0x65726975716572, len: 7) {
            return false
        }
        SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: tokIdx)) == 0xFFFF_FFFF
    }
    pub static fun lowerForRangeInit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>,
        outLabels: inout Span<u32>, outRegs: inout Span<u32>
    ) {
        let ivToken: u32 = AstArena.nodeToken(ast, node)
        LlvmAstHelpers.checkReservedTarget(src, tokens, tok: ivToken, &bst)
        let pair = AstArena.nodeA(ast, node) as usize
        let lo: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, pair < extra.count ? extra[pair] : 0, &ir, &bst, &cpool), to: LlvmTy.i64)
        let hi: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, pair +% 1 < extra.count ? extra[pair +% 1] : 0, &ir, &bst, &cpool), to: LlvmTy.i64)
        let slot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64)
        LlvmExprLower.lvarBind(src, tokens, ivToken, slot, LlvmTy.i64, &lvars, &bst)
        LlvmBuilder.store(&ir, &bst, lo, into: slot, ty: LlvmTy.i64)
        let lc: u32 = LlvmBuilder.nextLabel(&bst)
        let lb: u32 = LlvmBuilder.nextLabel(&bst)
        let ls: u32 = LlvmBuilder.nextLabel(&bst)
        let le: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, lc)
        let iv: LlvmVal = LlvmBuilder.load(&ir, &bst, slot, LlvmTy.i64)
        let isIncl: bool = (AstArena.nodeAux(ast, node) & 1) != 0
        let cmp: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.fromCode(isIncl ? 18 : 17), iv, hi)
        LlvmBuilder.conditionBranch(&ir, &bst, cmp, thenL: lb, elseL: le)
        LlvmBuilder.pushLoop(&bst, contL: ls, endL: le)
        LlvmBuilder.label(&ir, &bst, lb)
        outLabels[0] = lc
        outLabels[1] = ls
        outLabels[2] = le
        outRegs[0] = slot.reg
        outRegs[1] = iv.reg
        if outRegs.count >= 3 {
            outRegs[2] = (!isIncl && (bst.count < 82 || bst[81] == 0)) ? 1 : 0
        }
    }
    pub static fun lowerForRangeEnd(
        _ labels: Span<u32>, _ regs: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        LlvmBuilder.popLoop(&bst)
        LlvmBuilder.br(&ir, &bst, to: labels[1])
        LlvmBuilder.label(&ir, &bst, labels[1])
        if regs[0] != 0xFFFF_FFFF {
            let nuwAux: u64 = (regs.count >= 3 && regs[2] != 0) ? 1 : 0
            let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
            let c1: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1)
            LlvmBuilder.push(&ir, &bst, LlvmOp.add, LlvmTy.i64, dst: r, lhs: regs[1], rhs: c1.reg, aux: nuwAux)
            LlvmBuilder.store(&ir, &bst, LlvmVal(reg: r, ty: LlvmTy.i64), into: LlvmVal(reg: regs[0], ty: LlvmTy.pointerType), ty: LlvmTy.i64)
        }
        LlvmBuilder.br(&ir, &bst, to: labels[0])
        LlvmBuilder.label(&ir, &bst, labels[2])
    }
    private static fun emitRangeCaseMatch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, scrut: LlvmVal, patN: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let roff = AstArena.nodeB(ast, patN) as usize
        if roff +% 1 >= extra.count { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 0) }
        let isIncl: bool = AstArena.nodeAux(ast, patN) != 0
        let loRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, extra[roff], &ir, &bst, &cpool)
        let hiRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, extra[roff +% 1], &ir, &bst, &cpool)
        let loV: LlvmVal = LlvmBuilder.coerce(&ir, &bst, loRaw, to: scrut.ty)
        let hiV: LlvmVal = LlvmBuilder.coerce(&ir, &bst, hiRaw, to: scrut.ty)
        let isSigned: bool = LlvmTy.isSigned(scrut.ty)
        let geOp: LlvmOp = isSigned ? LlvmOp.icmpSge : LlvmOp.icmpUge
        let hiOp: LlvmOp = isSigned ? (isIncl ? LlvmOp.icmpSle : LlvmOp.icmpSlt) : (isIncl ? LlvmOp.icmpUle : LlvmOp.icmpUlt)
        let geC: LlvmVal = LlvmBuilder.icmp(&ir, &bst, geOp, scrut, loV)
        let hiC: LlvmVal = LlvmBuilder.icmp(&ir, &bst, hiOp, scrut, hiV)
        LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd, geC, hiC)
    }
    pub static fun matchAndEnterSwitchArm(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, scrut: LlvmVal, scrutOwner: u32,
        arm: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> u32 {
        let poff = AstArena.nodeA(ast, arm) as usize
        let rawAux: u32 = AstArena.nodeAux(ast, arm)
        let pn = (rawAux & 0xFF) as usize
        let hasGuard: bool = (rawAux & 0x100) != 0
        let lHit: u32 = LlvmBuilder.nextLabel(&bst)
        let lNext: u32 = LlvmBuilder.nextLabel(&bst)
        let mSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i1)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 0), into: mSlot, ty: LlvmTy.i1)
        for j in 0..pn {
            if poff +% j < extra.count {
                let patN: u32 = extra[poff +% j]
                var swI = Span<u32>(stack: 2)
                swI[0] = scrutOwner
                swI[1] = patN
                let eq: LlvmVal = (AstArena.nodeKind(ast, patN) == AstKind.sliceExpression && AstArena.nodeA(ast, patN) == 0)
                    ? LlvmAstHelpers.emitRangeCaseMatch(src, tokens, ast, extra, syms, lvars, scrut: scrut, patN: patN, &ir, &bst, &cpool)
                    : LlvmStrOps2.emitSwitchTextEq(src, tokens, ast, extra, syms, lvars, scrut: scrut, pv: LlvmAstHelpers.lowerSwitchPattern(src, tokens, ast, extra, syms, lvars, patN: patN, scrutOwner: scrutOwner, &ir, &bst, &cpool), swI, &ir, &bst, &cpool)
                let previousM: LlvmVal = LlvmBuilder.load(&ir, &bst, mSlot, LlvmTy.i1)
                LlvmBuilder.store(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.bitOr, previousM, eq), into: mSlot, ty: LlvmTy.i1)
            }
        }
        LlvmBuilder.conditionBranch(&ir, &bst, LlvmBuilder.load(&ir, &bst, mSlot, LlvmTy.i1), thenL: lHit, elseL: lNext)
        LlvmBuilder.label(&ir, &bst, lHit)
        for j2 in 0..pn {
            if poff +% j2 < extra.count {
                LlvmAstHelpers.bindSwitchArmPayload(src, tokens, ast, extra, patN: extra[poff +% j2], scrut: scrut, &lvars, &ir, &bst)
            }
        }
        if hasGuard && poff +% pn < extra.count {
            let gv: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, extra[poff +% pn], &ir, &bst, &cpool)
            let gBool: LlvmVal = LlvmBuilder.coerce(&ir, &bst, gv, to: LlvmTy.i1)
            let lGuardOk: u32 = LlvmBuilder.nextLabel(&bst)
            LlvmBuilder.conditionBranch(&ir, &bst, gBool, thenL: lGuardOk, elseL: lNext)
            LlvmBuilder.label(&ir, &bst, lGuardOk)
        }
        lNext
    }
    private static fun isStructObjOptOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, otok: u32, pref: u64) -> bool {
        let ss: u32 = otok != 0xFFFF_FFFF ? SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: otok)) : 0xFFFF_FFFF
        (ss != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, ss) == 0x20) || LlvmTextOpt.lookupStructSymByPrefix(syms, symCount: symCount, pref: pref) != 0xFFFF_FFFF
    }
    private static fun preRegisterOptObjRaii(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ meta: Span<u32>, optV: LlvmVal, isSome: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> u32 {
        let slot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject)
        LlvmBuilder.store(&ir, &bst, optV, into: slot, ty: LlvmTy.userObject)
        if AstArena.nodeKind(ast, meta[1]) != AstKind.ident {
            var rInfo = Span<u32>(stack: 7)
            rInfo[0] = AstArena.nodeToken(ast, meta[0])
            rInfo[1] = slot.reg
            rInfo[2] = LlvmTy.userObject.id
            rInfo[3] = 1
            rInfo[4] = meta[2]
            rInfo[5] = meta[1]
            rInfo[6] = 0
            let prevR: u32 = bst.count >= 184 ? bst[82] : 0
            LlvmRaii.registerBinding(src, tokens, ast, extra, syms, lvars, rInfo, &ir, &bst)
            if bst.count >= 184 && bst[82] > prevR { LlvmBuilder.store(&ir, &bst, isSome, into: LlvmVal(reg: bst[84 +% ((bst[82] -% 1) as usize) *% 4 +% 2], ty: LlvmTy.pointerType), ty: LlvmTy.i1) }
        }
        slot.reg | 0x2000_0000
    }
    pub static fun evalIfOptCond(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, outOptReg: inout Span<u32>, outOptTy: inout Span<u32>) -> LlvmVal {
        let optExpr: u32 = AstArena.nodeA(ast, node)
        let optV: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, optExpr, &ir, &bst, &cpool)
        outOptReg[0] = optV.reg
        outOptTy[0] = optV.ty.id
        let z64: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0)
        if optV.ty.id != 13 { return LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpNotEquals, z64, z64) }
        let otok: u32 = LlvmExprP2.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: optExpr, depth: 0)
        let pref: u64 = LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: optExpr, depth: 0)
        if LlvmAstHelpers.isStructObjOptOwner(src, tokens, syms, symCount: bst[25], otok: otok, pref: pref) {
            let isSome: LlvmVal = LlvmTextOpt.emitStructOptIsSome(syms, symCount: bst[25], pref: pref, optV: optV, &ir, &bst)
            var m = Span<u32>(stack: 3)
            m[0] = node
            m[1] = optExpr
            m[2] = otok
            outOptReg[0] = LlvmAstHelpers.preRegisterOptObjRaii(src, tokens, ast, extra, syms, lvars, m, optV: optV, isSome: isSome, &ir, &bst)
            return isSome
        }
        LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpNotEquals, LlvmObjOps.objectGet(&ir, &bst, optV, fieldIndex: 0, fieldType: LlvmTy.i64), z64)
    }
    pub static fun bindOptPayload(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ node: u32, optReg: u32, optTy: u32, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>) {
        let optExpr: u32 = AstArena.nodeA(ast, node)
        let otok: u32 = LlvmExprP2.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: optExpr, depth: 0)
        if optTy == 13 && (optReg & 0x2000_0000) != 0 {
            let ss: u32 = otok == 0xFFFF_FFFF ? LlvmTextOpt.lookupStructSymByPrefix(syms, symCount: bst[25], pref: LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: optExpr, depth: 0)) : 0xFFFF_FFFF
            let effOtok: u32 = otok != 0xFFFF_FFFF ? otok : (ss != 0xFFFF_FFFF ? (0x7000_0000 | ss) : 0xFFFF_FFFF)
            LlvmObjOps.lvarBindOwner(src, tokens, AstArena.nodeToken(ast, node), LlvmVal(reg: optReg & 0xFFFF, ty: LlvmTy.pointerType), valueType: LlvmTy.userObject, ownerToken: effOtok, &lvars, &bst)
            return
        }
        let optVal = LlvmVal(reg: optReg, ty: LlvmTy.fromIdentifier(optTy))
        if LlvmStrOps2.tryBindSpanOrStrOpt(src, tokens, ast, node: node, otok: otok, optVal: optVal, &lvars, &ir, &bst) { return }
        let rawPayload: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, optVal, fieldIndex: 1, fieldType: LlvmStrOps2.optScalarFieldTy(src, tokens, otok: otok))
        let isEnum: bool = otok != 0xFFFF_FFFF && SemaTable.isEnumOwner(src, tokens, syms, symCount: bst[25], ownerToken: otok)
        let payload: LlvmVal = isEnum ? LlvmBuilder.coerce(&ir, &bst, rawPayload, to: LlvmTy.i32) : rawPayload
        LlvmObjOps.lvarBindSSAOwner(src, tokens, AstArena.nodeToken(ast, node), payload, ownerToken: isEnum ? otok : 0xFFFF_FFFF, &lvars, &bst)
    }
    pub static fun lowerForInInit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>,
        outLabels: inout Span<u32>, outRegs: inout Span<u32>
    ) -> bool {
        LlvmAstHelpers.checkReservedTarget(src, tokens, tok: AstArena.nodeToken(ast, node), &bst)
        let iterN: u32 = AstArena.nodeA(ast, node)
        let sp: LlvmVal = LlvmExprInit.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: iterN, ty: LlvmTy.spanU64, &ir, &bst, &cpool)
        if sp.ty.id == 13 {
            let seqPref: u64 = LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: iterN, depth: 0)
            if LlvmProto.lowerSequenceForIn(src, tokens, syms, seqVal: sp, seqPref: seqPref, varTok: AstArena.nodeToken(ast, node), &lvars, &ir, &bst, &cpool, &outLabels, &outRegs) {
                return true
            }
            if LlvmCollections.lowerIndexedForIn(src, tokens, syms, colVal: sp, colPref: seqPref, varTok: AstArena.nodeToken(ast, node), &lvars, &ir, &bst, &cpool, &outLabels, &outRegs) {
                return true
            }
        }
        let highV: LlvmVal = LlvmBuilder.spanLength(&ir, &bst, sp)
        let islot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0), into: islot, ty: LlvmTy.i64)
        let lc: u32 = LlvmBuilder.nextLabel(&bst)
        let lb: u32 = LlvmBuilder.nextLabel(&bst)
        let ls: u32 = LlvmBuilder.nextLabel(&bst)
        let le: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, lc)
        let iv: LlvmVal = LlvmBuilder.load(&ir, &bst, islot, LlvmTy.i64)
        LlvmBuilder.conditionBranch(&ir, &bst, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUlt, iv, highV), thenL: lb, elseL: le)
        LlvmBuilder.pushLoop(&bst, contL: ls, endL: le)
        LlvmBuilder.label(&ir, &bst, lb)
        LlvmExprLower.lvarBindSSA(src, tokens, AstArena.nodeToken(ast, node), LlvmBuilder.loadSpan(&ir, &bst, sp, iv), &lvars, &bst)
        outLabels[0] = lc
        outLabels[1] = ls
        outLabels[2] = le
        outRegs[0] = islot.reg
        outRegs[1] = iv.reg
        true
    }
}
test "LlvmAstHelpers initTestFailSlot and checkReservedTarget behave accurately" {
    var ir = Span<u64>(stack: 64)
    var bst = Span<u32>(stack: 80)
    LlvmBuilder.initialize(&bst)
    LlvmAstHelpers.initTestFailSlot(&ir, &bst)
    expect(bst[0] >= 2)
    let src: Span<u8> = b"normalName"
    var toks = Span<u64>(stack: 2)
    toks[0] = (0 as u64) | ((10 as u64) << 32) | ((1 as u64) << 56)
    bst[31] = 0
    LlvmAstHelpers.checkReservedTarget(src, toks, tok: 0, &bst)
    expect(bst[31] == 0)
}
