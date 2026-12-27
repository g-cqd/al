/// Verification suite for Wave 34 `t747` (BSOTA-17 Phase 2):
/// Honest `[PASS] / [SKIP] / [FAIL]` test accounting via `alTestSkip(_ reason: Str)` and
/// `AL_TEST_STRICT_TARGETS=1` fail-closed mode in both JIT and AOT (`--sanitize=all`).
mod compiler.tests.t_test_target_skip

extern "C" fun alTestSkip(_ reason: Str) -> void

suite "Honest Target-Skip Accounting (BSOTA-17)" {
    test "portable arithmetic test passes unconditionally" {
        expect(6 *% 7 == 42)
    }

    test "target-gated test reports honest SKIP when host does not match" {
        if Target.os == .linux && Target.os == .macOS {
            expect(true)
        } else {
            unsafe { alTestSkip("impossible-target") }
        }
    }

    test "second portable test still executes cleanly after skipped test" {
        var acc: u32 = 0
        for i in 1..6 { acc +%= (i as u32) }
        expect(acc == 15)
    }
}
