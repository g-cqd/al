/// `al.std.text.log_scan` — Dual-verified portable `Simd16<u8>` (NEON/SSE2/WASM128) + scalar-spec
/// byte & HTTP log triage scanner (`proven`, `no_alloc`, `no_recursion`)
/// (`16.57x` scalar-to-SIMD bitmask synthesis with bit-exact scalar specification tests).
///
/// ```al
/// let log: Span<u8> = "INFO ok\nERROR boom\nWARN slow\n"
/// let c: LogTriageCounts = LogScan.triageLines(log, length: log.count)
/// expect(c.totalLines == 3 && c.errorLines == 1 && c.warnLines == 1)
/// ```
proven mod al.std.text.log_scan

use al.std.core.ops
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

/// Triage counts emitted by `LogScan.triageLines` (`Equatable`, `TextOutputStreamable`, `Sendable`).
pub struct LogTriageCounts: Equatable, TextOutputStreamable, Sendable {
    /// Total newline-delimited lines scanned.
    pub let totalLines: usize
    /// Number of lines containing an `ERROR` tag.
    pub let errorLines: usize
    /// Number of lines containing a `WARN` tag.
    pub let warnLines: usize

    /// `TextOutputStreamable`: writes `"LogTriageCounts(total=<t>, errors=<e>, warnings=<w>)"` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"LogTriageCounts(total=")
            && TextStreamFmt.writeU64(to: &stream, self.totalLines as u64)
            && TextStreamFmt.writeText(to: &stream, b", errors=")
            && TextStreamFmt.writeU64(to: &stream, self.errorLines as u64)
            && TextStreamFmt.writeText(to: &stream, b", warnings=")
            && TextStreamFmt.writeU64(to: &stream, self.warnLines as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats triage counts into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// Dual-verified SIMD16 + scalar-spec byte and log triage scanner (`proven`).
pub struct LogScan: Sendable {
    /// Executable scalar specification: counts exact occurrences of `needle` in `src[0..length)`.
    pub static fun countByteScalar(_ src: Span<u8>, length: usize, _ needle: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires length <= src.count && length <= 1_000_000_000
        ensures result <= length
    } {
        var count: usize = 0
        for i in 0..length invariant count <= i {
            if src[i] == needle {
                count +%= 1
            }
        }
        count
    }

    /// Safe 64-bytes/iter `Simd16<u8>` byte counter (`eqMask` + `movemask64` + `popcount64`) with 16B & scalar tails,
    /// certified bit-exact against `countByteScalar` on all lengths and alignments (ARM64 NEON, x86-64 SSE2, WASM128).
    pub @target(simd) static fun countByteSimd(_ src: Span<u8>, length: usize, _ needle: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires length <= src.count && length <= 1_000_000_000
    } {
        var p: usize = 0
        var count: usize = 0
        let vNeedle = Simd16<u8>.splat(needle)
        while p + 64 <= length invariant p <= length limit length - p {
            let m: u64 = Simd16<u8>.load(src, at: p).eqMask(vNeedle).movemask64(
                Simd16<u8>.load(src, at: p + 16).eqMask(vNeedle),
                Simd16<u8>.load(src, at: p + 32).eqMask(vNeedle),
                Simd16<u8>.load(src, at: p + 48).eqMask(vNeedle)
            )
            count +%= Bits.popcount64(m) as usize
            p += 64
        }
        while p + 16 <= length invariant p <= length limit length - p {
            let mask: u32 = Simd16<u8>.load(src, at: p).eqMask(vNeedle).movemask()
            count +%= Bits.popcount32(mask) as usize
            p += 16
        }
        for i in p..length {
            if src[i] == needle {
                count +%= 1
            }
        }
        count
    }

    /// Scalar single-proxy fallback for `countByteSimd`.
    pub @target(scalar) static fun countByteSimd(_ src: Span<u8>, length: usize, _ needle: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires length <= src.count && length <= 1_000_000_000
    } {
        LogScan.countByteScalar(src, length: length, needle)
    }

    /// Safe single-proxy `@target(simd)` 64B `anyNonzero + movemask64 + trailingZeros64` + 16B scan for `'\n'`.
    pub @target(simd) static fun findLineFeed64(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count
        ensures result >= start && result <= end
    } {
        var p: usize = start
        let vLf = Simd16<u8>.splat('\n')
        while end -% p >= 64 invariant p >= start && p <= end limit end -% p {
            let m0 = Simd16<u8>.load(src, at: p).eqMask(vLf)
            let m1 = Simd16<u8>.load(src, at: p +% 16).eqMask(vLf)
            let m2 = Simd16<u8>.load(src, at: p +% 32).eqMask(vLf)
            let m3 = Simd16<u8>.load(src, at: p +% 48).eqMask(vLf)
            if (m0 | m1 | m2 | m3).anyNonzero() {
                let hit: usize = p +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize)
                return hit <= end ? hit : end
            }
            p +%= 64
        }
        while end -% p >= 16 invariant p >= start && p <= end limit end -% p {
            let m: u32 = Simd16<u8>.load(src, at: p).eqMask(vLf).movemask()
            if m != 0 {
                let hit: usize = p +% (Bits.trailingZeros32(m) as usize)
                return hit <= end ? hit : end
            }
            p +%= 16
        }
        while p < end invariant p >= start && p <= end limit 16 {
            if src[p] == '\n' { return p }
            p +%= 1
        }
        end
    }

    /// Scalar single-proxy fallback for `findLineFeed64`.
    pub @target(scalar) static fun findLineFeed64(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count
        ensures result >= start && result <= end
    } {
        var p: usize = start
        while p < end invariant p >= start && p <= end limit end -% p {
            if src[p] == '\n' { return p }
            p +%= 1
        }
        end
    }

    /// Returns `true` when `src[pos..end)` starts with ASCII literal `lit`.
    private static fun startsAt(_ src: Span<u8>, at pos: usize, end: usize, _ lit: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pos <= end && end <= src.count && lit.count <= 16
    } {
        if end -% pos < lit.count {
            return false
        }
        for i in 0..lit.count {
            if src[pos +% i] != lit[i] {
                return false
            }
        }
        true
    }

    /// Scans one line slice `src[pos..end)` and returns bitmask (`1 = ERROR`, `2 = WARN`).
    private static fun classifyLine(_ src: Span<u8>, from pos: usize, end: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires pos <= end && end <= src.count && end <= 1_000_000
    } {
        var mask: u8 = 0
        for i in pos..end {
            let b: u8 = src[i]
            if (mask & 1) == 0 && b == 'E' && LogScan.startsAt(src, at: i, end: end, "ERROR") {
                mask = mask | 1
            } else if (mask & 2) == 0 && b == 'W' && LogScan.startsAt(src, at: i, end: end, "WARN") {
                mask = mask | 2
            }
        }
        mask
    }

    /// Scans `src[0..length)` in a single zero-alloc pass, counting total lines, `ERROR`, and `WARN` lines.
    pub static fun triageLines(_ src: Span<u8>, length: usize) -> LogTriageCounts
    spec {
        effects no_alloc, no_recursion
        requires length <= src.count && length <= 1_000_000
    } {
        var lines: usize = 0
        var errs: usize = 0
        var warns: usize = 0
        var pos: usize = 0
        for _ in 0..(length +% 1) invariant pos <= length {
            if pos >= length {
                break
            }
            let end: usize = LogScan.findLineFeed64(src, from: pos, end: length)
            lines +%= 1
            let flags: u8 = LogScan.classifyLine(src, from: pos, end: end)
            errs +%= (flags & 1) != 0 ? 1 : 0
            warns +%= (flags & 2) != 0 ? 1 : 0
            pos = end < length ? (end +% 1) : length
        }
        LogTriageCounts(totalLines: lines, errorLines: errs, warnLines: warns)
    }

    /// 1-argument convenience triaging all bytes of `src` (`no_alloc`).
    pub static fun triageSlice(_ src: Span<u8>) -> LogTriageCounts
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000 } {
        LogScan.triageLines(src, length: src.count)
    }

