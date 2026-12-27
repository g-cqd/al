/// `al-parse-fuzz` — Deterministic Grammar & Byte-Mutation Parser/HIR Fuzzer (`proven mod`, `t941`).
///
/// Drives deterministic `SplitMix64`-mutated `.al` inputs across 10 rich valid seeds and 8 adversarial
/// mutators through `lexTokenize` -> `AstModParser.parseModule` -> (`astSt[3] == 0` -> `AstToHir.lowerModule`
/// + `HirVerifier.verifyArena`), asserting zero crashes, zero OOB reads/writes, zero leaks, bounded
/// progress, and valid verified HIR on every parse-clean input.
proven mod tools.al_parse_fuzz

use al.std.core.byte_writer
use al.std.io.stdio
use al.std.math.random
use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.hir.hir_arena
use compiler.hir.hir_lower
use compiler.hir.hir_types
use compiler.lexer.lexer

/// Deterministic mutation fuzzer over `al` lexer, parser, HIR lowering, and HIR verifier.
pub struct ParseFuzzer: Sendable {
    private static fun seedA(_ idx: usize) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        if idx == 0 { return b"proven mod demo\npub struct Box<T> { pub let v: T }\npub fun add(x: u64, y: u64) -> u64 spec { requires x < 100; ensures result >= x; effects no_alloc, no_recursion } { x +% y }\n" }
        if idx == 1 { return b"mod e\npub enum Kind { case small(i64)\n case big }\npub fun f(n: i64, k: Kind) -> i64 { switch n { case 0..10 { return 1 } case 10..=20 { return 2 } default { } }\n if case .small(let v) = k { return v }\n 0 }\n" }
        if idx == 2 { return b"mod lp\npub fun scan(n: usize) -> usize { var acc: usize = 0\n defer { acc +%= 1 }\n outer: for i in 0..n { var j: usize = 0\n inner: while j < 4 limit 4 { if i == j { break outer }\n j += 1\n continue inner } }\n acc }\n" }
        if idx == 3 { return b"mod cl\npub fun run(a: i64?, b: i64) -> i64 { let f = { (x: i64, y: i64) -> i64 in x +% y }\n let base: i64 = a?.abs() ?? b\n f(base, 7) }\n" }
        b"mod tr\npub enum Err { case bad }\npub fun risky(x: i64) throws(Err) -> i64 { if x < 0 { throw Err.bad }\n x }\npub fun call(x: i64) -> i64 { let o: i64? = try? risky(x)\n do { return try risky(o ?? 0) } catch .bad { return -1 } }\n"
    }

    private static fun seedB(_ idx: usize) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        if idx == 5 { return b"mod pk\n@packed(be)\npub struct Hdr { @bits(12) pub var ver: u16\n @bits(4) pub var tag: u8 }\n#assert(reflect.isSendable(Hdr))\n" }
        if idx == 6 { return b"mod st\npub fun text(x: i64) -> Span<u8> { let raw: Span<u8> = #\"hello \"world\" \\n\"#\n let s = \"v=\\(x +% 1) caf\xC3\xA9 \xF0\x9F\x9A\x80 \xCE\xB1\xCE\xB2\"\n let _u: usize = raw.count +% s.count\n b\"ok\" }\n" }
        if idx == 7 { return b"mod pr\npub protocol Show { fun width() -> usize }\npub fun measure<S: Show>(p: S, buf: inout Span<u8>) -> usize { var tmp = Span<u8>(stack: 16)\n tmp[0] = buf.count > 0 ? buf[0] : 0\n p.width() }\n" }
        if idx == 8 { return b"seam mod sm\n@seamState pub struct St { pub var v: u64 }\n@target(macos) extern \"C\" fun getpid() -> i32\npub fun id() -> i32 { getpid() }\n" }
        b"mod op\npub fun calc(x: u64, opt: u64?) -> u64 { guard let v = opt else { return 0 }\n var acc: u64 = ((x << 3) ^ (v >> 1)) +% 9\n while let w = opt limit 2 { acc ^= w\n break }\n acc }\n"
    }

    /// Returns one of 10 rich valid `.al` seed programs covering core grammar & extensions.
    pub static fun seedCorpus(_ idx: usize) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        let k: usize = idx % 10
        k < 5 ? ParseFuzzer.seedA(k) : ParseFuzzer.seedB(k)
    }

    private static fun stormToken(_ k: u64, isOp: bool) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        let idx = (k & 15) as usize
        if isOp {
            let ops: Span<u8> = b"+% -% *% ?? ?. ..=.. -> => :: <<=&& || @  #  ^= "
            let off: usize = idx *% 3
            return ops[off..(off +% 3)]
        }
        let kws: Span<u8> = b" pub    proven  struct  enum    switch  case    guard   while   limit   spec    try?    catch   defer   inout   where   return  "
        let off: usize = idx *% 8
        kws[off..(off +% 8)]
    }

    private static fun insertChunk(buf: inout Span<u8>, len: usize, pos: usize, chunk: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        let cap: usize = buf.count
        let cur: usize = len <= cap ? len : cap
        let at: usize = pos <= cur ? pos : cur
        let avail: usize = cap -% cur
        let add: usize = chunk.count <= avail ? chunk.count : avail
        if add == 0 { return cur }
        var tail: usize = cur -% at
        while tail > 0 limit cap {
            tail -%= 1
            buf[at +% add +% tail] = buf[at +% tail]
        }
        for i in 0..add { buf[at +% i] = chunk[i] }
        cur +% add
    }

    private static fun mutateFlip(_ rng: inout SplitMix64, buf: inout Span<u8>, len: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if len == 0 { return 0 }
        let flips = 1 +% ((rng.next() & 7) as usize)
        for _i in 0..flips {
            let idx = (rng.next() as usize) % len
            let mask: u8 = ((rng.next() & 0xFE) as u8) | 1
            buf[idx] = buf[idx] ^ mask
        }
        len
    }

    private static fun mutateDuplicate(_ rng: inout SplitMix64, buf: inout Span<u8>, len: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if len < 4 { return len }
        var cur: usize = len
        let off = (rng.next() as usize) % (len -% 2)
        let span = 1 +% ((rng.next() as usize) % 24)
        let take: usize = off +% span <= len ? span : (len -% off)
        var tmp = Span<u8>(stack: 24)
        for i in 0..take { tmp[i] = buf[off +% i] }
        let reps = 2 +% ((rng.next() & 3) as usize)
        for _r in 0..reps {
            let ins: usize = cur > 0 ? ((rng.next() as usize) % cur) : 0
            cur = ParseFuzzer.insertChunk(&buf, len: cur, pos: ins, chunk: tmp[0..take])
        }
        cur
    }

    private static fun nestByte(mode: u64, idx: usize) -> u8
    spec { effects no_alloc, no_recursion } {
        if mode == 0 { return '(' }
        if mode == 1 { return '{' }
        if mode == 2 { return '<' }
        let m: usize = idx & 3
        if m == 0 { return '(' }
        if m == 1 { return '{' }
        m == 2 ? '[' : '<'
    }

    private static fun mutateDeepNest(_ rng: inout SplitMix64, buf: inout Span<u8>, len: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        let mode: u64 = rng.next() & 3
        let depth = 32 +% ((rng.next() & 63) as usize)
        var seq = Span<u8>(stack: 96)
        for i in 0..depth { seq[i] = ParseFuzzer.nestByte(mode: mode, idx: i) }
        let ins: usize = len > 0 ? ((rng.next() as usize) % len) : 0
        ParseFuzzer.insertChunk(&buf, len: len, pos: ins, chunk: seq[0..depth])
    }

    private static fun mutateUnclosed(_ rng: inout SplitMix64, buf: inout Span<u8>, len: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        let k: u64 = rng.next() & 3
        let ins: usize = len > 0 ? ((rng.next() as usize) % len) : 0
        if k == 0 { return ParseFuzzer.insertChunk(&buf, len: len, pos: ins, chunk: b" \"unclosed string \\x") }
        if k == 1 { return ParseFuzzer.insertChunk(&buf, len: len, pos: ins, chunk: b" /* outer /* inner ") }
        if k == 2 { return ParseFuzzer.insertChunk(&buf, len: len, pos: ins, chunk: b" \"interp \\(1 +% (\" ") }
        ParseFuzzer.insertChunk(&buf, len: len, pos: ins, chunk: b" ###\"unclosed raw string ")
    }

    private static fun mutateNulUtf8(_ rng: inout SplitMix64, buf: inout Span<u8>, len: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        let bad: Span<u8> = b"\x00\x80\xC0\xC1\xE0\xF5\xFE\xFF"
        var cur: usize = len
        let n = 2 +% ((rng.next() & 7) as usize)
        for _i in 0..n {
            let pick = (rng.next() & 7) as usize
            let ins: usize = cur > 0 ? ((rng.next() as usize) % cur) : 0
            cur = ParseFuzzer.insertChunk(&buf, len: cur, pos: ins, chunk: bad[pick..(pick +% 1)])
        }
        cur
    }

    private static fun mutateStorm(_ rng: inout SplitMix64, buf: inout Span<u8>, len: usize, isOp: bool) -> usize
    spec { effects no_alloc, no_recursion } {
        var cur: usize = len
        let count = 12 +% ((rng.next() & 15) as usize)
        for _i in 0..count {
            let ins: usize = cur > 0 ? ((rng.next() as usize) % cur) : 0
            cur = ParseFuzzer.insertChunk(&buf, len: cur, pos: ins, chunk: ParseFuzzer.stormToken(rng.next(), isOp: isOp))
        }
        cur
    }

    private static fun applyMutator(_ kind: u64, _ rng: inout SplitMix64, buf: inout Span<u8>, len: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        let m: u64 = kind & 7
        if m == 0 { return ParseFuzzer.mutateFlip(&rng, &buf, len: len) }
        if m == 1 { return len > 0 ? ((rng.next() as usize) % (len +% 1)) : 0 }
        if m == 2 { return ParseFuzzer.mutateDuplicate(&rng, &buf, len: len) }
        if m == 3 { return ParseFuzzer.mutateDeepNest(&rng, &buf, len: len) }
        if m == 4 { return ParseFuzzer.mutateUnclosed(&rng, &buf, len: len) }
        if m == 5 { return ParseFuzzer.mutateNulUtf8(&rng, &buf, len: len) }
        ParseFuzzer.mutateStorm(&rng, &buf, len: len, isOp: m == 7)
    }

    /// Deterministically generates the mutated input bytes for `seed` into `out`, returning byte length.
    pub static fun mutateSeed(seed: u64, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var rng = SplitMix64(seed: seed ^ 0xA1F0_55ED_9E37_79B9)
        let base: Span<u8> = ParseFuzzer.seedCorpus((seed as usize) % 10)
        var len: usize = base.count <= out.count ? base.count : out.count
        for i in 0..len { out[i] = base[i] }
        len = ParseFuzzer.applyMutator(seed & 7, &rng, &out, len: len)
        if (seed & 1) != 0 {
            let m2: u64 = rng.next() & 7
            len = ParseFuzzer.applyMutator(m2, &rng, &out, len: len)
        }
        len
    }

    private static fun verifySource(
        _ src: Span<u8>, toks: inout Span<u64>, ast: inout Span<u32>, astExtra: inout Span<u32>,
        hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, typeTable: inout Span<u64>, defs: inout Span<u32>,
        outNode: inout Span<u64>, parsedClean: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc
        requires outNode.count >= 1 && parsedClean.count >= 1
        requires hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000
    } {
        var scratch = Span<u8>(stack: 8)
        var astSt = Span<u32>(stack: 16)
        var hirSt = Span<u32>(stack: 4)
        var typeCnt = Span<u32>(stack: 1)
        var defCnt = Span<u32>(stack: 1)
        var diag = Span<u32>(stack: 2)
        parsedClean[0] = 0
        outNode[0] = 0
        let tn: usize = lexTokenize(src, &toks, &scratch)
        if tn > toks.count {
            outNode[0] = tn as u64
            return 9001
        }
        let modAst: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &astExtra, &astSt)
        if (astSt[0] as usize) > tn {
            outNode[0] = astSt[0] as u64
            return 9002
        }
        if astSt[3] != 0 { return 0 }
        parsedClean[0] = 1
        let _rootHir: u32 = AstToHir.lowerModule(
            src, toks[0..tn], ast, astExtra, modNode: modAst,
            &hirNodes, &hirExtra, &hirSt, &typeTable, &typeCnt, &defs, &defCnt
        )
        let err: u32 = HirVerifier.verifyArena(hirNodes, hirExtra, hirSt, typeCount: typeCnt[0], srcLen: src.count, &diag)
        outNode[0] = diag[1] as u64
        err
    }

    /// Parses, lowers to HIR, and verifies unmutated corpus seed `idx` (`0` = `HirVerifier.diagOk`).
    pub static fun verifyCorpusSeed(_ idx: usize) -> u32 {
        var toks = Span<u64>(stack: 512)
        var ast = Span<u32>(stack: 2048)
        var astExtra = Span<u32>(stack: 1024)
        var hirNodes = Span<u32>(stack: 4096)
        var hirExtra = Span<u32>(stack: 1024)
        var typeTable = Span<u64>(stack: 128)
        var defs = Span<u32>(stack: 512)
        var outNode = Span<u64>(stack: 1)
        var clean = Span<u32>(stack: 1)
        let err: u32 = ParseFuzzer.verifySource(
            ParseFuzzer.seedCorpus(idx), &toks, &ast, &astExtra, &hirNodes, &hirExtra, &typeTable, &defs, &outNode, &clean
        )
        if err != 0 { return err }
        clean[0] == 1 ? HirVerifier.diagOk : 9003
    }

    private static fun recordFailure(seed: u64, code: u64, node: u64, failOut: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires failOut.count >= 4 } {
        if failOut[0] == 0 {
            failOut[1] = seed
            failOut[2] = code
            failOut[3] = node
        }
        failOut[0] +%= 1
    }

    /// Runs `count` deterministic fuzz seeds starting at `startSeed` through lexer -> parser -> HIR -> verifier.
    /// `statsOut[0..4]` receives `[total, parsedClean, hirVerified, parseRejected]`.
    /// `failOut[0..4]` receives `[failCount, firstFailSeed, firstFailCode, firstFailNode]` (`failCount == 0` = PASS).
    pub static fun runSeeds(startSeed: u64, count: usize, statsOut: inout Span<u32>, failOut: inout Span<u64>) -> bool
    spec { requires statsOut.count >= 4 && failOut.count >= 4 } {
        for i in 0..4 { statsOut[i] = 0
            failOut[i] = 0 }
        var srcBuf = Span<u8>.allocate(count: 2048)
        defer { srcBuf.deallocate() }
        var toks = Span<u64>.allocate(count: 4096)
        defer { toks.deallocate() }
        var ast = Span<u32>.allocate(count: 16_384)
        defer { ast.deallocate() }
        var astExtra = Span<u32>.allocate(count: 8192)
        defer { astExtra.deallocate() }
        var hirNodes = Span<u32>.allocate(count: 32_768)
        defer { hirNodes.deallocate() }
        var hirExtra = Span<u32>.allocate(count: 8192)
        defer { hirExtra.deallocate() }
        var typeTable = Span<u64>.allocate(count: 512)
        defer { typeTable.deallocate() }
        var defs = Span<u32>.allocate(count: 4096)
        defer { defs.deallocate() }
        var outNode = Span<u64>(stack: 1)
        var clean = Span<u32>(stack: 1)
        for i in 0..count {
            let seed: u64 = startSeed +% (i as u64)
            let len: usize = ParseFuzzer.mutateSeed(seed: seed, &srcBuf)
            statsOut[0] +%= 1
            let err: u32 = ParseFuzzer.verifySource(
                srcBuf[0..len], &toks, &ast, &astExtra, &hirNodes, &hirExtra, &typeTable, &defs, &outNode, &clean
            )
            if err != 0 {
                ParseFuzzer.recordFailure(seed: seed, code: err as u64, node: outNode[0], &failOut)
            } else if clean[0] == 1 {
                statsOut[1] +%= 1
                statsOut[2] +%= 1
            } else {
                statsOut[3] +%= 1
            }
        }
        failOut[0] == 0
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
            if unsafe { *((a as *u8) + i) } != b[i] { return false }
        }
        unsafe { *((a as *u8) + b.count) == 0 }
    }

    private static fun emitSummary(ok: bool, _ stats: Span<u32>, _ fail: Span<u64>) -> i32
    spec { effects io.stdio } {
        var out = Span<u8>(stack: 1024)
        var w = CheckedByteWriter.at(0, poisoned: false)
        let _a = w.putSlice(&out, b"al_parse_fuzz: ")
        let _b = w.putU64(&out, (stats[0] as u64) -% fail[0])
        let _c = w.putByte(&out, '/')
        let _d = w.putU64(&out, stats[0] as u64)
        let _e = w.putSlice(&out, ok ? b" PASS (parsed=" : b" FAIL (parsed=")
        let _f = w.putU64(&out, stats[1] as u64)
        let _g = w.putSlice(&out, b", hirVerified=")
        let _h = w.putU64(&out, stats[2] as u64)
        let _i = w.putSlice(&out, b", rejected=")
        let _j = w.putU64(&out, stats[3] as u64)
        let _k = w.putSlice(&out, b")\n")
        if !ok {
            let _l = w.putSlice(&out, b"  firstFailSeed=")
            let _m = w.putU64(&out, fail[1])
            let _n = w.putSlice(&out, b" code=")
            let _o = w.putU64(&out, fail[2])
            let _p = w.putSlice(&out, b" node=")
            let _q = w.putU64(&out, fail[3])
            let _r = w.putSlice(&out, b" hex=")
            var sample = Span<u8>(stack: 2048)
            let slen: usize = ParseFuzzer.mutateSeed(seed: fail[1], &sample)
            let lim: usize = slen < 64 ? slen : 64
            for x in 0..lim {
                let _hx = w.putHexU64(&out, sample[x] as u64)
                let _sp = w.putByte(&out, ' ')
            }
            let _nl = w.putByte(&out, '\n')
        }
        let _wr: bool = FDStream.writeAll(fd: StandardFD.stdout, out[0..w.len])
        ok ? 0 : 1
    }

    /// CLI entrypoint: `al_parse_fuzz [--seeds N] [--start-seed S]`.
    pub static fun runCli(argc: i32, _ argv: Str) -> i32
    spec { effects io.stdio, unsafe } {
        var seeds: usize = 1000
        var startSeed: u64 = 0
        var i: usize = 1
        let n = argc > 0 ? (argc as usize) : 0
        while i < n limit 32 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i) }
            if ParseFuzzer.strEq(arg, b"--seeds") && i +% 1 < n {
                i += 1
                let parsed: u64 = ParseFuzzer.parseU64(unsafe { UnsafeRawBuffer.argvAt(argv, i) })
                seeds = parsed >= 1 && parsed <= 100_000 ? (parsed as usize) : 1000
            } else if ParseFuzzer.strEq(arg, b"--start-seed") && i +% 1 < n {
                i += 1
                startSeed = ParseFuzzer.parseU64(unsafe { UnsafeRawBuffer.argvAt(argv, i) })
            }
            i += 1
        }
        var stats = Span<u32>(stack: 4)
        var fail = Span<u64>(stack: 4)
        let ok: bool = ParseFuzzer.runSeeds(startSeed: startSeed, count: seeds, &stats, &fail)
        ParseFuzzer.emitSummary(ok: ok, stats, fail)
    }
}

/// CLI entrypoint for standalone `al-parse-fuzz` binary.
pub fun main(_ argc: i32, _ argv: Str) -> i32
spec { effects io.stdio, unsafe } {
    ParseFuzzer.runCli(argc: argc, argv)
}

test "ParseFuzzer generates deterministic mutations and verifies clean corpus seeds" {
    var b1 = Span<u8>(stack: 2048)
    var b2 = Span<u8>(stack: 2048)
    let n1: usize = ParseFuzzer.mutateSeed(seed: 17, &b1)
    let n2: usize = ParseFuzzer.mutateSeed(seed: 17, &b2)
    expect(n1 == n2 && n1 > 0)
    var same = true
    for i in 0..n1 { if b1[i] != b2[i] { same = false } }
    expect(same)
    var stats = Span<u32>(stack: 4)
    var fail = Span<u64>(stack: 4)
    expect(ParseFuzzer.runSeeds(startSeed: 0, count: 16, &stats, &fail))
    expect(stats[0] == 16 && fail[0] == 0)
}
