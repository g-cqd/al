/// Monotonic nanosecond clock, POSIX epoch seconds, and RFC 9110 IMF-fixdate formatter (`proven`).
proven mod al.std.time.clock

/// Direct Darwin/POSIX OS time syscalls (zero C wrapper).
native fun clock_gettime_nsec_np(_ clock_id: i32) -> u64
native fun time(_ tloc: i64) -> i64

/// Monotonic nanosecond clock and zero-allocation RFC 9110 HTTP-date formatter.
pub struct Clock {
    /// Darwin `CLOCK_UPTIME_RAW` (8) monotonic nanosecond timer (immune to wall-clock jumps).
    pub fun now_ns() -> u64
    spec { effects no_alloc, no_recursion } {
        clock_gettime_nsec_np(8)
    }

    /// Current Unix epoch time in whole seconds (`>= 0` on valid systems).
    pub fun unix_sec() -> i64
    spec { effects no_alloc, no_recursion } {
        time(0)
    }

    /// Formats a 2-digit decimal number (`00..99`) into `out[off..off+2)`.
    private fun put2(mut out: Span<u8>, at off: usize, _ v: u32)
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off + 2 <= out.count
    } {
        let clamped: u32 = v % 100
        out[off] = (48 +% (clamped / 10)) as u8
        out[off + 1] = (48 +% (clamped % 10)) as u8
    }

    /// Formats a 4-digit decimal year (`0000..9999`) into `out[off..off+4)`.
    private fun put4(mut out: Span<u8>, at off: usize, _ v: u32)
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off + 4 <= out.count
    } {
        let clamped: u32 = v % 10_000
        out[off] = (48 +% (clamped / 1000)) as u8
        out[off + 1] = (48 +% ((clamped / 100) % 10)) as u8
        out[off + 2] = (48 +% ((clamped / 10) % 10)) as u8
        out[off + 3] = (48 +% (clamped % 10)) as u8
    }

    /// Writes 3-letter ASCII weekday (`Thu` for Unix day 0 = 1970-01-01) at `out[off..off+3)`.
    private fun put_wday(mut out: Span<u8>, at off: usize, _ wday: u32)
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off + 3 <= out.count
    } {
        let w: u32 = wday % 7
        var packed: u32 = 0x6E7553 // "Sun"
        switch w {
            case 1 { packed = 0x6E6F4D } // "Mon"
            case 2 { packed = 0x657554 } // "Tue"
            case 3 { packed = 0x646557 } // "Wed"
            case 4 { packed = 0x756854 } // "Thu"
            case 5 { packed = 0x697246 } // "Fri"
            case 6 { packed = 0x746153 } // "Sat"
            default { packed = 0x6E7553 }
        }
        out[off] = (packed & 0xFF) as u8
        out[off + 1] = ((packed >> 8) & 0xFF) as u8
        out[off + 2] = ((packed >> 16) & 0xFF) as u8
    }

    /// Writes 3-letter ASCII month (`1..12`) at `out[off..off+3)`.
    private fun put_month(mut out: Span<u8>, at off: usize, _ month: u32)
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off + 3 <= out.count
    } {
        var packed: u32 = 0x6E614A // "Jan"
        switch month {
            case 2  { packed = 0x626546 } // "Feb"
            case 3  { packed = 0x72614D } // "Mar"
            case 4  { packed = 0x727041 } // "Apr"
            case 5  { packed = 0x79614D } // "May"
            case 6  { packed = 0x6E754A } // "Jun"
            case 7  { packed = 0x6C754A } // "Jul"
            case 8  { packed = 0x677541 } // "Aug"
            case 9  { packed = 0x706553 } // "Sep"
            case 10 { packed = 0x74634F } // "Oct"
            case 11 { packed = 0x766F4E } // "Nov"
            case 12 { packed = 0x636544 } // "Dec"
            default { packed = 0x6E614A }
        }
        out[off] = (packed & 0xFF) as u8
        out[off + 1] = ((packed >> 8) & 0xFF) as u8
        out[off + 2] = ((packed >> 16) & 0xFF) as u8
    }

    /// Formats a Unix timestamp (`sec >= 0`) into an exact 29-byte RFC 9110 IMF-fixdate:
    /// `"Sun, 06 Nov 1994 08:49:37 GMT"` (Howard Hinnant's civil-from-days algorithm, zero allocation).
    pub fun format_imf_fixdate(_ sec: u64, mut out: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires sec <= 253_402_300_799 && out.count >= 29
        ensures  result == 29
    } {
        let days: u64 = sec / 86_400
        let rem: u32 = (sec % 86_400) as u32
        let hour: u32 = rem / 3_600
        let minute: u32 = (rem % 3_600) / 60
        let second: u32 = rem % 60
        // 1970-01-01 was Thursday (wday = 4).
        let wday: u32 = ((days +% 4) % 7) as u32

        // Hinnant's exact Gregorian civil-from-days (unsigned for days >= 0):
        let z: u64 = days +% 719_468
        let era: u64 = z / 146_097
        let doe: u64 = z -% (era *% 146_097)
        let yoe: u64 = (doe -% (doe / 1460) +% (doe / 36_524) -% (doe / 146_096)) / 365
        let y0: u64 = yoe +% (era *% 400)
        let doy: u64 = doe -% ((365 *% yoe) +% (yoe / 4) -% (yoe / 100))
        let mp: u64 = ((5 *% doy) +% 2) / 153
        let day: u32 = (doy -% (((153 *% mp) +% 2) / 5) +% 1) as u32
        let month64: u64 = mp < 10 ? (mp +% 3) : (mp -% 9)
        let month: u32 = month64 as u32
        let year64: u64 = month <= 2 ? (y0 +% 1) : y0
        let year: u32 = year64 as u32

        Clock.put_wday(mut out, at: 0, wday)
        out[3] = 44  // ','
        out[4] = 32  // ' '
        Clock.put2(mut out, at: 5, day)
        out[7] = 32
        Clock.put_month(mut out, at: 8, month)
        out[11] = 32
        Clock.put4(mut out, at: 12, year)
        out[16] = 32
        Clock.put2(mut out, at: 17, hour)
        out[19] = 58 // ':'
        Clock.put2(mut out, at: 20, minute)
        out[22] = 58
        Clock.put2(mut out, at: 23, second)
        out[25] = 32
        out[26] = 71 // 'G'
        out[27] = 77 // 'M'
        out[28] = 84 // 'T'
        29
    }
}

