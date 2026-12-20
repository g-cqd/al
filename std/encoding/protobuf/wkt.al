// style:disable:file lint file_length -- RFC 3339 Timestamp + Duration codec kept cohesive
/// Proto3 Well-Known Types (`google.protobuf.Timestamp`, `google.protobuf.Duration`)
/// and RFC 3339 parser/formatter (port of `AemiProtobufJSON`'s `ProtoJSONTime`).
proven mod al.std.encoding.protobuf.wkt

use al.std.core.bytes
use al.std.encoding.json.builder
use al.std.time.date

/// Parsed `google.protobuf.Timestamp` or `google.protobuf.Duration`.
pub struct ProtoTime: Sendable {
    /// `true` iff parsing succeeded and values are within protobuf WKT bounds.
    pub let ok: bool
    /// Whole seconds (UTC epoch for Timestamp; signed seconds for Duration).
    pub let seconds: i64
    /// Sub-second nanoseconds (`0..<1e9` for Timestamp; same sign as `seconds` for Duration).
    pub let nanos: i32
}

/// Proto3 Well-Known Types codec (`Timestamp` & `Duration`).
pub struct ProtoWKT: Sendable {
    /// Minimum valid `google.protobuf.Timestamp` seconds (`0001-01-01T00:00:00Z`).
    pub static let minTimestampSeconds: i64 = -62_135_596_800
    /// Maximum valid `google.protobuf.Timestamp` seconds (`9999-12-31T23:59:59Z`).
    pub static let maxTimestampSeconds: i64 = 253_402_300_799
    /// Maximum magnitude of `google.protobuf.Duration` seconds (`+-10,000` years).
    pub static let maxDurationSeconds: i64 = 315_576_000_000

    private static fun failTime() -> ProtoTime
    spec { effects no_alloc, no_recursion } {
        ProtoTime(ok: false, seconds: 0, nanos: 0)
    }

    private static fun parseFixedDigits(_ buf: Span<u8>, at start: usize, count: usize) -> i64
    spec {
        effects no_alloc, no_recursion
        requires count >= 1 && count <= 9 && start <= buf.count && count <= buf.count - start && buf.count <= 1_000_000_000
    } {
        var v: i64 = 0
        for i in 0..count invariant v >= 0 && v <= 999_999_999 {
            let b: u8 = buf[start + i]
            if b < 48 || b > 57 || v > 99_999_999 {
                return -1
            }
            v = v * 10 + ((b - 48) as i64)
        }
        v
    }

    private static fun scaleNanos(_ v: i64, digits: usize) -> i64
    spec {
        effects no_alloc, no_recursion
        requires v >= 0 && v <= 999_999_999 && digits <= 9
        ensures result >= 0 && result <= 999_999_999
    } {
        var scaled: i64 = v
        for _ in digits..9 invariant scaled >= 0 && scaled <= 999_999_999 {
            if scaled <= 99_999_999 {
                scaled = scaled * 10
            }
        }
        scaled
    }

    private static fun parseFractionDigits(_ buf: Span<u8>, at start: usize, end limit: usize, out: inout Span<i64>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 && out.count >= 2
    } {
        var p: usize = start
        var v: i64 = 0
        var digits: i64 = 0
        for p < limit invariant p >= start && p <= limit && v >= 0 && v <= 999_999_999 && digits >= 0 && digits <= 10 limit limit - p + 1 {
            let b: u8 = buf[p]
            if b < 48 || b > 57 {
                break
            }
            if digits >= 9 || v > 99_999_999 {
                out[0] = -1
                return p
            }
            v = v * 10 + ((b - 48) as i64)
            digits = digits + 1
            p = p + 1
        }
        out[0] = v
        out[1] = digits
        p
    }

