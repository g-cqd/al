/// Wave 103 (`t1160` — `W103-A`) Verification Suite: High-Capacity AST Statement, Expression & Type Parsers.
///
/// Proves 4x–8x raised parser capacities end-to-end (compiled & executed + direct AST checks, 0 leaks):
/// 1. 64-element array literal (`Span<u64>`, 4x past legacy 16-element tuple/array ceiling);
/// 2. 40-clause `guard` and 40-clause `if` statements (5x past legacy 8-clause `parseClauseList` cap);
/// 3. 40-pattern single `case` arm (past legacy 32-pattern `parseCaseArm` cap);
/// 4. 36-arm typed `do/catch` pattern chain (past legacy 32-arm `parsePatternCatchArms` cap);
/// 5. Deep 100-term binary arithmetic expression (past legacy 64-frame Pratt stack) + direct parser
///    checks for 24-element tuple literal, 40-arg call, and 20-arg generic type reference.
proven mod compiler.tests.t_w103_parser_high_capacity

use compiler.ast.arena
use compiler.ast.parse_expr
use compiler.ast.parse_type
use compiler.emit.synth_core
use compiler.lexer.lexer

private enum BigErr {
    case e0
    case e1
    case e2
    case e3
    case e4
    case e5
    case e6
    case e7
    case e8
    case e9
    case e10
    case e11
    case e12
    case e13
    case e14
    case e15
    case e16
    case e17
    case e18
    case e19
    case e20
    case e21
    case e22
    case e23
    case e24
    case e25
    case e26
    case e27
    case e28
    case e29
    case e30
    case e31
    case e32
    case e33
    case e34
    case e35
}

private fun throwBigErr(_ idx: u32) throws(BigErr) -> u32
spec { effects no_alloc, no_recursion } {
    switch idx {
        case 0 { throw BigErr.e0 }
        case 1 { throw BigErr.e1 }
        case 2 { throw BigErr.e2 }
        case 3 { throw BigErr.e3 }
        case 4 { throw BigErr.e4 }
        case 5 { throw BigErr.e5 }
        case 6 { throw BigErr.e6 }
        case 7 { throw BigErr.e7 }
        case 8 { throw BigErr.e8 }
        case 9 { throw BigErr.e9 }
        case 10 { throw BigErr.e10 }
        case 11 { throw BigErr.e11 }
        case 12 { throw BigErr.e12 }
        case 13 { throw BigErr.e13 }
        case 14 { throw BigErr.e14 }
        case 15 { throw BigErr.e15 }
        case 16 { throw BigErr.e16 }
        case 17 { throw BigErr.e17 }
        case 18 { throw BigErr.e18 }
        case 19 { throw BigErr.e19 }
        case 20 { throw BigErr.e20 }
        case 21 { throw BigErr.e21 }
        case 22 { throw BigErr.e22 }
        case 23 { throw BigErr.e23 }
        case 24 { throw BigErr.e24 }
        case 25 { throw BigErr.e25 }
        case 26 { throw BigErr.e26 }
        case 27 { throw BigErr.e27 }
        case 28 { throw BigErr.e28 }
        case 29 { throw BigErr.e29 }
        case 30 { throw BigErr.e30 }
        case 31 { throw BigErr.e31 }
        case 32 { throw BigErr.e32 }
        case 33 { throw BigErr.e33 }
        case 34 { throw BigErr.e34 }
        case 35 { throw BigErr.e35 }
        default { 777 }
    }
}

private fun catchBigErr36(_ idx: u32) -> u32
spec { effects no_alloc, no_recursion } {
    do {
        try throwBigErr(idx)
    } catch .e0 { 100 }
    catch .e1 { 101 }
    catch .e2 { 102 }
    catch .e3 { 103 }
    catch .e4 { 104 }
    catch .e5 { 105 }
    catch .e6 { 106 }
    catch .e7 { 107 }
    catch .e8 { 108 }
    catch .e9 { 109 }
    catch .e10 { 110 }
    catch .e11 { 111 }
    catch .e12 { 112 }
    catch .e13 { 113 }
    catch .e14 { 114 }
    catch .e15 { 115 }
    catch .e16 { 116 }
    catch .e17 { 117 }
    catch .e18 { 118 }
    catch .e19 { 119 }
    catch .e20 { 120 }
    catch .e21 { 121 }
    catch .e22 { 122 }
    catch .e23 { 123 }
    catch .e24 { 124 }
    catch .e25 { 125 }
    catch .e26 { 126 }
    catch .e27 { 127 }
    catch .e28 { 128 }
    catch .e29 { 129 }
    catch .e30 { 130 }
    catch .e31 { 131 }
    catch .e32 { 132 }
    catch .e33 { 133 }
    catch .e34 { 134 }
    catch .e35 { 135 }
    catch { 999 }
}

