/// First-Class IEEE-754 Floating-Point (`f64`/`f32`) Support for the Browser WASM Playground (`t772`).
///
/// Stores exact IEEE-754 `f64` bit patterns inside the flat `env: Span<i64>` arena under tagged handle
/// `0x5A1A_0000_0000_0000 | offset`, avoiding any precision loss or NaN-boxing ambiguity with `i64` scalars.
proven mod al_playground_eval_fp

use compiler.ast.arena
use compiler.parser.cursor

/// Pure, zero-`unsafe` floating-point boxing, parsing, arithmetic, casting, and formatting helpers.
pub struct PlaygroundEvalFp {
    pub static var floatTag: u64 { 0x5A1A_0000_0000_0000 }
    pub static var tagMask: u64 { 0xFFFF_0000_0000_0000 }
    pub static var signBit: u64 { 0x8000_0000_0000_0000 }

    /// Returns `true` iff `h` is a tagged `f64` handle in the flat evaluator arena.
    pub static fun isFloatHandle(_ h: i64) -> bool
    spec { effects no_alloc, no_recursion } {
        ((h as u64) & PlaygroundEvalFp.tagMask) == PlaygroundEvalFp.floatTag
    }

    /// Boxes an exact 64-bit IEEE-754 bit pattern into `env[528..env.count)`.
    pub static fun boxF64Bits(bits: u64, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        let off = env[523] as usize
        if off < 528 || off >= env.count || off >= 65_535 {
            env[513] = 4
            return 0
        }
        env[off] = bits as i64
        env[523] = (off +% 1) as i64
        (PlaygroundEvalFp.floatTag | ((off as u64) & 0xFFFF)) as i64
    }

    /// Boxes an `f64` value into `env[528..env.count)`.
    pub static fun boxF64(_ v: f64, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        PlaygroundEvalFp.boxF64Bits(bits: Math.f64ToBits(v), &env)
    }

    /// Unboxes the exact 64-bit IEEE-754 bit pattern of float handle `h`, or `0`.
    pub static fun unboxF64Bits(_ h: i64, _ env: Span<i64>) -> u64
    spec { effects no_alloc, no_recursion } {
        if !PlaygroundEvalFp.isFloatHandle(h) { return 0 }
        let off = ((h as u64) & 0xFFFF) as usize
        (off >= 528 && off < env.count) ? (env[off] as u64) : 0
    }

    /// Unboxes float handle `h` as `f64`, or `0.0`.
    pub static fun unboxF64(_ h: i64, _ env: Span<i64>) -> f64
    spec { effects no_alloc, no_recursion } {
        Math.bitsToF64(PlaygroundEvalFp.unboxF64Bits(h, env))
    }

    /// Coerces float handle or integer value `val` to `f64`.
    pub static fun toF64(_ val: i64, _ env: Span<i64>) -> f64
    spec { effects no_alloc, no_recursion } {
        PlaygroundEvalFp.isFloatHandle(val) ? PlaygroundEvalFp.unboxF64(val, env) : (val as f64)
    }

    /// Exact IEEE-754 unary negation (flips sign bit so `-0.0` preserves `0x8000_0000_0000_0000`).
    pub static fun negateFloat(_ h: i64, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        let bits: u64 = PlaygroundEvalFp.unboxF64Bits(h, env) ^ PlaygroundEvalFp.signBit
        PlaygroundEvalFp.boxF64Bits(bits: bits, &env)
    }

    /// Exact IEEE-754 absolute value (clears sign bit).
    pub static fun absFloat(_ h: i64, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        let bits: u64 = PlaygroundEvalFp.unboxF64Bits(h, env) & 0x7FFF_FFFF_FFFF_FFFF
        PlaygroundEvalFp.boxF64Bits(bits: bits, &env)
    }

