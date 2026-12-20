// style:disable:file lint cyclomatic_complexity file_length -- RFC 6901 JSON Pointer & exact Int64 decoder; multiline formatted
/// Navigation over a parsed `JSONTape`: object members by decoded key (the last duplicate wins), array elements, RFC 6901 JSON
/// Pointer resolution and exact integer conversion. Port of AemiJSON's `JSON.member`/`element`, `JSONPointer` and
/// `JSONNumber.parseInteger`, with the same results on every input (differentially tested).
proven mod al.std.encoding.json.query

use al.std.core.bytes
use al.std.core.tape
use al.std.encoding.json.json

/// Result codes of ``JSONQuery/pointer`` (high 32 bits of its result).
pub struct JSONQueryStatus: Sendable {
    /// Pointer resolved to a tape node (`0`).
    pub static let ok: u32 = 0
    /// The pointer is not empty and does not start with `/` (RFC 6901 §3).
    pub static let invalidSyntax: u32 = 1
    /// No member or element matched the pointer (`2`).
    pub static let notFound: u32 = 2
    /// A key or token is longer than the scratch space the caller supplied.
    pub static let scratchTooSmall: u32 = 3
}

/// Member, element, pointer and integer access over a tape.
pub struct JSONQuery: Sendable {
    /// Tape index returned when nothing matches.
    pub static let none: usize = 0xFFFF_FFFF

    /// Whether the string slot `keySlot` equals `token[0..tokenLength)` once decoded. `2` = the key needs more scratch than given.
    private static fun keyEquals(_ buf: Span<u8>, _ keySlot: u64, _ token: Span<u8>, _ tokenLength: usize, scratch: inout Span<u8>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires tokenLength <= token.count && token.count <= 1_000_000_000 && buf.count <= 1_000_000_000 && scratch.count <= 1_000_000_000
    } {
        let start: usize = TapeSlot.low(keySlot) as usize
        let length: usize = TapeSlot.length(keySlot) as usize
        if start > buf.count || length > buf.count - start {
            return 0
        }
        if TapeSlot.flags(keySlot) == 0 {
            if length != tokenLength {
                return 0
            }
            for i in 0..length {
                if buf[start + i] != token[i] {
                    return 0
                }
            }
            return 1
        }
        let decoded: usize = JSONString.unescape(buf, start: start, end: start + length, inout scratch)
        if decoded > scratch.count {
            return 2
        }
        if decoded != tokenLength {
            return 0
        }
        for i in 0..decoded {
            if scratch[i] != token[i] {
                return 0
            }
        }
        1
    }

    /// Tape index of the value of member `token` of the object at `object` (the LAST member with that decoded key), `none` if absent,
    /// not an object, or `scratch` too small for a key (reported as `none`; use ``pointer`` to tell the cases apart).
    pub static fun member(_ buf: Span<u8>, _ tape: Span<u64>, object: usize, _ token: Span<u8>, length tokenLength: usize, scratch: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires tokenLength <= token.count && token.count <= 1_000_000_000 && buf.count <= 1_000_000_000
        requires tape.count <= 1_000_000 && scratch.count <= 1_000_000_000
        ensures result == 4_294_967_295 || result < tape.count
    } {
        if object >= tape.count {
            return JSONQuery.none
        }
        let head: u64 = tape[object]
        if TapeSlot.tag(head) != 5 {
            return JSONQuery.none
        }
        let count: usize = TapeSlot.aux(head) as usize
        var i: usize = object + 1
        var found: usize = JSONQuery.none
        for _ in 0..count invariant i <= tape.count && (found == 4_294_967_295 || found < tape.count) {
            if i + 1 >= tape.count {
                return found
            }
            if JSONQuery.keyEquals(buf, tape[i], token, tokenLength, inout scratch) == 1 {
                found = i + 1
            }
            let following: usize = TapeSlot.next(after: (i + 1) as u64, tape[i + 1]) as usize
            if following > tape.count || following <= i {
                return found
            }
            i = following
        }
        found
    }

    /// Tape index of element `index` of the array at `array`, or `none`.
    pub static fun element(_ tape: Span<u64>, array: usize, index: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires tape.count <= 1_000_000
        ensures result == 4_294_967_295 || result < tape.count
    } {
        if array >= tape.count {
            return JSONQuery.none
        }
        let head: u64 = tape[array]
        if TapeSlot.tag(head) != 6 {
            return JSONQuery.none
        }
        let count: usize = TapeSlot.aux(head) as usize
        if index >= count {
            return JSONQuery.none
        }
        var i: usize = array + 1
        for _ in 0..index invariant i <= tape.count {
            if i >= tape.count {
                return JSONQuery.none
            }
            let following: usize = TapeSlot.next(after: i as u64, tape[i]) as usize
            if following > tape.count || following <= i {
                return JSONQuery.none
            }
            i = following
        }
        if i >= tape.count {
            return JSONQuery.none
        }
        i
    }

