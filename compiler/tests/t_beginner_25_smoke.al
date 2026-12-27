/// Wave 58 (`t896` + `t891`, `BSOTA-43` B3) Beginner Ergonomics End-to-End Smoke Suite:
/// - `pub fun main()` (void exit 0)
/// - `var x: T?` implicit `= nil` across `Str?`, `Span<u8>?`, `Struct?`, `i64?`, `f64?`, `bool?`
/// - Typed `??` nil-coalescing preserving exact LLVM types (`Str`, `Span<u8>`, `Struct`, `i64`, `f64`, `bool`)
/// - `IO.println(strVar)` & `IO.println(msg ?? "")` on native LLVM AND `TpdeWasm32` (`op == 86` + `ptrtoint`/`inttoptr`)
/// - Zero-capture `{ x in ... }` / `{ acc, x in ... }` and shorthand `{ $0 * 2 }` / `{ $0 + $1 }` closures
/// - Untyped `let`/`var xs = [1, 2, 3]` + `xs.iter().filter(...).map(...).fold(...) == 120`
/// - `if let` & `while let` optional unwrapping
proven mod compiler.tests.t_beginner_25_smoke

use al.std.collections.array
use al.std.collections.iter
use al.std.io.stdio
use compiler.tpde.wasm32_agg

pub struct SmokePoint {
    pub let x: i64
    pub let y: i64
}

private fun nextCountdown(_ cur: i64) -> i64?
spec { effects no_alloc, no_recursion }
{
    cur > 0 ? cur : nil
}

test "t896: var T? implicit nil, typed ?? across Str/Span/Struct/i64/f64/bool, and IO.println(strVar)" {
    var msg: Str?
    let fallback: Str = msg ?? "default"
    expect((fallback as *u8)[0] == 'd')
    msg = "bonjour"
    let actual: Str = msg ?? ""
    expect((actual as *u8)[0] == 'b' && (actual as *u8)[6] == 'r')
    IO.println(msg ?? "")
    let s = "bonjour"
    IO.println(s)
    var s2 = "salut"
    IO.println(s2)

    var sp: Span<u8>?
    let defSp: Span<u8> = b"none"
    var someSp: Span<u8> = b"some!"
    let sp0: Span<u8> = sp ?? defSp
    expect(sp0.count == 4 && sp0[0] == 'n')
    sp = someSp
    let sp1: Span<u8> = sp ?? defSp
    expect(sp1.count == 5 && sp1[0] == 's')

    var pt: SmokePoint?
    let p0: SmokePoint = pt ?? SmokePoint(x: 1, y: 2)
    expect(p0.x == 1 && p0.y == 2)
    pt = SmokePoint(x: 10, y: 20)
    let p1: SmokePoint = pt ?? SmokePoint(x: 1, y: 2)
    expect(p1.x == 10 && p1.y == 20)

    var n: i64?
    expect((n ?? 42) == 42)
    n = 7
    expect((n ?? 42) == 7)

    var f: f64?
    expect((f ?? 3.5) == 3.5)
    f = 9.25
    expect((f ?? 3.5) == 9.25)

    var fl: bool?
    expect((fl ?? true) == true)
    fl = false
    expect((fl ?? true) == false)
}

test "t896: zero-capture { x in ... } and shorthand { $0 } / { $0 + $1 } closures + iter pipeline == 120" {
    let xs = [1, 2, 3, 4, 5, 6]
    let totalExplicit: i64 = xs.iter().filter({ x in x % 2 == 0 }).map({ x in x * 10 }).fold(0, { acc, x in acc + x })
    expect(totalExplicit == 120)

    let totalShort: i64 = xs.iter().filter({ $0 % 2 == 0 }).map({ $0 * 10 }).fold(0, { $0 + $1 })
    expect(totalShort == 120)

    let dbl = { $0 * 2 }
    let add = { $0 + $1 }
    expect(dbl(21) == 42)
    expect(add(19, 23) == 42)
}

test "t896: if let and while let optional unwrapping" {
    var opt: i64?
    var seen: i64 = 0
    if let v = opt { seen = v }
    expect(seen == 0)
    opt = 99
    if let v = opt { seen = v }
    expect(seen == 99)

    var cur: i64 = 4
    var sum: i64 = 0
    while let step = nextCountdown(cur) limit 16 {
        sum +%= step
        cur -%= 1
    }
    expect(sum == 10)
}

test "t896: TpdeWasm32Agg emits op 86 dynamic Str print & preserves ptrtoint/inttoptr as i64 copy" {
    expect(TpdeWasm32Agg.isStackAllocOp(86))
    var fnInfo = Span<u32>(stack: 8)
    fnInfo[0] = 0
    fnInfo[3] = 4
    fnInfo[7] = 1
    var out = Span<u8>(stack: 128)
    var pos = Span<usize>(stack: 2)
    expect(TpdeWasm32Agg.emitExtraOp(op: 86, dst: 0, lhs: 1, rhs: 0, aux: 1, fnInfo, &out, &pos))
    expect(pos[0] > 20 && pos[1] == 0)
    var dataBuf = Span<u8>(stack: 64)
    var dataPos = Span<usize>(stack: 1)
    var strInfo = Span<u32>(stack: 8)
    var pair = Span<u64>(stack: 2)
    let emptyTok = Span<u64>(stack: 2)
    let emptyMeta = Span<u32>(stack: 8)
    let emptyNames = Span<u8>(stack: 8)
    let w0: u64 = 67 | (5 << 8) | (3 << 16) | (2 << 32)
    expect(TpdeWasm32Agg.resolveDataOrFnRef(b"", emptyTok, op: 67, w0: w0, aux: (6 << 8) | 6, emptyMeta, fnCount: 0, emptyNames, &dataBuf, &dataPos, &strInfo, &pair) == 1)
    expect((pair[0] & 0xFF) == 68 && ((pair[0] >> 8) & 0xFF) == 5)
}

pub fun main() {
    let greeting = "beginner_smoke_ok"
    IO.println(greeting)
}
