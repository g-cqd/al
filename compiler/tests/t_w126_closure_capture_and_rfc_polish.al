/// Wave 126 (`t1305` — `W126-E`) Verification Suite: Capture-Closure Lowering (`{ [k] x in ... }`),
/// Strict RFC 8259 §8.1 JSON UTF-8 BOM Rejection, & HTTP `Host` Port-0 Rejection (`0` leaks).
proven mod compiler.tests.t_w126_closure_capture_and_rfc_polish

use al.std.encoding.json.json
use al.std.http.validation

pub fun apply1(_ a: i64, _ f: (i64) -> i64) -> i64
spec { effects no_recursion } {
    f(a)
}

pub fun apply2(_ x: i64, _ y: i64, _ f: (i64, i64) -> i64) -> i64
spec { effects no_recursion } {
    f(x, y)
}

pub fun testPred(_ x: i64, _ p: (i64) -> bool) -> bool
spec { effects no_recursion } {
    p(x)
}

test "W126-E: capture closures { [k] x in ... } & multi-capture { [a, b] ... } work locally and in HOFs" {
    let k: i64 = 5
    let localMul = { [k] x in x *% k +% 3 }
    expect(localMul(10) == 53 && localMul(0) == 3)

    // Direct inline HOF argument: single capture, multi capture, 2-arg capture, bool predicate, & typed capture!
    let r1: i64 = apply1(10, { [k] x in x *% k +% 3 })
    expect(r1 == 53)

    let a: i64 = 7
    let b: i64 = 11
    let r2: i64 = apply1(6, { [a, b] x in x *% a +% b })
    expect(r2 == 53)

    let r3: i64 = apply2(4, 9, { [a, b] x, y in x *% a +% y *% b })
    expect(r3 == 127)

    let lo: i64 = 10
    let hi: i64 = 20
    expect(testPred(15, { [lo, hi] x in x >= lo && x <= hi }))
    expect(!testPred(25, { [lo, hi] x in x >= lo && x <= hi }))

    let rTyped: i64 = apply1(8, { [k] (_ x: i64) -> i64 in x *% k +% 3 })
    expect(rTyped == 43)

    // Zero-capture shorthand closure still works cleanly on the same `apply1`!
    expect(apply1(21, { $0 *% 2 }) == 42)
}

test "W126-E: JSONTape.parse rejects UTF-8 BOM per strict RFC 8259 §8.1 while parseAllowingBom strips 1 BOM" {
    var tape = Span<u64>(stack: 32)
    var stack = Span<u32>(stack: 32)

    var bomObj = Span<u8>(stack: 16)
    bomObj[0] = 0xEF
    bomObj[1] = 0xBB
    bomObj[2] = 0xBF
    let body: Span<u8> = b"{\"ok\":true}"
    for i in 0..body.count { bomObj[3 +% i] = body[i] }
    let bomLen: usize = 3 +% body.count

    // Strict RFC 8259 §8.1: leading BOM MUST be rejected by JSONTape.parse
    expect((JSONTape.parse(bomObj[0..bomLen], &tape, &stack, maxDepth: 8) >> 32) == JSONStatus.invalid)
    expect((JSONTape.parse(bomObj[0..3], &tape, &stack, maxDepth: 8) >> 32) == JSONStatus.invalid)

    // Lenient companion strips one leading BOM and preserves exact offsets for member lookup
    let okRc: u64 = JSONTape.parseAllowingBom(bomObj[0..bomLen], &tape, &stack, maxDepth: 8)
    expect((okRc >> 32) == JSONStatus.ok)
    let okIdx: usize = JSONTape.member(bomObj[0..bomLen], tape, object: 0, key: b"ok")
    expect(okIdx != 0xFFFF_FFFF && JSONTape.kind(tape, index: okIdx) == JSONKind.boolTrue)

    // Double BOM & BOM-only still rejected even in parseAllowingBom
    var dblBom = Span<u8>(stack: 8)
    dblBom[0] = 0xEF
    dblBom[1] = 0xBB
    dblBom[2] = 0xBF
    dblBom[3] = 0xEF
    dblBom[4] = 0xBB
    dblBom[5] = 0xBF
    dblBom[6] = '{'
    dblBom[7] = '}'
    expect((JSONTape.parseAllowingBom(dblBom[0..3], &tape, &stack, maxDepth: 8) >> 32) == JSONStatus.invalid)
    expect((JSONTape.parseAllowingBom(dblBom[0..8], &tape, &stack, maxDepth: 8) >> 32) == JSONStatus.invalid)

    // Standard BOM-free JSON still parses cleanly
    expect((JSONTape.parse(body, &tape, &stack, maxDepth: 8) >> 32) == JSONStatus.ok)
}

test "W126-E: HTTP FieldValidation rejects port 0 (a.com:0, [::1]:0, 00000) while accepting 1..65535" {
    let bad0: Span<u8> = b"a.com:0"
    let bad00: Span<u8> = b"a.com:00000"
    let badV60: Span<u8> = b"[::1]:0"
    let badHigh: Span<u8> = b"a.com:65536"
    let good1: Span<u8> = b"a.com:1"
    let good8080: Span<u8> = b"a.com:8080"
    let goodMax: Span<u8> = b"a.com:65535"
    let goodV6: Span<u8> = b"[::1]:443"

    expect(!FieldValidation.isValidPort(b"0", offset: 0, length: 1))
    expect(!FieldValidation.isValidPort(b"00000", offset: 0, length: 5))
    expect(FieldValidation.isValidPort(b"1", offset: 0, length: 1))
    expect(FieldValidation.isValidPort(b"65535", offset: 0, length: 5))
    expect(!FieldValidation.isValidPort(b"65536", offset: 0, length: 5))

    expect(!FieldValidation.isValidHost(bad0, offset: 0, length: bad0.count))
    expect(!FieldValidation.isValidHost(bad00, offset: 0, length: bad00.count))
    expect(!FieldValidation.isValidHost(badV60, offset: 0, length: badV60.count))
    expect(!FieldValidation.isValidHost(badHigh, offset: 0, length: badHigh.count))
    expect(FieldValidation.isValidHost(good1, offset: 0, length: good1.count))
    expect(FieldValidation.isValidHost(good8080, offset: 0, length: good8080.count))
    expect(FieldValidation.isValidHost(goodMax, offset: 0, length: goodMax.count))
    expect(FieldValidation.isValidHost(goodV6, offset: 0, length: goodV6.count))
}
