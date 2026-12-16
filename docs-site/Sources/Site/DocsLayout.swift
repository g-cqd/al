internal import Esperluette

struct DocsHeader: View {
    var body: some View {
        HTMLFlow {
            div(classes: .class(DocsTheme.docsBrandWrap)) {
                SiteLink(to: HomePage.self, classes: .class(DocsTheme.docsBrand)) {
                    span("al", classes: .class(DocsTheme.docsMonogram)).ariaHidden(true)
                    span("al language")
                }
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

    let asLandmark: Bool

    init(asLandmark: Bool = true) {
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
        HTMLFlow {
            div(classes: .class(DocsTheme.docsSideGroup)) {
                p("API Reference").class(DocsTheme.docsSideLabel)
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
            for group in api.groupedCategories {
                div(classes: .class(DocsTheme.docsSideGroup)) {
                    p(group.title).class(DocsTheme.docsSideLabel)
                    ul(classes: [DocsTheme.docsSideList, ThemeClasses.plainList]) {
                        for mod in group.modules {
                            let target = ApiModuleRoute(slug: mod.slug)
                            let active = route.isActive(target)
                            li {
                                a(href: route.href(target), classes: .class(DocsTheme.docsSideLink)) {
                                    mod.shortName
                                }
                                .ariaCurrent(active ? .page : nil)
                            }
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
                SiteLink(to: ApiIndexPage.self) { "API Reference" }
                SiteLink(to: StyleGuidePage.self) { "Style Guide" }
                a("GitHub", href: AlSiteURLs.repository)
            }
            div(classes: .class(DocsTheme.docsFooterMeta)) {
                span("al · Generated directly from std/ doc comments via al doc + Esperluette")
            }
        }
    }
}

struct DocsLayout: View {
    let showSidebar: Bool
    let content: HTMLFlow

    init(showSidebar: Bool = true, @HTMLFlowBuilder content: () -> [HTMLTreeEntry]) {
        self.showSidebar = showSidebar
        self.content = HTMLFlow(content())
    }

    var body: some View {
        SiteShell(stickyHeader: true) {
            DocsHeader()
        } content: {
            if showSidebar {
                div(classes: .class(DocsTheme.docsWorkspace)) {
                    aside(classes: .class(DocsTheme.docsSidebar)) {
                        DocsSidebar()
                    }
                    .ariaLabel("Modules")
                    div(classes: .class(DocsTheme.docsCenter)) {
                        details(classes: .class(DocsTheme.docsDrawer)) {
                            summary { "Browse Standard Library Modules" }
                            DocsSidebar(asLandmark: false)
                        }
                        div(classes: .class(DocsTheme.docsMain)) {
                            content
                            DocsFooter()
                        }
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
