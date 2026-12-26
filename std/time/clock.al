/// Monotonic nanosecond clock, POSIX epoch seconds, and RFC 9110 IMF-fixdate formatter (`proven`).
///
/// ```al
/// var out = Span<u8>(stack: 32)
/// let n: usize = Clock.formatIMFFixdate(0, &out)
/// expect(n == 29 && out[0] == 'T' && out[1] == 'h' && out[2] == 'u')
/// ```
proven mod al.std.time.clock

/// Direct POSIX OS time syscalls (zero C wrapper; works on macOS, iOS, and Linux).
target(posix)
native fun clock_gettime(_ clockIdentifier: i32, timespec: inout Span<u64>) -> i32
target(posix)
native fun time(_ timeLocation: i64) -> i64

/// Monotonic nanosecond clock and zero-allocation RFC 9110 HTTP-date formatter.
pub struct Clock: Sendable {
    /// Monotonic nanosecond timer (`CLOCK_UPTIME_RAW` = 8 on Darwin, `CLOCK_MONOTONIC` = 1 on Linux).
    pub static fun nowNanoseconds() -> u64
    spec { effects io.clock, no_alloc, no_recursion } {
        if Target.arch == .wasm32 {
            return 0
        }
        var ts = Span<u64>(stack: 2)
        let clockId: i32 = Target.os == .linux ? 1 : 8
        let rc: i32 = switch Target.os {
            case .macOS, .iOS, .linux { clock_gettime(clockId, &ts) }
        }
        if rc != 0 {
            return 0
        }
        (ts[0] *% 1_000_000_000) +% ts[1]
    }

    /// Current Unix epoch time in whole seconds (`>= 0` on valid systems).
    pub static fun unixSeconds() -> i64
    spec { effects io.clock, no_alloc, no_recursion } {
        if Target.arch == .wasm32 {
            return 0
        }
        switch Target.os {
            case .macOS, .iOS, .linux { time(0) }
        }
    }

