/// Wave 88 (`t1086` / `BSOTA-56 W88-B`): `TextOutputStream` Failure & Repro-Seed Formatting for
/// `Expect`/`Confirmation` (`std/testing/expect.al`), `PropertyResult` (`std/testing/property.al`),
/// and `PbtReplay`/`PbtReplayToken`/`PbtBudget` (`std/testing/pbt.al`) (`proven mod`, `0` leaks).
proven mod compiler.tests.t_bsota56_testing_text_stream

use al.std.testing.expect
use al.std.testing.pbt
use al.std.testing.property
use al.std.text.string
use al.std.text.text_stream

suite "BSOTA-56 W88-B — Expect, PropertyResult & PBT Repro-Seed TextOutputStream Parity" {
    test "Expect mismatch formatters & Confirmation stream identically to TextSpanSink (0-alloc) & String" {
        var b1 = Span<u8>(stack: 64)
        var s1 = TextSpanSink(buffer: b1)
        expect(Expect.writeExpectedActualI64(to: &s1, expected: -42, got: 99) && s1.written == b"expected -42, got 99")
        var str1 = String(capacity: 32)
        defer { str1.release() }
        expect(Expect.writeExpectedActualI64(to: &str1, expected: -42, got: 99) && str1.utf8 == s1.written)

        var b2 = Span<u8>(stack: 64)
        var s2 = TextSpanSink(buffer: b2)
        expect(Expect.writeExpectedActualU64(to: &s2, expected: 1024, got: 512) && s2.written == b"expected 1024, got 512")
        var str2 = String(capacity: 32)
        defer { str2.release() }
        expect(Expect.writeExpectedActualU64(to: &str2, expected: 1024, got: 512) && str2.utf8 == s2.written)

        var b3 = Span<u8>(stack: 64)
        var s3 = TextSpanSink(buffer: b3)
        expect(Expect.writeExpectedActualBytes(to: &s3, expected: b"ok\n", got: b"err\"1") && s3.written == b"expected \"ok\\x0a\", got \"err\\x221\"")
        var str3 = String(capacity: 64)
        defer { str3.release() }
        expect(Expect.writeExpectedActualBytes(to: &str3, expected: b"ok\n", got: b"err\"1") && str3.utf8 == s3.written)

        var conf = Confirmation(expectedCount: 5)
        _ = conf.confirmCount(count: 3)
        var bc = Span<u8>(stack: 32)
        var sc = TextSpanSink(buffer: bc)
        expect(conf.write(to: &sc) && sc.written == b"Confirmation(3/5)")
        var cStr: String = conf.toString()
        defer { cStr.release() }
        expect(cStr.utf8 == sc.written)
    }

    test "PropertyResult pass & fail-with-seed stream identically to TextSpanSink (0-alloc) & String" {
        let okRes: PropertyResult = PropertyResult.pass(cases: 100, seed: 0xDEAD_BEEF)
        let failRes: PropertyResult = PropertyResult.fail(atCase: 17, seed: 0xC0DE_2026, shrinkSteps: 4)

        var bp = Span<u8>(stack: 64)
        var sp = TextSpanSink(buffer: bp)
        expect(okRes.write(to: &sp) && sp.written == b"PASS (100 cases)")
        var pStr: String = okRes.toString()
        defer { pStr.release() }
        expect(pStr.utf8 == sp.written)

        var bf = Span<u8>(stack: 96)
        var sf = TextSpanSink(buffer: bf)
        expect(failRes.write(to: &sf) && sf.written == b"FAIL at case #17 (seed=0xc0de2026, shrunk=4)")
        var fStr: String = failRes.toString()
        defer { fStr.release() }
        expect(fStr.utf8 == sf.written)
    }

    test "PbtReplay, PbtReplayToken & PbtBudget TextOutputStreamable format exact repro seeds & budget status (0 leaks)" {
        let tok: u64 = PbtReplay.encode(seed32: 0x1234_5678, trial: 17, shrinks: 4)
        let resFromTok: PropertyResult = PbtReplay.toResult(tok)
        let want: Span<u8> = b"FAIL at case #17 (seed=0x12345678, shrunk=4)"

        var b1 = Span<u8>(stack: 96)
        var s1 = TextSpanSink(buffer: b1)
        expect(PbtReplay.writeToken(to: &s1, tok) && s1.written == want)

        var sFmt: String = PbtReplay.formatToken(tok)
        defer { sFmt.release() }
        expect(sFmt.utf8 == want)

        var sRes: String = resFromTok.toString()
        defer { sRes.release() }
        expect(sRes.utf8 == want)

        let wrapped: PbtReplayToken = PbtReplayToken.from(seed32: 0x1234_5678, trial: 17, shrinks: 4)
        var bw = Span<u8>(stack: 96)
        var sw = TextSpanSink(buffer: bw)
        expect(wrapped.write(to: &sw) && sw.written == want)
        var wStr: String = wrapped.toString()
        defer { wStr.release() }
        expect(wStr.utf8 == want)

        var budget = PbtBudget(maxHeapAllocs: 0, maxSteps: 256)
        budget.recordSteps(64)
        var bb = Span<u8>(stack: 64)
        var sb = TextSpanSink(buffer: bb)
        expect(budget.write(to: &sb) && sb.written == b"Budget(allocs=0/0, steps=64/256)")
        var bStr: String = budget.toString()
        defer { bStr.release() }
        expect(bStr.utf8 == sb.written)
    }
}
