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
use compiler.sema.symbols_meta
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

    private static fun hasAutoReleaseByPrefix(_ syms: Span<u64>, prefixHash: u64, symCount: u32) -> bool {
        if prefixHash == 0 {
            return false
        }
        var h: u64 = prefixHash
        let word: u64 = 0x6573_6165_6C65_72
        for i in 0..7 {
            h = (h ^ ((word >> ((i as u64) *% 8)) & 0xFF)) *% 1_099_511_628_211
        }
        let r: u32 = SemaTable.lookup(syms, symbolCount: symCount, h)
        r != 0xFFFF_FFFF && SemaTable.symbolConsumesReceiver(syms, r) && SemaTable.symbolParameterCount(syms, r) == 1
    }

    private static fun isAutoReleased(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, owner: u32, _ state: Span<u32>) -> bool {
        OwnershipLinear.hasAutoReleaseByPrefix(syms, prefixHash: SemaTable.ownerPrefixHash(src, tokens, ownerToken: owner), symCount: state[2])
    }

    private static fun isLinearByPrefix(_ syms: Span<u64>, prefixHash: u64, symCount: u32) -> bool {
        if prefixHash == 0 || OwnershipLinear.hasAutoReleaseByPrefix(syms, prefixHash: prefixHash, symCount: symCount) {
            return false
        }
        let stride: usize = SemaMeta.symStride(syms)
        let slots: usize = syms.count / stride
        let lim: usize = slots <= 4096 ? slots : 4096
        for i in 0..lim {
            let b: usize = i *% stride
            if b +% 1 >= syms.count {
                break
            }
            let k: u64 = syms[b]
            if k != 0 && SemaTable.symbolIsLinearType(syms, i as u32) && ((k ^ 0x2E) *% 1_099_511_628_211) == prefixHash {
                return true
            }
        }
        false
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
            i +%= 1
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

    private static fun callReturnsLinear(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, exprNode: u32, _ state: Span<u32>) -> bool {
        if AstArena.nodeKind(ast, exprNode) != AstKind.call() {
            return false
        }
        let callee: u32 = AstArena.nodeA(ast, exprNode)
        let ck: u32 = AstArena.nodeKind(ast, callee)
        var s: u32 = 0xFFFF_FFFF
        if ck == AstKind.ident() {
            s = SemaTable.lookup(syms, symbolCount: state[2], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, callee)))
        }
        else if ck == AstKind.member() && AstArena.nodeKind(ast, AstArena.nodeA(ast, callee)) == AstKind.ident() {
            s = SemaTable.lookup(syms, symbolCount: state[2], SemaTable.qualHash(src, tokens, ownerToken: AstArena.nodeToken(ast, AstArena.nodeA(ast, callee)), nameToken: AstArena.nodeToken(ast, callee)))
        }
        if s == 0xFFFF_FFFF {
            return false
        }
        let rh: u64 = SemaTable.symbolReturnOwnerHash(syms, s)
        rh != 0 && OwnershipLinear.isLinearByPrefix(syms, prefixHash: rh, symCount: state[2])
    }

    /// Rejects any `return` statement inside a `defer` body (`SR-03`: control-flow escape out of `defer`).
    pub static fun rejectDeferReturn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        blk: u32, depth: u32, state: inout Span<u32>
    ) {
        if blk == 0 || depth > 16 {
            return
        }
        let k: u32 = AstArena.nodeKind(ast, blk)
        if k == AstKind.returnStatement() {
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, blk), code: OwnershipEnv.codeLinearLeak(), &state)
            return
        }
        if k == AstKind.block() {
            let off = AstArena.nodeA(ast, blk) as usize
            let cnt = AstArena.nodeB(ast, blk) as usize
            for i in 0..cnt {
                if off +% i < extra.count {
                    OwnershipLinear.rejectDeferReturn(src, tokens, ast, extra, blk: extra[off +% i], depth: depth +% 1, &state)
                }
            }
            return
        }
        if k == AstKind.ifStatement() {
            let pair = AstArena.nodeB(ast, blk) as usize
            if pair +% 1 < extra.count {
                OwnershipLinear.rejectDeferReturn(src, tokens, ast, extra, blk: extra[pair], depth: depth +% 1, &state)
                OwnershipLinear.rejectDeferReturn(src, tokens, ast, extra, blk: extra[pair +% 1], depth: depth +% 1, &state)
            }
        }
    }

    /// Rejects an expression statement that discards a newly-constructed or returned linear value (e.g. `L(v: 1)` or `make()`).
    pub static fun rejectDiscardedLinearExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        exprNode: u32, state: inout Span<u32>
    ) {
        if exprNode == 0 {
            return
        }
        let owner: u32 = OwnershipEnv.ownerToken(ast, typeNode: 0, initNode: exprNode)
        let isLin: bool = (owner != 0xFFFF_FFFF && OwnershipLinear.linearFlagFor(src, tokens, syms, owner: owner, state) != 0)
            || OwnershipLinear.callReturnsLinear(src, tokens, ast, syms, exprNode: exprNode, state)
        if isLin {
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, exprNode), code: OwnershipEnv.codeLinearLeak(), &state)
        }
    }

    private static fun validateStructInitLabels(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        ownerTok: u32, inOwner: bool, off: usize, argc: usize, state: inout Span<u32>
    ) {
        var seen: u64 = 0
        for i in 0..argc {
            if off +% i >= extra.count {
                break
            }
            let rawLbl: u32 = AstArena.nodeToken(ast, extra[off +% i])
            if rawLbl == 0 {
                continue
            }
            let fs: u32 = SemaTable.lookup(syms, symbolCount: state[2], SemaTable.qualHash(src, tokens, ownerToken: ownerTok, nameToken: rawLbl -% 1))
            let fFlags: u32 = fs != OwnershipEnv.notFound() ? SemaTable.symbolFlags(syms, fs) : 0
            if fs == OwnershipEnv.notFound() || (fFlags & 0x40) == 0 || (!inOwner && (fFlags & 8) != 0) {
                OwnershipEnv.failAt(src, tokens, tok: rawLbl -% 1, code: OwnershipEnv.codeStructInit(), &state)
                return
            }
            let bit: u64 = (1 as u64) << ((SemaTable.symbolParameterCount(syms, fs) & 63) as u64)
            if (seen & bit) != 0 {
                OwnershipEnv.failAt(src, tokens, tok: rawLbl -% 1, code: OwnershipEnv.codeStructInit(), &state)
                return
            }
            seen |= bit
        }
    }

    private static fun isOutputSpanNonScalarCtor(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, rawTok: u32) -> bool {
        let rt = rawTok as usize
        if rt +% 2 >= tokens.count || !AstArena.tokenMatches(src, tokens[rt], b"OutputSpan") {
            return false
        }
        let openOff: usize = tokenOffset(tokens[rt +% 1])
        if openOff >= src.count || src[openOff] != '<' {
            return false
        }
        let argSym: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: rawTok +% 2))
        argSym != OwnershipEnv.notFound() && SemaTable.symbolFlags(syms, argSym) == 0x20
    }

    private static fun hasMatchingCustomInit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        symCount: u32, ownerTok: u32, off: usize, argc: usize
    ) -> bool {
        if argc >= 16 {
            return false
        }
        let rawLbl0: u32 = (argc > 0 && off < extra.count) ? AstArena.nodeToken(ast, extra[off]) : 0
        let firstLbl: u32 = rawLbl0 > 0 ? (rawLbl0 -% 1) : 0xFFFF_FFFF
        SemaTable.lookup(syms, symbolCount: symCount, SemaTable.initMethodHash(src, tokens, ownerToken: ownerTok, pCount: argc as u32, firstLabelTok: firstLbl)) != OwnershipEnv.notFound()
    }

    private static fun isCollectionConvInit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        ownerTok: u32, off: usize, argc: usize
    ) -> bool {
        if argc != 1 || off >= extra.count || AstArena.nodeToken(ast, extra[off]) != 0 || (ownerTok as usize) >= tokens.count {
            return false
        }
        let t: u64 = tokens[ownerTok as usize]
        AstArena.tokenIsWord(src, t, 0x7961727241, len: 5) || AstArena.tokenIsWord(src, t, 0x676E69727453, len: 6)
    }

    private static fun isInsideOwner(_ src: Span<u8>, _ tokens: Span<u64>, isSelf: bool, ownerTok: u32, _ state: Span<u32>) -> bool {
        if isSelf { return true }
        state.count >= 4 && state[3] != OwnershipEnv.notFound()
            && SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: state[3]) == SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerTok)
    }

    private static fun checkMemberwiseArgs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        ss: u32, rawTok: u32, ownerTok: u32, isSelf: bool, node: u32, state: inout Span<u32>
    ) {
        let off = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        if OwnershipLinear.hasMatchingCustomInit(src, tokens, ast, extra, syms, symCount: state[2], ownerTok: ownerTok, off: off, argc: argc)
            || OwnershipLinear.isCollectionConvInit(src, tokens, ast, extra, ownerTok: ownerTok, off: off, argc: argc) {
            return
        }
        let fCount = SemaTable.symbolParameterCount(syms, ss) as usize
        let dCount = SemaTable.symbolStructDefaultFieldCount(syms, ss) as usize
        let minArgs: usize = dCount <= fCount ? (fCount -% dCount) : 0
        if argc < minArgs || argc > fCount {
            OwnershipEnv.failAt(src, tokens, tok: rawTok, code: OwnershipEnv.codeStructInit(), &state)
            return
        }
        let inOwner: bool = OwnershipLinear.isInsideOwner(src, tokens, isSelf: isSelf, ownerTok: ownerTok, state)
        OwnershipLinear.validateStructInitLabels(src, tokens, ast, extra, syms, ownerTok: ownerTok, inOwner: inOwner, off: off, argc: argc, &state)
    }

    /// Validates memberwise struct construction: rejects missing/extra fields, unknown labels, private fields from outside, and aggregate `OutputSpan<Struct>`.
    pub static fun validateStructInit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        node: u32, callee: u32, state: inout Span<u32>
    ) {
        let rawTok: u32 = AstArena.nodeToken(ast, callee)
        let isSelf: bool = (rawTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[rawTok as usize], 0x666C6553, len: 4)
        let ownerTok: u32 = (isSelf && state.count >= 4 && state[3] != OwnershipEnv.notFound()) ? state[3] : rawTok
        let ss: u32 = SemaTable.lookup(syms, symbolCount: state[2], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerTok))
        if ss == OwnershipEnv.notFound() || SemaTable.symbolFlags(syms, ss) != 0x20 {
            return
        }
        if OwnershipLinear.isOutputSpanNonScalarCtor(src, tokens, syms, symCount: state[2], rawTok: rawTok) {
            OwnershipEnv.failAt(src, tokens, tok: rawTok, code: OwnershipEnv.codeStructInit(), &state)
            return
        }
        OwnershipLinear.checkMemberwiseArgs(src, tokens, ast, extra, syms, ss: ss, rawTok: rawTok, ownerTok: ownerTok, isSelf: isSelf, node: node, &state)
    }

    private static fun isStackBufferIdent(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenMatches(src, tok, b"OutputRawSpan")
            || AstArena.tokenMatches(src, tok, b"OutputSpan")
            || AstArena.tokenMatches(src, tok, b"Span")
    }

    private static fun isStackCtorExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, expr: u32) -> bool {
        if expr == 0 || AstArena.nodeKind(ast, expr) != AstKind.call() { return false }
        let callee: u32 = AstArena.nodeA(ast, expr)
        let ct = AstArena.nodeToken(ast, callee) as usize
        if AstArena.nodeKind(ast, callee) != AstKind.ident() || ct >= tokens.count || !OwnershipLinear.isStackBufferIdent(src, tokens[ct]) { return false }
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

    /// Returns `true` iff `expr` evaluates to a stack-local buffer or a view derived from one (`.filled()` / subslice).
    pub static fun isStackBackedExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        expr: u32, _ names: Span<u64>, _ flags: Span<u32>, _ state: Span<u32>
    ) -> bool {
        if expr == 0 { return false }
        if OwnershipLinear.isStackCtorExpr(src, tokens, ast, extra, expr: expr) { return true }
        let k: u32 = AstArena.nodeKind(ast, expr)
        if k == AstKind.ident() {
            let idx: u32 = OwnershipEnv.find(src, tokens, tok: AstArena.nodeToken(ast, expr), names, state)
            return idx != OwnershipEnv.notFound() && (flags[idx as usize] & OwnershipEnv.stackLocalFlag()) != 0
        }
        let filledBase: u32 = OwnershipLinear.isFilledCall(src, tokens, ast, expr: expr)
        if filledBase != 0 {
            return OwnershipLinear.isStackBackedExpr(src, tokens, ast, extra, expr: filledBase, names, flags, state)
        }
        k == AstKind.sliceExpression()
            && OwnershipLinear.isStackBackedExpr(src, tokens, ast, extra, expr: AstArena.nodeA(ast, expr), names, flags, state)
    }

    /// Rejects returning a stack-backed `Span` / `OutputRawSpan.filled()` view from a function (stack UAR soundness).
    pub static fun rejectStackEscape(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        expr: u32, _ names: Span<u64>, _ flags: Span<u32>, state: inout Span<u32>
    ) {
        if OwnershipLinear.isStackBackedExpr(src, tokens, ast, extra, expr: expr, names, flags, state) {
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, expr), code: OwnershipEnv.codeLinearLeak(), &state)
        }
    }

    /// Checks whether a struct declaration violates linear-field or `local struct`-field rules:
    /// 1. Non-linear structs cannot contain `linear` fields (OPEN-06).
    /// 2. Non-`local` structs cannot contain `local struct` fields (escape soundness).
    pub static fun checkStructLinearFields(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        symbolCount: u32, structNode: u32
    ) -> u32 {
        let ownerTok: u32 = AstArena.nodeToken(ast, structNode)
        let ts: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerTok))
        let isLinear: bool = SemaTable.symbolIsLinearType(syms, ts)
        let isLocal: bool = SemaTable.symbolIsLocalType(syms, ts)
        if isLinear && isLocal {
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
            let badLinear: bool = !isLinear && OwnershipLinear.linearFlagFor(src, tokens, syms, owner: fOwner, state) != 0
            let fts: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: fOwner))
            let badLocal: bool = !isLocal && SemaTable.symbolIsLocalType(syms, fts)
            if badLinear || badLocal {
                OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, m), code: OwnershipEnv.codeLinearLeak(), &state)
            }
        }
        state[1]
    }

    /// Rejects any `enum` associated-value case carrying a `local struct` payload (gap #55).
    pub static fun checkEnumLocalPayloads(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        symbolCount: u32, enumNode: u32
    ) -> u32 {
        var state = Span<u32>(stack: 3)
        state[0] = 0
        state[1] = 0
        state[2] = symbolCount
        let mOff = AstArena.nodeA(ast, enumNode) as usize
        let mCnt = AstArena.nodeB(ast, enumNode) as usize
        for i in 0..mCnt {
            if mOff +% i >= extra.count {
                break
            }
            let m: u32 = extra[mOff +% i]
            if AstArena.nodeKind(ast, m) != AstKind.enumCase() || (AstArena.nodeAux(ast, m) & 1) == 0 {
                continue
            }
            let pTok: u32 = AstArena.nodeB(ast, m)
            if pTok == 0 || (pTok as usize) >= tokens.count {
                continue
            }
            let pts: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: pTok))
            if pts != 0xFFFF_FFFF && SemaTable.symbolIsLocalType(syms, pts) {
                OwnershipEnv.failAt(src, tokens, tok: pTok, code: OwnershipEnv.codeLinearLeak(), &state)
            }
        }
        state[1]
    }

    /// Rejects any function whose return type is a `local struct` (non-escaping value cannot escape via return).
    pub static fun checkLocalReturnEscape(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        symbolCount: u32, functionNode: u32
    ) -> u32 {
        if AstArena.nodeKind(ast, functionNode) != AstKind.funDeclaration() {
            return 0
        }
        let mOff = AstArena.nodeA(ast, functionNode) as usize
        if mOff +% 2 >= extra.count || extra[mOff +% 2] == 0 {
            return 0
        }
        let retTok: u32 = AstArena.nodeToken(ast, extra[mOff +% 2])
        let ts: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: retTok))
        SemaTable.symbolIsLocalType(syms, ts) ? 1 : 0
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
