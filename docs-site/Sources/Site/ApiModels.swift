internal import Esperluette
internal import Foundation

enum AlCodeHighlight {
    static func codeHTML(for source: String) -> String {
        var writer = HTMLWriter(capacity: max(64, source.utf8.count * 2 + 32))
        writer.appendRaw("<code class=\"language-al\">")
        CodeHighlighter.highlight(source, infoString: "al", into: &writer)
        writer.appendRaw("</code>")
        return writer.string
    }

    static func preHTML(for source: String, className: String? = nil) -> String {
        if let className, !className.isEmpty {
            return "<pre class=\"\(className)\">\(codeHTML(for: source))</pre>"
        }
        return "<pre>\(codeHTML(for: source))</pre>"
    }
}

struct ApiDocParam: Sendable, Decodable {
    let name: String
    let description: String
}

struct ApiDocThrows: Sendable, Decodable {
    let typeName: String
    let description: String
}

struct ApiDocComment: Sendable, Decodable {
    let summary: String
    let discussion: String
    let params: [ApiDocParam]
    let returns: String?
    let throwsList: [ApiDocThrows]?
    let seeAlso: [String]
    let notes: [String]?
    let warnings: [String]?

    var throwsEntries: [ApiDocThrows] { throwsList ?? [] }
    var noteEntries: [String] { notes ?? [] }
    var warningEntries: [String] { warnings ?? [] }

    var docExampleCount: Int {
        var count = 0
        for rawLine in discussion.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = rawLine.drop(while: { $0 == " " || $0 == "\t" })
            if trimmed == "```al" || trimmed.hasPrefix("```al ") {
                if !trimmed.contains("ignore") {
                    count += 1
                }
            }
        }
        return count
    }
}

struct ApiMemberDetail: Sendable, Decodable {
    let kind: String
    let signature: String
    let summary: String?
}

struct ApiReference: Sendable, Decodable {
    let fromModule: String
    let fromFile: String
    let line: Int
    let snippet: String
}

struct ApiTarget: Sendable, Decodable {
    let moduleName: String
    let moduleSlug: String
    let anchor: String
}

struct ApiSymbol: Sendable, Decodable {
    let id: String
    let name: String
    let owner: String?
    let qualifiedName: String
    let anchor: String
    let moduleName: String
    let kind: String
    let visibility: String
    let isNative: Bool
    let signature: String
    let specSummary: String?
    let proofStatus: String?
    let filePath: String
    let sourceSlug: String
    let line: Int
    let doc: ApiDocComment
    let members: [ApiMemberDetail]
    let references: [ApiReference]
}

struct ApiModule: Sendable, Decodable {
    let name: String
    let slug: String
    let category: String
    let policy: String
    let isSeam: Bool
    let relativeFile: String
    let sourceSlug: String
    let summary: String
    let imports: [String]
    let source: String
    let symbols: [ApiSymbol]

    var publicSymbols: [ApiSymbol] {
        symbols.filter { $0.visibility == "public" }
    }

    var shortName: String {
        if name.hasPrefix("al.std.") {
            return String(name.dropFirst("al.std.".count))
        }
        return name
    }

    var areaKey: String {
        if let first = relativeFile.split(separator: "/").first {
            return String(first)
        }
        return category.lowercased()
    }

    func leafName(inArea area: String) -> String {
        let prefix = "\(area.lowercased())."
        if shortName.hasPrefix(prefix) {
            return String(shortName.dropFirst(prefix.count)).replacingOccurrences(of: ".", with: "/")
        }
        return shortName.replacingOccurrences(of: ".", with: "/")
    }

    var docExampleCount: Int {
        publicSymbols.reduce(0) { $0 + $1.doc.docExampleCount }
    }

    /// Plain-text summary with inline Markdown tokens (`**`, `` ` ``, `[[...]]`) stripped for card excerpts and `<meta>`.
    var plainSummary: String {
        summary
            .replacingOccurrences(of: "[[", with: "")
            .replacingOccurrences(of: "]]", with: "")
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
    }

    static func displayTitle(forArea key: String) -> String {
        switch key.lowercased() {
            case "core": "Core"
            case "collections": "Collections"
            case "concurrency": "Concurrency"
            case "crypto": "Cryptography"
            case "encoding": "Encoding"
            case "graphics": "Graphics"
            case "http": "HTTP"
            case "intrinsics": "Compiler Intrinsics"
            case "io": "I/O"
            case "math": "Math"
            case "net": "Networking"
            case "observation": "Observation"
            case "platform": "Platform"
            case "testing": "Testing"
            case "text": "Text & Markup"
            case "time": "Time"
            case "ui": "UI"
            default: key.capitalized
        }
    }

