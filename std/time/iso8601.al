/// RFC 3339 timestamps (`2026-12-13T16:25:20Z`, `…+01:00`, `….123Z`) to and from Unix seconds, years 0000–9999.
/// Fractional seconds are accepted and truncated; leap seconds (`:60`) are rejected, as POSIX time has none.
proven mod al.std.time.iso8601

use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream
use al.std.time.date

/// Why a timestamp could not be parsed.
pub enum TimestampError: Error, Sendable {
    case malformed
    case outOfRange

    /// Numeric `Error` code (`1..2`).
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self { case .malformed { 1 } case .outOfRange { 2 } }
    }

    /// Human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } {
        switch self { case .malformed { "malformed RFC 3339 timestamp" } case .outOfRange { "timestamp out of range" } }
    }
}

/// Apple/Swift-named `ISO8601` facade over `RFC3339` (`format`, `write`, `formatString`, `parse`).
pub struct ISO8601: Sendable {
    /// Minimum representable Unix timestamp in seconds (`0000-01-01T00:00:00Z`).
    @inline(always) pub static fun minimumSeconds() -> i64 spec { ensures result == -62167219200 } { RFC3339.minimumSeconds() }

    /// Maximum representable Unix timestamp in seconds (`9999-12-31T23:59:59Z`).
    @inline(always) pub static fun maximumSeconds() -> i64 spec { ensures result == 253402300799 } { RFC3339.maximumSeconds() }

    /// Writes `seconds` as `YYYY-MM-DDTHH:MM:SSZ` (20 bytes) at `output[position..]`; returns 20.
    @inline(always) pub static fun format(_ seconds: i64, output: inout Span<u8>, at position: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires seconds >= -62167219200 && seconds <= 253402300799
        requires position <= 1_000_000_000 && position + 20 <= output.count
        ensures result == 20
    } { RFC3339.format(seconds, &output, at: position) }

    /// Streams `seconds` as `YYYY-MM-DDTHH:MM:SSZ` directly into any `TextOutputStream` (0-alloc on `TextSpanSink`, works on `String` too!).
    pub static fun write(to out: inout some TextOutputStream, _ seconds: i64) -> bool
    spec { effects no_alloc, no_recursion } {
        guard seconds >= -62167219200, seconds <= 253402300799 else { return false }
        var buf = Span<u8>(stack: 20)
        let n: usize = RFC3339.format(seconds, &buf, at: 0)
        out.write(text: buf[0..n])
    }

    /// Formats `seconds` as an owned 20-byte RFC 3339 `String` (buffer-free; empty if out of range `0000..9999`).
    @inline(always) pub static fun formatString(_ seconds: i64) -> String { RFC3339.formatString(seconds) }

    /// Unix seconds of the RFC 3339 timestamp in `source` (no redundant `length:`).
    @inline(always) pub static fun parse(_ source: Span<u8>) throws(TimestampError) -> i64
    spec { effects no_alloc, no_recursion; requires source.count <= 1_000_000_000; ensures result >= -62167219200 && result <= 253402300799 } {
        try RFC3339.parseRange(source, length: source.count)
    }

    /// Unix seconds of the RFC 3339 timestamp in `source[0..length]`.
    @inline(always) pub static fun parse(_ source: Span<u8>, length: usize) throws(TimestampError) -> i64
    spec { effects no_alloc, no_recursion; requires length <= source.count && length <= 1_000_000_000; ensures result >= -62167219200 && result <= 253402300799 } {
        try RFC3339.parseRange(source, length: length)
    }
}

/// RFC 3339 timestamp formatter and parser (`YYYY-MM-DDTHH:MM:SSZ` / offset forms) over Unix seconds.
pub struct RFC3339: Sendable {
    /// Minimum representable Unix timestamp in seconds (`0000-01-01T00:00:00Z`).
    pub static fun minimumSeconds() -> i64
    spec { ensures result == -62167219200 } { -62167219200 }

    /// Maximum representable Unix timestamp in seconds (`9999-12-31T23:59:59Z`).
    pub static fun maximumSeconds() -> i64
    spec { ensures result == 253402300799 } { 253402300799 }

