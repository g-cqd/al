/// E2E Regression Suite — `BSOTA-45` Decisions #7 & #9 (`t913`):
/// 1. `switch` half-open (`0..10`) and closed (`10..=20`) range cases (statement + value-expression `let x = switch`, signed + unsigned, mixed with exact values & `if` guards).
/// 2. `if case .variant(let e) = expr { ... } else { ... }` (payload extraction + unit variants + `else if case`).
/// 3. Typed `catch .notFound { ... } catch .denied { ... } catch { ... }` pattern arms (statement + value-expression `let x = do ... catch`).
/// 4. Labeled loops (`outer: for ... { break outer }` / `continue outer`, `outer: while ...`) unwinding ALL intermediate inner `defer` & heap `Array` RAII scopes with ZERO leaks!
proven mod al.compiler.tests.t_bsota45_pattern_matching_and_labeled_loops

use al.std.collections.array

pub enum Outcome {
    case ok(i64)
    case err(i64)
    case pending
}

pub enum StoreErr: u8 {
    case notFound = 1
    case denied = 2
    case busy = 3
    case corrupted = 4
}

private fun classifyScore(_ s: i64) -> i64
spec { effects no_alloc, no_recursion } {
    switch s {
        case -10..0 { -1 }
        case 0..60 { 0 }
        case 60..=79 { 1 }
        case 80..=89 { 2 }
        case 90..=100 { 3 }
        default { 9 }
    }
}

private fun classifyByte(_ b: u8) -> i64
spec { effects no_alloc, no_recursion } {
    let tier: i64 = switch b {
        case 0..10 { 10 }
        case 10..=20, 30..=40 { 20 }
        case 200..=255 { 30 }
        default { 0 }
    }
    tier
}

private fun fetchCode(_ code: i64) throws(StoreErr) -> i64 {
    if code == 1 { throw StoreErr.notFound }
    if code == 2 { throw StoreErr.denied }
    if code == 3 { throw StoreErr.busy }
    if code == 4 { throw StoreErr.corrupted }
    code *% 10
}

private fun handleFetchExpr(_ code: i64) -> i64 {
    let v: i64 = do {
        try fetchCode(code)
    } catch .notFound {
        404
    } catch .denied {
        403
    } catch .busy {
        503
    } catch {
        500
    }
    v
}

private fun handleFetchStmt(_ code: i64) -> i64 {
    var out: i64 = 0
    do {
        out = try fetchCode(code)
    } catch .notFound, .denied {
        out = -4
    } catch e {
        out = (e as i64) +% 1000
    }
    out
}

test "switch range cases (0..10, 0..=10) work in both statement and value-expression switches" {
    expect(classifyScore(-10) == -1 && classifyScore(-1) == -1)
    expect(classifyScore(0) == 0 && classifyScore(59) == 0)
    expect(classifyScore(60) == 1 && classifyScore(79) == 1)
    expect(classifyScore(80) == 2 && classifyScore(89) == 2)
    expect(classifyScore(90) == 3 && classifyScore(100) == 3)
    expect(classifyScore(101) == 9 && classifyScore(-11) == 9)

    expect(classifyByte(0) == 10 && classifyByte(9) == 10)
    expect(classifyByte(10) == 20 && classifyByte(20) == 20 && classifyByte(35) == 20)
    expect(classifyByte(21) == 0 && classifyByte(199) == 0)
    expect(classifyByte(200) == 30 && classifyByte(255) == 30)
}

test "if case .variant(let e) = expr matches payloads, unit variants, and else-if-case chains" {
    let r1: Outcome = Outcome.ok(42)
    let r2: Outcome = Outcome.err(7)
    let r3: Outcome = Outcome.pending()
    let e2: StoreErr = StoreErr.denied

    var got1: i64 = 0
    if case .ok(let v) = r1 {
        got1 = v +% 8
    } else {
        got1 = -1
    }
    expect(got1 == 50)

    var got2: i64 = 0
    if case .ok(let v) = r2 {
        got2 = v
    } else if case .err(let e) = r2 {
        got2 = e *% 10
    } else {
        got2 = -1
    }
    expect(got2 == 70)

    var got3: i64 = 0
    if case .pending = r3 {
        got3 = 99
    }
    expect(got3 == 99)

    var gotUnit: i64 = 0
    if case .denied = e2 {
        gotUnit = 403
    }
    expect(gotUnit == 403)
}

test "typed catch .variant pattern arms dispatch thrown enum errors in statements and let-expressions" {
    expect(handleFetchExpr(5) == 50)
    expect(handleFetchExpr(1) == 404)
    expect(handleFetchExpr(2) == 403)
    expect(handleFetchExpr(3) == 503)
    expect(handleFetchExpr(4) == 500)

    expect(handleFetchStmt(7) == 70)
    expect(handleFetchStmt(1) == -4)
    expect(handleFetchStmt(2) == -4)
    expect(handleFetchStmt(3) == 1003)
    expect(handleFetchStmt(4) == 1004)
}

test "labeled loops (break outer / continue outer) unwind inner defers and heap Array RAII with zero leaks" {
    // 1. Nested `outer: for` with `break outer` unwinding BOTH inner & outer defers + heap `Array<i64>` RAII!
    var deferHits: i64 = 0
    var sumBreak: i64 = 0
    outer: for i in 0..5 {
        var outerBuf = Array<i64>(capacity: 8)
        outerBuf.append(i as i64)
        defer { deferHits += 10 }
        for j in 0..5 {
            var innerBuf = Array<i64>(capacity: 8)
            innerBuf.append(j as i64)
            defer { deferHits += 1 }
            sumBreak += ((i as i64) *% 10) +% (j as i64)
            if i == 1 && j == 2 {
                break outer
            }
        }
    }
    // Iterations: i=0 (j=0..4: 5 inner defers + 1 outer defer = 15), i=1 (j=0..2: 3 inner defers + 1 outer defer on break outer = 13) => 28!
    expect(deferHits == 28)
    // sum: i=0 -> 0+1+2+3+4=10; i=1 -> 10+11+12=33 => 43!
    expect(sumBreak == 43)

    // 2. Nested `outer: for` with `continue outer` unwinding inner defer + heap `Array<i64>` RAII on every skip!
    var contDeferHits: i64 = 0
    var sumCont: i64 = 0
    outerCont: for i in 0..4 {
        var rowBuf = Array<i64>(capacity: 4)
        rowBuf.append(i as i64)
        defer { contDeferHits += 100 }
        for j in 0..4 {
            var cellBuf = Array<i64>(capacity: 4)
            cellBuf.append(j as i64)
            defer { contDeferHits += 1 }
            if j == 2 {
                continue outerCont
            }
            sumCont += 1
        }
    }
    // 4 outer iterations * (3 inner entries j=0,1,2 -> 3 inner defers + 1 outer defer) = 4 * 103 = 412; sumCont = 4 * 2 = 8!
    expect(contDeferHits == 412 && sumCont == 8)

    // 3. Labeled `while` loop (`outerWhile: while`) with `break outerWhile`!
    var wCount: i64 = 0
    var wOuter: i64 = 0
    outerWhile: while wOuter < 5 limit 16 {
        wOuter += 1
        var wInner: i64 = 0
        while wInner < 5 limit 16 {
            wInner += 1
            wCount += 1
            if wOuter == 2 && wInner == 3 {
                break outerWhile
            }
        }
    }
    // wOuter=1: 5 inner; wOuter=2: 3 inner => 8!
    expect(wCount == 8)
}
