/// End-to-End Regression Suite — Wave 76 (`t1024`):
/// 1. Multi-clause `guard` (`guard let host = unquote(value), isValidHost(host) else { throw .invalidHost }`,
///    mixed `ok, let a = f(), let b = g(a), a + b > 10`, SE-0345 `guard let x, x > 0`, and `String?` RAII with 0 leaks!).
/// 2. Multi-clause `if` (`if let a = f(), let b = g(a), a > b { ... } else { ... }`, `if ok, let a = f() { ... }`).
/// 3. `switch` on `Str`, `Span<u8>`, and `String` (SSO `<= 16 B` & heap `> 16 B`) — both statement and expression forms,
///    multi-pattern `case "port", "mtu"`, and `default`, with 0 heap allocations and 0 leaks!
proven mod compiler.tests.t_w76_multiclause_guard_and_string_switch

use al.std.text.string

private enum ConfigErr {
    case invalidHost
    case invalidRange
}

private fun unquote(_ s: Span<u8>) -> Span<u8>?
spec { effects no_alloc, no_recursion }
{
    if s.count < 2 || s[0] != '"' || s[s.count -% 1] != '"' { return nil }
    s[1..(s.count -% 1)]
}

private fun isValidHost(_ host: Span<u8>) -> bool
spec { effects no_alloc, no_recursion }
{
    if host.count == 0 { return false }
    for i in 0..host.count {
        if host[i] == ' ' { return false }
    }
    true
}

/// Exact user target snippet: `guard let host = unquote(value), isValidHost(host) else { throw .invalidHost }`.
private fun parseEndpointHost(_ value: Span<u8>) throws(ConfigErr) -> usize
spec { effects no_alloc, no_recursion }
{
    guard let host = unquote(value), isValidHost(host) else {
        throw ConfigErr.invalidHost
    }
    host.count
}

private fun optPos(_ x: i64) -> i64?
spec { effects no_alloc, no_recursion }
{
    x > 0 ? x : nil
}

private fun optDouble(_ x: i64) -> i64?
spec { effects no_alloc, no_recursion }
{
    x < 50 ? (x *% 2) : nil
}

/// Multi-clause `guard` with 4 mixed clauses: boolean + two `let` unwraps + compound predicate.
private fun multiClauseGuard4(ok: bool, _ raw: i64) -> i64
spec { effects no_alloc, no_recursion }
{
    guard ok, let a = optPos(raw), let b = optDouble(a), a +% b > 10 else {
        return -1
    }
    a *% 100 +% b
}

/// Multi-clause SE-0345 `guard let x, x > 0`.
private fun shorthandGuard(_ x: i64?) -> i64
spec { effects no_alloc, no_recursion }
{
    guard let x, x > 0 else { return 0 }
    x *% 3
}

private fun makeOwnedString(_ raw: Span<u8>) -> String {
    var s = String(capacity: raw.count +% 8)
    s.appendBytes(raw)
    s
}

/// Multi-clause `guard let` over owned linear `String?` (verifies 0 leaks on BOTH early exit and success!).
private fun makeOptString(giveSome: bool, longBuf: bool) -> String? {
    if !giveSome { return nil }
    if longBuf { return makeOwnedString(b"this_is_a_heap_allocated_endpoint_hostname_over_16_bytes") }
    makeOwnedString(b"ok.local")
}

private fun checkOwnedHost(giveSome: bool, longBuf: bool, minLen: usize) -> i64 {
    guard let host = makeOptString(giveSome: giveSome, longBuf: longBuf), host.count >= minLen else {
        return -1
    }
    host.count as i64
}

/// Multi-clause `if` mixing `let` bindings and boolean guards with `else` branch.
private fun multiClauseIf(_ raw: i64, ok: bool) -> i64
spec { effects no_alloc, no_recursion }
{
    if ok, let a = optPos(raw), let b = optDouble(a), b > a {
        return a +% b
    } else {
        return -99
    }
}

/// Statement & expression `switch` on `Str`, `Span<u8>`, and `String` (SSO & heap).
private fun classifyStr(_ key: Str) -> i64
spec { effects no_alloc, no_recursion }
{
    switch key {
        case "endpoint_host" { return 1 }
        case "port", "mtu" { return 2 }
        case "tls" { return 3 }
        default { return 0 }
    }
    0
}

private fun classifySpanExpr(_ key: Span<u8>) -> i64
spec { effects no_alloc, no_recursion }
{
    let code: i64 = switch key {
        case "endpoint_host" { 10 }
        case "port", "mtu" { 20 }
        case b"keepalive" { 30 }
        default { -1 }
    }
    code
}