    /// Writes `seconds` as `YYYY-MM-DDTHH:MM:SSZ` (20 bytes) at `output[position..]`; returns 20.
    ///
    /// ```al
    /// var buf: Span<u8> = Span<u8>(capacity: 20)
    /// let n: usize = RFC3339.format(1700000000, &buf, at: 0)
    /// let parsed: i64 = do { try RFC3339.parse(buf, length: n) } catch _ { -1 }
    /// n == 20 && parsed == 1700000000
    /// ```
    pub static fun format(_ seconds: i64, output: inout Span<u8>, at position: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires seconds >= -62167219200 && seconds <= 253402300799
        requires position <= 1_000_000_000 && position + 20 <= output.count
        ensures result == 20
    } {
        let rawDays: i64 = seconds >= 0 ? seconds / 86400 : (seconds - 86399) / 86400
        let days: i64 = rawDays < -719528 ? -719528 : (rawDays > 2932896 ? 2932896 : rawDays)
        let timeOfDay: i32 = RFC3339.clamp(seconds -% days *% 86400, 86399)
        let date = CivilDate(days: days)
        RFC3339.writeFourDigits(&output, at: position, RFC3339.clamp(date.year, 9999))
        output[position + 4] = '-'
        RFC3339.writeTwoDigits(&output, at: position + 5, RFC3339.clamp(date.month as i64, 12))
        output[position + 7] = '-'
        RFC3339.writeTwoDigits(&output, at: position + 8, RFC3339.clamp(date.day as i64, 31))
        output[position + 10] = 'T'
        RFC3339.writeTwoDigits(&output, at: position + 11, timeOfDay / 3600)
        output[position + 13] = ':'
        RFC3339.writeTwoDigits(&output, at: position + 14, (timeOfDay / 60) % 60)
        output[position + 16] = ':'
        RFC3339.writeTwoDigits(&output, at: position + 17, timeOfDay % 60)
        output[position + 19] = 'Z'
        20
    }

    /// Streams `seconds` as RFC 3339 `YYYY-MM-DDTHH:MM:SSZ` directly into any `TextOutputStream` (`TextSpanSink`, `String`, `File`; zero caller scratch!).
    pub static fun write(to out: inout some TextOutputStream, _ seconds: i64) -> bool
    spec { effects no_alloc, no_recursion } {
        guard seconds >= -62167219200, seconds <= 253402300799 else { return false }
        var buf = Span<u8>(stack: 20)
        let n: usize = RFC3339.format(seconds, &buf, at: 0)
        out.write(text: buf[0..n])
    }

    /// Formats `seconds` as an owned 20-byte RFC 3339 `String` (buffer-free; empty if out of range `0000..9999`).
    pub static fun formatString(_ seconds: i64) -> String {
        var s = String(capacity: 20)
        guard seconds >= -62167219200, seconds <= 253402300799 else { return s }
        var buf = Span<u8>(stack: 20)
        let n: usize = RFC3339.format(seconds, &buf, at: 0)
        s.appendBytes(buf[0..n])
        s
    }

    private static fun clamp(_ value: i64, _ upperBound: i32) -> i32
    spec {
        effects no_alloc, no_recursion
        requires upperBound >= 0
        ensures result >= 0 && result <= upperBound
    } {
        value < 0 ? 0 : (value > (upperBound as i64) ? upperBound : value as i32)
    }

    private static fun writeTwoDigits(output: inout Span<u8>, at position: usize, _ value: i32)
    spec {
        effects no_alloc, no_recursion
        requires position <= output.count && output.count - position >= 2 && value >= 0 && value < 100
    } {
        output[position] = '0' +% ((value / 10) as u8)
        output[position + 1] = '0' +% ((value % 10) as u8)
    }

    private static fun writeFourDigits(output: inout Span<u8>, at position: usize, _ value: i32)
    spec {
        effects no_alloc, no_recursion
        requires position <= output.count && output.count - position >= 4 && value >= 0 && value < 10000
    } {
        RFC3339.writeTwoDigits(&output, at: position, value / 100)
        RFC3339.writeTwoDigits(&output, at: position + 2, value % 100)
    }

