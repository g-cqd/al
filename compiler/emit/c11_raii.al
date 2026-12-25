/// Scope-exit RAII cleanup tracker & emitter for the C11 backend (`proven`).
///
/// Tracks scope-managed `Span<T>(heap: N)` / `Span<T>(mapped: N)` locals inside `cur[32..57]`:
/// - Records each owning heap-span local on declaration
/// - Disarms cleanup if the local is returned or explicitly `.deallocate()`d
/// - Emits LIFO `HeapBuf__free(<var>);` before scope exit and before `return` (evaluating non-trivial
///   return expressions into a temporary `__auto_type _al_ret = <expr>;` first so cleanup never frees
///   data read by the return expression).
proven mod compiler.emit.c11_raii

use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.emit.c11_expr_ops
use compiler.lexer.token

/// Stateless C11 scope-exit RAII helper (`proven`, zero heap allocations).
pub struct C11Raii {
    /// Returns `true` iff `initNode` is a scope-managed `Span<T>(heap: N)` / `Span<T>(mapped: N)` / dynamic `Span<T>(capacity: N)` constructor.
    pub static fun isHeapSpanInit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, initNode: u32) -> bool {
        if initNode == 0 || AstArena.nodeKind(ast, initNode) != AstKind.call() { return false }
        let callee: u32 = AstArena.nodeA(ast, initNode)
        if AstArena.nodeKind(ast, callee) != AstKind.ident() { return false }
        let ct = AstArena.nodeToken(ast, callee) as usize
        if ct >= tokens.count || !AstArena.tokenIsWord(src, tokens[ct], 0x6E617053, len: 4) { return false }
        let aOff = AstArena.nodeB(ast, initNode) as usize
        if aOff >= extra.count { return false }
        let rawLbl: u32 = AstArena.nodeToken(ast, extra[aOff])
        C11ExprOps.spanCtorMode(src, tokens, ast, rawLbl: rawLbl, countExpr: AstArena.nodeA(ast, extra[aOff]), forceHeap: false) != 0
    }

    /// Records a scope-managed heap span local token `nt` in `cur[32..57]`.
    pub static fun record(nt: u32, cur: inout Span<u32>) {
        if cur.count < 64 { return }
        let n = cur[32] as usize
        if n < 24 {
            cur[33 +% n] = nt
            cur[32] = (n +% 1) as u32
        }
    }

    /// Resets the function-scoped RAII watermark to 0 (safe when `cur.count < 64`).
    pub static fun resetScope(cur: inout Span<u32>) {
        if cur.count >= 64 { cur[32] = 0 }
    }

    /// Reads the current RAII watermark (`0` when `cur.count < 64`).
    pub static fun mark(_ cur: Span<u32>) -> usize {
        cur.count >= 64 ? (cur[32] as usize) : 0
    }

    /// Emits LIFO cleanups down to `raiiMark` (when `!tailReturn`) and restores `cur[32] = raiiMark`.
    pub static fun exitScope(_ src: Span<u8>, _ tokens: Span<u64>, raiiMark: usize, tailReturn: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        if cur.count < 64 { return }
        if !tailReturn && (cur[32] as usize) > raiiMark {
            C11Raii.emitCleanups(src, tokens, from: raiiMark, to: cur[32] as usize, &out, &cur)
        }
        cur[32] = raiiMark as u32
    }

    private static fun tokensEqual(_ src: Span<u8>, _ tokens: Span<u64>, a: u32, b: u32) -> bool {
        if (a as usize) >= tokens.count || (b as usize) >= tokens.count { return false }
        let ta: u64 = tokens[a as usize]
        let tb: u64 = tokens[b as usize]
        let la: usize = tokenLength(ta)
        if la != tokenLength(tb) { return false }
        let oa: usize = tokenOffset(ta)
        let ob: usize = tokenOffset(tb)
        for k in 0..la {
            if oa +% k >= src.count || ob +% k >= src.count || src[oa +% k] != src[ob +% k] { return false }
        }
        true
    }

    /// Disarms RAII cleanup for an identifier local (e.g. returned or manually deallocated).
    pub static fun disarmToken(_ src: Span<u8>, _ tokens: Span<u64>, target: u32, cur: inout Span<u32>) {
        if cur.count < 64 || (target as usize) >= tokens.count { return }
        let n = cur[32] as usize
        for i in 0..n {
            let nt: u32 = cur[33 +% i]
            if nt != 0xFFFF_FFFF && C11Raii.tokensEqual(src, tokens, a: nt, b: target) {
                cur[33 +% i] = 0xFFFF_FFFF
            }
        }
    }

    /// Disarms RAII cleanup if `exprNode` is an identifier or a `.deallocate()` call on an identifier.
    pub static fun disarmExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprNode: u32, cur: inout Span<u32>) {
        if exprNode == 0 || cur.count < 64 { return }
        let k: u32 = AstArena.nodeKind(ast, exprNode)
        if k == AstKind.ident() {
            C11Raii.disarmToken(src, tokens, target: AstArena.nodeToken(ast, exprNode), &cur)
        } else if k == AstKind.call() {
            let callee: u32 = AstArena.nodeA(ast, exprNode)
            if AstArena.nodeKind(ast, callee) == AstKind.member() {
                let mt = AstArena.nodeToken(ast, callee) as usize
                let base: u32 = AstArena.nodeA(ast, callee)
                if mt < tokens.count && AstArena.tokenIsLongWord(src, tokens[mt], 0x61636F6C6C616564, 0x6574, len: 10)
                    && AstArena.nodeKind(ast, base) == AstKind.ident()
                {
                    C11Raii.disarmToken(src, tokens, target: AstArena.nodeToken(ast, base), &cur)
                }
            }
        }
    }

    /// Returns `true` iff any active (non-disarmed) RAII entry exists in `cur[33+from..33+to)`.
    pub static fun hasActive(_ cur: Span<u32>, from: usize, to: usize) -> bool {
        if cur.count < 64 || to <= from { return false }
        for i in from..to {
            if i < 24 && cur[33 +% i] != 0xFFFF_FFFF { return true }
        }
        false
    }

    /// Emits LIFO `HeapBuf__free(<var>);` statements for every active entry in `[from..to)`.
    pub static fun emitCleanups(_ src: Span<u8>, _ tokens: Span<u64>, from: usize, to: usize, out: inout Span<u8>, cur: inout Span<u32>) {
        if cur.count < 64 || to <= from { return }
        var i: usize = to
        for i > from limit 24 {
            i -%= 1
            let nt: u32 = cur[33 +% i]
            if nt != 0xFFFF_FFFF {
                C11Buf.putIndent(&out, &cur)
                C11Buf.putW(&out, &cur, 0x5F66754270616548, len: 8)
                C11Buf.putW(&out, &cur, 0x28656572665F, len: 6)
                C11Buf.putToken(src, tokens, nt, &out, &cur)
                C11Buf.putW(&out, &cur, 0x0A3B29, len: 3)
            }
        }
    }
}
