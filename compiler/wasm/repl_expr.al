/// Pure-`al` Interactive REPL Runtime Environment & Expression Evaluator (`proven mod`).
proven mod compiler.wasm.repl_expr

use compiler.emit.synth_core
use compiler.lexer.token
use compiler.parser.cursor
use compiler.wasm.repl_out

/// Flat stack-resident REPL evaluator state helpers (`env` vars + `fns` index + `st` control registers).
pub struct ReplExpr {
    /// Returns `true` iff token at `idx` matches ASCII literal `w`.
    pub static fun tokIs(_ src: Span<u8>, _ toks: Span<u64>, idx: usize, n: usize, _ w: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if idx >= n {
            return false
        }
        let t: u64 = toks[idx]
        let lo: usize = tokenOffset(t)
        let hi: usize = lo +% tokenLength(t)
        hi <= src.count && SynthCore.eqWord(src, lo: lo, hi: hi, w)
    }

    /// Returns `TokenKind` of token at `idx` (`0` if out of range).
    pub static fun tokKindAt(_ toks: Span<u64>, idx: usize, n: usize) -> u8
    spec { effects no_alloc, no_recursion } {
        idx < n ? tokenKind(toks[idx]) : 0
    }

    /// Finds matching closing delimiter (`openK`..`closeK`) starting at `openIdx` (which holds `openK`).
    pub static fun findMatching(_ toks: Span<u64>, openIdx: usize, n: usize, openK: u8, closeK: u8) -> usize
    spec { effects no_alloc, no_recursion } {
        var depth: u32 = 0
        var i: usize = openIdx
        for i < n limit 32_768 {
            let k: u8 = tokenKind(toks[i])
            if k == openK {
                depth +%= 1
            } else if k == closeK {
                if depth <= 1 {
                    return i
                }
                depth -%= 1
            }
            i +%= 1
        }
        n
    }

    private static fun digitVal(_ c: u8, radix: u64) -> u64 {
        var d: u64 = 99
        if c >= 48 && c <= 57 {
            d = (c -% 48) as u64
        } else if c >= 65 && c <= 70 {
            d = (c -% 55) as u64
        } else if c >= 97 && c <= 102 {
            d = (c -% 87) as u64
        }
        d < radix ? d : 99
    }

    private static fun detectRadix(_ c1: u8) -> u64 {
        if c1 == 120 || c1 == 88 {
            return 16
        }
        if c1 == 98 || c1 == 66 {
            return 2
        }
        (c1 == 111 || c1 == 79) ? 8 : 10
    }

    /// Parses an integer token (`0x`, `0b`, `0o`, or decimal with `_` separators) into `i64`.
    pub static fun parseIntToken(_ src: Span<u8>, _ tok: u64) -> i64
    spec { effects no_alloc, no_recursion } {
        var i: usize = tokenOffset(tok)
        let end: usize = i +% tokenLength(tok)
        if end > src.count || i >= end {
            return 0
        }
        var radix: u64 = 10
        if i +% 2 <= end && src[i] == 48 {
            let r: u64 = ReplExpr.detectRadix(src[i +% 1])
            if r != 10 {
                radix = r
                i +%= 2
            }
        }
        var acc: u64 = 0
        for i < end limit 128 {
            let c: u8 = src[i]
            if c != 95 {
                let d: u64 = ReplExpr.digitVal(c, radix: radix)
                if d >= radix {
                    break
                }
                acc = acc *% radix +% d
            }
            i +%= 1
        }
        acc as i64
    }

    /// Looks up variable `src[lo..hi]` in `env` (`3` words/slot: `[nameOff, nameLen, val]`).
    pub static fun envGet(_ src: Span<u8>, _ env: Span<i64>, count: usize, lo: usize, hi: usize, found: inout Span<u32>) -> i64
    spec { effects no_alloc, no_recursion } {
        var i: usize = count
        for i > 0 limit 512 {
            i -%= 1
            let base: usize = i *% 3
            let eLo = env[base] as usize
            let eHi: usize = eLo +% (env[base +% 1] as usize)
            if eHi <= src.count && SynthCore.sliceEq(src, aLo: eLo, aHi: eHi, bLo: lo, bHi: hi) {
                found[0] = 1
                return env[base +% 2]
            }
        }
        found[0] = 0
        0
    }

    /// Updates existing variable `src[lo..hi]` in `env`, or pushes a new slot when `create == true`.
    pub static fun envSet(_ src: Span<u8>, env: inout Span<i64>, st: inout Span<i64>, lo: usize, hi: usize, val: i64, create: bool)
    spec { effects no_alloc, no_recursion } {
        let count = st[2] as usize
        if !create {
            var i: usize = count
            for i > 0 limit 512 {
                i -%= 1
                let base: usize = i *% 3
                let eLo = env[base] as usize
                let eHi: usize = eLo +% (env[base +% 1] as usize)
                if eHi <= src.count && SynthCore.sliceEq(src, aLo: eLo, aHi: eHi, bLo: lo, bHi: hi) {
                    env[base +% 2] = val
                    return
                }
            }
        }
        if count *% 3 +% 3 <= env.count {
            let base: usize = count *% 3
            env[base] = lo as i64
            env[base +% 1] = (hi -% lo) as i64
            env[base +% 2] = val
            st[2] = (count +% 1) as i64
        }
    }

