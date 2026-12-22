/// Pure-`al` core language soundness regression suite (`al_tests/core_lang_test.al`).
///
/// Exercises pure-`al` semantics directly under `al_pure test --auto` (zero Swift, zero C):
/// arithmetic wrapping/signed shifts, fixed stack spans, mutating value methods, slices,
/// early return, switch dispatch, and bitwise ops.
safe mod al.tests.core_lang

struct Counter: Sendable {
    pub var value: i64

    pub mutating fun add(_ delta: i64) {
        self.value = self.value +% delta
    }

    pub fun current() -> i64 {
        self.value
    }
}

pub struct CoreLangChecks: Sendable {
    pub static fun signedShiftCheck(_ x: i64, _ s: u32) -> i64 {
        x >> (s & 63)
    }

    pub static fun sumSlice(_ xs: Span<i64>, start: usize, end: usize) -> i64 {
        if start >= end || end > xs.count {
            return 0
        }
        var acc: i64 = 0
        for i in start..end {
            acc = acc +% xs[i]
        }
        acc
    }

    pub static fun classify(_ n: i32) -> i32 {
        switch n {
            case 0 { 10 }
            case 1 { 20 }
            case 2 { 30 }
            default { -1 }
        }
    }
}

suite "al_tests.core_lang — Pure-al Core Language & Ownership Soundness" {
    test "mutating struct methods, signed arithmetic shift, slices, and switch dispatch" {
        var c = Counter(value: 10)
        c.add(5)
        c.add(-3)
        let negSar: i64 = CoreLangChecks.signedShiftCheck(-16, 2)
        let arr: Span<i64> = [3, 5, 7, 11, 13]
        let sliceSum: i64 = CoreLangChecks.sumSlice(arr, start: 1, end: 4)
        let swOk: bool = CoreLangChecks.classify(0) == 10
            && CoreLangChecks.classify(2) == 30
            && CoreLangChecks.classify(99) == -1
        expect(c.current() == 12)
        expect(negSar == -4)
        expect(sliceSum == 23)
        expect(swOk)
    }

    test "SR-28: Span(capacity: N) with N > 4096 routes safely to RAII heap (12 MB > 8 MB stack)" {
        var huge = Span<u32>(capacity: 3_000_000)
        huge[0] = 0xCAFE_BABE
        huge[2_999_999] = 0xDEAD_BEEF
        expect(huge.count == 3_000_000 && huge[0] == 0xCAFE_BABE && huge[2_999_999] == 0xDEAD_BEEF)
    }
}
