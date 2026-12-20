internal import AlHarness
internal import Foundation

@main
struct AlHarnessCLI {
    struct Options {
        var manifestPath: String = "harness.toml"
        var rootDir: String = FileManager.default.currentDirectoryPath
        var profile: HarnessProfile = .fast
        var axisFilter: Set<HarnessAxis>?
        var baselinePath: String?
        var writeBaselinePath: String?
        var jsonOut: String?
        var sarifOut: String?
        var markdownOut: String?
        var alBinaryPath: String?
    }

    private static func writeStderr(_ message: String) {
        FileHandle.standardError.write(Data(message.utf8))
    }

    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard !args.isEmpty else {
            printUsage()
            exit(1)
        }
        switch args[0] {
            case "run":
                runCommand(Array(args.dropFirst()))
            case "--help", "-h", "help":
                printUsage()
            default:
                writeStderr("al-harness: unknown command '\(args[0])'\n")
                printUsage()
                exit(2)
        }
    }

    private static func runCommand(_ args: [String]) {
        let opts = parseOptions(args)
        let manifestFullPath =
            opts.manifestPath.hasPrefix("/")
            ? opts.manifestPath
            : "\(opts.rootDir)/\(opts.manifestPath)"

        let manifest: HarnessManifest
        do {
            manifest = try HarnessManifest.load(fromPath: manifestFullPath)
        } catch {
            writeStderr("al-harness: \(error.message)\n")
            exit(2)
        }

        let baseline: HarnessReport?
        if let bp = opts.baselinePath ?? manifest.baselinePath {
            let fullBP = bp.hasPrefix("/") ? bp : "\(opts.rootDir)/\(bp)"
            if FileManager.default.fileExists(atPath: fullBP) {
                do {
                    baseline = try HarnessReport.loadBaseline(fromPath: fullBP)
                } catch {
                    writeStderr("al-harness: \(error.message)\n")
                    exit(2)
                }
            } else {
                baseline = nil
            }
        } else {
            baseline = nil
        }

        let runner = HarnessRunner(providers: HarnessRunner.defaultProviders())
        let report = runner.run(
            manifest: manifest,
            rootDir: opts.rootDir,
            profile: opts.profile,
            axisFilter: opts.axisFilter,
            baseline: baseline,
            alBinaryPath: opts.alBinaryPath
        )

        emitOutputs(report: report, opts: opts)
        print(HarnessRenderer.renderMarkdown(report))
        if !report.allPassed {
            exit(1)
        }
    }

    private static func emitOutputs(report: HarnessReport, opts: Options) {
        if let jsonPath = opts.jsonOut {
            writeOrExit(HarnessRenderer.renderJSON(report), to: jsonPath)
        }
        if let sarifPath = opts.sarifOut {
            writeOrExit(HarnessRenderer.renderSARIF(report), to: sarifPath)
        }
        if let mdPath = opts.markdownOut {
            writeOrExit(HarnessRenderer.renderMarkdown(report), to: mdPath)
        }
        if let baseOut = opts.writeBaselinePath {
            writeOrExit(HarnessRenderer.renderJSON(report), to: baseOut)
        }
    }

    private static func writeOrExit(_ content: String, to path: String) {
        do {
            try HarnessAtomicIO.writeAtomically(content, toPath: path)
        } catch {
            writeStderr("al-harness: failed writing '\(path)': \(error.message)\n")
            exit(2)
        }
    }

    private static func parseOptions(_ args: [String]) -> Options {
        var opts = Options()
        var idx = 0
        while idx < args.count {
            let arg = args[idx]
            if arg.hasPrefix("--profile=") {
                opts.profile = parseProfile(String(arg.dropFirst("--profile=".count)))
                idx += 1
            } else if arg == "--profile", idx + 1 < args.count {
                opts.profile = parseProfile(args[idx + 1])
                idx += 2
            } else if arg == "--manifest", idx + 1 < args.count {
                opts.manifestPath = args[idx + 1]
                idx += 2
            } else if arg == "--root", idx + 1 < args.count {
                opts.rootDir = args[idx + 1]
                idx += 2
            } else if arg == "--axis", idx + 1 < args.count {
                opts.axisFilter = parseAxisFilter(args[idx + 1])
                idx += 2
            } else if arg == "--baseline", idx + 1 < args.count {
                opts.baselinePath = args[idx + 1]
                idx += 2
            } else if arg == "--write-baseline", idx + 1 < args.count {
                opts.writeBaselinePath = args[idx + 1]
                idx += 2
            } else if arg == "--json", idx + 1 < args.count {
                opts.jsonOut = args[idx + 1]
                idx += 2
            } else if arg == "--sarif", idx + 1 < args.count {
                opts.sarifOut = args[idx + 1]
                idx += 2
            } else if arg == "--markdown", idx + 1 < args.count {
                opts.markdownOut = args[idx + 1]
                idx += 2
            } else if arg == "--al-bin", idx + 1 < args.count {
                opts.alBinaryPath = args[idx + 1]
                idx += 2
            } else {
                writeStderr("al-harness: unrecognized option '\(arg)'\n")
                exit(2)
            }
        }
        return opts
    }

    private static func parseProfile(_ raw: String) -> HarnessProfile {
        guard let p = HarnessProfile(rawValue: raw.lowercased()) else {
            writeStderr("al-harness: invalid profile '\(raw)' (expected fast|full)\n")
            exit(2)
        }
        return p
    }

    private static func parseAxisFilter(_ raw: String) -> Set<HarnessAxis> {
        var axes: Set<HarnessAxis> = []
        for token in raw.split(separator: ",") {
            guard let axis = HarnessAxis(rawValue: token.trimmingCharacters(in: .whitespaces).uppercased()) else {
                writeStderr("al-harness: invalid axis '\(token)' (expected A..F)\n")
                exit(2)
            }
            axes.insert(axis)
        }
        return axes
    }

    private static func printUsage() {
        writeStderr(
            """
            al-harness — Generic 6-axis Quality, Safety, Security, Correctness & Performance Harness
            Usage:
              al-harness run [--manifest harness.toml] [--root <dir>] [--profile fast|full]
                             [--axis A,B,C,D,E,F] [--baseline <in.json>] [--write-baseline <out.json>]
                             [--json <out.json>] [--sarif <out.sarif>] [--markdown <out.md>]
                             [--al-bin <path/to/al>]

            """
        )
    }
}
