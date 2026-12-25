/// Navigation over a parsed `JSONTape`: object members by decoded key (the last duplicate wins), array elements, RFC 6901 JSON
/// Pointer resolution and exact `i64` integer conversion (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// let doc: Span<u8> = "[42]"
/// var tape = Span<u64>(stack: 16)
/// var stk = Span<u32>(stack: 8)
/// let _r: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stk, maxDepth: 4)
/// expect(JSONQuery.integerStatus(doc, tape, index: 1) == 0 && JSONQuery.integerValue(doc, tape, index: 1) == 42)
/// ```
proven mod al.std.encoding.json.query

use al.std.core.bytes
use al.std.core.tape
use al.std.encoding.json.json
use al.std.encoding.json.json_string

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

    /// Compares two byte slices `a[aStart..aStart+n)` and `b[0..n)`.
    private static fun slicesEqual(_ a: Span<u8>, at aStart: usize, _ b: Span<u8>, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires aStart <= a.count && n <= a.count - aStart && n <= b.count
    } {
        for i in 0..n {
            if a[aStart + i] != b[i] {
                return false
            }
        }
        true
    }

    /// Whether the string slot `keySlot` equals `token[0..tokenLength)` once decoded. `2` = the key needs more scratch than given.
    private static fun keyEquals(_ buf: Span<u8>, _ keySlot: u64, _ token: Span<u8>, _ tokenLength: usize, scratch: inout Span<u8>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires tokenLength <= token.count && token.count <= 1_000_000_000 && buf.count <= 1_000_000_000 && scratch.count <= 1_000_000_000
    } {
        let start = TapeSlot.low(keySlot) as usize
        let length = TapeSlot.length(keySlot) as usize
        if start > buf.count || length > buf.count - start {
            return 0
        }
        if TapeSlot.flags(keySlot) == 0 {
            return length == tokenLength && JSONQuery.slicesEqual(buf, at: start, token, length: length) ? 1 : 0
        }
        let decoded: usize = JSONString.unescape(buf, start: start, end: start + length, &scratch)
        if decoded > scratch.count {
            return 2
        }
        decoded == tokenLength && JSONQuery.slicesEqual(scratch, at: 0, token, length: decoded) ? 1 : 0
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
        let count = TapeSlot.aux(head) as usize
        var i: usize = object + 1
        var found: usize = JSONQuery.none
        for _ in 0..count invariant i <= tape.count && (found == 4_294_967_295 || found < tape.count) {
            if i + 1 >= tape.count {
                return found
            }
            if JSONQuery.keyEquals(buf, tape[i], token, tokenLength, &scratch) == 1 {
                found = i + 1
            }
            let following = TapeSlot.next(after: (i + 1) as u64, tape[i + 1]) as usize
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
        let count = TapeSlot.aux(head) as usize
        if index >= count {
            return JSONQuery.none
        }
        var i: usize = array + 1
        for _ in 0..index invariant i <= tape.count {
            if i >= tape.count {
                return JSONQuery.none
            }
            let following = TapeSlot.next(after: i as u64, tape[i]) as usize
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
        if token[0] == '0' {
            return length == 1 ? 0 : JSONQuery.none
        }
        if token[0] < '1' || token[0] > '9' {
            return JSONQuery.none
        }
        var v: usize = 0
        for i in 0..length invariant v <= 4_294_967_295 && i <= length {
            let c: u8 = token[i]
            if c < '0' || c > '9' {
                return JSONQuery.none
            }
            if v >= 429_496_729 { // beyond any tape index (keeps v * 10 + 9 below 2^32)
                return JSONQuery.none
            }
            v = v * 10 + ((c - '0') as usize)
        }
        v
    }

    /// Unescapes one RFC 6901 reference token `pointer[start..end)` (`~1` -> `/`, `~0` -> `~`) into `tokenBuf`.
    /// Returns the decoded byte length, `tokenBuf.count + 1` on overflow, or `tokenBuf.count + 2` on invalid `~` escape.
    private static fun unescapeToken(_ pointer: Span<u8>, start: usize, end: usize, tokenBuf: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= pointer.count && pointer.count <= 1_000_000_000 && tokenBuf.count <= 1_000_000_000
        ensures result <= tokenBuf.count + 2
    } {
        var length: usize = 0
        var i: usize = start
        for i < end invariant i >= start && i <= end && length <= tokenBuf.count limit end - i + 1 {
            if length >= tokenBuf.count {
                return tokenBuf.count + 1
            }
            let c: u8 = pointer[i]
            if c == '~' {
                if i + 1 >= end || (pointer[i + 1] != '1' && pointer[i + 1] != '0') {
                    return tokenBuf.count + 2
                }
                tokenBuf[length] = pointer[i + 1] == '1' ? '/' : '~'
                i += 2
            } else {
                tokenBuf[length] = c
                i += 1
            }
            length += 1
        }
        length
    }

    /// Returns `true` when any escaped key of the object at `node` exceeds `keyCap` bytes.
    private static fun hasOversizedEscapedKey(_ tape: Span<u64>, object node: usize, keyCap: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires node < tape.count && tape.count <= 1_000_000
    } {
        let count = TapeSlot.aux(tape[node]) as usize
        var k: usize = node + 1
        for _ in 0..count invariant k <= tape.count {
            if k + 1 >= tape.count {
                return false
            }
            let keySlot: u64 = tape[k]
            if TapeSlot.flags(keySlot) != 0 && (TapeSlot.length(keySlot) as usize) > keyCap {
                return true
            }
            let following = TapeSlot.next(after: (k + 1) as u64, tape[k + 1]) as usize
            if following > tape.count || following <= k {
                return false
            }
            k = following
        }
        false
    }

    /// Resolves one unescaped pointer token against `tape[node]`, returning `(status << 32) | nextNode`.
    private static fun stepPointerNode(
        _ buf: Span<u8>,
        _ tape: Span<u64>,
        node: usize,
        _ tokenBuf: Span<u8>,
        tokenLength: usize,
        keyBuf: inout Span<u8>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000
        requires tokenLength <= tokenBuf.count && tokenBuf.count <= 1_000_000_000 && keyBuf.count <= 1_000_000_000
    } {
        if node >= tape.count {
            return (JSONQueryStatus.notFound as u64) << 32
        }
        let kind: u64 = TapeSlot.tag(tape[node])
        if kind == 5 {
            let next: usize = JSONQuery.member(buf, tape, object: node, tokenBuf, length: tokenLength, &keyBuf)
            if next != JSONQuery.none {
                return next as u64
            }
            if JSONQuery.hasOversizedEscapedKey(tape, object: node, keyCap: keyBuf.count) {
                return (JSONQueryStatus.scratchTooSmall as u64) << 32
            }
            return (JSONQueryStatus.notFound as u64) << 32
        }
        if kind == 6 {
            let index: usize = JSONQuery.arrayIndex(tokenBuf, tokenLength)
            if index != JSONQuery.none {
                let next: usize = JSONQuery.element(tape, array: node, index: index)
                if next != JSONQuery.none {
                    return next as u64
                }
            }
        }
        (JSONQueryStatus.notFound as u64) << 32
    }

    /// Finds the next `'/'` in `pointer[start..end)` or returns `end` when none remains.
    private static fun findNextSlash(_ pointer: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= pointer.count && pointer.count <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var pos: usize = start
        for pos < end && pointer[pos] != '/' invariant pos >= start && pos <= end limit end - pos + 1 {
            pos += 1
        }
        pos
    }

    /// Resolves the RFC 6901 pointer `pointer[0..pointerLength)` from the root (tape index 0). Returns `(status << 32) | tapeIndex`.
    /// `scratch` is split in two halves: one for the unescaped reference token, one for decoding object keys; either half too small
    /// for a token or key gives `JSONQueryStatus.scratchTooSmall`.
    pub static fun pointer(
        _ buf: Span<u8>,
        _ tape: Span<u64>,
        _ pointer: Span<u8>,
        length pointerLength: usize,
        scratch: inout Span<u8>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires pointerLength <= pointer.count && pointer.count <= 1_000_000_000 && buf.count <= 1_000_000_000
        requires tape.count <= 1_000_000 && scratch.count <= 1_000_000_000
    } {
        if tape.count == 0 {
            return (JSONQueryStatus.notFound as u64) << 32
        }
        if pointerLength == 0 {
            return 0
        }
        if pointer[0] != '/' {
            return (JSONQueryStatus.invalidSyntax as u64) << 32
        }
        let half: usize = scratch.count / 2
        var tokenBuf: Span<u8> = scratch[0..half]
        var keyBuf: Span<u8> = scratch[half..scratch.count]
        var node: usize = 0
        var position: usize = 1
        for _ in 0..(pointerLength + 1) invariant position >= 1 && position <= pointerLength + 1 && node <= tape.count {
            let end: usize = JSONQuery.findNextSlash(pointer, from: position, end: pointerLength)
            let length: usize = JSONQuery.unescapeToken(pointer, start: position, end: end, &tokenBuf)
            if length == tokenBuf.count + 2 {
                return (JSONQueryStatus.invalidSyntax as u64) << 32
            }
            if length > tokenBuf.count {
                return (JSONQueryStatus.scratchTooSmall as u64) << 32
            }
            let stepped: u64 = JSONQuery.stepPointerNode(buf, tape, node: node, tokenBuf, tokenLength: length, &keyBuf)
            if (stepped >> 32) != 0 {
                return stepped
            }
            node = (stepped & 0xFFFF_FFFF) as usize
            if end >= pointerLength {
                return node as u64
            }
            position = end + 1
        }
        node as u64
    }

    /// Checks whether unsigned decimal digits `buf[start..end)` fit inside signed `i64` (allowing `2^63` when `negative`).
    /// Returns `0` = fits, `1` = non-digit, `3` = overflows `i64`.
    private static fun checkInt64Digits(_ buf: Span<u8>, start: usize, end: usize, negative: bool) -> u32
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result <= 3
    } {
        let maxLastDigit: u64 = negative ? 8 : 7
        var magnitude: u64 = 0
        for k in start..end invariant magnitude <= 9_223_372_036_854_775_808 {
            let c: u8 = buf[k]
            if c < '0' || c > '9' {
                return 1
            }
            let d = (c - '0') as u64
            if magnitude > 922_337_203_685_477_580 || (magnitude == 922_337_203_685_477_580 && d > maxLastDigit) {
                return 3
            }
            magnitude = magnitude * 10 + d
        }
        0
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
        let start = TapeSlot.low(slot) as usize
        let length = TapeSlot.length(slot) as usize
        if start > buf.count || length > buf.count - start || length == 0 {
            return 1
        }
        let negative: bool = buf[start] == '-'
        let digitStart: usize = negative ? start + 1 : start
        JSONQuery.checkInt64Digits(buf, start: digitStart, end: start + length, negative: negative)
    }

    /// Parses unsigned decimal digits `buf[start..end)` into a `u64` (returns `0` on non-digit or overflow beyond `2^63`).
    private static fun parseMagnitude(_ buf: Span<u8>, start: usize, end: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000
    } {
        var magnitude: u64 = 0
        for k in start..end {
            let c: u8 = buf[k]
            if c < '0' || c > '9' || magnitude > 922_337_203_685_477_580 {
                return 0
            }
            magnitude = magnitude * 10 + ((c - '0') as u64)
        }
        magnitude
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
        let start = TapeSlot.low(slot) as usize
        let length = TapeSlot.length(slot) as usize
        if start > buf.count || length > buf.count - start || length == 0 {
            return 0
        }
        let negative: bool = buf[start] == '-'
        let digitStart: usize = negative ? start + 1 : start
        let magnitude: u64 = JSONQuery.parseMagnitude(buf, start: digitStart, end: start + length)
        if negative {
            if magnitude == 9_223_372_036_854_775_808 {
                return -9_223_372_036_854_775_807 - 1
            }
            return 0 - (magnitude as i64)
        }
        magnitude > 9_223_372_036_854_775_807 ? 0 : (magnitude as i64)
    }
}

