/// RFC 3339 timestamps (`2026-12-13T16:25:20Z`, `…+01:00`, `….123Z`) to and from Unix seconds, years 0000–9999.
/// Fractional seconds are accepted and truncated; leap seconds (`:60`) are rejected, as POSIX time has none.
proven mod al.std.time.rfc3339

use al.std.time.civil

/// Why a timestamp could not be parsed.
pub enum TimestampError {
    case malformed
    case out_of_range
}

pub struct Rfc3339 {
    /// Seconds of 0000-01-01T00:00:00Z and of 9999-12-31T23:59:59Z.
    pub fun min_seconds() -> i64
    spec { ensures result == -62167219200 } { -62167219200 }

    pub fun max_seconds() -> i64
    spec { ensures result == 253402300799 } { 253402300799 }

    /// Writes `seconds` as `YYYY-MM-DDTHH:MM:SSZ` (20 bytes) at `out[pos..]`; returns 20.
    pub fun format(_ seconds: i64, mut out: Span<u8>, at pos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires seconds >= -62167219200 && seconds <= 253402300799
        requires pos <= 1_000_000_000 && pos + 20 <= out.len
        ensures  result == 20
    } {
        // Floor division; the clamps are no-ops for the required range and keep the proof in 32-bit arithmetic.
        let raw_days: i64 = seconds >= 0 ? seconds / 86400 : (seconds - 86399) / 86400
        let days: i64 = raw_days < -719528 ? -719528 : (raw_days > 2932896 ? 2932896 : raw_days)
        let tod: i32 = Rfc3339.clamp(seconds -% days *% 86400, 86399)
        let date: CivilDate = CivilDate.from_days(days)
        // The seconds range implies years 0–9999; the clamps state that to the verifier, which cannot see it
        // through `from_days`.
        Rfc3339.put4(mut out, at: pos, Rfc3339.clamp(date.year, 9999))
        out[pos + 4] = 45
        Rfc3339.put2(mut out, at: pos + 5, Rfc3339.clamp(date.month as i64, 12))
        out[pos + 7] = 45
        Rfc3339.put2(mut out, at: pos + 8, Rfc3339.clamp(date.day as i64, 31))
        out[pos + 10] = 84
        Rfc3339.put2(mut out, at: pos + 11, tod / 3600)
        out[pos + 13] = 58
        Rfc3339.put2(mut out, at: pos + 14, (tod / 60) % 60)
        out[pos + 16] = 58
        Rfc3339.put2(mut out, at: pos + 17, tod % 60)
        out[pos + 19] = 90
        20
    }

    private fun clamp(_ v: i64, _ hi: i32) -> i32
    spec {
        effects no_alloc, no_recursion
        requires hi >= 0
        ensures  result >= 0 && result <= hi
    } {
        v < 0 ? 0 : (v > (hi as i64) ? hi : v as i32)
    }

    private fun put2(mut out: Span<u8>, at pos: usize, _ v: i32)
    spec {
        effects no_alloc, no_recursion
        requires pos <= out.len && out.len - pos >= 2 && v >= 0 && v < 100
    } {
        out[pos] = (48 + v / 10) as u8
        out[pos + 1] = (48 + v % 10) as u8
    }

    private fun put4(mut out: Span<u8>, at pos: usize, _ v: i32)
    spec {
        effects no_alloc, no_recursion
        requires pos <= out.len && out.len - pos >= 4 && v >= 0 && v < 10000
    } {
        Rfc3339.put2(mut out, at: pos, v / 100)
        Rfc3339.put2(mut out, at: pos + 2, v % 100)
    }

    /// Value of the `n` decimal digits at `src[pos..]`.
    private fun digits(_ src: Span<u8>, at pos: usize, count n: usize) throws(TimestampError) -> i32
    spec {
        effects no_alloc, no_recursion
        requires pos <= 1_000_000_000 && n <= 4 && pos + n <= src.len
        ensures  result >= 0 && result < 10000
    } {
        var v: i32 = 0
        for k in 0..n invariant v >= 0 && v < 10000 {
            let c: u8 = src[pos + k]
            if c < 48 || c > 57 { throw TimestampError.malformed }
            v = (v % 1000) * 10 + ((c - 48) as i32)
        }
        v
    }

    private fun expect(_ src: Span<u8>, at pos: usize, _ a: u8, or b: u8) throws(TimestampError)
    spec {
        effects no_alloc, no_recursion
        requires pos < src.len
    } {
        if src[pos] != a && src[pos] != b { throw TimestampError.malformed }
    }

    /// Unix seconds of the RFC 3339 timestamp in `src[0..count]`.
    pub fun parse(_ src: Span<u8>, len count: usize) throws(TimestampError) -> i64
    spec {
        effects no_alloc, no_recursion
        requires count <= src.len && count <= 1_000_000_000
    } {
        if count < 20 { throw TimestampError.malformed }
        let days: i64 = try Rfc3339.parse_date(src)
        let tod: i32 = try Rfc3339.parse_time(src)
        let offset: i64 = try Rfc3339.zone_offset(src, len: count)
        days * 86400 + (tod as i64) - offset
    }

