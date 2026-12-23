/// Pure-`al` Interactive REPL Top-Level Program & `test` Runner (`proven mod`).
proven mod compiler.wasm.repl_runner

use compiler.emit.synth_core
use compiler.lexer.lexer
use compiler.parser.cursor
use compiler.wasm.repl_eval
use compiler.wasm.repl_expr
use compiler.wasm.repl_out

/// Indexes top-level `fun` declarations and executes `fun main()`, `test "..."` suites, or bare REPL expressions.
pub struct ReplRunner {
    private static fun findFnBodyOpen(_ src: Span<u8>, _ toks: Span<u64>, from p0: usize, n: usize) -> usize {
        var bOpen: usize = p0
        for bOpen < n && tokenKind(toks[bOpen]) != 33 limit 64 {
            if ReplExpr.tokIs(src, toks, idx: bOpen, n: n, b"spec") && bOpen +% 1 < n && tokenKind(toks[bOpen +% 1]) == 33 {
                bOpen = ReplExpr.findMatching(toks, openIdx: bOpen +% 1, n: n, openK: 33, closeK: 34) +% 1
            } else {
                bOpen +%= 1
            }
        }
        bOpen
    }

    private static fun indexFns(_ src: Span<u8>, _ toks: Span<u64>, n: usize, fns: inout Span<u32>, st: inout Span<i64>) {
        var i: usize = 0
        var depth: u32 = 0
        for i < n limit 16_384 {
            let k: u8 = tokenKind(toks[i])
            if k == 33 {
                depth +%= 1
            } else if k == 34 && depth > 0 {
                depth -%= 1
            } else if depth == 0 && ReplExpr.tokIs(src, toks, idx: i, n: n, b"fun") && i +% 2 < n && tokenKind(toks[i +% 2]) == 35 {
                let pClose: usize = ReplExpr.findMatching(toks, openIdx: i +% 2, n: n, openK: 35, closeK: 36)
                let bOpen: usize = ReplRunner.findFnBodyOpen(src, toks, from: pClose +% 1, n: n)
                let bClose: usize = bOpen < n ? ReplExpr.findMatching(toks, openIdx: bOpen, n: n, openK: 33, closeK: 34) : n
                let cnt = st[3] as usize
                if bClose < n && cnt *% 6 +% 6 <= fns.count {
                    let nameTok: u64 = toks[i +% 1]
                    let b: usize = cnt *% 6
                    fns[b] = tokenOffset(nameTok) as u32
                    fns[b +% 1] = tokenLength(nameTok) as u32
                    fns[b +% 2] = (i +% 3) as u32
                    fns[b +% 3] = pClose as u32
                    fns[b +% 4] = bOpen as u32
                    fns[b +% 5] = bClose as u32
                    st[3] = (cnt +% 1) as i64
                }
                i = bClose
            }
            i +%= 1
        }
    }

    private static fun runTests(
        _ src: Span<u8>, _ toks: Span<u64>, n: usize, _ fns: Span<u32>,
        env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>
    ) -> u32 {
        var i: usize = 0
        var depth: u32 = 0
        var ran: u32 = 0
        for i < n limit 16_384 {
            let k: u8 = tokenKind(toks[i])
            if k == 33 {
                depth +%= 1
            } else if k == 34 && depth > 0 {
                depth -%= 1
            } else if depth == 0 && ReplExpr.tokIs(src, toks, idx: i, n: n, b"test") && i +% 2 < n && tokenKind(toks[i +% 2]) == 33 {
                let bClose: usize = ReplExpr.findMatching(toks, openIdx: i +% 2, n: n, openK: 33, closeK: 34)
                st[5] = 0
                st[6] = 0
                let _ = ReplEval.execBlock(src, toks, fns, openIdx: i +% 2, closeIdx: bClose, &env, &st, &out, &cur)
                if st[5] == 0 {
                    st[8] +%= 1
                    ReplOut.putBytes(b"[PASS] test #", &out, &cur)
                } else {
                    st[9] +%= 1
                    ReplOut.putBytes(b"[FAIL] test #", &out, &cur)
                }
                ReplOut.putU64(ran as u64, &out, &cur)
                ReplOut.putByte(10, &out, &cur)
                ran +%= 1
                i = bClose
            }
            i +%= 1
        }
        ran
    }

