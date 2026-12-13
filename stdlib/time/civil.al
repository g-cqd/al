/// Proleptic Gregorian calendar arithmetic (Howard Hinnant's `days_from_civil` / `civil_from_days`):
/// day numbers relative to 1970-01-01, leap years, month lengths and weekdays, for years -1,000,000..1,000,000.
proven mod al.std.time.civil

/// A calendar date.
pub struct CivilDate {
    let year: i64
    let month: u32
    let day: u32

    /// `true` for Gregorian leap years (divisible by 4, except centuries not divisible by 400).
    pub fun is_leap_year(_ year: i64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires year >= -1_000_000 && year <= 1_000_000
    } {
        let y: i32 = year as i32
        (y % 4 == 0 && y % 100 != 0) || y % 400 == 0
    }

    /// Number of days in `month` (1–12) of `year`.
    pub fun days_in_month(_ year: i64, _ month: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires year >= -1_000_000 && year <= 1_000_000
        requires month >= 1 && month <= 12
        ensures  result >= 28 && result <= 31
    } {
        switch month {
            case 2 { CivilDate.is_leap_year(year) ? 29 : 28 }
            case 4, 6, 9, 11 { 30 }
            default { 31 }
        }
    }

    /// `true` when the fields name a real date.
    pub fun is_valid(self) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        self.year >= -1_000_000 && self.year <= 1_000_000 && self.month >= 1 && self.month <= 12
            && self.day >= 1 && self.day <= CivilDate.days_in_month(self.year, self.month)
    }

    /// Days since 1970-01-01 (negative before it).
    pub fun to_days(self) -> i64
    spec {
        effects no_alloc, no_recursion
        requires self.year >= -1_000_000 && self.year <= 1_000_000
        requires self.month >= 1 && self.month <= 12 && self.day >= 1 && self.day <= 31
    } {
        // 32-bit arithmetic is exact for this range and keeps the proof obligations small.
        let y: i32 = self.month <= 2 ? (self.year as i32) - 1 : self.year as i32
        let era: i32 = (y >= 0 ? y : y - 399) / 400
        let yoe: i32 = y - era * 400
        let mp: i32 = self.month > 2 ? (self.month as i32) - 3 : (self.month as i32) + 9
        let doy: i32 = (153 * mp + 2) / 5 + (self.day as i32) - 1
        let doe: i32 = yoe * 365 + yoe / 4 - yoe / 100 + doy
        (era * 146097 + doe - 719468) as i64
    }

    /// The date `days` days after 1970-01-01.
    pub fun from_days(_ days: i64) -> CivilDate
    spec {
        effects no_alloc, no_recursion
        requires days >= -366_000_000 && days <= 366_000_000
    } {
        let z: i32 = (days as i32) + 719468
        let era: i32 = (z >= 0 ? z : z - 146096) / 146097
        let doe: i32 = z - era * 146097
        let yoe: i32 = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let doy: i32 = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp: i32 = (5 * doy + 2) / 153
        let d: i32 = doy - (153 * mp + 2) / 5 + 1
        let m: i32 = mp < 10 ? mp + 3 : mp - 9
        let y: i32 = yoe + era * 400 + (m <= 2 ? 1 : 0)
        CivilDate(year: y as i64, month: m as u32, day: d as u32)
    }

    /// ISO weekday of the date `days` after 1970-01-01: 1 = Monday … 7 = Sunday (1970-01-01 was a Thursday).
    pub fun weekday(_ days: i64) -> u32
    spec {
        effects no_alloc, no_recursion
        requires days >= -366_000_000 && days <= 366_000_000
        ensures  result >= 1 && result <= 7
    } {
        let r: i32 = ((days as i32) + 3) % 7
        ((r < 0 ? r + 7 : r) + 1) as u32
    }
}

suite "Civil calendar" {
    test "known dates convert both ways" {
        let epoch: CivilDate = CivilDate(year: 1970, month: 1, day: 1)
        let leap: CivilDate = CivilDate(year: 2000, month: 2, day: 29)
        let y2k38: CivilDate = CivilDate(year: 2038, month: 1, day: 19)
        let before: CivilDate = CivilDate(year: 1969, month: 12, day: 31)
        let back: CivilDate = CivilDate.from_days(11016)
        epoch.to_days() == 0 && leap.to_days() == 11016 && y2k38.to_days() == 24855 && before.to_days() == -1
            && back.year == 2000 && back.month == 2 && back.day == 29
    }

    test "round trip over every day from 1600 to 2400" {
        let start: i64 = CivilDate(year: 1600, month: 1, day: 1).to_days()
        let end: i64 = CivilDate(year: 2400, month: 12, day: 31).to_days()
        var ok: bool = true
        var d: i64 = start
        for d <= end limit end - d + 1 {
            let c: CivilDate = CivilDate.from_days(d)
            if !c.is_valid() || c.to_days() != d { ok = false }
            d += 1
        }
        ok && end - start == 292559
    }

    test "leap years, month lengths and weekdays" {
        CivilDate.is_leap_year(2000) && !CivilDate.is_leap_year(1900) && CivilDate.is_leap_year(2024)
            && !CivilDate.is_leap_year(2023) && CivilDate.days_in_month(2024, 2) == 29
            && CivilDate.days_in_month(2023, 2) == 28 && CivilDate.days_in_month(2023, 4) == 30
            && CivilDate.weekday(0) == 4 && CivilDate.weekday(-1) == 3
            && CivilDate.weekday(CivilDate(year: 2026, month: 12, day: 13).to_days()) == 7
            && !CivilDate(year: 2023, month: 2, day: 29).is_valid()
    }
}
