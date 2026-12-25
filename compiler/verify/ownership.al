/// `al` ownership checker (Family 1 Slice P2c), matching Stage-0's rules for:
/// - immutability: assigning to a `let`, a by-value parameter, or a borrowing `self` (or through one of them), passing
///   one as `mut` / `inout`, or calling a `mutating` method on it;
/// - exclusivity: two `mut` / `inout` arguments, or a `mutating` receiver and a `mut` argument, rooted at one binding;
/// - use after `consume` / `move`, including a consume on one branch and a consume inside a loop of an outer binding.
///
/// Spans passed around: `names` / `flags` / `owners` (see `OwnershipEnv`) and `state`: `[0]` binding count,
/// `[1]` errors, `[2]` symbol count, `[3]` enclosing type token.
proven mod compiler.verify.ownership

use compiler.abi.wire
use compiler.ast.arena
use compiler.emit.llvm_ir_ty
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.ast_walk
use compiler.verify.ownership_env
use compiler.verify.ownership_linear

/// Walks one function body and counts ownership errors.
pub struct OwnershipCheck {
    private static fun isConsumeWord(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32) -> bool {
        if (tok as usize) >= tokens.count {
            return false
        }
        let t: u64 = tokens[tok as usize]
        AstArena.tokenIsWord(src, t, 0x65766F6D, len: 4) || AstArena.tokenIsWord(src, t, 0x656D75736E6F63, len: 7)
    }

    /// Reads identifier `node`: a consumed binding can't be used, and a lowercase name must be a local, a constant or a
    /// function (uppercase names are types and namespaces, resolved by their member).
    private static fun readIdent(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, node: u32, _ names: Span<u64>, _ flags: Span<u32>, state: inout Span<u32>) {
        if AstArena.nodeAux(ast, node) != 0 {
            return
        }
        let tok: u32 = AstArena.nodeToken(ast, node)
        if (tok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[tok as usize], 0x6C696E, len: 3) {
            return
        }
        let b: u32 = OwnershipEnv.find(src, tokens, tok: tok, names, state)
        if b != OwnershipEnv.notFound() {
            if (flags[b as usize] & OwnershipEnv.consumedFlag()) != 0 {
                OwnershipEnv.failAt(src, tokens, tok: tok, code: OwnershipEnv.codeConsumed(), &state)
            }
            return
        }
        if !OwnershipCheck.isGlobalName(src, tokens, syms, tok: tok, state) {
            OwnershipEnv.failAt(src, tokens, tok: tok, code: OwnershipEnv.codeUnbound(), &state)
        }
    }