test "JSONQuery resolves RFC 6901 pointers: ~0 ~1 escapes, escaped keys, duplicate keys & empty key" {
    var tape = Span<u64>(stack: 64)
    var stack = Span<u32>(stack: 16)
    var scratch = Span<u8>(stack: 128)
    let doc: Span<u8> = #"{"a/b":1,"m~n":2,"k\u0065y":3,"dup":10,"dup":20,"arr":[5,6,7],"":9}"#
    let r: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stack, maxDepth: 8)
    expect((r >> 32) == 0)
    let slash: Span<u8> = "/a~1b"
    let tilde: Span<u8> = "/m~0n"
    let escapedKey: Span<u8> = "/key"
    let dup: Span<u8> = "/dup"
    let element: Span<u8> = "/arr/2"
    let emptyKey: Span<u8> = "/"
    let whole: Span<u8> = ""
    let qSlash: u64 = JSONQuery.pointer(doc, tape, slash, length: slash.count, &scratch)
    let qTilde: u64 = JSONQuery.pointer(doc, tape, tilde, length: tilde.count, &scratch)
    let qEsc: u64 = JSONQuery.pointer(doc, tape, escapedKey, length: escapedKey.count, &scratch)
    let qDup: u64 = JSONQuery.pointer(doc, tape, dup, length: dup.count, &scratch)
    let qElem: u64 = JSONQuery.pointer(doc, tape, element, length: element.count, &scratch)
    let qEmpty: u64 = JSONQuery.pointer(doc, tape, emptyKey, length: emptyKey.count, &scratch)
    expect((qSlash >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (qSlash & 0xFFFF_FFFF) as usize) == 1)
    expect((qTilde >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (qTilde & 0xFFFF_FFFF) as usize) == 2)
    expect((qEsc >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (qEsc & 0xFFFF_FFFF) as usize) == 3)
    expect((qDup >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (qDup & 0xFFFF_FFFF) as usize) == 20)
    expect((qElem >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (qElem & 0xFFFF_FFFF) as usize) == 7)
    expect((qEmpty >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (qEmpty & 0xFFFF_FFFF) as usize) == 9)
    expect(JSONQuery.pointer(doc, tape, whole, length: 0, &scratch) == 0)
}

