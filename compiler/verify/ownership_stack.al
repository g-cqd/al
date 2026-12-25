/// Stack-Frame Escape & Aliasing Analysis for `OwnershipLinear` (`proven mod`).
///
/// Tracks whether any expression evaluates to a stack-local buffer (`Span(stack:)`,
/// `OutputRawSpan(stack:)`, `OutputSpan(stack:)`) or a view derived from one through
/// `.filled()`, subslices, ternaries, tuples, or struct constructors.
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
    }

    private static fun isStackCtorExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, expr: u32) -> bool {
        if expr == 0 || AstArena.nodeKind(ast, expr) != AstKind.call() { return false }
        let callee: u32 = AstArena.nodeA(ast, expr)
        let ct = AstArena.nodeToken(ast, callee) as usize
        if AstArena.nodeKind(ast, callee) != AstKind.ident() || ct >= tokens.count || !OwnershipStack.isStackBufferIdent(src, tokens[ct]) { return false }
        let argOff = AstArena.nodeB(ast, expr) as usize
        if AstArena.nodeAux(ast, expr) != 1 || argOff >= extra.count { return false }
        let rawLbl: u32 = AstArena.nodeToken(ast, extra[argOff])
        rawLbl > 0 && ((rawLbl -% 1) as usize) < tokens.count && AstArena.tokenMatches(src, tokens[(rawLbl -% 1) as usize], b"stack")
    }

    private static fun isFilledCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, expr: u32) -> u32 {
        if AstArena.nodeKind(ast, expr) != AstKind.call() { return 0 }
        let callee: u32 = AstArena.nodeA(ast, expr)
        if AstArena.nodeKind(ast, callee) != AstKind.member() { return 0 }
        let mt = AstArena.nodeToken(ast, callee) as usize
        (mt < tokens.count && AstArena.tokenMatches(src, tokens[mt], b"filled")) ? AstArena.nodeA(ast, callee) : 0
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

    private static fun isStackBackedDepth(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        expr: u32, _ names: Span<u64>, _ flags: Span<u32>, _ state: Span<u32>, depth: u32
    ) -> bool {
        if expr == 0 || depth > 12 { return false }
        if OwnershipStack.isStackCtorExpr(src, tokens, ast, extra, expr: expr) { return true }
        let k: u32 = AstArena.nodeKind(ast, expr)
        if k == AstKind.ident() {
            let idx: u32 = OwnershipEnv.find(src, tokens, tok: AstArena.nodeToken(ast, expr), names, state)
            return idx != OwnershipEnv.notFound() && (flags[idx as usize] & OwnershipEnv.stackLocalFlag()) != 0
        }
        let filledBase: u32 = OwnershipStack.isFilledCall(src, tokens, ast, expr: expr)
        if filledBase != 0 {
            return OwnershipStack.isStackBackedDepth(src, tokens, ast, extra, expr: filledBase, names, flags, state, depth: depth +% 1)
        }
        if k == AstKind.call() && OwnershipStack.isUpperIdentCall(src, tokens, ast, expr: expr) {
            return OwnershipStack.isStackBackedList(src, tokens, ast, extra, off: AstArena.nodeB(ast, expr) as usize, cnt: AstArena.nodeAux(ast, expr) as usize, names, flags, state, depth: depth)
        }
        var kids = Span<u32>(stack: 16)
        let n: usize = AstExprWalk.valueFlowChildren(ast, extra, node: expr, &kids)
        for i in 0..n {
            if OwnershipStack.isStackBackedDepth(src, tokens, ast, extra, expr: kids[i], names, flags, state, depth: depth +% 1) {
                return true
            }
        }
        false
    }

    /// Returns `true` iff `expr` evaluates to a stack-local buffer or a view derived from one.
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
        if k == AstKind.structLiteral() || k == AstKind.tupleLiteral() {
            return false
        }
        var kids = Span<u32>(stack: 16)
        let n: usize = AstExprWalk.valueFlowChildren(ast, extra, node: expr, &kids)
        for i in 0..n {
            if OwnershipStack.hasImmutableSpanRef(src, tokens, ast, extra, expr: kids[i], names, flags, state, depth: depth +% 1) {
                return true
            }
        }
        false
    }

    /// Marks the root binding of `lhsExpr` (`x = ...` or `w.f = ...`) as stack-backed when RHS is stack-backed,
    /// and rejects assigning an immutable `Span` into a mutable `var` `Span` binding.
    pub static fun propagateAssignStackFlag(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        lhsExpr: u32, rhsExpr: u32, _ names: Span<u64>, flags: inout Span<u32>, state: inout Span<u32>
    ) {
        let root: u32 = OwnershipEnv.placeRoot(ast, lhsExpr)
        guard root != 0 else { return }
        let bi: u32 = OwnershipEnv.find(src, tokens, tok: AstArena.nodeToken(ast, root), names, state)
        guard bi != OwnershipEnv.notFound() && (bi as usize) < flags.count else { return }
        if OwnershipStack.isStackBackedExpr(src, tokens, ast, extra, expr: rhsExpr, names, flags, state) {
            flags[bi as usize] = flags[bi as usize] | OwnershipEnv.stackLocalFlag()
        }
        if root == lhsExpr && (flags[bi as usize] & OwnershipEnv.spanFlag()) != 0
            && OwnershipStack.hasImmutableSpanRef(src, tokens, ast, extra, expr: rhsExpr, names, flags, state, depth: 0)
        {
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, lhsExpr), code: OwnershipEnv.codeImmutable(), &state)
        }
    }

    /// Rejects copying an immutable `Span` (direct, subslice, or ternary) into a mutable `var` binding.
    pub static fun rejectImmutableSpanAlias(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        bindTok: u32, initNode: u32, _ names: Span<u64>, _ flags: Span<u32>, state: inout Span<u32>
    ) {
        if OwnershipStack.hasImmutableSpanRef(src, tokens, ast, extra, expr: initNode, names, flags, state, depth: 0) {
            OwnershipEnv.failAt(src, tokens, tok: bindTok, code: OwnershipEnv.codeImmutable(), &state)
        }
    }
}
