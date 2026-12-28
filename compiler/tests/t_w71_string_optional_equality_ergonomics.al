/// Wave 71 (`t1002`) Consumer `String` / `Str` / `Optional<String>` Ergonomics Regression Suite:
/// 1. `String?` (`Optional<String>`) return (SSO `<= 16 B` & heap `> 16 B`, plus `nil`), `guard let p = makePath(...)`,
///    `if let p = makePath(...)`, and `p.count` / `p.asSpan()` / RAII release (`0` `E0306` errors, `0` leaks!).
/// 2. `Str == Str` & `Str != Str` UTF-8 byte-content equality across distinct buffers / allocations (plus null-safety).
/// 3. Direct `return "\(a)\(b)"` and tail `"\(a)\(b)"` from `-> String` and `-> String?` functions (`0` leaks!).
/// 4. Cross-type equality (`String == Span<u8>`, `String == Str`, `Span<u8> == Str`, reversed operand orders, plus `!=`).
proven mod compiler.tests.t_w71_string_optional_equality_ergonomics

use al.std.text.string
use compiler.tests.t_w71_opt_str_helper

private fun makePath(_ ok: bool) -> String? {
    if !ok { return nil }
    var s = String(capacity: 32)
    s.appendBytes(b"/Users/test")
    s
}

private fun makeLongPath(_ ok: bool) -> String? {
    if !ok { return nil }
    var s = String(capacity: 64)
    s.appendBytes(b"/Users/alice/Developer/keystone/cache")
    s
}

private fun makeEmptyOptString(_ ok: bool) -> String? {
    if !ok { return nil }
    String()
}

private fun checkGuardPath(_ ok: bool) -> bool {
    guard let p = makePath(ok) else { return false }
    p.count == 11 && p.asSpan() == b"/Users/test"
}

private fun checkGuardLongPath(_ ok: bool) -> bool {
    guard let p = makeLongPath(ok) else { return false }
    p.count == 37 && p.asSpan() == b"/Users/alice/Developer/keystone/cache"
}

private fun greetReturn(_ name: Str) -> String {
    return "Hi, \(name)!"
}

private fun greetTail(_ name: Str) -> String {
    "Hello, \(name) — welcome to Wave 71!"
}

private fun greetOpt(_ ok: bool, _ name: Str) -> String? {
    if !ok { return nil }
    "Opt:\(name)"
}

test "t1002 #1: String? return (SSO, heap, empty, nil) + guard let / if let member access & RAII (0 leaks)" {
    expect(checkGuardPath(true))
    expect(!checkGuardPath(false))
    expect(checkGuardLongPath(true))
    expect(!checkGuardLongPath(false))

    var seenShort = false
    if let p = makePath(true) {
        seenShort = p.count == 11 && p == "/Users/test" && p == b"/Users/test"
    }
    expect(seenShort)

    var seenLong = false
    if let p = makeLongPath(true) {
        seenLong = p.count == 37 && p == "/Users/alice/Developer/keystone/cache"
    }
    expect(seenLong)

    var seenEmpty = false
    if let p = makeEmptyOptString(true) {
        seenEmpty = p.count == 0 && p.isEmpty
    }
    expect(seenEmpty)

    var hitNil = false
    if let p = makePath(false) {
        let _n: usize = p.count
        hitNil = true
    }
    expect(!hitNil)
}

test "t1002 #2: Str == Str and Str != Str compare UTF-8 byte contents across distinct buffers (not pointers)" {
    let s1: Str = "abc"
    let s2: Str = "abc"
    let s3: Str = "abd"
    expect(s1 == s2 && !(s1 != s2))
    expect(s1 != s3 && !(s1 == s3))

    // Construct two completely separate stack buffers holding identical UTF-8 bytes "keystone"
    var b1 = Span<u8>(stack: 16)
    var b2 = Span<u8>(stack: 16)
    var b3 = Span<u8>(stack: 16)
    let word: Span<u8> = b"keystone"
    for i in 0..word.count {
        b1[i] = word[i]
        b2[i] = word[i]
        b3[i] = word[i]
    }
    b1[8] = 0
    b2[8] = 0
    b3[7] = 'X'
    b3[8] = 0
    let p1: Str = b1.ptr
    let p2: Str = b2.ptr
    let p3: Str = b3.ptr
    // Distinct addresses, identical UTF-8 contents -> MUST compare equal!
    expect((p1 as u64) != (p2 as u64))
    expect(p1 == p2 && !(p1 != p2))
    expect(p1 == "keystone" && "keystone" == p2)
    expect(p1 != p3 && !(p1 == p3))
}

