/// Wave 88 (`t1085` — `BSOTA-56 W88-A`) Verification Suite:
/// 1. `ProcessExit` `TextOutputStreamable` (`"exit(0)"`, `"exit(42)"`, `"signal(9)"`, `"unknown"`) across
///    0-alloc `TextSpanSink` and inline SSO `toString()` (`capacity == 16`);
/// 2. `Command.writeDescription` & `toDescriptionString()` quoting spaces/quotes/metacharacters & stripping
///    ANSI/control sequences via `TerminalSanitizer` with `TextSpanSink` & `String` parity;
/// 3. `ProcessArgs.sliceAt` & `ProcessArgs.writeArgv` across `TextSpanSink` & `String` — all with `0` leaks!
proven mod compiler.tests.t_bsota56_process_text_stream

use al.std.core.bytes
use al.std.process.args
use al.std.process.command
use al.std.process.types
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

suite "Wave 88 t1085 (BSOTA-56 W88-A): ProcessExit, Command & ProcessArgs TextOutputStream" {
    test "ProcessExit conforms to TextOutputStreamable with 0-alloc TextSpanSink & inline SSO toString()" {
        let e0 = ProcessExit.fromWaitStatus(0)
        let e42 = ProcessExit.fromWaitStatus(42 << 8)
        let sig9 = ProcessExit.fromWaitStatus(9, timedOut: true)
        let unk = ProcessExit(code: -1, signal: 0, timedOut: false, outputTruncated: false)

        var b0 = Span<u8>(stack: 16)
        var b42 = Span<u8>(stack: 16)
        var b9 = Span<u8>(stack: 16)
        var bU = Span<u8>(stack: 16)
        var k0 = TextSpanSink(buffer: b0)
        var k42 = TextSpanSink(buffer: b42)
        var k9 = TextSpanSink(buffer: b9)
        var kU = TextSpanSink(buffer: bU)
        expect(TextStreamFmt.writeValue(e0, to: &k0) && TextStreamFmt.writeValue(e42, to: &k42))
        expect(TextStreamFmt.writeValue(sig9, to: &k9) && TextStreamFmt.writeValue(unk, to: &kU))
        expect(Substring(k0.written) == "exit(0)" && Substring(k42.written) == "exit(42)")
        expect(Substring(k9.written) == "signal(9)" && Substring(kU.written) == "unknown")

        let s0: String = e0.toString()
        let s42: String = e42.toString()
        let s9: String = sig9.toString()
        let sU: String = unk.toString()
        expect(s0.equalsString("exit(0)", count: 7) && s0.capacity == 16)
        expect(s42.equalsString("exit(42)", count: 8) && s42.capacity == 16)
        expect(s9.equalsString("signal(9)", count: 9) && s9.capacity == 16)
        expect(sU.equalsString("unknown", count: 7) && sU.capacity == 16)
    }

    test "Command.writeDescription & toDescriptionString quote spaces/quotes and strip ANSI/control bytes cleanly" {
        var cmd = Command("git")
        cmd.arg("commit")
        cmd.arg("-m")
        cmd.arg("hello \"world\"")
        // Hostile arg containing ESC [ 3 1 m ANSI escape sequence around "red"
        let ansiArg: Span<u8> = [0x1B, '[', '3', '1', 'm', 'r', 'e', 'd', 0x1B, '[', '0', 'm']
        cmd.arg(ansiArg)
        cmd.arg("")

        var buf = Span<u8>(stack: 256)
        var sink = TextSpanSink(buffer: buf)
        var sOut = String()
        expect(cmd.writeDescription(to: &sink) && cmd.writeDescription(to: &sOut))
        let desc: String = cmd.toDescriptionString()
        let want: Span<u8> = b"git commit -m \"hello \\\"world\\\"\" red \"\""
        expect(sink.count == want.count && sOut.count == want.count && desc.count == want.count)
        expect(Bytes.equals(sink.written, at: 0, len: want.count, want))
        expect(Bytes.equals(sOut.asSpan(), at: 0, len: want.count, want))
        expect(desc.equalsString("git commit -m \"hello \\\"world\\\"\" red \"\"", count: want.count))
    }

    test "ProcessArgs.sliceAt & writeArgv stream argv safely to TextSpanSink & String" {
        var ptrs: Span<u64> = ["al" as u64, "build" as u64, "--release" as u64]
        expect(ProcessArgs.sliceAt(argc: 3, ptrs.ptr, index: 0) == "al")
        expect(ProcessArgs.sliceAt(argc: 3, ptrs.ptr, index: 2) == "--release")
        expect(ProcessArgs.sliceAt(argc: 3, ptrs.ptr, index: 9).isEmpty)

        var buf = Span<u8>(stack: 64)
        var sink = TextSpanSink(buffer: buf)
        var str = String()
        expect(ProcessArgs.writeArgv(to: &sink, argc: 3, ptrs.ptr) && ProcessArgs.writeArgv(to: &str, argc: 3, ptrs.ptr))
        expect(Substring(sink.written) == "al build --release" && Bytes.equals(sink.written, at: 0, len: 18, str.asSpan()))
    }
}
