internal import AlVerify
internal import Foundation

extension AlCLI {
    static func runCoverageCommand(_ args: [String]) {
        guard let targetPath = args.first else {
            fputs("usage: al coverage <file_or_dir> [--json]\n", stderr)
            exit(1)
        }
        let asJSON = args.contains("--json")
        var isDir: ObjCBool = false
        let paths: [String]
        let baseDir: String?
        if FileManager.default.fileExists(atPath: targetPath, isDirectory: &isDir), isDir.boolValue {
            paths = collectCoverageAlFiles(in: targetPath)
            baseDir = targetPath
        } else {
            paths = [targetPath]
            baseDir = nil
        }

        let report = CoverageAnalyzer.analyze(paths: paths, baseDir: baseDir)
        if asJSON {
            do {
                print(try report.encodeJSON())
            } catch {
                fputs("al coverage json error: \(error)\n", stderr)
                exit(1)
            }
        } else {
            print(report.formatText())
        }
    }

    private static func collectCoverageAlFiles(in dirPath: String) -> [String] {
        guard let enumerator = FileManager.default.enumerator(atPath: dirPath) else { return [] }
        var out: [String] = []
        while let rel = enumerator.nextObject() as? String {
            if rel.hasSuffix(".al") {
                out.append((dirPath as NSString).appendingPathComponent(rel))
            }
        }
        return out.sorted()
    }
}
