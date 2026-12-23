internal import Esperluette

@Page(parent: JournalPage.self)
struct JournalEntryPage: DynamicPage {
    @Environment(\.route) private var routeContext
    @Environment(\.rootDirectory) private var assetsRoot
    @Store(JournalEntryStore.self) private var entries
    @Store(EvidenceRegistryStore.self) private var registry

    let document: MarkdownDocument<JournalFrontMatter>

    var route: JournalEntryRoute { JournalEntryRoute(slug: document.slug) }

    var metadata: PageMetadata {
        PageMetadata(
            title: "\(document.frontMatter.id): \(document.frontMatter.title) · Journal · al",
            description: document.frontMatter.summary
        )
    }

    var body: some View {
        let fm = document.frontMatter
        let cleanMarkdown = MarkdownDirectives.stripSnippetComments(document.bodyMarkdown)
        let rendered = MarkdownHTMLRenderer.render(
            cleanMarkdown,
            siteHost: routeContext.siteHost,
            assetsRoot: assetsRoot
        )
        let idx = entries.firstIndex { $0.slug == document.slug }
        let newerDoc = idx.flatMap { $0 > 0 ? entries[$0 - 1] : nil }
        let olderDoc = idx.flatMap { $0 + 1 < entries.count ? entries[$0 + 1] : nil }
        let linkedStudies = fm.studyIDs.compactMap { registry.study(id: $0) }

        DocsLayout(section: .journal, showSidebar: true, headings: rendered.headings) {
            nav(classes: .class(DocsTheme.docsCrumbs)) {
                ol(classes: .class(ThemeClasses.plainList)) {
                    li { SiteLink(to: JournalPage.self) { "Journal" } }
                    li { span(fm.phase) }
                    li { span(fm.id) }
                }
            }
            .ariaLabel("Breadcrumb")

            div(classes: .class(DocsTheme.docsPageHead)) {
                span("\(fm.id) · \(fm.date) · \(fm.phase) · \(fm.kind)", classes: .class(DocsTheme.docsEyebrow))
                h1(fm.title)
                p(fm.summary).class(DocsTheme.docsLede)
                div(classes: .class(JournalTheme.jEntryLinks)) {
                    for sha in fm.commitList {
                        a(href: "\(AlSiteURLs.repository)/commit/\(sha)", classes: .class(JournalTheme.jCommit)) {
                            sha
                        }
                    }
                }
            }

            article(classes: .class(DocsTheme.docsProse)) {
                rawHTML(rendered.html, markdownFallback: cleanMarkdown)
            }

            if !linkedStudies.isEmpty {
                section(classes: .class(DocsTheme.docsSection)) {
                    h2("Grounded Studies")
                    div(classes: .class(JournalTheme.jEvidenceList)) {
                        for study in linkedStudies {
                            div(classes: .class(JournalTheme.jStudyCard)) {
                                span(
                                    "\(study.id) · \(study.year) · \(study.venue)",
                                    classes: .class(DocsTheme.docsEyebrow)
                                )
                                div(classes: .class(DocsTheme.docsCardTitle)) { study.title }
                                p(study.reason).class(JournalTheme.jStudyReason)
                            }
                        }
                    }
                }
            }

            div(classes: .class(DocsTheme.docsPager)) {
                if let newer = newerDoc {
                    SiteLink(to: JournalEntryRoute(slug: newer.slug), classes: .class(DocsTheme.docsPagerCard)) {
                        span("Newer", classes: .class(DocsTheme.docsPagerLabel))
                        span(
                            "\(newer.frontMatter.id): \(newer.frontMatter.title)",
                            classes: .class(DocsTheme.docsPagerTitle)
                        )
                    }
                }
                if let older = olderDoc {
                    SiteLink(
                        to: JournalEntryRoute(slug: older.slug),
                        classes: [DocsTheme.docsPagerCard, DocsTheme.docsPagerNext]
                    ) {
                        span("Older", classes: .class(DocsTheme.docsPagerLabel))
                        span(
                            "\(older.frontMatter.id): \(older.frontMatter.title)",
                            classes: .class(DocsTheme.docsPagerTitle)
                        )
                    }
                }
            }
        }
    }
}
