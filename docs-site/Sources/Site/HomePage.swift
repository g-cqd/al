internal import Esperluette

@Page("/")
struct HomePage: Page {
    @Environment(\.route) private var routeContext
    @Store(ApiIndexStore.self) private var api

    private static let heroSnippet = """
        ```al
        proven mod app.math

        /// Full 64 x 64 -> 128-bit product; formally verified overflow-free.
        pub fun mulWide(_ a: u64, _ b: u64) -> u128
        spec {
            effects no_alloc, no_recursion
            ensures result == (a as u128) * (b as u128)
        } {
            (a as u128) * (b as u128)
        }
        ```
        """

    var metadata: PageMetadata {
        PageMetadata(
            title: "al · Compiled, Formally Verified Systems Language",
            description:
                "Automatically generated documentation for al — standard library API reference, FormalSAT verification badges, and official style guide."
        )
    }

    var body: some View {
        let categories = api.groupedCategories
        DocsLayout(showSidebar: false) {
            section(classes: .class(DocsTheme.docsHero)) {
                span("Compiled · Formally Verified · Native & WebAssembly", classes: .class(DocsTheme.docsEyebrow))
                h1("al")
                p(
                    "A compiled systems language with built-in FormalSAT/IC3 verification, zero-allocation spans, hardware SIMD & constant-time crypto, and single-source documentation generated directly from code."
                )
                .class(DocsTheme.docsLede)
                div(classes: .class(DocsTheme.docsHeroActions)) {
                    SiteLink(to: ApiIndexPage.self, classes: [ThemeClasses.button, ThemeClasses.buttonPrimary]) {
                        "Browse API Reference"
                    }
                    SiteLink(to: StyleGuidePage.self, classes: .class(ThemeClasses.button)) {
                        "Style Guide"
                    }
                    a("GitHub", href: AlSiteURLs.repository, classes: .class(ThemeClasses.button))
                }
                MarkdownView(Self.heroSnippet, classes: .class(DocsTheme.docsProse))
            }

            div(classes: .class(DocsTheme.docsStats)) {
                div(classes: .class(DocsTheme.docsStat)) {
                    span("\(api.modules.count)", classes: .class(DocsTheme.docsStatValue))
                    span("Standard Library Modules", classes: .class(DocsTheme.docsStatLabel))
                }
                div(classes: .class(DocsTheme.docsStat)) {
                    span("\(api.totalPublicSymbols)", classes: .class(DocsTheme.docsStatValue))
                    span("Documented Public APIs", classes: .class(DocsTheme.docsStatLabel))
                }
                div(classes: .class(DocsTheme.docsStat)) {
                    span("\(api.provenSymbols)", classes: .class(DocsTheme.docsStatValue))
                    span("FormalSAT / IC3 Proven", classes: .class(DocsTheme.docsStatLabel))
                }
                div(classes: .class(DocsTheme.docsStat)) {
                    span("\(api.totalDocExamples)", classes: .class(DocsTheme.docsStatValue))
                    span("Verified Doc Examples", classes: .class(DocsTheme.docsStatLabel))
                }
            }

            section(classes: .class(DocsTheme.docsSection)) {
                h2("Standard Library Areas (\(categories.count))")
                div(classes: .class(DocsTheme.docsGrid)) {
                    let apiHref = routeContext.href(ApiIndexPage.self)
                    for group in categories {
                        a(href: "\(apiHref)#\(group.anchorID)", classes: .class(DocsTheme.docsCard)) {
                            span("\(group.modules.count) modules", classes: .class(DocsTheme.docsCardEyebrow))
                            span(group.title, classes: .class(DocsTheme.docsCardTitle))
                            span(
                                group.modules.prefix(4).map(\.shortName).joined(separator: ", "),
                                classes: .class(DocsTheme.docsCardSummary)
                            )
                            let exSuffix = group.docExampleCount > 0 ? " · \(group.docExampleCount) examples" : ""
                            span(
                                "\(group.symbolCount) public symbols\(exSuffix)",
                                classes: .class(DocsTheme.docsCardMeta)
                            )
                        }
                    }
                }
            }
        }
    }
}
