/// Stack-Frame Escape & Aliasing Analysis for `OwnershipLinear` (`proven mod`).
///
/// Tracks stack-local buffers (`Span`, `OutputRawSpan`/`OutputSpan`, `Array` with `stack:`, `inline:`,
/// `in:`, or `Span(capacity: N <= 4096)`), runtime-element array literals `[x, y]`, and mutable `var`
/// array-literal `Span`s (`BSOTA-10` + `BSOTA-12` B8 / `t602`), allowing static-const `let a: Span<T> = [c0, c1]`
/// while rejecting escaping mutable/runtime stack literals and inner-block compound-literal reassignments.
proven mod compiler.verify.ownership_stack

use compiler.ast.arena
use compiler.parser.cursor
use compiler.verify.ast_walk
use compiler.verify.ownership_env

/// Stack-escape analysis helpers for the ownership checker.
pub struct OwnershipStack {
    private static fun isStackBufferIdent(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenMatches(src, tok, b"OutputRawSpan")
            || AstArena.tokenMatches(src, tok, b"OutputSpan")
            || AstArena.tokenMatches(src, tok, b"Span")
            || AstArena.tokenMatches(src, tok, b"Array")
    }

    private static fun isStackCtorLabel(_ src: Span<u8>, _ tok: u64, isSpanTy: bool) -> bool {
        AstArena.tokenMatches(src, tok, b"stack")
            || AstArena.tokenMatches(src, tok, b"inline")
            || AstArena.tokenMatches(src, tok, b"in")
            || (isSpanTy && AstArena.tokenMatches(src, tok, b"capacity"))
    }