    private static fun parseFraction(_ buf: Span<u8>, at start: usize, end limit: usize, nextOut: inout Span<usize>) -> i64
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 && nextOut.count >= 1
    } {
        if start >= limit || buf[start] != 46 {
            nextOut[0] = start
            return 0
        }
        var res = Span<i64>(capacity: 2)
        let p: usize = ProtoWKT.parseFractionDigits(buf, at: start + 1, end: limit, inout res)
        if res[0] < 0 || res[0] > 999_999_999 || res[1] <= 0 || res[1] > 9 {
            return -1
        }
        nextOut[0] = p
        ProtoWKT.scaleNanos(res[0], digits: res[1] as usize)
    }

    private static fun parseSignedOffset(_ buf: Span<u8>, at start: usize, negative: bool) -> i64
    spec {
        effects no_alloc, no_recursion
        requires start <= 1_000_000_000 && start + 6 <= buf.count && buf.count <= 1_000_000_000
    } {
        if buf[start + 3] != 58 {
            return 999_999
        }
        let hh: i64 = ProtoWKT.parseFixedDigits(buf, at: start + 1, count: 2)
        let mm: i64 = ProtoWKT.parseFixedDigits(buf, at: start + 4, count: 2)
        if hh < 0 || hh > 23 || mm < 0 || mm > 59 {
            return 999_999
        }
        let total: i64 = (hh * 60 + mm) * 60
        negative ? (0 - total) : total
    }

    private static fun parseTimezone(_ buf: Span<u8>, at start: usize, end limit: usize) -> i64
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        if start >= limit {
            return 999_999
        }
        let c: u8 = buf[start]
        if c == 90 || c == 122 {
            return start + 1 == limit ? 0 : 999_999
        }
        if (c == 43 || c == 45) && start + 6 == limit {
            return ProtoWKT.parseSignedOffset(buf, at: start, negative: c == 45)
        }
        999_999
    }

    private static fun hasTimestampSeparators(_ buf: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires buf.count >= 19
    } {
        buf[4] == 45 && buf[7] == 45 && buf[10] == 84 && buf[13] == 58 && buf[16] == 58
    }

    private static fun parseClockParts(_ buf: Span<u8>, out: inout Span<i64>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires buf.count >= 19 && buf.count <= 1_000_000_000 && out.count >= 6
    } {
        let hour: i64 = ProtoWKT.parseFixedDigits(buf, at: 11, count: 2)
        let minute: i64 = ProtoWKT.parseFixedDigits(buf, at: 14, count: 2)
        let second: i64 = ProtoWKT.parseFixedDigits(buf, at: 17, count: 2)
        if hour < 0 || hour > 23 || minute < 0 || minute > 59 || second < 0 || second > 59 {
            return false
        }
        out[3] = hour
        out[4] = minute
        out[5] = second
        true
    }

    private static fun parseDateParts(_ buf: Span<u8>, out: inout Span<i64>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires buf.count >= 19 && buf.count <= 1_000_000_000 && out.count >= 6
    } {
        if !ProtoWKT.hasTimestampSeparators(buf) {
            return false
        }
        let year: i64 = ProtoWKT.parseFixedDigits(buf, at: 0, count: 4)
        let month: i64 = ProtoWKT.parseFixedDigits(buf, at: 5, count: 2)
        let day: i64 = ProtoWKT.parseFixedDigits(buf, at: 8, count: 2)
        if year < 1 || year > 9999 || month < 1 || month > 12 {
            return false
        }
        if day < 1 || day > (CalendarDate.daysInMonth(year, month as u32) as i64) {
            return false
        }
        out[0] = year
        out[1] = month
        out[2] = day
        ProtoWKT.parseClockParts(buf, inout out)
    }

    private static fun isValidCivil(_ ymd: Span<i64>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires ymd.count >= 3
        ensures !result || (ymd[0] >= 1 && ymd[0] <= 9999 && ymd[1] >= 1 && ymd[1] <= 12 && ymd[2] >= 1 && ymd[2] <= 31)
    } {
        ymd[0] >= 1 && ymd[0] <= 9999 && ymd[1] >= 1 && ymd[1] <= 12 && ymd[2] >= 1 && ymd[2] <= 31
    }

    private static fun isValidClock(_ parts: Span<i64>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires parts.count >= 6
        ensures !result || (parts[3] >= 0 && parts[3] <= 23 && parts[4] >= 0 && parts[4] <= 59 && parts[5] >= 0 && parts[5] <= 59)
    } {
        parts[3] >= 0 && parts[3] <= 23 && parts[4] >= 0 && parts[4] <= 59 && parts[5] >= 0 && parts[5] <= 59
    }

    private static fun parseTimestampValid(_ buf: Span<u8>, length n: usize, _ parts: Span<i64>) -> ProtoTime
    spec {
        effects no_alloc, no_recursion
        requires n >= 20 && n <= buf.count && buf.count <= 1_000_000_000 && parts.count >= 6
        requires parts[0] >= 1 && parts[0] <= 9999 && parts[1] >= 1 && parts[1] <= 12 && parts[2] >= 1 && parts[2] <= 31
        requires parts[3] >= 0 && parts[3] <= 23 && parts[4] >= 0 && parts[4] <= 59 && parts[5] >= 0 && parts[5] <= 59
    } {
        var nextPos = Span<usize>(capacity: 1)
        let nanos: i64 = ProtoWKT.parseFraction(buf, at: 19, end: n, inout nextPos)
        if nanos < 0 || nanos > 999_999_999 || nextPos[0] >= n {
            return ProtoWKT.failTime()
        }
        let tzOffset: i64 = ProtoWKT.parseTimezone(buf, at: nextPos[0], end: n)
        if tzOffset < -86_400 || tzOffset > 86_400 {
            return ProtoWKT.failTime()
        }
        ProtoWKT.assembleTimestamp(parts, nanos: nanos as i32, tzOffset: tzOffset)
    }

    private static fun assembleTimestamp(_ parts: Span<i64>, nanos: i32, tzOffset: i64) -> ProtoTime
    spec {
        effects no_alloc, no_recursion
        requires parts.count >= 6 && tzOffset >= -86_400 && tzOffset <= 86_400
        requires parts[0] >= 1 && parts[0] <= 9999 && parts[1] >= 1 && parts[1] <= 12 && parts[2] >= 1 && parts[2] <= 31
        requires parts[3] >= 0 && parts[3] <= 23 && parts[4] >= 0 && parts[4] <= 59 && parts[5] >= 0 && parts[5] <= 59
    } {
        let days: i64 = CalendarDate(year: parts[0], month: parts[1] as u32, day: parts[2] as u32).toDays()
        if days < -1_000_000 || days > 4_000_000 {
            return ProtoWKT.failTime()
        }
        let sec: i64 = days * 86_400 + (parts[3] * 3600 + parts[4] * 60 + parts[5]) - tzOffset
        if sec < ProtoWKT.minTimestampSeconds || sec > ProtoWKT.maxTimestampSeconds {
            return ProtoWKT.failTime()
        }
        ProtoTime(ok: true, seconds: sec, nanos: nanos)
    }

    /// Parses an RFC 3339 `google.protobuf.Timestamp` string `buf[0..n)` (years 1..9999, 0..9 fractional digits, `Z` or `+-HH:MM`).
    pub static fun parseTimestamp(_ buf: Span<u8>, length n: usize) -> ProtoTime
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.count && buf.count <= 1_000_000_000
    } {
        if n < 20 {
            return ProtoWKT.failTime()
        }
        var parts = Span<i64>(capacity: 6)
        if !ProtoWKT.parseDateParts(buf, inout parts) {
            return ProtoWKT.failTime()
        }
        if !ProtoWKT.isValidCivil(parts) || !ProtoWKT.isValidClock(parts) {
            return ProtoWKT.failTime()
        }
        ProtoWKT.parseTimestampValid(buf, length: n, parts)
    }

    private static fun parseWholeSeconds(_ buf: Span<u8>, from start: usize, end limit: usize, nextOut: inout Span<usize>) -> i64
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 && nextOut.count >= 1
    } {
        var p: usize = start
        var whole: i64 = 0
        for p < limit && buf[p] >= 48 && buf[p] <= 57 invariant p >= start && p <= limit && whole >= 0 && whole <= 1_000_000_000_000 limit limit - p + 1 {
            if p - start >= 12 || whole > 99_999_999_999 {
                return -1
            }
            whole = whole * 10 + ((buf[p] - 48) as i64)
            p = p + 1
        }
        nextOut[0] = p
        p == start ? -1 : whole
    }

    /// Parses a `google.protobuf.Duration` string `buf[0..n)` (`[-]S[.f...]s` within +-10,000 years).
    pub static fun parseDuration(_ buf: Span<u8>, length n: usize) -> ProtoTime
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.count && buf.count <= 1_000_000_000
    } {
        if n < 2 || buf[n - 1] != 115 {
            return ProtoWKT.failTime()
        }
        let end: usize = n - 1
        let neg: bool = buf[0] == 45
        var nextPos = Span<usize>(capacity: 1)
        let whole: i64 = ProtoWKT.parseWholeSeconds(buf, from: neg ? 1 : 0, end: end, inout nextPos)
        if whole < 0 || whole > ProtoWKT.maxDurationSeconds || nextPos[0] > end {
            return ProtoWKT.failTime()
        }
        let nanos: i64 = ProtoWKT.parseFraction(buf, at: nextPos[0], end: end, inout nextPos)
        if nanos < 0 || nanos > 999_999_999 || nextPos[0] != end {
            return ProtoWKT.failTime()
        }
        ProtoTime(ok: true, seconds: neg ? (0 - whole) : whole, nanos: (neg ? (0 - nanos) : nanos) as i32)
    }

    private static fun putPadded(out: inout Span<u8>, at cursor: usize, value: i64, digits: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires value >= 0 && value <= 999_999_999 && digits >= 1 && digits <= 9
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if cursor > out.count || digits > out.count - cursor {
            return out.count + 1
        }
        var v: i64 = value
        for k in 0..digits invariant v >= 0 {
            let d: i64 = v % 10
            out[cursor + (digits - 1 - k)] = (d as u8) + 48
            v = v / 10
        }
        cursor + digits
    }

    private static fun formatNanos(out: inout Span<u8>, at cursor: usize, nanos: i32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nanos >= 0 && nanos < 1_000_000_000 && cursor <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if nanos == 0 {
            return cursor
        }
        let o: usize = JSONBuilder.byte(inout out, at: cursor, 46)
        if o > out.count {
            return out.count + 1
        }
        if nanos % 1_000_000 == 0 {
            return ProtoWKT.putPadded(inout out, at: o, value: (nanos / 1_000_000) as i64, digits: 3)
        }
        if nanos % 1_000 == 0 {
            return ProtoWKT.putPadded(inout out, at: o, value: (nanos / 1_000) as i64, digits: 6)
        }
        ProtoWKT.putPadded(inout out, at: o, value: nanos as i64, digits: 9)
    }

    private static fun formatDateClock(out: inout Span<u8>, _ ymd: Span<i64>, rem: i64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires ymd.count >= 3 && ymd[0] >= 1 && ymd[0] <= 9999 && ymd[1] >= 1 && ymd[1] <= 12 && ymd[2] >= 1 && ymd[2] <= 31
        requires rem >= 0 && rem < 86_400 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var o: usize = ProtoWKT.putPadded(inout out, at: 0, value: ymd[0], digits: 4)
        o = JSONBuilder.byte(inout out, at: o, 45)
        o = ProtoWKT.putPadded(inout out, at: o, value: ymd[1], digits: 2)
        o = JSONBuilder.byte(inout out, at: o, 45)
        o = ProtoWKT.putPadded(inout out, at: o, value: ymd[2], digits: 2)
        o = JSONBuilder.byte(inout out, at: o, 84)
        o = ProtoWKT.putPadded(inout out, at: o, value: rem / 3600, digits: 2)
        o = JSONBuilder.byte(inout out, at: o, 58)
        o = ProtoWKT.putPadded(inout out, at: o, value: (rem / 60) % 60, digits: 2)
        o = JSONBuilder.byte(inout out, at: o, 58)
        let end: usize = ProtoWKT.putPadded(inout out, at: o, value: rem % 60, digits: 2)
        end > out.count ? (out.count + 1) : end
    }

    private static fun formatCheckedTimestamp(days: i64, rem: i64, nanos: i32, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires days >= -719_468 && days <= 3_000_000 && rem >= 0 && rem < 86_400
        requires nanos >= 0 && nanos < 1_000_000_000 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var ymd = Span<i64>(capacity: 3)
        let dt: CalendarDate = CalendarDate(days: days)
        ymd[0] = dt.year
        ymd[1] = dt.month as i64
        ymd[2] = dt.day as i64
        if !ProtoWKT.isValidCivil(ymd) {
            return out.count + 1
        }
        var o: usize = ProtoWKT.formatDateClock(inout out, ymd, rem: rem)
        if o > out.count {
            return out.count + 1
        }
        o = ProtoWKT.formatNanos(inout out, at: o, nanos: nanos)
        if o > out.count {
            return out.count + 1
        }
        JSONBuilder.byte(inout out, at: o, 90)
    }

    /// Formats `google.protobuf.Timestamp` as canonical UTC RFC 3339 (`YYYY-MM-DDTHH:MM:SS[.fff|.ffffff|.fffffffff]Z`).
    /// Returns bytes written or `out.count + 1` on invalid range / overflow.
    pub static fun formatTimestamp(seconds: i64, nanos: i32, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if seconds < ProtoWKT.minTimestampSeconds || seconds > ProtoWKT.maxTimestampSeconds {
            return out.count + 1
        }
        if nanos < 0 || nanos >= 1_000_000_000 {
            return out.count + 1
        }
        let days: i64 = seconds >= 0 ? (seconds / 86_400) : ((seconds - 86_399) / 86_400)
        let rem: i64 = seconds - days * 86_400
        if days < -719_468 || days > 3_000_000 || rem < 0 || rem >= 86_400 {
            return out.count + 1
        }
        ProtoWKT.formatCheckedTimestamp(days: days, rem: rem, nanos: nanos, inout out)
    }
}

test "ProtoWKT round-trips RFC 3339 Timestamps and Duration at epoch, leap year, and fractional precision" {
    let ts: Span<u8> = "2024-02-29T23:59:59.123Z"
    let parsed: ProtoTime = ProtoWKT.parseTimestamp(ts, length: ts.count)
    var out = Span<u8>(capacity: 64)
    let n: usize = ProtoWKT.formatTimestamp(seconds: parsed.seconds, nanos: parsed.nanos, inout out)
    let dur: Span<u8> = "-12.5s"
    let pd: ProtoTime = ProtoWKT.parseDuration(dur, length: dur.count)
    let bad: Span<u8> = "2023-02-29T00:00:00Z"
    parsed.ok && parsed.nanos == 123_000_000 && n == ts.count && Bytes.equals(out, at: 0, len: n, ts)
        && pd.ok && pd.seconds == -12 && pd.nanos == -500_000_000
        && !ProtoWKT.parseTimestamp(bad, length: bad.count).ok
}
