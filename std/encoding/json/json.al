/// Single-pass, iterative, strict RFC 8259 + RFC 3629 JSON tape parser and member lookup (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// let doc: Span<u8> = #"{"ok":true}"#
/// var tape = Span<u64>(stack: 16)
/// var stk = Span<u32>(stack: 16)
/// expect((JSONTape.parse(doc, length: doc.count, &tape, &stk, maxDepth: 8) >> 32) == JSONStatus.ok)
/// ```
proven mod al.std.encoding.json.json

use al.std.core.tape
use al.std.encoding.json.json_scan
use al.std.text.utf8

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

/// Mutable parser cursor threaded across iterative `JSONTape.parse` state steps.
private struct JSONParseCursor: Sendable {
    var pos: usize
    var slots: usize
    var depth: usize
    /// `0` = value, `1` = after value, `2` = object key or `}`, `3` = object key after `,`, `4` = array value or `]`.
    var state: u8
    var done: bool
}

/// Single-pass, iterative, strict (RFC 8259 grammar + RFC 3629 UTF-8) tape builder in caller-provided storage, plus
/// O(members) object lookup: one `u64` slot per scalar/key/container, containers record `count` and the index after their subtree.
pub struct JSONTape: Sendable {
    private static fun result(_ status: u64, _ slots: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        (status << 32) | (slots as u64)
    }

    /// Increments the parent container's element count on `stack` when `depth > 0`.
    private static fun bumpParent(depth: usize, stack: inout Span<u32>) -> u64
    spec {
        effects no_alloc, no_recursion
        requires depth <= 1_000_000 && stack.count <= 2_000_000_000
    } {
        if depth == 0 {
            return JSONStatus.ok
        }
        let parent: usize = (depth - 1) * 2 + 1
        if parent >= stack.count {
            return JSONStatus.tooDeep
        }
        if stack[parent] >= 268_435_455 {
            return JSONStatus.tooLarge
        }
        stack[parent] += 1
        JSONStatus.ok
    }

    /// Closes the container on top of `stack`, patching its opening tape slot and incrementing any enclosing parent.
    @inline(always)
    private static fun closeTopContainer(
        expectedTag: u64,
        count: u64,
        cur: inout JSONParseCursor,
        tape: inout Span<u64>,
        stack: inout Span<u32>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires tape.count <= 1_000_000_000 && stack.count <= 2_000_000_000
    } {
        if cur.depth == 0 || cur.depth > 1_000_000 || (cur.depth - 1) * 2 >= stack.count {
            return JSONStatus.invalid
        }
        if count > 268_435_455 {
            return JSONStatus.tooLarge
        }
        let open = stack[(cur.depth - 1) * 2] as usize
        if open >= tape.count {
            return JSONStatus.invalid
        }
        tape[open] = TapeSlot.packContainer(expectedTag, count: count, next: cur.slots as u64)
        cur.depth -= 1
        cur.pos += 1
        JSONTape.bumpParent(depth: cur.depth, &stack)
    }

    /// Handles state `1` (immediately after a value): finishes at top-level or consumes `,`, `}`, or `]`.
    @inline(always)
    private static fun stepAfterValue(
        _ buf: Span<u8>,
        length n: usize,
        cur: inout JSONParseCursor,
        tape: inout Span<u64>,
        stack: inout Span<u32>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.count && buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000 && stack.count <= 2_000_000_000
    } {
        if cur.depth == 0 {
            cur.done = cur.pos == n
            return cur.done ? JSONStatus.ok : JSONStatus.invalid
        }
        if cur.pos >= n || cur.depth > 1_000_000 || (cur.depth - 1) * 2 + 1 >= stack.count {
            return JSONStatus.invalid
        }
        let open = stack[(cur.depth - 1) * 2] as usize
        if open >= tape.count {
            return JSONStatus.invalid
        }
        let tag: u64 = tape[open] >> 60
        let c: u8 = buf[cur.pos]
        if c == ',' {
            cur.pos += 1
            cur.state = tag == 5 ? 3 : 0
            return JSONStatus.ok
        }
        let closeByte: u8 = tag == 5 ? '}' : ']'
        if c == closeByte {
            let count = stack[(cur.depth - 1) * 2 + 1] as u64
            return JSONTape.closeTopContainer(expectedTag: tag, count: count, &cur, &tape, &stack)
        }
        JSONStatus.invalid
    }

