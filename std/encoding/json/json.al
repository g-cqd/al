// style:disable:file lint file_length function_body_length cyclomatic_complexity -- RFC 8259 iterative tape parser state machine; split tracked
proven mod al.std.encoding.json.json

use al.std.core.tape
use al.std.text.ascii
use al.std.text.utf8

/// Value kinds, numerically identical to `AemiJSON.JSONKind` (Sources/AemiJSONEngine/Core/Tape.swift).
pub struct JSONKind {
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
pub struct JSONStatus {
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

/// Single-pass, iterative, strict (RFC 8259 grammar + RFC 3629 UTF-8) tape builder in caller-provided storage, plus
/// O(members) object lookup. Port of AemiJSON's `TapeBuilder` design: one `u64` slot per scalar/key/container,
/// containers record `count` and the index after their subtree.
pub struct JSONTape {
    /// Skips RFC 8259 whitespace (`SP`, `HTAB`, `LF`, `CR`) using a 16-byte `Simd16<u8>` fast-path
    /// before falling back to scalar tail checks (Langdale & Lemire `simdjson` Stage-1 technique).
    private static fun skipWhitespace(_ buf: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var p: usize = start
        let vSp: Simd16<u8> = Simd16<u8>.splat(32)
        let vTab: Simd16<u8> = Simd16<u8>.splat(9)
        let vLf: Simd16<u8> = Simd16<u8>.splat(10)
        let vCr: Simd16<u8> = Simd16<u8>.splat(13)
        let vAll: Simd16<u8> = Simd16<u8>.splat(0xFF)
        for p + 16 <= end invariant p >= start && p <= end limit end - p {
            let chunk: Simd16<u8> = Simd16<u8>.load(buf, at: p)
            let isWS: Simd16<u8> = chunk.eq_mask(vSp) | chunk.eq_mask(vTab) | chunk.eq_mask(vLf) | chunk.eq_mask(vCr)
            if (isWS ^ vAll).any_nonzero() {
                break
            }
            p += 16
        }
        if p < start || p > end {
            return start
        }
        for p < end && ASCII.isJSONSpace(buf[p]) invariant p >= start && p <= end limit end - p {
            p = p + 1
        }
        p
    }

    /// Advances past 16-byte blocks of plain unescaped JSON string bytes (no `"`, no `\`, no control `< 0x20`).
    /// Uses unsigned SIMD range/equality masks (`Simd16<u8>`, zero allocations, verified bounds).
    private static fun skipPlainStringBytes(_ buf: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var p: usize = start
        let vQuote: Simd16<u8> = Simd16<u8>.splat(34)
        let vSlash: Simd16<u8> = Simd16<u8>.splat(92)
        let vCtrlMask: Simd16<u8> = Simd16<u8>.splat(0xE0)
        let vZero: Simd16<u8> = Simd16<u8>.zero()
        for p + 16 <= end invariant p >= start && p <= end limit end - p {
            let chunk: Simd16<u8> = Simd16<u8>.load(buf, at: p)
            let special: Simd16<u8> = chunk.eq_mask(vQuote) | chunk.eq_mask(vSlash) | (chunk & vCtrlMask).eq_mask(vZero)
            if special.any_nonzero() {
                break
            }
            p += 16
        }
        p < start ? start : (p > end ? end : p)
    }