    /// Value of the `digitCount` decimal digits at `source[position..]`.
    private static fun parseDigits(_ source: Span<u8>, at position: usize, count digitCount: usize) throws(TimestampError) -> i32
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000_000 && digitCount <= 4 && position + digitCount <= source.count
        ensures result >= 0 && result < 10000
    } {
        var value: i32 = 0
        for index in 0..digitCount invariant value >= 0 && value < 10000 {
            let byte: u8 = source[position + index]
            if byte < '0' || byte > '9' {
                throw .malformed
            }
            value = (value % 1000) * 10 + ((byte - '0') as i32)
        }
        value
    }

    private static fun expectByte(_ source: Span<u8>, at position: usize, _ first: u8, or second: u8) throws(TimestampError)
    spec {
        effects no_alloc, no_recursion
        requires position < source.count
    } {
        if source[position] != first && source[position] != second {
            throw .malformed
        }
    }

    /// Unix seconds of the RFC 3339 timestamp in `source[0..length]`.
    pub static fun parse(_ source: Span<u8>, length: usize) throws(TimestampError) -> i64
    spec {
        effects no_alloc, no_recursion
        requires length <= source.count && length <= 1_000_000_000
        ensures result >= -62167219200 && result <= 253402300799
    } {
        try RFC3339.parseRange(source, length: length)
    }

    /// Unix seconds of the RFC 3339 timestamp in `source` (buffer-free convenience; no redundant `length:`).
    pub static fun parse(_ source: Span<u8>) throws(TimestampError) -> i64
    spec {
        effects no_alloc, no_recursion
        requires source.count <= 1_000_000_000
        ensures result >= -62167219200 && result <= 253402300799
    } {
        try RFC3339.parseRange(source, length: source.count)
    }

    /// Internal range parser backing `RFC3339.parse` and `ISO8601.parse` overloads.
    pub static fun parseRange(_ source: Span<u8>, length: usize) throws(TimestampError) -> i64
    spec {
        effects no_alloc, no_recursion
        requires length <= source.count && length <= 1_000_000_000
        ensures result >= -62167219200 && result <= 253402300799
    } {
        if length < 20 { throw .malformed }
        let days: i64 = try RFC3339.parseDate(source)
        let timeOfDay: i32 = try RFC3339.parseTime(source)
        let offset: i64 = try RFC3339.parseZoneOffset(source, length: length)
        let sec: i64 = days * 86400 + (timeOfDay as i64) - offset
        if sec < RFC3339.minimumSeconds() || sec > RFC3339.maximumSeconds() { throw .outOfRange }
        sec
    }

    /// Days since 1970-01-01 of the `YYYY-MM-DD` at `source[0..10]`.
    private static fun parseDate(_ source: Span<u8>) throws(TimestampError) -> i64
    spec {
        effects no_alloc, no_recursion
        requires source.count >= 20
        ensures result >= -719528 && result <= 2932896
    } {
        let year: i32 = try RFC3339.parseDigits(source, at: 0, count: 4)
        try RFC3339.expectByte(source, at: 4, '-', or: '-')
        let month: i32 = try RFC3339.parseDigits(source, at: 5, count: 2)
        try RFC3339.expectByte(source, at: 7, '-', or: '-')
        let day: i32 = try RFC3339.parseDigits(source, at: 8, count: 2)
        if month < 1 || month > 12 || day < 1 || day > 31 {
            throw .outOfRange
        }
        let date = CivilDate(year: year as i64, month: month as u32, day: day as u32)
        if !date.isValid {
            throw .outOfRange
        }
        let days: i64 = date.toDays()
        if days < -719528 || days > 2932896 {
            throw .outOfRange
        }
        days
    }

    /// Seconds into the day of the `THH:MM:SS` at `source[10..19]`.
    private static fun parseTime(_ source: Span<u8>) throws(TimestampError) -> i32
    spec {
        effects no_alloc, no_recursion
        requires source.count >= 20
        ensures result >= 0 && result < 86400
    } {
        try RFC3339.expectByte(source, at: 10, 'T', or: 't')
        let hour: i32 = try RFC3339.parseDigits(source, at: 11, count: 2)
        try RFC3339.expectByte(source, at: 13, ':', or: ':')
        let minute: i32 = try RFC3339.parseDigits(source, at: 14, count: 2)
        try RFC3339.expectByte(source, at: 16, ':', or: ':')
        let second: i32 = try RFC3339.parseDigits(source, at: 17, count: 2)
        if hour > 23 || minute > 59 || second > 59 {
            throw .outOfRange
        }
        hour * 3600 + minute * 60 + second
    }

    /// Index just past the optional `.digits` fraction that follows the seconds (always `< length`).
    private static fun skipFraction(_ source: Span<u8>, length: usize) throws(TimestampError) -> usize
    spec {
        effects no_alloc, no_recursion
        requires length <= source.count && length <= 1_000_000_000 && length >= 20
        ensures result >= 19 && result < length
    } {
        var position: usize = 19
        if source[position] == '.' {
            position += 1
            let fractionStart: usize = position
            while position < length && source[position] >= '0' && source[position] <= '9' invariant position >= 20 && position <= length limit length - position {
                position += 1
            }
            if position == fractionStart {
                throw .malformed
            }
        }
        if position >= length {
            throw .malformed
        }
        position
    }

    /// Seconds east of UTC from the zone suffix after the (optional) fraction: `Z` or `±HH:MM`.
    private static fun parseZoneOffset(_ source: Span<u8>, length: usize) throws(TimestampError) -> i64
    spec {
        effects no_alloc, no_recursion
        requires length <= source.count && length <= 1_000_000_000 && length >= 20
        ensures result >= -86400 && result <= 86400
    } {
        let position: usize = try RFC3339.skipFraction(source, length: length)
        if source[position] == 'Z' || source[position] == 'z' {
            if position + 1 != length {
                throw .malformed
            }
            return 0
        }
        if position + 6 != length || (source[position] != '+' && source[position] != '-') || source[position + 3] != ':' {
            throw .malformed
        }
        let offsetHours: i32 = try RFC3339.parseDigits(source, at: position + 1, count: 2)
        let offsetMinutes: i32 = try RFC3339.parseDigits(source, at: position + 4, count: 2)
        if offsetHours > 23 || offsetMinutes > 59 {
            throw .outOfRange
        }
        let offsetSeconds = (offsetHours * 3600 + offsetMinutes * 60) as i64
        source[position] == '-' ? -offsetSeconds : offsetSeconds
    }
}

