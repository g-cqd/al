internal import AlVerify
internal import Foundation

extension AlCLI {
    static func runCoverageCommand(_ args: [String]) {
        guard let targetPath = args.first else {
            writeStderr("usage: al coverage <file_or_dir> [--json] [--rtm]\n")
            exit(1)
        }
        let asJSON = args.contains("--json")
        let showRTM = args.contains("--rtm")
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

        if showRTM {
            let rtm = CoverageAnalyzer.analyzeRTMAndMCDC(paths: paths, baseDir: baseDir)
            if asJSON {
                do { print(try rtm.encodeJSON()) } catch {
                    writeStderr("al coverage rtm json error: \(error)\n")
                    exit(1)
                }
            } else {
                print(rtm.formatText())
            }
            return
        }

        let report = CoverageAnalyzer.analyze(paths: paths, baseDir: baseDir)
        if asJSON {
            do {
                print(try report.encodeJSON())
            } catch {
                writeStderr("al coverage json error: \(error)\n")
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
