/// Wave 60 (`BSOTA-45`, `t914`) Verifier & Ownership Soundness Helpers (`proven mod`, C11-seed-safe).
///
/// Covers all 4 ergonomic soundness pillars without bloating `ownership_stmts.al` / `checker_walk.al` / `spec_verify.al`:
/// 1. **Labeled Loops (`label: for ...` / `break label` / `continue label`):** Tracks nested loop label hashes,
///    binding floors, and defer depths in `state[42..64]` so `break outer` / `continue outer` runs inner defers and
///    rejects unconsumed non-`Releasable` `linear` handles (`E0102`) across ALL exited nested loop scopes.
/// 2. **`if case` / `catch .variant` / `try?` / `a?.b`:** Extracts pattern bindings cleanly (`let e` inside
///    `if case .err(let e) = r` and `catch .err(let e)`), detects `try?` (`try` followed by `?`) so live
///    non-`Releasable` linear handles cannot silently leak on the error->`nil` path, and skips spurious diagnostics
///    on `?.` optional chaining.
/// 3. **Non-Escaping Implicit Stack-Capture Soundness (`BSOTA-45` Decision #6):** Rejects returning an
///    escaping capturing closure (`return { ... outerVar ... }` or tail capturing closure) and rejects mutating a
///    captured `var` inside a capturing closure in `proven mod` / `effects no_alloc` while allowing read-only
///    non-escaping stack captures cleanly.
/// 4. **`switch` Range Patterns (`case 0..10` / `case 0..=10`):** Narrows the scrutinee interval inside `SpecVerifier`
///    for range arms (`lo <= x < hi` / `lo <= x <= hi`) and constant arms (`x == c`) so range-based `switch` proofs
///    verify soundly.
proven mod compiler.verify.ergo_soundness

use compiler.ast.arena
use compiler.ast.tok_hash
use compiler.emit.synth_core
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.ownership_env
use compiler.verify.ownership_linear
use compiler.verify.spec_verify_eval

/// Stateless ergonomics soundness helpers for `OwnershipStmts`, `SelfHostCheckWalk`, and `SpecVerifier`.
pub struct ErgoSoundness {
    /// Loop-stack state layout starting at `state[42]`:
    /// `state[42] = depth (0..6)`, entry `k` (`0..5`) at `43 + k*3`: `[labelHash, bindFloor, deferDepth]`.
    private static fun labelBeforeLoop(_ src: Span<u8>, _ tokens: Span<u64>, loopTok: u32) -> u32 {
        let idx = loopTok as usize
        if idx < 2 || idx >= tokens.count { return 0 }
        if tokenKind(tokens[idx -% 1]) == 41 && tokenKind(tokens[idx -% 2]) == 25 {
            return TokHash.fnv32Token(src, tokens[idx -% 2])
        }
        0
    }

    private static fun pushLoopLabelHash(lblH: u32, bindFloor: u32, state: inout Span<u32>) {
        if state.count < 61 { return }
        let d = state[42] as usize
        if d >= 6 { return }
        let b: usize = 43 +% (d *% 3)
        state[b] = lblH
        state[b +% 1] = bindFloor
        state[b +% 2] = state.count > 5 ? state[5] : 0
        state[42] = (d +% 1) as u32
    }

    /// Pushes a labeled-loop wrapper `AstKind.block(aux=4, tok=lblTok)` onto `state[42..61]`.
    pub static fun pushLabeledWrapper(_ src: Span<u8>, _ tokens: Span<u64>, lblTok: u32, bindFloor: u32, state: inout Span<u32>) {
        let h: u32 = (lblTok as usize) < tokens.count ? TokHash.fnv32Token(src, tokens[lblTok as usize]) : 0
        ErgoSoundness.pushLoopLabelHash(lblH: h, bindFloor: bindFloor, &state)
    }

