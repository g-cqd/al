/// Linear-value rules of the pure-`al` ownership checker (Family 1 Slice P2d), matching Stage-0:
/// - a binding of a `linear` type must be consumed exactly once before it goes out of scope (`consume x`, a
///   `consuming` method, `let y = x`, `return x`, or the function's tail value);
/// - passing it by value without `consume` only borrows it;
/// - a borrowed linear parameter can't be consumed; an owned one must be;
/// - every non-exiting branch must agree on whether it consumed it;
/// - assigning over it, or declaring a name that hides it, while it is still owned is an error.
proven mod compiler.verify.ownership_linear

use compiler.ast.arena
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.ownership_env

/// Linear bookkeeping over the `OwnershipEnv` tables.
pub struct OwnershipLinear {
    pub static fun linearFlag() -> u32 { 8 }

    pub static fun borrowedFlag() -> u32 { 16 }

    /// Returns the linear flag when type token `owner` names a `linear` struct that must be consumed explicitly, else `0`.
    /// A `Releasable` linear type (a zero-argument `release(move self)`) is released automatically at scope exit, as in
    /// Stage-0's auto-release, so it carries no obligation here.
    pub static fun linearFlagFor(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, owner: u32, _ state: Span<u32>) -> u32 {
        if owner == 0xFFFF_FFFF {
            return 0
        }
        let ts: u32 = SemaTable.lookup(syms, symbolCount: state[2], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: owner))
        if !SemaTable.symbolIsLinearType(syms, ts) {
            return 0
        }
        OwnershipLinear.isAutoReleased(src, tokens, syms, owner: owner, state) ? 0 : OwnershipLinear.linearFlag()
    }

    private static fun isAutoReleased(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, owner: u32, _ state: Span<u32>) -> bool {
        var h: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: owner)
        if h == 0 {
            return false
        }
        let word: u64 = 0x6573_6165_6C65_72
        for i in 0..7 {
            h = (h ^ ((word >> ((i as u64) *% 8)) & 0xFF)) *% 1_099_511_628_211
        }
        let r: u32 = SemaTable.lookup(syms, symbolCount: state[2], h)
        r != 0xFFFF_FFFF && SemaTable.symbolConsumesReceiver(syms, r) && SemaTable.symbolParameterCount(syms, r) == 1
    }

    /// Returns `true` iff binding flags `f` hold a linear value this scope still owns.
    pub static fun isOwnedLive(_ f: u32) -> bool {
        (f & OwnershipLinear.linearFlag()) != 0 && (f & OwnershipLinear.borrowedFlag()) == 0 && (f & OwnershipEnv.consumedFlag()) == 0
    }

    /// Consumes binding `b` (already checked as live by the read): a borrowed linear value can't be consumed.
    pub static fun consume(_ src: Span<u8>, _ tokens: Span<u64>, b: u32, tok: u32, flags: inout Span<u32>, state: inout Span<u32>) {
        if b == OwnershipEnv.notFound() || (b as usize) >= flags.count {
            return
        }
        if (flags[b as usize] & OwnershipLinear.borrowedFlag()) != 0 {
            OwnershipEnv.failAt(src, tokens, tok: tok, code: OwnershipEnv.codeLinearBorrowed(), &state)
        }
        flags[b as usize] = flags[b as usize] | OwnershipEnv.consumedFlag()
    }

    /// Consumes `node` when it is a plain identifier naming a linear binding (`let y = x`, `return x`, tail `x`).
    pub static fun moveIfLinear(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, _ names: Span<u64>, flags: inout Span<u32>, state: inout Span<u32>) {
        if node == 0 || AstArena.nodeKind(ast, node) != AstKind.ident() {
            return
        }
        let tok: u32 = AstArena.nodeToken(ast, node)
        let b: u32 = OwnershipEnv.find(src, tokens, tok: tok, names, state)
        if b != OwnershipEnv.notFound() && (flags[b as usize] & OwnershipLinear.linearFlag()) != 0 {
            OwnershipLinear.consume(src, tokens, b: b, tok: tok, &flags, &state)
        }
    }

    /// Reports every owned, unconsumed linear binding in `from ..< to` (they are about to go out of scope).
    pub static fun reportLeaks(_ src: Span<u8>, _ tokens: Span<u64>, from: usize, to: usize, _ flags: Span<u32>, state: inout Span<u32>) {
        let end: usize = to <= flags.count ? to : flags.count
        var i: usize = from
        for i < end limit flags.count {
            if OwnershipLinear.isOwnedLive(flags[i]) {
                OwnershipEnv.failAt(src, tokens, tok: OwnershipEnv.declToken(flags[i]), code: OwnershipEnv.codeLinearLeak(), &state)
            }
            i = i +% 1
        }
    }

    /// Reports linear bindings below `count` whose consumed state differs between two branch outcomes.
    pub static fun reportBranchMismatch(_ src: Span<u8>, _ tokens: Span<u64>, count: usize, _ a: Span<u32>, _ b: Span<u32>, state: inout Span<u32>) {
        let n: usize = count <= a.count && count <= b.count ? count : 0
        for i in 0..n {
            let isLinear: bool = (a[i] & OwnershipLinear.linearFlag()) != 0
            if isLinear && ((a[i] ^ b[i]) & OwnershipEnv.consumedFlag()) != 0 {
                OwnershipEnv.failAt(src, tokens, tok: OwnershipEnv.declToken(a[i]), code: OwnershipEnv.codeLinearBranches(), &state)
            }
        }
    }

    /// Rejects a declaration of `tok` that would hide a still-owned linear binding.
    pub static fun rejectShadowing(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32, _ names: Span<u64>, _ flags: Span<u32>, state: inout Span<u32>) {
        let b: u32 = OwnershipEnv.find(src, tokens, tok: tok, names, state)
        if b != OwnershipEnv.notFound() && OwnershipLinear.isOwnedLive(flags[b as usize]) {
            OwnershipEnv.failAt(src, tokens, tok: tok, code: OwnershipEnv.codeLinearShadow(), &state)
        }
    }

    /// Rejects `x = v` while the linear `x` still owns a value (it would be dropped without being consumed).
    pub static fun rejectOverwrite(_ src: Span<u8>, _ tokens: Span<u64>, b: u32, tok: u32, _ flags: Span<u32>, state: inout Span<u32>) {
        if b != OwnershipEnv.notFound() && OwnershipLinear.isOwnedLive(flags[b as usize]) {
            OwnershipEnv.failAt(src, tokens, tok: tok, code: OwnershipEnv.codeLinearOverwrite(), &state)
        }
    }

    /// Rejects an expression statement that discards a newly-constructed linear value (e.g. `L(v: 1)`).
    pub static fun rejectDiscardedLinearExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        exprNode: u32, state: inout Span<u32>
    ) {
        if exprNode == 0 {
            return
        }
        let owner: u32 = OwnershipEnv.ownerToken(ast, typeNode: 0, initNode: exprNode)
        if owner != 0xFFFF_FFFF && OwnershipLinear.linearFlagFor(src, tokens, syms, owner: owner, state) != 0 {
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, exprNode), code: OwnershipEnv.codeLinearLeak(), &state)
        }
    }

    /// Checks a non-linear struct declaration: storing a linear field inside a copyable struct is forbidden
    /// (OPEN-06) because dropping or copying the enclosing struct would silently drop or duplicate the linear field!
    pub static fun checkStructLinearFields(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        symbolCount: u32, structNode: u32
    ) -> u32 {
        let ownerTok: u32 = AstArena.nodeToken(ast, structNode)
        let ts: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerTok))
        if SemaTable.symbolIsLinearType(syms, ts) {
            return 0
        }
        var state = Span<u32>(stack: 3)
        state[0] = 0
        state[1] = 0
        state[2] = symbolCount
        let mOff = AstArena.nodeA(ast, structNode) as usize
        let mCnt = AstArena.nodeB(ast, structNode) as usize
        for i in 0..mCnt {
            if mOff +% i >= extra.count {
                break
            }
            let m: u32 = extra[mOff +% i]
            if AstArena.nodeKind(ast, m) != AstKind.fieldDeclaration() {
                continue
            }
            let typeNode: u32 = AstArena.nodeA(ast, m)
            if typeNode == 0 {
                continue
            }
            let fOwner: u32 = AstArena.nodeToken(ast, typeNode)
            if OwnershipLinear.linearFlagFor(src, tokens, syms, owner: fOwner, state) != 0 {
                OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, m), code: OwnershipEnv.codeLinearLeak(), &state)
            }
        }
        state[1]
    }
}

test "OwnershipLinear accepts empty non-linear struct with zero linear fields" {
    let src: Span<u8> = "Point"
    var toks = Span<u64>(stack: 2)
    toks[0] = ((25 as u64) << 56) | ((5 as u64) << 32) | 0
    var ast = Span<u32>(stack: 16)
    var extra = Span<u32>(stack: 4)
    var syms = Span<u64>(stack: 8)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    let sn: u32 = AstArena.alloc(&ast, &st, kind: AstKind.structDeclaration(), aux: 0, tok: 0, a: 0, b: 0)
    expect(OwnershipLinear.checkStructLinearFields(src, toks, ast, extra, syms, symbolCount: 0, structNode: sn) == 0)
}