    /// Scans a string from its opening quote; returns `(endIndexAfterQuote << 1) | hasEscape`, or `0` if invalid.
    private static fun scanString(_ buf: Span<u8>, from start: usize, end: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start < end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result == 0 || ((result >> 1) > (start as u64) + 1 && (result >> 1) <= (end as u64))
    } {
        var p: usize = JSONTape.skipPlainStringBytes(buf, from: start + 1, end: end)
        var escaped: u64 = 0
        for p < end invariant p >= start + 1 && p <= end && escaped <= 1 limit end - p {
            let c: u8 = buf[p]
            if c == 34 {
                return (((p + 1) as u64) << 1) | escaped
            }
            if c < 32 {
                return 0
            }
            if c == 92 {
                escaped = 1
                if p + 1 >= end {
                    return 0
                }
                let e: u8 = buf[p + 1]
                if e == 117 {
                    if p + 5 >= end {
                        return 0
                    }
                    if !ASCII.isHexDigit(buf[p + 2]) || !ASCII.isHexDigit(buf[p + 3]) || !ASCII.isHexDigit(buf[p + 4]) || !ASCII.isHexDigit(buf[p + 5]) {
                        return 0
                    }
                    let unit: u32 = (ASCII.hexValue(buf[p + 2]) << 12) | (ASCII.hexValue(buf[p + 3]) << 8) | (ASCII.hexValue(buf[p + 4]) << 4) | ASCII.hexValue(buf[p + 5])
                    if unit >= 0xDC00 && unit <= 0xDFFF {
                        return 0
                    }
                    p = p + 6
                    if unit >= 0xD800 && unit <= 0xDBFF {
                        if p + 5 >= end || buf[p] != 92 || buf[p + 1] != 117 {
                            return 0
                        }
                        if !ASCII.isHexDigit(buf[p + 2]) || !ASCII.isHexDigit(buf[p + 3]) || !ASCII.isHexDigit(buf[p + 4]) || !ASCII.isHexDigit(buf[p + 5]) {
                            return 0
                        }
                        let low: u32 = (ASCII.hexValue(buf[p + 2]) << 12) | (ASCII.hexValue(buf[p + 3]) << 8) | (ASCII.hexValue(buf[p + 4]) << 4) | ASCII.hexValue(buf[p + 5])
                        if low < 0xDC00 || low > 0xDFFF {
                            return 0
                        }
                        p = p + 6
                    }
                } else if e == 34 || e == 92 || e == 47 || e == 98 || e == 102 || e == 110 || e == 114 || e == 116 {
                    p = p + 2
                } else {
                    return 0
                }
                p = JSONTape.skipPlainStringBytes(buf, from: p, end: end)
            } else {
                p = p + 1
            }
        }
        0
    }

    /// Scans a number; returns `(endIndex << 1) | isInteger`, or `0` if invalid.
    private static fun scanNumber(_ buf: Span<u8>, from start: usize, end: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start < end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result == 0 || ((result >> 1) > (start as u64) && (result >> 1) <= (end as u64))
    } {
        var p: usize = start
        var integer: u64 = 1
        if p < end && buf[p] == 45 {
            p = p + 1
        }
        if p >= end {
            return 0
        }
        if buf[p] == 48 {
            p = p + 1
        } else if buf[p] >= 49 && buf[p] <= 57 {
            p = p + 1
            for p < end && buf[p] >= 48 && buf[p] <= 57 invariant p >= start + 1 && p <= end limit end - p {
                p = p + 1
            }
        } else {
            return 0
        }
        if p < end && buf[p] == 46 {
            integer = 0
            p = p + 1
            let fractionStart: usize = p
            for p < end && buf[p] >= 48 && buf[p] <= 57 invariant p >= start + 1 && p <= end limit end - p {
                p = p + 1
            }
            if p == fractionStart {
                return 0
            }
        }
        if p < end && (buf[p] == 101 || buf[p] == 69) {
            integer = 0
            p = p + 1
            if p < end && (buf[p] == 43 || buf[p] == 45) {
                p = p + 1
            }
            let exponentStart: usize = p
            for p < end && buf[p] >= 48 && buf[p] <= 57 invariant p >= start + 1 && p <= end limit end - p {
                p = p + 1
            }
            if p == exponentStart {
                return 0
            }
        }
        ((p as u64) << 1) | integer
    }

    /// Matches `true`/`false`/`null` at `start`; returns `(endIndex << 4) | kind`, or `0` if none matches.
    private static fun scanLiteral(_ buf: Span<u8>, from start: usize, end: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start < end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result == 0 || ((result >> 4) > (start as u64) && (result >> 4) <= (end as u64) && (result >> 4) <= (start as u64) + 5)
    } {
        if start + 4 <= end && buf[start] == 116 && buf[start + 1] == 114 && buf[start + 2] == 117 && buf[start + 3] == 101 {
            return (((start + 4) as u64) << 4) | 2
        }
        if start + 5 <= end && buf[start] == 102 && buf[start + 1] == 97 && buf[start + 2] == 108 && buf[start + 3] == 115 && buf[start + 4] == 101 {
            return (((start + 5) as u64) << 4) | 1
        }
        if start + 4 <= end && buf[start] == 110 && buf[start + 1] == 117 && buf[start + 2] == 108 && buf[start + 3] == 108 {
            return (((start + 4) as u64) << 4) | 8
        }
        0
    }

