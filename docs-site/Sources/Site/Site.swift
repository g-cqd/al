internal import Esperluette

@main
struct AlDocsSite: Site {
    var configuration: SiteConfiguration {
        SiteConfiguration(
            title: "al",
            summary:
                "Compiled, formally verified systems language — progressive language book, CLI & syntax reference, and standard library API docs.",
            host: AlSiteURLs.host,
            baseURL: AlSiteURLs.baseURL,
            locales: [.english],
            styleSheet: DocsTheme.styleSheet
        ) {
            $0.hosting = .githubPages
            $0.urlStyle = .trailingSlash
            $0.agentDiscovery.enabled = true
        }
    }

    @Stores
    var stores: [SiteStoreRegistration] {
        ApiIndexStore.self
        BookStore.self
        ReferenceStore.self
        StyleGuideStore.self
        JournalEntryStore.self
        RoadmapStore.self
        EvidenceRegistryStore.self
        JournalGuidelinesStore.self
    }

    @Routes
    func routes(in context: SiteBuildContext) throws -> [SitePageEntry] {
        let apiGraph = context.store(ApiIndexStore.self)
        HomePage()
        BookIndexPage()
            .children {
                Pages(from: BookStore.self) { chapter in
                    BookChapterPage(document: chapter)
                }
            }
        ApiIndexPage()
            .children {
                Pages(apiGraph.groupedCategories) { group in
                    ApiDomainPage(group: group)
                }
                Pages(apiGraph.modules) { mod in
                    ApiModulePage(module: mod)
                }
            }
        ReferenceIndexPage()
            .children {
                Pages(from: ReferenceStore.self) { doc in
                    ReferenceDetailPage(document: doc)
                }
            }
        JournalPage()
            .children {
                Pages(from: JournalEntryStore.self) { entry in
                    JournalEntryPage(document: entry)
                }
            }
        PlaygroundPage()
        StyleGuidePage()
        NotFoundPage()
    }
}
