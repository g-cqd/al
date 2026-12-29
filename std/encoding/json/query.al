/// Navigation over a parsed `JSONTape`: object members by decoded key (the last duplicate wins), array elements, RFC 6901 JSON
/// Pointer resolution and exact `i64` integer conversion (`proven`, `no_alloc`, `no_recursion`).
/// Uses a 4-byte streaming unescape comparator so escaped keys of any length match without scratch overflow.
///
/// ```al
/// let doc: Span<u8> = "[42]"
/// var tape = Span<u64>(stack: 16)
/// var stk = Span<u32>(stack: 8)
/// let _r: u64 = JSONTape.parse(doc, &tape, &stk, maxDepth: 4)
/// expect(JSONQuery.integerStatus(doc, tape, index: 1) == 0 && JSONQuery.integerValue(doc, tape, index: 1) == 42)
/// ```
proven mod al.std.encoding.json.query

use al.std.core.bytes
use al.std.core.tape
use al.std.encoding.json.json
use al.std.text.ascii

/// Result codes of ``JSONQuery/pointer`` (high 32 bits of its result).
pub struct JSONQueryStatus: Sendable {
    /// Pointer resolved to a tape node (`0`).
    pub static let ok: u32 = 0
    /// The pointer is not empty and does not start with `/` (RFC 6901 §3).
    pub static let invalidSyntax: u32 = 1
    /// No member or element matched the pointer (`2`).
    pub static let notFound: u32 = 2
    /// A pointer reference token is longer than the scratch space the caller supplied.
    pub static let scratchTooSmall: u32 = 3
}

/// Member, element, pointer and integer access over a tape.
pub struct JSONQuery: Sendable {
    /// Tape index returned when nothing matches.
    pub static let none: usize = 0xFFFF_FFFF

    private static fun slicesEqual(_ a: Span<u8>, at aStart: usize, _ b: Span<u8>, length n: usize) -> bool
    spec { effects no_alloc, no_recursion; requires aStart <= a.count && n <= a.count - aStart && n <= b.count } {
        for i in 0..n {
            if a[aStart + i] != b[i] { return false }
        }
        true
    }

    private static fun simpleEscape(_ c: u8) -> u8 spec { effects no_alloc, no_recursion } {
        switch c {
            case 'b' { 8 } case 'f' { 12 } case 'n' { '\n' } case 'r' { '\r' } case 't' { '\t' } default { c }
        }
    }

    private static fun hex4(_ buf: Span<u8>, at p: usize) -> u32
    spec { effects no_alloc, no_recursion; requires p <= 1_000_000_000 && p + 4 <= buf.count } {
        (ASCII.hexValue(buf[p]) << 12) | (ASCII.hexValue(buf[p + 1]) << 8)
            | (ASCII.hexValue(buf[p + 2]) << 4) | ASCII.hexValue(buf[p + 3])
    }

    private static fun encodeUTF84(out: inout Span<u8>, _ cp: u32) -> usize
    spec { effects no_alloc, no_recursion; requires out.count >= 4; ensures result >= 1 && result <= 4 } {
        if cp < 0x80 {
            out[0] = cp as u8
            return 1
        }
        if cp < 0x800 {
            out[0] = (0xC0 | (cp >> 6)) as u8
            out[1] = (0x80 | (cp & 0x3F)) as u8
            return 2
        }
        if cp < 0x10000 {
            out[0] = (0xE0 | (cp >> 12)) as u8
            out[1] = (0x80 | ((cp >> 6) & 0x3F)) as u8
            out[2] = (0x80 | (cp & 0x3F)) as u8
            return 3
        }
        out[0] = (0xF0 | (cp >> 18)) as u8
        out[1] = (0x80 | ((cp >> 12) & 0x3F)) as u8
        out[2] = (0x80 | ((cp >> 6) & 0x3F)) as u8
        out[3] = (0x80 | (cp & 0x3F)) as u8
        4
    }

