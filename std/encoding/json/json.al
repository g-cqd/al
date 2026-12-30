/// Single-pass, iterative, strict RFC 8259 + RFC 3629 JSON tape parser fused with Stage-1 64-byte SIMD
/// `JSONBitmaskCursor` (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// let doc: Span<u8> = #"{"ok":true}"#
/// var tape = Span<u64>(stack: 16)
/// var stk = Span<u32>(stack: 16)
/// expect((JSONTape.parse(doc, &tape, &stk, maxDepth: 8) >> 32) == JSONStatus.ok)
/// ```
proven mod al.std.encoding.json.json

use al.std.core.tape
use al.std.encoding.json.json_scan
use al.std.text.json_simd
use al.std.text.text_stream
use al.std.text.utf8

/// Compact diagnostic summary of a `JSONTape.parse` run (`Equatable`, `TextOutputStreamable`, `Sendable`, `0`-alloc).
pub struct JSONTapeStats: Equatable, TextOutputStreamable, Sendable {
    /// Parse outcome code (`JSONStatus.*`).
    pub let status: u64
    /// Total tape slots emitted.
    pub let slots: usize
    /// Nesting depth ceiling used during parsing.
    pub let maxDepth: usize
    /// Returns `true` iff `status == JSONStatus.ok`.
    pub var isOk: bool spec { effects no_alloc, no_recursion } { self.status == JSONStatus.ok }
    private static fun statusName(_ code: u64) -> Span<u8> spec { effects no_alloc, no_recursion } {
        code == 0 ? b"ok" : (code == 1 ? b"invalid" : (code == 2 ? b"tooDeep" : (code == 3 ? b"tapeFull" : b"tooLarge")))
    }
    /// `TextOutputStreamable`: formats `"JSONTape(status=<st>, slots=<n>, maxDepth=<d>)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool spec { effects no_alloc, no_recursion } {
        var sb = Span<u8>(stack: 24)
        var db = Span<u8>(stack: 24)
        let sn: usize = TextFormatBuf.formatU64(self.slots as u64, into: &sb)
        let dn: usize = TextFormatBuf.formatU64(self.maxDepth as u64, into: &db)
        out.write(text: b"JSONTape(status=") && out.write(text: JSONTapeStats.statusName(self.status))
            && out.write(text: b", slots=") && out.write(text: sb[0..sn])
            && out.write(text: b", maxDepth=") && out.write(text: db[0..dn]) && out.write(text: b")")
    }
}

/// Value kinds stored in the top 4 bits of each `JSONTape` slot.
pub struct JSONKind: Sendable {
    /// JSON `null` literal (`0`).
    pub static let null: u8 = 0
    /// JSON `false` boolean (`1`).
    pub static let boolFalse: u8 = 1
    /// JSON `true` boolean (`2`).
    pub static let boolTrue: u8 = 2
    /// JSON number (`3`).
    pub static let number: u8 = 3
    /// JSON string (`4`).
    pub static let string: u8 = 4
    /// JSON object container (`5`).
    pub static let object: u8 = 5
    /// JSON array container (`6`).
    pub static let array: u8 = 6
}

/// Parse outcome codes (high 32 bits of `JSONTape.parse`'s result).
pub struct JSONStatus: Sendable {
    /// Document parsed cleanly (`0`).
    pub static let ok: u64 = 0
    /// Document violated RFC 8259 grammar or RFC 3629 UTF-8 (`1`).
    pub static let invalid: u64 = 1
    /// Container nesting exceeded `maxDepth` (`2`).
    pub static let tooDeep: u64 = 2
    /// Caller-supplied tape ran out of slots (`3`).
    pub static let tapeFull: u64 = 3
    /// Input exceeded the 26-bit scalar length or 32-bit offset ceiling (`4`).
    pub static let tooLarge: u64 = 4
}

/// Register-resident Stage-2 state machine cursor + current 64-byte block masks.
private struct JSONParseState: Sendable {
    var slots: usize
    var depth: usize
    var curCount: u32
    var curTag: u8
    /// `0` = value, `1` = after value, `2` = object key or `}`, `3` = object key after `,`, `4` = array value or `]`, `5` = colon.
    var state: u8
    var inLongStr: bool
    var openStrStart: usize
    var skipUntil: usize
    var maxDepth: usize
    var base: usize
    var tokBits: u64
    var closeM: u64
    var bsInStr: u64
}

