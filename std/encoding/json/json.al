// style:disable:file lint function_body_length cyclomatic_complexity -- RFC 8259 iterative tape parser state machine.
proven mod al.std.encoding.json.json

use al.std.core.tape
use al.std.encoding.json.json_scan
use al.std.encoding.json.json_string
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
        pos = JSONScan.skipWhitespace(buf, from: pos, end: n)
        // state: 0 = value, 1 = after value, 2 = key-or-close (first), 3 = key (after comma), 4 = value-or-close (array first)
        var state: u8 = 0
        for true invariant depth <= maxDepth && t <= tape.count && pos <= n limit (n - pos) + 1 {
            pos = JSONScan.skipWhitespace(buf, from: pos, end: n)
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
                let open = stack[(depth - 1) * 2] as usize
                if open >= tape.count {
                    return JSONTape.result(JSONStatus.invalid, t)
                }
                let isObject: bool = (tape[open] >> 60) == 5
                if c == ',' {
                    pos += 1
                    state = isObject ? 3 : 0
                } else if (c == '}' && isObject) || (c == ']' && !isObject) {
                    let count = stack[(depth - 1) * 2 + 1] as u64
                    if count > 268_435_455 {
                        return JSONTape.result(JSONStatus.tooLarge, t)
                    }
                    tape[open] = TapeSlot.packContainer(tape[open] >> 60, count: count, next: t as u64)
                    depth -= 1
                    pos += 1
                    if depth > 0 {
                        let parent: usize = (depth - 1) * 2 + 1
                        if stack[parent] >= 268_435_455 {
                            return JSONTape.result(JSONStatus.tooLarge, t)
                        }
                        stack[parent] += 1
                    }
                } else {
                    return JSONTape.result(JSONStatus.invalid, t)
                }
            } else if state == 2 || state == 3 {
                if pos >= n {
                    return JSONTape.result(JSONStatus.invalid, t)
                }
                let c: u8 = buf[pos]
                if state == 2 && c == '}' {
                    if depth == 0 {
                        return JSONTape.result(JSONStatus.invalid, t)
                    }
                    let open = stack[(depth - 1) * 2] as usize
                    if open >= tape.count {
                        return JSONTape.result(JSONStatus.invalid, t)
                    }
                    tape[open] = TapeSlot.packContainer(5, count: 0, next: t as u64)
                    depth -= 1
                    pos += 1
                    if depth > 0 {
                        let parent: usize = (depth - 1) * 2 + 1
                        if stack[parent] >= 268_435_455 {
                            return JSONTape.result(JSONStatus.tooLarge, t)
                        }
                        stack[parent] += 1
                    }
                    state = 1
                } else if c == '"' {
                    let scanned: u64 = JSONScan.scanString(buf, from: pos, end: n)
                    if scanned == 0 {
                        return JSONTape.result(JSONStatus.invalid, t)
                    }
                    let after = (scanned >> 1) as usize
                    if t >= tape.count {
                        return JSONTape.result(JSONStatus.tapeFull, t)
                    }
                    if after - pos - 2 > 67_108_863 {
                        return JSONTape.result(JSONStatus.tooLarge, t)
                    }
                    tape[t] = TapeSlot.packScalar(4, offset: (pos + 1) as u64, length: (after - pos - 2) as u64, flags: scanned & 1)
                    t += 1
                    pos = JSONScan.skipWhitespace(buf, from: after, end: n)
                    if pos >= n || buf[pos] != ':' {
                        return JSONTape.result(JSONStatus.invalid, t)
                    }
                    pos += 1
                    state = 0
                } else {
                    return JSONTape.result(JSONStatus.invalid, t)
                }
            } else {
                if pos >= n {
                    return JSONTape.result(JSONStatus.invalid, t)
                }
                let c: u8 = buf[pos]
                if state == 4 && c == ']' {
                    if depth == 0 {
                        return JSONTape.result(JSONStatus.invalid, t)
                    }
                    let open = stack[(depth - 1) * 2] as usize
                    if open >= tape.count {
                        return JSONTape.result(JSONStatus.invalid, t)
                    }
                    tape[open] = TapeSlot.packContainer(6, count: 0, next: t as u64)
                    depth -= 1
                    pos += 1
                    if depth > 0 {
                        let parent: usize = (depth - 1) * 2 + 1
                        if stack[parent] >= 268_435_455 {
                            return JSONTape.result(JSONStatus.tooLarge, t)
                        }
                        stack[parent] += 1
                    }
                    state = 1
                } else if c == '{' || c == '[' {
                    if TapeDepth.isExceeding(deepest: (depth + 1) as i64, limit: maxDepth as i64) {
                        return JSONTape.result(JSONStatus.tooDeep, t)
                    }
                    if t >= tape.count {
                        return JSONTape.result(JSONStatus.tapeFull, t)
                    }
                    let tag: u64 = c == '{' ? 5 : 6
                    tape[t] = TapeSlot.packContainer(tag, count: 0, next: 0)
                    stack[depth * 2] = t as u32
                    stack[depth * 2 + 1] = 0
                    t += 1
                    depth += 1
                    pos += 1
                    state = c == '{' ? 2 : 4
                } else {
                    var finished = true
                    if t >= tape.count {
                        return JSONTape.result(JSONStatus.tapeFull, t)
                    }
                    if c == '"' {
                        let scanned: u64 = JSONScan.scanString(buf, from: pos, end: n)
                        if scanned == 0 {
                            return JSONTape.result(JSONStatus.invalid, t)
                        }
                        let after = (scanned >> 1) as usize
                        if after - pos - 2 > 67_108_863 {
                            return JSONTape.result(JSONStatus.tooLarge, t)
                        }
                        tape[t] = TapeSlot.packScalar(4, offset: (pos + 1) as u64, length: (after - pos - 2) as u64, flags: scanned & 1)
                        pos = after
                    } else if c == '-' || (c >= '0' && c <= '9') {
                        let scanned: u64 = JSONScan.scanNumber(buf, from: pos, end: n)
                        if scanned == 0 {
                            return JSONTape.result(JSONStatus.invalid, t)
                        }
                        let after = (scanned >> 1) as usize
                        if after - pos > 67_108_863 {
                            return JSONTape.result(JSONStatus.tooLarge, t)
                        }
                        tape[t] = TapeSlot.packScalar(3, offset: pos as u64, length: (after - pos) as u64, flags: scanned & 1)
                        pos = after
                    } else {
                        let lit: u64 = JSONScan.scanLiteral(buf, from: pos, end: n)
                        if lit == 0 {
                            return JSONTape.result(JSONStatus.invalid, t)
                        }
                        let after = (lit >> 4) as usize
                        let kindBits: u64 = lit & 0xF
                        let kind: u64 = kindBits == 8 ? 0 : kindBits
                        tape[t] = TapeSlot.packScalar(kind, offset: pos as u64, length: (after - pos) as u64, flags: 0)
                        pos = after
                    }
                    t += 1
                    if depth > 0 {
                        let parent: usize = (depth - 1) * 2 + 1
                        if stack[parent] >= 268_435_455 {
                            return JSONTape.result(JSONStatus.tooLarge, t)
                        }
                        stack[parent] += 1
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
        let count = TapeSlot.aux(head) as usize
        var i: usize = object + 1
        for _ in 0..count invariant i >= object + 1 && i <= tape.count {
            if i + 1 >= tape.count {
                return 0xFFFF_FFFF
            }
            let k: u64 = tape[i]
            let off = TapeSlot.low(k) as usize
            let len = TapeSlot.length(k) as usize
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
            let following = TapeSlot.next(after: (i + 1) as u64, tape[i + 1]) as usize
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

suite "JSONTape Zero-Alloc RFC 8259 Tape Parser & Member Lookup" {
    test "parses nested JSON object, resolves members by key, and rejects malformed trailing tokens" {
        let src: Span<u8> = #"{"ok":true,"n":42,"arr":[1,2]}"#
        var tape = Span<u64>(capacity: 32)
        var stack = Span<u32>(capacity: 32)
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