    private static fun matchUnicodeEscape(
        _ buf: Span<u8>,
        pIn: usize,
        end limit: usize,
        _ token: Span<u8>,
        ti: usize,
        tokenLength: usize,
        adv: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pIn <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        requires ti <= tokenLength && tokenLength <= token.count && token.count <= 1_000_000_000 && adv.count >= 2
    } {
        if pIn + 6 > limit { return false }
        var cp: u32 = JSONQuery.hex4(buf, at: pIn + 2)
        var nextP: usize = pIn + 6
        if cp >= 0xD800 && cp <= 0xDBFF && nextP + 6 <= limit && buf[nextP] == '\\' && buf[nextP + 1] == 'u' {
            let low: u32 = JSONQuery.hex4(buf, at: nextP + 2)
            if low >= 0xDC00 && low <= 0xDFFF {
                cp = 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00)
                nextP += 6
            }
        }
        var u8buf = Span<u8>(stack: 4)
        let w: usize = JSONQuery.encodeUTF84(&u8buf, cp)
        if w > tokenLength - ti { return false }
        for k in 0..w {
            if token[ti + k] != u8buf[k] { return false }
        }
        adv[0] = nextP
        adv[1] = ti + w
        true
    }

    private static fun stepEscapedMatch(
        _ buf: Span<u8>,
        pIn: usize,
        end limit: usize,
        _ token: Span<u8>,
        ti: usize,
        tokenLength: usize,
        adv: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pIn < limit && limit <= buf.count && buf.count <= 1_000_000_000
        requires ti <= tokenLength && tokenLength <= token.count && token.count <= 1_000_000_000 && adv.count >= 2
    } {
        let c: u8 = buf[pIn]
        if c != '\\' {
            if ti >= tokenLength || token[ti] != c { return false }
            adv[0] = pIn + 1
            adv[1] = ti + 1
            return true
        }
        if pIn + 1 >= limit { return false }
        if buf[pIn + 1] == 'u' {
            return JSONQuery.matchUnicodeEscape(buf, pIn: pIn, end: limit, token, ti: ti, tokenLength: tokenLength, &adv)
        }
        if ti >= tokenLength || token[ti] != JSONQuery.simpleEscape(buf[pIn + 1]) { return false }
        adv[0] = pIn + 2
        adv[1] = ti + 1
        true
    }

    /// Streams RFC 8259 unescaping of `buf[start..end)` against `token[0..tokenLength)` using a 4-byte stack buffer.
    /// Supports arbitrarily long escaped keys with zero heap allocation and O(mismatch prefix) early exit.
    pub static fun unescapedKeyEquals(_ buf: Span<u8>, start: usize, end limit: usize, _ token: Span<u8>, tokenLength: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        requires tokenLength <= token.count && token.count <= 1_000_000_000
    } {
        var p: usize = start
        var ti: usize = 0
        var adv = Span<usize>(stack: 2)
        while p < limit invariant p >= start && p <= limit && ti <= tokenLength limit limit - p + 1 {
            if !JSONQuery.stepEscapedMatch(buf, pIn: p, end: limit, token, ti: ti, tokenLength: tokenLength, &adv) {
                return false
            }
            if adv[0] <= p || adv[0] > limit || adv[1] > tokenLength { return false }
            p = adv[0]
            ti = adv[1]
        }
        ti == tokenLength
    }

    private static fun keyEquals(_ buf: Span<u8>, _ keySlot: u64, _ token: Span<u8>, _ tokenLength: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires tokenLength <= token.count && token.count <= 1_000_000_000 && buf.count <= 1_000_000_000
    } {
        let start = TapeSlot.low(keySlot) as usize
        let length = TapeSlot.length(keySlot) as usize
        if start > buf.count || length > buf.count - start { return 0 }
        if TapeSlot.flags(keySlot) == 0 {
            return length == tokenLength && JSONQuery.slicesEqual(buf, at: start, token, length: length) ? 1 : 0
        }
        JSONQuery.unescapedKeyEquals(buf, start: start, end: start + length, token, tokenLength: tokenLength) ? 1 : 0
    }

    /// Tape index of the value of member `token` of the object at `object` (the LAST member with that decoded key), or `none`.
    pub static fun member(_ buf: Span<u8>, _ tape: Span<u64>, object: usize, _ token: Span<u8>, length tokenLength: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires tokenLength <= token.count && token.count <= 1_000_000_000 && buf.count <= 1_000_000_000
        requires tape.count <= 1_000_000
        ensures result == 4_294_967_295 || result < tape.count
    } {
        if object >= tape.count { return JSONQuery.none }
        let head: u64 = tape[object]
        if TapeSlot.tag(head) != 5 { return JSONQuery.none }
        let count = TapeSlot.aux(head) as usize
        var i: usize = object + 1
        var found: usize = JSONQuery.none
        for _ in 0..count invariant i <= tape.count && (found == 4_294_967_295 || found < tape.count) {
            if i + 1 >= tape.count { return found }
            let eq: u32 = JSONQuery.keyEquals(buf, tape[i], token, tokenLength)
            if eq == 2 { return JSONQuery.none }
            if eq == 1 { found = i + 1 }
            let following = TapeSlot.next(after: (i + 1) as u64, tape[i + 1]) as usize
            if following > tape.count || following <= i { return found }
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
        if array >= tape.count { return JSONQuery.none }
        let head: u64 = tape[array]
        if TapeSlot.tag(head) != 6 { return JSONQuery.none }
        let count = TapeSlot.aux(head) as usize
        if index >= count { return JSONQuery.none }
        var i: usize = array + 1
        for _ in 0..index invariant i <= tape.count {
            if i >= tape.count { return JSONQuery.none }
            let following = TapeSlot.next(after: i as u64, tape[i]) as usize
            if following > tape.count || following <= i { return JSONQuery.none }
            i = following
        }
        i >= tape.count ? JSONQuery.none : i
    }

    /// Parses an RFC 6901 §4 array index token: `0` or `[1-9][0-9]*`; anything else (sign, leading zero, `-`, space) is `none`.
    private static fun arrayIndex(_ token: Span<u8>, _ length: usize) -> usize
    spec { effects no_alloc, no_recursion; requires length <= token.count && token.count <= 1_000_000_000 } {
        if length == 0 { return JSONQuery.none }
        if token[0] == '0' { return length == 1 ? 0 : JSONQuery.none }
        if token[0] < '1' || token[0] > '9' { return JSONQuery.none }
        var v: usize = 0
        for i in 0..length invariant v <= 4_294_967_295 && i <= length {
            let c: u8 = token[i]
            if c < '0' || c > '9' || v >= 429_496_729 { return JSONQuery.none }
            v = v * 10 + ((c - '0') as usize)
        }
        v
    }

    /// Unescapes one RFC 6901 reference token `pointer[start..end)` (`~1` -> `/`, `~0` -> `~`) into `tokenBuf`.
    private static fun unescapeToken(_ pointer: Span<u8>, start: usize, end: usize, tokenBuf: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= pointer.count && pointer.count <= 1_000_000_000 && tokenBuf.count <= 1_000_000_000
        ensures result <= tokenBuf.count + 2
    } {
        var length: usize = 0
        var i: usize = start
        while i < end invariant i >= start && i <= end && length <= tokenBuf.count limit end - i + 1 {
            if length >= tokenBuf.count { return tokenBuf.count + 1 }
            let c: u8 = pointer[i]
            if c == '~' {
                if i + 1 >= end || (pointer[i + 1] != '1' && pointer[i + 1] != '0') { return tokenBuf.count + 2 }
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

    private static fun hasTilde(_ pointer: Span<u8>, start: usize, end: usize) -> bool
    spec { effects no_alloc, no_recursion; requires start <= end && end <= pointer.count && pointer.count <= 1_000_000_000 } {
        for i in start..end { if pointer[i] == '~' { return true } }
        false
    }

    private static fun stepPointerNode(_ buf: Span<u8>, _ tape: Span<u64>, node: usize, _ tokenBuf: Span<u8>, tokenLength: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000
        requires tokenLength <= tokenBuf.count && tokenBuf.count <= 1_000_000_000
    } {
        if node >= tape.count { return (JSONQueryStatus.notFound as u64) << 32 }
        let kind: u64 = TapeSlot.tag(tape[node])
        if kind == 5 {
            let next: usize = JSONQuery.member(buf, tape, object: node, tokenBuf, length: tokenLength)
            return next != JSONQuery.none ? (next as u64) : ((JSONQueryStatus.notFound as u64) << 32)
        }
        if kind == 6 {
            let index: usize = JSONQuery.arrayIndex(tokenBuf, tokenLength)
            if index != JSONQuery.none {
                let next: usize = JSONQuery.element(tape, array: node, index: index)
                if next != JSONQuery.none { return next as u64 }
            }
        }
        (JSONQueryStatus.notFound as u64) << 32
    }

    private static fun findNextSlash(_ pointer: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= pointer.count && pointer.count <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var pos: usize = start
        while pos < end && pointer[pos] != '/' invariant pos >= start && pos <= end limit end - pos + 1 { pos += 1 }
        pos
    }

    /// Resolves the RFC 6901 pointer `pointer[0..pointerLength)` from the root (tape index 0). Returns `(status << 32) | tapeIndex`.
    /// Zero-copy fast path for unescaped tokens (no stack bytes copied!); internal stack buffer handles `~0`/`~1` escapes.
    pub static fun pointer(_ buf: Span<u8>, _ tape: Span<u64>, _ pointer: Span<u8>, length pointerLength: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires pointerLength <= pointer.count && pointer.count <= 1_000_000_000 && buf.count <= 1_000_000_000
        requires tape.count <= 1_000_000
    } {
        if tape.count == 0 { return (JSONQueryStatus.notFound as u64) << 32 }
        if pointerLength == 0 { return 0 }
        if pointer[0] != '/' { return (JSONQueryStatus.invalidSyntax as u64) << 32 }
        var tokenBuf = Span<u8>(stack: 1024)
        var node: usize = 0
        var position: usize = 1
        for _ in 0..(pointerLength + 1) invariant position >= 1 && position <= pointerLength + 1 && node <= tape.count {
            let end: usize = JSONQuery.findNextSlash(pointer, from: position, end: pointerLength)
            var stepped: u64 = 0
            if !JSONQuery.hasTilde(pointer, start: position, end: end) {
                stepped = JSONQuery.stepPointerNode(buf, tape, node: node, pointer[position..end], tokenLength: end - position)
            } else {
                let length: usize = JSONQuery.unescapeToken(pointer, start: position, end: end, &tokenBuf)
                if length == tokenBuf.count + 2 { return (JSONQueryStatus.invalidSyntax as u64) << 32 }
                if length > tokenBuf.count { return (JSONQueryStatus.scratchTooSmall as u64) << 32 }
                stepped = JSONQuery.stepPointerNode(buf, tape, node: node, tokenBuf, tokenLength: length)
            }
            if (stepped >> 32) != 0 { return stepped }
            node = (stepped & 0xFFFF_FFFF) as usize
            if end >= pointerLength { return node as u64 }
            position = end + 1
        }
        node as u64
    }

    private static fun checkInt64Digits(_ buf: Span<u8>, start: usize, end: usize, negative: bool) -> u32
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buf.count && buf.count <= 1_000_000_000; ensures result <= 3 } {
        let maxLastDigit: u64 = negative ? 8 : 7
        var magnitude: u64 = 0
        for k in start..end invariant magnitude <= 9_223_372_036_854_775_808 {
            let c: u8 = buf[k]
            if c < '0' || c > '9' { return 1 }
            let d = (c - '0') as u64
            if magnitude > 922_337_203_685_477_580 || (magnitude == 922_337_203_685_477_580 && d > maxLastDigit) { return 3 }
            magnitude = magnitude * 10 + d
        }
        0
    }

    /// Whether the number at `index` is an integer that fits `Int64`, read exactly. Status: 0 = ok, 1 = not a number, 2 = fraction/exp, 3 = overflow.
    pub static fun integerStatus(_ buf: Span<u8>, _ tape: Span<u64>, index: usize) -> u32
    spec { effects no_alloc, no_recursion; requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000; ensures result <= 3 } {
        if index >= tape.count { return 1 }
        let slot: u64 = tape[index]
        if TapeSlot.tag(slot) != 3 { return 1 }
        if TapeSlot.flags(slot) != 1 { return 2 }
        let start = TapeSlot.low(slot) as usize
        let length = TapeSlot.length(slot) as usize
        if start > buf.count || length > buf.count - start || length == 0 { return 1 }
        let negative: bool = buf[start] == '-'
        JSONQuery.checkInt64Digits(buf, start: negative ? start + 1 : start, end: start + length, negative: negative)
    }

    private static fun parseMagnitude(_ buf: Span<u8>, start: usize, end: usize) -> u64
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buf.count && buf.count <= 1_000_000_000 } {
        var magnitude: u64 = 0
        for k in start..end {
            let c: u8 = buf[k]
            if c < '0' || c > '9' || magnitude > 922_337_203_685_477_580 { return 0 }
            magnitude = magnitude * 10 + ((c - '0') as u64)
        }
        magnitude
    }

    /// The value for which ``integerStatus`` returned 0.
    pub static fun integerValue(_ buf: Span<u8>, _ tape: Span<u64>, index: usize) -> i64
    spec { effects no_alloc, no_recursion; requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000 } {
        if index >= tape.count { return 0 }
        let slot: u64 = tape[index]
        let start = TapeSlot.low(slot) as usize
        let length = TapeSlot.length(slot) as usize
        if start > buf.count || length > buf.count - start || length == 0 { return 0 }
        let negative: bool = buf[start] == '-'
        let magnitude: u64 = JSONQuery.parseMagnitude(buf, start: negative ? start + 1 : start, end: start + length)
        if negative {
            if magnitude == 9_223_372_036_854_775_808 { return -9_223_372_036_854_775_807 - 1 }
            return 0 - (magnitude as i64)
        }
        magnitude > 9_223_372_036_854_775_807 ? 0 : (magnitude as i64)
    }
}

test "JSONQuery resolves RFC 6901 pointers, streaming escaped duplicate keys, and >128B escaped keys" {
    var tape = Span<u64>(stack: 64)
    var stack = Span<u32>(stack: 16)
    let doc: Span<u8> = #"{"a/b":1,"m~n":2,"k\u0065y":3,"dup":10,"dup":20,"arr":[5,6,7],"":9}"#
    expect((JSONTape.parse(doc, &tape, &stack, maxDepth: 8) >> 32) == 0)
    let qSlash: u64 = JSONQuery.pointer(doc, tape, b"/a~1b", length: 5)
    let qTilde: u64 = JSONQuery.pointer(doc, tape, b"/m~0n", length: 5)
    let qEsc: u64 = JSONQuery.pointer(doc, tape, b"/key", length: 4)
    let qDup: u64 = JSONQuery.pointer(doc, tape, b"/dup", length: 4)
    let qElem: u64 = JSONQuery.pointer(doc, tape, b"/arr/2", length: 6)
    let qEmpty: u64 = JSONQuery.pointer(doc, tape, b"/", length: 1)
    expect((qSlash >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (qSlash & 0xFFFF_FFFF) as usize) == 1)
    expect((qTilde >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (qTilde & 0xFFFF_FFFF) as usize) == 2)
    expect((qEsc >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (qEsc & 0xFFFF_FFFF) as usize) == 3)
    expect((qDup >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (qDup & 0xFFFF_FFFF) as usize) == 20)
    expect((qElem >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (qElem & 0xFFFF_FFFF) as usize) == 7)
    expect((qEmpty >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (qEmpty & 0xFFFF_FFFF) as usize) == 9)
    expect(JSONQuery.pointer(doc, tape, b"", length: 0) == 0)
    let dupEsc: Span<u8> = #"{"a":1,"\u0061":2}"#
    let _r2: u64 = JSONTape.parse(dupEsc, &tape, &stack, maxDepth: 4)
    let mIdx: usize = JSONQuery.member(dupEsc, tape, object: 0, b"a", length: 1)
    expect(mIdx != JSONQuery.none && JSONQuery.integerValue(dupEsc, tape, index: mIdx) == 2)
    var longDoc = Span<u8>(stack: 256)
    longDoc[0] = '{'
    longDoc[1] = '"'
    longDoc[2] = '\\'
    longDoc[3] = 'u'
    longDoc[4] = '0'
    longDoc[5] = '0'
    longDoc[6] = '6'
    longDoc[7] = '1'
    for i in 0..135 { longDoc[8 + i] = 'a' }
    longDoc[143] = '"'
    longDoc[144] = ':'
    longDoc[145] = '7'
    longDoc[146] = '}'
    var longKey = Span<u8>(stack: 136)
    for i in 0..136 { longKey[i] = 'a' }
    let _r3: u64 = JSONTape.parse(longDoc[0..147], &tape, &stack, maxDepth: 4)
    let lm: usize = JSONQuery.member(longDoc[0..147], tape, object: 0, longKey, length: 136)
    expect(lm != JSONQuery.none && JSONQuery.integerValue(longDoc[0..147], tape, index: lm) == 7)
}

test "JSONQuery rejects invalid RFC 6901 array indices, missing keys & syntax errors" {
    var tape = Span<u64>(stack: 64)
    var stack = Span<u32>(stack: 16)
    let doc: Span<u8> = #"{"arr":[5,6,7]}"#
    let _r: u64 = JSONTape.parse(doc, &tape, &stack, maxDepth: 8)
    expect((JSONQuery.pointer(doc, tape, b"/arr/01", length: 7) >> 32) == JSONQueryStatus.notFound as u64)
    expect((JSONQuery.pointer(doc, tape, b"/arr/+1", length: 7) >> 32) == JSONQueryStatus.notFound as u64)
    expect((JSONQuery.pointer(doc, tape, b"/arr/-", length: 6) >> 32) == JSONQueryStatus.notFound as u64)
    expect((JSONQuery.pointer(doc, tape, b"/arr/3", length: 6) >> 32) == JSONQueryStatus.notFound as u64)
    expect((JSONQuery.pointer(doc, tape, b"arr", length: 3) >> 32) == JSONQueryStatus.invalidSyntax as u64)
    expect((JSONQuery.pointer(doc, tape, b"/nope", length: 5) >> 32) == JSONQueryStatus.notFound as u64)
}

test "JSONQuery reads integers exactly at Int64 boundaries and refuses fractions, exponents and overflow" {
    var tape = Span<u64>(stack: 32)
    var stack = Span<u32>(stack: 8)
    let doc: Span<u8> = "[9223372036854775807,-9223372036854775808,9223372036854775808,-9223372036854775809,1.5,1e3,-0,0,12]"
    expect((JSONTape.parse(doc, &tape, &stack, maxDepth: 4) >> 32) == 0)
    expect(JSONQuery.integerStatus(doc, tape, index: 1) == 0 && JSONQuery.integerValue(doc, tape, index: 1) == 9_223_372_036_854_775_807)
    expect(JSONQuery.integerStatus(doc, tape, index: 2) == 0 && JSONQuery.integerValue(doc, tape, index: 2) == -9_223_372_036_854_775_807 - 1)
    expect(JSONQuery.integerStatus(doc, tape, index: 3) == 3 && JSONQuery.integerStatus(doc, tape, index: 4) == 3)
    expect(JSONQuery.integerStatus(doc, tape, index: 5) == 2 && JSONQuery.integerStatus(doc, tape, index: 6) == 2)
    expect(JSONQuery.integerStatus(doc, tape, index: 7) == 0 && JSONQuery.integerValue(doc, tape, index: 7) == 0)
    expect(JSONQuery.integerStatus(doc, tape, index: 8) == 0 && JSONQuery.integerValue(doc, tape, index: 8) == 0)
    expect(JSONQuery.integerStatus(doc, tape, index: 9) == 0 && JSONQuery.integerValue(doc, tape, index: 9) == 12)
    expect(JSONQuery.integerStatus(doc, tape, index: 0) == 1 && JSONQuery.integerStatus(doc, tape, index: 99) == 1)
}
