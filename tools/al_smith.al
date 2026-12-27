/// `al-smith` — Deterministic, UB-Free, Guaranteed-Terminating `al` Program Generator (`proven mod`, `t927`).
///
/// Generates self-contained `.al` modules for 4-way differential compilation & execution testing
/// (`LLVM -O0`, `LLVM -O3`, `ISO C11`, `TPDE Wasm32`) plus Equivalence Modulo Inputs (`--emi`) dead-branch
/// injection (`if (v ^ v) != 0 { ... }`). Every generated program exercises wrapping signed/unsigned arithmetic,
/// masked shifts (`0..31`), bitwise ops, comparisons, `if`/`else`, `switch`, bounded `for` and `while limit`
/// loops, multi-arg helper calls, structs, enums, Optionals (`i64?` + `??`), and strictly in-bounds `Span<i64>`
/// stack buffers, folding every intermediate state via 64-bit FNV-1a checksums.
///
/// ```al
/// var buf = Span<u8>(stack: 8192)
/// let n: usize = AlSmith.emitBatch(startSeed: 0, count: 1, emi: false, &buf)
/// expect(n > 200 && buf[0] == 's')
/// ```
proven mod tools.al_smith

use al.std.core.byte_writer
use al.std.io.stdio
use al.std.math.random

/// Deterministic `al` random-program generator for differential compiler verification & EMI fuzzing.
pub struct AlSmith: Sendable {
    private static fun putVar(_ w: inout CheckedByteWriter, out: inout Span<u8>, _ idx: u64)
    spec { effects no_alloc, no_recursion } {
        let _b0: bool = w.putByte(&out, 'v')
        let _b1: bool = w.putByte(&out, '0' +% ((idx & 3) as u8))
    }

    private static fun putExpr(_ rng: inout SplitMix64, _ w: inout CheckedByteWriter, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion } {
        let op: u64 = rng.next() & 7
        let lhs: u64 = rng.next() & 3
        let rhs: u64 = rng.next() & 3
        let imm: i64 = ((rng.next() & 0x3FFF) as i64) -% 8192
        let sh: u64 = rng.next() & 31
        let _p0: bool = w.putByte(&out, '(')
        AlSmith.putVar(&w, &out, lhs)
        switch op {
            case 0 {
                let _s: bool = w.putSlice(&out, b" +% ")
                AlSmith.putVar(&w, &out, rhs)
            }
            case 1 {
                let _s: bool = w.putSlice(&out, b" -% ")
                AlSmith.putVar(&w, &out, rhs)
            }
            case 2 {
                let _s: bool = w.putSlice(&out, b" *% ")
                let _n: bool = w.putI64(&out, imm == 0 ? 3 : imm)
            }
            case 3 {
                let _s: bool = w.putSlice(&out, b" ^ ")
                AlSmith.putVar(&w, &out, rhs)
            }
            case 4 {
                let _s: bool = w.putSlice(&out, b" & ")
                let _n: bool = w.putI64(&out, (imm & 0xFFFF) | 1)
            }
            case 5 {
                let _s: bool = w.putSlice(&out, b" | ")
                let _n: bool = w.putI64(&out, imm & 0x7FFF)
            }
            case 6 {
                let _s: bool = w.putSlice(&out, b" << ")
                let _n: bool = w.putU64(&out, sh)
            }
            default {
                let _s: bool = w.putSlice(&out, b" >> ")
                let _n: bool = w.putU64(&out, sh)
            }
        }
        let _p1: bool = w.putByte(&out, ')')
    }

    private static fun putEmiDeadBlock(_ emiSeed: u64, _ w: inout CheckedByteWriter, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion } {
        var erng = SplitMix64(seed: emiSeed ^ 0xA5A5_5A5A_1234_5678)
        let probe: u64 = erng.next() & 3
        let dst: u64 = erng.next() & 3
        let salt: u64 = (erng.next() & 0xFFFF) | 1
        let _a: bool = w.putSlice(&out, b"    if (")
        AlSmith.putVar(&w, &out, probe)
        let _b: bool = w.putSlice(&out, b" ^ ")
        AlSmith.putVar(&w, &out, probe)
        let _c: bool = w.putSlice(&out, b") != 0 {\n        ")
        AlSmith.putVar(&w, &out, dst)
        let _d: bool = w.putSlice(&out, b" = ")
        AlSmith.putExpr(&erng, &w, &out)
        let _e: bool = w.putSlice(&out, b" ^ ")
        let _f: bool = w.putU64(&out, salt)
        let _g: bool = w.putSlice(&out, b"\n        h = h ^ ")
        let _h: bool = w.putU64(&out, salt *% 17)
        let _i: bool = w.putSlice(&out, b"\n    }\n")
    }

