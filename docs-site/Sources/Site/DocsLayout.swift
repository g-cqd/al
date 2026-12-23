internal import Esperluette

enum DocsSection: Sendable, Hashable {
    case learn
    case std
    case reference
    case journal

    var sidebarAriaLabel: String {
        switch self {
            case .learn: "The al Book chapters"
            case .std: "Standard Library domains"
            case .reference: "Reference pages"
            case .journal: "Journal and research entries"
        }
    }

    var mobileDrawerTitle: String {
        switch self {
            case .learn: "Browse Book Chapters"
            case .std: "Browse Standard Library"
            case .reference: "Browse Reference"
            case .journal: "Browse Journal"
        }
    }
}

struct DocsHeader: View {
    var body: some View {
        HTMLFlow {
            div(classes: .class(DocsTheme.docsBrandWrap)) {
                SiteLink(to: HomePage.self, classes: .class(DocsTheme.docsBrand)) {
                    span("al", classes: .class(DocsTheme.docsMonogram)).ariaHidden(true)
                    span("al")
                }
                span("docs", classes: .class(DocsTheme.docsVersion))
            }
            nav {
                SiteNavLink(to: BookIndexPage.self) { "Learn" }
                SiteNavLink(to: ApiIndexPage.self) { "Standard Library" }
                SiteNavLink(to: ReferenceIndexPage.self) { "Reference" }
                SiteNavLink(to: PlaygroundPage.self) { "Playground" }
                SiteNavLink(to: JournalPage.self) { "Journal" }
                a("GitHub", href: AlSiteURLs.repository)
            }
            .ariaLabel("Primary navigation")
        }
    }
}

struct DocsSidebar: View {
    @Environment(\.route) private var route
    @Store(ApiIndexStore.self) private var api
    @Store(BookStore.self) private var chapters
    @Store(ReferenceStore.self) private var refs
    @Store(JournalEntryStore.self) private var journalEntries

    let section: DocsSection
    let activeAreaKey: String?
    let asLandmark: Bool

    init(section: DocsSection, activeAreaKey: String? = nil, asLandmark: Bool = true) {
        self.section = section
        self.activeAreaKey = activeAreaKey
        self.asLandmark = asLandmark
    }

    var body: some View {
        if asLandmark {
            nav(classes: .class(DocsTheme.docsSidebarNav)) {
                sidebarBody
            }
            .ariaLabel(section.sidebarAriaLabel)
        } else {
            div(classes: .class(DocsTheme.docsSidebarNav)) {
                sidebarBody
            }
        }
    }

    private var sidebarBody: HTMLFlow {
        switch section {
            case .learn: learnSidebar
            case .std: stdSidebar
            case .reference: referenceSidebar
            case .journal: journalSidebar
        }
    }

    private var learnSidebar: HTMLFlow {
        let parts = chapters.groupedByPart
        return HTMLFlow {
            div(classes: .class(DocsTheme.docsSideGroup)) {
                p("The al Book").class(DocsTheme.docsSideLabel)
                ul(classes: [DocsTheme.docsSideList, ThemeClasses.plainList]) {
                    li {
                        SiteNavLink(
                            to: BookIndexPage.self,
                            matchSubtree: false,
                            classes: .class(DocsTheme.docsSideLink)
                        ) {
                            "Overview"
                        }
                    }
                }
            }
            for group in parts {
                div(classes: .class(DocsTheme.docsSideGroup)) {
                    p(group.part).class(DocsTheme.docsSideLabel)
                    ul(classes: [DocsTheme.docsSideList, ThemeClasses.plainList]) {
                        for doc in group.chapters {
                            let target = BookChapterRoute(slug: doc.slug)
                            let active = route.isActive(target)
                            li {
                                a(href: route.href(target), classes: .class(DocsTheme.docsSideLink)) {
                                    doc.frontMatter.title
                                }
                                .ariaCurrent(active ? .page : nil)
                            }
                        }
                    }
                }
            }
        }
    }