test "JSONQuery rejects invalid RFC 6901 array indices, missing keys & syntax errors" {
    var tape = Span<u64>(stack: 64)
    var stack = Span<u32>(stack: 16)
    var scratch = Span<u8>(stack: 128)
    let doc: Span<u8> = #"{"arr":[5,6,7]}"#
    let _r: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stack, maxDepth: 8)
    let leadingZero: Span<u8> = "/arr/01"
    let plus: Span<u8> = "/arr/+1"
    let dash: Span<u8> = "/arr/-"
    let beyond: Span<u8> = "/arr/3"
    let noSlash: Span<u8> = "arr"
    let missing: Span<u8> = "/nope"
    expect((JSONQuery.pointer(doc, tape, leadingZero, length: leadingZero.count, &scratch) >> 32) == JSONQueryStatus.notFound as u64)
    expect((JSONQuery.pointer(doc, tape, plus, length: plus.count, &scratch) >> 32) == JSONQueryStatus.notFound as u64)
    expect((JSONQuery.pointer(doc, tape, dash, length: dash.count, &scratch) >> 32) == JSONQueryStatus.notFound as u64)
    expect((JSONQuery.pointer(doc, tape, beyond, length: beyond.count, &scratch) >> 32) == JSONQueryStatus.notFound as u64)
    expect((JSONQuery.pointer(doc, tape, noSlash, length: noSlash.count, &scratch) >> 32) == JSONQueryStatus.invalidSyntax as u64)
    expect((JSONQuery.pointer(doc, tape, missing, length: missing.count, &scratch) >> 32) == JSONQueryStatus.notFound as u64)
}