    static func description(forArea key: String) -> String {
        switch key.lowercased() {
            case "core":
                "Core protocols, numeric lattice, RegionSlab/BumpArena, spans, checked arithmetic, and errors."
            case "collections":
                "Cache-friendly Array, Swiss-table Dictionary, RingBuffer, and Sequence/Collection protocols."
            case "concurrency": "Structured TaskGroup concurrency, actors, atomics, mutexes, and channels."
            case "crypto": "Constant-time AEAD, SHA/BLAKE2b digests, Argon2, ML-KEM, CSPRNG, and obfuscation."
            case "encoding": "JSON, Protocol Buffers, Base64, LEB128, CSV, TOML, and YAML codecs."
            case "graphics":
                "TrueType/variable font rasterization, OKLab color science, Metal/CPU surfaces, and vector outlines."
            case "http": "Pure-al HTTP/1.1, HTTP/2, HTTP/3, HPACK/QPACK, SSE, and server routing."
            case "intrinsics": "Compiler-backed SIMD, atomic, memory, and target capability intrinsics."
            case "io": "Buffered streams, file descriptors, atomic files, and mmap views."
            case "math": "Sanitized floating-point math, geometry, wide integers, decimals, and SIMD math."
            case "net": "TCP/UDP sockets, IP addresses, TLS 1.3 handshake, QUIC transport, and WebSocket."
            case "observation": "Fine-grained @Observable signals, ReadMask tracking, and deterministic undo history."
            case "platform": "Image-verified Objective-C runtime bridges, Metal GPU devices, and OS capabilities."
            case "testing": "Assertions, property checks, virtual TestClock, and structured async task spies."
            case "text": "SIMD UTF-8 validation/decoding, String, ASCII, HTML sanitization, and markup parsers."
            case "time": "Monotonic clocks, calendar dates, durations, and ISO 8601 formatting."
            case "ui":
                "SwiftUI-like declarative DSL, ProMotion springs, symbol morphs, accessibility, and native windows."
            default: "Standard library modules in \(key)."
        }
    }
}

struct ApiCategoryGroup: Sendable {
    let key: String
    let title: String
    let description: String
    let modules: [ApiModule]

    var anchorID: String { "area-\(key)" }

    var symbolCount: Int {
        modules.reduce(0) { $0 + $1.publicSymbols.count }
    }

    var docExampleCount: Int {
        modules.reduce(0) { $0 + $1.docExampleCount }
    }
}

struct ApiGraph: Sendable, Decodable {
    let rootTitle: String
    let modules: [ApiModule]
    let symbolLookup: [String: ApiTarget]

    static let empty = ApiGraph(rootTitle: "al Standard Library API", modules: [], symbolLookup: [:])

    var totalPublicSymbols: Int {
        modules.reduce(0) { $0 + $1.publicSymbols.count }
    }

    var totalDocExamples: Int {
        modules.reduce(0) { $0 + $1.docExampleCount }
    }

    var provenSymbols: Int {
        modules.reduce(0) { sum, mod in
            sum
                + mod.publicSymbols
                .filter {
                    $0.proofStatus?.contains("PROVEN") == true || $0.proofStatus?.contains("VERIFIED") == true
                }
                .count
        }
    }

    var groupedCategories: [ApiCategoryGroup] {
        var byKey: [String: [ApiModule]] = [:]
        for mod in modules {
            let key = (mod.category.isEmpty ? mod.areaKey : mod.category).lowercased()
            byKey[key, default: []].append(mod)
        }
        return byKey.keys.sorted()
            .map { key in
                let sortedMods = (byKey[key] ?? []).sorted { $0.shortName < $1.shortName }
                return ApiCategoryGroup(
                    key: key,
                    title: ApiModule.displayTitle(forArea: key),
                    description: ApiModule.description(forArea: key),
                    modules: sortedMods
                )
            }
    }

    func adjacentModules(for slug: String) -> (previous: ApiModule?, next: ApiModule?) {
        let ordered = groupedCategories.flatMap(\.modules)
        guard let idx = ordered.firstIndex(where: { $0.slug == slug }) else { return (nil, nil) }
        let prev = idx > 0 ? ordered[idx - 1] : nil
        let next = idx + 1 < ordered.count ? ordered[idx + 1] : nil
        return (prev, next)
    }
}

struct ApiIndexStore: SiteStore {
    static var provider: some DataProvider<ApiGraph> {
        FileProvider<ApiGraph>.json("api-index.json")
    }

    static var defaultValue: ApiGraph { .empty }
}

struct StyleGuideStore: SiteStore {
    static var provider: some DataProvider<String> {
        FileProvider<String>.text("../docs/STYLE_GUIDE.md")
    }

    static var defaultValue: String { "" }
}

enum AlSiteURLs {
    static let host = "g-cqd.github.io"
    static let baseURL = "https://g-cqd.github.io/al"
    static let repository = "https://github.com/g-cqd/al"
}

struct ApiModuleRoute: SiteRoute {
    let slug: String

    var routePath: String {
        RoutePath.join(ApiIndexPage.routePath, slug)
    }
}
