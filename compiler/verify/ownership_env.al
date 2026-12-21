/// Binding table for the pure-`al` ownership checker (Family 1 Slice P2c).
///
/// Each binding is one entry: `names[i]` (identifier hash), `flags[i]` (bits `0..7`: `1` mutable, `2` consumed, `4` span,
/// `8` linear, `16` borrowed linear; bits `8..31`: the declaring token), and
/// `owners[i]` (type name token, or `0xFFFF_FFFF`). `state[0]` is the entry count, `state[1]` the error count.
/// Scopes are restored by truncating the count; branch merges OR the consumed bits.
mod compiler.verify.ownership_env

use compiler.ast.arena
use compiler.parser.cursor

native fun write(_ fd: i32, _ buf: Str, _ count: usize) -> i64

/// Flat, stack-allocated binding environment with scope truncation and branch merging.
pub struct OwnershipEnv {
    pub static fun mutableFlag() -> u32 { 1 }

    pub static fun consumedFlag() -> u32 { 2 }

    /// Set on bindings of `Span` type: a span is a view, so reading through it while it is passed `mut` is allowed
    /// (only two exclusive uses of the same span in one call conflict), as in Stage-0.
    pub static fun spanFlag() -> u32 { 4 }

    pub static fun notFound() -> u32 { 0xFFFF_FFFF }

    /// Returns the span flag when `typeToken` names `Span`, else `0`.
    pub static fun spanFlagFor(_ src: Span<u8>, _ tokens: Span<u64>, typeToken: u32) -> u32 {
        let isSpan: bool = (typeToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[typeToken as usize], 0x6E617053, len: 4)
        isSpan ? OwnershipEnv.spanFlag() : 0
    }

    /// Returns `true` iff binding flags `f` allow a write (mutable and not consumed).
    pub static fun isWritable(_ f: u32) -> bool { (f & 3) == OwnershipEnv.mutableFlag() }

    /// Records one ownership error.
    pub static fun fail(state: inout Span<u32>) {
        if state.count >= 2 {
            state[1] = state[1] +% 1
        }
    }

    pub static fun codeImmutable() -> u32 { 1 }

    pub static fun codeConsumed() -> u32 { 2 }

    pub static fun codeExclusive() -> u32 { 3 }

    pub static fun codeUnbound() -> u32 { 4 }

    pub static fun codeUnsupported() -> u32 { 5 }

    pub static fun codeLoopConsume() -> u32 { 6 }

    pub static fun codeLinearLeak() -> u32 { 7 }

    pub static fun codeLinearBranches() -> u32 { 8 }

    pub static fun codeLinearBorrowed() -> u32 { 9 }

    pub static fun codeLinearShadow() -> u32 { 10 }

    pub static fun codeLinearOverwrite() -> u32 { 11 }

    pub static fun codeStructInit() -> u32 { 12 }

    /// Returns the declaring token stored in binding flags `f`.
    pub static fun declToken(_ f: u32) -> u32 { f >> 8 }

    private static fun writeMessage(code: u32) {
        if code == 1 {
            OwnershipEnv.writeStr(": cannot write to a 'let', a by-value parameter, a borrowing 'self', or an unknown name: '", count: 90)
            return
        }
        if code == 2 {
            OwnershipEnv.writeStr(": use of a value after 'consume' / 'move' (or after a consuming call): '", count: 72)
            return
        }
        if code == 3 {
            OwnershipEnv.writeStr(": exclusivity violation: overlapping access in one call to '", count: 60)
            return
        }
        if code == 4 {
            OwnershipEnv.writeStr(": unbound identifier '", count: 22)
            return
        }
        if code == 5 {
            OwnershipEnv.writeStr(": closure, 'if', 'switch' and 'do' expressions are not supported by the self-hosted compiler: '", count: 95)
            return
        }
        if code == 6 {
            OwnershipEnv.writeStr(": a value of the enclosing scope cannot be consumed inside a loop: '", count: 68)
            return
        }
        if code == 7 {
            OwnershipEnv.writeStr(": linear value is never consumed before it goes out of scope: '", count: 63)
            return
        }
        if code == 8 {
            OwnershipEnv.writeStr(": linear value is consumed on some branches but not others: '", count: 61)
            return
        }
        if code == 9 {
            OwnershipEnv.writeStr(": linear value is only borrowed here, so it cannot be consumed: '", count: 65)
            return
        }
        if code == 10 {
            OwnershipEnv.writeStr(": this declaration would hide a linear value that is still owned: '", count: 67)
            return
        }
        if code == 11 {
            OwnershipEnv.writeStr(": assigning over a linear value that was never consumed: '", count: 58)
            return
        }
        OwnershipEnv.writeStr(": struct initializer field count or label mismatch for '", count: 56)
    }

