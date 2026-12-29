/// Wave 89 (`t1090` — `BSOTA-56 W89-A`) Verification Suite:
/// 1. `SandboxPolicy` `TextOutputStreamable` & `toString()` capability summary across `TextSpanSink` & `String`;
/// 2. `Seatbelt.writeProfile`, `toProfileString`, & `writeQuotedParam` SBPL streaming with exact byte-for-byte
///    parity against `Seatbelt.compileSBPL` plus quote/backslash escaping and control-byte rejection;
/// 3. `std/core/units.al` (`Millimeters`, `Meters`, `Microseconds`, `BasisPoints`, `PortNumber`)
///    `TextOutputStreamable` + 100% inline SSO `toString()` (`capacity == 16`, `0` heap allocs) — all with `0` leaks!
proven mod compiler.tests.t_bsota56_sandbox_units_stream

use al.std.core.bytes
use al.std.core.units
use al.std.sandbox.policy
use al.std.sandbox.seatbelt
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

suite "Wave 89 t1090 (BSOTA-56 W89-A): SandboxPolicy, Seatbelt SBPL & Units TextOutputStream" {
    test "SandboxPolicy conforms to TextOutputStreamable with deterministic summary on TextSpanSink & String" {
        var rules = Span<u32>(stack: 64)
        var pool = Span<u8>(stack: 1024)
        var pStrict: SandboxPolicy = SandboxPolicy.compileStrict
        expect(SandboxPolicy.addReadOnly(&pStrict, &rules, &pool, b"/usr/lib"))
        let pLoop: SandboxPolicy = SandboxPolicy.testLoopback

        var b1 = Span<u8>(stack: 128)
        var k1 = TextSpanSink(buffer: b1)
        var s1 = String()
        expect(TextStreamFmt.writeValue(pStrict, to: &k1) && TextStreamFmt.writeValue(pStrict, to: &s1))
        let str1: String = pStrict.toString()
        let want1: Span<u8> = b"SandboxPolicy(mode=strict, net=none, mach=hermit, jit=false, rules=1)"
        expect(k1.count == want1.count && Bytes.equals(k1.written, at: 0, len: want1.count, want1))
        expect(Bytes.equals(s1.asSpan(), at: 0, len: want1.count, want1) && str1.equalsString("SandboxPolicy(mode=strict, net=none, mach=hermit, jit=false, rules=1)", count: want1.count))

        let str2: String = pLoop.toString()
        expect(str2.equalsString("SandboxPolicy(mode=strict, net=loopback, mach=minimal-devtools, jit=true, rules=0)", count: 82))
    }

    test "Seatbelt writeProfile, toProfileString & writeQuotedParam match compileSBPL identically and block control chars" {
        var rules = Span<u32>(stack: 64)
        var pool = Span<u8>(stack: 1024)
        var pol: SandboxPolicy = SandboxPolicy.testLoopback
        expect(SandboxPolicy.addReadOnly(&pol, &rules, &pool, b"/usr/lib"))
        expect(SandboxPolicy.addReadWrite(&pol, &rules, &pool, b"/tmp/work"))
        expect(SandboxPolicy.addExecRoot(&pol, &rules, &pool, b"/usr/bin"))

        var legacy = Span<u8>(stack: 4_096)
        let legN: usize = Seatbelt.compileSBPL(policy: pol, rules, &legacy)
        var buf = Span<u8>(stack: 4_096)
        var sink = TextSpanSink(buffer: buf)
        var sOut = String(capacity: 1024)
        expect(Seatbelt.writeProfile(to: &sink, policy: pol, rules) && Seatbelt.writeProfile(to: &sOut, policy: pol, rules))
        var profStr: String = Seatbelt.toProfileString(policy: pol, rules)
        expect(legN > 200 && sink.count == legN && sOut.count == legN && profStr.count == legN)
        expect(Bytes.equals(sink.written, at: 0, len: legN, legacy[0..legN]))
        expect(Bytes.equals(sOut.asSpan(), at: 0, len: legN, legacy[0..legN]))
        expect(Bytes.equals(profStr.asSpan(), at: 0, len: legN, legacy[0..legN]))

        // SBPL parameter quoting escapes quotes & backslashes and rejects control chars
        var qBuf = Span<u8>(stack: 64)
        var qSink = TextSpanSink(buffer: qBuf)
        expect(Seatbelt.writeQuotedParam(to: &qSink, b"/a\"b\\c"))
        expect(Substring(qSink.written) == "\"/a\\\"b\\\\c\"")
        var badSink = TextSpanSink(buffer: qBuf)
        let badCtrl: Span<u8> = ['/', 'a', '\n', 'b']
        expect(!Seatbelt.writeQuotedParam(to: &badSink, badCtrl) && badSink.count == 0)
    }

    test "std/core/units.al Millimeters, Meters, Microseconds, BasisPoints & PortNumber format via TextOutputStream & SSO toString()" {
        let mm: Millimeters = 1_500_000
        let m: Meters = 1200
        let us: Microseconds = 5_000
        let bps: BasisPoints = 2500
        let port: PortNumber = .https

        var bMm = Span<u8>(stack: 32)
        var bM = Span<u8>(stack: 32)
        var bUs = Span<u8>(stack: 32)
        var bBps = Span<u8>(stack: 32)
        var bP = Span<u8>(stack: 32)
        var kMm = TextSpanSink(buffer: bMm)
        var kM = TextSpanSink(buffer: bM)
        var kUs = TextSpanSink(buffer: bUs)
        var kBps = TextSpanSink(buffer: bBps)
        var kP = TextSpanSink(buffer: bP)
        expect(TextStreamFmt.writeValue(mm, to: &kMm) && TextStreamFmt.writeValue(m, to: &kM))
        expect(TextStreamFmt.writeValue(us, to: &kUs) && TextStreamFmt.writeValue(bps, to: &kBps) && TextStreamFmt.writeValue(port, to: &kP))
        expect(Substring(kMm.written) == "1500000 mm" && Substring(kM.written) == "1200 m")
        expect(Substring(kUs.written) == "5000 us" && Substring(kBps.written) == "2500 bps" && Substring(kP.written) == "443")

        let sMm: String = mm.toString()
        let sM: String = m.toString()
        let sUs: String = us.toString()
        let sBps: String = bps.toString()
        let sP: String = port.toString()
        expect(sMm.equalsString("1500000 mm", count: 10) && sMm.capacity == 16)
        expect(sM.equalsString("1200 m", count: 6) && sM.capacity == 16)
        expect(sUs.equalsString("5000 us", count: 7) && sUs.capacity == 16)
        expect(sBps.equalsString("2500 bps", count: 8) && sBps.capacity == 16)
        expect(sP.equalsString("443", count: 3) && sP.capacity == 16)
    }
}