    /// Parses an RFC 6901 §4 array index token: `0` or `[1-9][0-9]*`; anything else (sign, leading zero, `-`, space) is `none`.
    private static fun arrayIndex(_ token: Span<u8>, _ length: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires length <= token.count && token.count <= 1_000_000_000
    } {
        if length == 0 {
            return JSONQuery.none
        }
        if token[0] == 48 {
            return length == 1 ? 0 : JSONQuery.none
        }
        if token[0] < 49 || token[0] > 57 {
            return JSONQuery.none
        }
        var v: usize = 0
        for i in 0..length invariant v <= 4_294_967_295 && i <= length {
            let c: u8 = token[i]
            if c < 48 || c > 57 {
                return JSONQuery.none
            }
            if v >= 429_496_729 { // beyond any tape index (keeps v * 10 + 9 below 2^32)
                return JSONQuery.none
            }
            v = v * 10 + ((c - 48) as usize)
        }
        v
    }

    /// Resolves the RFC 6901 pointer `pointer[0..pointerLength)` from the root (tape index 0). Returns `(status << 32) | tapeIndex`.
    /// `scratch` is split in two halves: one for the unescaped reference token, one for decoding object keys; either half too small
    /// for a token or key gives `JSONQueryStatus.scratchTooSmall`.
    // style:disable:next lint function_body_length -- multiline formatted
    pub static fun pointer(_ buf: Span<u8>, _ tape: Span<u64>, _ pointer: Span<u8>, length pointerLength: usize, scratch: inout Span<u8>) -> u64
    spec {
        effects no_alloc, no_recursion
        requires pointerLength <= pointer.count && pointer.count <= 1_000_000_000 && buf.count <= 1_000_000_000
        requires tape.count <= 1_000_000 && scratch.count <= 1_000_000_000
    } {
        if tape.count == 0 {
            return ((JSONQueryStatus.notFound as u64) << 32)
        }
        if pointerLength == 0 {
            return 0
        }
        if pointer[0] != 47 {
            return ((JSONQueryStatus.invalidSyntax as u64) << 32)
        }
        let half: usize = scratch.count / 2
        var tokenBuf: Span<u8> = scratch[0..half]
        var keyBuf: Span<u8> = scratch[half..scratch.count]
        var node: usize = 0
        var position: usize = 1
        for _ in 0..(pointerLength + 1) invariant position >= 1 && position <= pointerLength + 1 && node <= tape.count {
            // one reference token: pointer[position .. end), unescaped `~1` -> `/`, `~0` -> `~` (other `~x` stay as written)
            var end: usize = position
            for end < pointerLength && pointer[end] != 47 invariant end >= position && end <= pointerLength limit pointerLength - end + 1 {
                end = end + 1
            }
            var length: usize = 0
            var i: usize = position
            for i < end invariant i >= position && i <= end && length <= tokenBuf.count limit end - i + 1 {
                if length >= tokenBuf.count {
                    return ((JSONQueryStatus.scratchTooSmall as u64) << 32)
                }
                let c: u8 = pointer[i]
                if c == 126 && i + 1 < end && pointer[i + 1] == 49 {
                    tokenBuf[length] = 47
                    i = i + 2
                } else if c == 126 && i + 1 < end && pointer[i + 1] == 48 {
                    tokenBuf[length] = 126
                    i = i + 2
                } else {
                    tokenBuf[length] = c
                    i = i + 1
                }
                length = length + 1
            }
            if node >= tape.count {
                return ((JSONQueryStatus.notFound as u64) << 32)
            }
            let kind: u64 = TapeSlot.tag(tape[node])
            var next: usize = JSONQuery.none
            if kind == 5 {
                next = JSONQuery.member(buf, tape, object: node, tokenBuf, length: length, inout keyBuf)
                if next == JSONQuery.none {
                    // distinguish "absent" from "a key was longer than the scratch": retry with the real needed size is the caller's job
                    var tooBig: bool = false
                    let count: usize = TapeSlot.aux(tape[node]) as usize
                    var k: usize = node + 1
                    for _ in 0..count invariant k <= tape.count {
                        if k + 1 >= tape.count {
                            break
                        }
                        let keySlot: u64 = tape[k]
                        if TapeSlot.flags(keySlot) != 0 && (TapeSlot.length(keySlot) as usize) > keyBuf.count {
                            tooBig = true
                        }
                        let following: usize = TapeSlot.next(after: (k + 1) as u64, tape[k + 1]) as usize
                        if following > tape.count || following <= k {
                            break
                        }
                        k = following
                    }
                    if tooBig {
                        return ((JSONQueryStatus.scratchTooSmall as u64) << 32)
                    }
                }
            } else if kind == 6 {
                let index: usize = JSONQuery.arrayIndex(tokenBuf, length)
                if index != JSONQuery.none {
                    next = JSONQuery.element(tape, array: node, index: index)
                }
            }
            if next == JSONQuery.none {
                return ((JSONQueryStatus.notFound as u64) << 32)
            }
            node = next
            if end >= pointerLength {
                return (node as u64)
            }
            position = end + 1
        }
        (node as u64)
    }

