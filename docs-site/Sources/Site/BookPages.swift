internal import Esperluette

@Page("/book", aliases: ["/learn", "/get-started"])
struct BookIndexPage: Page {
    @Store(BookStore.self) private var chapters

    var metadata: PageMetadata {
        PageMetadata(
            title: "The al Book · al",
            description:
                "Progressive guide to al — from installation and a 10-minute language tour through formal verification, actors, SIMD, and tooling."
        )
    }

    static func chapterNumber(_ order: Int) -> String {
        order < 10 ? "0\(order)" : "\(order)"
    }

    var body: some View {
        let parts = chapters.groupedByPart
        DocsLayout(section: .learn, showSidebar: true) {
            div(classes: .class(DocsTheme.docsPageHead)) {
                span("The al Programming Language", classes: .class(DocsTheme.docsEyebrow))
                h1("The al Book")
                p(
                    "Learn al progressively — start with installation and a 10-minute tour, then move chapter by chapter through types, error handling, formal proofs, actors, and native backends."
                )
                .class(DocsTheme.docsLede)
                if let first = chapters.first {
                    div(classes: .class(DocsTheme.docsHeroActions)) {
                        SiteLink(
                            to: BookChapterRoute(slug: first.slug),
                            classes: [ThemeClasses.button, ThemeClasses.buttonPrimary]
                        ) {
                            "Start: \(first.frontMatter.title)"
                        }
                        if chapters.count > 1 {
                            SiteLink(
                                to: BookChapterRoute(slug: chapters[1].slug),
                                classes: .class(ThemeClasses.button)
                            ) {
                                chapters[1].frontMatter.title
                            }
                        }
                    }
                }
            }

            for group in parts {
                section(classes: .class(DocsTheme.docsSection)) {
                    h2(group.part)
                    div(classes: .class(DocsTheme.docsGrid)) {
                        for doc in group.chapters {
                            SiteLink(to: BookChapterRoute(slug: doc.slug), classes: .class(DocsTheme.docsCard)) {
                                span(
                                    "Chapter \(Self.chapterNumber(doc.frontMatter.order))",
                                    classes: .class(DocsTheme.docsCardEyebrow)
                                )
                                span(doc.frontMatter.title, classes: .class(DocsTheme.docsCardTitle))
                                span(doc.frontMatter.summary, classes: .class(DocsTheme.docsCardSummary))
                                span("\(doc.readingMinutes) min read", classes: .class(DocsTheme.docsCardMeta))
                            }
                        }
                    }
                }
            }
        }
    }
}

@Page(parent: BookIndexPage.self)
struct BookChapterPage: DynamicPage {
    @Environment(\.route) private var routeContext
    @Environment(\.rootDirectory) private var assetsRoot
    @Store(BookStore.self) private var chapters

    let document: MarkdownDocument<DocChapterFrontMatter>

    var route: BookChapterRoute { BookChapterRoute(slug: document.slug) }

    var metadata: PageMetadata {
        PageMetadata(
            title: "\(document.frontMatter.title) · The al Book",
            description: document.frontMatter.summary
        )
    }

    var body: some View {
        let cleanMarkdown = MarkdownDirectives.stripSnippetComments(document.bodyMarkdown)
        let rendered = MarkdownHTMLRenderer.render(
            cleanMarkdown,
            siteHost: routeContext.siteHost,
            assetsRoot: assetsRoot
        )
        let idx = chapters.firstIndex { $0.slug == document.slug }
        let prevDoc = idx.flatMap { $0 > 0 ? chapters[$0 - 1] : nil }
        let nextDoc = idx.flatMap { $0 + 1 < chapters.count ? chapters[$0 + 1] : nil }

        DocsLayout(section: .learn, showSidebar: true, headings: rendered.headings) {
            nav(classes: .class(DocsTheme.docsCrumbs)) {
                ol(classes: .class(ThemeClasses.plainList)) {
                    li { SiteLink(to: BookIndexPage.self) { "The al Book" } }
                    li { span(document.frontMatter.part) }
                    li { span(document.frontMatter.title) }
                }
            }
            .ariaLabel("Breadcrumb")

            div(classes: .class(DocsTheme.docsPageHead)) {
                span(
                    "\(document.frontMatter.part) · Chapter \(BookIndexPage.chapterNumber(document.frontMatter.order)) · \(rendered.readingMinutes) min read",
                    classes: .class(DocsTheme.docsEyebrow)
                )
                h1(document.frontMatter.title)
                p(document.frontMatter.summary).class(DocsTheme.docsLede)
            }

            MarkdownView(
                rendered: rendered,
                markdownFallback: cleanMarkdown,
                tag: .article,
                classes: [DocsTheme.docsProse]
            )

            if prevDoc != nil || nextDoc != nil {
                nav(classes: .class(DocsTheme.docsPager)) {
                    if let prevDoc {
                        SiteLink(to: BookChapterRoute(slug: prevDoc.slug), classes: .class(DocsTheme.docsPagerCard)) {
                            span("← Previous", classes: .class(DocsTheme.docsPagerLabel))
                            span(prevDoc.frontMatter.title, classes: .class(DocsTheme.docsPagerTitle))
                        }
                    } else {
                        div {}
                    }
                    if let nextDoc {
                        SiteLink(
                            to: BookChapterRoute(slug: nextDoc.slug),
                            classes: [DocsTheme.docsPagerCard, DocsTheme.docsPagerNext]
                        ) {
                            span("Next →", classes: .class(DocsTheme.docsPagerLabel))
                            span(nextDoc.frontMatter.title, classes: .class(DocsTheme.docsPagerTitle))
                        }
                    }
                }
                .ariaLabel("Chapter pagination")
            }
        }
    }
}