    private static fun writeBytes(_ src: Span<u8>, offset: usize, count: usize) {
        if count == 0 || offset > src.count || count > src.count - offset {
            return
        }
        let piece: Span<u8> = src[offset..(offset + count)]
        let _w: i64 = write(2, piece.ptr, count)
    }

    private static fun writeStr(_ text: Str, count: usize) {
        let _w: i64 = write(2, text, count)
    }

    private static fun writeU32(_ value: u32) {
        var digits = Span<u8>(stack: 12)
        var v: u32 = value
        var n: usize = 0
        for n < 10 limit 10 {
            digits[9 -% n] = (48 +% (v % 10)) as u8
            v = v / 10
            n = n +% 1
            if v == 0 {
                break
            }
        }
        if n <= 10 {
            OwnershipEnv.writeBytes(digits, offset: 10 - n, count: n)
        }
    }

    /// Records one ownership error at token `tok` and prints `al-pure-check: line N: message 'name'` to stderr.
    pub static fun failAt(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32, code: u32, state: inout Span<u32>) {
        OwnershipEnv.fail(&state)
        if (tok as usize) >= tokens.count {
            return
        }
        let off: usize = tokenOffset(tokens[tok as usize])
        var line: u32 = 1
        for i in 0..(off <= src.count ? off : src.count) {
            if src[i] == 10 {
                line = line +% 1
            }
        }
        OwnershipEnv.writeStr("al-pure-check: line ", count: 20)
        OwnershipEnv.writeU32(line)
        OwnershipEnv.writeMessage(code: code)
        OwnershipEnv.writeBytes(src, offset: off, count: tokenLength(tokens[tok as usize]))
        OwnershipEnv.writeStr("'\n", count: 2)
    }

    /// Returns the identifier hash of token `tok`, or `0` when out of range.
    pub static fun nameHash(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32) -> u64 {
        (tok as usize) < tokens.count ? AstArena.tokenHash(src, tokens[tok as usize]) : 0
    }

    /// Pushes a binding named by token `tok`; overflow is an error (fail closed).
    pub static fun push(
        _ src: Span<u8>, _ tokens: Span<u64>, tok: u32, flags: u32, owner: u32,
        names: inout Span<u64>, flagTable: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>
    ) {
        let n: usize = state[0] as usize
        if n >= names.count || n >= flagTable.count || n >= owners.count {
            OwnershipEnv.fail(&state)
            return
        }
        names[n] = OwnershipEnv.nameHash(src, tokens, tok: tok)
        flagTable[n] = (flags & 0xFF) | ((tok & 0xFF_FFFF) << 8)
        owners[n] = owner
        state[0] = (n +% 1) as u32
    }

    /// Returns the innermost binding index named by token `tok`, or `notFound()`.
    pub static fun find(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32, _ names: Span<u64>, _ state: Span<u32>) -> u32 {
        let h: u64 = OwnershipEnv.nameHash(src, tokens, tok: tok)
        var i: usize = state[0] as usize
        for i > 0 limit names.count {
            i = i -% 1
            if i < names.count && names[i] == h {
                return i as u32
            }
        }
        OwnershipEnv.notFound()
    }

    /// Copies the flags of the first `count` bindings into `out`.
    pub static fun snapshot(_ flagTable: Span<u32>, count: usize, out: inout Span<u32>) {
        let n: usize = count <= out.count && count <= flagTable.count ? count : 0
        for i in 0..n {
            out[i] = flagTable[i]
        }
    }