/// Single-pass, iterative, strict (RFC 8259 + RFC 3629) SIMD-fused tape builder in caller-provided storage.
pub struct JSONTape: Sendable {
    private static fun result(_ status: u64, _ slots: usize) -> u64 spec { effects no_alloc, no_recursion } {
        (status << 32) | (slots as u64)
    }

    @inline(always)
    private static fun closeContainer(st: inout JSONParseState, tape: inout Span<u64>, stack: inout Span<u32>) -> u64
    spec { effects no_alloc, no_recursion; requires tape.count <= 1_000_000_000 && stack.count <= 2_000_000_000 } {
        if st.depth == 0 || st.depth > 1_000_000 || (st.depth - 1) * 2 + 1 >= stack.count { return JSONStatus.invalid }
        if st.curCount > 268_435_455 { return JSONStatus.tooLarge }
        let open = stack[(st.depth - 1) * 2] as usize
        if open >= tape.count { return JSONStatus.invalid }
        tape[open] = TapeSlot.packContainer(st.curTag as u64, count: st.curCount as u64, next: st.slots as u64)
        st.depth -= 1
        if st.depth > 0 {
            let pIdx: usize = (st.depth - 1) * 2
            let pOpen = stack[pIdx] as usize
            if pOpen >= tape.count { return JSONStatus.invalid }
            let pCnt: u32 = stack[pIdx + 1]
            if pCnt >= 268_435_455 { return JSONStatus.tooLarge }
            st.curCount = pCnt + 1
            st.curTag = (tape[pOpen] >> 60) as u8
        } else {
            st.curCount = 0
            st.curTag = 0
        }
        JSONStatus.ok
    }

    @inline(always)
    private static fun openContainer(c: u8, st: inout JSONParseState, tape: inout Span<u64>, stack: inout Span<u32>) -> u64
    spec { effects no_alloc, no_recursion; requires tape.count <= 1_000_000_000 && stack.count <= 2_000_000_000 } {
        if st.maxDepth > 1_000_000 || TapeDepth.isExceeding(deepest: (st.depth + 1) as i64, limit: st.maxDepth as i64) { return JSONStatus.tooDeep }
        if st.slots >= tape.count { return JSONStatus.tapeFull }
        if st.depth * 2 + 1 >= stack.count { return JSONStatus.tooDeep }
        if st.depth > 0 { stack[(st.depth - 1) * 2 + 1] = st.curCount }
        let tag: u8 = c == '{' ? 5 : 6
        tape[st.slots] = TapeSlot.packContainer(tag as u64, count: 0, next: 0)
        stack[st.depth * 2] = st.slots as u32
        stack[st.depth * 2 + 1] = 0
        st.slots += 1
        st.depth += 1
        st.curCount = 0
        st.curTag = tag
        st.state = c == '{' ? 2 : 4
        JSONStatus.ok
    }

    @inline(always)
    private static fun emitScalarChecked(tag: u64, offset: usize, len: usize, flags: u64, st: inout JSONParseState, tape: inout Span<u64>) -> u64
    spec { effects no_alloc, no_recursion; requires tape.count <= 1_000_000_000 } {
        if st.slots >= tape.count { return JSONStatus.tapeFull }
        if len > 67_108_863 { return JSONStatus.tooLarge }
        tape[st.slots] = TapeSlot.packScalar(tag, offset: offset as u64, length: len as u64, flags: flags)
        st.slots += 1
        JSONStatus.ok
    }

    @inline(always)
    private static fun finishValueComma(_ buf: Span<u8>, st: inout JSONParseState) -> u64
    spec { effects no_alloc, no_recursion; requires buf.count <= 1_000_000_000 } {
        if st.depth > 0 {
            if st.curCount >= 268_435_455 { return JSONStatus.tooLarge }
            st.curCount += 1
            if st.tokBits != 0 {
                let np: usize = st.base +% (Bits.trailingZeros64(st.tokBits) as usize)
                if np < buf.count && buf[np] == ',' {
                    st.tokBits &= st.tokBits -% 1
                    st.state = st.curTag == 5 ? 3 : 0
                    return JSONStatus.ok
                }
            }
        }
        st.state = 1
        JSONStatus.ok
    }

