/// Scope-exit RAII & `defer`/`errdefer` cleanup tracker for the ISO C11 backend (`proven`).
///
/// Tracks scope-managed `Span<T>(heap: N)` / `Span<T>(mapped: N)` locals and `defer`/`errdefer` blocks
/// interleaved in strict LIFO order inside `cur[32..60]`:
/// - `cur[32]`: active entry count (`0..24`)
/// - `cur[33..57)`: `nt` (`bit 31 = 0`) for heap-span locals; `0x8000_0000 | blk` for `defer`; `0xC000_0000 | blk` for `errdefer`
/// - `cur[57]`: current function return type AST node (`0` = void, `0xFFFF_FFFE` = `int` for `main`)
/// - `cur[58]`: innermost loop RAII watermark (for `break`/`continue` cleanups)
/// - `cur[59]`: innermost `do/catch` RAII watermark (for `throw`/`try` cleanups)
///
/// Uses `AL_FREE_SPAN(s)` (idempotent nulling free) and `AL_FREE_IF_NE(s, _al_rN.ptr)` for
/// exact ISO C11 (`-std=c11 -Wpedantic`) alias-safe returns with zero leaks, zero double-frees, and zero UAFs.
proven mod compiler.emit.c11_raii

use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.emit.c11_expr_ops
use compiler.lexer.token

