internal import Esperluette

@Page("/style-guide")
struct StyleGuidePage: Page {
    @Environment(\.route) private var routeContext
    @Environment(\.rootDirectory) private var assetsRoot
    @Store(StyleGuideStore.self) private var markdown

    var metadata: PageMetadata {
        PageMetadata(
            title: "Style Guide · al Reference",
            description: "Official coding, formatting, naming, and documentation conventions for al."
        )
    }

    var body: some View {
        let stripped = MarkdownDirectives.stripSnippetComments(Self.stripLeadingH1(markdown))
        let rendered = MarkdownHTMLRenderer.render(
            stripped,
            siteHost: routeContext.siteHost,
            assetsRoot: assetsRoot
        )
        DocsLayout(section: .reference, showSidebar: true, headings: rendered.headings) {
            nav(classes: .class(DocsTheme.docsCrumbs)) {
                ol(classes: .class(ThemeClasses.plainList)) {
                    li { SiteLink(to: ReferenceIndexPage.self) { "Reference" } }
                    li { span("Style Guide") }
                }
            }
            .ariaLabel("Breadcrumb")

            div(classes: .class(DocsTheme.docsPageHead)) {
                span("Conventions & Formatting", classes: .class(DocsTheme.docsEyebrow))
                h1("al Style Guide")
                p(
                    "Official formatting, naming, ownership, verification, and documentation conventions enforced by al style and al doc."
                )
                .class(DocsTheme.docsLede)
            }
            MarkdownView(
                rendered: rendered,
                markdownFallback: stripped,
                tag: .article,
                classes: [DocsTheme.docsProse]
            )
        }
    }

    private static func stripLeadingH1(_ source: String) -> String {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        if let first = lines.first, first.drop(while: \.isWhitespace).hasPrefix("# ") {
            return lines.dropFirst().joined(separator: "\n")
        }
        return source
    }
}

@Page(error: .notFound)
struct NotFoundPage: Page {
    var metadata: PageMetadata {
        PageMetadata(
            title: "404 · al",
            description: "The requested documentation page could not be found."
        )
    }

    var body: some View {
        DocsLayout(showSidebar: false) {
            div(classes: .class(DocsTheme.docsPageHead)) {
                span("HTTP 404", classes: .class(DocsTheme.docsEyebrow))
                h1("Page Not Found")
                p("Start with The al Book or browse the Standard Library reference.")
                    .class(DocsTheme.docsLede)
                div(classes: .class(DocsTheme.docsHeroActions)) {
                    SiteLink(to: BookIndexPage.self, classes: [ThemeClasses.button, ThemeClasses.buttonPrimary]) {
                        "Read The al Book"
                    }
                    SiteLink(to: ApiIndexPage.self, classes: .class(ThemeClasses.button)) {
                        "Standard Library"
                    }
                }
            }
        }
    }
}
