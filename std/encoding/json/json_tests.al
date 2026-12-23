/// Conformance & regression tests for `al.std.encoding.json` (`JSONTape` & `JSONString`).
///
/// ```al
/// let doc: Span<u8> = "[1,2,3]"
/// var tape = Span<u64>(stack: 16)
/// var stk = Span<u32>(stack: 16)
/// expect((JSONTape.parse(doc, length: doc.count, &tape, &stk, maxDepth: 8) >> 32) == JSONStatus.ok)
/// ```
proven mod al.std.encoding.json.json_tests

use al.std.core.tape
use al.std.encoding.json.json
use al.std.encoding.json.json_string

test "JSONTape accepts valid RFC 8259 documents and indexes members in one pass" {
    var tape = Span<u64>(stack: 64)
    var stack = Span<u32>(stack: 16)
    let doc: Span<u8> = #"{"a":1,"body":"hi\n","n":[1,2.5,{"x":null}],"t":true,"f":false,"e":-0.5e+3}"#
    let r: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stack, maxDepth: 8)
    let count = (r & 0xFFFF_FFFF) as usize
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
    expect(okStatus)
    expect(bodyOk)
    expect(arrayOk)
    expect(literalsOk)
    expect(numberOk)
    expect(intOk)
    expect(missing)
}