/// Stateless ISO C11 scope-exit RAII & `defer` helper (`proven`, zero heap allocations).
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

    /// Records a scope-managed heap span local token `nt` in `cur[33..57)`.
    pub static fun record(nt: u32, cur: inout Span<u32>) {
        if cur.count < 64 { return }
        let n = cur[32] as usize
        if n < 24 {
            cur[33 +% n] = nt & 0x7FFF_FFFF
            cur[32] = (n +% 1) as u32
        }
    }

    /// Records a `defer` (`onErr = false`) or `errdefer` (`onErr = true`) block in `cur[33..57)`.
    pub static fun recordDefer(blk: u32, onErr: bool, cur: inout Span<u32>) {
        if cur.count < 64 || blk == 0 { return }
        let n = cur[32] as usize
        if n < 24 {
            let tag: u32 = onErr ? 0xC000_0000 : 0x8000_0000
            cur[33 +% n] = tag | (blk & 0x3FFF_FFFF)
            cur[32] = (n +% 1) as u32
        }
    }

    /// Resets function-scoped RAII state and saves the function's return type AST node in `cur[57]`.
    pub static fun resetScope(cur: inout Span<u32>, retTypeNode: u32) {
        if cur.count >= 64 {
            cur[32] = 0
            cur[57] = retTypeNode
            cur[58] = 0
            cur[59] = 0
        }
    }

    /// Reads the current RAII watermark (`0` when `cur.count < 64`).
    pub static fun mark(_ cur: Span<u32>) -> usize {
        cur.count >= 64 ? (cur[32] as usize) : 0
    }

    /// Saves `cur[slot]` (`58` = loop, `59` = catch) and updates it to the current RAII mark.
    pub static fun pushWatermark(slot: usize, cur: inout Span<u32>) -> u32 {
        if cur.count < 64 { return 0 }
        let prev: u32 = cur[slot]
        cur[slot] = cur[32]
        prev
    }

    /// Restores a previously saved watermark in `cur[slot]`.
    pub static fun popWatermark(slot: usize, prev: u32, cur: inout Span<u32>) {
        if cur.count >= 64 { cur[slot] = prev }
    }

    /// Returns `true` iff any cleanup entry exists in `cur[33+from..33+to)`.
    pub static fun hasActive(_ cur: Span<u32>, from: usize, to: usize) -> bool {
        cur.count >= 64 && to > from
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

    /// Returns `true` iff `target` matches a tracked heap-span local in the current function.
    pub static fun isTrackedIdent(_ src: Span<u8>, _ tokens: Span<u64>, target: u32, _ cur: Span<u32>) -> bool {
        if cur.count < 64 || (target as usize) >= tokens.count { return false }
        let n = cur[32] as usize
        for i in 0..n {
            if i >= 24 { break }
            let entry: u32 = cur[33 +% i]
            if (entry & 0x8000_0000) == 0 && C11Raii.tokensEqual(src, tokens, a: entry, b: target) { return true }
        }
        false
    }

    /// Returns `true` iff the current function's return type (`cur[57]`) is a `Span<T>`.
    pub static fun isSpanRetType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ cur: Span<u32>) -> bool {
        if cur.count < 64 { return false }
        let rt: u32 = cur[57]
        if rt == 0 || rt == 0xFFFF_FFFE { return false }
        let ti = AstArena.nodeToken(ast, rt) as usize
        ti < tokens.count && AstArena.tokenIsWord(src, tokens[ti], 0x6E617053, len: 4)
    }

    /// Emits the exact ISO C11 return type of the current function (`int` for `main`, else `putTypeNode`).
    pub static fun emitRetType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, out: inout Span<u8>, cur: inout Span<u32>) {
        if cur.count < 64 || cur[57] == 0xFFFF_FFFE {
            C11Buf.putW(&out, &cur, 0x746E69, len: 3) // "int"
            return
        }
        if cur[57] != 0 {
            let _: u32 = C11Buf.putTypeNode(src, tokens, ast, cur[57], &out, &cur)
        }
    }

    /// Emits a loop induction variable name (`_w<wid>` when wildcard, else `ivarToken`).
    pub static fun emitLoopVar(_ src: Span<u8>, _ tokens: Span<u64>, isWild: bool, wid: u32, ivarToken: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if isWild {
            C11Buf.putW(&out, &cur, 0x775F, len: 2)
            C11Buf.putU32(&out, &cur, wid)
        } else {
            C11Buf.putToken(src, tokens, ivarToken, &out, &cur)
        }
    }

    /// Emits `AL_FREE_SPAN(` for ident receivers or `HeapBuf__free(` for rvalue receivers.
    pub static fun emitDeallocPrefix(isIdent: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        if isIdent {
            C11Buf.putW(&out, &cur, 0x454552465F4C41, len: 7) // "AL_FREE"
            C11Buf.putW(&out, &cur, 0x284E4150535F, len: 6) // "_SPAN("
        } else {
            C11Buf.putW(&out, &cur, 0x5F66754270616548, len: 8)
            C11Buf.putW(&out, &cur, 0x28656572665F, len: 6)
        }
    }

    /// Emits `_al_err_flag = 0;\n` with current indentation.
    pub static fun emitClearErrFlag(out: inout Span<u8>, cur: inout Span<u32>) {
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x72655F6C615F, len: 6)
        C11Buf.putW(&out, &cur, 0x67616C665F72, len: 6)
        C11Buf.putW(&out, &cur, 0x0A3B30203D20, len: 6)
    }

    /// Emits the C11 assignment operator matching `ak`.
    pub static fun emitAssignOpcode(_ ak: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        switch ak {
            case 47 { C11Buf.putW(&out, &cur, 0x203D20, len: 3) }
            case 79, 92 { C11Buf.putW(&out, &cur, 0x203D2B20, len: 4) }
            case 80, 93 { C11Buf.putW(&out, &cur, 0x203D2D20, len: 4) }
            case 81, 94 { C11Buf.putW(&out, &cur, 0x203D2A20, len: 4) }
            case 82 { C11Buf.putW(&out, &cur, 0x203D7C20, len: 4) }
            case 83 { C11Buf.putW(&out, &cur, 0x203D2620, len: 4) }
            case 84 { C11Buf.putW(&out, &cur, 0x203D5E20, len: 4) }
            case 95 { C11Buf.putW(&out, &cur, 0x203D3C3C20, len: 5) }
            default { C11Buf.putW(&out, &cur, 0x203D3E3E20, len: 5) }
        }
    }

    /// Emits the return-or-goto tail of `emitErrorReturn` after RAII cleanups have already run.
    pub static fun emitErrorJumpOrReturn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, inCatch: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if inCatch {
            C11Buf.putW(&out, &cur, 0x6F746F67, len: 4) // "goto"
            C11Buf.putW(&out, &cur, 0x635F6C615F20, len: 6) // " _al_c"
            C11Buf.putU32(&out, &cur, cur[30])
            C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
            return
        }
        if cur.count >= 32 && cur[31] != 0 {
            C11Buf.putW(&out, &cur, 0x6E7275746572, len: 6)
            C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
        } else if cur.count >= 64 && cur[57] != 0 && cur[57] != 0xFFFF_FFFE {
            C11Buf.putW(&out, &cur, 0x206E7275746572, len: 7)
            C11Buf.putB(&out, &cur, 40)
            C11Raii.emitRetType(src, tokens, ast, &out, &cur)
            C11Buf.putW(&out, &cur, 0x0A3B7D307B29, len: 6) // "){0};\n"
        } else {
            C11Buf.putW(&out, &cur, 0x206E7275746572, len: 7)
            C11Buf.putW(&out, &cur, 0x0A3B30, len: 3)
        }
    }

    /// Returns `true` iff a block ending with `lastKind` should run scope-exit cleanups down to `raiiMark`.
    pub static fun needsScopeExitCleanup(_ cur: Span<u32>, raiiMark: usize, tailReturn: bool, lastKind: u32) -> bool {
        if cur.count < 64 || (cur[32] as usize) <= raiiMark { return false }
        !tailReturn && lastKind != AstKind.returnStatement() && lastKind != AstKind.throwStatement()
    }

    /// Emits `AL_FREE_SPAN(nt);` (or `AL_FREE_IF_NE(nt, _al_r<skipRetId>.ptr);` when returning a `Span<T>`).
    pub static fun emitSpanFree(_ src: Span<u8>, _ tokens: Span<u64>, nt: u32, skipRetId: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x454552465F4C41, len: 7) // "AL_FREE"
        if skipRetId != 0 {
            C11Buf.putW(&out, &cur, 0x28454E5F46495F, len: 7) // "_IF_NE("
            C11Buf.putToken(src, tokens, nt, &out, &cur)
            C11Buf.putW(&out, &cur, 0x725F6C615F202C, len: 7) // ", _al_r"
            C11Buf.putU32(&out, &cur, skipRetId)
            C11Buf.putW(&out, &cur, 0x0A3B297274702E, len: 7) // ".ptr);\n"
        } else {
            C11Buf.putW(&out, &cur, 0x284E4150535F, len: 6) // "_SPAN("
            C11Buf.putToken(src, tokens, nt, &out, &cur)
            C11Buf.putW(&out, &cur, 0x0A3B29, len: 3) // ");\n"
        }
    }
}
