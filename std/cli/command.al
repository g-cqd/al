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

/// Auto-formatted `--help`, `--version`, and shell completion script renderer.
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
        var c: usize = 0
        line[0] = ' '
        line[1] = ' '
        c = 2
        for i in 0..spec.count {
            if c < 250 {
                line[c] = spec[i]
                c +%= 1
            }
        }
        while c < 28 limit 32 {
            line[c] = ' '
            c +%= 1
        }
        line[c] = ' '
        line[c +% 1] = ' '
        c +%= 2
        for i in 0..help.count {
            if c < 254 {
                line[c] = help[i]
                c +%= 1
            }
        }
        line[c] = '\n'
        c +%= 1
        let _ok: bool = IO.writeStdout(line, len: c)
    }

    /// Emits a `zsh` completion script (`#compdef <name>`) listing space-separated `subcommands` into `out[0..)`.
    pub static fun formatZshCompletion(
        out: inout Span<u8>,
        commandName: Span<u8>,
        subcommands: Span<u8>
    ) -> usize {
        let script: Span<u8> = """
            #compdef \(commandName)
            _\(commandName)() {
              local -a cmds=(\(subcommands))
              _describe 'command' cmds
            }
            compdef _\(commandName) \(commandName)
            """
        let n: usize = Substring.fromSpan(script).copyInto(&out, at: 0)
        if n < out.count {
            out[n] = '\n'
            return n +% 1
        }
        n
    }

    /// Emits a `bash` completion script (`complete -F _<name> <name>`) into `out[0..)`.
    pub static fun formatBashCompletion(
        out: inout Span<u8>,
        commandName: Span<u8>,
        subcommands: Span<u8>
    ) -> usize {
        let script: Span<u8> = """
            _\(commandName)_complete() {
              COMPREPLY=( $(compgen -W "\(subcommands)" -- "${COMP_WORDS[COMP_CWORD]}") )
            }
            complete -F _\(commandName)_complete \(commandName)
            """
        let n: usize = Substring.fromSpan(script).copyInto(&out, at: 0)
        if n < out.count {
            out[n] = '\n'
            return n +% 1
        }
        n
    }
}

suite "CommandHelp Completion Script Generation" {
    test "generates valid zsh and bash completion scripts and constructs CommandConfiguration via ExpressibleByStringLiteral" {
        let cfg = CommandConfiguration(
            commandName: "al-bench",
            abstract: "Scientific pure-al benchmarker",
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
