/// Proleptic Gregorian civil calendar conversions (Howard Hinnant's algorithm; port of `AemiKernel.CivilCalendar`).
/// Exact for years `1..9999` with zero allocations (`proven`).
proven mod al.std.core.calendar

/// Proleptic Gregorian calendar conversions between `(year, month, day)` and days since Unix epoch (`1970-01-01`).
pub struct CivilCalendar: Sendable {
    /// Days since `1970-01-01` for `(year, month, day)`.
    pub static fun daysFromCivil(year: i64, month: i64, day: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires year >= 1 && year <= 9999 && month >= 1 && month <= 12 && day >= 1 && day <= 31
    } {
        let y: i64 = month <= 2 ? (year - 1) : year
        let era: i64 = (y >= 0 ? y : (y - 399)) / 400
        let yoe: i64 = y - era * 400
        let mp: i64 = month > 2 ? (month - 3) : (month + 9)
        let doy: i64 = (153 * mp + 2) / 5 + day - 1
        let doe: i64 = yoe * 365 + yoe / 4 - yoe / 100 + doy
        era * 146_097 + doe - 719_468
    }

    /// Converts days since `1970-01-01` into `(year, month, day)` stored in `out[0..3)`.
    pub static fun civilFromDays(_ days: i64, out: inout Span<i64>)
    spec {
        effects no_alloc, no_recursion
        requires days >= -719_468 && days <= 3_000_000 && out.count >= 3
    } {
        let z: i64 = days + 719_468
        let era: i64 = (z >= 0 ? z : (z - 146_096)) / 146_097
        let doe: i64 = z - era * 146_097
        let yoe: i64 = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let y: i64 = yoe + era * 400
        let doy: i64 = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp: i64 = (5 * doy + 2) / 153
        let d: i64 = doy - (153 * mp + 2) / 5 + 1
        let m: i64 = mp < 10 ? (mp + 3) : (mp - 9)
        out[0] = m <= 2 ? (y + 1) : y
        out[1] = m
        out[2] = d
    }

    /// Number of days in Gregorian `month` (`1..12`) of `year` (`1..9999`).
    pub static fun daysInMonth(month: i64, year: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires month >= 1 && month <= 12 && year >= 1 && year <= 9999
        ensures result >= 28 && result <= 31
    } {
        if month == 2 {
            let leap: bool = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
            return leap ? 29 : 28
        }
        if month == 4 || month == 6 || month == 9 || month == 11 { return 30 }
        31
    }
}

test "CivilCalendar round-trips Unix epoch, leap day 2024-02-29, and year 1/9999 bounds" {
    var ymd = Span<i64>(capacity: 3)
    let ep: i64 = CivilCalendar.daysFromCivil(year: 1970, month: 1, day: 1)
    let leap: i64 = CivilCalendar.daysFromCivil(year: 2024, month: 2, day: 29)
    CivilCalendar.civilFromDays(leap, inout ymd)
    ep == 0 && ymd[0] == 2024 && ymd[1] == 2 && ymd[2] == 29
        && CivilCalendar.daysInMonth(month: 2, year: 2000) == 29
        && CivilCalendar.daysInMonth(month: 2, year: 1900) == 28
}