    @inline(always)
    private static fun continueLongString(_ buf: Span<u8>, length n: usize, st: inout JSONParseState, tape: inout Span<u64>) -> u64
    spec { effects no_alloc, no_recursion; requires n <= buf.count && buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000 } {
        var endPos: usize = 0
        var flags: u64 = 0
        if st.bsInStr != 0 {
            if st.openStrStart >= n { return JSONStatus.invalid }
            let sc: u64 = JSONScan.scanString(buf, from: st.openStrStart, end: n)
            if sc == 0 { return JSONStatus.invalid }
            let after = (sc >> 1) as usize
            endPos = after - 1
            flags = sc & 1
            st.skipUntil = after
        } else if st.closeM != 0 {
            endPos = st.base +% (Bits.trailingZeros64(st.closeM) as usize)
        } else {
            return JSONStatus.ok
        }
        let strOff: usize = st.openStrStart + 1
        if endPos < strOff { return JSONStatus.invalid }
        let rc: u64 = JSONTape.emitScalarChecked(tag: 4, offset: strOff, len: endPos - strOff, flags: flags, &st, &tape)
        if rc != JSONStatus.ok { return rc }
        st.inLongStr = false
        if st.state == 2 || st.state == 3 {
            st.state = 5
            return JSONStatus.ok
        }
        if st.depth > 0 {
            if st.curCount >= 268_435_455 { return JSONStatus.tooLarge }
            st.curCount += 1
        }
        st.state = 1
        JSONStatus.ok
    }

    @inline(always)
    private static fun parseQuotedSlow(_ buf: Span<u8>, length n: usize, pos: usize, isKey: bool, st: inout JSONParseState, tape: inout Span<u64>) -> u64
    spec { effects no_alloc, no_recursion; requires pos < n && n <= buf.count && buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000 } {
        let sc: u64 = JSONScan.scanString(buf, from: pos, end: n)
        if sc == 0 { return JSONStatus.invalid }
        let after = (sc >> 1) as usize
        let rc: u64 = JSONTape.emitScalarChecked(tag: 4, offset: pos + 1, len: after - pos - 2, flags: sc & 1, &st, &tape)
        if rc != JSONStatus.ok { return rc }
        if after >= st.base +% 64 {
            st.skipUntil = after
            st.tokBits = 0
        } else if after >= st.base {
            st.tokBits &= 0xFFFF_FFFF_FFFF_FFFF << ((after - st.base) as u64)
        }
        if isKey {
            st.state = 5
            return JSONStatus.ok
        }
        JSONTape.finishValueComma(buf, &st)
    }

    @inline(always)
    private static fun parseQuotedToken(_ buf: Span<u8>, length n: usize, bit: u64, pos: usize, isKey: bool, st: inout JSONParseState, tape: inout Span<u64>) -> u64
    spec { effects no_alloc, no_recursion; requires pos < n && n <= buf.count && buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000 } {
        let afterOpen: u64 = bit < 63 ? (0xFFFF_FFFF_FFFF_FFFF << (bit +% 1)) : 0
        let nc: u64 = st.closeM & afterOpen
        if nc != 0 && (st.bsInStr & ((nc -% 1) & afterOpen)) == 0 {
            let cPos: usize = st.base +% (Bits.trailingZeros64(nc) as usize)
            let rc: u64 = JSONTape.emitScalarChecked(tag: 4, offset: pos + 1, len: cPos - pos - 1, flags: 0, &st, &tape)
            if rc != JSONStatus.ok { return rc }
            if !isKey { return JSONTape.finishValueComma(buf, &st) }
            if st.tokBits != 0 {
                let cp: usize = st.base +% (Bits.trailingZeros64(st.tokBits) as usize)
                if cp >= n || buf[cp] != ':' { return JSONStatus.invalid }
                st.tokBits &= st.tokBits -% 1
                st.state = 0
                return JSONStatus.ok
            }
            st.state = 5
            return JSONStatus.ok
        }
        if nc == 0 && (st.bsInStr & afterOpen) == 0 {
            st.openStrStart = pos
            st.inLongStr = true
            st.tokBits = 0
            return JSONStatus.ok
        }
        JSONTape.parseQuotedSlow(buf, length: n, pos: pos, isKey: isKey, &st, &tape)
    }