    /// Evaluates primitive float properties (`.bitPattern`, `.abs`) on float handle `h`.
    pub static fun evalFloatMember(_ src: Span<u8>, _ tok: u64, _ h: i64, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        if AstArena.tokenMatches(src, tok, b"bitPattern") { return PlaygroundEvalFp.unboxF64Bits(h, env) as i64 }
        if AstArena.tokenMatches(src, tok, b"abs") { return PlaygroundEvalFp.absFloat(h, &env) }
        0
    }

    private static fun evalMathRound(_ src: Span<u8>, _ tok: u64, x: f64, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        if AstArena.tokenMatches(src, tok, b"floor64") || AstArena.tokenMatches(src, tok, b"floor32")
            || AstArena.tokenMatches(src, tok, b"floor") { return PlaygroundEvalFp.boxF64(Math.floor64(x), &env) }
        if AstArena.tokenMatches(src, tok, b"ceil64") || AstArena.tokenMatches(src, tok, b"ceil32")
            || AstArena.tokenMatches(src, tok, b"ceil") { return PlaygroundEvalFp.boxF64(Math.ceil64(x), &env) }
        if AstArena.tokenMatches(src, tok, b"trunc64") || AstArena.tokenMatches(src, tok, b"trunc32") {
            return PlaygroundEvalFp.boxF64(Math.trunc64(x), &env)
        }
        if AstArena.tokenMatches(src, tok, b"round64") || AstArena.tokenMatches(src, tok, b"round32") {
            return PlaygroundEvalFp.boxF64(Math.round64(x), &env)
        }
        0
    }

    private static fun evalMathUnary(_ src: Span<u8>, _ tok: u64, x: f64, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        if AstArena.tokenMatches(src, tok, b"sqrt64") || AstArena.tokenMatches(src, tok, b"sqrt32")
            || AstArena.tokenMatches(src, tok, b"sqrt") { return PlaygroundEvalFp.boxF64(Math.sqrt64(x), &env) }
        if AstArena.tokenMatches(src, tok, b"abs64") || AstArena.tokenMatches(src, tok, b"abs32")
            || AstArena.tokenMatches(src, tok, b"abs") { return PlaygroundEvalFp.boxF64(Math.abs64(x), &env) }
        PlaygroundEvalFp.evalMathRound(src, tok, x: x, &env)
    }

    private static fun evalMathMulti(_ src: Span<u8>, _ tok: u64, x: f64, _ args: Span<i64>, argc: usize, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        let y: f64 = PlaygroundEvalFp.toF64(args[1], env)
        if AstArena.tokenMatches(src, tok, b"min") { return PlaygroundEvalFp.boxF64(x < y ? x : y, &env) }
        if AstArena.tokenMatches(src, tok, b"max") { return PlaygroundEvalFp.boxF64(x > y ? x : y, &env) }
        if argc < 3 { return 0 }
        let z: f64 = PlaygroundEvalFp.toF64(args[2], env)
        if AstArena.tokenMatches(src, tok, b"clamp") { return PlaygroundEvalFp.boxF64(x < y ? y : (x > z ? z : x), &env) }
        if AstArena.tokenMatches(src, tok, b"fma64") || AstArena.tokenMatches(src, tok, b"fma32") {
            return PlaygroundEvalFp.boxF64((x * y) + z, &env)
        }
        0
    }

    /// Evaluates built-in `Math.*` intrinsic calls (`sqrt`, `abs`, `floor`, `ceil`, `min`, `max`, `clamp`, `fma64`, bitcasts).
    pub static fun evalMathCall(_ src: Span<u8>, _ tok: u64, _ args: Span<i64>, argc: usize, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        if argc == 0 { return 0 }
        if AstArena.tokenMatches(src, tok, b"f64ToBits") { return Math.f64ToBits(PlaygroundEvalFp.toF64(args[0], env)) as i64 }
        if AstArena.tokenMatches(src, tok, b"bitsToF64") { return PlaygroundEvalFp.boxF64Bits(bits: args[0] as u64, &env) }
        let x: f64 = PlaygroundEvalFp.toF64(args[0], env)
        argc == 1 ? PlaygroundEvalFp.evalMathUnary(src, tok, x: x, &env) : PlaygroundEvalFp.evalMathMulti(src, tok, x: x, args, argc: argc, &env)
    }

