/// Breakthrough Round F: Verified SIMD Nibble-LUT Classifier & SWAR UTF-8 / HTTP Smuggling Guard (`proven`).
///
/// Compiles RFC byte-class predicates (JSON structural, HTTP whitespace/CRLF, UTF-8 lead/continuation)
/// into 16-byte `(loLut, hiLut)` SIMD `vtbl`/`vpshufb` tables, certifies exhaustive 256-byte equivalence
/// `∀b ∈ 0..255: (loLut[b & 15] & hiLut[b >> 4]) != 0 <==> specClass(b)` in `O(1)` (`256` iterations),
/// and provides zero-alloc SWAR 8-byte ASCII fast-path UTF-8 validation + `\r\r\n` HTTP smuggling rejection.
proven mod compiler.verify.simd_dfa_synth

/// Machine-checked SIMD nibble-LUT synthesizer and fused SWAR UTF-8 / HTTP-framing verifier.
pub struct SimdDfaSynth {
    /// Reference RFC 8259 JSON structural byte class (`{`, `}`, `[`, `]`, `:`, `,`).
    pub static fun isJsonStructural(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == '{' || b == '}' || b == '[' || b == ']' || b == ':' || b == ','
    }

    /// Reference RFC 9110 HTTP whitespace + CRLF delimiter class (`' '`, `'\t'`, `'\r'`, `'\n'`).
    pub static fun isHttpWsOrCrlf(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == ' ' || b == '\t' || b == '\r' || b == '\n'
    }

    /// Synthesizes 16-byte `(loLut, hiLut)` tables for RFC 8259 JSON structural bytes (`{ } [ ] : ,`).
    pub static fun synthJsonStructuralLut(loLut: inout Span<u8>, hiLut: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires loLut.count >= 16 && hiLut.count >= 16
    } {
        for i in 0..16 {
            loLut[i] = 0
            hiLut[i] = 0
        }
        // ':' (0x3A), ',' (0x2C), '[' (0x5B), ']' (0x5D), '{' (0x7B), '}' (0x7D)
        loLut[0x0A] = 1
        hiLut[0x03] = 1
        loLut[0x0C] = 2
        hiLut[0x02] = 2
        loLut[0x0B] = 4
        loLut[0x0D] = 4
        hiLut[0x05] = 4
        hiLut[0x07] = 4
    }

    /// Synthesizes 16-byte `(loLut, hiLut)` tables for HTTP whitespace + CRLF (`0x20, 0x09, 0x0D, 0x0A`).
    pub static fun synthHttpWsLut(loLut: inout Span<u8>, hiLut: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires loLut.count >= 16 && hiLut.count >= 16
    } {
        for i in 0..16 {
            loLut[i] = 0
            hiLut[i] = 0
        }
        // ' ' (0x20), '\t' (0x09), '\n' (0x0A), '\r' (0x0D)
        loLut[0x00] = 1
        hiLut[0x02] = 1
        loLut[0x09] = 2
        loLut[0x0A] = 2
        loLut[0x0D] = 2
        hiLut[0x00] = 2
    }

    /// Exhaustively certifies `(loLut, hiLut)` against `classId` (`0=JSON structural`, `1=HTTP ws/CRLF`)
    /// over all 256 byte values (`0..255`). Returns `true` iff zero false positives and zero false negatives.
    pub static fun certifyNibbleLut(_ loLut: Span<u8>, _ hiLut: Span<u8>, classId: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires loLut.count >= 16 && hiLut.count >= 16
    } {
        for b in 0..256 {
            let byte = b as u8
            let simdHit: bool = (loLut[(b & 15) as usize] & hiLut[(b >> 4) as usize]) != 0
            let specHit: bool = classId == 0 ? SimdDfaSynth.isJsonStructural(byte) : SimdDfaSynth.isHttpWsOrCrlf(byte)
            if simdHit != specHit {
                return false
            }
        }
        true
    }

    private static fun isCont(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } { (b & 0xC0) == 0x80 }

    private static fun validateUtf83(_ buf: Span<u8>, at i: usize, len: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires len <= buf.count && len <= 1_000_000_000 && i < len
    } {
        if i + 2 >= len {
            return 0
        }
        let b0: u8 = buf[i]
        let b1: u8 = buf[i + 1]
        if !SimdDfaSynth.isCont(b1) || !SimdDfaSynth.isCont(buf[i + 2]) {
            return 0
        }
        if (b0 == 0xE0 && b1 < 0xA0) || (b0 == 0xED && b1 >= 0xA0) {
            return 0
        }
        3
    }

    private static fun validateUtf84(_ buf: Span<u8>, at i: usize, len: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires len <= buf.count && len <= 1_000_000_000 && i < len
    } {
        if i + 3 >= len {
            return 0
        }
        let b0: u8 = buf[i]
        let b1: u8 = buf[i + 1]
        if !SimdDfaSynth.isCont(b1) || !SimdDfaSynth.isCont(buf[i + 2]) || !SimdDfaSynth.isCont(buf[i + 3]) {
            return 0
        }
        if (b0 == 0xF0 && b1 < 0x90) || (b0 == 0xF4 && b1 >= 0x90) {
            return 0
        }
        4
    }

