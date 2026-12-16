internal import Esperluette
internal import Foundation

struct ApiDocParam: Sendable, Decodable {
    let name: String
    let description: String
}

struct ApiDocComment: Sendable, Decodable {
    let summary: String
    let discussion: String
    let params: [ApiDocParam]
    let returns: String?
    let throwsDoc: String?
    let seeAlso: [String]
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
}

struct ApiCategoryGroup: Sendable {
    let title: String
    let modules: [ApiModule]

    var symbolCount: Int {
        modules.reduce(0) { $0 + $1.publicSymbols.count }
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
        var byCategory: [String: [ApiModule]] = [:]
        for mod in modules {
            let label = mod.category.isEmpty ? mod.areaKey.capitalized : mod.category
            byCategory[label, default: []].append(mod)
        }
        return byCategory.keys.sorted()
            .map { title in
                let sortedMods = (byCategory[title] ?? []).sorted { $0.shortName < $1.shortName }
                return ApiCategoryGroup(title: title, modules: sortedMods)
            }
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
