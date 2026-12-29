/// Wave 86 (`t1076` — `BSOTA-56 W86-B`) Verification Suite:
/// 1. `CommandHelp` `TextOutputStream` streaming (`writeHeader`, `writeVersion`, `writeSection`, `writeRow`,
///    `writeZshCompletion`, `writeBashCompletion`) byte-for-byte parity across 0-alloc `TextSpanSink` & `String`;
/// 2. `CLIDiagnostics` `TextOutputStream` streaming (`writeError`, `writeUnknownOption` with & without
///    Levenshtein typo suggestion) across `TextSpanSink` & `String` — all with `0` leaks!
proven mod compiler.tests.t_bsota56_cli_text_stream

use al.std.cli.args
use al.std.cli.command
use al.std.core.bytes
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

suite "Wave 86 t1076 (BSOTA-56 W86-B): std/cli TextOutputStream Formatters" {
    test "CommandHelp writeHeader/Version/Section/Row & shell completions match identically on TextSpanSink & String" {
        let cfg = CommandConfiguration(
            commandName: "al-bench",
            abstract: "Scientific benchmarker",
            version: "0.86.0",
            usage: "al-bench <subcommand> [options]"
        )
        var buf = Span<u8>(stack: 512)

        var hSink = TextSpanSink(buffer: buf)
        var hStr = String()
        expect(CommandHelp.writeHeader(to: &hSink, cfg) && CommandHelp.writeHeader(to: &hStr, cfg))
        expect(Substring(hSink.written) == "OVERVIEW: Scientific benchmarker\n\nUSAGE: al-bench <subcommand> [options]\n")
        expect(hSink.count == hStr.count && Bytes.equals(hSink.written, at: 0, len: hSink.count, hStr.asSpan()))

        var vSink = TextSpanSink(buffer: buf)
        var vStr = String()
        expect(CommandHelp.writeVersion(to: &vSink, cfg) && CommandHelp.writeVersion(to: &vStr, cfg))
        expect(Substring(vSink.written) == "al-bench 0.86.0\n" && vStr.capacity == 16 && Bytes.equals(vSink.written, at: 0, len: vSink.count, vStr.asSpan()))

        var secSink = TextSpanSink(buffer: buf)
        var secStr = String()
        expect(CommandHelp.writeSection(to: &secSink, b"OPTIONS") && CommandHelp.writeSection(to: &secStr, b"OPTIONS"))
        expect(Substring(secSink.written) == "\nOPTIONS:\n" && secStr.capacity == 16 && Bytes.equals(secSink.written, at: 0, len: secSink.count, secStr.asSpan()))

        var rowSink = TextSpanSink(buffer: buf)
        var rowStr = String()
        expect(CommandHelp.writeRow(to: &rowSink, b"-h, --help", help: b"Show help") && CommandHelp.writeRow(to: &rowStr, b"-h, --help", help: b"Show help"))
        expect(rowSink.count == 40 && rowSink.written[0] == ' ' && rowSink.written[2] == '-' && rowSink.written[30] == 'S' && rowSink.written[39] == '\n')
        expect(rowSink.count == rowStr.count && Bytes.equals(rowSink.written, at: 0, len: rowSink.count, rowStr.asSpan()))

        var zSink = TextSpanSink(buffer: buf)
        var zStr = String(capacity: 256)
        expect(CommandHelp.writeZshCompletion(to: &zSink, commandName: b"al", subcommands: b"build test"))
        expect(CommandHelp.writeZshCompletion(to: &zStr, commandName: b"al", subcommands: b"build test"))
        expect(Substring(zSink.written).hasPrefix("#compdef al\n_al() {") && zSink.count == zStr.count && Bytes.equals(zSink.written, at: 0, len: zSink.count, zStr.asSpan()))

        var bSink = TextSpanSink(buffer: buf)
        var bStr = String(capacity: 256)
        expect(CommandHelp.writeBashCompletion(to: &bSink, commandName: b"al", subcommands: b"build test"))
        expect(CommandHelp.writeBashCompletion(to: &bStr, commandName: b"al", subcommands: b"build test"))
        expect(Substring(bSink.written).hasPrefix("_al_complete() {") && bSink.count == bStr.count && Bytes.equals(bSink.written, at: 0, len: bSink.count, bStr.asSpan()))
    }

    test "CLIDiagnostics writeError & writeUnknownOption (with & without suggestion) stream cleanly to TextSpanSink & String" {
        var buf = Span<u8>(stack: 256)

        var eSink = TextSpanSink(buffer: buf)
        var eStr = String()
        expect(CLIDiagnostics.writeError(to: &eSink, b"missing file") && CLIDiagnostics.writeError(to: &eStr, b"missing file"))
        expect(Substring(eSink.written) == "error: missing file\n" && Bytes.equals(eSink.written, at: 0, len: eSink.count, eStr.asSpan()))

        // Close typo (editDistance <= 2) includes hint line
        var u1Sink = TextSpanSink(buffer: buf)
        var u1Str = String()
        expect(CLIDiagnostics.writeUnknownOption(to: &u1Sink, "--round", suggestion: "--rounds"))
        expect(CLIDiagnostics.writeUnknownOption(to: &u1Str, "--round", suggestion: "--rounds"))
        expect(Substring(u1Sink.written) == "error: unknown option '--round'\nhint: did you mean '--rounds'?\n")
        expect(u1Sink.count == u1Str.count && Bytes.equals(u1Sink.written, at: 0, len: u1Sink.count, u1Str.asSpan()))

        // Distant suggestion (editDistance > 2) omits hint line
        var u2Sink = TextSpanSink(buffer: buf)
        expect(CLIDiagnostics.writeUnknownOption(to: &u2Sink, "--xyz", suggestion: "--rounds"))
        expect(Substring(u2Sink.written) == "error: unknown option '--xyz'\n")
    }
}