    private static fun result(_ status: u64, _ slots: usize) -> u64 {
        (status << 32) | (slots as u64)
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
        if n == 0 || n > buf.count {
            return JSONTape.result(JSONStatus.invalid, 0)
        }
        if n > 4_294_967_295 {
            return JSONTape.result(JSONStatus.tooLarge, 0)
        }
        if stack.count < maxDepth * 2 {
            return JSONTape.result(JSONStatus.tooDeep, 0)
        }
        let whole: Span<u8> = buf[0..n]
        if !UTF8.isValid(whole) {
            return JSONTape.result(JSONStatus.invalid, 0)
        }
        var t: usize = 0
        var depth: usize = 0
        // RFC 8259 §8.1: a leading UTF-8 byte-order mark is tolerated (and skipped), as AemiJSON does.
        var pos: usize = 0
        if n >= 3 && buf[0] == 0xEF && buf[1] == 0xBB && buf[2] == 0xBF {
            pos = 3
        }
        pos = JSONTape.skipWhitespace(buf, from: pos, end: n)
        // state: 0 = value, 1 = after value, 2 = key-or-close (first), 3 = key (after comma), 4 = value-or-close (array first)
        var state: u8 = 0
        for true invariant depth <= maxDepth && t <= tape.count && pos <= n limit (n - pos) + 1 {
            pos = JSONTape.skipWhitespace(buf, from: pos, end: n)
            if state == 1 {
                if depth == 0 {
                    if pos != n {
                        return JSONTape.result(JSONStatus.invalid, t)
                    }
                    return JSONTape.result(JSONStatus.ok, t)
                }
                if pos >= n {
                    return JSONTape.result(JSONStatus.invalid, t)
                }
                let c: u8 = buf[pos]
                let open: usize = stack[(depth - 1) * 2] as usize
                if open >= tape.count {
                    return JSONTape.result(JSONStatus.invalid, t)
                }
                let isObject: bool = (tape[open] >> 60) == 5
                if c == 44 {
                    pos = pos + 1
                    state = isObject ? 3 : 0
                } else if (c == 125 && isObject) || (c == 93 && !isObject) {
                    let count: u64 = stack[(depth - 1) * 2 + 1] as u64
                    if count > 268_435_455 {
                        return JSONTape.result(JSONStatus.tooLarge, t)
                    }
                    tape[open] = TapeSlot.packContainer(tape[open] >> 60, count: count, next: t as u64)
                    depth = depth - 1
                    pos = pos + 1
                    if depth > 0 {
                        let parent: usize = (depth - 1) * 2 + 1
                        if stack[parent] >= 268_435_455 {
                            return JSONTape.result(JSONStatus.tooLarge, t)
                        }
                        stack[parent] = stack[parent] + 1
                    }
                } else {
                    return JSONTape.result(JSONStatus.invalid, t)
                }
            } else if state == 2 || state == 3 {
                if pos >= n {
                    return JSONTape.result(JSONStatus.invalid, t)
                }
                let c: u8 = buf[pos]
                if state == 2 && c == 125 {
                    if depth == 0 {
                        return JSONTape.result(JSONStatus.invalid, t)
                    }
                    let open: usize = stack[(depth - 1) * 2] as usize
                    if open >= tape.count {
                        return JSONTape.result(JSONStatus.invalid, t)
                    }
                    tape[open] = TapeSlot.packContainer(5, count: 0, next: t as u64)
                    depth = depth - 1
                    pos = pos + 1
                    if depth > 0 {
                        let parent: usize = (depth - 1) * 2 + 1
                        if stack[parent] >= 268_435_455 {
                            return JSONTape.result(JSONStatus.tooLarge, t)
                        }
                        stack[parent] = stack[parent] + 1
                    }
                    state = 1
                } else if c == 34 {
                    let scanned: u64 = JSONTape.scanString(buf, from: pos, end: n)
                    if scanned == 0 {
                        return JSONTape.result(JSONStatus.invalid, t)
                    }
                    let after: usize = (scanned >> 1) as usize
                    if t >= tape.count {
                        return JSONTape.result(JSONStatus.tapeFull, t)
                    }
                    if after - pos - 2 > 67_108_863 {
                        return JSONTape.result(JSONStatus.tooLarge, t)
                    }
                    tape[t] = TapeSlot.packScalar(4, offset: (pos + 1) as u64, length: (after - pos - 2) as u64, flags: scanned & 1)
                    t = t + 1
                    pos = JSONTape.skipWhitespace(buf, from: after, end: n)
                    if pos >= n || buf[pos] != 58 {
                        return JSONTape.result(JSONStatus.invalid, t)
                    }
                    pos = pos + 1
                    state = 0
                } else {
                    return JSONTape.result(JSONStatus.invalid, t)
                }
            } else {
                if pos >= n {
                    return JSONTape.result(JSONStatus.invalid, t)
                }
                let c: u8 = buf[pos]
                if state == 4 && c == 93 {
                    if depth == 0 {
                        return JSONTape.result(JSONStatus.invalid, t)
                    }
                    let open: usize = stack[(depth - 1) * 2] as usize
                    if open >= tape.count {
                        return JSONTape.result(JSONStatus.invalid, t)
                    }
                    tape[open] = TapeSlot.packContainer(6, count: 0, next: t as u64)
                    depth = depth - 1
                    pos = pos + 1
                    if depth > 0 {
                        let parent: usize = (depth - 1) * 2 + 1
                        if stack[parent] >= 268_435_455 {
                            return JSONTape.result(JSONStatus.tooLarge, t)
                        }
                        stack[parent] = stack[parent] + 1
                    }
                    state = 1
                } else if c == 123 || c == 91 {
                    if TapeDepth.isExceeding(deepest: (depth + 1) as i64, limit: maxDepth as i64) {
                        return JSONTape.result(JSONStatus.tooDeep, t)
                    }
                    if t >= tape.count {
                        return JSONTape.result(JSONStatus.tapeFull, t)
                    }
                    let tag: u64 = c == 123 ? 5 : 6
                    tape[t] = TapeSlot.packContainer(tag, count: 0, next: 0)
                    stack[depth * 2] = t as u32
                    stack[depth * 2 + 1] = 0
                    t = t + 1
                    depth = depth + 1
                    pos = pos + 1
                    state = c == 123 ? 2 : 4
                } else {
                    var finished: bool = true
                    if t >= tape.count {
                        return JSONTape.result(JSONStatus.tapeFull, t)
                    }
                    if c == 34 {
                        let scanned: u64 = JSONTape.scanString(buf, from: pos, end: n)
                        if scanned == 0 {
                            return JSONTape.result(JSONStatus.invalid, t)
                        }
                        let after: usize = (scanned >> 1) as usize
                        if after - pos - 2 > 67_108_863 {
                            return JSONTape.result(JSONStatus.tooLarge, t)
                        }
                        tape[t] = TapeSlot.packScalar(4, offset: (pos + 1) as u64, length: (after - pos - 2) as u64, flags: scanned & 1)
                        pos = after
                    } else if c == 45 || (c >= 48 && c <= 57) {
                        let scanned: u64 = JSONTape.scanNumber(buf, from: pos, end: n)
                        if scanned == 0 {
                            return JSONTape.result(JSONStatus.invalid, t)
                        }
                        let after: usize = (scanned >> 1) as usize
                        if after - pos > 67_108_863 {
                            return JSONTape.result(JSONStatus.tooLarge, t)
                        }
                        tape[t] = TapeSlot.packScalar(3, offset: pos as u64, length: (after - pos) as u64, flags: scanned & 1)
                        pos = after
                    } else {
                        let lit: u64 = JSONTape.scanLiteral(buf, from: pos, end: n)
                        if lit == 0 {
                            return JSONTape.result(JSONStatus.invalid, t)
                        }
                        let after: usize = (lit >> 4) as usize
                        let kindBits: u64 = lit & 0xF
                        let kind: u64 = kindBits == 8 ? 0 : kindBits
                        tape[t] = TapeSlot.packScalar(kind, offset: pos as u64, length: (after - pos) as u64, flags: 0)
                        pos = after
                    }
                    t = t + 1
                    if depth > 0 {
                        let parent: usize = (depth - 1) * 2 + 1
                        if stack[parent] >= 268_435_455 {
                            return JSONTape.result(JSONStatus.tooLarge, t)
                        }
                        stack[parent] = stack[parent] + 1
                    }
                    state = 1
                }
            }
        }
        JSONTape.result(JSONStatus.invalid, t)
    }