    /// Days since 1970-01-01 of the `YYYY-MM-DD` at `src[0..10]`.
    private fun parse_date(_ src: Span<u8>) throws(TimestampError) -> i64
    spec {
        effects no_alloc, no_recursion
        requires src.len >= 20
        ensures  result >= -719528 && result <= 2932896
    } {
        let year: i32 = try Rfc3339.digits(src, at: 0, count: 4)
        try Rfc3339.expect(src, at: 4, 45, or: 45)
        let month: i32 = try Rfc3339.digits(src, at: 5, count: 2)
        try Rfc3339.expect(src, at: 7, 45, or: 45)
        let day: i32 = try Rfc3339.digits(src, at: 8, count: 2)
        if month < 1 || month > 12 || day < 1 || day > 31 { throw TimestampError.out_of_range }
        let date: CivilDate = CivilDate(year: year as i64, month: month as u32, day: day as u32)
        if !date.is_valid() { throw TimestampError.out_of_range }
        let days: i64 = date.to_days()
        if days < -719528 || days > 2932896 { throw TimestampError.out_of_range }
        days
    }

    /// Seconds into the day of the `THH:MM:SS` at `src[10..19]`.
    private fun parse_time(_ src: Span<u8>) throws(TimestampError) -> i32
    spec {
        effects no_alloc, no_recursion
        requires src.len >= 20
        ensures  result >= 0 && result < 86400
    } {
        try Rfc3339.expect(src, at: 10, 84, or: 116)
        let hour: i32 = try Rfc3339.digits(src, at: 11, count: 2)
        try Rfc3339.expect(src, at: 13, 58, or: 58)
        let minute: i32 = try Rfc3339.digits(src, at: 14, count: 2)
        try Rfc3339.expect(src, at: 16, 58, or: 58)
        let second: i32 = try Rfc3339.digits(src, at: 17, count: 2)
        if hour > 23 || minute > 59 || second > 59 { throw TimestampError.out_of_range }
        hour * 3600 + minute * 60 + second
    }

    /// Index just past the optional `.digits` fraction that follows the seconds (always `< count`).
    private fun skip_fraction(_ src: Span<u8>, len count: usize) throws(TimestampError) -> usize
    spec {
        effects no_alloc, no_recursion
        requires count <= src.len && count <= 1_000_000_000 && count >= 20
        ensures  result >= 19 && result < count
    } {
        var p: usize = 19
        if src[p] == 46 {
            p += 1
            let frac_start: usize = p
            for p < count && src[p] >= 48 && src[p] <= 57 invariant p >= 20 && p <= count limit count - p { p += 1 }
            if p == frac_start { throw TimestampError.malformed }
        }
        if p >= count { throw TimestampError.malformed }
        p
    }

    /// Seconds east of UTC from the zone suffix after the (optional) fraction: `Z` or `±HH:MM`.
    private fun zone_offset(_ src: Span<u8>, len count: usize) throws(TimestampError) -> i64
    spec {
        effects no_alloc, no_recursion
        requires count <= src.len && count <= 1_000_000_000 && count >= 20
        ensures  result >= -86400 && result <= 86400
    } {
        let p: usize = try Rfc3339.skip_fraction(src, len: count)
        if src[p] == 90 || src[p] == 122 {
            if p + 1 != count { throw TimestampError.malformed }
            return 0
        }
        if p + 6 != count || (src[p] != 43 && src[p] != 45) || src[p + 3] != 58 { throw TimestampError.malformed }
        let oh: i32 = try Rfc3339.digits(src, at: p + 1, count: 2)
        let om: i32 = try Rfc3339.digits(src, at: p + 4, count: 2)
        if oh > 23 || om > 59 { throw TimestampError.out_of_range }
        let off: i64 = (oh * 3600 + om * 60) as i64
        src[p] == 45 ? -off : off
    }
}

suite "RFC 3339" {
    test "format known instants" {
        var out: Span<u8> = StackBuf.alloc(20)
        let n: usize = Rfc3339.format(1797178520, mut out, at: 0)  // 2026-12-13T16:15:20Z
        var epoch: Span<u8> = StackBuf.alloc(20)
        let _m: usize = Rfc3339.format(-1, mut epoch, at: 0)  // 1969-12-31T23:59:59Z
        n == 20 && out[0] == 50 && out[3] == 54 && out[5] == 49 && out[6] == 50 && out[8] == 49 && out[9] == 51
            && out[11] == 49 && out[12] == 54 && out[14] == 49 && out[15] == 53 && out[19] == 90
            && epoch[2] == 54 && epoch[3] == 57 && epoch[11] == 50 && epoch[12] == 51 && epoch[18] == 57
    }

    throws test "parse round trips format and honours offsets and fractions" {
        var buf: Span<u8> = StackBuf.alloc(32)
        let samples: i64 = 1797178520
        let _n: usize = Rfc3339.format(samples, mut buf, at: 0)
        let back: i64 = try Rfc3339.parse(buf, len: 20)
        // "2026-12-13T17:15:20.987+01:00" is the same instant
        let text: Str = "2026-12-13T17:15:20.987+01:00"
        var off: Span<u8> = StackBuf.alloc(29)
        for i in 0..29 { off[i] = RawBuf.str_byte(text, at: i) }
        let shifted: i64 = try Rfc3339.parse(off, len: 29)
        back == samples && shifted == samples
    }

    test "malformed and out-of-range timestamps are rejected" {
        let bad: Str = "2026-02-30T10:00:00Z"
        var b: Span<u8> = StackBuf.alloc(20)
        for i in 0..20 { b[i] = RawBuf.str_byte(bad, at: i) }
        let invalid_day: bool = do {
            let _s: i64 = try Rfc3339.parse(b, len: 20)
            false
        } catch _ {
            true
        }
        b[9] = 49  // 2026-02-31 -> still invalid; now break the separator
        b[10] = 32
        let bad_sep: bool = do {
            let _s: i64 = try Rfc3339.parse(b, len: 20)
            false
        } catch _ {
            true
        }
        invalid_day && bad_sep
    }
}