    private static fun validateUtf8Multi(_ buf: Span<u8>, at i: usize, len: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires len <= buf.count && len <= 1_000_000_000 && i < len
    } {
        let b0: u8 = buf[i]
        if b0 >= 0xC2 && b0 <= 0xDF {
            return (i + 1 < len && SimdDfaSynth.isCont(buf[i + 1])) ? 2 : 0
        }
        if b0 >= 0xE0 && b0 <= 0xEF {
            return SimdDfaSynth.validateUtf83(buf, at: i, len: len)
        }
        if b0 >= 0xF0 && b0 <= 0xF4 {
            return SimdDfaSynth.validateUtf84(buf, at: i, len: len)
        }
        0
    }

    /// Fused SWAR 8-byte ASCII fast-path + strict RFC 3629 UTF-8 validator (rejects overlongs & UTF-16 surrogates).
    pub static fun validateUtf8Swar(_ buf: Span<u8>, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires len <= buf.count && len <= 1_000_000_000
    } {
        var i: usize = 0
        while i < len invariant i <= len limit len - i {
            if i + 8 <= len {
                let w: u64 = (buf[i] as u64)
                | ((buf[i + 1] as u64) << 8)
                | ((buf[i + 2] as u64) << 16)
                | ((buf[i + 3] as u64) << 24)
                | ((buf[i + 4] as u64) << 32)
                | ((buf[i + 5] as u64) << 40)
                | ((buf[i + 6] as u64) << 48)
                | ((buf[i + 7] as u64) << 56)
                if (w & 0x8080_8080_8080_8080) == 0 {
                    i += 8
                    continue
                }
            }
            if buf[i] < 0x80 {
                i += 1
            } else {
                let step: usize = SimdDfaSynth.validateUtf8Multi(buf, at: i, len: len)
                if step == 0 {
                    return false
                }
                i += step
            }
        }
        true
    }

    /// RFC 9112 HTTP/1.1 bare-CR & `\r\r\n` request-smuggling detector (`true` iff framing is clean).
    pub static fun hasCleanHttpCrlf(_ buf: Span<u8>, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires len <= buf.count && len <= 1_000_000_000
    } {
        var i: usize = 0
        while i < len invariant i <= len limit len - i {
            let b: u8 = buf[i]
            if b == '\r' {
                if i + 1 >= len || buf[i + 1] != '\n' {
                    return false
                }
                i += 2
            } else if b == '\n' {
                return false
            } else {
                i += 1
            }
        }
        true
    }
}

test "SimdDfaSynth certifies 256-byte JSON/HTTP nibble-LUTs, SWAR UTF-8, and rejects CRLF smuggling" {
    var lo = Span<u8>(stack: 16)
    var hi = Span<u8>(stack: 16)
    SimdDfaSynth.synthJsonStructuralLut(&lo, &hi)
    expect(SimdDfaSynth.certifyNibbleLut(lo, hi, classId: 0))
    SimdDfaSynth.synthHttpWsLut(&lo, &hi)
    expect(SimdDfaSynth.certifyNibbleLut(lo, hi, classId: 1))

    // Valid ASCII + 2/3/4-byte UTF-8 ("Hello é € 😀")
    let valid: Span<u8> = [0x48, 0x65, 0x6C, 0x6C, 0x6F, 0x20, 0x20, 0x20, 0xC3, 0xA9, 0xE2, 0x82, 0xAC, 0xF0, 0x9F, 0x98, 0x80]
    expect(SimdDfaSynth.validateUtf8Swar(valid, len: valid.count))
    // Overlong 2-byte NUL (0xC0 0x80) and UTF-16 surrogate U+D800 (0xED 0xA0 0x80) MUST fail.
    let overlong: Span<u8> = [0xC0, 0x80]
    let surrogate: Span<u8> = [0xED, 0xA0, 0x80]
    expect(!SimdDfaSynth.validateUtf8Swar(overlong, len: 2))
    expect(!SimdDfaSynth.validateUtf8Swar(surrogate, len: 3))

    // HTTP CRLF smuggling: clean passes, \r\r\n and bare \n fail.
    let cleanHttp: Span<u8> = "GET / HTTP/1.1\r\nHost: a\r\n\r\n"
    let smuggleHttp: Span<u8> = "GET / HTTP/1.1\r\r\nHost: a\r\n\r\n"
    let bareLf: Span<u8> = "GET / HTTP/1.1\nHost: a\r\n\r\n"
    expect(SimdDfaSynth.hasCleanHttpCrlf(cleanHttp, len: cleanHttp.count))
    expect(!SimdDfaSynth.hasCleanHttpCrlf(smuggleHttp, len: smuggleHttp.count))
    expect(!SimdDfaSynth.hasCleanHttpCrlf(bareLf, len: bareLf.count))
}
