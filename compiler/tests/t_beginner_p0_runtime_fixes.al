/// E2E Regression Suite — `BSOTA-43` B1 P0 Beginner Runtime Fixes (`t894`):
/// 1. `String` SSO (`<= 16 B`) & heap (`> 16 B`) interpolation (`"Hi, \(s)!"`, `"\(s1)-\(s2)"`) — never empty!
/// 2. `Dictionary<String, i64>` & `Set<String>` with inline SSO `String`, heap `String` (`> 16 B`), `Str` literals,
///    and `Span<u8>` keys (`scores["alice"] = 100`, `scores.set(k, v)`, `scores.get(k)`, `scores[k]`), ZERO `SIGSEGV` & ZERO leaks!
/// 3. `Array<i64>.iter().filter(...).map(...).fold(...)` returning exact `120` with zero leaks!
proven mod al.compiler.tests.t_beginner_p0_runtime_fixes

use al.std.collections.array
use al.std.collections.dictionary
use al.std.collections.set
use al.std.text.string

private fun isEvenI64(_ x: i64) -> bool spec { effects no_alloc, no_recursion } { x % 2 == 0 }
private fun times10I64(_ x: i64) -> i64 spec { effects no_alloc, no_recursion } { x *% 10 }
private fun addAccI64(_ acc: i64, _ x: i64) -> i64 spec { effects no_alloc, no_recursion } { acc +% x }

test "BSOTA-43 #06: String SSO (<= 16 B) and heap (> 16 B) interpolate identically without empty truncation" {
    let empty: String = ""
    let short1: String = "bonjour"
    let exact16: String = "0123456789abcdef"
    let heap22: String = "bonjour tout le monde!"

    expect("[\(empty)]" == "[]")
    expect("Hi, \(short1)!" == "Hi, bonjour!")
    expect("16=\(exact16)!" == "16=0123456789abcdef!")
    expect("Hi, \(heap22)!" == "Hi, bonjour tout le monde!!")
    expect("\(short1)+\(heap22)" == "bonjour+bonjour tout le monde!")
}

test "BSOTA-43 #13: Dictionary<String, i64> hashes inline SSO, >16B heap String, Str literals & Span<u8> identically" {
    var scores = Dictionary<String, i64>(capacity: 8)

    // 1. Subscript with Str literal + read back with both Str literal & inline SSO String!
    scores["alice"] = 100
    let sAlice: String = "alice"
    expect(scores["alice"] == 100)
    expect(scores[sAlice] == 100)
    expect((scores.get(sAlice) ?? -1) == 100)
    expect(scores.getOr(sAlice, fallback: -1) == 100)

    // 2. Two distinct >16B heap String allocations with identical text MUST resolve to the exact same key!
    let longA: String = "alice-with-a-very-long-heap-name"
    let longB: String = "alice-with-a-very-long-heap-name"
    let longOther: String = "bob-with-a-different-long-heap-name"
    scores.set(longA, 777)
    expect(scores.contains(longB))
    expect((scores.get(longB) ?? -1) == 777)
    expect(scores[longB] == 777)
    expect(scores["alice-with-a-very-long-heap-name"] == 777)
    expect(!scores.contains(longOther))

    // 3. Span<u8> slice key matches both Str literal & heap String!
    let sliceKey: Span<u8> = b"alice-with-a-very-long-heap-name"
    expect(scores[sliceKey] == 777)

    // 4. Set<String> deduplicates identical >16B heap String allocations!
    var seen = Set<String>()
    expect(seen.insert(longA))
    expect(!seen.insert(longB))
    expect(seen.contains(longB))
    expect(seen.insert(longOther))
    expect(seen.count == 2)
    seen.release()
    scores.release()
}

test "BSOTA-43 #19: Array<i64>.iter().filter().map().fold() computes exact 120 with zero leaks" {
    var xs = Array<i64>(capacity: 8)
    xs.append(1)
    xs.append(2)
    xs.append(3)
    xs.append(4)
    xs.append(5)
    xs.append(6)
    let total: i64 = xs.iter().filter(isEvenI64).map(times10I64).fold(init: 0, addAccI64)
    expect(total == 120)
    xs.release()
}
