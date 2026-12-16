internal import Esperluette

@Page(parent: ApiIndexPage.self)
struct ApiDomainPage: DynamicPage {
    @Store(ApiIndexStore.self) private var api

    let group: ApiCategoryGroup

    var route: ApiDomainRoute { ApiDomainRoute(key: group.key) }

    var metadata: PageMetadata {
        PageMetadata(
            title: "\(group.title) · al Standard Library",
            description: group.description
        )
    }

    var body: some View {
        let categories = api.groupedCategories
        let idx = categories.firstIndex { $0.key == group.key }
        let prevGroup = idx.flatMap { $0 > 0 ? categories[$0 - 1] : nil }
        let nextGroup = idx.flatMap { $0 + 1 < categories.count ? categories[$0 + 1] : nil }
        let provenCount = group.modules.filter { $0.policy == "proven" || $0.policy == "sealed" }.count

        DocsLayout(section: .std, showSidebar: true, activeAreaKey: group.key) {
            nav(classes: .class(DocsTheme.docsCrumbs)) {
                ol(classes: .class(ThemeClasses.plainList)) {
                    li { SiteLink(to: ApiIndexPage.self) { "Standard Library" } }
                    li { span(group.title) }
                }
            }
            .ariaLabel("Breadcrumb")

            div(classes: .class(DocsTheme.docsPageHead)) {
                span("Standard Library · std/\(group.key)/", classes: .class(DocsTheme.docsEyebrow))
                h1(group.title)
                p(group.description).class(DocsTheme.docsLede)
                p(
                    "\(group.modules.count) modules · \(group.symbolCount) public APIs · \(provenCount) proven/sealed · \(group.docExampleCount) verified examples"
                )
                .class(DocsTheme.docsQuietMeta)
            }

            section(id: "modules", classes: .class(DocsTheme.docsSection)) {
                h2("Modules")
                Table(
                    headers: ["Module", "Policy", "APIs", "Overview"],
                    overflow: .scroll,
                    density: .compact,
                    scrollLabel: "\(group.title) modules"
                ) {
                    for mod in group.modules {
                        TableRow {
                            TableCell(wrapping: .nowrap) {
                                SiteLink(to: ApiModuleRoute(slug: mod.slug)) {
                                    code(mod.leafName(inArea: group.key))
                                }
                            }
                            TableCell(mod.policy, wrapping: .nowrap, classes: .class(DocsTheme.docsTableKindCol))
                            TableCell("\(mod.publicSymbols.count)", alignment: .trailing, wrapping: .nowrap)
                            TableCell(
                                mod.plainSummary.isEmpty ? "—" : mod.plainSummary,
                                classes: .class(DocsTheme.docsTableWideCol)
                            )
                        }
                    }
                }
            }

            if prevGroup != nil || nextGroup != nil {
                nav(classes: .class(DocsTheme.docsPager)) {
                    if let prevGroup {
                        SiteLink(to: ApiDomainRoute(key: prevGroup.key), classes: .class(DocsTheme.docsPagerCard)) {
                            span("← Previous domain", classes: .class(DocsTheme.docsPagerLabel))
                            span(prevGroup.title, classes: .class(DocsTheme.docsPagerTitle))
                        }
                    } else {
                        div {}
                    }
                    if let nextGroup {
                        SiteLink(
                            to: ApiDomainRoute(key: nextGroup.key),
                            classes: [DocsTheme.docsPagerCard, DocsTheme.docsPagerNext]
                        ) {
                            span("Next domain →", classes: .class(DocsTheme.docsPagerLabel))
                            span(nextGroup.title, classes: .class(DocsTheme.docsPagerTitle))
                        }
                    }
                }
                .ariaLabel("Adjacent domains")
            }
        }
    }
}
