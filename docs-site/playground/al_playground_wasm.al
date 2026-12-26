/// Self-contained `al` Browser Playground WebAssembly (`wasm32`) Engine.
///
/// Compiles directly with `al build-obj -O3 --target wasm32` and links with `wasm-ld`
/// into a zero-import standalone `.wasm` module providing live lexical/structural checking,
/// span-free `H_iface`/`H_body` hashing, canonical 4-space formatting, and verified demo kernels.
proven mod al_playground_wasm

/// Pure, zero-allocation, zero-`unsafe` playground engine compiled to WebAssembly (`wasm32`).
pub struct PlaygroundWasm {
    private static fun isIdent(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (b >= 'A' && b <= 'Z') || (b >= 'a' && b <= 'z') || (b >= '0' && b <= '9') || b == '_'
    }

    private static fun isSpace(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == ' ' || b == '\t' || b == '\r' || b == '\n'
    }

    private static fun putByte(out: inout Span<u8>, pos: usize, _ b: u8) -> usize
    spec { effects no_alloc, no_recursion } {
        if pos < out.count {
            out[pos] = b
            return pos +% 1
        }
        pos
    }

    private static fun putBytes(out: inout Span<u8>, pos0: usize, _ lit: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var pos: usize = pos0
        for i in 0..lit.count {
            pos = PlaygroundWasm.putByte(&out, pos: pos, lit[i])
        }
        pos
    }

    private static fun putU32(out: inout Span<u8>, pos0: usize, val: u32) -> usize
    spec { effects no_alloc, no_recursion } {
        var tmp = Span<u8>(stack: 12)
        var n: usize = 0
        var v: u32 = val
        if v == 0 {
            tmp[0] = '0'
            n = 1
        } else {
            for v > 0 && n < 12 limit 12 {
                tmp[n] = '0' +% ((v % 10) as u8)
                v = v / 10
                n +%= 1
            }
        }
        var pos: usize = pos0
        var k: usize = n
        for k > 0 limit 12 {
            k -%= 1
            pos = PlaygroundWasm.putByte(&out, pos: pos, tmp[k])
        }
        pos
    }

    private static fun putHex32(out: inout Span<u8>, pos0: usize, val: u32) -> usize
    spec { effects no_alloc, no_recursion } {
        var pos: usize = pos0
        var shift: u32 = 28
        for _d in 0..8 {
            let nib = ((val >> shift) & 15) as u8
            let ch: u8 = nib < 10 ? ('0' +% nib) : ('a' +% (nib -% 10))
            pos = PlaygroundWasm.putByte(&out, pos: pos, ch)
            shift = shift >= 4 ? (shift -% 4) : 0
        }
        pos
    }

    private static fun kwEq(_ src: Span<u8>, lo: usize, hi: usize, _ kw: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if hi -% lo != kw.count || hi > src.count { return false }
        for i in 0..kw.count {
            if src[lo +% i] != kw[i] { return false }
        }
        true
    }

    private static fun mixTok(h0: u32, _ src: Span<u8>, lo: usize, hi: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        var h: u32 = h0
        var i: usize = lo
        let lim: usize = hi <= src.count ? hi : src.count
        for i < lim limit 256 {
            h = (h ^ (src[i] as u32)) *% 16_777_619
            i +%= 1
        }
        (h ^ 0xFF) *% 16_777_619
    }

    private static fun skipLineOrBlockComment(_ src: Span<u8>, from i0: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        let n: usize = src.count
        if i0 +% 1 >= n || src[i0] != '/' { return i0 }
        let nxt: u8 = src[i0 +% 1]
        if nxt == '/' {
            var i: usize = i0 +% 2
            for i < n && src[i] != '\n' limit 4096 { i +%= 1 }
            return i
        }
        if nxt == '*' {
            var i: usize = i0 +% 2
            for i +% 1 < n && !(src[i] == '*' && src[i +% 1] == '/') limit 16_384 {
                i +%= 1
            }
            return (i +% 1 < n) ? (i +% 2) : n
        }
        i0
    }

    private static fun skipTrivia(_ src: Span<u8>, from i0: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        let n: usize = src.count
        var i: usize = i0
        for i < n limit 32_768 {
            if PlaygroundWasm.isSpace(src[i]) {
                i +%= 1
            } else {
                let c: usize = PlaygroundWasm.skipLineOrBlockComment(src, from: i)
                if c == i { break }
                i = c
            }
        }
        i
    }

    private static fun scanStringEnd(_ src: Span<u8>, from i0: usize, q: u8, err: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires err.count >= 1 } {
        let n: usize = src.count
        var i: usize = i0 +% 1
        for i < n limit 4096 {
            let b: u8 = src[i]
            if b == '\\' && i +% 1 < n {
                i +%= 2
            } else if b == q {
                return i +% 1
            } else if b == '\n' {
                err[0] = err[0] | 1
                return i
            } else {
                i +%= 1
            }
        }
        err[0] = err[0] | 1
        n
    }