    private static fun parseExp10(_ src: Span<u8>, from: usize, hi: usize) -> i64
    spec { effects no_alloc, no_recursion } {
        var i: usize = from
        var neg = false
        if i < hi && (src[i] == '+' || src[i] == '-') {
            neg = src[i] == '-'
            i +%= 1
        }
        var exp: i64 = 0
        for i < hi limit 16 {
            let b: u8 = src[i]
            if b >= '0' && b <= '9' {
                if exp < 400 { exp = (exp *% 10) +% ((b -% '0') as i64) }
            }
            i +%= 1
        }
        neg ? (0 -% exp) : exp
    }

    private static fun pow10Small(_ k: i64) -> f64
    spec { effects no_alloc, no_recursion } {
        var p: f64 = 1.0
        var rem: i64 = k
        for rem > 0 limit 24 {
            p = p * 10.0
            rem -%= 1
        }
        p
    }

    private static fun scaleByPow10(_ val: f64, exp10: i64) -> f64
    spec { effects no_alloc, no_recursion } {
        if exp10 == 0 { return val }
        var cur: f64 = val
        var rem: i64 = exp10
        if rem > 0 {
            for rem > 22 limit 20 {
                cur = cur * 1.0e22
                rem -%= 22
            }
            return cur * PlaygroundEvalFp.pow10Small(rem)
        }
        var negRem: i64 = 0 -% rem
        for negRem > 22 limit 20 {
            cur = cur / 1.0e22
            negRem -%= 22
        }
        cur / PlaygroundEvalFp.pow10Small(negRem)
    }

    private static fun parseMantissa(_ src: Span<u8>, off: usize, hi: usize, st: inout Span<i64>) -> u64
    spec { effects no_alloc, no_recursion; requires st.count >= 2 } {
        var i: usize = off
        var mant: u64 = 0
        var digits: usize = 0
        var exp10: i64 = 0
        var seenDot = false
        for i < hi limit 64 {
            let b: u8 = src[i]
            if b == 'e' || b == 'E' {
                exp10 +%= PlaygroundEvalFp.parseExp10(src, from: i +% 1, hi: hi)
                break
            }
            if b == '.' { seenDot = true }
            else if b >= '0' && b <= '9' {
                if digits < 18 {
                    mant = (mant *% 10) +% ((b -% '0') as u64)
                    if mant != 0 { digits +%= 1 }
                    if seenDot { exp10 -%= 1 }
                } else if !seenDot { exp10 +%= 1 }
            }
            i +%= 1
        }
        st[0] = exp10
        mant
    }

    /// Parses decimal/scientific float literal token (`3.14159`, `0.5`, `1e-6`, `0.0`) to IEEE-754 `f64` bits.
    pub static fun parseFloatToken(_ src: Span<u8>, _ tok: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len == 0 || off +% len > src.count { return 0 }
        var st = Span<i64>(stack: 2)
        let mant: u64 = PlaygroundEvalFp.parseMantissa(src, off: off, hi: off +% len, &st)
        if mant == 0 { return 0 }
        Math.f64ToBits(PlaygroundEvalFp.scaleByPow10(mant as f64, exp10: st[0]))
    }

    /// Evaluates float binary arithmetic (`+`, `-`, `*`, `/`) and comparisons (`<`, `<=`, `>`, `>=`, `==`, `!=`).
    pub static fun evalFloatBinOp(op: u32, l: i64, r: i64, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        let fl: f64 = PlaygroundEvalFp.toF64(l, env)
        let fr: f64 = PlaygroundEvalFp.toF64(r, env)
        switch op {
            case 45 { fl < fr ? 1 : 0 }
            case 46 { fl > fr ? 1 : 0 }
            case 48 { fl == fr ? 1 : 0 }
            case 49 { fl != fr ? 1 : 0 }
            case 50 { fl <= fr ? 1 : 0 }
            case 51 { fl >= fr ? 1 : 0 }
            case 52, 57, 75 { PlaygroundEvalFp.boxF64(fl + fr, &env) }
            case 53, 58, 76 { PlaygroundEvalFp.boxF64(fl - fr, &env) }
            case 54, 59, 77 { PlaygroundEvalFp.boxF64(fl * fr, &env) }
            case 55 { PlaygroundEvalFp.boxF64(fl / fr, &env) }
            default { 0 }
        }
    }