    /// Handles states `2` and `3` (object key or closing `}` on an empty object).
    @inline(always)
    private static fun stepObjectKey(
        _ buf: Span<u8>,
        length n: usize,
        cur: inout JSONParseCursor,
        tape: inout Span<u64>,
        stack: inout Span<u32>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.count && buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000 && stack.count <= 2_000_000_000
    } {
        if cur.pos >= n {
            return JSONStatus.invalid
        }
        let c: u8 = buf[cur.pos]
        if cur.state == 2 && c == '}' {
            let st: u64 = JSONTape.closeTopContainer(expectedTag: 5, count: 0, &cur, &tape, &stack)
            cur.state = 1
            return st
        }
        if c != '"' {
            return JSONStatus.invalid
        }
        let scanned: u64 = JSONScan.scanString(buf, from: cur.pos, end: n)
        if scanned == 0 {
            return JSONStatus.invalid
        }
        let after = (scanned >> 1) as usize
        if cur.slots >= tape.count {
            return JSONStatus.tapeFull
        }
        if after - cur.pos - 2 > 67_108_863 {
            return JSONStatus.tooLarge
        }
        tape[cur.slots] = TapeSlot.packScalar(4, offset: (cur.pos + 1) as u64, length: (after - cur.pos - 2) as u64, flags: scanned & 1)
        cur.slots += 1
        let colonPos: usize = (after < n && buf[after] == ':') ? after : JSONScan.skipWhitespace(buf, from: after, end: n)
        if colonPos >= n || buf[colonPos] != ':' {
            return JSONStatus.invalid
        }
        cur.pos = colonPos + 1
        cur.state = 0
        JSONStatus.ok
    }

    /// Parses a string or number scalar into `tape[cur.slots]`, returning `JSONStatus.*`.
    @inline(always)
    private static fun scanStringOrNumber(
        _ buf: Span<u8>,
        length n: usize,
        isString: bool,
        cur: inout JSONParseCursor,
        tape: inout Span<u64>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires cur.pos < n && n <= buf.count && buf.count <= 1_000_000_000
        requires cur.slots < tape.count && tape.count <= 1_000_000_000
    } {
        let scanned: u64 = isString
            ? JSONScan.scanString(buf, from: cur.pos, end: n)
            : JSONScan.scanNumber(buf, from: cur.pos, end: n)
        if scanned == 0 {
            return JSONStatus.invalid
        }
        let after = (scanned >> 1) as usize
        let off: usize = isString ? cur.pos + 1 : cur.pos
        let len: usize = isString ? after - cur.pos - 2 : after - cur.pos
        if len > 67_108_863 {
            return JSONStatus.tooLarge
        }
        tape[cur.slots] = TapeSlot.packScalar(isString ? 4 : 3, offset: off as u64, length: len as u64, flags: scanned & 1)
        cur.pos = after
        JSONStatus.ok
    }

    /// Parses one scalar value (string, number, `true`, `false`, or `null`) at `cur.pos`.
    @inline(always)
    private static fun stepScalar(
        _ buf: Span<u8>,
        length n: usize,
        cur: inout JSONParseCursor,
        tape: inout Span<u64>,
        stack: inout Span<u32>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.count && buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000 && stack.count <= 2_000_000_000
    } {
        if cur.pos >= n {
            return JSONStatus.invalid
        }
        if cur.slots >= tape.count {
            return JSONStatus.tapeFull
        }
        let c: u8 = buf[cur.pos]
        if c == '"' || c == '-' || (c >= '0' && c <= '9') {
            let st: u64 = JSONTape.scanStringOrNumber(buf, length: n, isString: c == '"', &cur, &tape)
            if st != JSONStatus.ok {
                return st
            }
        } else {
            let lit: u64 = JSONScan.scanLiteral(buf, from: cur.pos, end: n)
            if lit == 0 {
                return JSONStatus.invalid
            }
            let after = (lit >> 4) as usize
            let kindBits: u64 = lit & 0xF
            tape[cur.slots] = TapeSlot.packScalar(kindBits == 8 ? 0 : kindBits, offset: cur.pos as u64, length: (after - cur.pos) as u64, flags: 0)
            cur.pos = after
        }
        cur.slots += 1
        cur.state = 1
        JSONTape.bumpParent(depth: cur.depth, &stack)
    }

