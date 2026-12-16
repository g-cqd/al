internal import Esperluette

struct DocsHeader: View {
    var body: some View {
        HTMLFlow {
            div(classes: .class(DocsTheme.docsBrandWrap)) {
                SiteLink(to: HomePage.self, classes: .class(DocsTheme.docsBrand)) {
                    span("al", classes: .class(DocsTheme.docsMonogram)).ariaHidden(true)
                    span("al language")
                }
                span("std", classes: .class(DocsTheme.docsVersion))
            }
            nav {
                SiteNavLink(to: ApiIndexPage.self) { "API Reference" }
                SiteNavLink(to: StyleGuidePage.self) { "Style Guide" }
                a("GitHub", href: AlSiteURLs.repository)
            }
            .ariaLabel("Primary navigation")
        }
    }
}

struct DocsSidebar: View {
    @Environment(\.route) private var route
    @Store(ApiIndexStore.self) private var api

    let activeAreaKey: String?
    let asLandmark: Bool

    init(activeAreaKey: String? = nil, asLandmark: Bool = true) {
        self.activeAreaKey = activeAreaKey
        self.asLandmark = asLandmark
    }

    var body: some View {
        if asLandmark {
            nav(classes: .class(DocsTheme.docsSidebarNav)) {
                sidebarGroups
            }
            .ariaLabel("API Navigation")
        } else {
            div(classes: .class(DocsTheme.docsSidebarNav)) {
                sidebarGroups
            }
        }
    }

    private var sidebarGroups: HTMLFlow {
        let resolvedOpenArea = activeAreaKey?.lowercased()
        return HTMLFlow {
            div(classes: .class(DocsTheme.docsSideGroup)) {
                p("Overview").class(DocsTheme.docsSideLabel)
                ul(classes: [DocsTheme.docsSideList, ThemeClasses.plainList]) {
                    li {
                        SiteNavLink(
                            to: ApiIndexPage.self,
                            matchSubtree: false,
                            classes: .class(DocsTheme.docsSideLink)
                        ) {
                            "All Modules (\(api.modules.count))"
                        }
                    }
                    li {
                        SiteNavLink(to: StyleGuidePage.self, classes: .class(DocsTheme.docsSideLink)) {
                            "Style Guide"
                        }
                    }
                }
            }
            p("Standard Library").class(DocsTheme.docsSideLabel)
            for group in api.groupedCategories {
                let isOpen =
                    resolvedOpenArea == group.key
                    || group.modules.contains(where: { route.isActive(ApiModuleRoute(slug: $0.slug)) })
                DisclosureGroup(
                    isExpanded: isOpen,
                    group: asLandmark ? "std-domains" : "std-domains-drawer",
                    classes: .class(DocsTheme.docsSideDisclosure),
                    summaryClasses: .class(DocsTheme.docsSideSummary)
                ) {
                    ul(classes: [DocsTheme.docsSideList, ThemeClasses.plainList]) {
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
}

struct DocsFooter: View {
    var body: some View {
        footer(classes: .class(DocsTheme.docsFooter)) {
            div(classes: .class(DocsTheme.docsFooterLinks)) {
                SiteLink(to: HomePage.self) { "al" }
                SiteLink(to: ApiIndexPage.self) { "API Reference" }
                SiteLink(to: StyleGuidePage.self) { "Style Guide" }
                a("GitHub", href: AlSiteURLs.repository)
            }
            div(classes: .class(DocsTheme.docsFooterMeta)) {
                span("al · Single-source documentation generated from std/ via al doc + Esperluette")
            }
        }
    }
}

struct DocsLayout: View {
    let showSidebar: Bool
    let activeAreaKey: String?
    let headings: [MarkdownHeading]
    let content: HTMLFlow

    init(
        showSidebar: Bool = true,
        activeAreaKey: String? = nil,
        headings: [MarkdownHeading] = [],
        @HTMLFlowBuilder content: () -> [HTMLTreeEntry]
    ) {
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
                        DocsSidebar(activeAreaKey: activeAreaKey)
                    }
                    .ariaLabel("Modules")
                    div(classes: .class(DocsTheme.docsCenter)) {
                        DisclosureGroup("Browse Standard Library Modules", classes: .class(DocsTheme.docsDrawer)) {
                            DocsSidebar(activeAreaKey: activeAreaKey, asLandmark: false)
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
                    if !tocItems.isEmpty {
                        aside(classes: .class(DocsTheme.docsTocRail)) {
                            DocsTOC(headings: tocItems)
                        }
                        .ariaLabel("On this page")
                    }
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