    @inline(always)
    private static fun parseNumberOrLit(_ buf: Span<u8>, length n: usize, pos: usize, c: u8, st: inout JSONParseState, tape: inout Span<u64>) -> u64
    spec { effects no_alloc, no_recursion; requires pos < n && n <= buf.count && buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000 } {
        var after: usize = 0
        var rc: u64 = JSONStatus.ok
        if c == '-' || (c -% '0') <= 9 {
            let sc: u64 = JSONScan.scanNumber(buf, from: pos, end: n)
            if sc == 0 { return JSONStatus.invalid }
            after = (sc >> 1) as usize
            rc = JSONTape.emitScalarChecked(tag: 3, offset: pos, len: after - pos, flags: sc & 1, &st, &tape)
        } else {
            let lit: u64 = JSONScan.scanLiteral(buf, from: pos, end: n)
            if lit == 0 { return JSONStatus.invalid }
            after = (lit >> 4) as usize
            let k: u64 = lit & 0xF
            rc = JSONTape.emitScalarChecked(tag: k == 8 ? 0 : k, offset: pos, len: after - pos, flags: 0, &st, &tape)
        }
        if rc != JSONStatus.ok { return rc }
        if after < n && buf[after] > ' ' && !JsonBitmaskScanner.isStructural(buf[after]) { return JSONStatus.invalid }
        if after >= st.base +% 64 {
            st.skipUntil = after
            st.tokBits = 0
        } else if after >= st.base {
            st.tokBits &= 0xFFFF_FFFF_FFFF_FFFF << ((after - st.base) as u64)
        }
        JSONTape.finishValueComma(buf, &st)
    }

    @inline(always)
    private static fun stepAfterOrColon(c: u8, st: inout JSONParseState, tape: inout Span<u64>, stack: inout Span<u32>) -> u64
    spec { effects no_alloc, no_recursion; requires tape.count <= 1_000_000_000 && stack.count <= 2_000_000_000 } {
        if st.state == 5 {
            if c != ':' { return JSONStatus.invalid }
            st.state = 0
            return JSONStatus.ok
        }
        if st.depth == 0 { return JSONStatus.invalid }
        if c == ',' {
            st.state = st.curTag == 5 ? 3 : 0
            return JSONStatus.ok
        }
        c == (st.curTag == 5 ? '}' : ']') ? JSONTape.closeContainer(&st, &tape, &stack) : JSONStatus.invalid
    }
    @inline(always)
    private static fun stepKeyToken(_ buf: Span<u8>, length n: usize, bit: u64, pos: usize, c: u8, st: inout JSONParseState, tape: inout Span<u64>, stack: inout Span<u32>) -> u64
    spec { effects no_alloc, no_recursion; requires pos < n && n <= buf.count && buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000 && stack.count <= 2_000_000_000 } {
        if st.state == 2 && c == '}' {
            let rc: u64 = JSONTape.closeContainer(&st, &tape, &stack)
            st.state = 1
            return rc
        }
        c != '"' ? JSONStatus.invalid : JSONTape.parseQuotedToken(buf, length: n, bit: bit, pos: pos, isKey: true, &st, &tape)
    }
    @inline(always)
    private static fun stepToken(_ buf: Span<u8>, length n: usize, bit: u64, pos: usize, st: inout JSONParseState, tape: inout Span<u64>, stack: inout Span<u32>) -> u64
    spec { effects no_alloc, no_recursion; requires pos < n && n <= buf.count && buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000 && stack.count <= 2_000_000_000 } {
        let c: u8 = buf[pos]
        if st.state == 1 || st.state == 5 { return JSONTape.stepAfterOrColon(c: c, &st, &tape, &stack) }
        if st.state == 2 || st.state == 3 { return JSONTape.stepKeyToken(buf, length: n, bit: bit, pos: pos, c: c, &st, &tape, &stack) }
        if st.state == 4 && c == ']' {
            let rc: u64 = JSONTape.closeContainer(&st, &tape, &stack)
            st.state = 1
            return rc
        }
        if c == '{' || c == '[' { return JSONTape.openContainer(c: c, &st, &tape, &stack) }
        c == '"' ? JSONTape.parseQuotedToken(buf, length: n, bit: bit, pos: pos, isKey: false, &st, &tape) : JSONTape.parseNumberOrLit(buf, length: n, pos: pos, c: c, &st, &tape)
    }