    /// Handles states `0` and `4` (any JSON value, or closing `]` on an empty array).
    @inline(always)
    private static fun stepValue(
        _ buf: Span<u8>,
        length n: usize,
        maxDepth: usize,
        cur: inout JSONParseCursor,
        tape: inout Span<u64>,
        stack: inout Span<u32>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.count && buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000
        requires maxDepth >= 1 && maxDepth <= 1_000_000 && stack.count <= 2_000_000_000
    } {
        if cur.pos >= n {
            return JSONStatus.invalid
        }
        let c: u8 = buf[cur.pos]
        if cur.state == 4 && c == ']' {
            let st: u64 = JSONTape.closeTopContainer(expectedTag: 6, count: 0, &cur, &tape, &stack)
            cur.state = 1
            return st
        }
        if c == '{' || c == '[' {
            if TapeDepth.isExceeding(deepest: (cur.depth + 1) as i64, limit: maxDepth as i64) {
                return JSONStatus.tooDeep
            }
            if cur.slots >= tape.count {
                return JSONStatus.tapeFull
            }
            if cur.depth * 2 + 1 >= stack.count {
                return JSONStatus.tooDeep
            }
            let tag: u64 = c == '{' ? 5 : 6
            tape[cur.slots] = TapeSlot.packContainer(tag, count: 0, next: 0)
            stack[cur.depth * 2] = cur.slots as u32
            stack[cur.depth * 2 + 1] = 0
            cur.slots += 1
            cur.depth += 1
            cur.pos += 1
            cur.state = c == '{' ? 2 : 4
            return JSONStatus.ok
        }
        JSONTape.stepScalar(buf, length: n, &cur, &tape, &stack)
    }

    /// Validates input size, stack capacity, and RFC 3629 UTF-8 well-formedness prior to parsing.
    private static fun validateInput(_ buf: Span<u8>, length n: usize, stackLen: usize, maxDepth: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.count && buf.count <= 1_000_000_000 && maxDepth >= 1 && maxDepth <= 1_000_000
        ensures result <= 4
    } {
        if n == 0 || n > buf.count {
            return JSONStatus.invalid
        }
        if n > 4_294_967_295 {
            return JSONStatus.tooLarge
        }
        if stackLen < maxDepth * 2 {
            return JSONStatus.tooDeep
        }
        let whole: Span<u8> = buf[0..n]
        UTF8.isValid(whole) ? JSONStatus.ok : JSONStatus.invalid
    }

    /// Executes one state-machine transition for `cur.state` (fast-pathing non-whitespace compact JSON).
    @inline(always)
    private static fun dispatchStep(
        _ buf: Span<u8>,
        length n: usize,
        maxDepth: usize,
        cur: inout JSONParseCursor,
        tape: inout Span<u64>,
        stack: inout Span<u32>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.count && buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000
        requires maxDepth >= 1 && maxDepth <= 1_000_000 && stack.count <= 2_000_000_000
    } {
        if cur.pos < n && buf[cur.pos] <= ' ' {
            cur.pos = JSONScan.skipWhitespace(buf, from: cur.pos, end: n)
        }
        if cur.state == 1 {
            return JSONTape.stepAfterValue(buf, length: n, &cur, &tape, &stack)
        }
        if cur.state == 2 || cur.state == 3 {
            return JSONTape.stepObjectKey(buf, length: n, &cur, &tape, &stack)
        }
        JSONTape.stepValue(buf, length: n, maxDepth: maxDepth, &cur, &tape, &stack)
    }

    /// Builds the tape for `buf[0..n)`. `stack` needs `2 * maxDepth` entries. Returns `(status << 32) | slotCount`.
    /// Status: see `JSONStatus`. The whole input must be exactly one value surrounded by optional whitespace.
    pub static fun parse(_ buf: Span<u8>, length n: usize, tape: inout Span<u64>, stack: inout Span<u32>, maxDepth: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.count && buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000
        requires maxDepth >= 1 && maxDepth <= 1_000_000 && stack.count <= 2_000_000_000
        ensures (result >> 32) <= 4
    } {
        let initSt: u64 = JSONTape.validateInput(buf, length: n, stackLen: stack.count, maxDepth: maxDepth)
        if initSt != JSONStatus.ok { return JSONTape.result(initSt, 0) }
        // RFC 8259 §8.1: tolerate and skip a leading UTF-8 byte-order mark.
        let startPos: usize = (n >= 3 && buf[0] == 0xEF && buf[1] == 0xBB && buf[2] == 0xBF) ? 3 : 0
        var cur = JSONParseCursor(pos: startPos, slots: 0, depth: 0, state: 0, done: false)
        for _ in 0..(n + 2) * 2 invariant cur.pos <= n {
            let st: u64 = JSONTape.dispatchStep(buf, length: n, maxDepth: maxDepth, &cur, &tape, &stack)
            if st != JSONStatus.ok { return JSONTape.result(st <= 4 ? st : JSONStatus.invalid, cur.slots) }
            if cur.done { return JSONTape.result(JSONStatus.ok, cur.slots) }
            if cur.pos > n { return JSONTape.result(JSONStatus.invalid, cur.slots) }
        }
        JSONTape.result(JSONStatus.invalid, cur.slots)
    }

