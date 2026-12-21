// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// Strongly-Typed AST -> `LlvmBuilder` Statement, Module & Test Lowering (Zero Strings!) (SH12).
///
/// Lowers full functions, structs, `if`/`else if`/`else`, `switch`/`case`/`default`, `for i in lo..hi`,
/// `for cond`, `break`/`continue`, compound assigns, `return`, and inline `test` blocks strictly
/// into nominal `LlvmBuilder` SSA IR, then serializes via `LlvmRender`.
/// `bst[24]=ret_ty_id`, `bst[25]=sym_cnt`.
mod bootstrap.emit.llvm_ast

use bootstrap.ast.arena
use bootstrap.emit.c11_buf
use bootstrap.emit.llvm_builder
use bootstrap.emit.llvm_computed
use bootstrap.emit.llvm_ir_ty
use bootstrap.emit.llvm_lower_expr
use bootstrap.emit.llvm_obj
use bootstrap.emit.llvm_render
use bootstrap.parser.cursor
use bootstrap.sema.symbols
use bootstrap.verify.target_facts

/// Strongly-typed statement & module lowering engine (zero text generation during lowering!).
pub struct LlvmAstLower {
    private static fun lowerIfOptional(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ifAux: u32, tailReturn: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let optV: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, node), inout ir, inout bst, inout cpool)
        let tag: LlvmVal = optV.ty.id == 13
        ? LlvmObjOps.objectGet(inout ir, inout bst, optV, fieldIndex: 0, fieldType: LlvmTy.i64())
        : LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0)
        let isSome: LlvmVal = LlvmBuilder.icmp(inout ir, inout bst, LlvmOp.icmpNotEquals(), tag, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0))
        let pair: usize = AstArena.nodeB(ast, node) as usize
        let tb: u32 = pair < extra.count ? extra[pair] : 0
        let eb: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        if ifAux == 2 {
            let lOk: u32 = LlvmBuilder.nextLabel(inout bst)
            let lElse: u32 = LlvmBuilder.nextLabel(inout bst)
            LlvmBuilder.conditionBranch(inout ir, inout bst, isSome, thenL: lOk, elseL: lElse)
            LlvmBuilder.label(inout ir, inout bst, lElse)
            LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, eb, tailReturn: false, inout ir, inout bst, inout cpool)
            LlvmBuilder.br(inout ir, inout bst, to: lOk)
            LlvmBuilder.label(inout ir, inout bst, lOk)
            let payload: LlvmVal = LlvmObjOps.objectGet(inout ir, inout bst, optV, fieldIndex: 1, fieldType: LlvmTy.i64())
            LlvmObjOps.lvarBindSSAOwner(src, tokens, AstArena.nodeToken(ast, node), payload, ownerToken: 0xFFFF_FFFF, inout lvars, inout bst)
            return
        }
        let lt: u32 = LlvmBuilder.nextLabel(inout bst)
        let le: u32 = LlvmBuilder.nextLabel(inout bst)
        let lend: u32 = eb != 0 ? LlvmBuilder.nextLabel(inout bst) : le
        LlvmBuilder.conditionBranch(inout ir, inout bst, isSome, thenL: lt, elseL: le)
        LlvmBuilder.label(inout ir, inout bst, lt)
        let savedLvarCount: u32 = bst[5]
        let payload: LlvmVal = LlvmObjOps.objectGet(inout ir, inout bst, optV, fieldIndex: 1, fieldType: LlvmTy.i64())
        LlvmObjOps.lvarBindSSAOwner(src, tokens, AstArena.nodeToken(ast, node), payload, ownerToken: 0xFFFF_FFFF, inout lvars, inout bst)
        LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, tb, tailReturn: tailReturn, inout ir, inout bst, inout cpool)
        bst[5] = savedLvarCount
        LlvmBuilder.br(inout ir, inout bst, to: lend)
        if eb != 0 {
            LlvmBuilder.label(inout ir, inout bst, le)
            if AstArena.nodeKind(ast, eb) == AstKind.ifStatement() {
                LlvmAstLower.lowerIf(src, tokens, ast, extra, syms, inout lvars, eb, tailReturn: tailReturn, inout ir, inout bst, inout cpool)
            } else {
                LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, eb, tailReturn: tailReturn, inout ir, inout bst, inout cpool)
            }
            LlvmBuilder.br(inout ir, inout bst, to: lend)
        }
        LlvmBuilder.label(inout ir, inout bst, lend)
    }

    private static fun lowerIf(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let ifAux: u32 = AstArena.nodeAux(ast, node)
        if ifAux == 1 || ifAux == 2 {
            LlvmAstLower.lowerIfOptional(src, tokens, ast, extra, syms, inout lvars, node, ifAux: ifAux, tailReturn: tailReturn, inout ir, inout bst, inout cpool)
            return
        }
        let c: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, node), inout ir, inout bst, inout cpool)
        let pair: usize = AstArena.nodeB(ast, node) as usize
        let tb: u32 = pair < extra.count ? extra[pair] : 0
        let eb: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        let lt: u32 = LlvmBuilder.nextLabel(inout bst)
        let le: u32 = LlvmBuilder.nextLabel(inout bst)
        let lend: u32 = eb != 0 ? LlvmBuilder.nextLabel(inout bst) : le
        LlvmBuilder.conditionBranch(inout ir, inout bst, c, thenL: lt, elseL: le)
        LlvmBuilder.label(inout ir, inout bst, lt)
        LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, tb, tailReturn: tailReturn, inout ir, inout bst, inout cpool)
        LlvmBuilder.br(inout ir, inout bst, to: lend)
        if eb != 0 {
            LlvmBuilder.label(inout ir, inout bst, le)
            if AstArena.nodeKind(ast, eb) == AstKind.ifStatement() {
                LlvmAstLower.lowerIf(src, tokens, ast, extra, syms, inout lvars, eb, tailReturn: tailReturn, inout ir, inout bst, inout cpool)
            } else {
                LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, eb, tailReturn: tailReturn, inout ir, inout bst, inout cpool)
            }
            LlvmBuilder.br(inout ir, inout bst, to: lend)
        }
        LlvmBuilder.label(inout ir, inout bst, lend)
    }

    private static fun bindSwitchArmPayload(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        patN: u32, scrut: LlvmVal, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        if AstArena.nodeKind(ast, patN) != AstKind.call() {
            return
        }
        let aCnt: usize = AstArena.nodeAux(ast, patN) as usize
        let aOff: usize = AstArena.nodeB(ast, patN) as usize
        for ai in 0..aCnt {
            if aOff +% ai >= extra.count {
                break
            }
            let argN: u32 = extra[aOff +% ai]
            let valN: u32 = AstArena.nodeKind(ast, argN) == AstKind.callArgument() ? AstArena.nodeA(ast, argN) : argN
            if AstArena.nodeKind(ast, valN) == AstKind.ident() {
                let pv: LlvmVal = scrut.ty.id == 13
                ? LlvmObjOps.objectGet(inout ir, inout bst, scrut, fieldIndex: (ai +% 1) as u32, fieldType: LlvmTy.i64())
                : LlvmBuilder.coerce(inout ir, inout bst, scrut, to: LlvmTy.i64())
                LlvmObjOps.lvarBindSSAOwner(src, tokens, AstArena.nodeToken(ast, valN), pv, ownerToken: 0xFFFF_FFFF, inout lvars, inout bst)
            }
        }
    }

    private static fun lowerSwitchPattern(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, patN: u32, scrutOwner: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let pk: u32 = AstArena.nodeKind(ast, patN)
        // Enum payload pattern `case .ok(val)` parses as `.call(callee: .ident(aux: 1, tok: ok), args: [val])`!
        let targetNode: u32 = pk == AstKind.call() ? AstArena.nodeA(ast, patN) : patN
        let tk: u32 = AstArena.nodeKind(ast, targetNode)
        let isDot: bool = (tk == AstKind.ident() && AstArena.nodeAux(ast, targetNode) == 1)
            || (tk == AstKind.member() && AstArena.nodeA(ast, targetNode) == 0)
        if isDot && scrutOwner != 0xFFFF_FFFF {
            let es: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: scrutOwner, nameToken: AstArena.nodeToken(ast, targetNode)))
            if es != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, es) == 0x80 {
                return LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i32(), SemaTable.symbolParameterCount(syms, es) as u64)
            }
        }
        if pk == AstKind.call() && isDot {
            return LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, targetNode, inout ir, inout bst, inout cpool)
        }
        LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, patN, inout ir, inout bst, inout cpool)
    }

    private static fun resolveMemberFieldOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, scrutN: u32, _ bst: Span<u32>
    ) -> u32 {
        let baseN: u32 = AstArena.nodeA(ast, scrutN)
        if AstArena.nodeKind(ast, baseN) != AstKind.ident() {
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
    /// returning its name token if unique — used as fallback enum owner for untyped `catch error` / `.sendFailed` switches!
    private static fun findSingleLocalEnumTok(_ ast: Span<u32>, _ extra: Span<u32>, _ bst: Span<u32>) -> u32 {
        let modRoot: u32 = bst.count >= 24 ? bst[23] : 0
        if modRoot == 0 {
            return 0xFFFF_FFFF
        }
        let dOff: usize = AstArena.nodeA(ast, modRoot) as usize
        let dCnt: usize = AstArena.nodeB(ast, modRoot) as usize
        var found: u32 = 0xFFFF_FFFF
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.enumDeclaration() {
                if found != 0xFFFF_FFFF {
                    return 0xFFFF_FFFF
                }
                found = AstArena.nodeToken(ast, d)
            }
        }
        found
    }

    private static fun resolveScrutOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, scrutN: u32, _ bst: Span<u32>
    ) -> u32 {
        let sk: u32 = AstArena.nodeKind(ast, scrutN)
        if sk == AstKind.ident() {
            let lo: u32 = LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, scrutN), lvars, bst)
            return lo != 0xFFFF_FFFF ? lo : LlvmAstLower.findSingleLocalEnumTok(ast, extra, bst)
        }
        if sk == AstKind.member() {
            return LlvmAstLower.resolveMemberFieldOwner(src, tokens, ast, syms, lvars, scrutN: scrutN, bst)
        }
        0xFFFF_FFFF
    }

    private static fun lowerSwitch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let scrutN: u32 = AstArena.nodeA(ast, node)
        let armOffset: usize = AstArena.nodeB(ast, node) as usize
        let armN: usize = AstArena.nodeAux(ast, node) as usize
        let tfk: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: scrutN)
        if tfk != 0 {
            let chosen: u32 = TargetFactsEval.resolveTargetSwitch(src, tokens, ast, extra, fk: tfk, armOffset: armOffset, armN: armN, targetCode: bst.count >= 80 ? bst[79] : 0)
            if chosen == 0 {
                if bst.count >= 32 {
                    bst[31] = bst[31] +% 1
                }
                return
            }
            LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, chosen, tailReturn: tailReturn, inout ir, inout bst, inout cpool)
            return
        }
        let scrutOwner: u32 = LlvmAstLower.resolveScrutOwner(src, tokens, ast, extra, syms, lvars, scrutN: scrutN, bst)
        let scrut: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, scrutN, inout ir, inout bst, inout cpool)
        let lEnd: u32 = LlvmBuilder.nextLabel(inout bst)
        for i in 0..armN {
            if armOffset +% i >= extra.count {
                break
            }
            let arm: u32 = extra[armOffset +% i]
            let pn: usize = AstArena.nodeAux(ast, arm) as usize
            let poff: usize = AstArena.nodeA(ast, arm) as usize
            if pn == 0 {
                LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, AstArena.nodeB(ast, arm), tailReturn: tailReturn, inout ir, inout bst, inout cpool)
                LlvmBuilder.br(inout ir, inout bst, to: lEnd)
                break
            }
            let lHit: u32 = LlvmBuilder.nextLabel(inout bst)
            let lNext: u32 = LlvmBuilder.nextLabel(inout bst)
            let mSlot: LlvmVal = LlvmBuilder.alloca(inout ir, inout bst, LlvmTy.i1())
            LlvmBuilder.store(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), 0), into: mSlot, ty: LlvmTy.i1())
            for j in 0..pn {
                if poff +% j < extra.count {
                    let pv: LlvmVal = LlvmAstLower.lowerSwitchPattern(src, tokens, ast, extra, syms, lvars, patN: extra[poff +% j], scrutOwner: scrutOwner, inout ir, inout bst, inout cpool)
                    let eq: LlvmVal = LlvmBuilder.icmp(inout ir, inout bst, LlvmOp.icmpEquals(), scrut, pv)
                    let previousM: LlvmVal = LlvmBuilder.load(inout ir, inout bst, mSlot, LlvmTy.i1())
                    LlvmBuilder.store(inout ir, inout bst, LlvmBuilder.binop(inout ir, inout bst, LlvmOp.bitOr(), previousM, eq), into: mSlot, ty: LlvmTy.i1())
                }
            }
            LlvmBuilder.conditionBranch(inout ir, inout bst, LlvmBuilder.load(inout ir, inout bst, mSlot, LlvmTy.i1()), thenL: lHit, elseL: lNext)
            LlvmBuilder.label(inout ir, inout bst, lHit)
            let savedScope: u32 = bst[5]
            for j2 in 0..pn {
                if poff +% j2 < extra.count {
                    LlvmAstLower.bindSwitchArmPayload(src, tokens, ast, extra, patN: extra[poff +% j2], scrut: scrut, inout lvars, inout ir, inout bst)
                }
            }
            LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, AstArena.nodeB(ast, arm), tailReturn: tailReturn, inout ir, inout bst, inout cpool)
            bst[5] = savedScope
            LlvmBuilder.br(inout ir, inout bst, to: lEnd)
            LlvmBuilder.label(inout ir, inout bst, lNext)
        }
        LlvmBuilder.br(inout ir, inout bst, to: lEnd)
        LlvmBuilder.label(inout ir, inout bst, lEnd)
    }

    private static fun lowerForRange(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let ivToken: u32 = AstArena.nodeToken(ast, node)
        LlvmAstLower.checkReservedTarget(src, tokens, tok: ivToken, inout bst)
        let pair: usize = AstArena.nodeA(ast, node) as usize
        let lo: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, pair < extra.count ? extra[pair] : 0, inout ir, inout bst, inout cpool), to: LlvmTy.i64())
        let hi: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, pair +% 1 < extra.count ? extra[pair +% 1] : 0, inout ir, inout bst, inout cpool), to: LlvmTy.i64())
        let slot: LlvmVal = LlvmBuilder.alloca(inout ir, inout bst, LlvmTy.i64())
        LlvmExprLower.lvarBind(src, tokens, ivToken, slot, LlvmTy.i64(), inout lvars, inout bst)
        LlvmBuilder.store(inout ir, inout bst, lo, into: slot, ty: LlvmTy.i64())
        let lc: u32 = LlvmBuilder.nextLabel(inout bst)
        let lb: u32 = LlvmBuilder.nextLabel(inout bst)
        let ls: u32 = LlvmBuilder.nextLabel(inout bst)
        let le: u32 = LlvmBuilder.nextLabel(inout bst)
        LlvmBuilder.br(inout ir, inout bst, to: lc)
        LlvmBuilder.label(inout ir, inout bst, lc)
        let iv: LlvmVal = LlvmBuilder.load(inout ir, inout bst, slot, LlvmTy.i64())
        let cmp: LlvmVal = LlvmBuilder.icmp(inout ir, inout bst, LlvmOp.fromCode(AstArena.nodeAux(ast, node) != 0 ? 18 : 17), iv, hi)
        LlvmBuilder.conditionBranch(inout ir, inout bst, cmp, thenL: lb, elseL: le)
        LlvmBuilder.pushLoop(inout bst, contL: ls, endL: le)
        LlvmBuilder.label(inout ir, inout bst, lb)
        LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, AstArena.nodeB(ast, node), tailReturn: false, inout ir, inout bst, inout cpool)
        LlvmBuilder.popLoop(inout bst)
        LlvmBuilder.br(inout ir, inout bst, to: ls)
        LlvmBuilder.label(inout ir, inout bst, ls)
        let nextIv: LlvmVal = LlvmBuilder.binop(inout ir, inout bst, LlvmOp.add(), iv, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 1))
        LlvmBuilder.store(inout ir, inout bst, nextIv, into: slot, ty: LlvmTy.i64())
        LlvmBuilder.br(inout ir, inout bst, to: lc)
        LlvmBuilder.label(inout ir, inout bst, le)
    }

    private static fun lowerForCondition(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let lc: u32 = LlvmBuilder.nextLabel(inout bst)
        let lb: u32 = LlvmBuilder.nextLabel(inout bst)
        let le: u32 = LlvmBuilder.nextLabel(inout bst)
        LlvmBuilder.br(inout ir, inout bst, to: lc)
        LlvmBuilder.label(inout ir, inout bst, lc)
        LlvmBuilder.conditionBranch(inout ir, inout bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, node), inout ir, inout bst, inout cpool), thenL: lb, elseL: le)
        LlvmBuilder.pushLoop(inout bst, contL: lc, endL: le)
        LlvmBuilder.label(inout ir, inout bst, lb)
        LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, AstArena.nodeB(ast, node), tailReturn: false, inout ir, inout bst, inout cpool)
        LlvmBuilder.popLoop(inout bst)
        LlvmBuilder.br(inout ir, inout bst, to: lc)
        LlvmBuilder.label(inout ir, inout bst, le)
    }

    private static fun lowerFieldAssign(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, lhs: u32, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) {
        let btok: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, lhs))
        let mtok: u32 = AstArena.nodeToken(ast, lhs)
        let ptrV: LlvmVal = LlvmVal(reg: LlvmExprLower.lvarFind(src, tokens, btok, lvars, bst).reg & 0xFFFF, ty: LlvmTy.pointerType())
        let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: LlvmObjOps.lvarOwner(src, tokens, btok, lvars, bst), nameToken: mtok))
        let fidx: u32 = fs != 0xFFFF_FFFF ? SemaTable.symbolParameterCount(syms, fs) : 0
        let fwid: u32 = fs != 0xFFFF_FFFF ? SemaTable.symbolFieldWordWidth(syms, fs) : 1
        let fty: LlvmTy = LlvmTy.fromIdentifier(fs != 0xFFFF_FFFF ? LlvmTy.fromSema(SemaTable.symbolReturnType(syms, fs)).id : 5)
        let curObj: LlvmVal = LlvmBuilder.load(inout ir, inout bst, ptrV, LlvmTy.userObject())
        let nv: LlvmVal = ak == 47 ? v : LlvmBuilder.binop(inout ir, inout bst, LlvmObjOps.compoundOpcode(ak), LlvmObjOps.objectGetRange(inout ir, inout bst, curObj, fieldIndex: fidx, width: fwid, fieldType: fty), v)
        LlvmBuilder.store(inout ir, inout bst, LlvmObjOps.objectSetRange(inout ir, inout bst, curObj, fieldIndex: fidx, width: fwid, nv), into: ptrV, ty: LlvmTy.userObject())
    }

    /// Lowers `x.f = v` (direct field or computed property of a local) and `x.a.f = v` (through nested fields).
    private static fun lowerMemberAssign(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        lhs: u32, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        if AstArena.nodeKind(ast, AstArena.nodeA(ast, lhs)) != AstKind.ident() {
            if LlvmExprLower.lowerComputedSetOnPath(src, tokens, ast, extra, syms, lvars, lhs: lhs, ak: ak, v: v, inout ir, inout bst, inout cpool) {
                return
            }
            LlvmExprLower.lowerNestedFieldAssign(src, tokens, ast, syms, lvars, lhs: lhs, ak: ak, v: v, inout ir, inout bst)
            return
        }
        if LlvmAstLower.tryLowerComputedSet(src, tokens, ast, syms, lvars, lhs: lhs, ak: ak, v: v, inout ir, inout bst, inout cpool) {
            return
        }
        LlvmAstLower.lowerFieldAssign(src, tokens, ast, syms, lvars, lhs: lhs, ak: ak, v: v, inout ir, inout bst)
    }

    /// Lowers `x.name = v` / `x.name op= v` on a computed property to `Owner__name(&x, v)` (the setter overload).
    /// A get-only property, or a receiver that is not a mutable place, is rejected (fail closed).
    private static fun tryLowerComputedSet(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        lhs: u32, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> bool {
        let btok: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, lhs))
        let mtok: u32 = AstArena.nodeToken(ast, lhs)
        let otok: u32 = LlvmObjOps.lvarOwner(src, tokens, btok, lvars, bst)
        if otok == 0xFFFF_FFFF {
            return false
        }
        let getKey: u64 = LlvmComputedOps.getterKey(src, tokens, ownerPrefix: SemaTable.ownerPrefixHash(src, tokens, ownerToken: otok), nameToken: mtok, isStatic: false)
        let getSym: u32 = LlvmComputedOps.getterSymbol(syms, symbolCount: bst[25], key: getKey)
        if getSym == 0xFFFF_FFFF {
            return false
        }
        let setKey: u64 = LlvmComputedOps.setterKey(src, tokens, ownerPrefix: SemaTable.ownerPrefixHash(src, tokens, ownerToken: otok), nameToken: mtok)
        let setSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], setKey)
        let si: LlvmVal = LlvmExprLower.lvarFind(src, tokens, btok, lvars, bst)
        let isPlace: bool = si.ty.id == 6 || si.reg < 0x10000
        if setSym == 0xFFFF_FFFF || !isPlace || AstArena.nodeKind(ast, AstArena.nodeA(ast, lhs)) != AstKind.ident() {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return true
        }
        let ptr: LlvmVal = LlvmVal(reg: si.reg & 0xFFFF, ty: LlvmTy.pointerType())
        let nv: LlvmVal = ak == 47 ? v : LlvmBuilder.binop(inout ir, inout bst, LlvmObjOps.compoundOpcode(ak), LlvmComputedOps.emitGetter(inout ir, inout bst, inout cpool, syms, sym: getSym, key: getKey, recv: ptr), v)
        LlvmComputedOps.emitSetter(inout ir, inout bst, inout cpool, syms, setSym: setSym, setKey: setKey, ptr: ptr, v: nv)
        true
    }

    /// `self` bound to an exclusive (`mutating` / `mut self`) receiver is an SSA pointer to the caller's value.
    private static fun isPointerReceiver(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, lhs: u32, si: LlvmVal) -> bool {
        let tok: u32 = AstArena.nodeToken(ast, lhs)
        si.ty.id == 6 && si.reg >= 0x10000 && AstArena.nodeKind(ast, lhs) == AstKind.ident()
            && (tok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[tok as usize], 0x666C6573, len: 4)
    }

    /// Lowers `self = v` / `self op= v` through a pointer receiver, storing the value's own type (enum tag or object).
    private static fun assignThroughReceiver(si: LlvmVal, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) {
        let ptr: LlvmVal = LlvmVal(reg: si.reg & 0xFFFF, ty: LlvmTy.pointerType())
        if ak == 47 {
            LlvmBuilder.store(inout ir, inout bst, v, into: ptr, ty: v.ty)
            return
        }
        LlvmBuilder.store(inout ir, inout bst, LlvmBuilder.binop(inout ir, inout bst, LlvmObjOps.compoundOpcode(ak), LlvmBuilder.load(inout ir, inout bst, ptr, v.ty), v), into: ptr, ty: v.ty)
    }

    private static fun lowerAssign(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let lhs: u32 = AstArena.nodeA(ast, node)
        let ak: u32 = AstArena.nodeAux(ast, node)
        let v: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeB(ast, node), inout ir, inout bst, inout cpool)
        if AstArena.nodeKind(ast, lhs) == AstKind.index() {
            let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, lhs), inout ir, inout bst, inout cpool)
            let ix: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeB(ast, lhs), inout ir, inout bst, inout cpool)
            LlvmBuilder.storeSpan(inout ir, inout bst, sp, ix, v)
            return
        }
        if AstArena.nodeKind(ast, lhs) == AstKind.member() {
            LlvmAstLower.lowerMemberAssign(src, tokens, ast, extra, syms, lvars, lhs: lhs, ak: ak, v: v, inout ir, inout bst, inout cpool)
            return
        }
        let si: LlvmVal = LlvmExprLower.lvarFind(src, tokens, AstArena.nodeToken(ast, lhs), lvars, bst)
        if LlvmAstLower.isPointerReceiver(src, tokens, ast, lhs: lhs, si: si) {
            LlvmAstLower.assignThroughReceiver(si: si, ak: ak, v: v, inout ir, inout bst)
            return
        }
        let pointerV: LlvmVal = LlvmVal(reg: si.reg, ty: LlvmTy.pointerType())
        if ak == 47 {
            LlvmBuilder.store(inout ir, inout bst, v, into: pointerV, ty: si.ty)
            return
        }
        LlvmBuilder.store(inout ir, inout bst, LlvmBuilder.binop(inout ir, inout bst, LlvmObjOps.compoundOpcode(ak), LlvmBuilder.load(inout ir, inout bst, pointerV, si.ty), v), into: pointerV, ty: si.ty)
    }

    private static fun resolveInitOwner(_ ast: Span<u32>, typeN: u32, initializeN: u32) -> u32 {
        if typeN != 0 {
            return AstArena.nodeToken(ast, typeN)
        }
        if AstArena.nodeKind(ast, initializeN) == AstKind.call() {
            let callee: u32 = AstArena.nodeA(ast, initializeN)
            let ck: u32 = AstArena.nodeKind(ast, callee)
            if ck == AstKind.ident() {
                return AstArena.nodeToken(ast, callee)
            }
            if ck == AstKind.member() {
                return AstArena.nodeToken(ast, AstArena.nodeA(ast, callee))
            }
        }
        0xFFFF_FFFF
    }

    private static fun lowerBlockIntoSlot(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, blk: u32, slot: LlvmVal, targetTy: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        if blk == 0 {
            return
        }
        let savedDefers: u32 = bst.count >= 33 ? bst[32] : 0
        let off: usize = AstArena.nodeA(ast, blk) as usize
        let cnt: usize = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i < extra.count {
                let stN: u32 = extra[off +% i]
                if i +% 1 == cnt && AstArena.nodeKind(ast, stN) == AstKind.expressionStatement() {
                    let v: LlvmVal = LlvmExprLower.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: AstArena.nodeA(ast, stN), ty: targetTy, inout ir, inout bst, inout cpool)
                    LlvmBuilder.store(inout ir, inout bst, v, into: slot, ty: targetTy)
                    LlvmAstLower.flushTryDefers(src, tokens, ast, extra, syms, inout lvars, inout ir, inout bst, inout cpool)
                } else {
                    LlvmAstLower.lowerStatement(src, tokens, ast, extra, syms, inout lvars, stN, tailReturn: false, inout ir, inout bst, inout cpool)
                }
            }
        }
        if bst[3] == 0 {
            LlvmAstLower.runDefers(src, tokens, ast, extra, syms, inout lvars, fromDepth: savedDefers, isError: false, inout ir, inout bst, inout cpool)
        }
        if bst.count >= 33 {
            bst[32] = savedDefers
        }
    }

    private static fun lowerLetDoCatch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ty: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let dcNode: u32 = AstArena.nodeB(ast, node)
        let slot: LlvmVal = LlvmBuilder.alloca(inout ir, inout bst, ty)
        let lCatch: u32 = LlvmBuilder.nextLabel(inout bst)
        let lDone: u32 = LlvmBuilder.nextLabel(inout bst)
        let prev: u32 = bst.count >= 31 ? bst[30] : 0
        let prevDoDef: u32 = bst.count >= 64 ? bst[57] : 0
        if bst.count >= 31 {
            bst[30] = lCatch +% 1
        }
        if bst.count >= 64 {
            bst[57] = bst[32]
        }
        LlvmAstLower.lowerBlockIntoSlot(src, tokens, ast, extra, syms, inout lvars, AstArena.nodeA(ast, dcNode), slot: slot, targetTy: ty, inout ir, inout bst, inout cpool)
        LlvmBuilder.br(inout ir, inout bst, to: lDone)
        if bst.count >= 31 {
            bst[30] = prev
        }
        if bst.count >= 64 {
            bst[57] = prevDoDef
        }
        LlvmBuilder.label(inout ir, inout bst, lCatch)
        LlvmObjOps.clearError(inout ir, inout bst)
        let etok: u32 = AstArena.nodeToken(ast, dcNode)
        if etok != 0 {
            LlvmAstLower.checkReservedTarget(src, tokens, tok: etok -% 1, inout bst)
            LlvmExprLower.lvarBindSSA(src, tokens, etok -% 1, LlvmObjOps.loadError(inout ir, inout bst), inout lvars, inout bst)
        }
        LlvmAstLower.lowerBlockIntoSlot(src, tokens, ast, extra, syms, inout lvars, AstArena.nodeB(ast, dcNode), slot: slot, targetTy: ty, inout ir, inout bst, inout cpool)
        LlvmBuilder.br(inout ir, inout bst, to: lDone)
        LlvmBuilder.label(inout ir, inout bst, lDone)
        let otok: u32 = ty.id == 13 && AstArena.nodeA(ast, node) != 0 ? AstArena.nodeToken(ast, AstArena.nodeA(ast, node)) : 0xFFFF_FFFF
        LlvmObjOps.lvarBindOwner(src, tokens, AstArena.nodeToken(ast, node), slot, ty, ownerToken: otok, inout lvars, inout bst)
    }

    private static fun resolveLocalOwner(_ ast: Span<u32>, typeN: u32, initializeN: u32, ty: LlvmTy, otokPre: u32) -> u32 {
        if ty.id == 13 {
            return otokPre != 0xFFFF_FFFF ? otokPre : LlvmAstLower.resolveInitOwner(ast, typeN: typeN, initializeN: initializeN)
        }
        (ty.id == 4 && typeN != 0) ? AstArena.nodeToken(ast, typeN) : 0xFFFF_FFFF
    }

    private static fun matchSwitchArmPatterns(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, scrut: LlvmVal, arm: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let pn: usize = AstArena.nodeAux(ast, arm) as usize
        let poff: usize = AstArena.nodeA(ast, arm) as usize
        let scrutOwner: u32 = bst[20]
        var cond: LlvmVal = LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), 0)
        for j in 0..pn {
            if poff +% j >= extra.count {
                break
            }
            let pv: LlvmVal = LlvmAstLower.lowerSwitchPattern(src, tokens, ast, extra, syms, lvars, patN: extra[poff +% j], scrutOwner: scrutOwner, inout ir, inout bst, inout cpool)
            let eq: LlvmVal = LlvmBuilder.icmp(inout ir, inout bst, LlvmOp.icmpEquals(), scrut, pv)
            cond = j == 0 ? eq : LlvmBuilder.binop(inout ir, inout bst, LlvmOp.bitOr(), cond, eq)
        }
        cond
    }

    private static fun lowerRuntimeSwitchIntoSlot(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, swNode: u32,
        slot: LlvmVal, ty: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let scrutN: u32 = AstArena.nodeA(ast, swNode)
        let savedSO: u32 = bst[20]
        bst[20] = LlvmAstLower.resolveScrutOwner(src, tokens, ast, extra, syms, lvars, scrutN: scrutN, bst)
        let scrut: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, scrutN, inout ir, inout bst, inout cpool)
        let armOffset: usize = AstArena.nodeB(ast, swNode) as usize
        let armN: usize = AstArena.nodeAux(ast, swNode) as usize
        let lEnd: u32 = LlvmBuilder.nextLabel(inout bst)
        for i in 0..armN {
            if armOffset +% i >= extra.count {
                break
            }
            let arm: u32 = extra[armOffset +% i]
            if AstArena.nodeAux(ast, arm) == 0 {
                LlvmAstLower.lowerBlockIntoSlot(src, tokens, ast, extra, syms, inout lvars, AstArena.nodeB(ast, arm), slot: slot, targetTy: ty, inout ir, inout bst, inout cpool)
                LlvmBuilder.br(inout ir, inout bst, to: lEnd)
                break
            }
            let lHit: u32 = LlvmBuilder.nextLabel(inout bst)
            let lNext: u32 = LlvmBuilder.nextLabel(inout bst)
            let cond: LlvmVal = LlvmAstLower.matchSwitchArmPatterns(src, tokens, ast, extra, syms, lvars, scrut: scrut, arm: arm, inout ir, inout bst, inout cpool)
            LlvmBuilder.conditionBranch(inout ir, inout bst, cond, thenL: lHit, elseL: lNext)
            LlvmBuilder.label(inout ir, inout bst, lHit)
            LlvmAstLower.lowerBlockIntoSlot(src, tokens, ast, extra, syms, inout lvars, AstArena.nodeB(ast, arm), slot: slot, targetTy: ty, inout ir, inout bst, inout cpool)
            LlvmBuilder.br(inout ir, inout bst, to: lEnd)
            LlvmBuilder.label(inout ir, inout bst, lNext)
        }
        bst[20] = savedSO
        LlvmBuilder.br(inout ir, inout bst, to: lEnd)
        LlvmBuilder.label(inout ir, inout bst, lEnd)
    }

    private static fun lowerLetSwitch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ty: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let swNode: u32 = AstArena.nodeB(ast, node)
        let slot: LlvmVal = LlvmBuilder.alloca(inout ir, inout bst, ty)
        let tfk: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: AstArena.nodeA(ast, swNode))
        if tfk != 0 {
            let chosen: u32 = TargetFactsEval.resolveTargetSwitch(src, tokens, ast, extra, fk: tfk, armOffset: AstArena.nodeB(ast, swNode) as usize, armN: AstArena.nodeAux(ast, swNode) as usize, targetCode: bst.count >= 80 ? bst[79] : 0)
            if chosen == 0 {
                if bst.count >= 32 {
                    bst[31] = bst[31] +% 1
                }
            } else {
                LlvmAstLower.lowerBlockIntoSlot(src, tokens, ast, extra, syms, inout lvars, chosen, slot: slot, targetTy: ty, inout ir, inout bst, inout cpool)
            }
        } else {
            LlvmAstLower.lowerRuntimeSwitchIntoSlot(src, tokens, ast, extra, syms, inout lvars, swNode: swNode, slot: slot, ty: ty, inout ir, inout bst, inout cpool)
        }
        let otok: u32 = (ty.id == 13 || ty.id == 4) && AstArena.nodeA(ast, node) != 0 ? AstArena.nodeToken(ast, AstArena.nodeA(ast, node)) : 0xFFFF_FFFF
        LlvmObjOps.lvarBindOwner(src, tokens, AstArena.nodeToken(ast, node), slot, ty, ownerToken: otok, inout lvars, inout bst)
    }

    private static fun checkReservedTarget(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32, bst: inout Span<u32>) {
        if (tok as usize) < tokens.count && TargetFactsEval.isTargetWord(src, tokens[tok as usize]) && bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
    }

    private static fun applyAtomicLocalWidth(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, otok: u32, typeN: u32, initializeN: u32,
        lvars: inout Span<u64>, bst: inout Span<u32>
    ) {
        if otok == 0xFFFF_FFFF || (otok as usize) >= tokens.count || !AstArena.tokenIsWord(src, tokens[otok as usize], 0x63696D6F7441, len: 6) {
            return
        }
        let aw: u32 = LlvmObjOps.atomicWidthCode(src, tokens, ast, typeNode: typeN, initNode: initializeN)
        if aw == 1 {
            LlvmObjOps.markLastLvarAtomic32(inout lvars, bst)
        }
        else if aw == 2 && bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
    }

    private static fun lowerLet(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        LlvmAstLower.checkReservedTarget(src, tokens, tok: AstArena.nodeToken(ast, node), inout bst)
        let typeN: u32 = AstArena.nodeA(ast, node)
        let initializeN: u32 = AstArena.nodeB(ast, node)
        let declarationType: LlvmTy = LlvmTy.fromIdentifier(typeN != 0 ? LlvmTy.fromSema(SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: bst[25], typeN)).id : 5)
        let laux: u32 = AstArena.nodeAux(ast, node)
        if laux == 1 {
            LlvmAstLower.lowerLetDoCatch(src, tokens, ast, extra, syms, inout lvars, node, ty: declarationType, inout ir, inout bst, inout cpool)
            return
        }
        if laux == 2 {
            LlvmAstLower.lowerLetSwitch(src, tokens, ast, extra, syms, inout lvars, node, ty: declarationType, inout ir, inout bst, inout cpool)
            return
        }
        let otokPre: u32 = declarationType.id == 13 ? LlvmAstLower.resolveInitOwner(ast, typeN: typeN, initializeN: initializeN) : 0xFFFF_FFFF
        let v: LlvmVal = LlvmExprLower.lowerTypedInitWithOwner(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: declarationType, ownerToken: otokPre, inout ir, inout bst, inout cpool)
        let ty: LlvmTy = LlvmTy.fromIdentifier(typeN != 0 ? declarationType.id : v.ty.id)
        let isFnTy: bool = typeN != 0 && (AstArena.nodeAux(ast, typeN) & 16) != 0
        let otok: u32 = isFnTy
        ? LlvmObjOps.fnPtrReturnMeta(src, tokens, ast, syms, typeN: typeN, bst)
        : LlvmAstLower.resolveLocalOwner(ast, typeN: typeN, initializeN: initializeN, ty: ty, otokPre: otokPre)
        if AstArena.nodeKind(ast, node) == AstKind.letStatement() {
            LlvmObjOps.lvarBindSSAOwner(src, tokens, AstArena.nodeToken(ast, node), LlvmBuilder.coerce(inout ir, inout bst, v, to: ty), ownerToken: otok, inout lvars, inout bst)
            LlvmAstLower.applyAtomicLocalWidth(src, tokens, ast, otok: otok, typeN: typeN, initializeN: initializeN, inout lvars, inout bst)
            return
        }
        let slot: LlvmVal = LlvmBuilder.alloca(inout ir, inout bst, ty)
        LlvmObjOps.lvarBindOwner(src, tokens, AstArena.nodeToken(ast, node), slot, ty, ownerToken: otok, inout lvars, inout bst)
        LlvmAstLower.applyAtomicLocalWidth(src, tokens, ast, otok: otok, typeN: typeN, initializeN: initializeN, inout lvars, inout bst)
        LlvmBuilder.store(inout ir, inout bst, v, into: slot, ty: ty)
    }

    private static fun lowerDoCatch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let lCatch: u32 = LlvmBuilder.nextLabel(inout bst)
        let lDone: u32 = LlvmBuilder.nextLabel(inout bst)
        let prev: u32 = bst.count >= 31 ? bst[30] : 0
        let prevDoDef: u32 = bst.count >= 64 ? bst[57] : 0
        if bst.count >= 31 {
            bst[30] = lCatch +% 1
        }
        if bst.count >= 64 {
            bst[57] = bst[32]
        }
        LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, AstArena.nodeA(ast, node), tailReturn: tailReturn, inout ir, inout bst, inout cpool)
        LlvmBuilder.br(inout ir, inout bst, to: lDone)
        if bst.count >= 31 {
            bst[30] = prev
        }
        if bst.count >= 64 {
            bst[57] = prevDoDef
        }
        LlvmBuilder.label(inout ir, inout bst, lCatch)
        LlvmObjOps.clearError(inout ir, inout bst)
        let etok: u32 = AstArena.nodeToken(ast, node)
        if etok != 0 {
            LlvmAstLower.checkReservedTarget(src, tokens, tok: etok -% 1, inout bst)
            LlvmExprLower.lvarBindSSA(src, tokens, etok -% 1, LlvmObjOps.loadError(inout ir, inout bst), inout lvars, inout bst)
        }
        LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, AstArena.nodeB(ast, node), tailReturn: tailReturn, inout ir, inout bst, inout cpool)
        LlvmBuilder.br(inout ir, inout bst, to: lDone)
        LlvmBuilder.label(inout ir, inout bst, lDone)
    }

    private static fun lowerForIn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        LlvmAstLower.checkReservedTarget(src, tokens, tok: AstArena.nodeToken(ast, node), inout bst)
        let sp: LlvmVal = LlvmExprLower.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: AstArena.nodeA(ast, node), ty: LlvmTy.spanU64(), inout ir, inout bst, inout cpool)
        let highV: LlvmVal = LlvmBuilder.spanLength(inout ir, inout bst, sp)
        let islot: LlvmVal = LlvmBuilder.alloca(inout ir, inout bst, LlvmTy.i64())
        LlvmBuilder.store(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0), into: islot, ty: LlvmTy.i64())
        let lc: u32 = LlvmBuilder.nextLabel(inout bst)
        let lb: u32 = LlvmBuilder.nextLabel(inout bst)
        let ls: u32 = LlvmBuilder.nextLabel(inout bst)
        let le: u32 = LlvmBuilder.nextLabel(inout bst)
        LlvmBuilder.br(inout ir, inout bst, to: lc)
        LlvmBuilder.label(inout ir, inout bst, lc)
        let iv: LlvmVal = LlvmBuilder.load(inout ir, inout bst, islot, LlvmTy.i64())
        LlvmBuilder.conditionBranch(inout ir, inout bst, LlvmBuilder.icmp(inout ir, inout bst, LlvmOp.icmpUlt(), iv, highV), thenL: lb, elseL: le)
        LlvmBuilder.pushLoop(inout bst, contL: ls, endL: le)
        LlvmBuilder.label(inout ir, inout bst, lb)
        LlvmExprLower.lvarBindSSA(src, tokens, AstArena.nodeToken(ast, node), LlvmBuilder.loadSpan(inout ir, inout bst, sp, iv), inout lvars, inout bst)
        LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, AstArena.nodeB(ast, node), tailReturn: false, inout ir, inout bst, inout cpool)
        LlvmBuilder.popLoop(inout bst)
        LlvmBuilder.br(inout ir, inout bst, to: ls)
        LlvmBuilder.label(inout ir, inout bst, ls)
        LlvmBuilder.store(inout ir, inout bst, LlvmBuilder.binop(inout ir, inout bst, LlvmOp.add(), LlvmBuilder.load(inout ir, inout bst, islot, LlvmTy.i64()), LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 1)), into: islot, ty: LlvmTy.i64())
        LlvmBuilder.br(inout ir, inout bst, to: lc)
        LlvmBuilder.label(inout ir, inout bst, le)
    }

    private static fun pushDefer(_ ast: Span<u32>, deferNode: u32, bst: inout Span<u32>) {
        if bst.count < 64 {
            return
        }
        let d: usize = bst[32] as usize
        if d >= 16 {
            bst[31] = bst[31] +% 1
            return
        }
        bst[33 +% d] = (AstArena.nodeA(ast, deferNode) & 0x7FFF_FFFF) | ((AstArena.nodeAux(ast, deferNode) & 1) << 31)
        bst[32] = (d +% 1) as u32
    }

    private static fun runDefers(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, fromDepth: u32, isError: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        if bst.count < 80 {
            return
        }
        let savedTryCnt: u32 = bst[58]
        bst[58] = 0
        var idx: u32 = bst[32]
        for idx > fromDepth limit 16 {
            idx = idx -% 1
            let enc: u32 = bst[33 +% (idx as usize)]
            let isOnErr: bool = (enc & 0x8000_0000) != 0
            if !isOnErr || isError {
                let savedDepth: u32 = bst[32]
                let savedDeferExit: u32 = bst[77]
                let lDeferDone: u32 = LlvmBuilder.nextLabel(inout bst)
                bst[32] = idx
                bst[77] = lDeferDone +% 1
                LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, enc & 0x7FFF_FFFF, tailReturn: false, inout ir, inout bst, inout cpool)
                if bst[3] == 0 {
                    LlvmBuilder.br(inout ir, inout bst, to: lDeferDone)
                }
                LlvmBuilder.label(inout ir, inout bst, lDeferDone)
                bst[32] = savedDepth
                bst[77] = savedDeferExit
            }
        }
        bst[58] = savedTryCnt
    }

    private static fun emitOneTryDeferStub(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, lbl: u32, catchTag: u32, fromD: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        LlvmBuilder.label(inout ir, inout bst, lbl)
        LlvmAstLower.runDefers(src, tokens, ast, extra, syms, inout lvars, fromDepth: fromD, isError: true, inout ir, inout bst, inout cpool)
        if catchTag != 0 {
            LlvmBuilder.br(inout ir, inout bst, to: catchTag -% 1)
        }
        else {
            LlvmBuilder.returnDefault(inout ir, inout bst, expected: LlvmTy.fromIdentifier(bst[24]))
        }
    }

    private static fun flushTryDefers(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        if bst.count < 80 || bst[58] == 0 {
            return
        }
        let cnt: usize = bst[58] as usize
        let lim: usize = cnt <= 16 ? cnt : 16
        var labels: Span<u32> = Span<u32>(stack: 16)
        for i in 0..lim {
            labels[i] = bst[59 +% i]
        }
        bst[58] = 0
        let wasTerm: u32 = bst[3]
        let lCont: u32 = wasTerm == 0 ? LlvmBuilder.nextLabel(inout bst) : 0
        if wasTerm == 0 {
            LlvmBuilder.br(inout ir, inout bst, to: lCont)
        }
        let catchTag: u32 = bst[30]
        let fromD: u32 = catchTag != 0 ? bst[57] : 0
        for i in 0..lim {
            LlvmAstLower.emitOneTryDeferStub(src, tokens, ast, extra, syms, inout lvars, lbl: labels[i], catchTag: catchTag, fromD: fromD, inout ir, inout bst, inout cpool)
        }
        if wasTerm == 0 {
            LlvmBuilder.label(inout ir, inout bst, lCont)
        }
        else {
            bst[3] = 1
        }
    }

    private static fun lowerThrowStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let prevExp: u32 = bst.count >= 22 ? bst[21] : 0xFFFF_FFFF
        if bst.count >= 82 && bst[80] != 0xFFFF_FFFF {
            bst[21] = bst[80]
        }
        let ev: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, node), inout ir, inout bst, inout cpool)
        if bst.count >= 22 {
            bst[21] = prevExp
        }
        let catchTag: u32 = bst.count >= 31 ? bst[30] : 0
        let fromD: u32 = (catchTag != 0 && bst.count >= 64) ? bst[57] : 0
        LlvmAstLower.runDefers(src, tokens, ast, extra, syms, inout lvars, fromDepth: fromD, isError: true, inout ir, inout bst, inout cpool)
        if catchTag != 0 {
            let e64: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, ev, to: LlvmTy.i64())
            LlvmBuilder.push(inout ir, inout bst, LlvmOp.errorOpcode(), LlvmTy.voidType(), dst: 0, lhs: e64.reg, rhs: 0, aux: 0)
            LlvmBuilder.br(inout ir, inout bst, to: catchTag -% 1)
            return
        }
        LlvmObjOps.emitThrow(inout ir, inout bst, ev, returnType: LlvmTy.fromIdentifier(bst[24]))
    }

    private static fun lowerCtrlStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        switch AstArena.nodeKind(ast, node) {
            case 14 { LlvmAstLower.lowerIf(src, tokens, ast, extra, syms, inout lvars, node, tailReturn: tailReturn, inout ir, inout bst, inout cpool) }
            case 15 { LlvmAstLower.lowerSwitch(src, tokens, ast, extra, syms, inout lvars, node, tailReturn: tailReturn, inout ir, inout bst, inout cpool) }
            case 17 { LlvmAstLower.lowerForRange(src, tokens, ast, extra, syms, inout lvars, node, inout ir, inout bst, inout cpool) }
            case 18 { LlvmAstLower.lowerForCondition(src, tokens, ast, extra, syms, inout lvars, node, inout ir, inout bst, inout cpool) }
            case 23 { LlvmAstLower.pushDefer(ast, deferNode: node, inout bst) }
            case 47 { LlvmAstLower.lowerForIn(src, tokens, ast, extra, syms, inout lvars, node, inout ir, inout bst, inout cpool) }
            case 48 {
                let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, node), inout ir, inout bst, inout cpool)
                LlvmObjOps.lowerDecompStatement(src, tokens, ast, extra, sp, node, inout lvars, inout ir, inout bst)
            }
            case 20 {
                LlvmAstLower.runDefers(src, tokens, ast, extra, syms, inout lvars, fromDepth: LlvmBuilder.currentLoopDeferDepth(bst), isError: false, inout ir, inout bst, inout cpool)
                LlvmBuilder.emitBreak(inout ir, inout bst)
            }
            case 21 {
                LlvmAstLower.runDefers(src, tokens, ast, extra, syms, inout lvars, fromDepth: LlvmBuilder.currentLoopDeferDepth(bst), isError: false, inout ir, inout bst, inout cpool)
                LlvmBuilder.emitContinue(inout ir, inout bst)
            }
            case 10 { LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, node, tailReturn: tailReturn, inout ir, inout bst, inout cpool) }
            case 24 { LlvmAstLower.lowerThrowStmt(src, tokens, ast, extra, syms, inout lvars, node, inout ir, inout bst, inout cpool) }
            case 25 { LlvmAstLower.lowerDoCatch(src, tokens, ast, extra, syms, inout lvars, node, tailReturn: tailReturn, inout ir, inout bst, inout cpool) }
            default {}
        }
    }

    /// Initializes the per-test assertion failure slot (`bst[75]`) and seen-assertion flag (`bst[76]`).
    pub static fun initTestFailSlot(ir: inout Span<u64>, bst: inout Span<u32>) {
        if bst.count < 77 {
            return
        }
        let slot: LlvmVal = LlvmBuilder.alloca(inout ir, inout bst, LlvmTy.i1())
        LlvmBuilder.store(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), 0), into: slot, ty: LlvmTy.i1())
        bst[75] = slot.reg
        bst[76] = 0
    }

    /// Emits a return value, combining with the per-test assertion failure slot when inside a `test` body.
    pub static fun emitTestReturn(_ v: LlvmVal, isVoidVal: bool, expected: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>) {
        if bst.count < 77 || bst[75] == 0 {
            LlvmBuilder.ret(inout ir, inout bst, v, expected: expected)
            return
        }
        if isVoidVal {
            if bst[76] == 0 {
                LlvmBuilder.ret(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), 0), expected: LlvmTy.i1())
                return
            }
            let failed: LlvmVal = LlvmBuilder.load(inout ir, inout bst, LlvmVal(reg: bst[75], ty: LlvmTy.pointerType()), LlvmTy.i1())
            let ok: LlvmVal = LlvmBuilder.icmp(inout ir, inout bst, LlvmOp.icmpEquals(), failed, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), 0))
            LlvmBuilder.ret(inout ir, inout bst, ok, expected: LlvmTy.i1())
            return
        }
        let tv: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, v, to: LlvmTy.i1())
        if bst[76] == 0 {
            LlvmBuilder.ret(inout ir, inout bst, tv, expected: LlvmTy.i1())
            return
        }
        let failed: LlvmVal = LlvmBuilder.load(inout ir, inout bst, LlvmVal(reg: bst[75], ty: LlvmTy.pointerType()), LlvmTy.i1())
        let noFail: LlvmVal = LlvmBuilder.icmp(inout ir, inout bst, LlvmOp.icmpEquals(), failed, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), 0))
        let comb: LlvmVal = LlvmBuilder.binop(inout ir, inout bst, LlvmOp.bitAnd(), tv, noFail)
        LlvmBuilder.ret(inout ir, inout bst, comb, expected: LlvmTy.i1())
    }

    private static fun lowerReturn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, rv: u32, returnType: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        if rv == 0 {
            LlvmAstLower.runDefers(src, tokens, ast, extra, syms, inout lvars, fromDepth: 0, isError: false, inout ir, inout bst, inout cpool)
            LlvmBuilder.returnVoid(inout ir, inout bst)
            return
        }
        let v: LlvmVal = LlvmExprLower.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: rv, ty: returnType, inout ir, inout bst, inout cpool)
        LlvmAstLower.flushTryDefers(src, tokens, ast, extra, syms, inout lvars, inout ir, inout bst, inout cpool)
        LlvmAstLower.runDefers(src, tokens, ast, extra, syms, inout lvars, fromDepth: 0, isError: false, inout ir, inout bst, inout cpool)
        LlvmAstLower.emitTestReturn(v, isVoidVal: false, expected: returnType, inout ir, inout bst)
    }

    private static fun isRequireAssertionCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, exprN: u32, _ bst: Span<u32>) -> bool {
        if bst.count < 78 || bst[75] == 0 || AstArena.nodeKind(ast, exprN) != AstKind.call() {
            return false
        }
        let callee: u32 = AstArena.nodeA(ast, exprN)
        if AstArena.nodeKind(ast, callee) != AstKind.ident() {
            return false
        }
        let tokIdx: u32 = AstArena.nodeToken(ast, callee)
        if !AstArena.tokenIsWord(src, tokens[tokIdx as usize], 0x65726975716572, len: 7) {
            return false
        }
        SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: tokIdx)) == 0xFFFF_FFFF
    }

    private static fun lowerRequireStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, exprN: u32, tailReturn: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let argc: usize = AstArena.nodeAux(ast, exprN) as usize
        let argOff: usize = AstArena.nodeB(ast, exprN) as usize
        if argc == 0 || argOff >= extra.count {
            return
        }
        bst[76] = 1
        let condExpr: u32 = AstArena.nodeA(ast, extra[argOff])
        let condRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, condExpr, inout ir, inout bst, inout cpool)
        let condVal: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, condRaw, to: LlvmTy.i1())
        let lOk: u32 = LlvmBuilder.nextLabel(inout bst)
        let lFail: u32 = LlvmBuilder.nextLabel(inout bst)
        LlvmBuilder.conditionBranch(inout ir, inout bst, condVal, thenL: lOk, elseL: lFail)
        LlvmBuilder.label(inout ir, inout bst, lFail)
        LlvmBuilder.store(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), 1), into: LlvmVal(reg: bst[75], ty: LlvmTy.pointerType()), ty: LlvmTy.i1())
        if bst[77] != 0 {
            LlvmBuilder.br(inout ir, inout bst, to: bst[77] -% 1)
        } else {
            LlvmAstLower.runDefers(src, tokens, ast, extra, syms, inout lvars, fromDepth: 0, isError: false, inout ir, inout bst, inout cpool)
            LlvmBuilder.ret(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), 0), expected: LlvmTy.i1())
        }
        LlvmBuilder.label(inout ir, inout bst, lOk)
        if tailReturn && bst[3] == 0 {
            LlvmAstLower.flushTryDefers(src, tokens, ast, extra, syms, inout lvars, inout ir, inout bst, inout cpool)
            LlvmAstLower.runDefers(src, tokens, ast, extra, syms, inout lvars, fromDepth: 0, isError: false, inout ir, inout bst, inout cpool)
            LlvmAstLower.emitTestReturn(LlvmVal(reg: 0, ty: LlvmTy.voidType()), isVoidVal: true, expected: LlvmTy.i1(), inout ir, inout bst)
        }
    }

    /// Lowers one AST statement (exported for `LlvmBinEmit.lowerParamTest`).
    pub static fun lowerStatement(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        if bst[3] != 0 {
            return
        }
        let returnType: LlvmTy = LlvmTy.fromIdentifier(bst[24])
        switch AstArena.nodeKind(ast, node) {
            case 11, 12 { LlvmAstLower.lowerLet(src, tokens, ast, extra, syms, inout lvars, node, inout ir, inout bst, inout cpool) }
            case 13 { LlvmAstLower.lowerAssign(src, tokens, ast, extra, syms, lvars, node, inout ir, inout bst, inout cpool) }
            case 19 { LlvmAstLower.lowerReturn(src, tokens, ast, extra, syms, inout lvars, rv: AstArena.nodeA(ast, node), returnType: returnType, inout ir, inout bst, inout cpool) }
            case 22 {
                let exprN: u32 = AstArena.nodeA(ast, node)
                if LlvmAstLower.isRequireAssertionCall(src, tokens, ast, syms, exprN: exprN, bst) {
                    LlvmAstLower.lowerRequireStatement(src, tokens, ast, extra, syms, inout lvars, exprN: exprN, tailReturn: tailReturn, inout ir, inout bst, inout cpool)
                    return
                }
                let v: LlvmVal = tailReturn
                ? LlvmExprLower.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: exprN, ty: returnType, inout ir, inout bst, inout cpool)
                : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, exprN, inout ir, inout bst, inout cpool)
                if tailReturn && bst[3] == 0 {
                    LlvmAstLower.flushTryDefers(src, tokens, ast, extra, syms, inout lvars, inout ir, inout bst, inout cpool)
                    LlvmAstLower.runDefers(src, tokens, ast, extra, syms, inout lvars, fromDepth: 0, isError: false, inout ir, inout bst, inout cpool)
                    LlvmAstLower.emitTestReturn(v, isVoidVal: v.ty.id == 0, expected: returnType, inout ir, inout bst)
                }
            }
            default {
                // Names bound by a control statement (loop variables, `catch` errors, branch locals) end with it, so
                // a shadowing declaration inside never replaces the outer binding (`let v` in an `if` / loop / arm).
                let scope: u32 = bst[5]
                LlvmAstLower.lowerCtrlStatement(src, tokens, ast, extra, syms, inout lvars, node, tailReturn: tailReturn, inout ir, inout bst, inout cpool)
                let nk: u32 = AstArena.nodeKind(ast, node)
                let keepBindings: bool = nk == 48 || (nk == 14 && AstArena.nodeAux(ast, node) == 2)
                if !keepBindings {
                    bst[5] = scope
                }
            }
        }
        LlvmAstLower.flushTryDefers(src, tokens, ast, extra, syms, inout lvars, inout ir, inout bst, inout cpool)
    }

    pub static fun lowerBlock(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, blk: u32, tailReturn: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        if blk == 0 {
            return
        }
        let savedDefers: u32 = bst.count >= 33 ? bst[32] : 0
        let off: usize = AstArena.nodeA(ast, blk) as usize
        let cnt: usize = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i < extra.count {
                LlvmAstLower.lowerStatement(src, tokens, ast, extra, syms, inout lvars, extra[off +% i], tailReturn: tailReturn && (i +% 1 == cnt), inout ir, inout bst, inout cpool)
            }
        }
        if bst[3] == 0 {
            LlvmAstLower.runDefers(src, tokens, ast, extra, syms, inout lvars, fromDepth: savedDefers, isError: false, inout ir, inout bst, inout cpool)
        }
        if bst.count >= 33 {
            bst[32] = savedDefers
        }
    }

    private static fun fnRetTypeToken(_ ast: Span<u32>, functionNode: u32, retTypeNode: u32) -> u32 {
        ((AstArena.nodeAux(ast, functionNode) & 16) == 0 && retTypeNode != 0) ? AstArena.nodeToken(ast, retTypeNode) : 0xFFFF_FFFF
    }

    private static fun setThrowsType(_ ast: Span<u32>, _ extra: Span<u32>, metadataOffset: usize, bst: inout Span<u32>) {
        if bst.count < 82 {
            return
        }
        let throwsN: u32 = metadataOffset +% 4 < extra.count ? extra[metadataOffset +% 4] : 0
        bst[80] = throwsN != 0 ? AstArena.nodeToken(ast, throwsN) : 0xFFFF_FFFF
    }

    private static fun emitOneFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, functionNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>,
        out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let body: u32 = AstArena.nodeB(ast, functionNode)
        let metadataOffset: usize = AstArena.nodeA(ast, functionNode) as usize
        if metadataOffset +% 2 >= extra.count {
            return
        }
        let pOffset: usize = extra[metadataOffset] as usize
        let pCount: usize = extra[metadataOffset +% 1] as usize
        let returnType: LlvmTy = (AstArena.nodeAux(ast, functionNode) & 16) != 0 ? LlvmTy.userObject() : LlvmTy.fromSema(SemaTable.resolveType(src, tokens, ast, extra[metadataOffset +% 2]))
        if body == 0 {
            if (AstArena.nodeAux(ast, functionNode) & 2) != 0 {
                LlvmObjOps.renderExternDeclaration(src, tokens, ast, extra, functionNode: functionNode, pOffset: pOffset, pCount: pCount, returnType: returnType, inout out, inout cur)
            }
            return
        }
        let ownerToken: u32 = bst.count >= 29 ? bst[28] : 0xFFFF_FFFF
        LlvmBuilder.initialize(inout bst)
        bst[24] = returnType.id
        bst[26] = cur.count >= 10 ? cur[9] : 0
        LlvmAstLower.setThrowsType(ast, extra, metadataOffset: metadataOffset, inout bst)
        for i in 0..pCount {
            if pOffset +% i < extra.count {
                let pn: u32 = extra[pOffset +% i]
                let pty: LlvmTy = LlvmObjOps.parameterLLVMTypeWithSyms(src, tokens, ast, syms, symbolCount: bst[25], ownerToken: ownerToken, pn)
                LlvmObjOps.bindFunctionParam(src, tokens, ast, syms, pn: pn, paramIdx: i as u32, pty: pty, ownerToken: ownerToken, inout lvars, inout ir, inout bst)
            }
        }
        let isInit: bool = (AstArena.nodeAux(ast, functionNode) & 16) != 0
        let initSelf: LlvmVal = isInit ? LlvmObjOps.bindInitSelf(inout ir, inout bst, ownerToken: ownerToken, inout lvars) : LlvmVal(reg: 0, ty: LlvmTy.voidType())
        bst[21] = LlvmAstLower.fnRetTypeToken(ast, functionNode: functionNode, retTypeNode: extra[metadataOffset +% 2])
        LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, body, tailReturn: !LlvmTy.isEquals(returnType, LlvmTy.voidType()), inout ir, inout bst, inout cpool)
        bst[21] = 0xFFFF_FFFF
        LlvmObjOps.emitInitOrDefaultReturn(inout ir, inout bst, isInit: isInit, initSelf: initSelf, expected: returnType)
        LlvmAstLower.flushMeta(bst, inout cur)
        if bst.count >= 28 && bst[27] != 0 {
            LlvmRender.renderStringGlobals(src, tokens, ir, instructionCount: bst[0] as usize, inout out, inout cur)
        }
        LlvmObjOps.renderFunctionHeader(src, tokens, ast, extra, syms, bst, functionNode: functionNode, ownerToken: ownerToken, pOffset: pOffset, pCount: pCount, inout out, inout cur)
        LlvmRender.renderBody(src, tokens, ir, cpool, instructionCount: bst[0] as usize, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x0A0A7D, len: 3)
    }

    private static fun flushMeta(_ bst: Span<u32>, cur: inout Span<u32>) {
        if cur.count >= 10 {
            cur[9] = bst[26]
        }
        if cur.count >= 9 && bst.count >= 32 {
            cur[8] = cur[8] +% bst[31]
        }
    }

    private static fun emitTestFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, testNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if cur.count < 4 {
            return
        }
        let tid: u32 = cur[3]
        cur[3] = tid +% 1
        LlvmBuilder.initialize(inout bst)
        bst[24] = LlvmTy.i1().id
        bst[26] = cur.count >= 10 ? cur[9] : 0
        LlvmAstLower.initTestFailSlot(inout ir, inout bst)
        LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, AstArena.nodeB(ast, testNode), tailReturn: true, inout ir, inout bst, inout cpool)
        if bst[3] == 0 {
            LlvmAstLower.emitTestReturn(LlvmVal(reg: 0, ty: LlvmTy.voidType()), isVoidVal: true, expected: LlvmTy.i1(), inout ir, inout bst)
        }
        LlvmAstLower.flushMeta(bst, inout cur)
        if bst.count >= 28 && bst[27] != 0 {
            LlvmRender.renderStringGlobals(src, tokens, ir, instructionCount: bst[0] as usize, inout out, inout cur)
        }
        C11Buf.putW(inout out, inout cur, 0x20656E69666564, len: 7)
        C11Buf.putW(inout out, inout cur, 0x7478656F72657A, len: 7)
        C11Buf.putW(inout out, inout cur, 0x5F4020316920, len: 6)
        C11Buf.putW(inout out, inout cur, 0x747365745F6C615F, len: 8)
        C11Buf.putB(inout out, inout cur, 95)
        C11Buf.putU32(inout out, inout cur, tid)
        C11Buf.putW(inout out, inout cur, 0x0A7B202928, len: 5)
        C11Buf.putW(inout out, inout cur, 0x0A3A7972746E65, len: 7)
        LlvmRender.renderBody(src, tokens, ir, cpool, instructionCount: bst[0] as usize, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x0A0A7D, len: 3)
    }

    private static fun emitStructFunctions(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, stateNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if bst.count >= 29 {
            bst[28] = AstArena.nodeToken(ast, stateNode)
        }
        let mOffset: usize = AstArena.nodeA(ast, stateNode) as usize
        let mCount: usize = AstArena.nodeB(ast, stateNode) as usize
        for j in 0..mCount {
            if mOffset +% j < extra.count && AstArena.nodeKind(ast, extra[mOffset +% j]) == AstKind.funDeclaration() {
                LlvmAstLower.emitOneFunction(src, tokens, ast, extra, syms, functionNode: extra[mOffset +% j], inout ir, inout bst, inout lvars, inout cpool, inout out, inout cur)
            }
        }
    }

    private static fun emitTopDecl(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, declNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>,
        out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let dk: u32 = AstArena.nodeKind(ast, declNode)
        if dk == AstKind.funDeclaration() {
            bst[28] = 0xFFFF_FFFF
            LlvmAstLower.emitOneFunction(src, tokens, ast, extra, syms, functionNode: declNode, inout ir, inout bst, inout lvars, inout cpool, inout out, inout cur)
        } else if dk == AstKind.structDeclaration() || dk == AstKind.enumDeclaration() {
            LlvmAstLower.emitStructFunctions(src, tokens, ast, extra, syms, stateNode: declNode, inout ir, inout bst, inout lvars, inout cpool, inout out, inout cur)
        } else if dk == AstKind.testDeclaration() && cur.count >= 8 && cur[7] != 0 {
            LlvmAstLower.emitTestFunction(src, tokens, ast, extra, syms, testNode: declNode, inout ir, inout bst, inout lvars, inout cpool, inout out, inout cur)
        }
    }

    /// Lowers & renders an entire parsed module using strictly-typed `LlvmBuilder` + `LlvmRender`.
    pub static fun emitModule(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) -> usize {
        if cur.count > 0 && cur[0] == 0 {
            LlvmRender.emitModuleHeader(inout out, inout cur)
        }
        var ir: Span<u64> = Span<u64>(stack: 4096)
        var bst: Span<u32> = Span<u32>(stack: 84)
        var lvars: Span<u64> = Span<u64>(stack: 256)
        var cpool: Span<u32> = Span<u32>(stack: 1024)
        bst[25] = symbolCount
        bst[23] = moduleRoot
        bst[79] = cur.count >= 11 ? cur[10] : 0
        bst[78] = cur.count >= 12 ? cur[11] : 0
        let dOffset: usize = AstArena.nodeA(ast, moduleRoot) as usize
        let dCount: usize = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCount {
            if dOffset +% i >= extra.count {
                break
            }
            LlvmAstLower.emitTopDecl(src, tokens, ast, extra, syms, declNode: extra[dOffset +% i], inout ir, inout bst, inout lvars, inout cpool, inout out, inout cur)
        }
        cur.count > 0 ? (cur[0] as usize) : 0
    }
}

/// Exported pure-`al` C-ABI strongly-typed LLVM IR emitter entrypoint (SH12).
pub fun al_emit_llvm_ast(
    _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
    _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, out: inout Span<u8>, cur: inout Span<u32>
) -> usize {
    LlvmAstLower.emitModule(src, tokens, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, inout out, inout cur)
}