private fun guard40(_ x: i64) -> i64
spec { effects no_alloc, no_recursion } {
    guard x >= 1, x >= 2, x >= 3, x >= 4, x >= 5, x >= 6, x >= 7, x >= 8, x >= 9, x >= 10,
          x >= 11, x >= 12, x >= 13, x >= 14, x >= 15, x >= 16, x >= 17, x >= 18, x >= 19, x >= 20,
          x >= 21, x >= 22, x >= 23, x >= 24, x >= 25, x >= 26, x >= 27, x >= 28, x >= 29, x >= 30,
          x >= 31, x >= 32, x >= 33, x >= 34, x >= 35, x >= 36, x >= 37, x >= 38, x >= 39, x >= 40 else {
        return -1
    }
    x
}

private fun if40(_ x: i64) -> i64
spec { effects no_alloc, no_recursion } {
    if x >= 1, x >= 2, x >= 3, x >= 4, x >= 5, x >= 6, x >= 7, x >= 8, x >= 9, x >= 10,
       x >= 11, x >= 12, x >= 13, x >= 14, x >= 15, x >= 16, x >= 17, x >= 18, x >= 19, x >= 20,
       x >= 21, x >= 22, x >= 23, x >= 24, x >= 25, x >= 26, x >= 27, x >= 28, x >= 29, x >= 30,
       x >= 31, x >= 32, x >= 33, x >= 34, x >= 35, x >= 36, x >= 37, x >= 38, x >= 39, x >= 40 {
        return x
    } else {
        return -2
    }
}

private fun switchCase40(_ x: u32) -> u32
spec { effects no_alloc, no_recursion } {
    switch x {
        case 1, 2, 3, 4, 5, 6, 7, 8, 9, 10,
             11, 12, 13, 14, 15, 16, 17, 18, 19, 20,
             21, 22, 23, 24, 25, 26, 27, 28, 29, 30,
             31, 32, 33, 34, 35, 36, 37, 38, 39, 40 { 100 }
        default { 0 }
    }
}

private fun sum100Terms(_ base: u64) -> u64
spec { effects no_alloc, no_recursion } {
    base +% 1 +% 2 +% 3 +% 4 +% 5 +% 6 +% 7 +% 8 +% 9 +% 10
        +% 11 +% 12 +% 13 +% 14 +% 15 +% 16 +% 17 +% 18 +% 19 +% 20
        +% 21 +% 22 +% 23 +% 24 +% 25 +% 26 +% 27 +% 28 +% 29 +% 30
        +% 31 +% 32 +% 33 +% 34 +% 35 +% 36 +% 37 +% 38 +% 39 +% 40
        +% 41 +% 42 +% 43 +% 44 +% 45 +% 46 +% 47 +% 48 +% 49 +% 50
        +% 51 +% 52 +% 53 +% 54 +% 55 +% 56 +% 57 +% 58 +% 59 +% 60
        +% 61 +% 62 +% 63 +% 64 +% 65 +% 66 +% 67 +% 68 +% 69 +% 70
        +% 71 +% 72 +% 73 +% 74 +% 75 +% 76 +% 77 +% 78 +% 79 +% 80
        +% 81 +% 82 +% 83 +% 84 +% 85 +% 86 +% 87 +% 88 +% 89 +% 90
        +% 91 +% 92 +% 93 +% 94 +% 95 +% 96 +% 97 +% 98 +% 99 +% 100
}

