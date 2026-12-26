/// Regression & E2E verification suite for Wave 32 `t732`:
/// human-readable `al test --filter <pat>` title substring matching in both JIT and AOT (`--sanitize=all`) modes.
proven mod compiler.tests.t_test_filter_titles

suite "Human-Readable Test Title Filtering" {
    test "first alpha arithmetic baseline" {
        expect(10 +% 20 == 30)
    }

    test "second beta distinctive target match" {
        var acc: u32 = 1
        for i in 1..6 { acc = acc *% (i as u32) }
        expect(acc == 120)
    }

    test "third gamma bitwise verification" {
        expect((0xA5A5 as u32 ^ 0x5A5A as u32) == 0xFFFF)
    }
}