    private static fun putLoopStmt(_ rng: inout SplitMix64, _ w: inout CheckedByteWriter, out: inout Span<u8>, dst: u64, isWhile: bool)
    spec { effects no_alloc, no_recursion } {
        let lim: u64 = (rng.next() & 3) +% 2
        if !isWhile {
            let _a: bool = w.putSlice(&out, b"    for idx in 0..")
            let _b: bool = w.putU64(&out, lim)
            let _c: bool = w.putSlice(&out, b" {\n        buf[idx & 3] = buf[idx & 3] +% ")
            AlSmith.putExpr(&rng, &w, &out)
            let _d: bool = w.putSlice(&out, b"\n        ")
            AlSmith.putVar(&w, &out, dst)
            let _e: bool = w.putSlice(&out, b" = ")
            AlSmith.putVar(&w, &out, dst)
            let _f: bool = w.putSlice(&out, b" ^ buf[idx & 3]\n    }\n")
            return
        }
        let _a: bool = w.putSlice(&out, b"    wk = 0\n    while wk < ")
        let _b: bool = w.putU64(&out, lim)
        let _c: bool = w.putSlice(&out, b" limit ")
        let _d: bool = w.putU64(&out, lim +% 1)
        let _e: bool = w.putSlice(&out, b" {\n        ")
        AlSmith.putVar(&w, &out, dst)
        let _f: bool = w.putSlice(&out, b" = ")
        AlSmith.putExpr(&rng, &w, &out)
        let _g: bool = w.putSlice(&out, b" +% wk\n        wk += 1\n    }\n")
    }

    private static fun putBranchStmt(_ rng: inout SplitMix64, _ w: inout CheckedByteWriter, out: inout Span<u8>, dst: u64, isSwitch: bool)
    spec { effects no_alloc, no_recursion } {
        if !isSwitch {
            let _a: bool = w.putSlice(&out, b"    if (")
            AlSmith.putVar(&w, &out, rng.next() & 3)
            let _b: bool = w.putSlice(&out, b" & 1) == 0 {\n        ")
            AlSmith.putVar(&w, &out, dst)
            let _c: bool = w.putSlice(&out, b" = ")
            AlSmith.putExpr(&rng, &w, &out)
            let _d: bool = w.putSlice(&out, b"\n    } else {\n        ")
            AlSmith.putVar(&w, &out, dst)
            let _e: bool = w.putSlice(&out, b" = ")
            AlSmith.putExpr(&rng, &w, &out)
            let _f: bool = w.putSlice(&out, b"\n    }\n")
            return
        }
        let _a: bool = w.putSlice(&out, b"    switch (")
        AlSmith.putVar(&w, &out, rng.next() & 3)
        let _b: bool = w.putSlice(&out, b" & 7) {\n        case 0, 1, 2 { ")
        AlSmith.putVar(&w, &out, dst)
        let _c: bool = w.putSlice(&out, b" = ")
        AlSmith.putExpr(&rng, &w, &out)
        let _d: bool = w.putSlice(&out, b" }\n        case 3, 4, 5 { ")
        AlSmith.putVar(&w, &out, dst)
        let _e: bool = w.putSlice(&out, b" = ")
        AlSmith.putExpr(&rng, &w, &out)
        let _f: bool = w.putSlice(&out, b" }\n        default { ")
        AlSmith.putVar(&w, &out, dst)
        let _g: bool = w.putSlice(&out, b" = ")
        AlSmith.putVar(&w, &out, dst)
        let _h: bool = w.putSlice(&out, b" ^ 0x5A5A }\n    }\n")
    }

    private static fun putStmt(_ rng: inout SplitMix64, _ w: inout CheckedByteWriter, out: inout Span<u8>, emi: bool)
    spec { effects no_alloc, no_recursion } {
        let kind: u64 = rng.next() % 6
        let dst: u64 = rng.next() & 3
        let emiCoin: u64 = rng.next()
        if emi && (emiCoin & 1) == 0 {
            AlSmith.putEmiDeadBlock(emiCoin, &w, &out)
        }
        switch kind {
            case 0 {
                let _i: bool = w.putSlice(&out, b"    ")
                AlSmith.putVar(&w, &out, dst)
                let _e: bool = w.putSlice(&out, b" = ")
                AlSmith.putExpr(&rng, &w, &out)
                let _n: bool = w.putByte(&out, 10)
            }
            case 1 { AlSmith.putBranchStmt(&rng, &w, &out, dst: dst, isSwitch: false) }
            case 2 { AlSmith.putLoopStmt(&rng, &w, &out, dst: dst, isWhile: false) }
            case 3 { AlSmith.putLoopStmt(&rng, &w, &out, dst: dst, isWhile: true) }
            case 4 { AlSmith.putBranchStmt(&rng, &w, &out, dst: dst, isSwitch: true) }
            default {
                let _a: bool = w.putSlice(&out, b"    ")
                AlSmith.putVar(&w, &out, dst)
                let _b: bool = w.putSlice(&out, b" = smithHelper(")
                AlSmith.putVar(&w, &out, rng.next() & 3)
                let _c: bool = w.putSlice(&out, b", ")
                AlSmith.putVar(&w, &out, rng.next() & 3)
                let _d: bool = w.putSlice(&out, b", buf[")
                let _e: bool = w.putU64(&out, rng.next() & 3)
                let _f: bool = w.putSlice(&out, b"])\n")
            }
        }
        let _f0: bool = w.putSlice(&out, b"    h = smithMix(h, ")
        AlSmith.putVar(&w, &out, dst)
        let _f1: bool = w.putSlice(&out, b")\n")
    }

