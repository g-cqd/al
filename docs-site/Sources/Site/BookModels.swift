internal import Esperluette

struct DocChapterFrontMatter: Decodable, Sendable, Hashable {
    let title: String
    let summary: String
    let order: Int
    let part: String
}

struct BookStore: SiteStore {
    static var provider: some DataProvider<[MarkdownDocument<DocChapterFrontMatter>]> {
        MarkdownDirectoryProvider<DocChapterFrontMatter>(directory: .custom("content/book"))
            .sorted { $0.frontMatter.order < $1.frontMatter.order }
    }

    static var defaultValue: [MarkdownDocument<DocChapterFrontMatter>] { [] }
}

struct ReferenceStore: SiteStore {
    static var provider: some DataProvider<[MarkdownDocument<DocChapterFrontMatter>]> {
        MarkdownDirectoryProvider<DocChapterFrontMatter>(directory: .custom("content/reference"))
            .sorted { $0.frontMatter.order < $1.frontMatter.order }
    }

    static var defaultValue: [MarkdownDocument<DocChapterFrontMatter>] { [] }
}

struct BookChapterRoute: SiteRoute {
    let slug: String

    var routePath: String {
        RoutePath.join(BookIndexPage.routePath, slug)
    }
}

struct ReferenceDocRoute: SiteRoute {
    let slug: String

    var routePath: String {
        RoutePath.join(ReferenceIndexPage.routePath, slug)
    }
}

struct ApiDomainRoute: SiteRoute {
    let key: String

    var routePath: String {
        RoutePath.join(ApiIndexPage.routePath, "domain/\(key)")
    }
}

struct DocPartGroup: Sendable {
    let part: String
    let chapters: [MarkdownDocument<DocChapterFrontMatter>]
}

extension [MarkdownDocument<DocChapterFrontMatter>] {
    var groupedByPart: [DocPartGroup] {
        var order: [String] = []
        var map: [String: [MarkdownDocument<DocChapterFrontMatter>]] = [:]
        for doc in self {
            let p = doc.frontMatter.part
            if map[p] == nil { order.append(p) }
            map[p, default: []].append(doc)
        }
        return order.map { DocPartGroup(part: $0, chapters: map[$0] ?? []) }
    }
}
