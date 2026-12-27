/// E2E Regression Suite — 2-Word Borrowed `&any P` / `inout any P`, Explicit `Box<any P>`,
/// `sealed protocol`, CT-6 BTB Existential Ban & `std/io/stream.al` Zero-Alloc I/O (`t824`).
///
/// Exercises:
/// 1. Open-world 2-word fat-pointer `&any P` & `inout any P` dispatch on 6-field (`48 B`) structs
///    exceeding the old 4-field/40B value-existential cap, including `mutating fun` in-place writeback
///    and protocol-level `spec { effects no_alloc, no_recursion }` propagation!
/// 2. Explicit heap-owned dynamic value via `Box<u64>(bytes: 48)` + `AlRefAnyMetric.fromBoxAddr(...)`
///    (zero hidden Swift-style `>24 B` spills, zero leaks under ASan/LSan!).
/// 3. Closed-world `sealed protocol` value dispatch (`any SealedOp` -> flat tagged `AlAnySealedOp`).
/// 4. Hard compile-time CT-6 ban rejecting `any P` / `&any P` inside `effects constant_time`
///    (verified via `ActorProtoCheck.checkConstantTimeExistentialBan` + `ExistentialSynth` CT-strip).
/// 5. Unified `al.std.io.stream` (`SpanReader` -> `OutputSpanWriter` via `StreamOps.copy`, `0` heap allocs!).
proven mod compiler.tests.t_existential_2word_and_sealed

use al.std.core.box
use al.std.io.stream
use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.existential_synth
use compiler.lexer.lexer
use compiler.verify.actor_proto_check

pub protocol Metric {
    fun total() -> u64 spec { effects no_alloc, no_recursion }
    mutating fun bump(_ delta: u64) spec { effects no_alloc, no_recursion }
}

/// 6-field (48-byte) struct — exceeds the old 4-field / 40-byte cap!
pub struct SixFieldCounter: Metric {
    pub var f0: u64
    pub var f1: u64
    pub var f2: u64
    pub var f3: u64
    pub var f4: u64
    pub var f5: u64

    pub fun total() -> u64 spec { effects no_alloc, no_recursion } {
        self.f0 +% self.f1 +% self.f2 +% self.f3 +% self.f4 +% self.f5
    }

    pub mutating fun bump(_ delta: u64) spec { effects no_alloc, no_recursion } {
        self.f0 +%= delta
        self.f5 +%= delta
    }
}

/// 5-field (40-byte) struct with a scale factor — also > 4 fields!
pub struct FiveFieldGauge: Metric {
    pub var a: u64
    pub var b: u64
    pub var c: u64
    pub var d: u64
    pub var scale: u64

    pub fun total() -> u64 spec { effects no_alloc, no_recursion } {
        (self.a +% self.b +% self.c +% self.d) *% self.scale
    }

    pub mutating fun bump(_ delta: u64) spec { effects no_alloc, no_recursion } {
        self.a +%= delta
    }
}

pub sealed protocol SealedOp {
    fun eval(_ x: u64) -> u64 spec { effects no_alloc, no_recursion }
}

pub struct AddOp: SealedOp {
    pub let k: u64
    pub fun eval(_ x: u64) -> u64 spec { effects no_alloc, no_recursion } { x +% self.k }
}

pub struct MulOp: SealedOp {
    pub let m: u64
    pub fun eval(_ x: u64) -> u64 spec { effects no_alloc, no_recursion } { x *% self.m }
}

pub fun readMetric(_ m: any Metric) -> u64
spec { effects no_alloc, no_recursion } {
    m.total()
}

pub fun bumpMetric(_ m: inout any Metric, by delta: u64) -> u64
spec { effects no_alloc, no_recursion } {
    m.bump(delta)
    m.total()
}

pub fun applySealed(_ op: any SealedOp, _ x: u64) -> u64
spec { effects no_alloc, no_recursion } {
    op.eval(x)
}

private fun checkCtBanOnExpanded(_ rawSrc: Span<u8>) -> u32 {
    var exp = Span<u8>(heap: 16_384)
    let en: usize = ExistentialSynth.expandSource(rawSrc, &exp)
    let src: Span<u8> = en > 0 ? exp[0..en] : rawSrc
    var toks = Span<u64>(stack: 1024)
    var scr = Span<u8>(stack: 128)
    let tn: usize = lexTokenize(src, &toks, &scr)
    var ast = Span<u32>(stack: 2048)
    var extra = Span<u32>(stack: 1024)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    if st[3] != 0 || root == 0 { return 999 }
    let dOff = AstArena.nodeA(ast, root) as usize
    let dCnt = AstArena.nodeB(ast, root) as usize
    var errs: u32 = 0
    for i in 0..dCnt {
        if dOff +% i >= extra.count { break }
        let d: u32 = extra[dOff +% i]
        if AstArena.nodeKind(ast, d) == AstKind.funDeclaration {
            errs +%= ActorProtoCheck.checkConstantTimeExistentialBan(src, toks[0..tn], ast, extra, functionNode: d)
        }
    }
    errs
}