    @inline(always)
    private static fun drainBlock(_ buf: Span<u8>, length n: usize, st: inout JSONParseState, tape: inout Span<u64>, stack: inout Span<u32>) -> u64
    spec { effects no_alloc, no_recursion; requires n <= buf.count && buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000 && stack.count <= 2_000_000_000 } {
        if st.inLongStr {
            let rcL: u64 = JSONTape.continueLongString(buf, length: n, &st, &tape)
            if rcL != JSONStatus.ok || st.inLongStr { return rcL }
        }
        if st.skipUntil > st.base {
            if st.skipUntil >= st.base +% 64 { return JSONStatus.ok }
            st.tokBits &= 0xFFFF_FFFF_FFFF_FFFF << ((st.skipUntil - st.base) as u64)
            st.skipUntil = 0
        }
        for _t in 0..64 {
            if st.tokBits == 0 { return JSONStatus.ok }
            let bit: u64 = Bits.trailingZeros64(st.tokBits)
            st.tokBits &= st.tokBits -% 1
            let pos: usize = st.base +% (bit as usize)
            if pos >= n { return JSONStatus.invalid }
            let rc: u64 = JSONTape.stepToken(buf, length: n, bit: bit, pos: pos, &st, &tape, &stack)
            if rc != JSONStatus.ok { return rc }
        }
        JSONStatus.ok
    }

    private static fun parseSmall(_ buf: Span<u8>, length n: usize, startPos: usize, maxDepth: usize, tape: inout Span<u64>, stack: inout Span<u32>) -> u64
    spec {
        effects no_alloc, no_recursion
        requires startPos <= n && n <= buf.count && buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000
        requires maxDepth >= 1 && maxDepth <= 1_000_000 && stack.count <= 2_000_000_000
        ensures (result >> 32) <= 4
    } {
        if !UTF8.isValid(buf[0..n]) { return JSONTape.result(JSONStatus.invalid, 0) }
        var bm: JSONBitmaskCursor = JSONBitmaskCursor.begin()
        bm.refill(buf, at: startPos, end: n)
        if bm.hasBadCtrl { return JSONTape.result(JSONStatus.invalid, 0) }
        var st = JSONParseState(
            slots: 0, depth: 0, curCount: 0, curTag: 0, state: 0, inLongStr: false, openStrStart: 0,
            skipUntil: 0, maxDepth: maxDepth, base: startPos, tokBits: bm.tokBits, closeM: bm.closeQt, bsInStr: bm.bsInStr
        )
        let rc: u64 = JSONTape.drainBlock(buf, length: n, &st, &tape, &stack)
        if rc != JSONStatus.ok { return JSONTape.result(rc <= 4 ? rc : JSONStatus.invalid, st.slots) }
        if st.inLongStr || st.state != 1 || st.depth != 0 { return JSONTape.result(JSONStatus.invalid, st.slots) }
        JSONTape.result(JSONStatus.ok, st.slots)
    }

    private static fun parseSimdBlocks(_ buf: Span<u8>, length n: usize, startPos: usize, maxDepth: usize, tape: inout Span<u64>, stack: inout Span<u32>) -> u64
    spec {
        effects no_alloc, no_recursion
        requires startPos <= n && n <= buf.count && buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000
        requires maxDepth >= 1 && maxDepth <= 1_000_000 && stack.count <= 2_000_000_000
        ensures (result >> 32) <= 4
    } {
        var bm: JSONBitmaskCursor = JSONBitmaskCursor.begin()
        var st = JSONParseState(
            slots: 0, depth: 0, curCount: 0, curTag: 0, state: 0, inLongStr: false, openStrStart: 0,
            skipUntil: 0, maxDepth: maxDepth, base: startPos, tokBits: 0, closeM: 0, bsInStr: 0
        )
        var base: usize = startPos
        let blocks: usize = (n - startPos) / 64 + 1
        for _ in 0..blocks {
            if base >= n { break }
            bm.refill(buf, at: base, end: n)
            if bm.hasBadCtrl { return JSONTape.result(JSONStatus.invalid, st.slots) }
            st.base = base
            st.tokBits = bm.tokBits
            st.closeM = bm.closeQt
            st.bsInStr = bm.bsInStr
            let rc: u64 = JSONTape.drainBlock(buf, length: n, &st, &tape, &stack)
            if rc != JSONStatus.ok { return JSONTape.result(rc <= 4 ? rc : JSONStatus.invalid, st.slots) }
            base += 64
        }
        if st.inLongStr || st.state != 1 || st.depth != 0 { return JSONTape.result(JSONStatus.invalid, st.slots) }
        if bm.sawNonAscii && !UTF8.isValid(buf[0..n]) { return JSONTape.result(JSONStatus.invalid, 0) }
        JSONTape.result(JSONStatus.ok, st.slots)
    }

