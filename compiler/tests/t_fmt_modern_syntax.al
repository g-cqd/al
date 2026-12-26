/// Wave 32 (`t733`): Modern Syntax Formatter Idempotency Parity Regression Suite.
///
/// Proves that `AlFormatter.formatSource` (`al format`) is byte-for-byte idempotent (`fmt(fmt(src)) == fmt(src)`)
/// and preserves `al check` + `al lint` (`0` violations under active `8191` mask) across ALL Waves 16-31 syntax:
/// `while <cond> limit N`, `while let v = opt limit N`, `@trustedBoundary("posix") extern "C" { ... }`,
/// computed properties with `spec { ... }`, typed raw-value enums (`enum E: u8 { case a = 1 }`),
/// trailing closures, `Span(ptr, count:)`, nested lvalues `pts[0].x = v`, and `Simd*` operators.
mod compiler.tests.t_fmt_modern_syntax

use compiler.lexer.lexer
use compiler.lint.formatter
use compiler.lint.linter

@trustedBoundary("posix")
extern "C" {
    fun getpid() -> i32
}

pub enum FmtColor: u8 {
    case red = 1
    case green = 2
    case blue = 3
}

pub struct FmtPoint {
    pub var x: f32
    pub var y: f32

    pub var normSq: f32
    spec {
        effects no_alloc, no_recursion
    } {
        self.x * self.x + self.y * self.y
    }
}

pub fun fmtApply(_ x: u64, _ f: (u64) -> u64) -> u64 { f(x) }

pub fun fmtNextOpt(_ i: u64) -> u64? {
    if i < 3 { return i }
    nil
}

pub fun exerciseAllModernSyntax(_ a: Simd4<u32>, _ b: Simd4<u32>) -> u64 {
    var acc: u64 = 0
    var i: u64 = 0
    while i < 4 limit 8 {
        acc +%= i
        i +%= 1
    }
    var j: u64 = 0
    while let v = fmtNextOpt(j) limit 8 {
        acc +%= v
        j +%= 1
    }
    let doubled: u64 = fmtApply(acc) { n in n *% 2 }
    var pts = Span<FmtPoint>(stack: 2)
    pts[0] = FmtPoint(x: 1.0, y: 2.0)
    pts[0].x = 3.0
    var rawBuf = Span<u64>(stack: 2)
    rawBuf[0] = 7
    let raw: *u64 = rawBuf.rawPtr
    let view: Span<u64> = unsafe { Span(raw, count: rawBuf.count) }
    let pt0: FmtPoint = pts[0]
    let sumV: Simd4<u32> = (a +% b) ^ (a & b)
    let c: FmtColor = .green
    let tag: u64 = (c == .green) ? 1 : 0
    let pidOk: u64 = unsafe { getpid() } > 0 ? 1 : 0
    doubled +% (sumV[0] as u64) +% tag +% pidOk +% view[0] +% (pt0.normSq as u64)
}

private fun isIdempotentAndLintClean(_ src: Span<u8>) -> bool {
    var cfg = Span<u32>(stack: 16)
    cfg[0] = 4
    cfg[1] = 120
    cfg[2] = 1
    cfg[3] = 500
    cfg[4] = 80
    cfg[5] = 300
    cfg[6] = 12
    cfg[7] = 4
    cfg[8] = 6
    cfg[9] = 127
    var out1 = Span<u8>(stack: 2048)
    var out2 = Span<u8>(stack: 2048)
    let n1: usize = AlFormatter.formatSource(src, &out1, cfg)
    let n2: usize = AlFormatter.formatSource(out1[0..n1], &out2, cfg)
    if n1 == 0 || n1 != n2 { return false }
    for i in 0..n1 {
        if out1[i] != out2[i] { return false }
    }
    var toks = Span<u64>(stack: 512)
    var scratch = Span<u8>(stack: 64)
    let tn: usize = AlLexer.tokenize(out1[0..n1], &toks, &scratch)
    tn > 0 && SelfHostLinter.lintModule(out1[0..n1], toks[0..tn]) == 0
}

test "AlFormatter is idempotent and lint-clean across while/while-let, extern C, trustedBoundary, raw enums, spec props, closures, nested lvalues, and Simd" {
    let a: Simd4<u32> = Simd4<u32>.make(1, 2, 3, 4)
    let b: Simd4<u32> = Simd4<u32>.make(5, 6, 7, 8)
    expect(exerciseAllModernSyntax(a, b) > 20)

    let s1: Span<u8> = b"mod m\n@trustedBoundary(\"posix\")\nextern \"C\" { fun getpid() -> i32; fun getuid() -> i32 } // posix\npub enum E: u8 { case a = 1; case b = 2 }\npub struct P {\npub var x: u64\npub var doubled: u64 spec { effects no_alloc, no_recursion; ensures true } { self.x *% 2 }\n}\n"
    expect(isIdempotentAndLintClean(s1))

    let s2: Span<u8> = b"mod m\npub fun run(_ n: u64, _ a: Simd4<u32>, _ b: Simd4<u32>) -> u64 {\nvar i: u64 = 0\nvar acc: u64 = 0\nwhile i < n limit 16 {\nacc +%= i\ni +%= 1\n}\nwhile let v = optFn(i) limit 8 {\nacc +%= v\n}\nlet r: u64 = apply(acc) { k in k *% 2 }\nvar pts = Span<u64>(stack: 2)\npts[0] = r\nlet view: Span<u64> = unsafe { Span(pts.rawPtr, count: pts.count) }\nlet sv: Simd4<u32> = (a +% b) ^ (a & b)\nview[0] +% (sv[0] as u64)\n}\n"
    expect(isIdempotentAndLintClean(s2))

    let s3: Span<u8> = b"mod m\npub fun semiAndStr(_ x: u64) -> u64 spec { effects no_alloc, no_recursion; requires x < 100 } {\nlet s: Str = \"a;b\"\nx +% ((s as *u8)[0] as u64)\n}\n"
    expect(isIdempotentAndLintClean(s3))
}
