// style:disable:file lint file_length -- multiline formatted
/// Pure-`al` ownership checker (Family 1 Slice P2c), matching Stage-0's rules for:
/// - immutability: assigning to a `let`, a by-value parameter, or a borrowing `self` (or through one of them), passing
///   one as `mut` / `inout`, or calling a `mutating` method on it;
/// - exclusivity: two `mut` / `inout` arguments, or a `mutating` receiver and a `mut` argument, rooted at one binding;
/// - use after `consume` / `move`, including a consume on one branch and a consume inside a loop of an outer binding.
///
/// Spans passed around: `names` / `flags` / `owners` (see `OwnershipEnv`) and `state`: `[0]` binding count,
/// `[1]` errors, `[2]` symbol count, `[3]` enclosing type token.
mod bootstrap.verify.ownership

use bootstrap.abi.wire
use bootstrap.ast.arena
use bootstrap.emit.llvm_ir_ty
use bootstrap.parser.cursor
use bootstrap.sema.symbols
use bootstrap.verify.ownership_env
use bootstrap.verify.ownership_linear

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
        if AstArena.nodeAux(ast, node) == 1 {
            return
        }
        let tok: u32 = AstArena.nodeToken(ast, node)
        if (tok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[tok as usize], 0x6C696E, len: 3) {
            return
        }
        let b: u32 = OwnershipEnv.find(src, tokens, tok: tok, names, state)
        if b != OwnershipEnv.notFound() {
            if (flags[b as usize] & OwnershipEnv.consumedFlag()) != 0 {
                OwnershipEnv.failAt(src, tokens, tok: tok, code: OwnershipEnv.codeConsumed(), inout state)
            }
            return
        }
        if !OwnershipCheck.isGlobalName(src, tokens, syms, tok: tok, state) {
            OwnershipEnv.failAt(src, tokens, tok: tok, code: OwnershipEnv.codeUnbound(), inout state)
        }
    }

    private static fun isGlobalName(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, tok: u32, _ state: Span<u32>) -> bool {
        if (tok as usize) >= tokens.count {
            return false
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
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, sub, names, inout flags, owners, inout state, depth: depth +% 1)
        if !OwnershipCheck.isConsumeWord(src, tokens, tok: AstArena.nodeToken(ast, node)) {
            return
        }
        let root: u32 = OwnershipEnv.placeRoot(ast, sub)
        if root == 0 || AstArena.nodeKind(ast, root) != AstKind.ident() {
            return
        }
        let rootTok: u32 = AstArena.nodeToken(ast, root)
        let b: u32 = OwnershipEnv.find(src, tokens, tok: rootTok, names, state)
        OwnershipLinear.consume(src, tokens, b: b, tok: rootTok, inout flags, inout state)
    }

    /// Walks the two arms of a ternary as alternative paths (a consume on either one is a consume after it).
    private static fun walkTernary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, node: u32,
        _ names: Span<u64>, flags: inout Span<u32>, _ owners: Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, node), names, inout flags, owners, inout state, depth: depth +% 1)
        let pair: usize = AstArena.nodeB(ast, node) as usize
        if pair +% 1 >= extra.count {
            return
        }
        let n: usize = state[0] as usize
        var base: Span<u32> = Span<u32>(stack: 256)
        var thenFlags: Span<u32> = Span<u32>(stack: 256)
        OwnershipEnv.snapshot(flags, count: n, inout base)
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, extra[pair], names, inout flags, owners, inout state, depth: depth +% 1)
        OwnershipEnv.snapshot(flags, count: n, inout thenFlags)
        OwnershipEnv.restore(inout flags, count: n, base)
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, extra[pair +% 1], names, inout flags, owners, inout state, depth: depth +% 1)
        OwnershipLinear.reportBranchMismatch(src, tokens, count: n, thenFlags, flags, inout state)
        OwnershipEnv.mergeConsumed(inout flags, count: n, thenFlags)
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
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, e, names, inout flags, owners, inout state, depth: depth +% 1)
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
            OwnershipCheck.readIdent(src, tokens, ast, syms, node: node, names, flags, inout state)
        } else if k == AstKind.call() {
            OwnershipCheck.walkCall(src, tokens, ast, extra, syms, node, names, inout flags, owners, inout state, depth: depth)
        } else if k == AstKind.tryExpression() {
            OwnershipCheck.consumeOperand(src, tokens, ast, extra, syms, node: node, names, inout flags, owners, inout state, depth: depth)
        } else if k == AstKind.ternary() {
            OwnershipCheck.walkTernary(src, tokens, ast, extra, syms, node: node, names, inout flags, owners, inout state, depth: depth)
        } else if k == AstKind.intLiteral() && AstArena.nodeAux(ast, node) == Wire.unsupportedExpressionAux() {
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, node), code: OwnershipEnv.codeUnsupported(), inout state)
        } else if k == AstKind.structLiteral() {
            OwnershipCheck.walkList(src, tokens, ast, extra, syms, offset: AstArena.nodeA(ast, node) as usize, count: AstArena.nodeAux(ast, node) as usize, names, inout flags, owners, inout state, depth: depth)
            OwnershipCheck.moveLinearArguments(src, tokens, ast, extra, node, names, inout flags, inout state)
        } else if k == AstKind.tupleLiteral() {
            OwnershipCheck.walkList(src, tokens, ast, extra, syms, offset: AstArena.nodeA(ast, node) as usize, count: AstArena.nodeAux(ast, node) as usize, names, inout flags, owners, inout state, depth: depth)
        } else {
            OwnershipCheck.walkChildren(src, tokens, ast, extra, syms, node, names, inout flags, owners, inout state, depth: depth)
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
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, node), names, inout flags, owners, inout state, depth: depth +% 1)
        }
        if OwnershipCheck.hasSecondOperand(k) {
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeB(ast, node), names, inout flags, owners, inout state, depth: depth +% 1)
        }
        if k == AstKind.sliceExpression() {
            OwnershipCheck.walkList(src, tokens, ast, extra, syms, offset: AstArena.nodeB(ast, node) as usize, count: 2, names, inout flags, owners, inout state, depth: depth)
        }
    }

    /// Checks a written place `lhs` (`x = v`, `x.f = v`, `x[i] op= v`): its root must be a mutable, live binding.
    pub static fun writePlace(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lhs: u32, reinit: bool,
        _ names: Span<u64>, flags: inout Span<u32>, _ owners: Span<u32>, state: inout Span<u32>
    ) {
        let root: u32 = OwnershipEnv.placeRoot(ast, lhs)
        if root != lhs {
            OwnershipCheck.walkPlaceIndices(src, tokens, ast, extra, syms, lhs: lhs, names, inout flags, owners, inout state)
        }
        let b: u32 = root != 0 ? OwnershipEnv.find(src, tokens, tok: AstArena.nodeToken(ast, root), names, state) : OwnershipEnv.notFound()
        let rootTok: u32 = root != 0 ? AstArena.nodeToken(ast, root) : AstArena.nodeToken(ast, lhs)
        if b == OwnershipEnv.notFound() || (flags[b as usize] & OwnershipEnv.mutableFlag()) == 0 {
            OwnershipEnv.failAt(src, tokens, tok: rootTok, code: OwnershipEnv.codeImmutable(), inout state)
            return
        }
        let consumed: bool = (flags[b as usize] & OwnershipEnv.consumedFlag()) != 0
        if reinit && root == lhs {
            OwnershipLinear.rejectOverwrite(src, tokens, b: b, tok: rootTok, flags, inout state)
            flags[b as usize] = flags[b as usize] & ~OwnershipEnv.consumedFlag()
        } else if consumed {
            OwnershipEnv.failAt(src, tokens, tok: rootTok, code: OwnershipEnv.codeConsumed(), inout state)
        }
    }

    private static fun walkPlaceIndices(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lhs: u32,
        _ names: Span<u64>, flags: inout Span<u32>, _ owners: Span<u32>, state: inout Span<u32>
    ) {
        var cur: u32 = lhs
        for AstArena.nodeKind(ast, cur) == AstKind.member() || AstArena.nodeKind(ast, cur) == AstKind.index() limit 16 {
            if AstArena.nodeKind(ast, cur) == AstKind.index() {
                OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeB(ast, cur), names, inout flags, owners, inout state, depth: 1)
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
            OwnershipLinear.consume(src, tokens, b: b, tok: AstArena.nodeToken(ast, root), inout flags, inout state)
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
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, root), code: OwnershipEnv.codeImmutable(), inout state)
            return
        }
        let h: u64 = names[b as usize]
        if OwnershipCheck.isRoot(h, roots, count: rootCount[0] as usize) {
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, root), code: OwnershipEnv.codeExclusive(), inout state)
        }
        OwnershipCheck.appendRoot(h, inout roots, inout rootCount, slot: 0)
        if exclusiveOfReads && (flags[b as usize] & OwnershipEnv.spanFlag()) == 0 {
            OwnershipCheck.appendRoot(h, inout readRoots, inout rootCount, slot: 1)
        }
    }

    private static fun appendRoot(_ h: u64, list: inout Span<u64>, rootCount: inout Span<u32>, slot: usize) {
        let n: usize = rootCount[slot] as usize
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
        let off: usize = (k == AstKind.structLiteral() ? AstArena.nodeA(ast, node) : AstArena.nodeB(ast, node)) as usize
        let n: usize = k == AstKind.ternary() ? 2 : (AstArena.nodeAux(ast, node) as usize)
        for i in 0..n {
            if off +% i < extra.count && OwnershipCheck.mentions(src, tokens, ast, extra, extra[off +% i], roots, count: count, depth: depth +% 1) {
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
        var roots: Span<u64> = Span<u64>(stack: 16)
        var readRoots: Span<u64> = Span<u64>(stack: 16)
        var rootCount: Span<u32> = Span<u32>(stack: 2)
        rootCount[0] = 0
        rootCount[1] = 0
        let callee: u32 = AstArena.nodeA(ast, node)
        if AstArena.nodeKind(ast, callee) == AstKind.ident() {
            OwnershipCheck.readIdent(src, tokens, ast, syms, node: callee, names, flags, inout state)
        }
        var readsReceiver: bool = false
        var method: u32 = OwnershipEnv.notFound()
        var receiverRoot: u32 = 0
        if AstArena.nodeKind(ast, callee) == AstKind.member() {
            let root: u32 = OwnershipEnv.placeRoot(ast, AstArena.nodeA(ast, callee))
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, callee), names, inout flags, owners, inout state, depth: depth +% 1)
            method = OwnershipCheck.receiverMethod(src, tokens, ast, syms, callee: callee, root: root, names, owners, state)
            receiverRoot = root
            if OwnershipCheck.isMutatingMethod(syms, method) {
                OwnershipCheck.exclusiveAccess(src, tokens, ast, root: root, names, flags, inout roots, inout readRoots, inout rootCount, inout state, exclusiveOfReads: false)
            } else {
                readsReceiver = true
            }
        }
        let off: usize = AstArena.nodeB(ast, node) as usize
        for i in 0..(AstArena.nodeAux(ast, node) as usize) {
            if off +% i >= extra.count {
                break
            }
            let arg: u32 = extra[off +% i]
            let v: u32 = AstArena.nodeKind(ast, arg) == AstKind.callArgument() ? AstArena.nodeA(ast, arg) : arg
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, v, names, inout flags, owners, inout state, depth: depth +% 1)
            let root: u32 = OwnershipEnv.placeRoot(ast, v)
            if OwnershipCheck.isMutArgument(ast, arg) && root != 0 {
                OwnershipCheck.exclusiveAccess(src, tokens, ast, root: root, names, flags, inout roots, inout readRoots, inout rootCount, inout state, exclusiveOfReads: true)
            }
        }
        OwnershipCheck.rejectSharedReads(src, tokens, ast, extra, node, readsReceiver: readsReceiver, readRoots, count: rootCount[1] as usize, inout state)
        OwnershipCheck.consumeReceiverIfLinear(src, tokens, ast, syms, method: method, root: receiverRoot, names, inout flags, inout state)
        if OwnershipCheck.isConstructorCall(src, tokens, ast, callee: callee) {
            OwnershipCheck.moveLinearArguments(src, tokens, ast, extra, node, names, inout flags, inout state)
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
        let off: usize = (isLiteral ? AstArena.nodeA(ast, node) : AstArena.nodeB(ast, node)) as usize
        for i in 0..(AstArena.nodeAux(ast, node) as usize) {
            if off +% i >= extra.count {
                return
            }
            let arg: u32 = extra[off +% i]
            let v: u32 = AstArena.nodeKind(ast, arg) == AstKind.callArgument() ? AstArena.nodeA(ast, arg) : arg
            OwnershipLinear.moveIfLinear(src, tokens, ast, node: v, names, inout flags, inout state)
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
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, callee), code: OwnershipEnv.codeExclusive(), inout state)
        }
        let off: usize = AstArena.nodeB(ast, node) as usize
        for i in 0..(AstArena.nodeAux(ast, node) as usize) {
            if off +% i >= extra.count {
                return
            }
            let arg: u32 = extra[off +% i]
            if !OwnershipCheck.isMutArgument(ast, arg) && OwnershipCheck.mentions(src, tokens, ast, extra, arg, roots, count: count, depth: 0) {
                OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, callee), code: OwnershipEnv.codeExclusive(), inout state)
            }
        }
    }
}
