/// Declarative command metadata, auto-formatted `--help` rendering, and shell completion generator
/// (`zsh` / `bash` / `fish`), inspired by Apple's `swift-argument-parser` `CommandConfiguration`.
///
/// ```al
/// let cfg = CommandConfiguration(commandName: "al", abstract: "Verified compiler", version: "1.0.0", usage: "al <cmd>")
/// var zsh = Span<u8>(capacity: 256)
/// cfg.commandName == "al" && CommandHelp.formatZshCompletion(&zsh, commandName: "al", subcommands: "build test") > 40
/// ```
proven mod al.std.cli.command

use al.std.io.stdio
use al.std.text.substring
use al.std.text.text_stream

/// Declarative command metadata matching `swift-argument-parser`'s `CommandConfiguration`.
pub struct CommandConfiguration: Sendable {
    /// Command binary or subcommand name (e.g. `"al-bench"`).
    pub let commandName: Substring
    /// One-line summary displayed at the top of `--help`.
    pub let abstract: Substring
    /// Semantic version string displayed by `--version`.
    pub let version: Substring
    /// Usage synopsis line displayed after `USAGE:`.
    pub let usage: Substring
}

/// Auto-formatted `--help`, `--version`, and shell completion script renderer (`stdout` & `TextOutputStream`).
pub struct CommandHelp: Sendable {
    /// Prints the standard `OVERVIEW` / `USAGE` header for `config` to `stdout`.
    pub static fun printHeader(_ config: CommandConfiguration)
    spec { effects io.stdio } {
        IO.println("""
            OVERVIEW: \(config.abstract)

            USAGE: \(config.usage)
            """)
    }

    /// Prints `<commandName> <version>` to `stdout`.
    pub static fun printVersion(_ config: CommandConfiguration)
    spec { effects io.stdio } {
        IO.println("\(config.commandName) \(config.version)")
    }

    /// Prints a section title (e.g. `"SUBCOMMANDS"`, `"OPTIONS"`, `"ARGUMENTS"`).
    pub static fun printSection(_ title: Span<u8>)
    spec { effects io.stdio } {
        IO.println("\n\(title):")
    }

    /// Prints one aligned help row (`  <spec>    <help>` padded to column `28`).
    pub static fun printRow(_ spec: Span<u8>, help: Span<u8>)
    spec { effects io.stdio } {
        var line = Span<u8>(stack: 256)
        var sink = TextSpanSink(buffer: line)
        _ = CommandHelp.writeRow(to: &sink, spec, help: help)
        let _ok: bool = IO.writeStdout(line, len: sink.count)
    }

    /// Emits a `zsh` completion script (`#compdef <name>`) listing space-separated `subcommands` into `out[0..)`.
    pub static fun formatZshCompletion(
        out: inout Span<u8>,
        commandName: Span<u8>,
        subcommands: Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var sink = TextSpanSink(buffer: out)
        _ = CommandHelp.writeZshCompletion(to: &sink, commandName: commandName, subcommands: subcommands)
        sink.count
    }

    /// Emits a `bash` completion script (`complete -F _<name> <name>`) into `out[0..)`.
    pub static fun formatBashCompletion(
        out: inout Span<u8>,
        commandName: Span<u8>,
        subcommands: Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var sink = TextSpanSink(buffer: out)
        _ = CommandHelp.writeBashCompletion(to: &sink, commandName: commandName, subcommands: subcommands)
        sink.count
    }

    private static fun writeSub(to stream: inout some TextOutputStream, _ s: Substring) -> bool
    spec { effects no_alloc, no_recursion } {
        if s.count == 0 || s.address == 0 { return true }
        let sp: Span<u8> = unsafe { Span(s.address as *u8, count: s.count) }
        TextStreamFmt.writeText(to: &stream, sp)
    }

