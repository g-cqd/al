/// Pure-`al` AST Interpreter Primitives, Struct/Span Arena & Operators for the Browser WASM Playground (`t757`).
///
/// Zero-allocation, zero-`unsafe` runtime helpers backed by a single flat `env: Span<i64>` (`4096` words):
/// - `[0..256)` variable name hashes, `[256..512)` variable values (scalars or tagged struct/span handles),
/// - `[512..528)` interpreter state (`512`=envTop, `513`=sig, `514`=fuel, `515`=fails, `516`=root,
///   `517`=depth, `518`=frameBase, `519`=retVal, `520`=outPos, `521`=addNl, `522`=lintFirst, `523`=heapTop),
/// - `[528..4096)` bump-allocated `struct` instances (`0x5A17_...`) and `Span<T>` buffers (`0x5A18_...`).
proven mod al_playground_eval_ops

use compiler.ast.arena
use compiler.parser.cursor

/// Flat arena, formatting, lookup, and operator helpers for `PlaygroundEval`.
pub struct PlaygroundEvalOps {
    pub static var structTag: u64 { 0x5A17_0000_0000_0000 }
    pub static var spanTag: u64 { 0x5A18_0000_0000_0000 }
    pub static var nilSentinel: i64 { 0x5A19_0000_0000_0000 }
    pub static var tagMask: u64 { 0xFFFF_0000_0000_0000 }

    /// Appends one byte into `out` using cursor `env[520]`.
    pub static fun putB(_ b: u8, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        let p = env[520] as usize
        if p < out.count { out[p] = b
            env[520] = (p +% 1) as i64 }
    }

    /// Appends byte slice `s` into `out` using cursor `env[520]`.
    pub static fun putS(_ s: Span<u8>, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        for i in 0..s.count { PlaygroundEvalOps.putB(s[i], &env, &out) }
    }

    /// Appends signed decimal `val` into `out`.
    pub static fun putI64(val: i64, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        var v = val as u64
        if val < 0 { PlaygroundEvalOps.putB('-', &env, &out)
            v = 0 -% (val as u64) }
        var tmp = Span<u8>(stack: 24)
        var n: usize = 0
        if v == 0 { tmp[0] = '0'
            n = 1 }
        else { for v > 0 && n < 24 limit 24 { tmp[n] = '0' +% ((v % 10) as u8)
            v = v / 10
            n +%= 1 } }
        var k: usize = n
        for k > 0 limit 24 { k -%= 1
            PlaygroundEvalOps.putB(tmp[k], &env, &out) }
    }

    /// Computes 64-bit FNV-1a hash of byte slice `s` (matching `AstArena.tokenHash`).
    pub static fun hashBytes(_ s: Span<u8>) -> u64
    spec { effects no_alloc, no_recursion } {
        var h: u64 = 14_695_981_039_346_656_037
        for i in 0..s.count { h = (h ^ (s[i] as u64)) *% 1_099_511_628_211 }
        h
    }

    private static fun hexDigit(_ b: u8) -> i64
    spec { effects no_alloc, no_recursion } {
        if b >= '0' && b <= '9' { return (b -% '0') as i64 }
        if b >= 'a' && b <= 'f' { return ((b -% 'a') +% 10) as i64 }
        (b >= 'A' && b <= 'F') ? (((b -% 'A') +% 10) as i64) : -1
    }

    private static fun parseBase(_ src: Span<u8>, off: usize, len: usize) -> i64
    spec { effects no_alloc, no_recursion } {
        if len < 2 || off +% 1 >= src.count || src[off] != '0' { return 10 }
        let p: u8 = src[off +% 1]
        (p == 'x' || p == 'X') ? 16 : ((p == 'b' || p == 'B') ? 2 : ((p == 'o' || p == 'O') ? 8 : 10))
    }