test "Clock.format_imf_fixdate formats Unix epoch and RFC 9110 example date exactly" {
    var b0: Span<u8> = StackBuf.alloc(32)
    let n0: usize = Clock.format_imf_fixdate(0, mut b0)
    // "Thu, 01 Jan 1970 00:00:00 GMT"
    let ok0: bool = n0 == 29 && b0[0] == 84 && b0[1] == 104 && b0[2] == 117
        && b0[5] == 48 && b0[6] == 49 && b0[8] == 74 && b0[9] == 97 && b0[10] == 110
        && b0[12] == 49 && b0[13] == 57 && b0[14] == 55 && b0[15] == 48 && b0[26] == 71

    var b1: Span<u8> = StackBuf.alloc(32)
    // 1994-11-06 08:49:37 UTC = 784111777
    let n1: usize = Clock.format_imf_fixdate(784_111_777, mut b1)
    // "Sun, 06 Nov 1994 08:49:37 GMT"
    let ok1: bool = n1 == 29 && b1[0] == 83 && b1[1] == 117 && b1[2] == 110
        && b1[5] == 48 && b1[6] == 54 && b1[8] == 78 && b1[9] == 111 && b1[10] == 118
        && b1[12] == 49 && b1[13] == 57 && b1[14] == 57 && b1[15] == 52
        && b1[17] == 48 && b1[18] == 56 && b1[20] == 52 && b1[21] == 57 && b1[23] == 51 && b1[24] == 55

    let t0: u64 = Clock.now_ns()
    let t1: u64 = Clock.now_ns()
    ok0 && ok1 && t1 >= t0
}