    /// Returns `true` when raw key slot `k` in `buf` matches `key` byte-for-byte.
    private static fun rawKeyMatches(_ buf: Span<u8>, _ k: u64, key: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires buf.count <= 1_000_000_000 && key.count <= 1_000_000_000
    } {
        let off = TapeSlot.low(k) as usize
        let len = TapeSlot.length(k) as usize
        if len != key.count || off > buf.count || len > buf.count - off {
            return false
        }
        for j in 0..len {
            if buf[off + j] != key[j] {
                return false
            }
        }
        true
    }

    /// Tape index of the value of member `key` of the object at tape index `object`, or `0xFFFF_FFFF` if absent / not an object.
    /// Last duplicate key wins (matching `JSONQuery.member` and `JSONDecoder`). Keys are compared on their raw bytes.
    pub static fun member(_ buf: Span<u8>, _ tape: Span<u64>, object: usize, key: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000_000 && key.count <= 1_000_000_000
    } {
        if object >= tape.count {
            return 0xFFFF_FFFF
        }
        let head: u64 = tape[object]
        if (head >> 60) != 5 {
            return 0xFFFF_FFFF
        }
        let count = TapeSlot.aux(head) as usize
        var i: usize = object + 1
        var matched: usize = 0xFFFF_FFFF
        for _ in 0..count invariant i >= object + 1 && i <= tape.count {
            if i + 1 >= tape.count {
                return matched
            }
            if JSONTape.rawKeyMatches(buf, tape[i], key: key) {
                matched = i + 1
            }
            let following = TapeSlot.next(after: (i + 1) as u64, tape[i + 1]) as usize
            if following > tape.count || following <= i {
                return matched
            }
            i = following
        }
        matched
    }

    /// Kind (`JSONKind.*`) of the value at tape index `index`, or `0xFF` if out of range.
    pub static fun kind(_ tape: Span<u64>, index: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result <= 15 || result == 0xFF
    } {
        if index >= tape.count {
            return 0xFF
        }
        (tape[index] >> 60) as u8
    }
}

suite "JSONTape Zero-Alloc RFC 8259 Tape Parser & Member Lookup" {
    test "parses nested JSON object, resolves members by key, and rejects malformed trailing tokens" {
        let src: Span<u8> = #"{"ok":true,"n":42,"arr":[1,2]}"#
        var tape = Span<u64>(stack: 32)
        var stack = Span<u32>(stack: 32)
        let rc: u64 = JSONTape.parse(src, length: src.count, &tape, &stack, maxDepth: 16)
        expect((rc >> 32) == JSONStatus.ok)
        expect(JSONTape.kind(tape, index: 0) == JSONKind.object)

        let okIdx: usize = JSONTape.member(src, tape, object: 0, key: "ok")
        let nIdx: usize = JSONTape.member(src, tape, object: 0, key: "n")
        let arrIdx: usize = JSONTape.member(src, tape, object: 0, key: "arr")
        let missIdx: usize = JSONTape.member(src, tape, object: 0, key: "missing")
        expect(okIdx != 0xFFFF_FFFF && JSONTape.kind(tape, index: okIdx) == JSONKind.boolTrue)
        expect(nIdx != 0xFFFF_FFFF && JSONTape.kind(tape, index: nIdx) == JSONKind.number)
        expect(arrIdx != 0xFFFF_FFFF && JSONTape.kind(tape, index: arrIdx) == JSONKind.array)
        expect(missIdx == 0xFFFF_FFFF)

        let bad: Span<u8> = #"{"a":1} trailing"#
        expect((JSONTape.parse(bad, length: bad.count, &tape, &stack, maxDepth: 16) >> 32) != JSONStatus.ok)
    }

    test "rejects nesting above maxDepth, unterminated strings & invalid escapes while accepting empty containers" {
        var tape = Span<u64>(stack: 32)
        var stack = Span<u32>(stack: 32)
        let emptyObj: Span<u8> = "{}"
        let emptyArr: Span<u8> = "[]"
        expect((JSONTape.parse(emptyObj, length: emptyObj.count, &tape, &stack, maxDepth: 4) >> 32) == JSONStatus.ok)
        expect((JSONTape.parse(emptyArr, length: emptyArr.count, &tape, &stack, maxDepth: 4) >> 32) == JSONStatus.ok)

        let deep: Span<u8> = "[[[[1]]]]"
        expect((JSONTape.parse(deep, length: deep.count, &tape, &stack, maxDepth: 3) >> 32) != JSONStatus.ok)
        let unterm: Span<u8> = #"{"k":"abc"#
        expect((JSONTape.parse(unterm, length: unterm.count, &tape, &stack, maxDepth: 8) >> 32) != JSONStatus.ok)
        let badEsc: Span<u8> = #"{"k":"\q"}"#
        expect((JSONTape.parse(badEsc, length: badEsc.count, &tape, &stack, maxDepth: 8) >> 32) != JSONStatus.ok)
    }
}