    /// Parses decimal, `0x` hex, `0b` binary, or `0o` octal integer literal token (ignoring `_`).
    pub static fun parseIntToken(_ src: Span<u8>, _ tok: u64) -> i64
    spec { effects no_alloc, no_recursion } {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len == 0 || off +% len > src.count { return 0 }
        let base: i64 = PlaygroundEvalOps.parseBase(src, off: off, len: len)
        var i: usize = base == 10 ? off : (off +% 2)
        var acc: i64 = 0
        for i < off +% len limit 64 {
            if src[i] != '_' { let d: i64 = PlaygroundEvalOps.hexDigit(src[i])
                if d < 0 || d >= base { break }
                acc = (acc *% base) +% d }
            i +%= 1
        }
        acc
    }

    /// Looks up binding `key` in `[frameBase..envTop)` inside `env[0..256)`.
    pub static fun lookupSlot(key: i64, _ env: Span<i64>) -> usize
    spec { effects no_alloc, no_recursion; requires env.count >= 528 } {
        var i = env[512] as usize
        let fBase = env[518] as usize
        for i > fBase limit 256 {
            i -%= 1
            if i < 256 && env[i] == key { return i }
        }
        0xFFFF_FFFF
    }

    /// Updates or appends binding `(key, val)` in the current frame.
    pub static fun bindVar(key: i64, val: i64, env: inout Span<i64>)
    spec { effects no_alloc; requires env.count >= 528 } {
        let slot: usize = PlaygroundEvalOps.lookupSlot(key: key, env)
        if slot != 0xFFFF_FFFF { env[256 +% slot] = val
            return }
        let top = env[512] as usize
        if top < 256 { env[top] = key
            env[256 +% top] = val
            env[512] = (top +% 1) as i64 }
    }

    /// Appends either a formatted float (`f64`) or signed decimal (`i64`) value into `out`.
    pub static fun putVal(val: i64, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        if PlaygroundEvalFp.isFloatHandle(val) { PlaygroundEvalFp.putF64(val: val, &env, &out) }
        else { PlaygroundEvalOps.putI64(val: val, &env, &out) }
    }

    private static fun emitInterpSlot(_ src: Span<u8>, lo: usize, hi: usize, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        var h: u64 = 14_695_981_039_346_656_037
        for k in lo..hi { h = (h ^ (src[k] as u64)) *% 1_099_511_628_211 }
        let slot: usize = PlaygroundEvalOps.lookupSlot(key: h as i64, env)
        if slot != 0xFFFF_FFFF { PlaygroundEvalOps.putVal(val: env[256 +% slot], &env, &out)
            return }
        for k in lo..hi { PlaygroundEvalOps.putB(src[k], &env, &out) }
    }

    private static fun emitEsc(_ c: u8, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        PlaygroundEvalOps.putB(c == 'n' ? '\n' : (c == 't' ? '\t' : (c == 'r' ? '\r' : c)), &env, &out)
    }

    /// Emits string literal token `tok` into `out`, optionally expanding `\(ident)` slots.
    pub static fun emitStringTok(_ src: Span<u8>, _ tok: u64, interp: bool, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len < 2 || off +% len > src.count { return }
        var i: usize = off +% 1
        let hi: usize = off +% len -% 1
        for i < hi limit 2048 {
            if src[i] == '\\' && i +% 1 < hi {
                if interp && src[i +% 1] == '(' {
                    var e: usize = i +% 2
                    for e < hi && src[e] != ')' limit 64 { e +%= 1 }
                    PlaygroundEvalOps.emitInterpSlot(src, lo: i +% 2, hi: e, &env, &out)
                    i = e < hi ? (e +% 1) : hi
                } else { PlaygroundEvalOps.emitEsc(src[i +% 1], &env, &out)
                    i +%= 2 }
            } else { PlaygroundEvalOps.putB(src[i], &env, &out)
                i +%= 1 }
        }
    }

    /// Allocates a zero-initialized `Span<T>` handle of length `count` inside `env[528..env.count)`.
    pub static fun allocSpan(count: i64, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        if count < 0 || count > 1024 { env[513] = 4
            return 0 }
        let n = count as usize
        let off = env[523] as usize
        if off < 528 || off +% 1 +% n > env.count { env[513] = 4
            return 0 }
        env[off] = count
        for i in 0..n { env[off +% 1 +% i] = 0 }
        env[523] = (off +% 1 +% n) as i64
        (PlaygroundEvalOps.spanTag | ((off as u64) & 0xFFFF)) as i64
    }

