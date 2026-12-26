/// Binding table for the `al` ownership checker (Family 1 Slice P2c + BSOTA P1-A 64-bit Origin-Mask & Disjoint Subslices).
///
/// Layout inside stack-allocated `flags` (`256` `u32` words) and `state` (`40` `u32` words):
/// - `flags[0..127]`: per-binding flags (`bits 0..7`: `1` mutable, `2` consumed, `4` span, `8` linear,
///   `16` borrowed linear, `32` stack-local, `64` alias-tracked, `128` FFI raw-pointer borrow; `bits 8..31`: declaring token).
/// - `flags[128..223]`: 64-bit `originMask[0..47]` (`lo = flags[128 + 2*i]`, `hi = flags[129 + 2*i]`)
///   with sticky overflow bit `63` (`i < 63 ? (1 << i) : (1 << 63)`, and `i >= 48` sticky in 256-word slab).
/// - `flags[224..241]`: up to `6` disjoint-subslice descriptors (`3` words each: `w0 = bIdx | (kind<<8)`, `w1 = lo`, `w2 = hi`).
/// - `flags[242..253]`: in-loop back-edge fixpoint scratch (`242..249`: 4 pending `(bA, bB, tok)` pairs; `250..253`: 4 loop edges).
/// - `flags[254..255]`: pending subslice `(kind, lo, hi)` descriptor packed between `walkExpr` and `push`.
/// - `state[38..39]`: pending top-level expression 64-bit `originMask` (`lo`, `hi`).
proven mod compiler.verify.ownership_env

use compiler.ast.arena
use compiler.parser.cursor

native fun write(_ fd: i32, _ buf: Str, _ count: usize) -> i64

/// Flat, stack-allocated binding environment with scope truncation, branch merging, 64-bit origin masks, and slice intervals.
pub struct OwnershipEnv {
    pub static fun mutableFlag() -> u32 { 1 }
    pub static fun consumedFlag() -> u32 { 2 }
    pub static fun spanFlag() -> u32 { 4 }
    pub static fun stackLocalFlag() -> u32 { 32 }
    pub static fun aliasFlag() -> u32 { 64 }
    pub static fun ffiBorrowFlag() -> u32 { 128 }
    pub static fun notFound() -> u32 { 0xFFFF_FFFF }
    pub static fun stickyOriginBit() -> u64 { (1 as u64) << 63 }

    /// Exact origin bit for binding slot `slot`: `slot < 63 ? (1 << slot) : (1 << 63)`.
    pub static fun slotOriginBit(_ slot: usize) -> u64 {
        slot < 63 ? ((1 as u64) << (slot as u64)) : OwnershipEnv.stickyOriginBit()
    }

    /// Reads the 64-bit `originMask` of binding `idx` (`>= 48` yields sticky bit 63 in the 256-word slab).
    pub static fun getOrigin(_ flagTable: Span<u32>, idx: usize) -> u64 {
        if idx >= 48 { return OwnershipEnv.stickyOriginBit() }
        let off: usize = 128 +% (idx *% 2)
        if off +% 1 >= flagTable.count { return OwnershipEnv.slotOriginBit(idx) }
        let m: u64 = (flagTable[off] as u64) | ((flagTable[off +% 1] as u64) << 32)
        m != 0 ? m : OwnershipEnv.slotOriginBit(idx)
    }

    /// Writes the 64-bit `originMask` of binding `idx` (`< 48`).
    pub static fun setOrigin(flagTable: inout Span<u32>, idx: usize, mask: u64) {
        if idx >= 48 { return }
        let off: usize = 128 +% (idx *% 2)
        if off +% 1 < flagTable.count {
            flagTable[off] = (mask & 0xFFFF_FFFF) as u32
            flagTable[off +% 1] = ((mask >> 32) & 0xFFFF_FFFF) as u32
        }
    }

    /// Monotonically joins `mask` into binding `idx`'s 64-bit `originMask`; returns `true` iff it grew.
    pub static fun orOrigin(flagTable: inout Span<u32>, idx: usize, mask: u64) -> bool {
        if idx >= 48 || mask == 0 { return false }
        let prev: u64 = OwnershipEnv.getOrigin(flagTable, idx: idx)
        let next: u64 = prev | mask
        if next == prev { return false }
        OwnershipEnv.setOrigin(&flagTable, idx: idx, mask: next)
        true
    }