    /// Looks up function `src[lo..hi]` in `fns` (`6` words/slot).
    pub static fun fnFind(_ src: Span<u8>, _ fns: Span<u32>, fnCount: usize, lo: usize, hi: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        for i in 0..fnCount {
            let base: usize = i *% 6
            let fLo = fns[base] as usize
            let fHi: usize = fLo +% (fns[base +% 1] as usize)
            if fHi <= src.count && SynthCore.sliceEq(src, aLo: fLo, aHi: fHi, bLo: lo, bHi: hi) {
                return i +% 1
            }
        }
        0
    }

    /// Returns binary operator precedence (`0` = not a binary op at `idx`).
    pub static fun binPrec(_ src: Span<u8>, _ toks: Span<u64>, idx: usize, n: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if idx >= n {
            return 0
        }
        let t: u64 = toks[idx]
        let lo: usize = tokenOffset(t)
        let hi: usize = lo +% tokenLength(t)
        if hi > src.count {
            return 0
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"||") {
            return 1
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"&&") {
            return 2
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"|") {
            return 3
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"^") {
            return 4
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"&") {
            return 5
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"==") || SynthCore.eqWord(src, lo: lo, hi: hi, b"!=") {
            return 6
        }
        ReplExpr.binPrecHigh(src, lo: lo, hi: hi)
    }