    private static fun parseFrom(_ buf: Span<u8>, startPos: usize, tape: inout Span<u64>, stack: inout Span<u32>, maxDepth: usize) -> u64
    spec { effects no_alloc, no_recursion; requires startPos <= buf.count && buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000 && maxDepth >= 1 && maxDepth <= 1_000_000 && stack.count <= 2_000_000_000; ensures (result >> 32) <= 4 } {
        let n: usize = buf.count
        if n <= startPos { return JSONTape.result(JSONStatus.invalid, 0) }
        if n > 4_294_967_295 { return JSONTape.result(JSONStatus.tooLarge, 0) }
        if stack.count < maxDepth * 2 { return JSONTape.result(JSONStatus.tooDeep, 0) }
        if n - startPos <= JSONBitmaskCursor.simdMinBytes { return JSONTape.parseSmall(buf, length: n, startPos: startPos, maxDepth: maxDepth, &tape, &stack) }
        JSONTape.parseSimdBlocks(buf, length: n, startPos: startPos, maxDepth: maxDepth, &tape, &stack)
    }
    /// Builds the tape for `buf` per strict RFC 8259 §8.1 (rejecting leading UTF-8 BOM).
    /// `stack` needs `2 * maxDepth` entries. Returns `(status << 32) | slotCount`.
    pub static fun parse(_ buf: Span<u8>, tape: inout Span<u64>, stack: inout Span<u32>, maxDepth: usize = 32) -> u64
    spec { effects no_alloc, no_recursion; requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000 && maxDepth >= 1 && maxDepth <= 1_000_000 && stack.count <= 2_000_000_000; ensures (result >> 32) <= 4 } {
        JSONTape.parseFrom(buf, startPos: 0, &tape, &stack, maxDepth: maxDepth)
    }
    /// Lenient companion to `JSONTape.parse` that strips a single leading UTF-8 BOM (`0xEF 0xBB 0xBF`) before parsing.
    pub static fun parseAllowingBom(_ buf: Span<u8>, tape: inout Span<u64>, stack: inout Span<u32>, maxDepth: usize = 32) -> u64
    spec { effects no_alloc, no_recursion; requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000 && maxDepth >= 1 && maxDepth <= 1_000_000 && stack.count <= 2_000_000_000; ensures (result >> 32) <= 4 } {
        let startPos: usize = (buf.count >= 3 && buf[0] == 0xEF && buf[1] == 0xBB && buf[2] == 0xBF) ? 3 : 0
        JSONTape.parseFrom(buf, startPos: startPos, &tape, &stack, maxDepth: maxDepth)
    }

    private static fun rawKeyMatches(_ buf: Span<u8>, _ k: u64, key: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires buf.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        let off = TapeSlot.low(k) as usize
        let len = TapeSlot.length(k) as usize
        if len != key.count || off > buf.count || len > buf.count - off { return false }
        for j in 0..len {
            if buf[off + j] != key[j] { return false }
        }
        true
    }