    /// Whether the number at `index` is an integer that fits `Int64`, read exactly. Status: 0 = ok, 1 = not a number, 2 = not an integer lexeme (fraction or exponent), 3 = outside `Int64`.
    pub static fun integerStatus(_ buf: Span<u8>, _ tape: Span<u64>, index: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000
        ensures result <= 3
    } {
        if index >= tape.count {
            return 1
        }
        let slot: u64 = tape[index]
        if TapeSlot.tag(slot) != 3 {
            return 1
        }
        if TapeSlot.flags(slot) != 1 {
            return 2
        }
        let start: usize = TapeSlot.low(slot) as usize
        let length: usize = TapeSlot.length(slot) as usize
        if start > buf.count || length > buf.count - start || length == 0 {
            return 1
        }
        var i: usize = 0
        var negative: bool = false
        if buf[start] == 45 {
            negative = true
            i = 1
        }
        var magnitude: u64 = 0
        for k in i..length invariant magnitude <= 9_223_372_036_854_775_808 {
            let c: u8 = buf[start + k]
            if c < 48 || c > 57 {
                return 1
            }
            let d: u64 = (c - 48) as u64
            if magnitude > 922_337_203_685_477_580 {
                return 3
            }
            if magnitude == 922_337_203_685_477_580 && (negative ? d > 8 : d > 7) {
                return 3
            }
            magnitude = magnitude * 10 + d
        }
        0
    }

    /// The value for which ``integerStatus`` returned 0.
    pub static fun integerValue(_ buf: Span<u8>, _ tape: Span<u64>, index: usize) -> i64
    spec {
        effects no_alloc, no_recursion
        requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000
    } {
        if index >= tape.count {
            return 0
        }
        let slot: u64 = tape[index]
        let start: usize = TapeSlot.low(slot) as usize
        let length: usize = TapeSlot.length(slot) as usize
        if start > buf.count || length > buf.count - start || length == 0 {
            return 0
        }
        var negative: bool = false
        var i: usize = 0
        if buf[start] == 45 {
            negative = true
            i = 1
        }
        var magnitude: u64 = 0
        for k in i..length {
            let c: u8 = buf[start + k]
            if c < 48 || c > 57 {
                return 0
            }
            if magnitude > 922_337_203_685_477_580 {
                return 0
            }
            magnitude = magnitude * 10 + ((c - 48) as u64)
        }
        if negative {
            if magnitude == 9_223_372_036_854_775_808 {
                return -9_223_372_036_854_775_807 - 1
            }
            return 0 - (magnitude as i64)
        }
        if magnitude > 9_223_372_036_854_775_807 {
            return 0
        }
        magnitude as i64
    }
}