    /// Applies float compound assignment (`=`, `+=`, `-=`, `*=`).
    pub static fun applyFloatAssign(op: u32, cur: i64, rhs: i64, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        if op == 47 { return rhs }
        let fl: f64 = PlaygroundEvalFp.toF64(cur, env)
        let fr: f64 = PlaygroundEvalFp.toF64(rhs, env)
        switch op {
            case 79, 92 { PlaygroundEvalFp.boxF64(fl + fr, &env) }
            case 80, 93 { PlaygroundEvalFp.boxF64(fl - fr, &env) }
            case 81, 94 { PlaygroundEvalFp.boxF64(fl * fr, &env) }
            default { rhs }
        }
    }

    private static fun isIntTypeTok(_ src: Span<u8>, _ tok: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        AstArena.tokenMatches(src, tok, b"i64") || AstArena.tokenMatches(src, tok, b"i32")
            || AstArena.tokenMatches(src, tok, b"i16") || AstArena.tokenMatches(src, tok, b"i8")
            || AstArena.tokenMatches(src, tok, b"isize") || AstArena.tokenMatches(src, tok, b"u64")
            || AstArena.tokenMatches(src, tok, b"u32") || AstArena.tokenMatches(src, tok, b"u16")
            || AstArena.tokenMatches(src, tok, b"u8") || AstArena.tokenMatches(src, tok, b"usize")
    }

