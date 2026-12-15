internal import AlPackage
internal import Foundation

extension AlCLI {
    static func runPackageCommand(_ args: [String]) {
        guard args.count >= 2 else {
            writeStderr(
                "usage: al pkg <build|check|tree|init> <dir> [--target macho|elf|llvm|bc|wasm] [--lto]\n"
            )
            exit(1)
        }
        let sub = args[0]
        let dir = args[1]
        do {
            switch sub {
                case "build":
                    let target = optionValue(args, flag: "--target") ?? "macho"
                    let useLTO = args.contains("--lto")
                    let res = try PackageBuilder.build(packageDir: dir, target: target, lto: useLTO)
                    for entry in res.entries {
                        let state = entry.cacheHit ? "cached" : "built"
                        print(
                            "[\(state)] \(entry.name) (\(entry.artifactBytes)B, hash: \(entry.contentHash.prefix(12)))"
                        )
                    }
                    if let ltoObj = res.ltoObjectPath {
                        let ltoBytes = (try? Data(contentsOf: URL(fileURLWithPath: ltoObj)).count) ?? 0
                        let ltoName = URL(fileURLWithPath: ltoObj).lastPathComponent
                        print("[lto] \(ltoName) (\(ltoBytes)B) -> \(ltoObj)")
                    }
                    print("lockfile: \(res.lockfilePath)")
                case "check":
                    let report = try DependencyGraph.check(packageDir: dir)
                    if optionValue(args, flag: "--format") == "sarif" {
                        print(report.toSARIFJSON())
                        if !report.isClean { exit(1) }
                    } else if report.isClean {
                        print(
                            "pkg check ok: \(report.rootPackage) (\(report.topologicalOrder.count) package(s), 0 cycles, 0 violations)"
                        )
                    } else {
                        for v in report.violations { writeStderr("pkg check error: \(v)\n") }
                        exit(1)
                    }
                case "tree":
                    print(try DependencyGraph.renderTree(packageDir: dir))
                case "init":
                    let explicitName = optionValue(args, flag: "--name")
                    let name: String?
                    if let explicitName {
                        name = explicitName
                    } else if args.count >= 3 {
                        if args[2].hasPrefix("-") {
                            writeStderr(
                                "al pkg init error: unknown or incomplete option '\(args[2])' (use --name <identifier>)\n"
                            )
                            exit(1)
                        }
                        name = args[2]
                    } else {
                        name = nil
                    }
                    try DependencyGraph.initPackage(at: dir, name: name)
                    print("initialized al package at \(dir)")
                case "sbom":
                    print(try SbomGenerator.generateJSON(packageDir: dir))
                case "swift-c11", "xcframework", "bindgen-swift":
                    runSwiftBindgenSubcommand(sub: sub, args: args)
                default:
                    writeStderr("unknown al pkg subcommand '\(sub)'\n")
                    exit(1)
            }
        } catch {
            writeStderr("al pkg error: \(error.message)\n")
            exit(1)
        }
    }
}
