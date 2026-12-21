/// Proleptic Gregorian calendar arithmetic (Howard Hinnant's `daysFromCivil` / `civilFromDays`):
/// day numbers relative to 1970-01-01, leap years, month lengths and weekdays, for years -1,000,000..1,000,000.
proven mod al.std.time.date

use al.std.core.ops

/// Semantic `CalendarDate` alias for `CivilDate` (Apple/Swift naming alongside backwards-compatible `CivilDate`).
pub type CalendarDate = CivilDate

/// A calendar date (`Comparable`, `Hashable`, array-literal constructible as `[year, month, day]`).
/// Any combination of fields is representable; `isValid()` tells whether the date exists.
pub struct CivilDate: Comparable, Hashable, Sendable {
    /// Proleptic Gregorian year (`-1_000_000 ..= 1_000_000`).
    pub let year: i64
    /// Calendar month (`1 ..= 12` for valid dates).
    pub let month: u32
    /// Day of month (`1 ..= 31` for valid dates).
    pub let day: u32

    /// Initializes a [[CivilDate]] from a 3-element array literal `[year, month, day]`.
    pub init(arrayLiteral parts: Span<u64>)
    spec { effects no_alloc, no_recursion } {
        if parts.count < 3 {
            return CivilDate(year: 1970, month: 1, day: 1)
        }
        CivilDate(year: parts[0] as i64, month: parts[1] as u32, day: parts[2] as u32)
    }

    /// Value equality (`a == b`, derived `a != b`).
    pub operator fun ==(self, _ other: CivilDate) -> bool
    spec { effects no_alloc, no_recursion } {
        self.year == other.year && self.month == other.month && self.day == other.day
    }

    /// Chronological strict ordering (`a < b`, derived `<=`, `>`, `>=`).
    pub operator fun <(self, _ other: CivilDate) -> bool
    spec { effects no_alloc, no_recursion } {
        self.year < other.year
            || (self.year == other.year && (self.month < other.month || (self.month == other.month && self.day < other.day)))
    }

    /// Feeds `(year, month, day)` into `hasher` (`Hashable`).
    pub fun hash(into hasher: mut Hasher)
    spec { effects no_alloc, no_recursion } {
        hasher.combine(self.year)
        hasher.combine(self.month)
        hasher.combine(self.day)
    }

    /// `true` for Gregorian leap years (divisible by 4, except centuries not divisible by 400).
    ///
    /// ```al
    /// let d: CivilDate = CivilDate(year: 2024, month: 2, day: 29)
    /// let roundTrip: CivilDate = CivilDate(days: d.toDays())
    /// CivilDate.isLeapYear(2024) && !CivilDate.isLeapYear(1900) && d.isValid() && roundTrip == d
    /// ```
    pub static fun isLeapYear(_ year: i64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires year >= -1_000_000 && year <= 1_000_000
    } {
        let year32: i32 = year as i32
        (year32 % 4 == 0 && year32 % 100 != 0) || year32 % 400 == 0
    }

    /// Number of days in `month` (1–12) of `year`.
    pub static fun daysInMonth(_ year: i64, _ month: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires year >= -1_000_000 && year <= 1_000_000
        requires month >= 1 && month <= 12
        ensures result >= 28 && result <= 31
    } {
        switch month {
            case 2 { CivilDate.isLeapYear(year) ? 29 : 28 }
            case 4, 6, 9, 11 { 30 }
            default { 31 }
        }
    }

    /// Unix epoch calendar date (`1970-01-01`).
    pub static var unixEpoch: CivilDate { CivilDate(year: 1970, month: 1, day: 1) }

    /// `true` when the fields name a real proleptic Gregorian date (computed property).
    pub var valid: bool { self.isValid() }

    /// `true` when this date falls in a Gregorian leap year.
    pub var isInLeapYear: bool { CivilDate.isLeapYear(self.year) }

    /// `true` when the fields name a real date.
    pub fun isValid() -> bool
    spec { effects no_alloc, no_recursion } {
        self.year >= -1_000_000 && self.year <= 1_000_000 && self.month >= 1 && self.month <= 12
            && self.day >= 1 && self.day <= CivilDate.daysInMonth(self.year, self.month)
    }