    /// Parses a small non-negative decimal `intLiteral` token (`< 2^30`), returning `0xFFFF_FFFF` otherwise.
    pub static fun parseSmallDec(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32) -> u32 {
        if node == 0 || AstArena.nodeKind(ast, node) != AstKind.intLiteral() { return 0xFFFF_FFFF }
        let tok: u32 = AstArena.nodeToken(ast, node)
        if (tok as usize) >= tokens.count || tokenKind(tokens[tok as usize]) != 26 { return 0xFFFF_FFFF }
        let off: usize = tokenOffset(tokens[tok as usize])
        let len: usize = tokenLength(tokens[tok as usize])
        if len == 0 || len > 8 || off +% len > src.count { return 0xFFFF_FFFF }
        var acc: u32 = 0
        for i in 0..len {
            let b: u8 = src[off +% i]
            if b != 95 {
                if b < 48 || b > 57 { return 0xFFFF_FFFF }
                acc = acc *% 10 +% ((b - 48) as u32)
            }
        }
        acc
    }

    private static fun identHash30(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32) -> u32 {
        AstArena.nodeKind(ast, node) == AstKind.ident()
            ? ((OwnershipEnv.nameHash(src, tokens, tok: AstArena.nodeToken(ast, node)) as u32) & 0x3FFF_FFFF) : 0
    }

    private static fun fillSliceBounds(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, loN: u32, hiN: u32,
        flagTable: inout Span<u32>, state: inout Span<u32>, mask: u64
    ) {
        let cLo: u32 = OwnershipEnv.parseSmallDec(src, tokens, ast, node: loN)
        let cHi: u32 = OwnershipEnv.parseSmallDec(src, tokens, ast, node: hiN)
        if cLo != 0xFFFF_FFFF && cHi != 0xFFFF_FFFF {
            OwnershipEnv.setPendingOriginAndSlice(&flagTable, &state, mask: mask, sliceKind: 1, lo: cLo, hi: cHi +% (AstArena.nodeAux(ast, node) != 0 ? 1 : 0))
            return
        }
        if AstArena.nodeKind(ast, loN) == AstKind.member() && AstArena.nodeKind(ast, AstArena.nodeA(ast, loN)) == AstKind.ident() {
            let rH: u32 = (OwnershipEnv.nameHash(src, tokens, tok: AstArena.nodeToken(ast, AstArena.nodeA(ast, loN))) as u32) & 0x3FFF_FFFF
            let fH: u32 = (OwnershipEnv.nameHash(src, tokens, tok: AstArena.nodeToken(ast, loN)) as u32) & 0x3FFF_FFFF
            OwnershipEnv.setPendingOriginAndSlice(&flagTable, &state, mask: mask, sliceKind: 3, lo: rH, hi: fH)
            return
        }
        let sLo: u32 = OwnershipEnv.identHash30(src, tokens, ast, node: loN)
        let sHi: u32 = OwnershipEnv.identHash30(src, tokens, ast, node: hiN)
        OwnershipEnv.setPendingOriginAndSlice(&flagTable, &state, mask: mask, sliceKind: (sLo != 0 || sHi != 0) ? 2 : 0, lo: sLo, hi: sHi)
    }

    /// Stores pending top-level expression origin + extracts optional constant/symbolic/layout-field subslice interval.
    pub static fun setPendingOriginFromSlice(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32,
        flagTable: inout Span<u32>, state: inout Span<u32>, mask: u64
    ) {
        let off = AstArena.nodeB(ast, node) as usize
        if mask != 0 && AstArena.nodeKind(ast, node) == AstKind.sliceExpression() && off +% 1 < extra.count {
            OwnershipEnv.fillSliceBounds(src, tokens, ast, node: node, loN: extra[off], hiN: extra[off +% 1], &flagTable, &state, mask: mask)
            return
        }
        OwnershipEnv.setPendingOriginAndSlice(&flagTable, &state, mask: mask, sliceKind: 0, lo: 0, hi: 0)
    }

    private static fun isPrimIntTypeName(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenMatches(src, tok, b"u8") || AstArena.tokenMatches(src, tok, b"u16") || AstArena.tokenMatches(src, tok, b"u32") || AstArena.tokenMatches(src, tok, b"u64") || AstArena.tokenMatches(src, tok, b"usize")
            || AstArena.tokenMatches(src, tok, b"i8") || AstArena.tokenMatches(src, tok, b"i16") || AstArena.tokenMatches(src, tok, b"i32") || AstArena.tokenMatches(src, tok, b"i64") || AstArena.tokenMatches(src, tok, b"isize")
    }