    /// Allocates a zero-initialized `struct` instance handle for `structNode` inside `env[528..env.count)`.
    pub static fun allocStruct(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        structNode: u32, env: inout Span<i64>
    ) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        let mOff = AstArena.nodeA(ast, structNode) as usize
        let mCnt = AstArena.nodeB(ast, structNode) as usize
        var fHashes = Span<u64>(stack: 16)
        var nf: usize = 0
        for j in 0..mCnt {
            if mOff +% j >= extra.count || nf >= 16 { break }
            let m: u32 = extra[mOff +% j]
            let ft = AstArena.nodeToken(ast, m) as usize
            if AstArena.nodeKind(ast, m) == AstKind.fieldDeclaration && ft < tokens.count {
                fHashes[nf] = AstArena.tokenHash(src, tokens[ft])
                nf +%= 1
            }
        }
        let off = env[523] as usize
        if off < 528 || off +% 2 +% (nf *% 2) > env.count { env[513] = 4
            return 0 }
        env[off] = structNode as i64
        env[off +% 1] = nf as i64
        for i in 0..nf {
            env[off +% 2 +% i] = fHashes[i] as i64
            env[off +% 2 +% nf +% i] = 0
        }
        env[523] = (off +% 2 +% (nf *% 2)) as i64
        (PlaygroundEvalOps.structTag | ((off as u64) & 0xFFFF)) as i64
    }

    /// Returns `true` iff `h` is a tagged `struct` handle.
    pub static fun isStructHandle(_ h: i64) -> bool
    spec { effects no_alloc, no_recursion } {
        ((h as u64) & PlaygroundEvalOps.tagMask) == PlaygroundEvalOps.structTag
    }

    /// Returns `true` iff `h` is a tagged `Span` handle.
    pub static fun isSpanHandle(_ h: i64) -> bool
    spec { effects no_alloc, no_recursion } {
        ((h as u64) & PlaygroundEvalOps.tagMask) == PlaygroundEvalOps.spanTag
    }

    /// Returns the AST `structDeclaration` node for struct handle `h`, or `0`.
    pub static fun structNodeOf(_ h: i64, _ env: Span<i64>) -> u32
    spec { effects no_alloc, no_recursion } {
        if !PlaygroundEvalOps.isStructHandle(h) { return 0 }
        let off = ((h as u64) & 0xFFFF) as usize
        (off >= 528 && off < env.count) ? (env[off] as u32) : 0
    }

    /// Returns field value index inside `env` for `(structHandle, fieldHash)`, or `0xFFFF_FFFF`.
    pub static fun structFieldSlot(_ h: i64, fieldHash: u64, _ env: Span<i64>) -> usize
    spec { effects no_alloc, no_recursion } {
        if !PlaygroundEvalOps.isStructHandle(h) { return 0xFFFF_FFFF }
        let off = ((h as u64) & 0xFFFF) as usize
        if off < 528 || off +% 2 > env.count { return 0xFFFF_FFFF }
        let nf = env[off +% 1] as usize
        if nf > 16 || off +% 2 +% (nf *% 2) > env.count { return 0xFFFF_FFFF }
        let key = fieldHash as i64
        for i in 0..nf {
            if env[off +% 2 +% i] == key { return off +% 2 +% nf +% i }
        }
        0xFFFF_FFFF
    }

    /// Sets positional field `fIdx` on struct handle `h`.
    pub static fun setStructFieldAt(_ h: i64, fIdx: usize, val: i64, env: inout Span<i64>)
    spec { effects no_alloc, no_recursion } {
        if !PlaygroundEvalOps.isStructHandle(h) { return }
        let off = ((h as u64) & 0xFFFF) as usize
        if off < 528 || off +% 2 > env.count { return }
        let nf = env[off +% 1] as usize
        if fIdx < nf && off +% 2 +% nf +% fIdx < env.count { env[off +% 2 +% nf +% fIdx] = val }
    }

    /// Allocates a bounds-checked sub-span `h[lo..hi]` inside `env[528..env.count)`.
    pub static fun sliceSpan(_ h: i64, lo: i64, hi: i64, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        if !PlaygroundEvalOps.isSpanHandle(h) { env[513] = 4
            return 0 }
        let srcOff = ((h as u64) & 0xFFFF) as usize
        if srcOff < 528 || srcOff >= env.count || lo < 0 || hi < lo || hi > env[srcOff] {
            env[513] = 4
            return 0
        }
        let cnt: i64 = hi -% lo
        let sub: i64 = PlaygroundEvalOps.allocSpan(count: cnt, &env)
        if sub == 0 { return 0 }
        let dstOff = ((sub as u64) & 0xFFFF) as usize
        let n = cnt as usize
        let loU = lo as usize
        for i in 0..n {
            if srcOff +% 1 +% loU +% i < env.count && dstOff +% 1 +% i < env.count {
                env[dstOff +% 1 +% i] = env[srcOff +% 1 +% loU +% i]
            }
        }
        sub
    }

    private static fun evalBitsShift(_ src: Span<u8>, _ tok: u64, x: u64, by: u32) -> i64
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"rotateLeft64") { return Bits.rotateLeft64(x, by) as i64 }
        if AstArena.tokenMatches(src, tok, b"rotateRight64") { return Bits.rotateRight64(x, by) as i64 }
        if AstArena.tokenMatches(src, tok, b"rotateLeft32") { return Bits.rotateLeft32(x as u32, by) as i64 }
        if AstArena.tokenMatches(src, tok, b"rotateRight32") { return Bits.rotateRight32(x as u32, by) as i64 }
        0
    }

    /// Evaluates built-in `Bits.*` intrinsic calls (`popcount64`, `leadingZeros64`/`clz64`, `trailingZeros64`/`ctz64`, rotates, byteSwap).
    pub static fun evalBitsCall(_ src: Span<u8>, _ tok: u64, _ args: Span<i64>, argc: usize) -> i64
    spec { effects no_alloc, no_recursion } {
        if argc == 0 { return 0 }
        let x = args[0] as u64
        if argc >= 2 { return PlaygroundEvalOps.evalBitsShift(src, tok, x: x, by: args[1] as u32) }
        if AstArena.tokenMatches(src, tok, b"popcount64") { return Bits.popcount64(x) as i64 }
        if AstArena.tokenMatches(src, tok, b"popcount32") { return Bits.popcount32(x as u32) as i64 }
        if AstArena.tokenMatches(src, tok, b"leadingZeros64") || AstArena.tokenMatches(src, tok, b"clz64") {
            return Bits.leadingZeros64(x) as i64
        }
        if AstArena.tokenMatches(src, tok, b"trailingZeros64") || AstArena.tokenMatches(src, tok, b"ctz64") {
            return Bits.trailingZeros64(x) as i64
        }
        if AstArena.tokenMatches(src, tok, b"byteSwap64") { return Bits.byteSwap64(x) as i64 }
        if AstArena.tokenMatches(src, tok, b"byteSwap32") { return Bits.byteSwap32(x as u32) as i64 }
        0
    }

    /// Returns element count of span handle `h`, or `0`.
    pub static fun spanCount(_ h: i64, _ env: Span<i64>) -> i64
    spec { effects no_alloc, no_recursion } {
        if !PlaygroundEvalOps.isSpanHandle(h) { return 0 }
        let off = ((h as u64) & 0xFFFF) as usize
        (off >= 528 && off < env.count) ? env[off] : 0
    }

    /// Returns element slot index inside `env` for `spanHandle[idx]` (setting trap on OOB), or `0xFFFF_FFFF`.
    pub static fun spanElemSlot(_ h: i64, idx: i64, env: inout Span<i64>) -> usize
    spec { effects no_alloc; requires env.count >= 528 } {
        if !PlaygroundEvalOps.isSpanHandle(h) { env[513] = 4
            return 0xFFFF_FFFF }
        let off = ((h as u64) & 0xFFFF) as usize
        if off < 528 || off >= env.count || idx < 0 || idx >= env[off] { env[513] = 4
            return 0xFFFF_FFFF }
        let slot: usize = off +% 1 +% (idx as usize)
        if slot >= env.count { env[513] = 4
            return 0xFFFF_FFFF }
        slot
    }

    private static fun evalConstIntNode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32) -> i64
    spec { effects no_alloc, no_recursion } {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral {
            let ti = AstArena.nodeToken(ast, node) as usize
            return ti < tokens.count ? PlaygroundEvalOps.parseIntToken(src, tokens[ti]) : 0
        }
        if k == AstKind.unary && AstArena.nodeAux(ast, node) == 53 {
            let inner: u32 = AstArena.nodeA(ast, node)
            let ti = AstArena.nodeToken(ast, inner) as usize
            return ti < tokens.count ? (0 -% PlaygroundEvalOps.parseIntToken(src, tokens[ti])) : 0
        }
        0
    }

    private static fun lookupCaseInEnum(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        enumNode: u32, caseHash: u64, found: inout Span<u32>
    ) -> i64
    spec { effects no_alloc, no_recursion; requires found.count >= 1 } {
        let mOff = AstArena.nodeA(ast, enumNode) as usize
        let mCnt = AstArena.nodeB(ast, enumNode) as usize
        var nextVal: i64 = 0
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.enumCase {
                let rawE: u32 = AstArena.nodeA(ast, m)
                let curVal: i64 = rawE != 0 ? PlaygroundEvalOps.evalConstIntNode(src, tokens, ast, node: rawE) : nextVal
                nextVal = curVal +% 1
                let ct = AstArena.nodeToken(ast, m) as usize
                if ct < tokens.count && AstArena.tokenHash(src, tokens[ct]) == caseHash {
                    found[0] = 1
                    return curVal
                }
            }
        }
        0
    }

    /// Resolves enum case raw value for `EnumName.caseName` (`enumHash != 0`) or leading-dot `.caseName` (`enumHash == 0`).
    pub static fun lookupEnumCase(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        root: u32, enumHash: u64, caseHash: u64, found: inout Span<u32>
    ) -> i64
    spec { effects no_alloc, no_recursion; requires found.count >= 1 } {
        found[0] = 0
        let dOff = AstArena.nodeA(ast, root) as usize
        let dCnt = AstArena.nodeB(ast, root) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.enumDeclaration {
                let et = AstArena.nodeToken(ast, d) as usize
                if enumHash == 0 || (et < tokens.count && AstArena.tokenHash(src, tokens[et]) == enumHash) {
                    let v: i64 = PlaygroundEvalOps.lookupCaseInEnum(src, tokens, ast, extra, enumNode: d, caseHash: caseHash, &found)
                    if found[0] != 0 { return v }
                }
            }
        }
        0
    }

    /// Finds top-level `structDeclaration` matching `nameHash` inside `root`, or `0`.
    pub static fun findStruct(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, root: u32, nameHash: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        let dOff = AstArena.nodeA(ast, root) as usize
        let dCnt = AstArena.nodeB(ast, root) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let tk = AstArena.nodeToken(ast, d) as usize
            if AstArena.nodeKind(ast, d) == AstKind.structDeclaration && tk < tokens.count && AstArena.tokenHash(src, tokens[tk]) == nameHash { return d }
        }
        0
    }

    /// Finds method `fnHash` inside `structDeclaration` `stNode`, or `0`.
    pub static fun findFunInStruct(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stNode: u32, fnHash: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        let mOff = AstArena.nodeA(ast, stNode) as usize
        let mCnt = AstArena.nodeB(ast, stNode) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            let ft = AstArena.nodeToken(ast, m) as usize
            if AstArena.nodeKind(ast, m) == AstKind.funDeclaration && ft < tokens.count && AstArena.tokenHash(src, tokens[ft]) == fnHash { return m }
        }
        0
    }

    /// Finds top-level `fun` (`ownerHash == 0`) or `struct` method (`ownerHash != 0`) inside `root`.
    pub static fun findFunction(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, root: u32, ownerHash: u64, fnHash: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if ownerHash != 0 {
            let st: u32 = PlaygroundEvalOps.findStruct(src, tokens, ast, extra, root: root, nameHash: ownerHash)
            return st != 0 ? PlaygroundEvalOps.findFunInStruct(src, tokens, ast, extra, stNode: st, fnHash: fnHash) : 0
        }
        let dOff = AstArena.nodeA(ast, root) as usize
        let dCnt = AstArena.nodeB(ast, root) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let tk = AstArena.nodeToken(ast, d) as usize
            if AstArena.nodeKind(ast, d) == AstKind.funDeclaration && tk < tokens.count && AstArena.tokenHash(src, tokens[tk]) == fnHash { return d }
        }
        0
    }

    private static fun evalDivMod(isMod: bool, l: i64, r: i64, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        if r == 0 || (l < -9_223_372_036_854_775_807 && r == -1) { env[513] = 4
            return 0 }
        let ua: u64 = l < 0 ? (0 -% (l as u64)) : (l as u64)
        let ub: u64 = r < 0 ? (0 -% (r as u64)) : (r as u64)
        if ub == 0 { env[513] = 4
            return 0 }
        if isMod { let rem = (ua % ub) as i64
            return l < 0 ? (0 -% rem) : rem }
        let q = (ua / ub) as i64
        ((l < 0) != (r < 0)) ? (0 -% q) : q
    }

    /// Evaluates binary arithmetic/bitwise/comparison opcode `op` on `(l, r)` (integer or float).
    pub static fun evalBinOp(op: u32, l: i64, r: i64, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        if PlaygroundEvalFp.isFloatHandle(l) || PlaygroundEvalFp.isFloatHandle(r) {
            return PlaygroundEvalFp.evalFloatBinOp(op: op, l: l, r: r, &env)
        }
        switch op {
            case 45 { l < r ? 1 : 0 }
            case 46 { l > r ? 1 : 0 }
            case 48 { l == r ? 1 : 0 }
            case 49 { l != r ? 1 : 0 }
            case 50 { l <= r ? 1 : 0 }
            case 51 { l >= r ? 1 : 0 }
            case 52, 57, 75 { l +% r }
            case 53, 58, 76 { l -% r }
            case 54, 59, 77 { l *% r }
            case 55 { PlaygroundEvalOps.evalDivMod(isMod: false, l: l, r: r, &env) }
            case 56 { PlaygroundEvalOps.evalDivMod(isMod: true, l: l, r: r, &env) }
            case 65 { l & r }
            case 67 { l | r }
            case 69 { l ^ r }
            case 90, 95 { l << ((r as u64) & 63) }
            case 91, 96 { ((l as u64) >> ((r as u64) & 63)) as i64 }
            default { 0 }
        }
    }

    /// Applies assignment opcode `op` (`=`, `+=`, `-%=`, `*%=`, etc.) to `(cur, rhs)`.
    pub static fun applyAssign(op: u32, cur: i64, rhs: i64, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        if op == 47 { return rhs }
        if PlaygroundEvalFp.isFloatHandle(cur) || PlaygroundEvalFp.isFloatHandle(rhs) {
            return PlaygroundEvalFp.applyFloatAssign(op: op, cur: cur, rhs: rhs, &env)
        }
        switch op {
            case 79, 92 { cur +% rhs }
            case 80, 93 { cur -% rhs }
            case 81, 94 { cur *% rhs }
            case 82 { cur | rhs }
            case 83 { cur & rhs }
            case 84 { cur ^ rhs }
            case 95 { cur << ((rhs as u64) & 63) }
            default { ((cur as u64) >> ((rhs as u64) & 63)) as i64 }
        }
    }
}