    private static fun scanTokEnd(_ src: Span<u8>, from i: usize, err: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires err.count >= 1 } {
        let n: usize = src.count
        if i >= n { return n }
        let b: u8 = src[i]
        if b == '"' || b == '\'' {
            return PlaygroundWasm.scanStringEnd(src, from: i, q: b, &err)
        }
        if PlaygroundWasm.isIdent(b) {
            var e: usize = i +% 1
            for e < n && PlaygroundWasm.isIdent(src[e]) limit 256 { e +%= 1 }
            return e
        }
        i +% 1
    }

    private static fun tallyKeyword(_ src: Span<u8>, lo: usize, hi: usize, stats: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires stats.count >= 14 } {
        // stats: [0]=toks [1]=funs [2]=structs [3]=specs [4]=tests [5]=hasMod [6]=hasProven
        //        [7]=braceD [8]=parenD [9]=brackD [10]=errMask [11]=pendFun [12]=nextSpec [13]=inBody/bodyD
        if PlaygroundWasm.kwEq(src, lo: lo, hi: hi, b"fun") {
            stats[1] +%= 1
            if (stats[13] & 1) == 0 { stats[11] = 1 }
        } else if PlaygroundWasm.kwEq(src, lo: lo, hi: hi, b"struct") {
            stats[2] +%= 1
        } else if PlaygroundWasm.kwEq(src, lo: lo, hi: hi, b"spec") {
            stats[3] +%= 1
            if (stats[13] & 1) == 0 { stats[12] = 1 }
        } else if PlaygroundWasm.kwEq(src, lo: lo, hi: hi, b"test") {
            stats[4] +%= 1
        } else if PlaygroundWasm.kwEq(src, lo: lo, hi: hi, b"mod") {
            stats[5] = 1
        } else if PlaygroundWasm.kwEq(src, lo: lo, hi: hi, b"proven") {
            stats[6] = 1
        }
    }

    private static fun stepBraces(_ b: u8, stats: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires stats.count >= 14 } {
        if b == '{' {
            if (stats[13] & 1) == 0 && stats[11] != 0 && stats[12] == 0 {
                stats[13] = 1 | (stats[7] << 1)
                stats[11] = 0
            }
            stats[12] = 0
            stats[7] +%= 1
        } else if stats[7] == 0 {
            stats[10] = stats[10] | 2
        } else {
            stats[7] -%= 1
            if (stats[13] & 1) != 0 && stats[7] == (stats[13] >> 1) { stats[13] = 0 }
        }
    }

    private static fun stepDelims(_ b: u8, stats: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires stats.count >= 14 } {
        if b == '{' || b == '}' { PlaygroundWasm.stepBraces(b, &stats) }
        else if b == '(' { stats[8] +%= 1 }
        else if b == ')' { if stats[8] == 0 { stats[10] = stats[10] | 4 } else { stats[8] -%= 1 } }
        else if b == '[' { stats[9] +%= 1 }
        else if b == ']' { if stats[9] == 0 { stats[10] = stats[10] | 8 } else { stats[9] -%= 1 } }
    }

    private static fun emitDiagJson(out: inout Span<u8>, pos0: usize, errMask: u32, hasMod: u32) -> usize
    spec { effects no_alloc, no_recursion } {
        var pos: usize = PlaygroundWasm.putBytes(&out, pos0: pos0, b",\"diagnostics\":[")
        var n: u32 = 0
        if (errMask & 1) != 0 {
            pos = PlaygroundWasm.putBytes(&out, pos0: pos, b"\"E0001: unterminated string or char literal\"")
            n +%= 1
        }
        if (errMask & 2) != 0 {
            if n > 0 { pos = PlaygroundWasm.putByte(&out, pos: pos, ',') }
            pos = PlaygroundWasm.putBytes(&out, pos0: pos, b"\"E0002: unbalanced '{' / '}' braces\"")
            n +%= 1
        }
        if (errMask & 12) != 0 {
            if n > 0 { pos = PlaygroundWasm.putByte(&out, pos: pos, ',') }
            pos = PlaygroundWasm.putBytes(&out, pos0: pos, b"\"E0003: unbalanced parentheses or brackets\"")
            n +%= 1
        }
        if hasMod == 0 {
            if n > 0 { pos = PlaygroundWasm.putByte(&out, pos: pos, ',') }
            pos = PlaygroundWasm.putBytes(&out, pos0: pos, b"\"W0001: missing module header (`mod` or `proven mod`)\"")
        }
        PlaygroundWasm.putBytes(&out, pos0: pos, b"]}")
    }

