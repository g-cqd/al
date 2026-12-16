internal import Esperluette

@Page("/api")
struct ApiIndexPage: Page {
    @Store(ApiIndexStore.self) private var api

    var metadata: PageMetadata {
        PageMetadata(
            title: "API Reference · al",
            description:
                "Complete standard library and intrinsic API reference for al, generated directly from /// doc comments."
        )
    }

    var body: some View {
        let categories = api.groupedCategories
        DocsLayout(showSidebar: false) {
            div(classes: .class(DocsTheme.docsPageHead)) {
                span("Standard Library & Compiler Intrinsics", classes: .class(DocsTheme.docsEyebrow))
                h1("API Reference")
                p(
                    "\(api.modules.count) modules · \(api.totalPublicSymbols) public symbols · \(api.provenSymbols) formally proven with FormalSAT / IC3."
                )
                .class(DocsTheme.docsLede)
            }

            for group in categories {
                section(classes: .class(DocsTheme.docsSection)) {
                    h2("\(group.title) (\(group.modules.count))")
                    div(classes: .class(DocsTheme.docsGrid)) {
                        for mod in group.modules {
                            SiteLink(to: ApiModuleRoute(slug: mod.slug), classes: .class(DocsTheme.docsCard)) {
                                span(mod.policy, classes: .class(DocsTheme.docsCardEyebrow))
                                span(mod.shortName, classes: .class(DocsTheme.docsCardTitle))
                                if !mod.summary.isEmpty {
                                    span(mod.summary, classes: .class(DocsTheme.docsCardSummary))
                                }
                                span(
                                    "\(mod.publicSymbols.count) public symbols · std/\(mod.relativeFile)",
                                    classes: .class(DocsTheme.docsCardMeta)
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}
