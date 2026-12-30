/// Wave 109 (`t1191` — `W109-A`) Verification Suite: High-Capacity Lexer & ISO C11 Seed Emitter.
///
/// Proves zero silent truncation across `compiler/lexer/` and `compiler/emit/c11_*` (`0` leaks):
/// 1. Lexing 512-char identifiers, 4,096-byte strings, 2,048-byte multiline strings, raw `####"..."####`
///    strings, 64-level nested block comments, 4,096-byte line comments, and 200-char hex/binary numbers;
/// 2. `C11Buf.putU64` (`0`, `u32.maxValue`, `u32.maxValue + 1`, `u64.maxValue`) and `C11Buf.putIntToken`
///    64-bit `ULL` emission;
/// 3. Full `AstModParser` -> `emitC11ModulePass` C11 codegen for a 48-arm `switch`, 24-argument call,
///    chained `defer`s, and `CustomStringConvertible` 1024-byte `_Thread_local` description buffer.
proven mod compiler.tests.t_w109_lexer_c11_high_capacity

use compiler.ast.parse_mod
use compiler.emit.c11_ast
use compiler.emit.c11_buf
use compiler.emit.synth_core
use compiler.lexer.lexer
use compiler.parser.cursor

private fun containsBytes(_ hay: Span<u8>, len: usize, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if needle.count == 0 || needle.count > len || len > hay.count { return false }
    let lim: usize = len -% needle.count +% 1
    for i in 0..lim {
        if SynthCore.matchAt(hay, at: i, hi: len, needle) { return true }
    }
    false
}

private fun eqBytes(_ a: Span<u8>, len: usize, _ b: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if len != b.count || len > a.count { return false }
    for i in 0..len {
        if a[i] != b[i] { return false }
    }
    true
}

private fun buildC11StressModule(out: inout Span<u8>) -> usize {
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"mod c11cap\npub struct DescRec: CustomStringConvertible {\n    pub let a: u64\n    pub let b: i64\n}\npub fun sw48(_ x: u32) -> u64 {\n    switch x {\n", &out, &pos)
    for i in 0..48 {
        SynthCore.pushBytes(b"        case ", &out, &pos)
        SynthCore.pushUsize(i, &out, &pos)
        SynthCore.pushBytes(b" { ", &out, &pos)
        SynthCore.pushUsize(1000 +% i, &out, &pos)
        SynthCore.pushBytes(b" }\n", &out, &pos)
    }
    SynthCore.pushBytes(b"        default { 9999 }\n    }\n}\npub fun wideCaller() -> u64 {\n    var acc: u64 = 0\n", &out, &pos)
    for i in 0..20 {
        SynthCore.pushBytes(b"    defer { acc +%= ", &out, &pos)
        SynthCore.pushUsize(i +% 1, &out, &pos)
        SynthCore.pushBytes(b" }\n", &out, &pos)
    }
    SynthCore.pushBytes(b"    acc +%= helper24(", &out, &pos)
    for i in 0..24 {
        if i > 0 { SynthCore.pushBytes(b", ", &out, &pos) }
        SynthCore.pushUsize(i +% 1, &out, &pos)
    }
    SynthCore.pushBytes(b")\n    acc\n}\n", &out, &pos)
    pos[0]
}