test "JSONQuery reads integers exactly at the Int64 boundaries and refuses fractions, exponents and overflow" {
    var tape = Span<u64>(stack: 32)
    var stack = Span<u32>(stack: 8)
    let doc: Span<u8> = "[9223372036854775807,-9223372036854775808,9223372036854775808,-9223372036854775809,1.5,1e3,-0,0,12]"
    let r: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stack, maxDepth: 4)
    expect((r >> 32) == 0)
    expect(JSONQuery.integerStatus(doc, tape, index: 1) == 0 && JSONQuery.integerValue(doc, tape, index: 1) == 9_223_372_036_854_775_807)
    expect(JSONQuery.integerStatus(doc, tape, index: 2) == 0 && JSONQuery.integerValue(doc, tape, index: 2) == -9_223_372_036_854_775_807 - 1)
    expect(JSONQuery.integerStatus(doc, tape, index: 3) == 3 && JSONQuery.integerStatus(doc, tape, index: 4) == 3)
    expect(JSONQuery.integerStatus(doc, tape, index: 5) == 2 && JSONQuery.integerStatus(doc, tape, index: 6) == 2)
    expect(JSONQuery.integerStatus(doc, tape, index: 7) == 0 && JSONQuery.integerValue(doc, tape, index: 7) == 0)
    expect(JSONQuery.integerStatus(doc, tape, index: 8) == 0 && JSONQuery.integerValue(doc, tape, index: 8) == 0)
    expect(JSONQuery.integerStatus(doc, tape, index: 9) == 0 && JSONQuery.integerValue(doc, tape, index: 9) == 12)
    expect(JSONQuery.integerStatus(doc, tape, index: 0) == 1)
    expect(JSONQuery.integerStatus(doc, tape, index: 99) == 1)
}