private fun classifyStringObj(_ key: String) -> i64 {
    var out: i64 = 0
    switch key {
        case "endpoint_host" { out = 100 }
        case "port", "mtu" { out = 200 }
        case "very_long_heap_allocated_config_key_name" { out = 300 }
        default { out = -1 }
    }
    out
}

test "t1024 #1: multi-clause guard (user snippet, 4 mixed clauses, SE-0345, and String? RAII 0 leaks)" {
    // User's exact target snippet: guard let host = unquote(value), isValidHost(host) else { throw ... }
    var hLen: usize = 0
    do { hLen = try parseEndpointHost(b"\"api.example.com\"") } catch _ { hLen = 999 }
    expect(hLen == 15)

    var threwUnquoted = false
    do { _ = try parseEndpointHost(b"api.example.com") } catch .invalidHost { threwUnquoted = true } catch {}
    expect(threwUnquoted)

    var threwSpace = false
    do { _ = try parseEndpointHost(b"\"bad host\"") } catch .invalidHost { threwSpace = true } catch {}
    expect(threwSpace)

    // 4 mixed clauses: ok, let a = optPos(raw), let b = optDouble(a), a + b > 10
    expect(multiClauseGuard4(ok: true, 5) == 510)
    expect(multiClauseGuard4(ok: false, 5) == -1)
    expect(multiClauseGuard4(ok: true, 0) == -1)
    expect(multiClauseGuard4(ok: true, 60) == -1)
    expect(multiClauseGuard4(ok: true, 3) == -1)

    // SE-0345 shorthand: guard let x, x > 0
    let somePos: i64? = 7
    let someNeg: i64? = -4
    let noneV: i64? = nil
    expect(shorthandGuard(somePos) == 21 && shorthandGuard(someNeg) == 0 && shorthandGuard(noneV) == 0)

    // Linear String? multi-clause guard (0 leaks across nil, early-exit on 2nd clause, and success for both SSO & heap!)
    expect(checkOwnedHost(giveSome: false, longBuf: true, minLen: 5) == -1)
    expect(checkOwnedHost(giveSome: true, longBuf: true, minLen: 100) == -1)
    expect(checkOwnedHost(giveSome: true, longBuf: true, minLen: 10) == 56)
    expect(checkOwnedHost(giveSome: true, longBuf: false, minLen: 4) == 8)
    expect(checkOwnedHost(giveSome: true, longBuf: false, minLen: 20) == -1)
}

test "t1024 #2: multi-clause if (if ok, let a = ..., let b = ..., cond { ... } else { ... })" {
    expect(multiClauseIf(10, ok: true) == 30)
    expect(multiClauseIf(10, ok: false) == -99)
    expect(multiClauseIf(-2, ok: true) == -99)
    expect(multiClauseIf(60, ok: true) == -99)

    // Inline multi-clause if with optional without else
    var hit: i64 = 0
    let v: i64? = 12
    if let v, v > 10, let d = optDouble(v) {
        hit = d
    }
    expect(hit == 24)
}

test "t1024 #3: switch on Str, Span<u8>, and String (SSO & heap, stmt & expr, multi-pattern, 0 leaks)" {
    // Str statement switch
    expect(classifyStr("endpoint_host") == 1)
    expect(classifyStr("port") == 2 && classifyStr("mtu") == 2)
    expect(classifyStr("tls") == 3 && classifyStr("unknown") == 0)

    // Span<u8> expression switch
    expect(classifySpanExpr(b"endpoint_host") == 10)
    expect(classifySpanExpr(b"port") == 20 && classifySpanExpr(b"mtu") == 20)
    expect(classifySpanExpr(b"keepalive") == 30 && classifySpanExpr(b"other") == -1)

    // Owned String (both SSO <= 16 B AND heap > 16 B) switch with 0 leaks!
    let s1: String = makeOwnedString(b"endpoint_host")
    let s2: String = makeOwnedString(b"mtu")
    let s3: String = makeOwnedString(b"very_long_heap_allocated_config_key_name")
    let s4: String = makeOwnedString(b"unmatched_heap_allocated_key_over_16_bytes")
    expect(classifyStringObj(s1) == 100)
    expect(classifyStringObj(s2) == 200)
    expect(classifyStringObj(s3) == 300)
    expect(classifyStringObj(s4) == -1)

    // Expression switch directly on String
    let exprRes: i64 = switch s3 {
        case "endpoint_host" { 1 }
        case "very_long_heap_allocated_config_key_name" { 42 }
        default { 0 }
    }
    expect(exprRes == 42)
}