    /// Evaluates numeric cast (`x as f64`, `x as f32`, `x as i64`, `x as i32`, `x as u64`, etc.).
    pub static fun evalCast(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        tyNode: u32, val: i64, env: inout Span<i64>
    ) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        let tt = AstArena.nodeToken(ast, tyNode) as usize
        if tt >= tokens.count { return val }
        let tok: u64 = tokens[tt]
        if AstArena.tokenMatches(src, tok, b"f64") {
            return PlaygroundEvalFp.isFloatHandle(val) ? val : PlaygroundEvalFp.boxF64(val as f64, &env)
        }
        if AstArena.tokenMatches(src, tok, b"f32") {
            let f32v = PlaygroundEvalFp.toF64(val, env) as f32
            return PlaygroundEvalFp.boxF64(f32v as f64, &env)
        }
        if PlaygroundEvalFp.isIntTypeTok(src, tok) && PlaygroundEvalFp.isFloatHandle(val) {
            return PlaygroundEvalFp.unboxF64(val, env) as i64
        }
        val
    }

    private static fun putB(_ b: u8, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        let p = env[520] as usize
        if p < out.count {
            out[p] = b
            env[520] = (p +% 1) as i64
        }
    }

    private static fun putS(_ s: Span<u8>, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        for i in 0..s.count { PlaygroundEvalFp.putB(s[i], &env, &out) }
    }

    private static fun putU64(_ vIn: u64, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        var v: u64 = vIn
        var tmp = Span<u8>(stack: 24)
        var n: usize = 0
        if v == 0 {
            tmp[0] = '0'
            n = 1
        } else {
            for v > 0 && n < 24 limit 24 {
                tmp[n] = '0' +% ((v % 10) as u8)
                v = v / 10
                n +%= 1
            }
        }
        var k: usize = n
        for k > 0 limit 24 {
            k -%= 1
            PlaygroundEvalFp.putB(tmp[k], &env, &out)
        }
    }

    private static fun putFixedMag(_ mag: f64, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        let ipart = mag as u64
        var whole: u64 = ipart
        let rem: f64 = ((mag - (ipart as f64)) * 1_000_000.0) + 0.5
        var frac = rem as u64
        if frac >= 1_000_000 {
            whole +%= 1
            frac -%= 1_000_000
        }
        PlaygroundEvalFp.putU64(whole, &env, &out)
        PlaygroundEvalFp.putB('.', &env, &out)
        var digs = Span<u8>(stack: 6)
        var f: u64 = frac
        var idx: usize = 6
        for idx > 0 limit 6 {
            idx -%= 1
            digs[idx] = '0' +% ((f % 10) as u8)
            f = f / 10
        }
        var dLen: usize = 6
        for dLen > 1 && digs[dLen -% 1] == '0' limit 6 { dLen -%= 1 }
        for j in 0..dLen { PlaygroundEvalFp.putB(digs[j], &env, &out) }
    }

    private static fun putSciMag(_ magIn: f64, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        var m: f64 = magIn
        var exp: i64 = 0
        for m >= 10.0 && exp < 350 limit 350 {
            m = m / 10.0
            exp +%= 1
        }
        for m < 1.0 && exp > -350 limit 350 {
            m = m * 10.0
            exp -%= 1
        }
        PlaygroundEvalFp.putFixedMag(m, &env, &out)
        PlaygroundEvalFp.putB('e', &env, &out)
        if exp < 0 {
            PlaygroundEvalFp.putB('-', &env, &out)
            PlaygroundEvalFp.putU64((0 -% exp) as u64, &env, &out)
        } else {
            PlaygroundEvalFp.putU64(exp as u64, &env, &out)
        }
    }

    /// Appends cleanly formatted decimal/scientific representation of float handle `val` into `out`.
    pub static fun putF64(val: i64, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        let bits: u64 = PlaygroundEvalFp.unboxF64Bits(val, env)
        let neg: bool = (bits >> 63) != 0
        let expBits: u64 = (bits >> 52) & 0x7FF
        let fracBits: u64 = bits & 0x000F_FFFF_FFFF_FFFF
        if expBits == 0x7FF {
            PlaygroundEvalFp.putS(fracBits != 0 ? b"NaN" : (neg ? b"-inf" : b"inf"), &env, &out)
            return
        }
        if neg { PlaygroundEvalFp.putB('-', &env, &out) }
        let mag: f64 = Math.bitsToF64(bits & 0x7FFF_FFFF_FFFF_FFFF)
        if mag == 0.0 {
            PlaygroundEvalFp.putS(b"0.0", &env, &out)
            return
        }
        if mag >= 0.0001 && mag < 1_000_000_000_000.0 {
            PlaygroundEvalFp.putFixedMag(mag, &env, &out)
        } else {
            PlaygroundEvalFp.putSciMag(mag, &env, &out)
        }
    }
}

test "PlaygroundEvalFp parses, negates -0.0, computes, casts, and formats f64 cleanly" {
    var env = Span<i64>(stack: 1024)
    env[523] = 528
    let z: i64 = PlaygroundEvalFp.boxF64(0.0, &env)
    let nz: i64 = PlaygroundEvalFp.negateFloat(z, &env)
    expect(PlaygroundEvalFp.unboxF64Bits(nz, env) == 0x8000_0000_0000_0000)
    expect(PlaygroundEvalFp.evalFloatBinOp(op: 48, l: nz, r: z, &env) == 1)
    let a: i64 = PlaygroundEvalFp.boxF64(2.0, &env)
    let b: i64 = PlaygroundEvalFp.boxF64(0.5, &env)
    let prod: i64 = PlaygroundEvalFp.evalFloatBinOp(op: 54, l: a, r: b, &env)
    expect(PlaygroundEvalFp.unboxF64(prod, env) == 1.0)
    var out = Span<u8>(stack: 64)
    PlaygroundEvalFp.putF64(val: PlaygroundEvalFp.boxF64(3.14159, &env), &env, &out)
    expect(env[520] == 7 && out[0] == '3' && out[1] == '.' && out[2] == '1' && out[6] == '9')
}