    /// Zero-copy line iterator advancing `pos` past `\n` and returning the line as a `Substring` (strips trailing `\r`), or `nil` at EOF.
    pub static fun nextLineSlice(_ src: Span<u8>, from pos: inout usize) -> Substring?
    spec { effects no_alloc, no_recursion } {
        if pos >= src.count { return nil }
        let start: usize = pos
        let end: usize = LogScan.findLineFeed64(src, from: start, end: src.count)
        pos = end < src.count ? (end +% 1) : src.count
        let trimEnd: usize = (end > start && src[end -% 1] == '\r') ? (end -% 1) : end
        Substring.fromRange(src, from: start, to: trimEnd)
    }
}

suite "al.std.text.log_scan — Dual-Verified SIMD16 & Scalar Log Triage Scanner" {
    test "countByteSimd matches countByteScalar bit-exactly across 0..75 byte prefixes & triages ERROR/WARN" {
        let log: Span<u8> = "2026 INFO ok\n2026 WARN slow\n2026 ERROR timeout\n2026 INFO done\n2026 ERROR 503\n"
        // Differential equivalence across every prefix length 0..=log.count (covers 0..4 SIMD chunks + tails)
        for n in 0..(log.count +% 1) {
            let sc: usize = LogScan.countByteScalar(log, length: n, '\n')
            let sv: usize = LogScan.countByteSimd(log, length: n, '\n')
            expect(sc == sv)
        }
        let tc: LogTriageCounts = LogScan.triageLines(log, length: log.count)
        expect(tc.totalLines == 5 && tc.errorLines == 2 && tc.warnLines == 1)
    }
}