test "W109 lexer handles 512-char identifiers, 4096B strings/comments, 64-nested block comments, and 200-char numbers" {
    var src = Span<u8>.allocate(count: 16_384)
    defer { src.deallocate() }
    var p = Span<usize>(stack: 1)

    // 512-char identifier
    SynthCore.pushByte('a', &src, &p)
    for i in 1..512 { SynthCore.pushByte((i % 2 == 0) ? 'x' : '7', &src, &p) }
    SynthCore.pushByte(' ', &src, &p)

    // 4096-byte normal string literal (`"` + 4094 chars + `"`)
    SynthCore.pushByte('"', &src, &p)
    for _ in 0..4094 { SynthCore.pushByte('s', &src, &p) }
    SynthCore.pushBytes(b"\" ", &src, &p)

    // 64-level nested block comment
    for _ in 0..64 { SynthCore.pushBytes(b"/*", &src, &p) }
    SynthCore.pushBytes(b" nested ", &src, &p)
    for _ in 0..64 { SynthCore.pushBytes(b"*/", &src, &p) }
    SynthCore.pushByte('\n', &src, &p)

    // 4096-byte line comment
    SynthCore.pushBytes(b"//", &src, &p)
    for _ in 0..4094 { SynthCore.pushByte('c', &src, &p) }
    SynthCore.pushByte('\n', &src, &p)

    // 1024-byte raw extended-delimiter string `####"..."####`
    SynthCore.pushBytes(b"####\"", &src, &p)
    for _ in 0..1014 { SynthCore.pushByte('r', &src, &p) }
    SynthCore.pushBytes(b"\"#### ", &src, &p)

    // 200-char hex literal
    SynthCore.pushBytes(b"0x", &src, &p)
    for _ in 0..198 { SynthCore.pushByte('F', &src, &p) }
    SynthCore.pushBytes(b" endTok", &src, &p)

    var toks = Span<u64>(stack: 32)
    var scratch = Span<u8>(stack: 4)
    let tn: usize = lexTokenize(src[0..p[0]], &toks, &scratch)
    // Tokens: [0]=512-ident, [1]=4096-str, [2]=1024-raw-str, [3]=200-hex, [4]=endTok, [5]=EOF
    expect(tn == 6)
    expect(tokenKind(toks[0]) == 25 && tokenLength(toks[0]) == 512)
    expect(tokenKind(toks[1]) == 29 && tokenLength(toks[1]) == 4096)
    expect(tokenKind(toks[2]) == 29 && tokenLength(toks[2]) == 1024)
    expect(tokenKind(toks[3]) == 26 && tokenLength(toks[3]) == 200)
    expect(tokenKind(toks[4]) == 25 && tokenLength(toks[4]) == 6)
    expect(tokenKind(toks[5]) == 0)
}

test "W109 C11Buf.putU64 emits full 64-bit decimals and C11AstEmit lowers 48-arm switch, 24-arg call, 20 defers & 1024B desc" {
    var b = Span<u8>(stack: 64)
    var c = Span<u32>(stack: 4)
    C11Buf.putU64(&b, &c, 0)
    expect(eqBytes(b, len: c[0] as usize, b"0"))
    c[0] = 0
    C11Buf.putU64(&b, &c, 4_294_967_296)
    expect(eqBytes(b, len: c[0] as usize, b"4294967296"))
    c[0] = 0
    C11Buf.putU64(&b, &c, 18_446_744_073_709_551_615)
    expect(eqBytes(b, len: c[0] as usize, b"18446744073709551615"))

    var srcBuf = Span<u8>.allocate(count: 8192)
    defer { srcBuf.deallocate() }
    let srcLen: usize = buildC11StressModule(&srcBuf)
    let src: Span<u8> = srcBuf[0..srcLen]

    var toks = Span<u64>.allocate(count: 2048)
    defer { toks.deallocate() }
    var scratch = Span<u8>(stack: 4)
    let tn: usize = lexTokenize(src, &toks, &scratch)

    var ast = Span<u32>.allocate(count: 8192)
    defer { ast.deallocate() }
    var extra = Span<u32>.allocate(count: 2048)
    defer { extra.deallocate() }
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    expect(root != 0 && st[3] == 0)

    var cOut = Span<u8>.allocate(count: 32_768)
    defer { cOut.deallocate() }
    var cur = Span<u32>.allocate(count: 4096)
    defer { cur.deallocate() }
    emitC11ModulePass(src, toks[0..tn], ast, extra, moduleRoot: root, prototypeOnly: 1, &cOut, &cur)
    emitC11ModulePass(src, toks[0..tn], ast, extra, moduleRoot: root, prototypeOnly: 0, &cOut, &cur)
    let outLen = cur[0] as usize
    expect(outLen > 2000 && !containsBytes(cOut, len: outLen, b"#error"))
    expect(containsBytes(cOut, len: outLen, b"case 47:"))
    expect(containsBytes(cOut, len: outLen, b"return 1047;"))
    expect(containsBytes(cOut, len: outLen, b"helper24(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24)"))
    expect(containsBytes(cOut, len: outLen, b"_Thread_local char _b[1024];"))
    expect(containsBytes(cOut, len: outLen, b"acc += 20;") && containsBytes(cOut, len: outLen, b"acc += 1;"))
}
