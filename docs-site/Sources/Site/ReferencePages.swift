internal import Esperluette

@Page("/reference")
struct ReferenceIndexPage: Page {
    @Store(ReferenceStore.self) private var refs

    var metadata: PageMetadata {
        PageMetadata(
            title: "Reference · al",
            description: "CLI commands, language syntax tables, module policies, and official al style conventions."
        )
    }

    var body: some View {
        DocsLayout(section: .reference, showSidebar: true) {
            div(classes: .class(DocsTheme.docsPageHead)) {
                span("Language & Toolchain Specification", classes: .class(DocsTheme.docsEyebrow))
                h1("Reference")
                p(
                    "Concise lookup tables for the al CLI, primitive types, operators, verification contracts, and canonical formatting rules."
                )
                .class(DocsTheme.docsLede)
            }

            div(classes: .class(DocsTheme.docsGrid)) {
                for doc in refs {
                    SiteLink(to: ReferenceDocRoute(slug: doc.slug), classes: .class(DocsTheme.docsCard)) {
                        span(doc.frontMatter.part, classes: .class(DocsTheme.docsCardEyebrow))
                        span(doc.frontMatter.title, classes: .class(DocsTheme.docsCardTitle))
                        span(doc.frontMatter.summary, classes: .class(DocsTheme.docsCardSummary))
                        span("\(doc.readingMinutes) min read", classes: .class(DocsTheme.docsCardMeta))
                    }
                }
                SiteLink(to: StyleGuidePage.self, classes: .class(DocsTheme.docsCard)) {
                    span("Conventions", classes: .class(DocsTheme.docsCardEyebrow))
                    span("Official Style Guide", classes: .class(DocsTheme.docsCardTitle))
                    span(
                        "Canonical naming, formatting, doc comments, and al-style rules enforced across std/ and packages.",
                        classes: .class(DocsTheme.docsCardSummary)
                    )
                    span("Enforced by al style", classes: .class(DocsTheme.docsCardMeta))
                }
            }
        }
    }
}

@Page(parent: ReferenceIndexPage.self)
struct ReferenceDetailPage: DynamicPage {
    @Environment(\.route) private var routeContext
    @Environment(\.rootDirectory) private var assetsRoot
    @Store(ReferenceStore.self) private var refs

    let document: MarkdownDocument<DocChapterFrontMatter>

    var route: ReferenceDocRoute { ReferenceDocRoute(slug: document.slug) }

    var metadata: PageMetadata {
        PageMetadata(
            title: "\(document.frontMatter.title) · al Reference",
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
        let idx = refs.firstIndex { $0.slug == document.slug }
        let prevDoc = idx.flatMap { $0 > 0 ? refs[$0 - 1] : nil }
        let nextDoc = idx.flatMap { $0 + 1 < refs.count ? refs[$0 + 1] : nil }

        DocsLayout(section: .reference, showSidebar: true, headings: rendered.headings) {
            nav(classes: .class(DocsTheme.docsCrumbs)) {
                ol(classes: .class(ThemeClasses.plainList)) {
                    li { SiteLink(to: ReferenceIndexPage.self) { "Reference" } }
                    li { span(document.frontMatter.title) }
                }
            }
            .ariaLabel("Breadcrumb")

            div(classes: .class(DocsTheme.docsPageHead)) {
                span("\(document.frontMatter.part) · Reference", classes: .class(DocsTheme.docsEyebrow))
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
                        SiteLink(to: ReferenceDocRoute(slug: prevDoc.slug), classes: .class(DocsTheme.docsPagerCard)) {
                            span("← Previous", classes: .class(DocsTheme.docsPagerLabel))
                            span(prevDoc.frontMatter.title, classes: .class(DocsTheme.docsPagerTitle))
                        }
                    } else {
                        div {}
                    }
                    if let nextDoc {
                        SiteLink(
                            to: ReferenceDocRoute(slug: nextDoc.slug),
                            classes: [DocsTheme.docsPagerCard, DocsTheme.docsPagerNext]
                        ) {
                            span("Next →", classes: .class(DocsTheme.docsPagerLabel))
                            span(nextDoc.frontMatter.title, classes: .class(DocsTheme.docsPagerTitle))
                        }
                    }
                }
                .ariaLabel("Reference pagination")
            }
        }
    }
}
