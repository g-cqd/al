/// Pure-`al` self-host verification of first-class `expect`/`require`, void test bodies,
/// float parameterized cases, and `pub fun main()` coexistence (Slice T3).
proven mod compiler.tests.sh22_test_assertions

pub fun main() -> i32 { 0 }

suite "Pure-al Test Assertions & Parameterized Floats" {
    test "void body with expect and require passes" {
        let a: i64 = 21
        let b: i64 = a * 2
        require(b == 42, "double of 21 must be 42")
        expect(a < b)
        expect(b - a == 21, "difference must match")
    }

    test "mixed expect and trailing bool passes" {
        let x: u64 = 100
        expect(x > 50)
        x == 100
    }

    test "parameterized float cases preserve fractions in al_pure" for x in [0.5, 1.5, 2.5] {
        expect(x * 2.0 == 1.0 || x * 2.0 == 3.0 || x * 2.0 == 5.0)
        expect(x != 1.0 && x != 2.0)
    }

    test "expectTrap catches out-of-bounds Span trap in isolated child" {
        var xs = Span<u64>(stack: 4)
        var idx: usize = 9
        expectTrap {
            let _v: u64 = xs[idx]
        }
    }
}