suite "RFC 3339" {
    test "format known instants" {
        var output = Span<u8>(stack: 20)
        let written: usize = RFC3339.format(1797178520, &output, at: 0)
        var epoch = Span<u8>(stack: 20)
        let _epochWritten: usize = RFC3339.format(-1, &epoch, at: 0)
        let expected: Span<u8> = "2026-12-13T16:15:20Z"
        let expectedEpoch: Span<u8> = "1969-12-31T23:59:59Z"
        var matches: bool = written == 20
        for index in 0..20 {
            if output[index] != expected[index] || epoch[index] != expectedEpoch[index] {
                matches = false
            }
        }
        expect(matches)
    }

    throws test "parse round trips format and honours offsets and fractions" {
        var buffer = Span<u8>(stack: 32)
        let sampleSeconds: i64 = 1797178520
        let _written: usize = RFC3339.format(sampleSeconds, &buffer, at: 0)
        let parsed: i64 = try RFC3339.parse(buffer, length: 20)
        let offsetSample: Span<u8> = "2026-12-13T17:15:20.987+01:00"
        let shifted: i64 = try RFC3339.parse(offsetSample, length: offsetSample.count)
        expect(parsed == sampleSeconds)
        expect(shifted == sampleSeconds)
    }

    test "malformed and out-of-range timestamps are rejected" {
        let badDayBytes: Span<u8> = "2026-02-30T10:00:00Z"
        let invalidDay: bool = do {
            let _seconds: i64 = try RFC3339.parse(badDayBytes, length: badDayBytes.count)
            false
        } catch _ {
            true
        }
        let badSepBytes: Span<u8> = "2026-02-10 10:00:00Z"
        let invalidSeparator: bool = do {
            let _seconds: i64 = try RFC3339.parse(badSepBytes, length: badSepBytes.count)
            false
        } catch _ {
            true
        }
        expect(invalidDay)
        expect(invalidSeparator)
    }

    throws test "leap day 2024-02-29 parses while non-leap 2023-02-29 fails & negative offset shifts forward" {
        let leapOk: Span<u8> = "2024-02-29T12:00:00Z"
        let tLeap: i64 = try RFC3339.parse(leapOk, length: leapOk.count)
        let negOff: Span<u8> = "2024-02-29T07:00:00-05:00"
        let tNeg: i64 = try RFC3339.parse(negOff, length: negOff.count)
        let nonLeap: Span<u8> = "2023-02-29T12:00:00Z"
        let nonLeapRej: bool = do {
            let _s: i64 = try RFC3339.parse(nonLeap, length: nonLeap.count)
            false
        } catch _ { true }
        expect(tLeap == tNeg && nonLeapRej)
    }

    throws test "ISO8601.write, formatString & 1-arg parse work buffer-free with 0 leaks" {
        var sinkBuf = Span<u8>(stack: 32)
        var sink = TextSpanSink(buffer: sinkBuf)
        expect(ISO8601.write(to: &sink, 1797178520) && sink.written == b"2026-12-13T16:15:20Z")
        var strSink = String(capacity: 24)
        expect(ISO8601.write(to: &strSink, 1797178520) && strSink.utf8 == b"2026-12-13T16:15:20Z")
        strSink.release()
        let owned: String = ISO8601.formatString(1797178520)
        expect(owned.utf8 == b"2026-12-13T16:15:20Z" && (try ISO8601.parse(owned.utf8)) == 1797178520)
        owned.release()
        expect(!ISO8601.write(to: &sink, 999_999_999_999))
    }
}