    /// Tape index of the value of member `key` of the object at tape index `object`, or `0xFFFF_FFFF` if absent / not an object.
    pub static fun member(_ buf: Span<u8>, _ tape: Span<u64>, object: usize, key: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        if object >= tape.count { return 0xFFFF_FFFF }
        let head: u64 = tape[object]
        if (head >> 60) != 5 { return 0xFFFF_FFFF }
        let count = TapeSlot.aux(head) as usize
        var i: usize = object + 1
        var matched: usize = 0xFFFF_FFFF
        for _ in 0..count invariant i >= object + 1 && i <= tape.count {
            if i + 1 >= tape.count { return matched }
            if JSONTape.rawKeyMatches(buf, tape[i], key: key) { matched = i + 1 }
            let following = TapeSlot.next(after: (i + 1) as u64, tape[i + 1]) as usize
            if following > tape.count || following <= i { return matched }
            i = following
        }
        matched
    }

    /// Parses `buf` with configurable `maxDepth` (default `64`, up to `1_000_000`) and returns a `TextOutputStreamable` `JSONTapeStats`.
    pub static fun parseStats(_ buf: Span<u8>, tape: inout Span<u64>, stack: inout Span<u32>, maxDepth: usize = 64) -> JSONTapeStats
    spec { effects no_alloc, no_recursion; requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000 && maxDepth >= 1 && maxDepth <= 1_000_000 && stack.count <= 2_000_000_000 } {
        let r: u64 = JSONTape.parse(buf, &tape, &stack, maxDepth: maxDepth)
        JSONTapeStats(status: r >> 32, slots: (r & 0xFFFF_FFFF) as usize, maxDepth: maxDepth)
    }

    /// Kind (`JSONKind.*`) of the value at tape index `index`, or `0xFF` if out of range.
    pub static fun kind(_ tape: Span<u64>, index: usize) -> u8
    spec { effects no_alloc, no_recursion; ensures result <= 15 || result == 0xFF } {
        index >= tape.count ? 0xFF : ((tape[index] >> 60) as u8)
    }
}

suite "JSONTape Zero-Alloc RFC 8259 Tape Parser & Member Lookup" {
    test "parses nested JSON object, resolves members by key, and rejects malformed trailing tokens" {
        let src: Span<u8> = #"{"ok":true,"n":42,"arr":[1,2]}"#
        var tape = Span<u64>(stack: 32)
        var stack = Span<u32>(stack: 32)
        let rc: u64 = JSONTape.parse(src, &tape, &stack, maxDepth: 16)
        expect((rc >> 32) == JSONStatus.ok && JSONTape.kind(tape, index: 0) == JSONKind.object)
        let okIdx: usize = JSONTape.member(src, tape, object: 0, key: "ok")
        let nIdx: usize = JSONTape.member(src, tape, object: 0, key: "n")
        let arrIdx: usize = JSONTape.member(src, tape, object: 0, key: "arr")
        expect(okIdx != 0xFFFF_FFFF && JSONTape.kind(tape, index: okIdx) == JSONKind.boolTrue)
        expect(nIdx != 0xFFFF_FFFF && JSONTape.kind(tape, index: nIdx) == JSONKind.number)
        expect(arrIdx != 0xFFFF_FFFF && JSONTape.kind(tape, index: arrIdx) == JSONKind.array)
        expect(JSONTape.member(src, tape, object: 0, key: "missing") == 0xFFFF_FFFF)
        let bad: Span<u8> = #"{"a":1} trailing"#
        expect((JSONTape.parse(bad, &tape, &stack, maxDepth: 16) >> 32) != JSONStatus.ok)
    }

    test "rejects nesting above maxDepth, unterminated strings & invalid escapes while accepting empty containers" {
        var tape = Span<u64>(stack: 32)
        var stack = Span<u32>(stack: 32)
        expect((JSONTape.parse(b"{}", &tape, &stack, maxDepth: 4) >> 32) == JSONStatus.ok)
        expect((JSONTape.parse(b"[]", &tape, &stack, maxDepth: 4) >> 32) == JSONStatus.ok)
        expect((JSONTape.parse(b"[[[[1]]]]", &tape, &stack, maxDepth: 3) >> 32) != JSONStatus.ok)
        expect((JSONTape.parse(b"{\"k\":\"abc", &tape, &stack, maxDepth: 8) >> 32) != JSONStatus.ok)
        expect((JSONTape.parse(b"{\"k\":\"\\q\"}", &tape, &stack, maxDepth: 8) >> 32) != JSONStatus.ok)
    }
}