    private static fun runMainIfPresent(
        _ src: Span<u8>, _ toks: Span<u64>, _ fns: Span<u32>,
        env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>
    ) -> bool {
        for fi in 0..(st[3] as usize) {
            let b: usize = fi *% 6
            let fLo = fns[b] as usize
            let fHi: usize = fLo +% (fns[b +% 1] as usize)
            if SynthCore.eqWord(src, lo: fLo, hi: fHi, b"main") {
                var noArgs = Span<i64>(stack: 1)
                let _ = ReplEval.invokeFn(src, toks, fns, fnSlot: fi, noArgs, argc: 0, &env, &st, &out, &cur)
                return true
            }
        }
        false
    }

    private static fun runBareRepl(
        _ src: Span<u8>, _ toks: Span<u64>, n: usize, _ fns: Span<u32>,
        env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>
    ) {
        st[0] = 0
        var last: i64 = 0
        for (st[0] as usize) < n && st[5] == 0 && st[6] == 0 limit 4096 {
            if tokenKind(toks[st[0] as usize]) == 0 {
                break
            }
            let before: i64 = st[0]
            last = ReplEval.execStmt(src, toks, fns, &env, &st, &out, &cur)
            if st[0] == before {
                st[0] +%= 1
            }
        }
        if st[5] == 0 && cur[0] == 0 {
            ReplOut.putBytes(b"=> ", &out, &cur)
            ReplOut.putI64(last, &out, &cur)
            ReplOut.putByte(10, &out, &cur)
        }
    }

    /// Runs `src` (`fun main()`, `test "..."`, or bare top-level REPL expressions), writing UTF-8 output to `out[0..cur[0]]`.
    pub static fun runSource(_ src: Span<u8>, out: inout Span<u8>, cur: inout Span<usize>) -> u32 {
        var toks = Span<u64>(heap: 8192)
        var scratch = Span<u8>(heap: 8192)
        let n: usize = al_lex_tokenize(src, &toks, &scratch)
        if n == 0 {
            ReplOut.putBytes(b"al-repl: empty input\n", &out, &cur)
            return 0
        }
        var fns = Span<u32>(stack: 384)
        var env = Span<i64>(stack: 768)
        var st = Span<i64>(stack: 12)
        st[1] = n as i64
        st[4] = 100_000
        ReplRunner.indexFns(src, toks, n: n, &fns, &st)
        let ranMain: bool = ReplRunner.runMainIfPresent(src, toks, fns, &env, &st, &out, &cur)
        let tRan: u32 = ReplRunner.runTests(src, toks, n: n, fns, &env, &st, &out, &cur)
        if tRan > 0 {
            ReplOut.putBytes(b"al-repl-tests: ", &out, &cur)
            ReplOut.putU64(st[8] as u64, &out, &cur)
            ReplOut.putByte(47, &out, &cur)
            ReplOut.putU64(tRan as u64, &out, &cur)
            ReplOut.putByte(10, &out, &cur)
            return st[9] > 0 ? 1 : 0
        }
        if !ranMain {
            ReplRunner.runBareRepl(src, toks, n: n, fns, &env, &st, &out, &cur)
        }
        if st[5] == 2 {
            ReplOut.putBytes(b"al-repl: runtime error (division by zero)\n", &out, &cur)
        } else if st[5] == 3 {
            ReplOut.putBytes(b"al-repl: execution step limit reached (100000)\n", &out, &cur)
        }
        st[5] as u32
    }
}

test "ReplRunner executes recursive functions, loops, IO.println interpolation, tests & bare REPL expressions" {
    var out = Span<u8>(stack: 512)
    var cur = Span<usize>(stack: 1)
    let code: Span<u8> = b"fun fact(_ n: i64) -> i64 { if n <= 1 { return 1 } return n * fact(n - 1) }\ntest \"fact\" { let r = fact(5)\n expect(r == 120)\n IO.println(\"fact(5)=\\(r)\") }\n"
    let rc: u32 = ReplRunner.runSource(code, &out, &cur)
    expect(rc == 0 && cur[0] > 10)
    var cur2 = Span<usize>(stack: 1)
    let rc2: u32 = ReplRunner.runSource(b"let x = 21\nx * 2", &out, &cur2)
    expect(rc2 == 0 && out[0] == '=' && out[1] == '>' && out[3] == '4' && out[4] == '2')
}