    private var stdSidebar: HTMLFlow {
        let resolvedOpenArea = activeAreaKey?.lowercased()
        return HTMLFlow {
            div(classes: .class(DocsTheme.docsSideGroup)) {
                p("Standard Library").class(DocsTheme.docsSideLabel)
                ul(classes: [DocsTheme.docsSideList, ThemeClasses.plainList]) {
                    li {
                        SiteNavLink(
                            to: ApiIndexPage.self,
                            matchSubtree: false,
                            classes: .class(DocsTheme.docsSideLink)
                        ) {
                            "All Domains (16)"
                        }
                    }
                }
            }
            for group in api.groupedCategories {
                let domainRoute = ApiDomainRoute(key: group.key)
                let isOpen =
                    resolvedOpenArea == group.key
                    || route.isActive(domainRoute)
                    || group.modules.contains(where: { route.isActive(ApiModuleRoute(slug: $0.slug)) })
                DisclosureGroup(
                    isExpanded: isOpen,
                    group: asLandmark ? "std-domains" : "std-domains-drawer",
                    classes: .class(DocsTheme.docsSideDisclosure),
                    summaryClasses: .class(DocsTheme.docsSideSummary)
                ) {
                    ul(classes: [DocsTheme.docsSideList, ThemeClasses.plainList]) {
                        li {
                            a(href: route.href(domainRoute), classes: .class(DocsTheme.docsSideLink)) {
                                "Overview"
                            }
                            .ariaLabel("\(group.title) domain overview")
                            .ariaCurrent(route.isActive(domainRoute) ? .page : nil)
                        }
                        for mod in group.modules {
                            let target = ApiModuleRoute(slug: mod.slug)
                            let active = route.isActive(target)
                            li {
                                a(href: route.href(target), classes: .class(DocsTheme.docsSideLink)) {
                                    mod.leafName(inArea: group.key)
                                }
                                .ariaLabel("Module \(mod.shortName)")
                                .ariaCurrent(active ? .page : nil)
                            }
                        }
                    }
                } label: {
                    span(group.title)
                    span("\(group.modules.count)", classes: .class(DocsTheme.docsSideCount))
                }
            }
        }
    }

    private var referenceSidebar: HTMLFlow {
        HTMLFlow {
            div(classes: .class(DocsTheme.docsSideGroup)) {
                p("Reference").class(DocsTheme.docsSideLabel)
                ul(classes: [DocsTheme.docsSideList, ThemeClasses.plainList]) {
                    li {
                        SiteNavLink(
                            to: ReferenceIndexPage.self,
                            matchSubtree: false,
                            classes: .class(DocsTheme.docsSideLink)
                        ) {
                            "Overview"
                        }
                    }
                    for doc in refs {
                        let target = ReferenceDocRoute(slug: doc.slug)
                        let active = route.isActive(target)
                        li {
                            a(href: route.href(target), classes: .class(DocsTheme.docsSideLink)) {
                                doc.frontMatter.title
                            }
                            .ariaCurrent(active ? .page : nil)
                        }
                    }
                    li {
                        SiteNavLink(to: StyleGuidePage.self, classes: .class(DocsTheme.docsSideLink)) {
                            "Style Guide"
                        }
                    }
                }
            }
        }
    }