    private static fun parseSmallDec(_ src: Span<u8>, _ tok: u64) -> u64 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        var acc: u64 = 0
        for i in 0..len {
            if off +% i >= src.count { break }
            let ch: u8 = src[off +% i]
            if ch == 95 { continue }
            if ch < 48 || ch > 57 { return 0xFFFF_FFFF }
            acc = acc *% 10 +% ((ch -% 48) as u64)
            if acc > 4096 { return 4097 }
        }
        acc
    }

    private static fun isStackCapacityArg(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, argWrap: u32) -> bool {
        let argExpr: u32 = AstArena.nodeKind(ast, argWrap) == AstKind.callArgument() ? AstArena.nodeA(ast, argWrap) : argWrap
        if AstArena.nodeKind(ast, argExpr) != AstKind.intLiteral() { return false }
        let tokIdx = AstArena.nodeToken(ast, argExpr) as usize
        tokIdx < tokens.count && OwnershipStack.parseSmallDec(src, tokens[tokIdx]) <= 4096
    }

    private static fun hasStackLabelArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        argOff: usize, argCnt: usize, isSpanTy: bool
    ) -> bool {
        for i in 0..argCnt {
            if argOff +% i >= extra.count { break }
            let aw: u32 = extra[argOff +% i]
            let rawLbl: u32 = AstArena.nodeToken(ast, aw)
            if rawLbl == 0 || ((rawLbl -% 1) as usize) >= tokens.count { continue }
            let lt: u64 = tokens[(rawLbl -% 1) as usize]
            if OwnershipStack.isStackCtorLabel(src, lt, isSpanTy: false) { return true }
            if isSpanTy && AstArena.tokenMatches(src, lt, b"capacity") && OwnershipStack.isStackCapacityArg(src, tokens, ast, argWrap: aw) {
                return true
            }
        }
        false
    }

    private static fun isStackCtorExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, expr: u32) -> bool {
        if expr == 0 || AstArena.nodeKind(ast, expr) != AstKind.call() { return false }
        let callee: u32 = AstArena.nodeA(ast, expr)
        let ct = AstArena.nodeToken(ast, callee) as usize
        if AstArena.nodeKind(ast, callee) != AstKind.ident() || ct >= tokens.count
            || !OwnershipStack.isStackBufferIdent(src, tokens[ct]) {
            return false
        }
        let argCnt = AstArena.nodeAux(ast, expr) as usize
        let argOff = AstArena.nodeB(ast, expr) as usize
        let isSpanTy: bool = AstArena.tokenMatches(src, tokens[ct], b"Span")
        argCnt >= 1 && OwnershipStack.hasStackLabelArg(src, tokens, ast, extra, argOff: argOff, argCnt: argCnt, isSpanTy: isSpanTy)
    }

    private static fun isConstElem(_ ast: Span<u32>, node: u32) -> bool {
        if node == 0 { return false }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral() || k == AstKind.boolLiteral() { return true }
        k == AstKind.unary() && (AstArena.nodeAux(ast, node) == 53 || AstArena.nodeAux(ast, node) == 70)
            && AstArena.nodeKind(ast, AstArena.nodeA(ast, node)) == AstKind.intLiteral()
    }

    /// Returns `true` iff `expr` is a non-dict array literal `[c0, c1, ...]` whose elements are all compile-time constants.
    pub static fun isConstArrayLiteral(_ ast: Span<u32>, _ extra: Span<u32>, expr: u32) -> bool {
        if expr == 0 || AstArena.nodeKind(ast, expr) != AstKind.structLiteral() || (AstArena.nodeAux(ast, expr) & 0x8000) != 0 { return false }
        let off = AstArena.nodeA(ast, expr) as usize
        let cnt = AstArena.nodeB(ast, expr) as usize
        if off +% cnt > extra.count { return false }
        for i in 0..cnt {
            if !OwnershipStack.isConstElem(ast, node: extra[off +% i]) { return false }
        }
        true
    }

    /// Returns `true` iff `expr` evaluates directly or through value flow from an array literal `[...]`.
    pub static fun containsArrayLiteral(_ ast: Span<u32>, _ extra: Span<u32>, expr: u32, depth: u32) -> bool {
        if expr == 0 || depth > 10 { return false }
        let k: u32 = AstArena.nodeKind(ast, expr)
        if k == AstKind.structLiteral() { return (AstArena.nodeAux(ast, expr) & 0x8000) == 0 }
        var kids = Span<u32>(stack: 16)
        let n: usize = AstExprWalk.valueFlowChildren(ast, extra, node: expr, &kids)
        for i in 0..n {
            if OwnershipStack.containsArrayLiteral(ast, extra, expr: kids[i], depth: depth +% 1) { return true }
        }
        false
    }

    private static fun isMutableArrayLitSlot(_ flags: Span<u32>, _ state: Span<u32>, idx: u32) -> bool {
        idx < 32 && state.count >= 38 && state[5] < 16
            && (state[37] & ((1 as u32) << idx)) != 0
            && (flags[idx as usize] & OwnershipEnv.mutableFlag()) != 0
            && (flags[idx as usize] & OwnershipEnv.spanFlag()) != 0
    }

    /// Returns `true` iff tokens strictly between `fromTok` and `toTok` have an unclosed `{` (nested block scope).
    pub static fun hasUnclosedBraceBetween(_ tokens: Span<u64>, fromTok: u32, toTok: u32) -> bool {
        if toTok <= fromTok || (toTok as usize) >= tokens.count { return false }
        var depth: i32 = 0
        var i: usize = (fromTok as usize) +% 1
        let end = toTok as usize
        for i < end limit 4096 {
            let tk: u8 = tokenKind(tokens[i])
            if tk == 33 { depth +%= 1 }
            else if tk == 34 && depth > 0 { depth -%= 1 }
            i +%= 1
        }
        depth > 0
    }

    private static fun viewMethodReceiver(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, expr: u32) -> u32 {
        if AstArena.nodeKind(ast, expr) != AstKind.call() { return 0 }
        let callee: u32 = AstArena.nodeA(ast, expr)
        if AstArena.nodeKind(ast, callee) != AstKind.member() { return 0 }
        let mt = AstArena.nodeToken(ast, callee) as usize
        if mt >= tokens.count { return 0 }
        let isView: bool = AstArena.tokenMatches(src, tokens[mt], b"filled")
            || AstArena.tokenMatches(src, tokens[mt], b"asSpan")
            || AstArena.tokenMatches(src, tokens[mt], b"asOutputSpan")
            || AstArena.tokenMatches(src, tokens[mt], b"asMutableSpan")
        isView ? AstArena.nodeA(ast, callee) : 0
    }

    private static fun isStackBackedList(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        off: usize, cnt: usize, _ names: Span<u64>, _ flags: Span<u32>, _ state: Span<u32>, depth: u32
    ) -> bool {
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            var arg: u32 = extra[off +% i]
            if AstArena.nodeKind(ast, arg) == AstKind.callArgument() { arg = AstArena.nodeA(ast, arg) }
            if OwnershipStack.isStackBackedDepth(src, tokens, ast, extra, expr: arg, names, flags, state, depth: depth +% 1) { return true }
        }
        false
    }

    private static fun isUpperIdentCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, expr: u32) -> bool {
        let callee: u32 = AstArena.nodeA(ast, expr)
        let ct = AstArena.nodeToken(ast, callee) as usize
        if AstArena.nodeKind(ast, callee) != AstKind.ident() || ct >= tokens.count { return false }
        let off0: usize = tokenOffset(tokens[ct])
        off0 < src.count && src[off0] >= 'A' && src[off0] <= 'Z'
    }

    private static fun isIdentStackBacked(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, expr: u32,
        _ names: Span<u64>, _ flags: Span<u32>, _ state: Span<u32>
    ) -> bool {
        let idx: u32 = OwnershipEnv.find(src, tokens, tok: AstArena.nodeToken(ast, expr), names, state)
        idx != OwnershipEnv.notFound() && ((flags[idx as usize] & OwnershipEnv.stackLocalFlag()) != 0 || OwnershipStack.isMutableArrayLitSlot(flags, state, idx: idx))
    }

    private static fun isStackBackedDepth(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        expr: u32, _ names: Span<u64>, _ flags: Span<u32>, _ state: Span<u32>, depth: u32
    ) -> bool {
        if expr == 0 || depth > 12 { return false }
        if OwnershipStack.isStackCtorExpr(src, tokens, ast, extra, expr: expr) { return true }
        let k: u32 = AstArena.nodeKind(ast, expr)
        if k == AstKind.structLiteral() && (AstArena.nodeAux(ast, expr) & 0x8000) == 0 {
            return !OwnershipStack.isConstArrayLiteral(ast, extra, expr: expr)
        }
        if k == AstKind.ident() { return OwnershipStack.isIdentStackBacked(src, tokens, ast, expr: expr, names, flags, state) }
        let viewBase: u32 = OwnershipStack.viewMethodReceiver(src, tokens, ast, expr: expr)
        if viewBase != 0 { return OwnershipStack.isStackBackedDepth(src, tokens, ast, extra, expr: viewBase, names, flags, state, depth: depth +% 1) }
        if k == AstKind.call() && OwnershipStack.isUpperIdentCall(src, tokens, ast, expr: expr) {
            return OwnershipStack.isStackBackedList(src, tokens, ast, extra, off: AstArena.nodeB(ast, expr) as usize, cnt: AstArena.nodeAux(ast, expr) as usize, names, flags, state, depth: depth)
        }
        var kids = Span<u32>(stack: 16)
        let n: usize = AstExprWalk.valueFlowChildren(ast, extra, node: expr, &kids)
        for i in 0..n {
            if OwnershipStack.isStackBackedDepth(src, tokens, ast, extra, expr: kids[i], names, flags, state, depth: depth +% 1) { return true }
        }
        false
    }

    /// Returns `true` iff `expr` evaluates to a stack-local buffer, mutable/runtime array literal, or view derived from one.
    pub static fun isStackBackedExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        expr: u32, _ names: Span<u64>, _ flags: Span<u32>, _ state: Span<u32>
    ) -> bool {
        OwnershipStack.isStackBackedDepth(src, tokens, ast, extra, expr: expr, names, flags, state, depth: 0)
    }

    private static fun hasImmutableSpanRef(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        expr: u32, _ names: Span<u64>, _ flags: Span<u32>, _ state: Span<u32>, depth: u32
    ) -> bool {
        if expr == 0 || depth > 12 { return false }
        let k: u32 = AstArena.nodeKind(ast, expr)
        if k == AstKind.ident() {
            let srcB: u32 = OwnershipEnv.find(src, tokens, tok: AstArena.nodeToken(ast, expr), names, state)
            return srcB != OwnershipEnv.notFound()
                && (flags[srcB as usize] & OwnershipEnv.spanFlag()) != 0
                && (flags[srcB as usize] & OwnershipEnv.mutableFlag()) == 0
        }
        if k == AstKind.structLiteral() || k == AstKind.tupleLiteral() { return false }
        var kids = Span<u32>(stack: 16)
        let n: usize = AstExprWalk.valueFlowChildren(ast, extra, node: expr, &kids)
        for i in 0..n {
            if OwnershipStack.hasImmutableSpanRef(src, tokens, ast, extra, expr: kids[i], names, flags, state, depth: depth +% 1) { return true }
        }
        false
    }

    private static fun checkInnerArrayLitReassign(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        bi: u32, bFlags: u32, lhsExpr: u32, rhsExpr: u32, state: inout Span<u32>
    ) {
        if (bFlags & OwnershipEnv.spanFlag()) == 0 { return }
        let inLoop: bool = state.count > 4 && state[4] > 0 && bi < state[4]
        let inInnerBlk: bool = OwnershipStack.hasUnclosedBraceBetween(tokens, fromTok: OwnershipEnv.declToken(bFlags), toTok: AstArena.nodeToken(ast, rhsExpr))
        if inLoop || inInnerBlk {
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, lhsExpr), code: OwnershipEnv.codeLinearLeak(), &state)
        }
    }

    /// Marks the root binding of `lhsExpr` as stack-backed when RHS is stack-backed or an array literal,
    /// rejects inner-block mutable compound-literal reassignment (`E0312` / B8), and rejects immutable-to-mutable Span aliasing.
    pub static fun propagateAssignStackFlag(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        lhsExpr: u32, rhsExpr: u32, _ names: Span<u64>, flags: inout Span<u32>, state: inout Span<u32>
    ) {
        let root: u32 = OwnershipEnv.placeRoot(ast, lhsExpr)
        guard root != 0 else { return }
        let bi: u32 = OwnershipEnv.find(src, tokens, tok: AstArena.nodeToken(ast, root), names, state)
        guard bi != OwnershipEnv.notFound() && (bi as usize) < flags.count else { return }
        let hasArrLit: bool = OwnershipStack.containsArrayLiteral(ast, extra, expr: rhsExpr, depth: 0)
        if hasArrLit || OwnershipStack.isStackBackedExpr(src, tokens, ast, extra, expr: rhsExpr, names, flags, state) {
            flags[bi as usize] = flags[bi as usize] | OwnershipEnv.stackLocalFlag()
        }
        if hasArrLit {
            OwnershipStack.checkInnerArrayLitReassign(src, tokens, ast, bi: bi, bFlags: flags[bi as usize], lhsExpr: lhsExpr, rhsExpr: rhsExpr, &state)
        }
        if root == lhsExpr && (flags[bi as usize] & OwnershipEnv.spanFlag()) != 0
            && OwnershipStack.hasImmutableSpanRef(src, tokens, ast, extra, expr: rhsExpr, names, flags, state, depth: 0)
        {
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, lhsExpr), code: OwnershipEnv.codeImmutable(), &state)
        }
    }

    /// Rejects copying an immutable `Span` into a mutable `var` binding and tracks mutable array-literal `var`
    /// bindings in `state[37]` so returning them is rejected as a stack escape (`t602` / B8).
    pub static fun rejectImmutableSpanAlias(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        bindTok: u32, initNode: u32, _ names: Span<u64>, _ flags: Span<u32>, state: inout Span<u32>
    ) {
        if state.count >= 38 && state[5] < 16 && state[0] < 32 {
            let bit: u32 = (1 as u32) << state[0]
            if OwnershipStack.containsArrayLiteral(ast, extra, expr: initNode, depth: 0) {
                state[37] = state[37] | bit
            } else {
                state[37] = state[37] & ~bit
            }
        }
        if OwnershipStack.hasImmutableSpanRef(src, tokens, ast, extra, expr: initNode, names, flags, state, depth: 0) {
            OwnershipEnv.failAt(src, tokens, tok: bindTok, code: OwnershipEnv.codeImmutable(), &state)
        }
    }
}

