internal import Esperluette

@Page("/api")
struct ApiIndexPage: Page {
    @Store(ApiIndexStore.self) private var api

    private struct DomainBand {
        let id: String
        let title: String
        let lead: String
        let keys: [String]
    }

    private static let bands: [DomainBand] = [
        DomainBand(
            id: "fundamentals",
            title: "Fundamentals",
            lead: "Core language primitives, zero-allocation collections, sanitized math, and civil/monotonic time.",
            keys: ["core", "collections", "math", "time"]
        ),
        DomainBand(
            id: "systems",
            title: "Systems & Concurrency",
            lead:
                "Actors, structured TaskGroup parallelism, POSIX I/O, mmap, networking, processes, platform bridges, and compiler intrinsics.",
            keys: ["concurrency", "io", "net", "process", "platform", "intrinsics"]
        ),
        DomainBand(
            id: "web-data",
            title: "Web, Data & Security",
            lead: "HTTP/1.1–3 server and client stacks, SIMD text/encoding codecs, and constant-time cryptography.",
            keys: ["http", "text", "encoding", "crypto"]
        ),
        DomainBand(
            id: "verification-ml",
            title: "Formal Verification, ML & Compiler",
            lead:
                "10 GiB streaming LRAT+RAT, SMT/MLTT/TLA+ checkers, verified Transformer/GGML/MLX inference, and pure-al optimization & backend passes.",
            keys: ["formal", "ml", "compiler"]
        ),
        DomainBand(
            id: "app-testing",
            title: "Graphics, UI & Tooling",
            lead:
                "Font/vector rasterization, declarative UI, fine-grained observation, scientific benchmarking, CLI/diagnostics, and deterministic testing.",
            keys: ["graphics", "ui", "observation", "testing", "bench", "cli", "diagnostics", "meta", "tools"]
        )
    ]

    var metadata: PageMetadata {
        PageMetadata(
            title: "Standard Library · al",
            description:
                "Complete standard library and intrinsic API reference for al across all domains, generated directly from /// doc comments."
        )
    }

    var body: some View {
        let byKey = Dictionary(uniqueKeysWithValues: api.groupedCategories.map { ($0.key, $0) })
        let placedKeys = Set(Self.bands.flatMap(\.keys))
        let uncategorized = api.groupedCategories.filter { !placedKeys.contains($0.key) }

        DocsLayout(section: .std, showSidebar: true) {
            div(classes: .class(DocsTheme.docsPageHead)) {
                span("Standard Library & Compiler Intrinsics", classes: .class(DocsTheme.docsEyebrow))
                h1("Standard Library")
                p(
                    "Browse \(api.modules.count) modules organized into \(api.groupedCategories.count) domains — every public symbol is documented and every code example is executed by al doc --check."
                )
                .class(DocsTheme.docsLede)
                p(
                    "\(api.totalPublicSymbols) documented APIs · \(api.provenSymbols) formally proven · \(api.totalDocExamples) verified runnable examples"
                )
                .class(DocsTheme.docsQuietMeta)
            }

            for band in Self.bands {
                let groups = band.keys.compactMap { byKey[$0] }
                if !groups.isEmpty {
                    section(id: band.id, classes: .class(DocsTheme.docsSection)) {
                        h2(band.title)
                        p(band.lead).class(DocsTheme.docsSectionLead)
                        div(classes: .class(DocsTheme.docsGrid)) {
                            for group in groups {
                                domainCard(group)
                            }
                        }
                    }
                }
            }

            if !uncategorized.isEmpty {
                section(id: "more", classes: .class(DocsTheme.docsSection)) {
                    h2("Additional Domains")
                    div(classes: .class(DocsTheme.docsGrid)) {
                        for group in uncategorized {
                            domainCard(group)
                        }
                    }
                }
            }
        }
    }

    private func domainCard(_ group: ApiCategoryGroup) -> HTMLFlow {
        HTMLFlow {
            SiteLink(to: ApiDomainRoute(key: group.key), classes: .class(DocsTheme.docsCard)) {
                span(classes: .class(DocsTheme.docsCardHead)) {
                    span(group.title, classes: .class(DocsTheme.docsCardTitle))
                    span("\(group.modules.count) mod", classes: .class(DocsTheme.docsCardEyebrow))
                }
                span(group.description, classes: .class(DocsTheme.docsCardSummary))
                let exSuffix = group.docExampleCount > 0 ? " · \(group.docExampleCount) examples" : ""
                span("\(group.symbolCount) APIs\(exSuffix)", classes: .class(DocsTheme.docsCardMeta))
            }
        }
    }
}