    /// Streams the standard `OVERVIEW` / `USAGE` header for `config` into any `inout some TextOutputStream` (`no_alloc`).
    pub static fun writeHeader(to stream: inout some TextOutputStream, _ config: CommandConfiguration) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"OVERVIEW: ")
            && CommandHelp.writeSub(to: &stream, config.abstract)
            && TextStreamFmt.writeText(to: &stream, b"\n\nUSAGE: ")
            && CommandHelp.writeSub(to: &stream, config.usage)
            && TextStreamFmt.writeByte(to: &stream, '\n')
    }

    /// Streams `<commandName> <version>\n` into any `inout some TextOutputStream` (`no_alloc`).
    pub static fun writeVersion(to stream: inout some TextOutputStream, _ config: CommandConfiguration) -> bool
    spec { effects no_alloc, no_recursion } {
        CommandHelp.writeSub(to: &stream, config.commandName)
            && TextStreamFmt.writeByte(to: &stream, ' ')
            && CommandHelp.writeSub(to: &stream, config.version)
            && TextStreamFmt.writeByte(to: &stream, '\n')
    }

    /// Streams `\n<title>:\n` into any `inout some TextOutputStream` (`no_alloc`).
    pub static fun writeSection(to stream: inout some TextOutputStream, _ title: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeByte(to: &stream, '\n')
            && TextStreamFmt.writeText(to: &stream, title)
            && TextStreamFmt.writeText(to: &stream, b":\n")
    }

    private static fun writeSpaces(to stream: inout some TextOutputStream, count: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        var sp = Span<u8>(stack: 32)
        let n: usize = count <= 32 ? count : 32
        for i in 0..n { sp[i] = ' ' }
        TextStreamFmt.writeText(to: &stream, sp[0..n])
    }

    /// Streams one aligned help row (`  <spec>  <help>\n` padded to column `28`) into `stream` (`no_alloc`).
    pub static fun writeRow(to stream: inout some TextOutputStream, _ spec: Span<u8>, help: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        let col: usize = 2 +% spec.count
        let pad: usize = (col < 28 ? (28 -% col) : 0) +% 2
        TextStreamFmt.writeText(to: &stream, b"  ")
            && TextStreamFmt.writeText(to: &stream, spec)
            && CommandHelp.writeSpaces(to: &stream, count: pad)
            && TextStreamFmt.writeLine(to: &stream, help)
    }

    /// Streams a `zsh` completion script (`#compdef <name>`) into `stream` (`0` heap allocs on `TextSpanSink`).
    pub static fun writeZshCompletion(
        to stream: inout some TextOutputStream,
        commandName: Span<u8>,
        subcommands: Span<u8>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let ok1: bool = TextStreamFmt.writeText(to: &stream, b"#compdef ")
            && TextStreamFmt.writeLine(to: &stream, commandName)
            && TextStreamFmt.writeByte(to: &stream, '_')
            && TextStreamFmt.writeText(to: &stream, commandName)
            && TextStreamFmt.writeText(to: &stream, b"() {\n  local -a cmds=(")
        if !ok1 { return false }
        TextStreamFmt.writeText(to: &stream, subcommands)
            && TextStreamFmt.writeText(to: &stream, b")\n  _describe 'command' cmds\n}\ncompdef _")
            && TextStreamFmt.writeText(to: &stream, commandName)
            && TextStreamFmt.writeByte(to: &stream, ' ')
            && TextStreamFmt.writeLine(to: &stream, commandName)
    }

    /// Streams a `bash` completion script (`complete -F _<name>_complete <name>`) into `stream` (`no_alloc`).
    pub static fun writeBashCompletion(
        to stream: inout some TextOutputStream,
        commandName: Span<u8>,
        subcommands: Span<u8>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let ok1: bool = TextStreamFmt.writeByte(to: &stream, '_')
            && TextStreamFmt.writeText(to: &stream, commandName)
            && TextStreamFmt.writeText(to: &stream, b"_complete() {\n  COMPREPLY=( $(compgen -W \"")
            && TextStreamFmt.writeText(to: &stream, subcommands)
        if !ok1 { return false }
        TextStreamFmt.writeText(to: &stream, b"\" -- \"${COMP_WORDS[COMP_CWORD]}\") )\n}\ncomplete -F _")
            && TextStreamFmt.writeText(to: &stream, commandName)
            && TextStreamFmt.writeText(to: &stream, b"_complete ")
            && TextStreamFmt.writeLine(to: &stream, commandName)
    }
}

suite "CommandHelp Completion Script Generation" {
    test "generates valid zsh and bash completion scripts and constructs CommandConfiguration via ExpressibleByStringLiteral" {
        let cfg = CommandConfiguration(
            commandName: "al-bench",
            abstract: "Scientific al benchmarker",
            version: "0.2.0",
            usage: "al-bench <subcommand>"
        )
        expect(cfg.commandName == "al-bench" && cfg.version == "0.2.0")

        var zsh = Span<u8>(capacity: 512)
        let nZ: usize = CommandHelp.formatZshCompletion(&zsh, commandName: "al-bench", subcommands: "self cmd http compare")
        let sZ: Substring = Substring.fromRange(zsh, from: 0, to: nZ)
        expect(sZ.hasPrefix("#compdef al-bench\n_al-bench()"))
        expect(nZ > 60)

        var bash = Span<u8>(capacity: 512)
        let nB: usize = CommandHelp.formatBashCompletion(&bash, commandName: "al-bench", subcommands: "self cmd http compare")
        let sB: Substring = Substring.fromRange(bash, from: 0, to: nB)
        expect(sB.hasPrefix("_al-bench_complete()"))
        expect(nB > 60)
    }
}