    /// Days since 1970-01-01 (negative before it).
    pub fun toDays() -> i64
    spec {
        effects no_alloc, no_recursion
        requires self.year >= -1_000_000 && self.year <= 1_000_000
        requires self.month >= 1 && self.month <= 12 && self.day >= 1 && self.day <= 31
    } {
        let adjustedYear: i32 = self.month <= 2 ? (self.year as i32) - 1 : self.year as i32
        let era: i32 = (adjustedYear >= 0 ? adjustedYear : adjustedYear - 399) / 400
        let yearOfEra: i32 = adjustedYear - era * 400
        let shiftedMonth: i32 = self.month > 2 ? (self.month as i32) - 3 : (self.month as i32) + 9
        let dayOfYear: i32 = (153 * shiftedMonth + 2) / 5 + (self.day as i32) - 1
        let dayOfEra: i32 = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        (era * 146097 + dayOfEra - 719468) as i64
    }

    /// A date from its calendar fields; any combination is representable (see `isValid()`).
    pub init(year: i64, month: u32, day: u32)
    spec {
        effects no_alloc, no_recursion
        ensures result.year == year && result.month == month && result.day == day
    } {
        Self(year: year, month: month, day: day)
    }

    /// The date `days` days after 1970-01-01.
    pub init(days: i64)
    spec {
        effects no_alloc, no_recursion
        requires days >= -366_000_000 && days <= 366_000_000
    } {
        let shiftedDays: i32 = (days as i32) + 719468
        let era: i32 = (shiftedDays >= 0 ? shiftedDays : shiftedDays - 146096) / 146097
        let dayOfEra: i32 = shiftedDays - era * 146097
        let yearOfEra: i32 = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146096) / 365
        let dayOfYear: i32 = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shiftedMonth: i32 = (5 * dayOfYear + 2) / 153
        let day: i32 = dayOfYear - (153 * shiftedMonth + 2) / 5 + 1
        let month: i32 = shiftedMonth < 10 ? shiftedMonth + 3 : shiftedMonth - 9
        let year: i32 = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        CivilDate(year: year as i64, month: month as u32, day: day as u32)
    }

    /// ISO weekday of the date `days` after 1970-01-01: 1 = Monday … 7 = Sunday (1970-01-01 was a Thursday).
    pub static fun weekday(_ days: i64) -> u32
    spec {
        effects no_alloc, no_recursion
        requires days >= -366_000_000 && days <= 366_000_000
        ensures result >= 1 && result <= 7
    } {
        let remainder: i32 = ((days as i32) + 3) % 7
        ((remainder < 0 ? remainder + 7 : remainder) + 1) as u32
    }
}

suite "Civil calendar" {
    test "known dates convert both ways" {
        let epoch: CivilDate = [1970, 1, 1]
        let leap: CivilDate = [2000, 2, 29]
        let year2038: CivilDate = [2038, 1, 19]
        let before: CivilDate = [1969, 12, 31]
        let roundTrip: CivilDate = CivilDate(days: 11016)
        var h1: Hasher = Hasher(k0: 1, k1: 2)
        roundTrip.hash(into: &h1)
        var h2: Hasher = Hasher(k0: 1, k1: 2)
        leap.hash(into: &h2)
        expect(epoch.toDays() == 0)
        expect(leap.toDays() == 11016)
        expect(year2038.toDays() == 24855)
        expect(before.toDays() == -1)
        expect(roundTrip == leap)
        expect(h1.finalize() == h2.finalize())
        expect(before < epoch)
        expect(epoch < leap)
        expect(leap < year2038)
    }

    test "round trip over every day from 1600 to 2400" {
        let start: i64 = CivilDate(year: 1600, month: 1, day: 1).toDays()
        let end: i64 = CivilDate(year: 2400, month: 12, day: 31).toDays()
        var valid: bool = true
        var dayNumber: i64 = start
        for dayNumber <= end limit end - dayNumber + 1 {
            let civilDate: CivilDate = CivilDate(days: dayNumber)
            if !civilDate.isValid() || civilDate.toDays() != dayNumber {
                valid = false
            }
            dayNumber += 1
        }
        expect(valid)
        expect(end - start == 292559)
    }

    test "leap years, month lengths and weekdays" {
        expect(CivilDate.isLeapYear(2000))
        expect(!CivilDate.isLeapYear(1900))
        expect(CivilDate.isLeapYear(2024))
        expect(!CivilDate.isLeapYear(2023))
        expect(CivilDate.daysInMonth(2024, 2) == 29)
        expect(CivilDate.daysInMonth(2023, 2) == 28)
        expect(CivilDate.daysInMonth(2023, 4) == 30)
        expect(CivilDate.weekday(0) == 4)
        expect(CivilDate.weekday(-1) == 3)
        expect(CivilDate.weekday(CivilDate(year: 2026, month: 12, day: 13).toDays()) == 7)
        expect(!CivilDate(year: 2023, month: 2, day: 29).isValid())
    }
}