    private static fun emitPreamble(_ w: inout CheckedByteWriter, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion } {
        let _p0: bool = w.putSlice(&out, b"sealed mod al_smith_gen\n\n")
        let _p1: bool = w.putSlice(&out, b"struct SmithPair {\n    var a: i64\n    var b: i64\n}\n\n")
        let _p2: bool = w.putSlice(&out, b"enum SmithTag: u8 {\n    case low = 0\n    case mid = 1\n    case high = 2\n}\n\n")
        let _p3: bool = w.putSlice(&out, b"fun smithMix(_ h: i64, _ v: i64) -> i64 {\n    ((h ^ v) *% 0x100_0000_01B3) +% (v >> 7)\n}\n\n")
        let _p4: bool = w.putSlice(&out, b"fun smithHelper(_ x: i64, _ y: i64, _ z: i64) -> i64 {\n")
        let _p5: bool = w.putSlice(&out, b"    let pair = SmithPair(a: x +% y, b: y ^ z)\n")
        let _p6: bool = w.putSlice(&out, b"    let opt: i64? = (pair.a & 1) == 0 ? (pair.a | 2) : nil\n")
        let _p7: bool = w.putSlice(&out, b"    let chosen: i64 = opt != nil ? (opt ?? 0) : pair.b\n")
        let _p8: bool = w.putSlice(&out, b"    let tag: SmithTag = (chosen & 3) == 0 ? SmithTag.low : ((chosen & 3) == 1 ? SmithTag.mid : SmithTag.high)\n")
        let _p9: bool = w.putSlice(&out, b"    switch tag {\n")
        let _pa: bool = w.putSlice(&out, b"        case SmithTag.low { return chosen +% (z & 0xFF) }\n")
        let _pb: bool = w.putSlice(&out, b"        case SmithTag.mid { return chosen -% (x & 0xFF) }\n")
        let _pc: bool = w.putSlice(&out, b"        case SmithTag.high { return chosen ^ (y +% 19) }\n    }\n    chosen\n}\n\n")
    }

    private static fun emitSeedFn(_ w: inout CheckedByteWriter, out: inout Span<u8>, seed: u64, emi: bool)
    spec { effects no_alloc, no_recursion } {
        var rng = SplitMix64(seed: seed ^ 0x9E37_79B9_7F4A_7C15)
        let _h0: bool = w.putSlice(&out, b"pub fun seed_")
        let _h1: bool = w.putU64(&out, seed)
        let _h2: bool = w.putSlice(&out, b"() -> i64 {\n    var h: i64 = 0x517C_C1B7_2722_0A95\n    var wk: i64 = 0\n")
        for i in 0..4 {
            let initVal: i64 = ((rng.next() & 0x3FFF_FFFF) as i64) -% 0x1FFF_FFFF
            let _v0: bool = w.putSlice(&out, b"    var v")
            let _v1: bool = w.putU64(&out, i as u64)
            let _v2: bool = w.putSlice(&out, b": i64 = ")
            let _v3: bool = w.putI64(&out, initVal)
            let _v4: bool = w.putByte(&out, 10)
        }
        let _b0: bool = w.putSlice(&out, b"    var buf = Span<i64>(stack: 4)\n")
        let _b1: bool = w.putSlice(&out, b"    buf[0] = v0\n    buf[1] = v1\n    buf[2] = v2\n    buf[3] = v3\n")
        let stmtCount = ((rng.next() % 4) +% 4) as usize
        for _ in 0..stmtCount {
            AlSmith.putStmt(&rng, &w, &out, emi: emi)
        }
        let _t0: bool = w.putSlice(&out, b"    h = smithMix(h, v0 +% v1 +% v2 +% v3 +% wk)\n")
        let _t1: bool = w.putSlice(&out, b"    smithMix(h, buf[0] ^ buf[1] ^ buf[2] ^ buf[3])\n}\n\n")
    }

