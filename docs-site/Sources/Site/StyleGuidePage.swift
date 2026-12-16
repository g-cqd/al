internal import Esperluette

@Page("/style-guide")
struct StyleGuidePage: Page {
    @Environment(\.route) private var routeContext
    @Environment(\.rootDirectory) private var assetsRoot
    @Store(StyleGuideStore.self) private var markdown

    var metadata: PageMetadata {
        PageMetadata(
            title: "Style Guide · al",
            description: "Official coding, formatting, naming, and documentation conventions for al."
        )
    }

    var body: some View {
        let stripped = Self.stripLeadingH1(markdown)
        let rendered = MarkdownHTMLRenderer.render(
            stripped,
            siteHost: routeContext.siteHost,
            assetsRoot: assetsRoot
        )
        DocsLayout(showSidebar: true, headings: rendered.headings) {
            div(classes: .class(DocsTheme.docsPageHead)) {
                span("Conventions & Linting", classes: .class(DocsTheme.docsEyebrow))
                h1("al Style Guide")
                p(
                    "Official formatting, naming, ownership, verification, and documentation conventions enforced by al lint and al doc."
                )
                .class(DocsTheme.docsLede)
            }
            article(classes: .class(DocsTheme.docsProse)) {
                rawHTML(rendered.html, markdownFallback: stripped)
            }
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
                p("Try browsing the full Standard Library API Reference or returning to the home page.")
                    .class(DocsTheme.docsLede)
                SiteLink(to: ApiIndexPage.self, classes: [ThemeClasses.button, ThemeClasses.buttonPrimary]) {
                    "Browse API Reference"
                }
            }
        }
    }
}
