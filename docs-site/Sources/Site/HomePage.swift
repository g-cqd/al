internal import Esperluette

@Page("/")
struct HomePage: Page {
    @Environment(\.route) private var routeContext
    @Store(ApiIndexStore.self) private var api

    private static let heroSnippet = """
        ```al
        mod app.pacer

        use al.std.math.float_math

        /// Zero-allocation ProMotion VRR frame interval; verified overflow-free.
        pub fun frameBudgetMs(_ refreshHz: f32) -> f32
        spec {
            requires refreshHz >= 24.0 && refreshHz <= 240.0
            effects none
        } {
            let clamped: f32 = FloatMath.clamp(refreshHz, lower: 24.0, upper: 240.0)
            1000.0 / clamped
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
                span("Compiled · Formally Verified · Zero-Allocation", classes: .class(DocsTheme.docsEyebrow))
                h1("al")
                p(
                    "A compiled systems language with built-in FormalSAT/IC3 verification, deterministic linear ownership, hardware SIMD & constant-time crypto, and single-source documentation verified directly against code."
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
                h2("Standard Library Architecture (\(categories.count) Domains)")
                p(
                    "Organized into \(categories.count) focused domains with 100% public doc coverage, cross-target verification, and runnable doc examples."
                )
                .class(DocsTheme.docsSectionLead)
                div(classes: .class(DocsTheme.docsGrid)) {
                    let apiHref = routeContext.href(ApiIndexPage.self)
                    for group in categories {
                        a(href: "\(apiHref)#\(group.anchorID)", classes: .class(DocsTheme.docsCard)) {
                            span(classes: .class(DocsTheme.docsCardHead)) {
                                span(group.title, classes: .class(DocsTheme.docsCardTitle))
                                span("\(group.modules.count) mod", classes: .class(DocsTheme.docsBadge))
                            }
                            span(group.description, classes: .class(DocsTheme.docsCardSummary))
                            let exSuffix = group.docExampleCount > 0 ? " · \(group.docExampleCount) ex" : ""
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