test "JSONQuery resolves RFC 6901 pointers: ~0 ~1 escapes, escaped keys, duplicate keys (last wins), array index grammar" {
    var tape = Span<u64>(capacity: 64)
    var stack = Span<u32>(capacity: 16)
    var scratch = Span<u8>(capacity: 128)
    let doc: Span<u8> = "{\"a/b\":1,\"m~n\":2,\"k\\u0065y\":3,\"dup\":10,\"dup\":20,\"arr\":[5,6,7],\"\":9}"
    let r: u64 = JSONTape.parse(doc, length: doc.count, inout tape, inout stack, maxDepth: 8)
    var ok: bool = (r >> 32) == 0
    let slash: Span<u8> = "/a~1b"
    let tilde: Span<u8> = "/m~0n"
    let escapedKey: Span<u8> = "/key"
    let dup: Span<u8> = "/dup"
    let element: Span<u8> = "/arr/2"
    let emptyKey: Span<u8> = "/"
    var q: u64 = JSONQuery.pointer(doc, tape, slash, length: slash.count, inout scratch)
    ok = ok && (q >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (q & 0xFFFF_FFFF) as usize) == 1
    q = JSONQuery.pointer(doc, tape, tilde, length: tilde.count, inout scratch)
    ok = ok && (q >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (q & 0xFFFF_FFFF) as usize) == 2
    q = JSONQuery.pointer(doc, tape, escapedKey, length: escapedKey.count, inout scratch)
    ok = ok && (q >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (q & 0xFFFF_FFFF) as usize) == 3
    q = JSONQuery.pointer(doc, tape, dup, length: dup.count, inout scratch)
    ok = ok && (q >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (q & 0xFFFF_FFFF) as usize) == 20
    q = JSONQuery.pointer(doc, tape, element, length: element.count, inout scratch)
    ok = ok && (q >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (q & 0xFFFF_FFFF) as usize) == 7
    q = JSONQuery.pointer(doc, tape, emptyKey, length: emptyKey.count, inout scratch)
    ok = ok && (q >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (q & 0xFFFF_FFFF) as usize) == 9
    let whole: Span<u8> = ""
    q = JSONQuery.pointer(doc, tape, whole, length: 0, inout scratch)
    ok = ok && q == 0
    let leadingZero: Span<u8> = "/arr/01"
    let plus: Span<u8> = "/arr/+1"
    let dash: Span<u8> = "/arr/-"
    let beyond: Span<u8> = "/arr/3"
    let noSlash: Span<u8> = "arr"
    let missing: Span<u8> = "/nope"
    ok = ok && (JSONQuery.pointer(doc, tape, leadingZero, length: leadingZero.count, inout scratch) >> 32) == JSONQueryStatus.notFound as u64
    ok = ok && (JSONQuery.pointer(doc, tape, plus, length: plus.count, inout scratch) >> 32) == JSONQueryStatus.notFound as u64
    ok = ok && (JSONQuery.pointer(doc, tape, dash, length: dash.count, inout scratch) >> 32) == JSONQueryStatus.notFound as u64
    ok = ok && (JSONQuery.pointer(doc, tape, beyond, length: beyond.count, inout scratch) >> 32) == JSONQueryStatus.notFound as u64
    ok = ok && (JSONQuery.pointer(doc, tape, noSlash, length: noSlash.count, inout scratch) >> 32) == JSONQueryStatus.invalidSyntax as u64
    ok && (JSONQuery.pointer(doc, tape, missing, length: missing.count, inout scratch) >> 32) == JSONQueryStatus.notFound as u64
}

test "JSONQuery reads integers exactly at the Int64 boundaries and refuses fractions, exponents and overflow" {
    var tape = Span<u64>(capacity: 32)
    var stack = Span<u32>(capacity: 8)
    let doc: Span<u8> = "[9223372036854775807,-9223372036854775808,9223372036854775808,-9223372036854775809,1.5,1e3,-0,0,12]"
    let r: u64 = JSONTape.parse(doc, length: doc.count, inout tape, inout stack, maxDepth: 4)
    var ok: bool = (r >> 32) == 0
    ok = ok && JSONQuery.integerStatus(doc, tape, index: 1) == 0 && JSONQuery.integerValue(doc, tape, index: 1) == 9_223_372_036_854_775_807
    ok = ok && JSONQuery.integerStatus(doc, tape, index: 2) == 0 && JSONQuery.integerValue(doc, tape, index: 2) == -9_223_372_036_854_775_807 - 1
    ok = ok && JSONQuery.integerStatus(doc, tape, index: 3) == 3 && JSONQuery.integerStatus(doc, tape, index: 4) == 3
    ok = ok && JSONQuery.integerStatus(doc, tape, index: 5) == 2 && JSONQuery.integerStatus(doc, tape, index: 6) == 2
    ok = ok && JSONQuery.integerStatus(doc, tape, index: 7) == 0 && JSONQuery.integerValue(doc, tape, index: 7) == 0
    ok = ok && JSONQuery.integerStatus(doc, tape, index: 8) == 0 && JSONQuery.integerValue(doc, tape, index: 8) == 0
    ok = ok && JSONQuery.integerStatus(doc, tape, index: 9) == 0 && JSONQuery.integerValue(doc, tape, index: 9) == 12
    ok && JSONQuery.integerStatus(doc, tape, index: 0) == 1 && JSONQuery.integerStatus(doc, tape, index: 99) == 1
}