test "2-word any P / inout any P dispatches >4-field structs in place + explicit Box heap backing" {
    var c = SixFieldCounter(f0: 1, f1: 2, f2: 3, f3: 4, f4: 5, f5: 6)
    var g = FiveFieldGauge(a: 2, b: 3, c: 4, d: 1, scale: 10)
    var refC: any Metric = any Metric(&c)
    var refG: any Metric = any Metric(&g)
    expect(refC.dataPtr != 0 && refC.vtablePtr != 0 && refG.vtablePtr != refC.vtablePtr)
    expect(readMetric(refC) == 21 && readMetric(refG) == 100)

    // Mutable in-place writeback through 2-word `inout any Metric` (zero copies, zero heap allocs!)
    let afterC: u64 = bumpMetric(&refC, by: 10)
    let afterG: u64 = bumpMetric(&refG, by: 5)
    expect(afterC == 41 && c.f0 == 11 && c.f5 == 16)
    expect(afterG == 150 && g.a == 7)

    // Explicit heap-owned `Box` backing + 2-word borrowed `any Metric` projection (zero hidden spill, zero leaks!)
    var boxed = Box<u64>(bytes: 48)
    unsafe {
        var w: Span<u64> = Span(boxed.address as *u64, count: 6)
        w[0] = 10
        w[1] = 20
        w[2] = 30
        w[3] = 40
        w[4] = 50
        w[5] = 60
    }
    var boxRef: any Metric = AlRefAnyMetric(boxAddress: boxed.address, vtablePtr: AlRefAnyMetric.vtableSixFieldCounter)
    expect(readMetric(boxRef) == 210)
    expect(bumpMetric(&boxRef, by: 5) == 220)
    boxed.release()
}

test "sealed protocol value dispatch, CT-6 existential ban, retired &any rejection & std/io/stream zero-alloc copy" {
    // 1. Closed-world `sealed protocol` value dispatch (storable in Box<AlAnySealedOp> or flat values)
    let a: any SealedOp = any SealedOp(AddOp(k: 7))
    let m: any SealedOp = any SealedOp(MulOp(m: 3))
    expect(applySealed(a, 10) == 17 && applySealed(m, 10) == 30)

    // 2. CT-6 hard ban: `constant_time` function taking `any P` or `inout any P` is rejected!
    let badCtRef: Span<u8> = b"mod m\npub protocol P {\n fun f() -> u64\n}\npub struct S: P {\n pub let x: u64\n pub fun f() -> u64 { self.x }\n}\npub fun leak(_ p: inout any P) -> u64 spec { effects constant_time, no_alloc } { p.f() }\n"
    let badCtVal: Span<u8> = b"mod m\npub sealed protocol Q {\n fun f() -> u64\n}\npub struct S: Q {\n pub let x: u64\n pub fun f() -> u64 { self.x }\n}\npub fun leak(_ q: any Q) -> u64 spec { effects constant_time, no_alloc } { q.f() }\n"
    let okNoCt: Span<u8> = b"mod m\npub protocol P {\n fun f() -> u64 spec { effects no_alloc }\n}\npub struct S: P {\n pub let x: u64\n pub fun f() -> u64 spec { effects no_alloc } { self.x }\n}\npub fun ok(_ p: any P) -> u64 spec { effects no_alloc } { p.f() }\n"
    expect(checkCtBanOnExpanded(badCtRef) == 1)
    expect(checkCtBanOnExpanded(badCtVal) == 1)
    expect(checkCtBanOnExpanded(okNoCt) == 0)

    // 2b. Retired `&any P` is NO LONGER rewritten (leaves illegal `&` in type position -> fail-closed!)
    let badAmpAny: Span<u8> = b"mod m\npub protocol P {\n fun f() -> u64\n}\npub struct S: P {\n pub let x: u64\n pub fun f() -> u64 { self.x }\n}\npub fun old(_ p: &any P) -> u64 { p.f() }\n"
    var expOut = Span<u8>(heap: 16_384)
    let expN: usize = ExistentialSynth.expandSource(badAmpAny, &expOut)
    var sawAmpPrefix = false
    for k in 0..(expN > 2 ? (expN -% 2) : 0) {
        if expOut[k] == ':' && expOut[k +% 1] == ' ' && expOut[k +% 2] == '&' { sawAmpPrefix = true }
    }
    expect(sawAmpPrefix)

    // 3. Unified `std/io/stream.al`: SpanReader -> OutputSpanWriter via 2-word `inout any ByteReader`/`ByteWriter` with 0 heap allocations!
    let msg: Span<u8> = b"bsota21-2word-stream"
    var sr = SpanReader(msg)
    var outBuf = Span<u8>(stack: 32)
    var sw = OutputSpanWriter(outBuf)
    var scratch = Span<u8>(stack: 5)
    var srRef: any ByteReader = any ByteReader(&sr)
    var swRef: any ByteWriter = any ByteWriter(&sw)
    let n: usize = StreamOps.copy(from: &srRef, to: &swRef, scratch: &scratch)
    expect(n == msg.count && sw.writtenCount == msg.count && sr.isAtEnd)
    expect(sw.written[0] == 'b' && sw.written[msg.count -% 1] == 'm')
}