test "t1002 #3: direct return \"\\(a)\\(b)\" and tail \"\\(a)\\(b)\" from -> String and -> String? (0 leaks)" {
    let g1: String = greetReturn("Al")
    expect(g1.count == 7 && g1 == "Hi, Al!" && g1 == b"Hi, Al!")

    let g2: String = greetTail("Keystone")
    expect(g2.count > 16 && g2 == "Hello, Keystone — welcome to Wave 71!")

    var optOk = false
    if let o = greetOpt(true, "World") {
        optOk = o.count == 9 && o == "Opt:World"
    }
    expect(optOk)

    var optNil = true
    if let o = greetOpt(false, "World") {
        let _u: usize = o.count
        optNil = false
    }
    expect(optNil)
}

test "t1002 #4: cross-type equality String == Span<u8>, String == Str, Span<u8> == Str (and !=, reversed)" {
    let sso: String = "hello"
    var heap = String(capacity: 40)
    heap.appendBytes(b"long_heap_string_value_12345")
    let spShort: Span<u8> = b"hello"
    let spLong: Span<u8> = b"long_heap_string_value_12345"
    let cShort: Str = "hello"
    let cLong: Str = "long_heap_string_value_12345"

    // String == Span<u8> & Span<u8> == String (both SSO & heap)
    expect(sso == b"hello" && sso == spShort && spShort == sso)
    expect(sso != b"world" && spShort != heap)
    expect(heap == spLong && spLong == heap && heap != spShort)

    // String == Str & Str == String (both literal & Str variable, SSO & heap)
    expect(sso == "hello" && "hello" == sso && sso == cShort && cShort == sso)
    expect(sso != "other" && cLong != sso)
    expect(heap == cLong && cLong == heap && heap != cShort)

    // Span<u8> == Str & Str == Span<u8> (both literal & Str variable)
    expect(spShort == "hello" && "hello" == spShort)
    expect(spShort == cShort && cShort == spShort)
    expect(spShort != cLong && cLong != spShort)
}

private fun checkCrossGuardSso() -> bool {
    guard let s = CrossOptFactory.makeOpt() else { return false }
    s.count == 11 && s.asSpan() == b"hello_world" && s == "hello_world"
}

private fun checkCrossGuardHeap() -> bool {
    guard let s = CrossOptFactory.makeHeapOpt() else { return false }
    s.count == 36 && s.asSpan() == b"hello_cross_module_heap_string_12345" && s == "hello_cross_module_heap_string_12345"
}

private fun checkCrossGuardEmpty() -> bool {
    guard let s = CrossOptFactory.makeEmptyOpt() else { return false }
    s.count == 0 && s.isEmpty
}

private fun checkCrossGuardNil() -> bool {
    guard let s = CrossOptFactory.makeNilOpt() else { return true }
    let _u: usize = s.count
    false
}

private fun checkCrossGuardPoint(_ ok: bool) -> i64 {
    guard let pt = CrossOptFactory.makePointOpt(ok) else { return -1 }
    pt.x == 7 && pt.y == 35 ? pt.sum() : -2
}

test "t1005: cross-module -> String? and -> Struct? guard let, if let, and let opt: String? (0 E0306, 0 double-free, 0 leaks)" {
    expect(checkCrossGuardSso())
    expect(checkCrossGuardHeap())
    expect(checkCrossGuardEmpty())
    expect(checkCrossGuardNil())
    expect(checkCrossGuardPoint(true) == 42)
    expect(checkCrossGuardPoint(false) == -1)

    // Exact double-free reproducer: `let opt: String? = M1.makeHeapOpt()` + `if let s = opt`!
    let optSso: String? = CrossOptFactory.makeOpt()
    var gotSso = false
    if let s = optSso { gotSso = s.count == 11 && s == "hello_world" }
    expect(gotSso)

    let optHeap: String? = CrossOptFactory.makeHeapOpt()
    var gotHeap = false
    if let s = optHeap { gotHeap = s.count == 36 && s == "hello_cross_module_heap_string_12345" }
    expect(gotHeap)

    let optEmpty: String? = CrossOptFactory.makeEmptyOpt()
    var gotEmpty = false
    if let s = optEmpty { gotEmpty = s.count == 0 && s.isEmpty }
    expect(gotEmpty)

    let optNil: String? = CrossOptFactory.makeNilOpt()
    var gotNil = false
    if let s = optNil { let _u: usize = s.count
        gotNil = true }
    expect(!gotNil)

    // Direct `if let` on cross-module call (heap String? owned by `s`, freed cleanly on block exit!)
    var directHeap = false
    if let s = CrossOptFactory.makeHeapOpt() {
        directHeap = s.count == 36 && s == b"hello_cross_module_heap_string_12345"
    }
    expect(directHeap)
}