    /// Returns `true` iff `tok` is a compiler builtin hint or primitive scalar type name (`u8..isize`/`f32`/`f64`).
    pub static fun isBuiltinHint(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x796C656B696C, len: 6) || AstArena.tokenIsWord(src, tok, 0x796C656B696C6E75, len: 8)
            || AstArena.tokenIsWord(src, tok, 0x746365707865, len: 6) || AstArena.tokenIsWord(src, tok, 0x65726975716572, len: 7)
            || AstArena.tokenIsWord(src, tok, 0x7463656C666572, len: 7) || AstArena.tokenIsWord(src, tok, 0x747265737361, len: 6)
            || AstArena.tokenIsWord(src, tok, 0x6C696166, len: 4) || AstArena.tokenMatches(src, tok, b"f32")
            || AstArena.tokenMatches(src, tok, b"f64") || OwnershipEnv.isPrimIntTypeName(src, tok)
    }

    /// Stores pending top-level expression origin + optional subslice interval (`kind`: `0`=none, `1`=const `[lo,hi)`, `2`=sym `[loH,hiH)`).
    pub static fun setPendingOriginAndSlice(flagTable: inout Span<u32>, state: inout Span<u32>, mask: u64, sliceKind: u32, lo: u32, hi: u32) {
        if state.count >= 40 {
            state[38] = (mask & 0xFFFF_FFFF) as u32
            state[39] = ((mask >> 32) & 0xFFFF_FFFF) as u32
        }
        if flagTable.count >= 256 {
            flagTable[254] = sliceKind != 0 ? ((sliceKind & 3) | ((lo & 0x3FFF_FFFF) << 2)) : 0
            flagTable[255] = sliceKind != 0 ? hi : 0
        }
    }

    /// Reads and clears the pending expression `originMask` from `state[38..39]`.
    pub static fun takePendingOrigin(state: inout Span<u32>) -> u64 {
        if state.count < 40 { return 0 }
        let m: u64 = (state[38] as u64) | ((state[39] as u64) << 32)
        state[38] = 0
        state[39] = 0
        m
    }

    private static fun recordSliceForBinding(flagTable: inout Span<u32>, idx: usize) {
        if flagTable.count < 256 { return }
        let wLo: u32 = flagTable[254]
        let hi: u32 = flagTable[255]
        flagTable[254] = 0
        flagTable[255] = 0
        let kind: u32 = wLo & 3
        let lo: u32 = wLo >> 2
        if kind == 0 || idx >= 128 { return }
        for slot in 0..6 {
            let off: usize = 224 +% (slot *% 3)
            let cur: u32 = flagTable[off]
            if cur == 0 || (cur & 0xFF) == (idx as u32) {
                flagTable[off] = (idx as u32) | (kind << 8)
                flagTable[off +% 1] = lo
                flagTable[off +% 2] = hi
                return
            }
        }
    }

    private static fun findSliceSlot(_ flagTable: Span<u32>, idx: usize) -> usize {
        if flagTable.count < 242 || idx >= 128 { return 0xFFFF }
        for slot in 0..6 {
            let off: usize = 224 +% (slot *% 3)
            let w: u32 = flagTable[off]
            if w != 0 && (w & 0xFF) == (idx as u32) { return off }
        }
        0xFFFF
    }

    /// Returns `true` iff bindings `bA` and `bB` are proven-disjoint subslices (`[loA, hiA)` vs `[loB, hiB)`).
    pub static fun slicesProvablyDisjoint(_ flagTable: Span<u32>, bA: usize, bB: usize) -> bool {
        let offA: usize = OwnershipEnv.findSliceSlot(flagTable, idx: bA)
        let offB: usize = OwnershipEnv.findSliceSlot(flagTable, idx: bB)
        if offA == 0xFFFF || offB == 0xFFFF { return false }
        let kA: u32 = (flagTable[offA] >> 8) & 3
        if kA != ((flagTable[offB] >> 8) & 3) { return false }
        OwnershipEnv.sliceRangesDisjoint(kA, loA: flagTable[offA +% 1], hiA: flagTable[offA +% 2], loB: flagTable[offB +% 1], hiB: flagTable[offB +% 2])
    }

    private static fun sliceRangesDisjoint(_ k: u32, loA: u32, hiA: u32, loB: u32, hiB: u32) -> bool {
        if k == 1 { return loA <= hiA && loB <= hiB && (hiA <= loB || hiB <= loA) }
        if k == 3 { return loA != 0 && loA == loB && hiA != hiB }
        k == 2 && ((hiA != 0 && hiA == loB) || (hiB != 0 && hiB == loA))
    }

    /// Clears loop-carried call/edge scratch slots `flags[242..253]` when outside loops.
    pub static fun clearLoopScratch(flagTable: inout Span<u32>) {
        if flagTable.count < 254 { return }
        for i in 242..254 { flagTable[i] = 0 }
    }

    /// Records a non-conflicting in-loop exclusive binding pair `(bA, bB, tok)` for back-edge re-verification.
    pub static fun recordLoopPair(flagTable: inout Span<u32>, bA: u32, bB: u32, tok: u32) {
        if flagTable.count < 254 || bA >= 128 || bB >= 128 { return }
        let packed: u32 = ((bA & 0xFF) | ((bB & 0xFF) << 8)) | 0x0001_0000
        for slot in 0..4 {
            let off: usize = 242 +% (slot *% 2)
            if flagTable[off] == 0 || flagTable[off] == packed {
                flagTable[off] = packed
                flagTable[off +% 1] = tok
                return
            }
        }
    }

    private static fun recordLoopEdge(flagTable: inout Span<u32>, dst: usize, srcMask: u64) {
        let tag: u32 = ((dst as u32) & 0x7F) | ((((srcMask & 0xFFFF_FFFF) != 0 ? 1 : 2) as u32) << 24)
        for slot in 0..4 {
            let entry: u32 = flagTable[250 +% slot]
            if entry == 0 || (entry & 0x7F) == (dst as u32) {
                if entry == 0 { flagTable[250 +% slot] = tag }
                return
            }
        }
        let _w: bool = OwnershipEnv.orOrigin(&flagTable, idx: dst, mask: OwnershipEnv.stickyOriginBit())
    }

    private static fun stepLoopClosure(flagTable: inout Span<u32>) -> bool {
        var changed = false
        for slot in 0..4 {
            let entry: u32 = flagTable[250 +% slot]
            if entry == 0 { break }
            let d = (entry & 0x7F) as usize
            let dm: u64 = OwnershipEnv.getOrigin(flagTable, idx: d)
            for bit in 0..48 {
                if ((dm >> (bit as u64)) & 1) != 0 && bit != d
                    && OwnershipEnv.orOrigin(&flagTable, idx: d, mask: OwnershipEnv.getOrigin(flagTable, idx: bit))
                {
                    changed = true
                }
            }
        }
        changed
    }

    /// Records a loop assignment edge `src -> dst` and runs bounded `<= 4`-pass monotonic origin fixpoint widening.
    pub static fun propagateLoopEdge(
        _ src: Span<u8>, _ tokens: Span<u64>, flagTable: inout Span<u32>, dst: usize, srcMask: u64,
        state: inout Span<u32>
    ) {
        if flagTable.count < 254 || dst >= 48 || srcMask == 0 { return }
        let _g: bool = OwnershipEnv.orOrigin(&flagTable, idx: dst, mask: srcMask)
        OwnershipEnv.recordLoopEdge(&flagTable, dst: dst, srcMask: srcMask)
        for pass in 0..4 {
            if !OwnershipEnv.stepLoopClosure(&flagTable) { break }
            if pass == 3 { let _sw: bool = OwnershipEnv.orOrigin(&flagTable, idx: dst, mask: OwnershipEnv.stickyOriginBit()) }
        }
        for slot in 0..4 {
            let off: usize = 242 +% (slot *% 2)
            let packed: u32 = flagTable[off]
            if packed == 0 { continue }
            let bA = (packed & 0xFF) as usize
            let bB = ((packed >> 8) & 0xFF) as usize
            if (OwnershipEnv.getOrigin(flagTable, idx: bA) & OwnershipEnv.getOrigin(flagTable, idx: bB)) != 0
                && !OwnershipEnv.slicesProvablyDisjoint(flagTable, bA: bA, bB: bB)
            {
                OwnershipEnv.failAt(src, tokens, tok: flagTable[off +% 1], code: OwnershipEnv.codeExclusive(), &state)
                flagTable[off] = 0
            }
        }
    }

    /// Returns the `SemaMeta` `Span<T>` code for a `Span` owner token (`Span` followed by `< T >`), or `0` if unknown.
    pub static fun spanTypeFromOwner(_ src: Span<u8>, _ tokens: Span<u64>, ownerTok: u32) -> u32 {
        let ot = ownerTok as usize
        if ot +% 2 >= tokens.count || !AstArena.tokenIsWord(src, tokens[ot], 0x6E617053, len: 4) { return 0 }
        let et: u64 = tokens[ot +% 2]
        if AstArena.tokenIsWord(src, et, 0x3875, len: 2) { return 10 }
        if AstArena.tokenIsWord(src, et, 0x323375, len: 3) { return 11 }
        if AstArena.tokenIsWord(src, et, 0x343675, len: 3) { return 12 }
        if AstArena.tokenIsWord(src, et, 0x323369, len: 3) { return 21 }
        if AstArena.tokenIsWord(src, et, 0x343669, len: 3) { return 22 }
        if AstArena.tokenIsWord(src, et, 0x323366, len: 3) { return 23 }
        if AstArena.tokenIsWord(src, et, 0x343666, len: 3) { return 24 }
        if AstArena.tokenIsWord(src, et, 0x657A697375, len: 5) { return 28 }
        if AstArena.tokenIsWord(src, et, 0x363175, len: 3) { return 29 }
        0
    }

    /// Returns `true` iff `fty` is any `Span<T>` sema type code.
    pub static fun isSpanSemaType(_ fty: u32) -> bool {
        fty == 10 || fty == 11 || fty == 12 || (fty >= 21 && fty <= 24) || fty == 28 || fty == 29 || (fty >= 43 && fty <= 45)
    }

    pub static fun isSpanMetaMember(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32) -> bool {
        if (tok as usize) >= tokens.count { return false }
        let t: u64 = tokens[tok as usize]
        AstArena.tokenMatches(src, t, b"count") || AstArena.tokenMatches(src, t, b"ptr") || AstArena.tokenMatches(src, t, b"rawPtr") || AstArena.tokenMatches(src, t, b"utf8") || AstArena.tokenMatches(src, t, b"isEmpty")
    }

    /// Returns `true` iff `callee` creates a fresh disjoint `Span` (`Span(...)`, `OutputSpan(...)`, `.allocate`, `.splitAt`).
    pub static fun isFreshSpanAlloc(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32) -> bool {
        let ck: u32 = AstArena.nodeKind(ast, callee)
        let tok: u32 = AstArena.nodeToken(ast, callee)
        if (tok as usize) >= tokens.count { return false }
        let t: u64 = tokens[tok as usize]
        if ck == AstKind.ident() { return AstArena.tokenIsWord(src, t, 0x6E617053, len: 4) || AstArena.tokenMatches(src, t, b"OutputSpan") || AstArena.tokenMatches(src, t, b"OutputRawSpan") }
        ck == AstKind.member() && (AstArena.tokenMatches(src, t, b"allocate") || AstArena.tokenMatches(src, t, b"splitAt"))
    }

    /// Returns the span flag when `typeToken` names `Span`, else `0`.
    pub static fun spanFlagFor(_ src: Span<u8>, _ tokens: Span<u64>, typeToken: u32) -> u32 {
        ((typeToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[typeToken as usize], 0x6E617053, len: 4)) ? OwnershipEnv.spanFlag() : 0
    }

    pub static fun isWritable(_ f: u32) -> bool { (f & 3) == OwnershipEnv.mutableFlag() }

    pub static fun fail(state: inout Span<u32>) {
        if state.count >= 2 { state[1] +%= 1 }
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
    pub static fun declToken(_ f: u32) -> u32 { f >> 8 }

    private static fun writeMessageHi(code: u32) {
        if code == 7 { OwnershipEnv.writeStr(": linear value is never consumed before it goes out of scope: '", count: 63) }
        else if code == 8 { OwnershipEnv.writeStr(": linear value is consumed on some branches but not others: '", count: 61) }
        else if code == 9 { OwnershipEnv.writeStr(": linear value is only borrowed here, so it cannot be consumed: '", count: 65) }
        else if code == 10 { OwnershipEnv.writeStr(": this declaration would hide a linear value that is still owned: '", count: 67) }
        else if code == 11 { OwnershipEnv.writeStr(": assigning over a linear value that was never consumed: '", count: 58) }
        else { OwnershipEnv.writeStr(": struct initializer field count or label mismatch for '", count: 56) }
    }

    private static fun writeMessage(code: u32) {
        if code == 1 { OwnershipEnv.writeStr(": cannot write to a 'let', a by-value parameter, a borrowing 'self', or an unknown name: '", count: 90) }
        else if code == 2 { OwnershipEnv.writeStr(": use of a value after 'consume' / 'move' (or after a consuming call): '", count: 72) }
        else if code == 3 { OwnershipEnv.writeStr(": exclusivity violation: overlapping access in one call to '", count: 60) }
        else if code == 4 { OwnershipEnv.writeStr(": unbound identifier '", count: 22) }
        else if code == 5 { OwnershipEnv.writeStr(": closure, 'if', 'switch' and 'do' expressions are not supported by the self-hosted compiler: '", count: 95) }
        else if code == 6 { OwnershipEnv.writeStr(": a value of the enclosing scope cannot be consumed inside a loop: '", count: 68) }
        else { OwnershipEnv.writeMessageHi(code: code) }
    }

    private static fun writeBytes(_ src: Span<u8>, offset: usize, count: usize) {
        if count == 0 || offset > src.count || count > src.count - offset { return }
        let piece: Span<u8> = src[offset..(offset + count)]
        let _w: i64 = write(2, piece.ptr, count)
    }

    private static fun writeStr(_ text: Str, count: usize) { let _w: i64 = write(2, text, count) }

    private static fun writeU32(_ value: u32) {
        var digits = Span<u8>(stack: 12)
        var v: u32 = value
        var n: usize = 0
        for n < 10 limit 10 {
            digits[9 -% n] = (48 +% (v % 10)) as u8
            v = v / 10
            n +%= 1
            if v == 0 { break }
        }
        if n <= 10 { OwnershipEnv.writeBytes(digits, offset: 10 - n, count: n) }
    }

    /// Records one ownership error at token `tok` and prints `al check: line N: message 'name'` to stderr.
    pub static fun failAt(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32, code: u32, state: inout Span<u32>) {
        OwnershipEnv.fail(&state)
        if (tok as usize) >= tokens.count { return }
        let off: usize = tokenOffset(tokens[tok as usize])
        var line: u32 = 1
        for i in 0..(off <= src.count ? off : src.count) { if src[i] == 10 { line +%= 1 } }
        OwnershipEnv.writeStr("al check: line ", count: 15)
        OwnershipEnv.writeU32(line)
        OwnershipEnv.writeMessage(code: code)
        OwnershipEnv.writeBytes(src, offset: off, count: tokenLength(tokens[tok as usize]))
        OwnershipEnv.writeStr("'\n", count: 2)
    }

    pub static fun nameHash(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32) -> u64 {
        (tok as usize) < tokens.count ? AstArena.tokenHash(src, tokens[tok as usize]) : 0
    }

    /// Pushes a binding named by token `tok` and stamps its 64-bit `originMask` + optional subslice interval.
    pub static fun push(
        _ src: Span<u8>, _ tokens: Span<u64>, tok: u32, flags: u32, owner: u32,
        names: inout Span<u64>, flagTable: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>
    ) {
        let pendingOrig: u64 = OwnershipEnv.takePendingOrigin(&state)
        let n = state[0] as usize
        if n >= 128 || n >= names.count || n >= flagTable.count || n >= owners.count {
            OwnershipEnv.fail(&state)
            return
        }
        let isSpan: bool = (flags & OwnershipEnv.spanFlag()) != 0
        let aliasBit: u32 = (isSpan || pendingOrig != 0) ? OwnershipEnv.aliasFlag() : 0
        names[n] = OwnershipEnv.nameHash(src, tokens, tok: tok)
        flagTable[n] = ((flags | aliasBit) & 0xFF) | ((tok & 0xFF_FFFF) << 8)
        owners[n] = owner
        OwnershipEnv.setOrigin(&flagTable, idx: n, mask: pendingOrig != 0 ? pendingOrig : OwnershipEnv.slotOriginBit(n))
        OwnershipEnv.recordSliceForBinding(&flagTable, idx: n)
        state[0] = (n +% 1) as u32
    }

    pub static fun find(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32, _ names: Span<u64>, _ state: Span<u32>) -> u32 {
        let h: u64 = OwnershipEnv.nameHash(src, tokens, tok: tok)
        var i = state[0] as usize
        for i > 0 limit names.count {
            i -%= 1
            if i < names.count && names[i] == h { return i as u32 }
        }
        OwnershipEnv.notFound()
    }

    pub static fun snapshot(_ flagTable: Span<u32>, count: usize, out: inout Span<u32>) {
        let n: usize = count <= out.count && count <= flagTable.count ? count : 0
        for i in 0..n { out[i] = flagTable[i] }
    }

    pub static fun restore(flagTable: inout Span<u32>, count: usize, _ saved: Span<u32>) {
        let n: usize = count <= saved.count && count <= flagTable.count ? count : 0
        for i in 0..n { flagTable[i] = saved[i] }
    }

    pub static fun mergeConsumed(flagTable: inout Span<u32>, count: usize, _ other: Span<u32>) {
        let n: usize = count <= other.count && count <= flagTable.count ? count : 0
        let mask: u32 = OwnershipEnv.consumedFlag() | OwnershipEnv.stackLocalFlag() | OwnershipEnv.aliasFlag() | OwnershipEnv.ffiBorrowFlag()
        for i in 0..n { flagTable[i] = flagTable[i] | (other[i] & mask) }
    }

    pub static fun consumedSince(_ flagTable: Span<u32>, count: usize, _ before: Span<u32>) -> bool {
        let n: usize = count <= before.count && count <= flagTable.count ? count : 0
        for i in 0..n {
            if (flagTable[i] & OwnershipEnv.consumedFlag()) != 0 && (before[i] & OwnershipEnv.consumedFlag()) == 0 { return true }
        }
        false
    }

    pub static fun placeRoot(_ ast: Span<u32>, _ node: u32) -> u32 {
        var cur: u32 = node
        for cur != 0 limit 16 {
            let k: u32 = AstArena.nodeKind(ast, cur)
            if k == AstKind.ident() { return cur }
            if k != AstKind.member() && k != AstKind.index() && !(k == AstKind.unary() && AstArena.nodeAux(ast, cur) == 54) { return 0 }
            cur = AstArena.nodeA(ast, cur)
        }
        0
    }

    pub static fun ownerToken(_ ast: Span<u32>, typeNode: u32, initNode: u32) -> u32 {
        if typeNode != 0 && AstArena.nodeKind(ast, typeNode) == AstKind.typeReference() { return AstArena.nodeToken(ast, typeNode) }
        if initNode != 0 && AstArena.nodeKind(ast, initNode) == AstKind.call() {
            let callee: u32 = AstArena.nodeA(ast, initNode)
            if AstArena.nodeKind(ast, callee) == AstKind.ident() { return AstArena.nodeToken(ast, callee) }
            if AstArena.nodeKind(ast, callee) == AstKind.member() && AstArena.nodeKind(ast, AstArena.nodeA(ast, callee)) == AstKind.ident() {
                return AstArena.nodeToken(ast, AstArena.nodeA(ast, callee))
            }
        }
        0xFFFF_FFFF
    }
}

