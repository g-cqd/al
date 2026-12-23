/// Pure-`al` UTF-8 Output Writer & Lint/Verify Diagnostic Formatter for the WASM REPL (`proven mod`).
proven mod compiler.wasm.repl_out

/// Stateless bounded UTF-8 formatter writing directly into an output `Span<u8>` with cursor `cur[0]`.
pub struct ReplOut {
    /// Appends raw bytes `s` into `out` at `cur[0]` (clamped safely to `out.count`).
    pub static fun putBytes(_ s: Span<u8>, out: inout Span<u8>, cur: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        var p: usize = cur[0]
        for i in 0..s.count {
            if p >= out.count {
                break
            }
            out[p] = s[i]
            p +%= 1
        }
        cur[0] = p
    }

    /// Appends a single ASCII byte `b` into `out` at `cur[0]`.
    pub static fun putByte(_ b: u8, out: inout Span<u8>, cur: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        let p: usize = cur[0]
        if p < out.count {
            out[p] = b
            cur[0] = p +% 1
        }
    }

    /// Appends a slice `src[lo..hi]` into `out` at `cur[0]`.
    pub static fun putSlice(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, cur: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        var p: usize = cur[0]
        let end: usize = hi <= src.count ? hi : src.count
        var i: usize = lo
        for i < end limit 65_536 {
            if p >= out.count {
                break
            }
            out[p] = src[i]
            p +%= 1
            i +%= 1
        }
        cur[0] = p
    }

    /// Appends unsigned 64-bit decimal integer `v` into `out`.
    pub static fun putU64(_ v: u64, out: inout Span<u8>, cur: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        if v == 0 {
            ReplOut.putByte(48, &out, &cur)
            return
        }
        var digits = Span<u8>(stack: 24)
        var n: usize = 0
        var x: u64 = v
        for x > 0 && n < 24 limit 24 {
            digits[n] = (48 +% (x % 10)) as u8
            x = x / 10
            n +%= 1
        }
        var k: usize = n
        for k > 0 limit 24 {
            k -%= 1
            ReplOut.putByte(digits[k], &out, &cur)
        }
    }

    /// Appends signed 64-bit decimal integer `v` into `out`.
    pub static fun putI64(_ v: i64, out: inout Span<u8>, cur: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        if v < 0 {
            ReplOut.putByte(45, &out, &cur)
            let mag: u64 = (0 as u64) -% (v as u64)
            ReplOut.putU64(mag, &out, &cur)
            return
        }
        ReplOut.putU64(v as u64, &out, &cur)
    }

    /// Appends human-readable descriptions of every set bit in `Linter.lintModule` `mask`.
    pub static fun putLintReport(_ mask: u64, out: inout Span<u8>, cur: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        if mask == 0 {
            ReplOut.putBytes(b"al-lint: 0 violations (clean)\n", &out, &cur)
            return
        }
        ReplOut.putBytes(b"al-lint: violations detected (mask=", &out, &cur)
        ReplOut.putU64(mask, &out, &cur)
        ReplOut.putBytes(b"):\n", &out, &cur)
        if (mask & 1) != 0 {
            ReplOut.putBytes(b"  - [bit 1] file exceeds 500-line ceiling\n", &out, &cur)
        }
        if (mask & 2) != 0 {
            ReplOut.putBytes(b"  - [bit 2] function exceeds 80-line limit\n", &out, &cur)
        }
        if (mask & 4) != 0 {
            ReplOut.putBytes(b"  - [bit 4] function exceeds 12 parameters\n", &out, &cur)
        }
        if (mask & 8) != 0 {
            ReplOut.putBytes(b"  - [bit 8] redundant total annotation\n", &out, &cur)
        }
        if (mask & 16) != 0 {
            ReplOut.putBytes(b"  - [bit 16] function exceeds cyclomatic complexity 12\n", &out, &cur)
        }
        if (mask & 32) != 0 {
            ReplOut.putBytes(b"  - [bit 32] identifier must use lowerCamelCase (snake_case found)\n", &out, &cur)
        }
        if (mask & 64) != 0 {
            ReplOut.putBytes(b"  - [bit 64] redundant explicit type annotation on 'as' cast\n", &out, &cur)
        }
        if (mask & 128) != 0 {
            ReplOut.putBytes(b"  - [bit 128] style / formatting rule violation\n", &out, &cur)
        }
    }

    /// Computes 1-based line number of `byteOff` in `src`.
    pub static fun lineAt(_ src: Span<u8>, offset: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        var line: u64 = 1
        let lim: usize = offset < src.count ? offset : src.count
        for i in 0..lim {
            if src[i] == 10 {
                line +%= 1
            }
        }
        line
    }
}

test "ReplOut formats unsigned/signed ints and lint masks accurately" {
    var buf = Span<u8>(stack: 256)
    var cur = Span<usize>(stack: 1)
    ReplOut.putI64(-42, &buf, &cur)
    ReplOut.putByte(32, &buf, &cur)
    ReplOut.putU64(1337, &buf, &cur)
    expect(cur[0] == 8 && buf[0] == 45 && buf[1] == 52 && buf[2] == 50 && buf[7] == 55)
    var cur2 = Span<usize>(stack: 1)
    ReplOut.putLintReport(0, &buf, &cur2)
    expect(cur2[0] > 10)
}