    /// Emits a complete, self-contained `.al` module containing `count` seed functions (`startSeed .. startSeed + count`),
    /// `pub fun batchChecksum() -> i64`, and `pub fun main() -> i32`. Returns bytes written (`0` on buffer overflow).
    pub static fun emitBatch(startSeed: u64, count: usize, emi: bool, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires count >= 1 && count <= 64 } {
        var w = CheckedByteWriter()
        AlSmith.emitPreamble(&w, &out)
        for i in 0..count {
            AlSmith.emitSeedFn(&w, &out, seed: startSeed +% (i as u64), emi: emi)
        }
        let _b0: bool = w.putSlice(&out, b"pub fun batchChecksum() -> i64 {\n    var acc: i64 = 0x243F_6A88_85A3_08D3\n")
        for i in 0..count {
            let _c0: bool = w.putSlice(&out, b"    acc = smithMix(acc, seed_")
            let _c1: bool = w.putU64(&out, startSeed +% (i as u64))
            let _c2: bool = w.putSlice(&out, b"())\n")
        }
        let _b1: bool = w.putSlice(&out, b"    acc\n}\n\n")
        let _m0: bool = w.putSlice(&out, b"pub fun main() -> i32 {\n    let r: i64 = batchChecksum()\n    (r & 0x7F) as i32\n}\n")
        w.isHealthy ? w.len : 0
    }

    private static fun parseU64(_ s: Str) -> u64
    spec { effects unsafe, no_alloc, no_recursion } {
        var v: u64 = 0
        var i: usize = 0
        while i < 20 limit 20 {
            let b: u8 = unsafe { *((s as *u8) + i) }
            if b < '0' || b > '9' { break }
            v = v *% 10 +% ((b -% '0') as u64)
            i += 1
        }
        v
    }

    private static fun strEq(_ a: Str, _ b: Span<u8>) -> bool
    spec { effects unsafe, no_alloc, no_recursion } {
        for i in 0..b.count {
            let c: u8 = unsafe { *((a as *u8) + i) }
            if c != b[i] { return false }
        }
        unsafe { *((a as *u8) + b.count) == 0 }
    }

    /// CLI entrypoint: `al_smith [--seed N] [--count K] [--emi]` -> writes generated `.al` program to stdout.
    pub static fun runCli(argc: i32, _ argv: Str) -> i32
    spec { effects io.stdio, unsafe } {
        var startSeed: u64 = 0
        var count: usize = 1
        var emi = false
        var i: usize = 1
        let n = argc > 0 ? (argc as usize) : 0
        while i < n limit 64 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i) }
            if AlSmith.strEq(arg, b"--emi") {
                emi = true
            } else if AlSmith.strEq(arg, b"--seed") && i +% 1 < n {
                i += 1
                startSeed = AlSmith.parseU64(unsafe { UnsafeRawBuffer.argvAt(argv, i) })
            } else if AlSmith.strEq(arg, b"--count") && i +% 1 < n {
                i += 1
                let parsed: u64 = AlSmith.parseU64(unsafe { UnsafeRawBuffer.argvAt(argv, i) })
                count = parsed >= 1 && parsed <= 64 ? (parsed as usize) : 1
            }
            i += 1
        }
        var buf = Span<u8>.allocate(count: 262_144)
        defer { buf.deallocate() }
        let written: usize = AlSmith.emitBatch(startSeed: startSeed, count: count, emi: emi, &buf)
        if written == 0 { return 2 }
        FDStream.writeAll(fd: StandardFD.stdout, buf[0..written]) ? 0 : 3
    }
}

/// CLI entrypoint for standalone `al-smith` binary.
pub fun main(_ argc: i32, _ argv: Str) -> i32
spec { effects io.stdio, unsafe } {
    AlSmith.runCli(argc: argc, argv)
}

suite "al-smith Deterministic Program Generator & EMI Dead-Branch Injection" {
    test "emitBatch is 100% deterministic and injects guarded dead branches in --emi mode" {
        var b1 = Span<u8>(stack: 16_384)
        var b2 = Span<u8>(stack: 16_384)
        var bEmi = Span<u8>(stack: 16_384)
        let n1: usize = AlSmith.emitBatch(startSeed: 42, count: 4, emi: false, &b1)
        let n2: usize = AlSmith.emitBatch(startSeed: 42, count: 4, emi: false, &b2)
        let nEmi: usize = AlSmith.emitBatch(startSeed: 42, count: 4, emi: true, &bEmi)
        expect(n1 > 500 && n1 == n2 && nEmi > n1)
        var eq = true
        for i in 0..n1 {
            if b1[i] != b2[i] { eq = false }
        }
        expect(eq)
    }
}
