internal import AlDoc
internal import Foundation

extension AlCLI {
    static func runDocCommand(_ args: [String]) {
        guard let inputPath = args.first else {
            fputs("usage: al doc <dir_or_file> [-o <api-index.json>] [--title <title>]\n", stderr)
            exit(1)
        }
        let outPath = optionValue(args, flag: "-o") ?? "api-index.json"
        let title = optionValue(args, flag: "--title") ?? "al Standard Library API"
        do {
            let graph = AlDocIndexer.index(rootPath: inputPath, title: title)
            let json = try graph.encodeJSON(pretty: true)
            let outURL = URL(fileURLWithPath: outPath)
            try FileManager.default.createDirectory(
                at: outURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try json.write(to: outURL, atomically: true, encoding: .utf8)
            print(
                "doc ok: \(graph.modules.count) modules, \(graph.totalSymbols) symbols (\(graph.provenSymbols) proven) -> \(outURL.path)"
            )
        } catch {
            fputs("al doc error: \(error)\n", stderr)
            exit(1)
        }
    }
}
