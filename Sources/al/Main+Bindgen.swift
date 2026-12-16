internal import AlBindgenSwift
internal import AlCheck
internal import AlParse
internal import Foundation

extension AlCLI {
    static func runSwiftBindgenSubcommand(sub: String, args: [String]) {
        guard args.count >= 2 else {
            writeStderr(
                "usage: al pkg <swift-c11|xcframework|bindgen-swift> <file.al> -o <outPath> [--name <SwiftModule>] [--platforms macos,ios,ios-sim]\n"
            )
            exit(1)
        }
        let filePath = args[1]
        let outPath = optionValue(args, flag: "-o") ?? "./AlSwiftOutput"
        let modName = optionValue(args, flag: "--name") ?? defaultSwiftModuleName(from: filePath)
        guard let src = try? String(contentsOfFile: filePath, encoding: .utf8) else {
            writeStderr("al pkg \(sub) error: cannot read '\(filePath)'\n")
            exit(1)
        }
        do {
            let parsed = try Parser.parse(src)
            let resolved = ModuleLoader.resolve(parsed, filePath: filePath)
            let checked = Checker.check(resolved)
            guard checked.isValid else {
                for d in checked.diagnostics { writeStderr("check error: \(d.message)\n") }
                exit(1)
            }
            switch sub {
                case "swift-c11":
                    if checked.readsTarget {
                        writeStderr(
                            "al pkg swift-c11 error: portable C11 SwiftPM package cannot embed target-specialized branches (module reads 'Target' facts)\n"
                        )
                        exit(1)
                    }
                    let art = try SwiftPackageAndXCFramework.generateTierCSwiftPackage(
                        checked: checked,
                        swiftModuleName: modName,
                        outputDir: outPath
                    )
                    print(
                        "generated Tier C pure-C11 SwiftPM package '\(art.swiftModuleName)' (\(art.cModuleName)) -> \(art.outputDirectory)"
                    )
                case "xcframework":
                    let plats = (optionValue(args, flag: "--platforms") ?? "macos,ios,ios-sim")
                        .split(separator: ",")
                        .map(String.init)
                    let art = try SwiftPackageAndXCFramework.buildXCFramework(
                        module: resolved,
                        swiftModuleName: modName,
                        outputPath: outPath,
                        platforms: plats
                    )
                    print(
                        "built Tier B XCFramework '\(art.swiftModuleName)' (\(art.slices.joined(separator: ", "))) -> \(art.outputDirectory)"
                    )
                case "bindgen-swift":
                    try emitBindgenSwiftFiles(checked: checked, modName: modName, outPath: outPath)
                default:
                    break
            }
        } catch {
            writeStderr("al pkg \(sub) error: \(error)\n")
            exit(1)
        }
    }

    private static func emitBindgenSwiftFiles(
        checked: CheckedModule,
        modName: String,
        outPath: String
    ) throws {
        let hdr = SwiftBindgenHeader.generate(checked: checked, swiftModuleName: modName, useCABIThunks: true)
        let sw = SwiftBindgenWrapper.generate(
            checked: checked,
            swiftModuleName: modName,
            cModuleName: hdr.cModuleName,
            useCABIThunks: true
        )
        let dir = URL(fileURLWithPath: outPath)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try hdr.headerSource.write(
            to: dir.appendingPathComponent(hdr.headerFilename),
            atomically: true,
            encoding: .utf8
        )
        try hdr.moduleMapSource.write(
            to: dir.appendingPathComponent("module.modulemap"),
            atomically: true,
            encoding: .utf8
        )
        try sw.write(to: dir.appendingPathComponent("\(modName).swift"), atomically: true, encoding: .utf8)
        print("generated Swift 6 bindings (\(hdr.headerFilename), module.modulemap, \(modName).swift) -> \(outPath)")
    }

    private static func defaultSwiftModuleName(from filePath: String) -> String {
        let stem = URL(fileURLWithPath: filePath).deletingPathExtension().lastPathComponent
        let parts = stem.split { !$0.isLetter && !$0.isNumber }
        let camel = parts.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
        return camel.isEmpty ? "AlModule" : "Al\(camel)"
    }
}