    private static fun emitSummaryJson(
        out: inout Span<u8>, _ stats: Span<u32>, hIface: u32, hBody: u32
    ) -> usize
    spec { effects no_alloc, no_recursion; requires stats.count >= 14 } {
        let mask: u32 = stats[10] | (stats[7] != 0 ? 2 : 0) | (stats[8] != 0 ? 4 : 0) | (stats[9] != 0 ? 8 : 0)
        let errCnt: u32 = ((mask & 1) != 0 ? 1 : 0) +% ((mask & 2) != 0 ? 1 : 0) +% ((mask & 12) != 0 ? 1 : 0)
        var pos: usize = PlaygroundWasm.putBytes(&out, pos0: 0, errCnt == 0 ? b"{\"ok\":true,\"errors\":" : b"{\"ok\":false,\"errors\":")
        pos = PlaygroundWasm.putU32(&out, pos0: pos, val: errCnt)
        pos = PlaygroundWasm.putBytes(&out, pos0: pos, b",\"proven\":")
        pos = PlaygroundWasm.putBytes(&out, pos0: pos, stats[6] != 0 ? b"true" : b"false")
        pos = PlaygroundWasm.putBytes(&out, pos0: pos, b",\"tokens\":")
        pos = PlaygroundWasm.putU32(&out, pos0: pos, val: stats[0])
        pos = PlaygroundWasm.putBytes(&out, pos0: pos, b",\"funs\":")
        pos = PlaygroundWasm.putU32(&out, pos0: pos, val: stats[1])
        pos = PlaygroundWasm.putBytes(&out, pos0: pos, b",\"structs\":")
        pos = PlaygroundWasm.putU32(&out, pos0: pos, val: stats[2])
        pos = PlaygroundWasm.putBytes(&out, pos0: pos, b",\"specs\":")
        pos = PlaygroundWasm.putU32(&out, pos0: pos, val: stats[3])
        pos = PlaygroundWasm.putBytes(&out, pos0: pos, b",\"tests\":")
        pos = PlaygroundWasm.putU32(&out, pos0: pos, val: stats[4])
        pos = PlaygroundWasm.putBytes(&out, pos0: pos, b",\"hIface\":\"")
        pos = PlaygroundWasm.putHex32(&out, pos0: pos, val: hIface)
        pos = PlaygroundWasm.putBytes(&out, pos0: pos, b"\",\"hBody\":\"")
        pos = PlaygroundWasm.putHex32(&out, pos0: pos, val: hBody)
        pos = PlaygroundWasm.putByte(&out, pos: pos, '"')
        PlaygroundWasm.emitDiagJson(&out, pos0: pos, errMask: mask, hasMod: stats[5])
    }

    /// Runs the lexical, structural, and `H_iface`/`H_body` analysis pass, writing a JSON report to `out`.
    @export("pg_check_source")
    pub static fun checkSource(_ src: Span<u8>, out: inout Span<u8>) -> u32
    spec { effects no_alloc, no_recursion } {
        var stats = Span<u32>(stack: 14)
        var errTmp = Span<u32>(stack: 1)
        var hIface: u32 = 2_166_136_261
        var hBody: u32 = 2_166_136_261
        var i: usize = 0
        for i < src.count limit 32_768 {
            i = PlaygroundWasm.skipTrivia(src, from: i)
            if i >= src.count { break }
            errTmp[0] = 0
            let e: usize = PlaygroundWasm.scanTokEnd(src, from: i, &errTmp)
            stats[10] = stats[10] | errTmp[0]
            stats[0] +%= 1
            PlaygroundWasm.tallyKeyword(src, lo: i, hi: e, &stats)
            if e -% i == 1 { PlaygroundWasm.stepDelims(src[i], &stats) }
            hBody = PlaygroundWasm.mixTok(h0: hBody, src, lo: i, hi: e)
            if (stats[13] & 1) == 0 { hIface = PlaygroundWasm.mixTok(h0: hIface, src, lo: i, hi: e) }
            i = e
        }
        PlaygroundWasm.emitSummaryJson(&out, stats, hIface: hIface, hBody: hBody) as u32
    }

    private static fun lineBraceDelta(_ src: Span<u8>, lo: usize, hi: usize) -> i32
    spec { effects no_alloc, no_recursion } {
        var delta: i32 = 0
        var inStr = false
        var i: usize = lo
        let lim: usize = hi <= src.count ? hi : src.count
        for i < lim limit 1024 {
            let b: u8 = src[i]
            if b == '"' { inStr = !inStr }
            if !inStr {
                if b == '/' && i +% 1 < lim && src[i +% 1] == '/' { break }
                if b == '{' { delta +%= 1 }
                else if b == '}' { delta -%= 1 }
            }
            i +%= 1
        }
        delta
    }