test "JSONTape rejects malformed JSON, bad escapes, invalid UTF-8 and over-deep nesting" {
    var tape = Span<u64>(stack: 64)
    var stack = Span<u32>(stack: 16)
    let invalid: u64 = JSONStatus.invalid
    var all = true
    let docs: Span<u8> = "{"
    let bad0: Span<u8> = "{"
    let bad1: Span<u8> = "[1,]"
    let bad2: Span<u8> = #"{"a":}"#
    let bad3: Span<u8> = "01"
    let bad4: Span<u8> = "1."
    let bad5: Span<u8> = #""\x""#
    let bad6: Span<u8> = "nul"
    let bad7: Span<u8> = "[1] x"
    let bad8: Span<u8> = #"{"a":1,}"#
    let bad9: Span<u8> = "{bad json"
    let bad10: Span<u8> = #""\u12""#
    let bad11: Span<u8> = "[\"a\tb\"]"
    let bad12: Span<u8> = #"{"a" 1}"#
    let bad13: Span<u8> = "-"
    let bad14: Span<u8> = "[1 2]"
    all = all && (JSONTape.parse(bad0, length: bad0.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad1, length: bad1.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad2, length: bad2.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad3, length: bad3.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad4, length: bad4.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad5, length: bad5.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad6, length: bad6.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad7, length: bad7.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad8, length: bad8.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad9, length: bad9.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad10, length: bad10.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad11, length: bad11.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad12, length: bad12.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad13, length: bad13.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    all = all && (JSONTape.parse(bad14, length: bad14.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    // overlong UTF-8 (C0 80) inside a string is rejected by the RFC 3629 validator
    var utf = Span<u8>(stack: 8)
    utf[0] = '"'
    utf[1] = 0xC0
    utf[2] = 0x80
    utf[3] = '"'
    all = all && (JSONTape.parse(utf, length: 4, &tape, &stack, maxDepth: 8) >> 32) == invalid
    // depth: 5 nested arrays exceed maxDepth 4 but pass at 5
    let deep: Span<u8> = "[[[[[]]]]]"
    all = all && (JSONTape.parse(deep, length: deep.count, &tape, &stack, maxDepth: 4) >> 32) == JSONStatus.tooDeep
    all = all && (JSONTape.parse(deep, length: deep.count, &tape, &stack, maxDepth: 5) >> 32) == JSONStatus.ok
    // valid UTF-8 (2-, 3-, 4-byte) accepted
    let good: Span<u8> = #"["café ✓ 😀"]"#
    all = all && (JSONTape.parse(good, length: good.count, &tape, &stack, maxDepth: 8) >> 32) == JSONStatus.ok
    expect(all)
    expect(docs.count == 1)
}

test "JSONString decodes escapes and surrogate pairs and re-escapes control characters" {
    var out = Span<u8>(stack: 64)
    let src: Span<u8> = #"a\n\u00e9\ud83d\ude00\"b"#
    let n: usize = JSONString.unescape(src, start: 0, end: src.count, &out)
    // 'a' LF U+00E9(C3 A9) U+1F600(F0 9F 98 80) '"' 'b'
    let decoded: bool = n == 10 && out[0] == 'a' && out[1] == '\n' && out[2] == 0xC3 && out[3] == 0xA9
        && out[4] == 0xF0 && out[5] == 0x9F && out[6] == 0x98 && out[7] == 0x80 && out[8] == '"' && out[9] == 'b'
    var enc = Span<u8>(stack: 64)
    let raw: Span<u8> = "x\"\\\n\t"
    let m: usize = JSONString.appendEscaped(&enc, at: 0, raw, length: raw.count)
    let encoded: bool = m == 9 && enc[0] == 'x' && enc[1] == '\\' && enc[2] == '"' && enc[3] == '\\' && enc[4] == '\\' && enc[5] == '\\' && enc[6] == 'n' && enc[7] == '\\' && enc[8] == 't'
    let bad: Span<u8> = #"\u12"#
    let overflow: bool = JSONString.unescape(bad, start: 0, end: bad.count, &out) == out.count + 1
    expect(decoded)
    expect(encoded)
    expect(overflow)
}

test "regression: lone and mis-ordered surrogate escapes are rejected, valid pairs and a leading BOM are accepted" {
    var tape = Span<u64>(stack: 32)
    var stack = Span<u32>(stack: 16)
    let invalid: u64 = JSONStatus.invalid
    let loneHigh: Span<u8> = #"["\uD800"]"#
    let loneLow: Span<u8> = #"["\uDC00"]"#
    let invertedPair: Span<u8> = #"["\uDd1e\uD834"]"#
    let highThenText: Span<u8> = #"["\uD800abc"]"#
    let highThenOtherEscape: Span<u8> = #"["\uD800\n"]"#
    let highThenNonLow: Span<u8> = #"["\uD800\u0041"]"#
    let loneInKey: Span<u8> = #"{"\uDFAA":0}"#
    let pair: Span<u8> = #"["\uD834\uDD1E"]"#
    var ok: bool = (JSONTape.parse(loneHigh, length: loneHigh.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    ok = ok && (JSONTape.parse(loneLow, length: loneLow.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    ok = ok && (JSONTape.parse(invertedPair, length: invertedPair.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    ok = ok && (JSONTape.parse(highThenText, length: highThenText.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    ok = ok && (JSONTape.parse(highThenOtherEscape, length: highThenOtherEscape.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    ok = ok && (JSONTape.parse(highThenNonLow, length: highThenNonLow.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    ok = ok && (JSONTape.parse(loneInKey, length: loneInKey.count, &tape, &stack, maxDepth: 8) >> 32) == invalid
    ok = ok && (JSONTape.parse(pair, length: pair.count, &tape, &stack, maxDepth: 8) >> 32) == JSONStatus.ok
    var bom = Span<u8>(stack: 8)
    bom[0] = 0xEF
    bom[1] = 0xBB
    bom[2] = 0xBF
    bom[3] = '{'
    bom[4] = '}'
    ok = ok && (JSONTape.parse(bom, length: 5, &tape, &stack, maxDepth: 8) >> 32) == JSONStatus.ok
    // a BOM alone, or two BOMs, is still not a document
    bom[3] = 0xEF
    bom[4] = 0xBB
    bom[5] = 0xBF
    expect(ok)
    expect((JSONTape.parse(bom, length: 3, &tape, &stack, maxDepth: 8) >> 32) == invalid)
    expect((JSONTape.parse(bom, length: 6, &tape, &stack, maxDepth: 8) >> 32) == invalid)
}

test "regression: control characters escape as AemiJSON does - b and f short forms, other controls as u00xx, DEL and non-ASCII verbatim" {
    var src = Span<u8>(stack: 8)
    src[0] = 8
    src[1] = 12
    src[2] = 1
    src[3] = 31
    src[4] = 127
    src[5] = 0xC3
    src[6] = 0xA9
    var out = Span<u8>(stack: 64)
    let n: usize = JSONString.appendEscaped(&out, at: 0, src, length: 7)
    // \b \f \u0001 \u001f DEL é
    expect(n == 2 + 2 + 6 + 6 + 1 + 2)
    expect(out[0] == '\\')
    expect(out[1] == 'b')
    expect(out[2] == '\\')
    expect(out[3] == 'f')
    expect(out[4] == '\\')
    expect(out[5] == 'u')
    expect(out[9] == '1')
    expect(out[14] == '1')
    expect(out[15] == 'f')
    expect(out[16] == 127)
    expect(out[17] == 0xC3)
    expect(out[18] == 0xA9)
}