    private var journalSidebar: HTMLFlow {
        HTMLFlow {
            div(classes: .class(DocsTheme.docsSideGroup)) {
                p("Live Journal").class(DocsTheme.docsSideLabel)
                ul(classes: [DocsTheme.docsSideList, ThemeClasses.plainList]) {
                    li {
                        SiteNavLink(
                            to: JournalPage.self,
                            matchSubtree: false,
                            classes: .class(DocsTheme.docsSideLink)
                        ) {
                            "Overview & Roadmap"
                        }
                    }
                    li {
                        a(
                            href: "\(AlSiteURLs.repository)/blob/main/docs/journal/GUIDELINES.md",
                            classes: .class(DocsTheme.docsSideLink)
                        ) {
                            "Guidelines"
                        }
                    }
                    li {
                        a(
                            href: "\(AlSiteURLs.repository)/blob/main/docs/research/EVIDENCE_MATRIX.md",
                            classes: .class(DocsTheme.docsSideLink)
                        ) {
                            "Evidence Matrix"
                        }
                    }
                }
            }
            div(classes: .class(DocsTheme.docsSideGroup)) {
                p("Entries").class(DocsTheme.docsSideLabel)
                ul(classes: [DocsTheme.docsSideList, ThemeClasses.plainList]) {
                    for doc in journalEntries {
                        let target = JournalEntryRoute(slug: doc.slug)
                        let active = route.isActive(target)
                        li {
                            a(href: route.href(target), classes: .class(DocsTheme.docsSideLink)) {
                                "\(doc.frontMatter.id) · \(doc.frontMatter.title)"
                            }
                            .ariaCurrent(active ? .page : nil)
                        }
                    }
                }
            }
        }
    }
}

struct DocsFooter: View {
    var body: some View {
        footer(classes: .class(DocsTheme.docsFooter)) {
            div(classes: .class(DocsTheme.docsFooterLinks)) {
                SiteLink(to: HomePage.self) { "al" }
                SiteLink(to: BookIndexPage.self) { "Learn" }
                SiteLink(to: ApiIndexPage.self) { "Standard Library" }
                SiteLink(to: ReferenceIndexPage.self) { "Reference" }
                SiteLink(to: PlaygroundPage.self) { "Playground" }
                SiteLink(to: JournalPage.self) { "Journal" }
                SiteLink(to: StyleGuidePage.self) { "Style Guide" }
                a("GitHub", href: AlSiteURLs.repository)
            }
            div(classes: .class(DocsTheme.docsFooterMeta)) {
                span("al · Single-source documentation verified with al doc --check & built with Esperluette")
            }
        }
    }
}

struct DocsLayout: View {
    let section: DocsSection
    let showSidebar: Bool
    let activeAreaKey: String?
    let headings: [MarkdownHeading]
    let content: HTMLFlow

    init(
        section: DocsSection = .std,
        showSidebar: Bool = true,
        activeAreaKey: String? = nil,
        headings: [MarkdownHeading] = [],
        @HTMLFlowBuilder content: () -> [HTMLTreeEntry]
    ) {
        self.section = section
        self.showSidebar = showSidebar
        self.activeAreaKey = activeAreaKey
        self.headings = headings
        self.content = HTMLFlow(content())
    }

    var body: some View {
        let tocItems = headings.filter { $0.level == 2 || $0.level == 3 }
        SiteShell(stickyHeader: true) {
            DocsHeader()
        } content: {
            if showSidebar {
                div(classes: .class(DocsTheme.docsWorkspace)) {
                    aside(classes: .class(DocsTheme.docsSidebar)) {
                        DocsSidebar(section: section, activeAreaKey: activeAreaKey)
                    }
                    .ariaLabel(section.sidebarAriaLabel)
                    div(classes: .class(DocsTheme.docsCenter)) {
                        DisclosureGroup(section.mobileDrawerTitle, classes: .class(DocsTheme.docsDrawer)) {
                            DocsSidebar(section: section, activeAreaKey: activeAreaKey, asLandmark: false)
                        }
                        if !tocItems.isEmpty {
                            DisclosureGroup("On this page", classes: .class(DocsTheme.docsTocDrawer)) {
                                DocsTOC(headings: tocItems, asLandmark: false)
                            }
                        }
                        div(classes: .class(DocsTheme.docsMain)) {
                            content
                            DocsFooter()
                        }
                    }
                    aside(classes: .class(DocsTheme.docsTocRail)) {
                        if !tocItems.isEmpty {
                            DocsTOC(headings: tocItems, asLandmark: true)
                        }
                    }
                    .ariaLabel("On this page")
                }
            } else {
                div(classes: .class(DocsTheme.docsLanding)) {
                    content
                    DocsFooter()
                }
            }
        }
    }
}