    /// Tape index of the value of member `key` of the object at tape index `object`, or `0xFFFF_FFFF` if absent / not an object.
    /// First match wins. Keys are compared on their raw (still escaped) bytes.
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
        let count: usize = TapeSlot.aux(head) as usize
        var i: usize = object + 1
        for _ in 0..count invariant i >= object + 1 && i <= tape.count {
            if i + 1 >= tape.count {
                return 0xFFFF_FFFF
            }
            let k: u64 = tape[i]
            let off: usize = TapeSlot.low(k) as usize
            let len: usize = TapeSlot.length(k) as usize
            var same: bool = len == key.count && off + len <= buf.count
            if same {
                for j in 0..len {
                    if buf[off + j] != key[j] {
                        same = false
                    }
                }
            }
            if same {
                return i + 1
            }
            let following: usize = TapeSlot.next(after: (i + 1) as u64, tape[i + 1]) as usize
            if following > tape.count || following <= i {
                return 0xFFFF_FFFF
            }
            i = following
        }
        0xFFFF_FFFF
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

/// JSON string content decoding/encoding (RFC 8259 §7): `\uXXXX` incl. surrogate pairs -> UTF-8, and minimal escaping.
/// Port of AemiJSON's `JSONString` decoded-bytes path; every access is bounds-guarded so it is `proven` stand-alone.
pub struct JSONString {
    /// Reads 4 hex digits at `buf[at..at+4)` (caller guarantees `at + 4 <= buf.count`).
    private static fun hex4(_ buf: Span<u8>, at position: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 4 <= buf.count
        ensures result <= 65_535
    } {
        (ASCII.hexValue(buf[position]) << 12) | (ASCII.hexValue(buf[position + 1]) << 8) | (ASCII.hexValue(buf[position + 2]) << 4) | ASCII.hexValue(buf[position + 3])
    }