test "OwnershipEnv 64-bit originMask, ffiBorrowFlag, sticky bit 63, and disjoint subslice invariants hold" {
    expect(OwnershipEnv.isWritable(OwnershipEnv.mutableFlag()) && !OwnershipEnv.isWritable(0) && OwnershipEnv.ffiBorrowFlag() == 128 && (OwnershipEnv.ffiBorrowFlag() & OwnershipEnv.aliasFlag()) == 0)
    expect(OwnershipEnv.slotOriginBit(0) == 1 && OwnershipEnv.slotOriginBit(63) == OwnershipEnv.stickyOriginBit())
    expect(OwnershipEnv.slotOriginBit(99) == OwnershipEnv.stickyOriginBit())
    var fl = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 40)
    OwnershipEnv.setOrigin(&fl, idx: 2, mask: 5)
    expect(OwnershipEnv.orOrigin(&fl, idx: 2, mask: 8) && OwnershipEnv.getOrigin(fl, idx: 2) == 13)
    OwnershipEnv.setPendingOriginAndSlice(&fl, &st, mask: 1, sliceKind: 1, lo: 3072, hi: 4096)
    fl[224] = 1 | (1 << 8)
    fl[225] = 3072
    fl[226] = 4096
    fl[227] = 2 | (1 << 8)
    fl[228] = 4096
    fl[229] = 5120
    expect(OwnershipEnv.slicesProvablyDisjoint(fl, bA: 1, bB: 2))
}