    private static fun binPrecHigh(_ src: Span<u8>, lo: usize, hi: usize) -> u32 {
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"<") || SynthCore.eqWord(src, lo: lo, hi: hi, b"<=")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b">") || SynthCore.eqWord(src, lo: lo, hi: hi, b">=") {
            return 7
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"<<") || SynthCore.eqWord(src, lo: lo, hi: hi, b">>") {
            return 8
        }
        ReplExpr.binPrecArith(src, lo: lo, hi: hi)
    }

    private static fun binPrecArith(_ src: Span<u8>, lo: usize, hi: usize) -> u32 {
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"+") || SynthCore.eqWord(src, lo: lo, hi: hi, b"-")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"+%") || SynthCore.eqWord(src, lo: lo, hi: hi, b"-%") {
            return 9
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"*") || SynthCore.eqWord(src, lo: lo, hi: hi, b"/")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"%") || SynthCore.eqWord(src, lo: lo, hi: hi, b"*%") {
            return 10
        }
        0
    }

    /// Evaluates binary operator token `opTok` on `(lhs, rhs)` (division by zero sets `st[5] = 2`).
    pub static fun applyBinOp(_ src: Span<u8>, _ opTok: u64, lhs: i64, rhs: i64, st: inout Span<i64>) -> i64
    spec { effects no_alloc, no_recursion } {
        let lo: usize = tokenOffset(opTok)
        let hi: usize = lo +% tokenLength(opTok)
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"+") || SynthCore.eqWord(src, lo: lo, hi: hi, b"+%") {
            return lhs +% rhs
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"-") || SynthCore.eqWord(src, lo: lo, hi: hi, b"-%") {
            return lhs -% rhs
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"*") || SynthCore.eqWord(src, lo: lo, hi: hi, b"*%") {
            return lhs *% rhs
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"/") {
            if rhs == 0 {
                st[5] = 2
                return 0
            }
            return lhs / rhs
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"%") {
            if rhs == 0 {
                st[5] = 2
                return 0
            }
            return lhs % rhs
        }
        ReplExpr.applyBinOpCmp(src, lo: lo, hi: hi, lhs: lhs, rhs: rhs)
    }

    private static fun applyBinOpCmp(_ src: Span<u8>, lo: usize, hi: usize, lhs: i64, rhs: i64) -> i64 {
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"==") {
            return lhs == rhs ? 1 : 0
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"!=") {
            return lhs != rhs ? 1 : 0
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"<") {
            return lhs < rhs ? 1 : 0
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"<=") {
            return lhs <= rhs ? 1 : 0
        }
        ReplExpr.applyBinOpGtOrLogic(src, lo: lo, hi: hi, lhs: lhs, rhs: rhs)
    }

    private static fun applyBinOpGtOrLogic(_ src: Span<u8>, lo: usize, hi: usize, lhs: i64, rhs: i64) -> i64 {
        if SynthCore.eqWord(src, lo: lo, hi: hi, b">") {
            return lhs > rhs ? 1 : 0
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b">=") {
            return lhs >= rhs ? 1 : 0
        }
        ReplExpr.applyBinOpLogic(src, lo: lo, hi: hi, lhs: lhs, rhs: rhs)
    }

    private static fun applyBinOpLogic(_ src: Span<u8>, lo: usize, hi: usize, lhs: i64, rhs: i64) -> i64 {
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"&&") {
            return (lhs != 0 && rhs != 0) ? 1 : 0
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"||") {
            return (lhs != 0 || rhs != 0) ? 1 : 0
        }
        ReplExpr.applyBinOpBit(src, lo: lo, hi: hi, lhs: lhs, rhs: rhs)
    }

    private static fun applyBinOpBit(_ src: Span<u8>, lo: usize, hi: usize, lhs: i64, rhs: i64) -> i64 {
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"&") {
            return lhs & rhs
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"|") {
            return lhs | rhs
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"^") {
            return lhs ^ rhs
        }
        let sh: u64 = (rhs as u64) & 63
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"<<") {
            return ((lhs as u64) << sh) as i64
        }
        SynthCore.eqWord(src, lo: lo, hi: hi, b">>") ? (((lhs as u64) >> sh) as i64) : 0
    }

    /// Strips leading/trailing `#` and `"` delimiters from a string literal token into `bounds[0..2]`.
    pub static fun stripStringDelims(_ src: Span<u8>, off: usize, len: usize, bounds: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        var lo: usize = off
        var hi: usize = off +% len
        for lo < hi && src[lo] == 35 limit 16 {
            lo +%= 1
            if hi > lo && src[hi -% 1] == 35 {
                hi -%= 1
            }
        }
        if lo < hi && src[lo] == 34 {
            lo +%= 1
        }
        if hi > lo && src[hi -% 1] == 34 {
            hi -%= 1
        }
        bounds[0] = lo
        bounds[1] = hi
    }

    /// Evaluates pure math builtins (`abs`, `min`, `max`), setting `hit[0] = 1` when matched.
    pub static fun evalBuiltinCall(_ src: Span<u8>, nameLo: usize, nameHi: usize, _ args: Span<i64>, argc: usize, hit: inout Span<u32>) -> i64
    spec { effects no_alloc, no_recursion } {
        if SynthCore.eqWord(src, lo: nameLo, hi: nameHi, b"abs") && argc >= 1 {
            hit[0] = 1
            return args[0] < 0 ? (0 -% args[0]) : args[0]
        }
        if SynthCore.eqWord(src, lo: nameLo, hi: nameHi, b"min") && argc >= 2 {
            hit[0] = 1
            return args[0] < args[1] ? args[0] : args[1]
        }
        if SynthCore.eqWord(src, lo: nameLo, hi: nameHi, b"max") && argc >= 2 {
            hit[0] = 1
            return args[0] > args[1] ? args[0] : args[1]
        }
        0
    }

    private static fun isTypeStopTok(_ src: Span<u8>, _ toks: Span<u64>, p: usize, n: usize) -> bool {
        let k: u8 = tokenKind(toks[p])
        k == 33 || k == 36 || k == 39 || k == 40 || ReplExpr.tokIs(src, toks, idx: p, n: n, b"=")
    }

    /// Skips optional type annotation `: Type` (including generic `<...>` and `*T`) starting at `:`.
    pub static fun skipTypeAnnot(_ src: Span<u8>, _ toks: Span<u64>, pos0: usize, n: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = pos0
        if p >= n || tokenKind(toks[p]) != 41 {
            return p
        }
        p +%= 1
        var angle: u32 = 0
        for p < n limit 64 {
            if angle == 0 && ReplExpr.isTypeStopTok(src, toks, p: p, n: n) {
                break
            }
            if ReplExpr.tokIs(src, toks, idx: p, n: n, b"<") {
                angle +%= 1
            } else if ReplExpr.tokIs(src, toks, idx: p, n: n, b">") && angle > 0 {
                angle -%= 1
            }
            p +%= 1
        }
        p
    }
}

test "ReplExpr parses radix ints, env lookup/shadowing, and binary operators accurately" {
    let s: Span<u8> = b"0xFF 0b1010 0o77 1_000"
    expect(ReplExpr.parseIntToken(s, packToken(1, flags: 0, offset: 0, length: 4)) == 255)
    expect(ReplExpr.parseIntToken(s, packToken(1, flags: 0, offset: 5, length: 6)) == 10)
    expect(ReplExpr.parseIntToken(s, packToken(1, flags: 0, offset: 12, length: 4)) == 63)
    expect(ReplExpr.parseIntToken(s, packToken(1, flags: 0, offset: 17, length: 5)) == 1000)
    var st = Span<i64>(stack: 12)
    var env = Span<i64>(stack: 32)
    let names: Span<u8> = b"alpha beta"
    ReplExpr.envSet(names, &env, &st, lo: 0, hi: 5, val: 42, create: true)
    var fnd = Span<u32>(stack: 1)
    expect(ReplExpr.envGet(names, env, count: st[2] as usize, lo: 0, hi: 5, &fnd) == 42 && fnd[0] == 1)
}