    /// Resolves the loop's optional `label:` prefix (`nodeToken` or preceding `for`/`while` token) and pushes
    /// `(labelHash, bindFloor, deferDepth)` onto `state[42..61]`.
    pub static fun pushLoopScope(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, loopNode: u32, bindFloor: u32, state: inout Span<u32>) {
        if state.count < 61 { return }
        let rawTok: u32 = AstArena.nodeToken(ast, loopNode)
        var lblH: u32 = ErgoSoundness.labelBeforeLoop(src, tokens, loopTok: rawTok)
        if lblH == 0 && rawTok > 0 && (rawTok as usize) < tokens.count {
            let k: u32 = AstArena.nodeKind(ast, loopNode)
            if k == AstKind.forRange || k == AstKind.forIn {
                var p = rawTok as usize
                let lo: usize = p > 6 ? (p -% 6) : 0
                while p > lo limit 6 {
                    p -%= 1
                    if tokenKind(tokens[p]) == 16 { lblH = ErgoSoundness.labelBeforeLoop(src, tokens, loopTok: p as u32)
                        break }
                }
            }
        }
        ErgoSoundness.pushLoopLabelHash(lblH: lblH, bindFloor: bindFloor, &state)
    }

    /// Pops the innermost loop scope entry from `state[42..61]`.
    pub static fun popLoopScope(state: inout Span<u32>) {
        if state.count >= 43 && state[42] > 0 { state[42] -%= 1 }
    }

    private static fun breakTargetLabelTok(_ tokens: Span<u64>, _ ast: Span<u32>, stmtNode: u32) -> u32 {
        let aux: u32 = AstArena.nodeAux(ast, stmtNode)
        if aux > 0 { return aux -% 1 }
        let na: u32 = AstArena.nodeA(ast, stmtNode)
        if na != 0 && AstArena.nodeKind(ast, na) == AstKind.ident { return AstArena.nodeToken(ast, na) }
        let bt = AstArena.nodeToken(ast, stmtNode) as usize
        (bt +% 1 < tokens.count && tokenKind(tokens[bt +% 1]) == 25 && !tokenNewline(tokens[bt +% 1])) ? ((bt +% 1) as u32) : 0xFFFF_FFFF
    }

    /// Resolves the target `(bindFloor, deferDepth)` for `break` / `continue` (supporting labeled `break outer`
    /// whether the label is stored in `nodeA` OR sits as the next identifier token on the same line).
    pub static fun resolveBreakFloors(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, stmtNode: u32, _ state: Span<u32>, outFloors: inout Span<u32>) {
        let d: usize = state.count >= 61 ? (state[42] as usize) : 0
        outFloors[0] = state.count > 4 ? state[4] : 0
        outFloors[1] = (d > 0 && state.count >= 61) ? state[43 +% ((d -% 1) *% 3) +% 2] : 0
        if d == 0 { return }
        let lblTok: u32 = ErgoSoundness.breakTargetLabelTok(tokens, ast, stmtNode: stmtNode)
        if lblTok == 0xFFFF_FFFF || (lblTok as usize) >= tokens.count { return }
        let wantH: u32 = TokHash.fnv32Token(src, tokens[lblTok as usize])
        var i: usize = d
        while i > 0 limit 6 {
            i -%= 1
            let b: usize = 43 +% (i *% 3)
            if state[b] == wantH {
                outFloors[0] = state[b +% 1]
                outFloors[1] = state[b +% 2]
                return
            }
        }
    }

    private static fun hasReleaseByPrefix(_ syms: Span<u64>, prefixHash: u64, symCount: u32) -> bool {
        var h: u64 = prefixHash
        let name: Span<u8> = b"release"
        for i in 0..name.count { h = (h ^ (name[i] as u64)) *% 1_099_511_628_211 }
        SemaTable.lookup(syms, symbolCount: symCount, h != 0 ? h : 1) != 0xFFFF_FFFF
    }

