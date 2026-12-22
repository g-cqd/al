/// Pure-`al` ownership checker (Family 1 Slice P2c), matching Stage-0's rules for:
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
        if AstArena.nodeAux(ast, node) != 0 { return }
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

    private static fun hasFirstOperand(_ k: u32) -> bool {
        k == AstKind.unary() || k == AstKind.binary() || k == AstKind.member() || k == AstKind.index() || k == AstKind.castExpression()
    }

    private static fun hasSecondOperand(_ k: u32) -> bool {
        k == AstKind.binary() || k == AstKind.index()
    }

    private static fun hasOperandList(_ k: u32) -> bool {
        k == AstKind.call() || k == AstKind.ternary() || k == AstKind.structLiteral()
    }

    private static fun walkChildren(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ node: u32,
        _ names: Span<u64>, flags: inout Span<u32>, _ owners: Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        let k: u32 = AstArena.nodeKind(ast, node)
        if OwnershipCheck.hasFirstOperand(k) || k == AstKind.sliceExpression() {
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, node), names, &flags, owners, &state, depth: depth +% 1)
        }
        if OwnershipCheck.hasSecondOperand(k) {
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeB(ast, node), names, &flags, owners, &state, depth: depth +% 1)
        }
        if k == AstKind.sliceExpression() {
            OwnershipCheck.walkList(src, tokens, ast, extra, syms, offset: AstArena.nodeB(ast, node) as usize, count: 2, names, &flags, owners, &state, depth: depth)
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

    /// Returns the method symbol of `x.method(...)` when `x` is a binding of a known type, else `notFound()`.
    private static fun receiverMethod(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, callee: u32, root: u32,
        _ names: Span<u64>, _ owners: Span<u32>, _ state: Span<u32>
    ) -> u32 {
        if root == 0 || AstArena.nodeA(ast, callee) != root {
            return OwnershipEnv.notFound()
        }
        let b: u32 = OwnershipEnv.find(src, tokens, tok: AstArena.nodeToken(ast, root), names, state)
        if b == OwnershipEnv.notFound() || owners[b as usize] == 0xFFFF_FFFF {
            return OwnershipEnv.notFound()
        }
        SemaTable.lookup(syms, symbolCount: state[2], SemaTable.qualHash(src, tokens, ownerToken: owners[b as usize], nameToken: AstArena.nodeToken(ast, callee)))
    }

    private static fun isMutatingMethod(_ syms: Span<u64>, _ s: u32) -> bool {
        s != OwnershipEnv.notFound() && SemaTable.symbolParameterCount(syms, s) > 0 && LlvmTy.fromSema(SemaTable.symbolParameterType(syms, s, 0)).id == 6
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

    /// `roots[0 ..< rootCount[0]]` are all exclusive roots of the call; `rootCount[1]` counts how many leading entries of
    /// `readRoots` are non-span roots that no other operand may read. A `mutating` receiver is exclusive of other exclusive
    /// accesses only: its by-value arguments are evaluated before the call (`self.absorb(self.pending)`, as in Stage-0).
    private static fun exclusiveAccess(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, root: u32, _ names: Span<u64>, _ flags: Span<u32>,
        roots: inout Span<u64>, readRoots: inout Span<u64>, rootCount: inout Span<u32>, state: inout Span<u32>, exclusiveOfReads: bool
    ) {
        let b: u32 = OwnershipEnv.find(src, tokens, tok: AstArena.nodeToken(ast, root), names, state)
        if b == OwnershipEnv.notFound() || !OwnershipEnv.isWritable(flags[b as usize]) {
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, root), code: OwnershipEnv.codeImmutable(), &state)
            return
        }
        let h: u64 = names[b as usize]
        if OwnershipCheck.isRoot(h, roots, count: rootCount[0] as usize) {
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, root), code: OwnershipEnv.codeExclusive(), &state)
        }
        OwnershipCheck.appendRoot(h, &roots, &rootCount, slot: 0)
        if exclusiveOfReads && (flags[b as usize] & OwnershipEnv.spanFlag()) == 0 {
            OwnershipCheck.appendRoot(h, &readRoots, &rootCount, slot: 1)
        }
    }

    private static fun appendRoot(_ h: u64, list: inout Span<u64>, rootCount: inout Span<u32>, slot: usize) {
        let n = rootCount[slot] as usize
        if n >= list.count {
            return
        }
        list[n] = h
        rootCount[slot] = (n +% 1) as u32
    }

    /// Returns `true` iff expression `node` reads a binding whose hash is one of the first `count` `roots`.
    private static fun mentions(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, _ roots: Span<u64>, count: usize, depth: u32) -> bool {
        if node == 0 || depth > 32 {
            return false
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.ident() {
            return OwnershipCheck.isRoot(OwnershipEnv.nameHash(src, tokens, tok: AstArena.nodeToken(ast, node)), roots, count: count)
        }
        if OwnershipCheck.hasOperandList(k) {
            return OwnershipCheck.mentionsList(src, tokens, ast, extra, node, roots, count: count, depth: depth)
        }
        let a: bool = (OwnershipCheck.hasFirstOperand(k) || k == AstKind.tryExpression() || k == AstKind.callArgument()) && OwnershipCheck.mentions(src, tokens, ast, extra, AstArena.nodeA(ast, node), roots, count: count, depth: depth +% 1)
        a || (OwnershipCheck.hasSecondOperand(k) && OwnershipCheck.mentions(src, tokens, ast, extra, AstArena.nodeB(ast, node), roots, count: count, depth: depth +% 1))
    }

    private static fun isRoot(_ h: u64, _ roots: Span<u64>, count: usize) -> bool {
        for i in 0..count {
            if i < roots.count && roots[i] == h {
                return true
            }
        }
        false
    }

    private static fun mentionsList(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, _ roots: Span<u64>, count: usize, depth: u32) -> bool {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.call() && OwnershipCheck.mentions(src, tokens, ast, extra, AstArena.nodeA(ast, node), roots, count: count, depth: depth +% 1) {
            return true
        }
        if k == AstKind.ternary() && OwnershipCheck.mentions(src, tokens, ast, extra, AstArena.nodeA(ast, node), roots, count: count, depth: depth +% 1) {
            return true
        }
        let off = (k == AstKind.structLiteral() ? AstArena.nodeA(ast, node) : AstArena.nodeB(ast, node)) as usize
        let n: usize = k == AstKind.ternary() ? 2 : ((k == AstKind.structLiteral() ? AstArena.nodeB(ast, node) : AstArena.nodeAux(ast, node)) as usize)
        for i in 0..n {
            if off +% i < extra.count && OwnershipCheck.mentions(src, tokens, ast, extra, extra[off +% i] & 0x7FFF_FFFF, roots, count: count, depth: depth +% 1) {
                return true
            }
        }
        false
    }

    private static fun isMutArgument(_ ast: Span<u32>, _ arg: u32) -> bool {
        AstArena.nodeKind(ast, arg) == AstKind.callArgument() && (AstArena.nodeAux(ast, arg) & 1) != 0
    }

    /// Walks a call: the receiver of a `mutating` method and every `mut` / `inout` argument are exclusive accesses, and no
    /// other operand of the same call may read a binding under exclusive access (matches Stage-0).
    pub static fun walkCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ node: u32,
        _ names: Span<u64>, flags: inout Span<u32>, _ owners: Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        var roots = Span<u64>(stack: 16)
        var readRoots = Span<u64>(stack: 16)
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
            let root: u32 = OwnershipEnv.placeRoot(ast, AstArena.nodeA(ast, callee))
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, callee), names, &flags, owners, &state, depth: depth +% 1)
            method = OwnershipCheck.receiverMethod(src, tokens, ast, syms, callee: callee, root: root, names, owners, state)
            receiverRoot = root
            if OwnershipCheck.isMutatingMethod(syms, method) {
                OwnershipCheck.exclusiveAccess(src, tokens, ast, root: root, names, flags, &roots, &readRoots, &rootCount, &state, exclusiveOfReads: false)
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
            let root: u32 = OwnershipEnv.placeRoot(ast, v)
            if OwnershipCheck.isMutArgument(ast, arg) && root != 0 {
                OwnershipCheck.exclusiveAccess(src, tokens, ast, root: root, names, flags, &roots, &readRoots, &rootCount, &state, exclusiveOfReads: true)
            }
        }
        OwnershipCheck.rejectSharedReads(src, tokens, ast, extra, node, readsReceiver: readsReceiver, readRoots, count: rootCount[1] as usize, &state)
        OwnershipCheck.consumeReceiverIfLinear(src, tokens, ast, syms, method: method, root: receiverRoot, names, &flags, &state)
        if OwnershipCheck.isConstructorCall(src, tokens, ast, callee: callee) {
            OwnershipCheck.validateStructInit(src, tokens, ast, extra, syms, node: node, callee: callee, &state)
            OwnershipCheck.moveLinearArguments(src, tokens, ast, extra, node, names, &flags, &state)
        }
    }

    /// Validates every labeled argument of a memberwise struct constructor against declared fields (no unknown or duplicate labels).
    private static fun validateStructInitLabels(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, ownerTok: u32, off: usize, argc: usize, state: inout Span<u32>) {
        var seen: u64 = 0
        for i in 0..argc {
            if off +% i >= extra.count { break }
            let rawLbl: u32 = AstArena.nodeToken(ast, extra[off +% i])
            if rawLbl == 0 { continue }
            let fs: u32 = SemaTable.lookup(syms, symbolCount: state[2], SemaTable.qualHash(src, tokens, ownerToken: ownerTok, nameToken: rawLbl -% 1))
            if fs == OwnershipEnv.notFound() || (SemaTable.symbolFlags(syms, fs) & 0x40) == 0 {
                OwnershipEnv.failAt(src, tokens, tok: rawLbl -% 1, code: OwnershipEnv.codeStructInit(), &state)
                return
            }
            let bit: u64 = (1 as u64) << ((SemaTable.symbolParameterCount(syms, fs) & 63) as u64)
            if (seen & bit) != 0 {
                OwnershipEnv.failAt(src, tokens, tok: rawLbl -% 1, code: OwnershipEnv.codeStructInit(), &state)
                return
            }
            seen = seen | bit
        }
    }

    private static fun hasMatchingCustomInit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symCount: u32, ownerTok: u32, off: usize, argc: usize) -> bool {
        if argc >= 16 { return false }
        let rawLbl0: u32 = (argc > 0 && off < extra.count) ? AstArena.nodeToken(ast, extra[off]) : 0
        let firstLbl: u32 = rawLbl0 > 0 ? (rawLbl0 -% 1) : 0xFFFF_FFFF
        SemaTable.lookup(syms, symbolCount: symCount, SemaTable.initMethodHash(src, tokens, ownerToken: ownerTok, pCount: argc as u32, firstLabelTok: firstLbl)) != OwnershipEnv.notFound()
    }

    private static fun isCollectionConvInit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, ownerTok: u32, off: usize, argc: usize) -> bool {
        if argc != 1 || off >= extra.count || AstArena.nodeToken(ast, extra[off]) != 0 || (ownerTok as usize) >= tokens.count { return false }
        let t: u64 = tokens[ownerTok as usize]
        AstArena.tokenIsWord(src, t, 0x7961727241, len: 5) || AstArena.tokenIsWord(src, t, 0x676E69727453, len: 6)
    }

    /// Validates memberwise struct construction: rejects missing/extra fields, unknown labels, and duplicate field labels.
    private static fun validateStructInit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, node: u32, callee: u32, state: inout Span<u32>) {
        let rawTok: u32 = AstArena.nodeToken(ast, callee)
        let isSelf: bool = (rawTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[rawTok as usize], 0x666C6553, len: 4)
        let ownerTok: u32 = (isSelf && state.count >= 4 && state[3] != OwnershipEnv.notFound()) ? state[3] : rawTok
        let ss: u32 = SemaTable.lookup(syms, symbolCount: state[2], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerTok))
        if ss == OwnershipEnv.notFound() || SemaTable.symbolFlags(syms, ss) != 0x20 { return }
        let off = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        if OwnershipCheck.hasMatchingCustomInit(src, tokens, ast, extra, syms, symCount: state[2], ownerTok: ownerTok, off: off, argc: argc)
            || OwnershipCheck.isCollectionConvInit(src, tokens, ast, extra, ownerTok: ownerTok, off: off, argc: argc)
        { return }
        let fCount = SemaTable.symbolParameterCount(syms, ss) as usize
        let dCount = SemaTable.symbolStructDefaultFieldCount(syms, ss) as usize
        let minArgs: usize = dCount <= fCount ? (fCount -% dCount) : 0
        if argc < minArgs || argc > fCount {
            OwnershipEnv.failAt(src, tokens, tok: rawTok, code: OwnershipEnv.codeStructInit(), &state)
            return
        }
        OwnershipCheck.validateStructInitLabels(src, tokens, ast, extra, syms, ownerTok: ownerTok, off: off, argc: argc, &state)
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
                OwnershipLinear.moveIfLinear(src, tokens, ast, node: v, names, &flags, &state)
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