    private static fun emitFormattedLine(
        _ src: Span<u8>, lo: usize, hi: usize, depth: i32, out: inout Span<u8>, pos0: usize
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var pos: usize = pos0
        let startsClose: bool = lo < src.count && src[lo] == '}'
        let indentLvl: i32 = (startsClose && depth > 0) ? (depth -% 1) : depth
        let spCnt: usize = indentLvl > 0 ? ((indentLvl as usize) *% 4) : 0
        for _s in 0..spCnt { pos = PlaygroundWasm.putByte(&out, pos: pos, ' ') }
        var k: usize = lo
        let lim: usize = hi <= src.count ? hi : src.count
        for k < lim limit 1024 {
            pos = PlaygroundWasm.putByte(&out, pos: pos, src[k])
            k +%= 1
        }
        PlaygroundWasm.putByte(&out, pos: pos, '\n')
    }

    private static fun trimLineBounds(_ src: Span<u8>, lineStart: usize, eol: usize, outRange: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires outRange.count >= 2 } {
        let lim: usize = eol <= src.count ? eol : src.count
        var lo: usize = lineStart
        for lo < lim && (src[lo] == ' ' || src[lo] == '\t') limit 256 { lo +%= 1 }
        var hi: usize = lim
        for hi > lo && PlaygroundWasm.isSpace(src[hi -% 1]) limit 256 { hi -%= 1 }
        outRange[0] = lo
        outRange[1] = hi
    }

    /// Formats `al` source with canonical 4-space brace indentation, stripped trailing spaces, and collapsed blank lines.
    @export("pg_format_source")
    pub static fun formatSource(_ src: Span<u8>, out: inout Span<u8>) -> u32
    spec { effects no_alloc, no_recursion } {
        var i: usize = 0
        var pos: usize = 0
        var depth: i32 = 0
        var prevBlank = true
        var bounds = Span<usize>(stack: 2)
        for i < src.count limit 4096 {
            var eol: usize = i
            for eol < src.count && src[eol] != '\n' limit 1024 { eol +%= 1 }
            PlaygroundWasm.trimLineBounds(src, lineStart: i, eol: eol, &bounds)
            if bounds[1] == bounds[0] {
                if !prevBlank {
                    pos = PlaygroundWasm.putByte(&out, pos: pos, '\n')
                    prevBlank = true
                }
            } else {
                pos = PlaygroundWasm.emitFormattedLine(src, lo: bounds[0], hi: bounds[1], depth: depth, &out, pos0: pos)
                depth +%= PlaygroundWasm.lineBraceDelta(src, lo: bounds[0], hi: bounds[1])
                if depth < 0 { depth = 0 }
                prevBlank = false
            }
            i = eol < src.count ? (eol +% 1) : src.count
        }
        pos as u32
    }

    /// Verified `wasm32` demo kernels: `0`=overflow-free midpoint, `1`=GCD, `2`=FNV-1a(a,b), `3`=Fibonacci(a<=46).
    @export("pg_demo_eval")
    pub static fun demoEval(demoId: u32, a: u32, b: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if demoId == 0 {
            return (a & b) +% ((a ^ b) >> 1)
        }
        if demoId == 1 {
            var x: u32 = a
            var y: u32 = b
            for y != 0 limit 64 {
                let r: u32 = x % y
                x = y
                y = r
            }
            return x
        }
        if demoId == 2 {
            var h: u32 = 2_166_136_261
            h = (h ^ a) *% 16_777_619
            return (h ^ b) *% 16_777_619
        }
        let lim: u32 = a <= 46 ? a : 46
        var f0: u32 = 0
        var f1: u32 = 1
        for _k in 0..lim {
            let nxt: u32 = f0 +% f1
            f0 = f1
            f1 = nxt
        }
        f0
    }
}

test "PlaygroundWasm checks, hashes, formats, and evaluates verified kernels" {
    let sample: Span<u8> = b"proven mod demo\npub fun mid(_ a: u32, _ b: u32) -> u32\nspec { effects no_alloc }\n{\n(a & b) +% ((a ^ b) >> 1)\n}\n"
    var out = Span<u8>(stack: 512)
    let n: u32 = PlaygroundWasm.checkSource(sample, &out)
    expect(n > 40 && out[0] == '{' && out[6] == 't')
    var fmt = Span<u8>(stack: 512)
    let fnLen: u32 = PlaygroundWasm.formatSource(sample, &fmt)
    expect(fnLen > sample.count as u32)
    expect(PlaygroundWasm.demoEval(demoId: 0, a: 0xFFFF_FFF0, b: 0xFFFF_FFFE) == 0xFFFF_FFF7)
    expect(PlaygroundWasm.demoEval(demoId: 1, a: 48, b: 18) == 6)
    expect(PlaygroundWasm.demoEval(demoId: 3, a: 10, b: 0) == 55)
}