    private static fun isExplicitLinearPrefix(_ syms: Span<u64>, prefixHash: u64, symCount: u32) -> bool {
        if prefixHash == 0 || ErgoSoundness.hasReleaseByPrefix(syms, prefixHash: prefixHash, symCount: symCount) { return false }
        let s: u32 = SemaTable.lookup(syms, symbolCount: symCount, (prefixHash *% 0xCE96_5057_AFF6_957B) ^ 0x2E)
        s != 0xFFFF_FFFF && SemaTable.symbolIsLinearType(syms, s)
    }

    private static fun lookupCalleeSym(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, callNode: u32) -> u32 {
        let callee: u32 = AstArena.nodeA(ast, callNode)
        let ck: u32 = AstArena.nodeKind(ast, callee)
        if ck == AstKind.ident { return SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, callee))) }
        if ck == AstKind.member && AstArena.nodeKind(ast, AstArena.nodeA(ast, callee)) == AstKind.ident {
            return SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: AstArena.nodeToken(ast, AstArena.nodeA(ast, callee)), nameToken: AstArena.nodeToken(ast, callee)))
        }
        0xFFFF_FFFF
    }

    /// Rejects `try? expr` when `expr` produces a non-`Releasable` `linear struct` (would be trapped inside `T?`
    /// and silently dropped on `nil` or without explicit consumption!).
    pub static fun rejectLinearInTryOpt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, expr: u32, linF: u32, state: inout Span<u32>) {
        if expr == 0 || AstArena.nodeKind(ast, expr) != AstKind.unary || AstArena.nodeAux(ast, expr) != 98 { return }
        if (linF & OwnershipLinear.linearFlag()) != 0 && (linF & OwnershipLinear.autoReleaseFlag()) == 0 {
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, expr), code: OwnershipEnv.codeLinearLeak, &state)
            return
        }
        let sub: u32 = AstArena.nodeA(ast, expr)
        if sub == 0 || AstArena.nodeKind(ast, sub) != AstKind.call { return }
        let s: u32 = ErgoSoundness.lookupCalleeSym(src, tokens, ast, syms, symCount: state[2], callNode: sub)
        if s == 0xFFFF_FFFF { return }
        if ErgoSoundness.isExplicitLinearPrefix(syms, prefixHash: SemaTable.symbolReturnOwnerHash(syms, s), symCount: state[2]) {
            OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, expr), code: OwnershipEnv.codeLinearLeak, &state)
        }
    }

    /// Extracts optional `if case .variant(let e) = expr` or `catch .variant(let e)` pattern binding token,
    /// returning `0xFFFF_FFFF` when absent.
    pub static fun patternBindTokInRange(_ src: Span<u8>, _ tokens: Span<u64>, lo: usize, hi: usize) -> u32 {
        let cap: usize = hi <= tokens.count ? hi : tokens.count
        var i: usize = lo
        while i +% 1 < cap limit 32 {
            let tk: u8 = tokenKind(tokens[i])
            if tk == 33 || tk == 47 { break }
            if (tk == 11 || tk == 12) && tokenKind(tokens[i +% 1]) == 25 { return (i +% 1) as u32 }
            i +%= 1
        }
        0xFFFF_FFFF
    }

    /// Finds an `if case .v(let e) = rhs` binding token preceding `thenBlk` (if `ifStmt` is an `if case`).
    pub static fun ifCaseBindTok(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, ifStmt: u32, thenBlk: u32) -> u32 {
        let ifAux: u32 = AstArena.nodeAux(ast, ifStmt)
        if ifAux == 1 || ifAux == 2 { return 0xFFFF_FFFF }
        let lo = AstArena.nodeToken(ast, ifStmt) as usize
        let hi = thenBlk != 0 ? (AstArena.nodeToken(ast, thenBlk) as usize) : (lo +% 16)
        if lo >= tokens.count || lo +% 1 >= hi { return 0xFFFF_FFFF }
        if !AstArena.tokenMatches(src, tokens[lo], b"if") && !AstArena.tokenMatches(src, tokens[lo], b"case") { return 0xFFFF_FFFF }
        ErgoSoundness.patternBindTokInRange(src, tokens, lo: lo, hi: hi)
    }

    /// Finds a `catch .variant(let e)` pattern binding token before `catchBlk`.
    pub static fun catchPatternBindTok(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, catchBlk: u32) -> u32 {
        if catchBlk == 0 { return 0xFFFF_FFFF }
        let hi = AstArena.nodeToken(ast, catchBlk) as usize
        if hi == 0 || hi >= tokens.count { return 0xFFFF_FFFF }
        let lo: usize = hi > 16 ? (hi -% 16) : 0
        var i: usize = hi
        while i > lo limit 16 {
            i -%= 1
            if AstArena.tokenMatches(src, tokens[i], b"catch") { return ErgoSoundness.patternBindTokInRange(src, tokens, lo: i +% 1, hi: hi) }
        }
        0xFFFF_FFFF
    }

    private static fun collectClosureParams(_ src: Span<u8>, openOff: usize, bodyLo: usize, outH: inout Span<u64>) -> usize {
        var cnt: usize = 0
        var i: usize = openOff +% 1
        while i < bodyLo && cnt < 8 limit 256 {
            if SynthCore.isIdentByte(src[i]) && (i == openOff +% 1 || !SynthCore.isIdentByte(src[i -% 1])) {
                let e: usize = SynthCore.scanIdentEnd(src, pos0: i, hi: bodyLo)
                if !SynthCore.eqWord(src, lo: i, hi: e, b"in") && !SynthCore.eqWord(src, lo: i, hi: e, b"inout") {
                    outH[cnt] = ErgoSoundness.hashSlice64(src, lo: i, hi: e)
                    cnt +%= 1
                }
                i = e
            } else { i +%= 1 }
        }
        cnt
    }

    private static fun hashSlice64(_ src: Span<u8>, lo: usize, hi: usize) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        for i in lo..hi { h = (h ^ (src[i] as u64)) *% 1_099_511_628_211 }
        h != 0 ? h : 1
    }

    private static fun stepClosureHeaderDepth(_ c: u8, dep: u32) -> u32 {
        if c == '(' || c == '[' || c == '{' { return dep +% 1 }
        if (c == ')' || c == ']' || c == '}') && dep > 0 { return dep -% 1 }
        dep
    }

    private static fun isInKeywordAt(_ src: Span<u8>, openOff: usize, closeOff: usize, i: usize) -> bool {
        i +% 2 <= closeOff && src[i] == 'i' && src[i +% 1] == 'n'
            && (i == openOff +% 1 || !SynthCore.isIdentByte(src[i -% 1]))
            && (i +% 2 >= closeOff || !SynthCore.isIdentByte(src[i +% 2]))
    }

    private static fun findClosureBodyStart(_ src: Span<u8>, openOff: usize, closeOff: usize) -> usize {
        var dep: u32 = 0
        var i: usize = openOff +% 1
        let lim: usize = openOff +% 160 < closeOff ? (openOff +% 160) : closeOff
        while i +% 2 <= lim limit 160 {
            if dep == 0 && (src[i] == '\n' || src[i] == ';' || SynthCore.matchAt(src, at: i, hi: lim, b"for ")) { break }
            let nd: u32 = ErgoSoundness.stepClosureHeaderDepth(src[i], dep: dep)
            if dep == 0 && nd == 0 && ErgoSoundness.isInKeywordAt(src, openOff: openOff, closeOff: closeOff, i: i) { return i +% 2 }
            dep = nd
            i +%= 1
        }
        openOff +% 1
    }

    private static fun isClosureParam(_ pHashes: Span<u64>, pCnt: usize, h: u64) -> bool {
        for k in 0..pCnt { if pHashes[k] == h { return true } }
        false
    }

    private static fun isCompoundAssignChar(_ c: u8) -> bool {
        c == '+' || c == '-' || c == '*' || c == '/' || c == '%' || c == '|' || c == '&' || c == '^'
    }

    private static fun isAssignOpAfter(_ src: Span<u8>, at ws: usize, closeOff: usize) -> bool {
        if ws >= closeOff { return false }
        if src[ws] == '=' { return ws +% 1 >= closeOff || src[ws +% 1] != '=' }
        ws +% 1 < closeOff && src[ws +% 1] == '=' && ErgoSoundness.isCompoundAssignChar(src[ws])
    }

    private static fun isCapturedIdentAt(_ src: Span<u8>, _ span: Span<usize>, _ names: Span<u64>, _ flags: Span<u32>, nCnt: usize, _ pHashes: Span<u64>, pCnt: usize, onlyMutWrite: bool) -> bool {
        let i: usize = span[2]
        let e: usize = span[3]
        if i > span[0] +% 1 && src[i -% 1] == '.' { return false }
        let h: u64 = ErgoSoundness.hashSlice64(src, lo: i, hi: e)
        if ErgoSoundness.isClosureParam(pHashes, pCnt: pCnt, h: h) { return false }
        var j: usize = nCnt
        while j > 0 limit 256 {
            j -%= 1
            if j < names.count && names[j] == h {
                if !onlyMutWrite { return true }
                let ws: usize = SynthCore.skipHorizWs(src, pos0: e, hi: span[1])
                return (flags[j] & OwnershipEnv.mutableFlag) != 0 && ErgoSoundness.isAssignOpAfter(src, at: ws, closeOff: span[1])
            }
        }
        false
    }

    private static fun skipClosureTrivia(_ src: Span<u8>, at i0: usize, closeOff: usize) -> usize {
        if i0 +% 1 < closeOff && src[i0] == '/' && src[i0 +% 1] == '/' {
            let nl: usize = SynthCore.findByte(src, from: i0, hi: closeOff, ch: '\n')
            return nl < closeOff ? (nl +% 1) : closeOff
        }
        if src[i0] == '"' {
            var k: usize = i0 +% 1
            while k < closeOff && src[k] != '"' limit 1024 { k +%= (src[k] == '\\' ? 2 : 1) }
            return k < closeOff ? (k +% 1) : closeOff
        }
        i0
    }

    private static fun scanClosureBodyCaptures(_ src: Span<u8>, bodyLo: usize, _ spIn: Span<usize>, _ names: Span<u64>, _ flags: Span<u32>, nCnt: usize, _ pHashes: Span<u64>, pCnt: usize, onlyMutWrite: bool) -> bool {
        var sp = Span<usize>(stack: 4)
        sp[0] = spIn[0]
        sp[1] = spIn[1]
        var i: usize = bodyLo
        while i < sp[1] limit 4096 {
            let nxt: usize = ErgoSoundness.skipClosureTrivia(src, at: i, closeOff: sp[1])
            if nxt != i { i = nxt }
            else if SynthCore.isIdentByte(src[i]) && (i == bodyLo || !SynthCore.isIdentByte(src[i -% 1])) {
                sp[2] = i
                sp[3] = SynthCore.scanIdentEnd(src, pos0: i, hi: sp[1])
                if ErgoSoundness.isCapturedIdentAt(src, sp, names, flags, nCnt: nCnt, pHashes, pCnt: pCnt, onlyMutWrite: onlyMutWrite) { return true }
                i = sp[3]
            } else { i +%= 1 }
        }
        false
    }

    /// Scans a closure expression `{ ... }` starting at `clsTok`; returns `true` iff it captures any outer local
    /// variable from `names[0..nCnt]` (or, when `onlyMutWrite == true`, mutates a captured outer `var`).
    pub static fun closureCapturesOuter(_ src: Span<u8>, _ tokens: Span<u64>, clsTok: u32, _ names: Span<u64>, _ flags: Span<u32>, nCnt: usize, onlyMutWrite: bool) -> bool {
        if (clsTok as usize) >= tokens.count || nCnt == 0 { return false }
        let openOff: usize = tokenOffset(tokens[clsTok as usize])
        if openOff >= src.count || src[openOff] != '{' { return false }
        let closeOff: usize = SynthCore.findMatchingDelim(src, openIdx: openOff, hi: src.count, openCh: '{', closeCh: '}')
        if closeOff <= openOff +% 1 || closeOff > src.count { return false }
        let bodyLo: usize = ErgoSoundness.findClosureBodyStart(src, openOff: openOff, closeOff: closeOff)
        if onlyMutWrite && bodyLo == openOff +% 1 { return false }
        var pHashes = Span<u64>(stack: 8)
        let pCnt: usize = bodyLo > openOff +% 1 ? ErgoSoundness.collectClosureParams(src, openOff: openOff, bodyLo: bodyLo, &pHashes) : 0
        var sp = Span<usize>(stack: 2)
        sp[0] = openOff
        sp[1] = closeOff
        ErgoSoundness.scanClosureBodyCaptures(src, bodyLo: bodyLo, sp, names, flags, nCnt: nCnt, pHashes, pCnt: pCnt, onlyMutWrite: onlyMutWrite)
    }

    /// Rejects returning an escaping capturing closure (`return { ... }` or tail `{ ... }` referencing outer locals)
    /// — enforces `BSOTA-45` Decision #6 (implicit stack-only captures are strictly non-escaping!).
    pub static fun rejectEscapingCapture(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, expr: u32, _ names: Span<u64>, _ flags: Span<u32>, state: inout Span<u32>) {
        if expr == 0 || AstArena.nodeKind(ast, expr) != AstKind.closureExpression { return }
        let cTok: u32 = AstArena.nodeToken(ast, expr)
        if ErgoSoundness.closureCapturesOuter(src, tokens, clsTok: cTok, names, flags, nCnt: state[0] as usize, onlyMutWrite: false) {
            OwnershipEnv.failAt(src, tokens, tok: cTok, code: OwnershipEnv.codeExclusive, &state)
        }
    }

    /// Walks an expression searching for `AstKind.closureExpression` arguments that mutate an outer `var`
    /// (`BSOTA-45` Decision #6: implicit captures are read-only by-value stack snapshots; mutating captured `var` is banned).
    pub static fun rejectMutatingCaptureExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, expr: u32, _ names: Span<u64>, _ flags: Span<u32>, state: inout Span<u32>, depth: u32) {
        if expr == 0 || depth > 12 { return }
        let k: u32 = AstArena.nodeKind(ast, expr)
        if k == AstKind.closureExpression {
            let cTok: u32 = AstArena.nodeToken(ast, expr)
            if ErgoSoundness.closureCapturesOuter(src, tokens, clsTok: cTok, names, flags, nCnt: state[0] as usize, onlyMutWrite: true) {
                OwnershipEnv.failAt(src, tokens, tok: cTok, code: OwnershipEnv.codeExclusive, &state)
            }
            return
        }
        if k == AstKind.call {
            ErgoSoundness.rejectMutatingCaptureExpr(src, tokens, ast, extra, expr: AstArena.nodeA(ast, expr), names, flags, &state, depth: depth +% 1)
            let aOff = AstArena.nodeB(ast, expr) as usize
            for i in 0..(AstArena.nodeAux(ast, expr) as usize) {
                if aOff +% i >= extra.count { break }
                let aw: u32 = extra[aOff +% i]
                let ae: u32 = AstArena.nodeKind(ast, aw) == AstKind.callArgument ? AstArena.nodeA(ast, aw) : aw
                ErgoSoundness.rejectMutatingCaptureExpr(src, tokens, ast, extra, expr: ae, names, flags, &state, depth: depth +% 1)
            }
            return
        }
        ErgoSoundness.rejectMutatingCaptureExpr(src, tokens, ast, extra, expr: AstArena.nodeA(ast, expr), names, flags, &state, depth: depth +% 1)
        ErgoSoundness.rejectMutatingCaptureExpr(src, tokens, ast, extra, expr: AstArena.nodeB(ast, expr), names, flags, &state, depth: depth +% 1)
    }

    private static fun evalConstBound(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, node: u32, out: inout Span<u64>) -> bool {
        var v = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: node, depth: 0, &v) || (v[2] & 3) != 0 { return false }
        out[0] = v[0]
        out[1] = v[1]
        true
    }

    private static fun evalRangePat(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, loN: u32, hiN: u32, isIncl: bool, out: inout Span<u64>) -> bool {
        var lv = Span<u64>(stack: 2)
        var rv = Span<u64>(stack: 2)
        if !ErgoSoundness.evalConstBound(src, tokens, ast, extra, env, node: loN, &lv)
            || !ErgoSoundness.evalConstBound(src, tokens, ast, extra, env, node: hiN, &rv) { return false }
        let loI = lv[0] as i64
        let hiI: i64 = isIncl ? (rv[1] as i64) : ((rv[1] as i64) -% 1)
        if loI > hiI { return false }
        out[0] = loI as u64
        out[1] = hiI as u64
        true
    }

    private static fun parseArmPatInterval(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, pat: u32, out: inout Span<u64>) -> bool {
        let pk: u32 = AstArena.nodeKind(ast, pat)
        if pk == AstKind.intLiteral { return ErgoSoundness.evalConstBound(src, tokens, ast, extra, env, node: pat, &out) }
        if pk == AstKind.sliceExpression {
            let off = AstArena.nodeB(ast, pat) as usize
            return off +% 1 < extra.count && ErgoSoundness.evalRangePat(src, tokens, ast, extra, env, loN: extra[off], hiN: extra[off +% 1], isIncl: AstArena.nodeAux(ast, pat) != 0, &out)
        }
        let op: u32 = AstArena.nodeAux(ast, pat)
        pk == AstKind.binary && (op == 73 || op == 74) && ErgoSoundness.evalRangePat(src, tokens, ast, extra, env, loN: AstArena.nodeA(ast, pat), hiN: AstArena.nodeB(ast, pat), isIncl: op == 74, &out)
    }

    /// Narrows the `switch` scrutinee identifier in `armEnv` for constant or range patterns (`case 0..10`, `case 0..=10`).
    pub static fun refineSwitchArmEnv(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, scrut: u32, arm: u32, armEnv: inout Span<u64>) {
        if scrut == 0 || AstArena.nodeKind(ast, scrut) != AstKind.ident { return }
        let pCnt = (AstArena.nodeAux(ast, arm) & 0xFF) as usize
        let pOff = AstArena.nodeA(ast, arm) as usize
        if pCnt == 0 || pOff +% pCnt > extra.count { return }
        var has = false
        var lo: i64 = 0
        var hi: i64 = 0
        var iv = Span<u64>(stack: 2)
        for i in 0..pCnt {
            if !ErgoSoundness.parseArmPatInterval(src, tokens, ast, extra, armEnv, pat: extra[pOff +% i], &iv) { return }
            let iLo = iv[0] as i64
            let iHi = iv[1] as i64
            if !has { lo = iLo
                hi = iHi
                has = true }
            else {
                if iLo < lo { lo = iLo }
                if iHi > hi { hi = iHi }
            }
        }
        if has { SpecEval.bindVar(&armEnv, k: SpecEval.hashTok(src, tokens, AstArena.nodeToken(ast, scrut)), lo: lo, hi: hi, ub: 0) }
    }
}