    /// Appends the UTF-8 encoding of `codePoint` (<= 0x10FFFF) at `out[at..)`; returns the new cursor.
    private static fun putUTF8(out: inout Span<u8>, at position: usize, _ codePoint: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 4 <= out.count && codePoint <= 1_114_111
        ensures result > position && result <= position + 4
    } {
        if codePoint < 0x80 {
            out[position] = codePoint as u8
            return position + 1
        }
        if codePoint < 0x800 {
            out[position] = (0xC0 | (codePoint >> 6)) as u8
            out[position + 1] = (0x80 | (codePoint & 0x3F)) as u8
            return position + 2
        }
        if codePoint < 0x10000 {
            out[position] = (0xE0 | (codePoint >> 12)) as u8
            out[position + 1] = (0x80 | ((codePoint >> 6) & 0x3F)) as u8
            out[position + 2] = (0x80 | (codePoint & 0x3F)) as u8
            return position + 3
        }
        out[position] = (0xF0 | (codePoint >> 18)) as u8
        out[position + 1] = (0x80 | ((codePoint >> 12) & 0x3F)) as u8
        out[position + 2] = (0x80 | ((codePoint >> 6) & 0x3F)) as u8
        out[position + 3] = (0x80 | (codePoint & 0x3F)) as u8
        position + 4
    }

