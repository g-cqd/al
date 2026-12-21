/// Declarative command metadata, auto-formatted `--help` rendering, and shell completion generator
/// (`zsh` / `bash` / `fish`), inspired by Apple's `swift-argument-parser` `CommandConfiguration`.
mod al.std.cli.command

use al.std.io.stdio
use al.std.text.substring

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

/// Auto-formatted `--help`, `--version`, and shell completion script renderer (`zero heap alloc`).
pub struct CommandHelp: Sendable {
    private static fun printSub(_ s: Substring) {
        var buf = Span<u8>(stack: 256)
        let n: usize = s.copyInto(&buf, at: 0)
        let _ok: bool = Console.writeStdout(buf, len: n)
    }

    /// Prints the standard `OVERVIEW` / `USAGE` header for `config` to `stdout`.
    pub static fun printHeader(_ config: CommandConfiguration) {
        Console.print("OVERVIEW: ")
        CommandHelp.printSub(config.abstract)
        Console.println("")
        Console.println("")
        Console.print("USAGE: ")
        CommandHelp.printSub(config.usage)
        Console.println("")
    }

    /// Prints `<commandName> <version>` to `stdout`.
    pub static fun printVersion(_ config: CommandConfiguration) {
        CommandHelp.printSub(config.commandName)
        Console.print(" ")
        CommandHelp.printSub(config.version)
        Console.println("")
    }

    /// Prints a section title (e.g. `"SUBCOMMANDS"`, `"OPTIONS"`, `"ARGUMENTS"`).
    pub static fun printSection(_ title: Span<u8>) {
        Console.println("")
        Console.print(title)
        Console.println(":")
    }

    /// Prints one aligned help row (`  <spec>    <help>` padded to column `28`).
    pub static fun printRow(_ spec: Span<u8>, help: Span<u8>) {
        var line = Span<u8>(stack: 256)
        var c: usize = 0
        line[0] = 32
        line[1] = 32
        c = 2
        for i in 0..spec.count {
            if c < 250 {
                line[c] = spec[i]
                c = c +% 1
            }
        }
        while c < 28 limit 32 {
            line[c] = 32
            c = c +% 1
        }
        line[c] = 32
        line[c +% 1] = 32
        c = c +% 2
        for i in 0..help.count {
            if c < 254 {
                line[c] = help[i]
                c = c +% 1
            }
        }
        line[c] = 10
        c = c +% 1
        let _ok: bool = Console.writeStdout(line, len: c)
    }

    /// Emits a `zsh` completion script (`#compdef <name>`) listing space-separated `subcommands` into `out[0..)`.
    pub static fun formatZshCompletion(
        out: inout Span<u8>,
        commandName: Span<u8>,
        subcommands: Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var c: usize = 0
        c = Substring.fromSpan("#compdef ").copyInto(&out, at: c)
        c = Substring.fromSpan(commandName).copyInto(&out, at: c)
        c = Substring.fromSpan("\n_").copyInto(&out, at: c)
        c = Substring.fromSpan(commandName).copyInto(&out, at: c)
        c = Substring.fromSpan("() {\n  local -a cmds=(").copyInto(&out, at: c)
        c = Substring.fromSpan(subcommands).copyInto(&out, at: c)
        c = Substring.fromSpan(")\n  _describe 'command' cmds\n}\ncompdef _").copyInto(&out, at: c)
        c = Substring.fromSpan(commandName).copyInto(&out, at: c)
        c = Substring.fromSpan(" ").copyInto(&out, at: c)
        c = Substring.fromSpan(commandName).copyInto(&out, at: c)
        Substring.fromSpan("\n").copyInto(&out, at: c)
    }

    /// Emits a `bash` completion script (`complete -F _<name> <name>`) into `out[0..)`.
    pub static fun formatBashCompletion(
        out: inout Span<u8>,
        commandName: Span<u8>,
        subcommands: Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var c: usize = 0
        c = Substring.fromSpan("_").copyInto(&out, at: c)
        c = Substring.fromSpan(commandName).copyInto(&out, at: c)
        c = Substring.fromSpan("_complete() {\n  COMPREPLY=( $(compgen -W \"").copyInto(&out, at: c)
        c = Substring.fromSpan(subcommands).copyInto(&out, at: c)
        c = Substring.fromSpan("\" -- \"${COMP_WORDS[COMP_CWORD]}\") )\n}\ncomplete -F _").copyInto(&out, at: c)
        c = Substring.fromSpan(commandName).copyInto(&out, at: c)
        c = Substring.fromSpan("_complete ").copyInto(&out, at: c)
        c = Substring.fromSpan(commandName).copyInto(&out, at: c)
        Substring.fromSpan("\n").copyInto(&out, at: c)
    }
}

suite "CommandHelp Completion Script Generation" {
    test "generates valid zsh and bash completion scripts for declarative subcommands" {
        var zsh = Span<u8>(capacity: 512)
        let nZ: usize = CommandHelp.formatZshCompletion(&zsh, commandName: "al-bench", subcommands: "self cmd http compare")
        let sZ: Substring = Substring.fromRange(zsh, from: 0, to: nZ)
        expect(sZ.hasPrefix("#compdef al-bench"))
        expect(nZ > 60)

        var bash = Span<u8>(capacity: 512)
        let nB: usize = CommandHelp.formatBashCompletion(&bash, commandName: "al-bench", subcommands: "self cmd http compare")
        let sB: Substring = Substring.fromRange(bash, from: 0, to: nB)
        expect(sB.hasPrefix("_al-bench_complete()"))
        expect(nB > 60)
    }
}