test "OwnershipStack allows static-const let Span literals while rejecting mutable/runtime & inner-block escapes" {
    let src: Span<u8> = b"a x 1 { }"
    var toks = Span<u64>(stack: 6)
    toks[0] = ((25 as u64) << 56) | ((1 as u64) << 32) | 0 // a
    toks[1] = ((25 as u64) << 56) | ((1 as u64) << 32) | 2 // x
    toks[2] = ((26 as u64) << 56) | ((1 as u64) << 32) | 4 // 1
    toks[3] = ((33 as u64) << 56) | ((1 as u64) << 32) | 6 // {
    toks[4] = ((26 as u64) << 56) | ((1 as u64) << 32) | 4 // rhs tok inside block
    toks[5] = ((34 as u64) << 56) | ((1 as u64) << 32) | 8 // }
    var ast = Span<u32>(stack: 64)
    var extra = Span<u32>(stack: 16)
    var st = Span<u32>(stack: 8)
    AstArena.initializeState(&st)
    let idA: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 0, tok: 0, a: 0, b: 0)
    let idX: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 0, tok: 1, a: 0, b: 0)
    let int1: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral(), aux: 0, tok: 2, a: 0, b: 0)
    extra[0] = int1
    extra[1] = idX
    let constArr: u32 = AstArena.alloc(&ast, &st, kind: AstKind.structLiteral(), aux: 1, tok: 2, a: 0, b: 1)
    let rtArr: u32 = AstArena.alloc(&ast, &st, kind: AstKind.structLiteral(), aux: 2, tok: 4, a: 0, b: 2)
    let innerConstArr: u32 = AstArena.alloc(&ast, &st, kind: AstKind.structLiteral(), aux: 1, tok: 4, a: 0, b: 1)
    var names = Span<u64>(stack: 16)
    var flags = Span<u32>(stack: 256)
    var owners = Span<u32>(stack: 16)
    var state = Span<u32>(stack: 40)
    // Static-const let literal is NOT stack-backed; runtime-element literal IS stack-backed
    expect(!OwnershipStack.isStackBackedExpr(src, toks, ast, extra, expr: constArr, names, flags, state))
    expect(OwnershipStack.isStackBackedExpr(src, toks, ast, extra, expr: rtArr, names, flags, state))
    // Mutable var a: Span = [1] marks state[37] so returning `a` is rejected as stack-backed
    OwnershipStack.rejectImmutableSpanAlias(src, toks, ast, extra, bindTok: 0, initNode: constArr, names, flags, &state)
    OwnershipEnv.push(src, toks, tok: 0, flags: OwnershipEnv.mutableFlag() | OwnershipEnv.spanFlag(), owner: 0xFFFF_FFFF, &names, &flags, &owners, &state)
    expect(OwnershipStack.isStackBackedExpr(src, toks, ast, extra, expr: idA, names, flags, state))
    // Same-scope reassignment (tok 2, no unclosed `{` after tok 0) allowed; inner-block reassignment (tok 4, after `{` at tok 3) rejected!
    OwnershipStack.propagateAssignStackFlag(src, toks, ast, extra, lhsExpr: idA, rhsExpr: constArr, names, &flags, &state)
    expect(state[1] == 0)
    OwnershipStack.propagateAssignStackFlag(src, toks, ast, extra, lhsExpr: idA, rhsExpr: innerConstArr, names, &flags, &state)
    expect(state[1] == 1)
}