    /// Formats a 2-digit decimal number (`00..99`) into `output[offset..offset+2)`.
    private static fun writeTwoDigits(output: inout Span<u8>, at offset: usize, _ value: u32)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 2 <= output.count
    } {
        let clamped: u32 = value % 100
        output[offset] = (48 +% (clamped / 10)) as u8
        output[offset + 1] = (48 +% (clamped % 10)) as u8
    }

    /// Formats a 4-digit decimal year (`0000..9999`) into `output[offset..offset+4)`.
    private static fun writeFourDigits(output: inout Span<u8>, at offset: usize, _ value: u32)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 4 <= output.count
    } {
        let clamped: u32 = value % 10_000
        output[offset] = (48 +% (clamped / 1000)) as u8
        output[offset + 1] = (48 +% ((clamped / 100) % 10)) as u8
        output[offset + 2] = (48 +% ((clamped / 10) % 10)) as u8
        output[offset + 3] = (48 +% (clamped % 10)) as u8
    }

    /// Writes 3-letter ASCII weekday (`Thu` for Unix day 0 = 1970-01-01) at `output[offset..offset+3)`.
    private static fun writeWeekday(output: inout Span<u8>, at offset: usize, _ weekday: u32)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 3 <= output.count
    } {
        let table: Span<u8> = "SunMonTueWedThuFriSat"
        let base: usize = ((weekday % 7) as usize) *% 3
        output[offset] = table[base]
        output[offset + 1] = table[base + 1]
        output[offset + 2] = table[base + 2]
    }

    /// Writes 3-letter ASCII month (`1..12`) at `output[offset..offset+3)`.
    private static fun writeMonth(output: inout Span<u8>, at offset: usize, _ month: u32)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 3 <= output.count
    } {
        let table: Span<u8> = "JanFebMarAprMayJunJulAugSepOctNovDec"
        let index: usize = (month >= 1 && month <= 12) ? ((month -% 1) as usize) : 0
        let base: usize = index *% 3
        output[offset] = table[base]
        output[offset + 1] = table[base + 1]
        output[offset + 2] = table[base + 2]
    }

    /// Formats a Unix timestamp (`seconds >= 0`) into an exact 29-byte RFC 9110 IMF-fixdate:
    /// `"Sun, 06 Nov 1994 08:49:37 GMT"` (Howard Hinnant's civil-from-days algorithm, zero allocation).
    pub static fun formatIMFFixdate(_ seconds: u64, output: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires seconds <= 253_402_300_799 && output.count >= 29
        ensures result == 29
    } {
        let days: u64 = seconds / 86_400
        let remaining = (seconds % 86_400) as u32
        let hour: u32 = remaining / 3_600
        let minute: u32 = (remaining % 3_600) / 60
        let second: u32 = remaining % 60
        let weekday = ((days +% 4) % 7) as u32

        let shiftedDays: u64 = days +% 719_468
        let era: u64 = shiftedDays / 146_097
        let dayOfEra: u64 = shiftedDays -% (era *% 146_097)
        let yearOfEra: u64 = (dayOfEra -% (dayOfEra / 1460) +% (dayOfEra / 36_524) -% (dayOfEra / 146_096)) / 365
        let baseYear: u64 = yearOfEra +% (era *% 400)
        let dayOfYear: u64 = dayOfEra -% ((365 *% yearOfEra) +% (yearOfEra / 4) -% (yearOfEra / 100))
        let shiftedMonth: u64 = ((5 *% dayOfYear) +% 2) / 153
        let day = (dayOfYear -% (((153 *% shiftedMonth) +% 2) / 5) +% 1) as u32
        let month64: u64 = shiftedMonth < 10 ? (shiftedMonth +% 3) : (shiftedMonth -% 9)
        let month = month64 as u32
        let year64: u64 = month <= 2 ? (baseYear +% 1) : baseYear
        let year = year64 as u32

        Clock.writeWeekday(&output, at: 0, weekday)
        output[3] = 44
        output[4] = 32
        Clock.writeTwoDigits(&output, at: 5, day)
        output[7] = 32
        Clock.writeMonth(&output, at: 8, month)
        output[11] = 32
        Clock.writeFourDigits(&output, at: 12, year)
        output[16] = 32
        Clock.writeTwoDigits(&output, at: 17, hour)
        output[19] = 58
        Clock.writeTwoDigits(&output, at: 20, minute)
        output[22] = 58
        Clock.writeTwoDigits(&output, at: 23, second)
        let suffix: Span<u8> = " GMT"
        for index in 0..4 {
            output[25 + index] = suffix[index]
        }
        29
    }
}

test "Clock.formatIMFFixdate formats Unix epoch and RFC 9110 example date exactly" {
    var epochBuffer = Span<u8>(stack: 32)
    let epochLength: usize = Clock.formatIMFFixdate(0, &epochBuffer)
    let expectedEpoch: Span<u8> = "Thu, 01 Jan 1970 00:00:00 GMT"
    var epochMatches: bool = epochLength == 29
    for index in 0..29 {
        if epochBuffer[index] != expectedEpoch[index] {
            epochMatches = false
        }
    }

    var sampleBuffer = Span<u8>(stack: 32)
    let sampleLength: usize = Clock.formatIMFFixdate(784_111_777, &sampleBuffer)
    let expectedSample: Span<u8> = "Sun, 06 Nov 1994 08:49:37 GMT"
    var sampleMatches: bool = sampleLength == 29
    for index in 0..29 {
        if sampleBuffer[index] != expectedSample[index] {
            sampleMatches = false
        }
    }

    let firstTimestamp: u64 = Clock.nowNanoseconds()
    let secondTimestamp: u64 = Clock.nowNanoseconds()
    expect(epochMatches)
    expect(sampleMatches)
    expect(secondTimestamp >= firstTimestamp)
}