test "W103 64-element array literal compiles and evaluates every element" {
    let arr: Span<u64> = [
        1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16,
        17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32,
        33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48,
        49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 64
    ]
    expect(arr.count == 64 && arr[0] == 1 && arr[31] == 32 && arr[63] == 64)
    var total: u64 = 0
    for i in 0..arr.count {
        total +%= arr[i]
    }
    expect(total == 2080)
}

test "W103 40-clause guard/if, 40-pattern case arm, 36-arm do/catch, and 100-term arithmetic execute cleanly" {
    expect(guard40(40) == 40 && guard40(39) == -1 && guard40(0) == -1)
    expect(if40(40) == 40 && if40(39) == -2 && if40(10) == -2)
    expect(switchCase40(0) == 0 && switchCase40(41) == 0)
    for k in 1..=40 {
        expect(switchCase40(k as u32) == 100)
    }
    for i in 0..36 {
        expect(catchBigErr36(i as u32) == 100 +% (i as u32))
    }
    expect(catchBigErr36(99) == 777)
    expect(sum100Terms(0) == 5050 && sum100Terms(1000) == 6050)
}

test "W103 AstExprParser and AstTypeParser handle 24-tuple, 40-arg call, and 20-arg generic type" {
    var srcBuf = Span<u8>.allocate(count: 4096)
    defer { srcBuf.deallocate() }
    var toks = Span<u64>.allocate(count: 512)
    defer { toks.deallocate() }
    var ast = Span<u32>.allocate(count: 2048)
    defer { ast.deallocate() }
    var extra = Span<u32>.allocate(count: 512)
    defer { extra.deallocate() }
    var scratch = Span<u8>(stack: 16)

    // 24-element tuple literal (past legacy 16-element cap)
    var p1 = Span<usize>(stack: 1)
    SynthCore.pushByte('(', &srcBuf, &p1)
    for i in 0..24 {
        if i > 0 { SynthCore.pushBytes(b", ", &srcBuf, &p1) }
        SynthCore.pushUsize(i +% 1, &srcBuf, &p1)
    }
    SynthCore.pushByte(')', &srcBuf, &p1)
    let tn1: usize = lexTokenize(srcBuf[0..p1[0]], &toks, &scratch)
    var st1 = Span<u32>(stack: 8)
    let tupN: u32 = AstExprParser.parseExpression(srcBuf[0..p1[0]], toks[0..tn1], &ast, &extra, &st1)
    expect(st1[3] == 0 && AstArena.nodeKind(ast, tupN) == AstKind.tupleLiteral && AstArena.nodeAux(ast, tupN) == 24)

    // 40-argument call expression (past legacy 32-argument cap)
    var p2 = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"wideCall(", &srcBuf, &p2)
    for i in 0..40 {
        if i > 0 { SynthCore.pushBytes(b", ", &srcBuf, &p2) }
        SynthCore.pushUsize(i, &srcBuf, &p2)
    }
    SynthCore.pushByte(')', &srcBuf, &p2)
    let tn2: usize = lexTokenize(srcBuf[0..p2[0]], &toks, &scratch)
    var st2 = Span<u32>(stack: 8)
    let callN: u32 = AstExprParser.parseExpression(srcBuf[0..p2[0]], toks[0..tn2], &ast, &extra, &st2)
    expect(st2[3] == 0 && AstArena.nodeKind(ast, callN) == AstKind.call && AstArena.nodeAux(ast, callN) == 40)

    // 20-argument generic type reference (past legacy 8-argument cap)
    var p3 = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"Wide<", &srcBuf, &p3)
    for i in 0..20 {
        if i > 0 { SynthCore.pushBytes(b", ", &srcBuf, &p3) }
        SynthCore.pushBytes(b"u64", &srcBuf, &p3)
    }
    SynthCore.pushByte('>', &srcBuf, &p3)
    let tn3: usize = lexTokenize(srcBuf[0..p3[0]], &toks, &scratch)
    var st3 = Span<u32>(stack: 8)
    let tyN: u32 = AstTypeParser.parseType(srcBuf[0..p3[0]], toks[0..tn3], &ast, &st3)
    expect(st3[3] == 0 && AstArena.nodeKind(ast, tyN) == AstKind.typeReference && (st3[0] as usize) == tn3 -% 1)
}
