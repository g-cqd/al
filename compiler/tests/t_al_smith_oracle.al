/// Wave 61 (`t927`): `al-smith` Differential Oracle Unit & Structural Verification Suite.
sealed mod compiler.tests.t_al_smith_oracle

use tools.al_smith

/// Returns `true` iff `needle` appears as a contiguous byte slice in `haystack[0..hayLen)`.
fun containsBytes(_ haystack: Span<u8>, len hayLen: usize, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion; requires hayLen <= haystack.count } {
    if needle.count == 0 || needle.count > hayLen { return false }
    let last: usize = hayLen -% needle.count
    for i in 0..(last +% 1) {
        var matched = true
        for j in 0..needle.count {
            if haystack[i +% j] != needle[j] {
                matched = false
                break
            }
        }
        if matched { return true }
    }
    false
}

test "al-smith determinism across seeds, distinct seed divergence, and all required language constructs" {
    var s0a = Span<u8>(stack: 16_384)
    var s0b = Span<u8>(stack: 16_384)
    var s99 = Span<u8>(stack: 16_384)
    let n0a: usize = AlSmith.emitBatch(startSeed: 0, count: 5, emi: false, &s0a)
    let n0b: usize = AlSmith.emitBatch(startSeed: 0, count: 5, emi: false, &s0b)
    let n99: usize = AlSmith.emitBatch(startSeed: 99, count: 5, emi: false, &s99)
    expect(n0a > 1000 && n0a == n0b && n99 > 1000)

    var same = true
    for i in 0..n0a { if s0a[i] != s0b[i] { same = false } }
    expect(same)

    // Distinct seeds must produce distinct programs
    var diff = n0a != n99
    let cmpLen: usize = n0a < n99 ? n0a : n99
    for i in 0..cmpLen { if s0a[i] != s99[i] { diff = true } }
    expect(diff)

    // Generated code exercises structs, enums, Optionals (`??`), Span<i64> stack, smithMix, batchChecksum, main
    expect(containsBytes(s0a, len: n0a, b"struct SmithPair"))
    expect(containsBytes(s0a, len: n0a, b"enum SmithTag: u8"))
    expect(containsBytes(s0a, len: n0a, b"opt != nil ? (opt ?? 0) : pair.b"))
    expect(containsBytes(s0a, len: n0a, b"Span<i64>(stack: 4)"))
    expect(containsBytes(s0a, len: n0a, b"pub fun seed_0() -> i64"))
    expect(containsBytes(s0a, len: n0a, b"pub fun seed_4() -> i64"))
    expect(containsBytes(s0a, len: n0a, b"pub fun batchChecksum() -> i64"))
    expect(containsBytes(s0a, len: n0a, b"pub fun main() -> i32"))
}

test "al-smith --emi mode injects guaranteed-false dead branches `(vN ^ vN) != 0` & fails closed on tiny buffer" {
    var plain = Span<u8>(stack: 16_384)
    var emi = Span<u8>(stack: 16_384)
    let nPlain: usize = AlSmith.emitBatch(startSeed: 7, count: 6, emi: false, &plain)
    let nEmi: usize = AlSmith.emitBatch(startSeed: 7, count: 6, emi: true, &emi)
    expect(nPlain > 1000 && nEmi > nPlain)
    expect(!containsBytes(plain, len: nPlain, b") != 0 {"))
    expect(containsBytes(emi, len: nEmi, b") != 0 {"))

    // Tiny buffer fails closed (returns 0 without writing past bounds)
    var tiny = Span<u8>(stack: 32)
    expect(AlSmith.emitBatch(startSeed: 0, count: 1, emi: false, &tiny) == 0)
}