    private static fun isBuiltinHint(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x796C656B696C, len: 6)
            || AstArena.tokenIsWord(src, tok, 0x796C656B696C6E75, len: 8)
            || AstArena.tokenIsWord(src, tok, 0x746365707865, len: 6)
            || AstArena.tokenIsWord(src, tok, 0x65726975716572, len: 7)
            || AstArena.tokenIsWord(src, tok, 0x7463656C666572, len: 7)
            || AstArena.tokenIsWord(src, tok, 0x747265737361, len: 6)
            || AstArena.tokenIsWord(src, tok, 0x6C696166, len: 4)
    }

    private static fun isGlobalName(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, tok: u32, _ state: Span<u32>) -> bool {
        if (tok as usize) >= tokens.count {
            return false
        }
        if OwnershipCheck.isBuiltinHint(src, tokens[tok as usize]) {
            return true
        }
        let off: usize = tokenOffset(tokens[tok as usize])
        if off < src.count && src[off] >= 65 && src[off] <= 90 {
            return true
        }
        if SemaTable.lookup(syms, symbolCount: state[2], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: tok)) != 0xFFFF_FFFF {
            return true
        }
        state[3] != 0xFFFF_FFFF && SemaTable.lookup(syms, symbolCount: state[2], SemaTable.qualHash(src, tokens, ownerToken: state[3], nameToken: tok)) != 0xFFFF_FFFF
    }

    /// `consume x` / `move x` (or partial linear field move `consume s.field`): reads operand, then ends root's lifetime.
    private static fun consumeOperand(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, node: u32,
        _ names: Span<u64>, flags: inout Span<u32>, _ owners: Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        let sub: u32 = AstArena.nodeA(ast, node)
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, sub, names, &flags, owners, &state, depth: depth +% 1)
        if !OwnershipCheck.isConsumeWord(src, tokens, tok: AstArena.nodeToken(ast, node)) {
            return
        }
        let root: u32 = OwnershipEnv.placeRoot(ast, sub)
        if root == 0 || AstArena.nodeKind(ast, root) != AstKind.ident() {
            return
        }
        let rootTok: u32 = AstArena.nodeToken(ast, root)
        let b: u32 = OwnershipEnv.find(src, tokens, tok: rootTok, names, state)
        OwnershipLinear.consume(src, tokens, b: b, tok: rootTok, &flags, &state)
    }

    /// Walks the two arms of a ternary as alternative paths (a consume on either one is a consume after it).
    private static fun walkTernary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, node: u32,
        _ names: Span<u64>, flags: inout Span<u32>, _ owners: Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, node), names, &flags, owners, &state, depth: depth +% 1)
        let pair = AstArena.nodeB(ast, node) as usize
        if pair +% 1 >= extra.count {
            return
        }
        let n = state[0] as usize
        var base = Span<u32>(stack: 256)
        var thenFlags = Span<u32>(stack: 256)
        OwnershipEnv.snapshot(flags, count: n, &base)
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, extra[pair], names, &flags, owners, &state, depth: depth +% 1)
        OwnershipEnv.snapshot(flags, count: n, &thenFlags)
        OwnershipEnv.restore(&flags, count: n, base)
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, extra[pair +% 1], names, &flags, owners, &state, depth: depth +% 1)
        OwnershipLinear.reportBranchMismatch(src, tokens, count: n, thenFlags, flags, &state)
        OwnershipEnv.mergeConsumed(&flags, count: n, thenFlags)
    }

    /// Walks `count` expression nodes listed at `extra[offset...]` (call arguments are unwrapped).
    private static fun walkList(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, offset: usize, count: usize,
        _ names: Span<u64>, flags: inout Span<u32>, _ owners: Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        for i in 0..count {
            if offset +% i >= extra.count {
                return
            }
            var e: u32 = extra[offset +% i]
            if AstArena.nodeKind(ast, e) == AstKind.callArgument() {
                e = AstArena.nodeA(ast, e)
            }
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, e, names, &flags, owners, &state, depth: depth +% 1)
        }
    }

    /// Walks expression `node`, checking reads and calls.
    pub static fun walkExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ node: u32,
        _ names: Span<u64>, flags: inout Span<u32>, _ owners: Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        if node == 0 || depth > 48 {
            return
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.ident() {
            OwnershipCheck.readIdent(src, tokens, ast, syms, node: node, names, flags, &state)
        } else if k == AstKind.call() {
            OwnershipCheck.walkCall(src, tokens, ast, extra, syms, node, names, &flags, owners, &state, depth: depth)
        } else if k == AstKind.tryExpression() {
            OwnershipCheck.consumeOperand(src, tokens, ast, extra, syms, node: node, names, &flags, owners, &state, depth: depth)
        } else if k == AstKind.ternary() {
            OwnershipCheck.walkTernary(src, tokens, ast, extra, syms, node: node, names, &flags, owners, &state, depth: depth)
        } else if k == AstKind.intLiteral() && AstArena.nodeAux(ast, node) == Wire.unsupportedExpressionAux() {
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, node), code: OwnershipEnv.codeUnsupported(), &state)
        } else if k == AstKind.structLiteral() {
            OwnershipCheck.walkList(src, tokens, ast, extra, syms, offset: AstArena.nodeA(ast, node) as usize, count: AstArena.nodeB(ast, node) as usize, names, &flags, owners, &state, depth: depth)
            OwnershipCheck.moveLinearArguments(src, tokens, ast, extra, node, names, &flags, &state)
        } else if k == AstKind.tupleLiteral() {
            OwnershipCheck.walkList(src, tokens, ast, extra, syms, offset: AstArena.nodeA(ast, node) as usize, count: AstArena.nodeAux(ast, node) as usize, names, &flags, owners, &state, depth: depth)
        } else {
            OwnershipCheck.walkChildren(src, tokens, ast, extra, syms, node, names, &flags, owners, &state, depth: depth)
        }
    }

    private static fun walkChildren(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ node: u32,
        _ names: Span<u64>, flags: inout Span<u32>, _ owners: Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        var kids = Span<u32>(stack: 16)
        let n: usize = AstExprWalk.directChildren(ast, extra, node: node, includeCallee: true, &kids)
        for i in 0..n {
            let child: u32 = kids[i]
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, child, names, &flags, owners, &state, depth: depth +% 1)
        }
    }

    /// Checks a written place `lhs` (`x = v`, `x.f = v`, `x[i] op= v`): its root must be a mutable, live binding.
    pub static fun writePlace(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lhs: u32, reinit: bool,
        _ names: Span<u64>, flags: inout Span<u32>, _ owners: Span<u32>, state: inout Span<u32>
    ) {
        let root: u32 = OwnershipEnv.placeRoot(ast, lhs)
        if root != lhs {
            OwnershipCheck.walkPlaceIndices(src, tokens, ast, extra, syms, lhs: lhs, names, &flags, owners, &state)
        }
        let b: u32 = root != 0 ? OwnershipEnv.find(src, tokens, tok: AstArena.nodeToken(ast, root), names, state) : OwnershipEnv.notFound()
        let rootTok: u32 = root != 0 ? AstArena.nodeToken(ast, root) : AstArena.nodeToken(ast, lhs)
        if b == OwnershipEnv.notFound() || (flags[b as usize] & OwnershipEnv.mutableFlag()) == 0 {
            OwnershipEnv.failAt(src, tokens, tok: rootTok, code: OwnershipEnv.codeImmutable(), &state)
            return
        }
        let consumed: bool = (flags[b as usize] & OwnershipEnv.consumedFlag()) != 0
        if reinit && root == lhs {
            OwnershipLinear.rejectOverwrite(src, tokens, b: b, tok: rootTok, flags, &state)
            flags[b as usize] = flags[b as usize] & ~OwnershipEnv.consumedFlag()
        } else if consumed {
            OwnershipEnv.failAt(src, tokens, tok: rootTok, code: OwnershipEnv.codeConsumed(), &state)
        }
    }

    private static fun walkPlaceIndices(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lhs: u32,
        _ names: Span<u64>, flags: inout Span<u32>, _ owners: Span<u32>, state: inout Span<u32>
    ) {
        var cur: u32 = lhs
        for AstArena.nodeKind(ast, cur) == AstKind.member() || AstArena.nodeKind(ast, cur) == AstKind.index() limit 16 {
            if AstArena.nodeKind(ast, cur) == AstKind.index() {
                OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeB(ast, cur), names, &flags, owners, &state, depth: 1)
            }
            cur = AstArena.nodeA(ast, cur)
        }
    }

    private static fun isSpanSemaType(_ fty: u32) -> bool {
        fty == 10 || fty == 11 || fty == 12 || (fty >= 21 && fty <= 24) || fty == 28 || fty == 29 || (fty >= 43 && fty <= 45)
    }

    private static fun isSpanMetaMember(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32) -> bool {
        if (tok as usize) >= tokens.count { return false }
        let t: u64 = tokens[tok as usize]
        AstArena.tokenMatches(src, t, b"count") || AstArena.tokenMatches(src, t, b"ptr")
            || AstArena.tokenMatches(src, t, b"rawPtr") || AstArena.tokenMatches(src, t, b"utf8")
            || AstArena.tokenMatches(src, t, b"isEmpty")
    }

    /// Resolves the method symbol of `x.method(...)` or chained `x.a.b.method(...)` via `SemaTable` field owner prefixes.
    private static fun receiverMethod(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, callee: u32, root: u32,
        _ names: Span<u64>, _ owners: Span<u32>, _ state: Span<u32>
    ) -> u32 {
        if root == 0 { return OwnershipEnv.notFound() }
        let b: u32 = OwnershipEnv.find(src, tokens, tok: AstArena.nodeToken(ast, root), names, state)
        if b == OwnershipEnv.notFound() || owners[b as usize] == 0xFFFF_FFFF { return OwnershipEnv.notFound() }
        var curPref: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: owners[b as usize])
        var chain = Span<u32>(stack: 8)
        var depth: usize = 0
        var cur: u32 = AstArena.nodeA(ast, callee)
        for cur != root && depth < 8 limit 8 {
            if AstArena.nodeKind(ast, cur) != AstKind.member() { return OwnershipEnv.notFound() }
            chain[depth] = AstArena.nodeToken(ast, cur)
            depth +%= 1
            cur = AstArena.nodeA(ast, cur)
        }
        if cur != root { return OwnershipEnv.notFound() }
        for step in 0..depth {
            let fSym: u32 = SemaTable.lookup(syms, symbolCount: state[2], SemaTable.qualHashFromPrefix(curPref, src, tokens, nameToken: chain[depth -% 1 -% step]))
            if fSym == 0xFFFF_FFFF { return OwnershipEnv.notFound() }
            curPref = SemaTable.symbolPackedWord(syms, fSym)
            if curPref == 0 { return OwnershipEnv.notFound() }
        }
        SemaTable.lookup(syms, symbolCount: state[2], SemaTable.qualHashFromPrefix(curPref, src, tokens, nameToken: AstArena.nodeToken(ast, callee)))
    }

    private static fun isMutatingMethod(_ syms: Span<u64>, _ s: u32) -> bool {
        s != OwnershipEnv.notFound() && SemaTable.symbolMutatesReceiver(syms, s)
    }

    /// A `consuming` method called on a binding or linear field place (`x.close()` / `s.f.close()`) ends the root's lifetime.
    private static fun consumeReceiverIfLinear(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, method: u32, root: u32,
        _ names: Span<u64>, flags: inout Span<u32>, state: inout Span<u32>
    ) {
        if method == OwnershipEnv.notFound() || !SemaTable.symbolConsumesReceiver(syms, method) {
            return
        }
        let b: u32 = OwnershipEnv.find(src, tokens, tok: AstArena.nodeToken(ast, root), names, state)
        if b != OwnershipEnv.notFound() && (flags[b as usize] & OwnershipLinear.linearFlag()) != 0 {
            OwnershipLinear.consume(src, tokens, b: b, tok: AstArena.nodeToken(ast, root), &flags, &state)
        }
    }

    /// Extracts the direct non-Span stored-field hash when `place` is `root.field`, returning `0` (whole-root conflict)
    /// for whole-root borrows, nested/indexed projections, or `Span`-typed fields (which may alias the same buffer!).
    private static fun directFieldHash(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32,
        place: u32, root: u32, ownerTok: u32
    ) -> u64 {
        if place == 0 || place == root || AstArena.nodeKind(ast, place) != AstKind.member() || AstArena.nodeA(ast, place) != root {
            return 0
        }
        let ftok: u32 = AstArena.nodeToken(ast, place)
        if ownerTok != 0xFFFF_FFFF {
            let fSym: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: ownerTok, nameToken: ftok))
            if fSym != 0xFFFF_FFFF && OwnershipCheck.isSpanSemaType(SemaTable.symbolReturnType(syms, fSym)) {
                return 0
            }
        }
        let fh: u64 = OwnershipEnv.nameHash(src, tokens, tok: ftok)
        fh != 0 ? fh : 1
    }

    private static fun conflictsExclusive(rootHash: u64, fieldHash: u64, _ roots: Span<u64>, count: usize) -> bool {
        // `roots` stores interleaved pairs `[rootHash_0, fieldHash_0, rootHash_1, fieldHash_1, ...]` (`count <= 16`)
        for i in 0..count {
            let p: usize = i *% 2
            if p +% 1 < roots.count && roots[p] == rootHash {
                if fieldHash == 0 || roots[p +% 1] == 0 || roots[p +% 1] == fieldHash {
                    return true
                }
            }
        }
        false
    }

    private static fun appendPair(_ h: u64, _ fh: u64, list: inout Span<u64>, rootCount: inout Span<u32>, slot: usize) {
        let n = rootCount[slot] as usize
        if n *% 2 +% 1 < list.count {
            list[n *% 2] = h
            list[n *% 2 +% 1] = fh
            rootCount[slot] = (n +% 1) as u32
        }
    }

    /// `roots[0 ..< 2*rootCount[0]]` holds interleaved `(rootHash, fieldHash)` exclusive accesses of the call
    /// (allowing provably disjoint non-Span stored fields `&p.a, &p.b` while rejecting `&p.a, &p.a`, `&p, &p.a`, and `&spanPair.a, &spanPair.b`);
    /// `readRoots[0 ..< 2*rootCount[1]]` holds interleaved `(rootHash, fieldHash)` pairs that no other operand may read.
    private static fun exclusiveAccess(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, place: u32,
        _ names: Span<u64>, _ flags: Span<u32>, _ owners: Span<u32>,
        roots: inout Span<u64>, readRoots: inout Span<u64>, rootCount: inout Span<u32>, state: inout Span<u32>
    ) {
        let root: u32 = OwnershipEnv.placeRoot(ast, place)
        if root == 0 { return }
        let b: u32 = OwnershipEnv.find(src, tokens, tok: AstArena.nodeToken(ast, root), names, state)
        if b == OwnershipEnv.notFound() || !OwnershipEnv.isWritable(flags[b as usize]) {
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, root), code: OwnershipEnv.codeImmutable(), &state)
            return
        }
        let h: u64 = names[b as usize]
        let fh: u64 = OwnershipCheck.directFieldHash(src, tokens, ast, syms, symCount: state[2], place: place, root: root, ownerTok: owners[b as usize])
        if OwnershipCheck.conflictsExclusive(rootHash: h, fieldHash: fh, roots, count: rootCount[0] as usize) {
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, root), code: OwnershipEnv.codeExclusive(), &state)
        }
        OwnershipCheck.appendPair(h, fh, &roots, &rootCount, slot: 0)
        if (flags[b as usize] & OwnershipEnv.spanFlag()) == 0 {
            OwnershipCheck.appendPair(h, fh, &readRoots, &rootCount, slot: 1)
        }
    }

    /// Returns `true` iff expression `node` reads a place conflicting with any `(rootHash, fieldHash)` in `roots[0 ..< 2*count]`.
    private static fun mentions(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, _ roots: Span<u64>, count: usize, depth: u32) -> bool {
        if node == 0 || depth > 32 { return false }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.ident() {
            return OwnershipCheck.conflictsExclusive(rootHash: OwnershipEnv.nameHash(src, tokens, tok: AstArena.nodeToken(ast, node)), fieldHash: 0, roots, count: count)
        }
        if k == AstKind.member() && AstArena.nodeKind(ast, AstArena.nodeA(ast, node)) == AstKind.ident() {
            if OwnershipCheck.isSpanMetaMember(src, tokens, tok: AstArena.nodeToken(ast, node)) { return false }
            let rHash: u64 = OwnershipEnv.nameHash(src, tokens, tok: AstArena.nodeToken(ast, AstArena.nodeA(ast, node)))
            let fh0: u64 = OwnershipEnv.nameHash(src, tokens, tok: AstArena.nodeToken(ast, node))
            return OwnershipCheck.conflictsExclusive(rootHash: rHash, fieldHash: fh0 != 0 ? fh0 : 1, roots, count: count)
        }
        var kids = Span<u32>(stack: 16)
        let n: usize = AstExprWalk.directChildren(ast, extra, node: node, includeCallee: true, &kids)
        for i in 0..n {
            if OwnershipCheck.mentions(src, tokens, ast, extra, kids[i], roots, count: count, depth: depth +% 1) { return true }
        }
        false
    }

    private static fun isMutArgument(_ ast: Span<u32>, _ arg: u32) -> bool {
        AstArena.nodeKind(ast, arg) == AstKind.callArgument() && (AstArena.nodeAux(ast, arg) & 1) != 0
    }

    /// Walks a call: the receiver of a `mutating` method and every `mut` / `inout` argument are exclusive accesses, and no
    /// other operand of the same call may read a conflicting binding or field under exclusive access.
    pub static fun walkCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ node: u32,
        _ names: Span<u64>, flags: inout Span<u32>, _ owners: Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        var roots = Span<u64>(stack: 32)
        var readRoots = Span<u64>(stack: 32)
        var rootCount = Span<u32>(stack: 2)
        rootCount[0] = 0
        rootCount[1] = 0
        let callee: u32 = AstArena.nodeA(ast, node)
        if AstArena.nodeKind(ast, callee) == AstKind.ident() {
            OwnershipCheck.readIdent(src, tokens, ast, syms, node: callee, names, flags, &state)
        }
        var readsReceiver = false
        var method: u32 = OwnershipEnv.notFound()
        var receiverRoot: u32 = 0
        if AstArena.nodeKind(ast, callee) == AstKind.member() {
            let recvNode: u32 = AstArena.nodeA(ast, callee)
            let root: u32 = OwnershipEnv.placeRoot(ast, recvNode)
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, recvNode, names, &flags, owners, &state, depth: depth +% 1)
            method = OwnershipCheck.receiverMethod(src, tokens, ast, syms, callee: callee, root: root, names, owners, state)
            receiverRoot = root
            if OwnershipCheck.isMutatingMethod(syms, method) {
                OwnershipCheck.exclusiveAccess(src, tokens, ast, syms, place: recvNode, names, flags, owners, &roots, &readRoots, &rootCount, &state)
            } else {
                readsReceiver = true
            }
        }
        let off = AstArena.nodeB(ast, node) as usize
        for i in 0..(AstArena.nodeAux(ast, node) as usize) {
            if off +% i >= extra.count {
                break
            }
            let arg: u32 = extra[off +% i]
            let v: u32 = AstArena.nodeKind(ast, arg) == AstKind.callArgument() ? AstArena.nodeA(ast, arg) : arg
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, v, names, &flags, owners, &state, depth: depth +% 1)
            if OwnershipCheck.isMutArgument(ast, arg) {
                OwnershipCheck.exclusiveAccess(src, tokens, ast, syms, place: v, names, flags, owners, &roots, &readRoots, &rootCount, &state)
            }
        }
        OwnershipCheck.rejectSharedReads(src, tokens, ast, extra, node, readsReceiver: readsReceiver, readRoots, count: rootCount[1] as usize, &state)
        OwnershipCheck.consumeReceiverIfLinear(src, tokens, ast, syms, method: method, root: receiverRoot, names, &flags, &state)
        if OwnershipCheck.isConstructorCall(src, tokens, ast, callee: callee) {
            OwnershipLinear.validateStructInit(src, tokens, ast, extra, syms, node: node, callee: callee, &state)
            OwnershipCheck.moveLinearArguments(src, tokens, ast, extra, node, names, &flags, &state)
        }
    }

    /// `Type(...)` (an uppercase callee) builds a value that takes ownership of its arguments.
    private static fun isConstructorCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32) -> bool {
        if AstArena.nodeKind(ast, callee) != AstKind.ident() {
            return false
        }
        let tok: u32 = AstArena.nodeToken(ast, callee)
        if (tok as usize) >= tokens.count {
            return false
        }
        let off: usize = tokenOffset(tokens[tok as usize])
        off < src.count && src[off] >= 65 && src[off] <= 90
    }

    /// Moves every linear binding passed directly as an argument (or field) of `node` into the new value.
    private static fun moveLinearArguments(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, _ names: Span<u64>, flags: inout Span<u32>, state: inout Span<u32>) {
        let isLiteral: bool = AstArena.nodeKind(ast, node) == AstKind.structLiteral()
        let off = (isLiteral ? AstArena.nodeA(ast, node) : AstArena.nodeB(ast, node)) as usize
        let cnt = (isLiteral ? AstArena.nodeB(ast, node) : AstArena.nodeAux(ast, node)) as usize
        for i in 0..cnt {
            if off +% i >= extra.count {
                return
            }
            let arg: u32 = extra[off +% i] & 0x7FFF_FFFF
            let v: u32 = AstArena.nodeKind(ast, arg) == AstKind.callArgument() ? AstArena.nodeA(ast, arg) : arg
            if !isLiteral || (extra[off +% i] & 0x8000_0000) == 0 {
                OwnershipLinear.moveIfExplicitLinear(src, tokens, ast, node: v, names, &flags, &state)
            }
        }
    }

    /// Rejects a borrowed receiver or a by-value argument that reads a binding under exclusive access in the same call.
    private static fun rejectSharedReads(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, readsReceiver: bool,
        _ roots: Span<u64>, count: usize, state: inout Span<u32>
    ) {
        if count == 0 {
            return
        }
        let callee: u32 = AstArena.nodeA(ast, node)
        if readsReceiver && OwnershipCheck.mentions(src, tokens, ast, extra, AstArena.nodeA(ast, callee), roots, count: count, depth: 0) {
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, callee), code: OwnershipEnv.codeExclusive(), &state)
        }
        let off = AstArena.nodeB(ast, node) as usize
        for i in 0..(AstArena.nodeAux(ast, node) as usize) {
            if off +% i >= extra.count {
                return
            }
            let arg: u32 = extra[off +% i]
            if !OwnershipCheck.isMutArgument(ast, arg) && OwnershipCheck.mentions(src, tokens, ast, extra, arg, roots, count: count, depth: 0) {
                OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, callee), code: OwnershipEnv.codeExclusive(), &state)
            }
        }
    }
}