    /// Decodes the string content `buf[start..end)` (between the quotes, as indexed by `JSONTape`) into `out`.
    /// Returns the decoded byte length, or `out.count + 1` if it does not fit or an escape is malformed.
    /// Lone surrogates decode to U+FFFD.
    pub static fun unescape(_ buf: Span<u8>, start: usize, end: usize, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var o: usize = 0
        var p: usize = start
        for p < end invariant p >= start && p <= end && o <= out.count limit end - p {
            if o + 4 > out.count {
                return out.count + 1
            }
            let c: u8 = buf[p]
            if c != 92 {
                out[o] = c
                o = o + 1
                p = p + 1
            } else {
                if p + 1 >= end {
                    return out.count + 1
                }
                let e: u8 = buf[p + 1]
                if e == 117 {
                    if p + 6 > end {
                        return out.count + 1
                    }
                    var cp: u32 = JSONString.hex4(buf, at: p + 2)
                    p = p + 6
                    if cp >= 0xD800 && cp <= 0xDBFF && p + 6 <= end && buf[p] == 92 && buf[p + 1] == 117 {
                        let low: u32 = JSONString.hex4(buf, at: p + 2)
                        if low >= 0xDC00 && low <= 0xDFFF {
                            cp = 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00)
                            p = p + 6
                        }
                    }
                    if cp >= 0xD800 && cp <= 0xDFFF {
                        cp = 0xFFFD
                    }
                    o = JSONString.putUTF8(inout out, at: o, cp)
                } else {
                    var r: u8 = e
                    if e == 98 {
                        r = 8
                    }
                    if e == 102 {
                        r = 12
                    }
                    if e == 110 {
                        r = 10
                    }
                    if e == 114 {
                        r = 13
                    }
                    if e == 116 {
                        r = 9
                    }
                    out[o] = r
                    o = o + 1
                    p = p + 2
                }
            }
        }
        o
    }