    /// Restores the first `count` binding flags from `saved`.
    pub static fun restore(flagTable: inout Span<u32>, count: usize, _ saved: Span<u32>) {
        let n: usize = count <= saved.count && count <= flagTable.count ? count : 0
        for i in 0..n {
            flagTable[i] = saved[i]
        }
    }

    /// ORs the consumed bit of `other` into the first `count` bindings (a value consumed on any path is consumed).
    pub static fun mergeConsumed(flagTable: inout Span<u32>, count: usize, _ other: Span<u32>) {
        let n: usize = count <= other.count && count <= flagTable.count ? count : 0
        for i in 0..n {
            flagTable[i] = flagTable[i] | (other[i] & OwnershipEnv.consumedFlag())
        }
    }

    /// Returns `true` iff some binding below `count` is consumed now but was not in `before` (a loop body that consumes
    /// an outer binding would consume it again on the next iteration).
    pub static fun consumedSince(_ flagTable: Span<u32>, count: usize, _ before: Span<u32>) -> bool {
        let n: usize = count <= before.count && count <= flagTable.count ? count : 0
        for i in 0..n {
            let now: bool = (flagTable[i] & OwnershipEnv.consumedFlag()) != 0
            if now && (before[i] & OwnershipEnv.consumedFlag()) == 0 {
                return true
            }
        }
        false
    }

    /// Returns `true` iff `typeNode` is a mutable typed pointer `*inout T` (`aux & 384 == 384`).
    pub static fun isMutPtrTypeNode(_ ast: Span<u32>, _ typeNode: u32) -> bool {
        typeNode != 0 && AstArena.nodeKind(ast, typeNode) == AstKind.typeReference() && (AstArena.nodeAux(ast, typeNode) & 384) == 384
    }

    /// Returns the `AstKind.castExpression()` node if `lhs` writes through an explicit `as *inout T` cast (`(p as *inout u32)[i] = v` or `*(p as *inout u32) = v`), else `0`.
    pub static fun mutPtrCastBase(_ ast: Span<u32>, _ node: u32) -> u32 {
        var cur: u32 = node
        for cur != 0 limit 16 {
            let k: u32 = AstArena.nodeKind(ast, cur)
            if k == AstKind.castExpression() {
                return OwnershipEnv.isMutPtrTypeNode(ast, AstArena.nodeB(ast, cur)) ? cur : 0
            }
            if k != AstKind.member() && k != AstKind.index() && !(k == AstKind.unary() && AstArena.nodeAux(ast, cur) == 54) {
                return 0
            }
            cur = AstArena.nodeA(ast, cur)
        }
        0
    }

    /// Returns the root identifier node of a place (`x`, `*p`, `x.f.g`, `x[i].f`), or `0` when the place has no root binding.
    pub static fun placeRoot(_ ast: Span<u32>, _ node: u32) -> u32 {
        var cur: u32 = node
        for cur != 0 limit 16 {
            let k: u32 = AstArena.nodeKind(ast, cur)
            if k == AstKind.ident() {
                return cur
            }
            if k != AstKind.member() && k != AstKind.index() && !(k == AstKind.unary() && AstArena.nodeAux(ast, cur) == 54) {
                return 0
            }
            cur = AstArena.nodeA(ast, cur)
        }
        0
    }

    /// Returns the declared or constructed type-name token for a binding (`let x: T`, `let x = T(...)`).
    pub static fun ownerToken(_ ast: Span<u32>, typeNode: u32, initNode: u32) -> u32 {
        if typeNode != 0 && AstArena.nodeKind(ast, typeNode) == AstKind.typeReference() {
            return AstArena.nodeToken(ast, typeNode)
        }
        if initNode != 0 && AstArena.nodeKind(ast, initNode) == AstKind.call() {
            let callee: u32 = AstArena.nodeA(ast, initNode)
            if AstArena.nodeKind(ast, callee) == AstKind.ident() {
                return AstArena.nodeToken(ast, callee)
            }
            if AstArena.nodeKind(ast, callee) == AstKind.member() && AstArena.nodeKind(ast, AstArena.nodeA(ast, callee)) == AstKind.ident() {
                return AstArena.nodeToken(ast, AstArena.nodeA(ast, callee))
            }
        }
        0xFFFF_FFFF
    }
}