    /// Appends `src[0..n)` JSON-escaped (no quotes) at `out[at..)` with the short escapes `\" \\ \b \f \n \r \t` and `\u00xx` for other
    /// controls (the escaping AemiJSON and `JSON.stringify` use); returns the new cursor or `out.count + 1` on overflow.
    pub static fun appendEscaped(out: inout Span<u8>, at position: usize, _ src: Span<u8>, length n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= src.count && src.count <= 1_000_000_000 && position <= out.count && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var p: usize = position
        let hexDigits: Span<u8> = "0123456789abcdef"
        for i in 0..n invariant p >= position && p <= out.count {
            if p + 6 > out.count {
                return out.count + 1
            }
            let c: u8 = src[i]
            if c == 34 || c == 92 {
                out[p] = 92
                out[p + 1] = c
                p = p + 2
            } else if c == 10 {
                out[p] = 92
                out[p + 1] = 110
                p = p + 2
            } else if c == 13 {
                out[p] = 92
                out[p + 1] = 114
                p = p + 2
            } else if c == 9 {
                out[p] = 92
                out[p + 1] = 116
                p = p + 2
            } else if c == 8 {
                out[p] = 92
                out[p + 1] = 98
                p = p + 2
            } else if c == 12 {
                out[p] = 92
                out[p + 1] = 102
                p = p + 2
            } else if c < 32 {
                out[p] = 92
                out[p + 1] = 117
                out[p + 2] = 48
                out[p + 3] = 48
                out[p + 4] = hexDigits[(c >> 4) as usize]
                out[p + 5] = hexDigits[(c & 15) as usize]
                p = p + 6
            } else {
                out[p] = c
                p = p + 1
            }
        }
        p
    }
}

test "JSONTape accepts valid RFC 8259 documents and indexes members in one pass" {
    var tape = Span<u64>(capacity: 64)
    var stack = Span<u32>(capacity: 16)
    let doc: Span<u8> = "{\"a\":1,\"body\":\"hi\\n\",\"n\":[1,2.5,{\"x\":null}],\"t\":true,\"f\":false,\"e\":-0.5e+3}"
    let r: u64 = JSONTape.parse(doc, length: doc.count, inout tape, inout stack, maxDepth: 8)
    let count: usize = (r & 0xFFFF_FFFF) as usize
    let okStatus: bool = (r >> 32) == JSONStatus.ok && count == 18
    let body: usize = JSONTape.member(doc, tape, object: 0, key: "body")
    let bodySlot: u64 = tape[body]
    let bodyOk: bool = JSONTape.kind(tape, index: body) == JSONKind.string && TapeSlot.flags(bodySlot) == 1 && TapeSlot.length(bodySlot) == 4
    let nIndex: usize = JSONTape.member(doc, tape, object: 0, key: "n")
    let arrayOk: bool = JSONTape.kind(tape, index: nIndex) == JSONKind.array && TapeSlot.aux(tape[nIndex]) == 3
    let tIndex: usize = JSONTape.member(doc, tape, object: 0, key: "t")
    let fIndex: usize = JSONTape.member(doc, tape, object: 0, key: "f")
    let literalsOk: bool = JSONTape.kind(tape, index: tIndex) == JSONKind.boolTrue && JSONTape.kind(tape, index: fIndex) == JSONKind.boolFalse
    let eIndex: usize = JSONTape.member(doc, tape, object: 0, key: "e")
    let numberOk: bool = JSONTape.kind(tape, index: eIndex) == JSONKind.number && TapeSlot.flags(tape[eIndex]) == 0
    let aIndex: usize = JSONTape.member(doc, tape, object: 0, key: "a")
    let intOk: bool = JSONTape.kind(tape, index: aIndex) == JSONKind.number && TapeSlot.flags(tape[aIndex]) == 1
    let missing: bool = JSONTape.member(doc, tape, object: 0, key: "zzz") == 0xFFFF_FFFF
    okStatus && bodyOk && arrayOk && literalsOk && numberOk && intOk && missing
}

test "JSONTape rejects malformed JSON, bad escapes, invalid UTF-8 and over-deep nesting" {
    var tape = Span<u64>(capacity: 64)
    var stack = Span<u32>(capacity: 16)
    let invalid: u64 = JSONStatus.invalid
    var all: bool = true
    let docs: Span<u8> = "{"
    let bad0: Span<u8> = "{"
    let bad1: Span<u8> = "[1,]"
    let bad2: Span<u8> = "{\"a\":}"
    let bad3: Span<u8> = "01"
    let bad4: Span<u8> = "1."
    let bad5: Span<u8> = "\"\\x\""
    let bad6: Span<u8> = "nul"
    let bad7: Span<u8> = "[1] x"
    let bad8: Span<u8> = "{\"a\":1,}"
    let bad9: Span<u8> = "{bad json"
    let bad10: Span<u8> = "\"\\u12\""
    let bad11: Span<u8> = "[\"a\tb\"]"
    let bad12: Span<u8> = "{\"a\" 1}"
    let bad13: Span<u8> = "-"
    let bad14: Span<u8> = "[1 2]"
    all = all && (JSONTape.parse(bad0, length: bad0.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad1, length: bad1.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad2, length: bad2.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad3, length: bad3.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad4, length: bad4.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad5, length: bad5.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad6, length: bad6.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad7, length: bad7.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad8, length: bad8.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad9, length: bad9.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad10, length: bad10.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad11, length: bad11.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad12, length: bad12.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad13, length: bad13.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad14, length: bad14.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    // overlong UTF-8 (C0 80) inside a string is rejected by the RFC 3629 validator
    var utf = Span<u8>(capacity: 8)
    utf[0] = 34
    utf[1] = 0xC0
    utf[2] = 0x80
    utf[3] = 34
    all = all && (JSONTape.parse(utf, length: 4, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    // depth: 5 nested arrays exceed maxDepth 4 but pass at 5
    let deep: Span<u8> = "[[[[[]]]]]"
    all = all && (JSONTape.parse(deep, length: deep.count, inout tape, inout stack, maxDepth: 4) >> 32) == JSONStatus.tooDeep
    all = all && (JSONTape.parse(deep, length: deep.count, inout tape, inout stack, maxDepth: 5) >> 32) == JSONStatus.ok
    // valid UTF-8 (2-, 3-, 4-byte) accepted
    let good: Span<u8> = "[\"café ✓ 😀\"]"
    all = all && (JSONTape.parse(good, length: good.count, inout tape, inout stack, maxDepth: 8) >> 32) == JSONStatus.ok
    all && docs.count == 1
}

test "JSONString decodes escapes and surrogate pairs and re-escapes control characters" {
    var out = Span<u8>(capacity: 64)
    let src: Span<u8> = "a\\n\\u00e9\\ud83d\\ude00\\\"b"
    let n: usize = JSONString.unescape(src, start: 0, end: src.count, inout out)
    // 'a' LF U+00E9(C3 A9) U+1F600(F0 9F 98 80) '"' 'b'
    let decoded: bool = n == 10 && out[0] == 97 && out[1] == 10 && out[2] == 0xC3 && out[3] == 0xA9
        && out[4] == 0xF0 && out[5] == 0x9F && out[6] == 0x98 && out[7] == 0x80 && out[8] == 34 && out[9] == 98
    var enc = Span<u8>(capacity: 64)
    let raw: Span<u8> = "x\"\\\n\t"
    let m: usize = JSONString.appendEscaped(inout enc, at: 0, raw, length: raw.count)
    let encoded: bool = m == 9 && enc[0] == 120 && enc[1] == 92 && enc[2] == 34 && enc[3] == 92 && enc[4] == 92 && enc[5] == 92 && enc[6] == 110 && enc[7] == 92 && enc[8] == 116
    let bad: Span<u8> = "\\u12"
    let overflow: bool = JSONString.unescape(bad, start: 0, end: bad.count, inout out) == out.count + 1
    decoded && encoded && overflow
}

test "regression: lone and mis-ordered surrogate escapes are rejected, valid pairs and a leading BOM are accepted" {
    var tape = Span<u64>(capacity: 32)
    var stack = Span<u32>(capacity: 16)
    let invalid: u64 = JSONStatus.invalid
    let loneHigh: Span<u8> = "[\"\\uD800\"]"
    let loneLow: Span<u8> = "[\"\\uDC00\"]"
    let invertedPair: Span<u8> = "[\"\\uDd1e\\uD834\"]"
    let highThenText: Span<u8> = "[\"\\uD800abc\"]"
    let highThenOtherEscape: Span<u8> = "[\"\\uD800\\n\"]"
    let highThenNonLow: Span<u8> = "[\"\\uD800\\u0041\"]"
    let loneInKey: Span<u8> = "{\"\\uDFAA\":0}"
    let pair: Span<u8> = "[\"\\uD834\\uDD1E\"]"
    var ok: bool = (JSONTape.parse(loneHigh, length: loneHigh.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    ok = ok && (JSONTape.parse(loneLow, length: loneLow.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    ok = ok && (JSONTape.parse(invertedPair, length: invertedPair.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    ok = ok && (JSONTape.parse(highThenText, length: highThenText.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    ok = ok && (JSONTape.parse(highThenOtherEscape, length: highThenOtherEscape.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    ok = ok && (JSONTape.parse(highThenNonLow, length: highThenNonLow.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    ok = ok && (JSONTape.parse(loneInKey, length: loneInKey.count, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
    ok = ok && (JSONTape.parse(pair, length: pair.count, inout tape, inout stack, maxDepth: 8) >> 32) == JSONStatus.ok
    var bom = Span<u8>(capacity: 8)
    bom[0] = 0xEF
    bom[1] = 0xBB
    bom[2] = 0xBF
    bom[3] = 123
    bom[4] = 125
    ok = ok && (JSONTape.parse(bom, length: 5, inout tape, inout stack, maxDepth: 8) >> 32) == JSONStatus.ok
    // a BOM alone, or two BOMs, is still not a document
    bom[3] = 0xEF
    bom[4] = 0xBB
    bom[5] = 0xBF
    ok && (JSONTape.parse(bom, length: 3, inout tape, inout stack, maxDepth: 8) >> 32) == invalid && (JSONTape.parse(bom, length: 6, inout tape, inout stack, maxDepth: 8) >> 32) == invalid
}

test "regression: control characters escape as AemiJSON does - b and f short forms, other controls as u00xx, DEL and non-ASCII verbatim" {
    var src = Span<u8>(capacity: 8)
    src[0] = 8
    src[1] = 12
    src[2] = 1
    src[3] = 31
    src[4] = 127
    src[5] = 0xC3
    src[6] = 0xA9
    var out = Span<u8>(capacity: 64)
    let n: usize = JSONString.appendEscaped(inout out, at: 0, src, length: 7)
    // \b \f \u0001 \u001f DEL é
    n == 2 + 2 + 6 + 6 + 1 + 2 && out[0] == 92 && out[1] == 98 && out[2] == 92 && out[3] == 102 && out[4] == 92 && out[5] == 117
        && out[9] == 49 && out[14] == 49 && out[15] == 102 && out[16] == 127 && out[17] == 0xC3 && out[18] == 0xA9
}
