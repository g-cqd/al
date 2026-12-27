internal import Esperluette
internal import Foundation

@Page(parent: ApiIndexPage.self)
struct ApiModulePage: DynamicPage {
    @Environment(\.route) var routeContext
    @Environment(\.rootDirectory) var assetsRoot
    @Store(ApiIndexStore.self) var api

    let module: ApiModule

    var route: ApiModuleRoute { ApiModuleRoute(slug: module.slug) }

    var metadata: PageMetadata {
        PageMetadata(
            title: "\(module.shortName) · al Standard Library",
            description: module.plainSummary.isEmpty ? "API reference for \(module.name)." : module.plainSummary
        )
    }

    var body: some View {
        let publicSyms = module.publicSymbols
        let outline = Self.buildOutline(from: publicSyms)
        let uniqueAnchors = Self.makeUniqueAnchors(publicSyms)
        let uniqueLabels = Self.makeUniqueLabels(publicSyms)
        let showSummary = publicSyms.count >= 2
        let tocHeadings = Self.buildTOCHeadings(
            showSummary: showSummary,
            outline: outline,
            hasImports: !module.imports.isEmpty,
            anchors: uniqueAnchors,
            labels: uniqueLabels
        )
        let areaTitle = ApiModule.displayTitle(forArea: module.areaKey)
        let neighbors = api.adjacentModules(for: module.slug)
        let exSuffix =
            module.docExampleCount > 0
            ? " · \(module.docExampleCount) verified \(module.docExampleCount == 1 ? "example" : "examples")"
            : ""

        DocsLayout(section: .std, showSidebar: true, activeAreaKey: module.areaKey, headings: tocHeadings) {
            nav(classes: .class(DocsTheme.docsCrumbs)) {
                ol(classes: .class(ThemeClasses.plainList)) {
                    li { SiteLink(to: ApiIndexPage.self) { "Standard Library" } }
                    li { SiteLink(to: ApiDomainRoute(key: module.areaKey)) { areaTitle } }
                    li { span(module.leafName(inArea: module.areaKey)) }
                }
            }
            .ariaLabel("Breadcrumb")

            div(classes: .class(DocsTheme.docsPageHead)) {
                span("\(areaTitle) · std/\(module.relativeFile)", classes: .class(DocsTheme.docsEyebrow))
                h1(module.leafName(inArea: module.areaKey))
                HighlightedPreView(
                    "use \(module.name)",
                    language: "al",
                    preClasses: [DocsTheme.docsImportStrip]
                )
                if !module.summary.isEmpty {
                    let resolved = resolveWikiLinks(module.summary)
                    let ledeHTML = MarkdownHTMLRenderer.render(
                        resolved,
                        siteHost: routeContext.siteHost,
                        assetsRoot: assetsRoot
                    )
                    MarkdownView(
                        rendered: ledeHTML,
                        markdownFallback: resolved,
                        tag: .div,
                        classes: [DocsTheme.docsLede, DocsTheme.docsProse]
                    )
                }
                p("policy: \(module.policy) · \(publicSyms.count) public APIs\(exSuffix)")
                    .class(DocsTheme.docsQuietMeta)
            }

            if let disc = module.discussion, !disc.isEmpty {
                let resolvedDisc = resolveWikiLinks(disc)
                let discHTML = MarkdownHTMLRenderer.render(
                    resolvedDisc,
                    siteHost: routeContext.siteHost,
                    assetsRoot: assetsRoot
                )
                section(id: "sec-overview", classes: .class(DocsTheme.docsSection)) {
                    h2("Overview & Examples")
                    MarkdownView(
                        rendered: discHTML,
                        markdownFallback: resolvedDisc,
                        tag: .div,
                        classes: [DocsTheme.docsProse]
                    )
                }
            }

            if showSummary {
                summarySection(symbols: publicSyms, anchors: uniqueAnchors, labels: uniqueLabels)
            }

            for group in outline.typeGroups {
                typeGroupSection(group, anchors: uniqueAnchors, labels: uniqueLabels)
            }

            if !outline.freeConstants.isEmpty {
                symbolSection(
                    id: "sec-constants",
                    title: "Constants",
                    symbols: outline.freeConstants,
                    anchors: uniqueAnchors,
                    labels: uniqueLabels
                )
            }
            if !outline.freeCallables.isEmpty {
                symbolSection(
                    id: "sec-functions",
                    title: "Functions",
                    symbols: outline.freeCallables,
                    anchors: uniqueAnchors,
                    labels: uniqueLabels
                )
            }
            if !outline.others.isEmpty {
                symbolSection(
                    id: "sec-others",
                    title: "Other Declarations",
                    symbols: outline.others,
                    anchors: uniqueAnchors,
                    labels: uniqueLabels
                )
            }

            if !module.imports.isEmpty {
                section(id: "sec-imports", classes: .class(DocsTheme.docsSection)) {
                    h2("Module Dependencies")
                    div(classes: .class(DocsTheme.docsMetaRow)) {
                        for imp in module.imports {
                            if let targetMod = api.modules.first(where: { $0.name == imp }) {
                                SiteLink(to: ApiModuleRoute(slug: targetMod.slug), classes: .class(DocsTheme.docsBadge))
                                {
                                    imp
                                }
                            } else {
                                span(imp, classes: .class(DocsTheme.docsBadge))
                            }
                        }
                    }
                }
            }

            if neighbors.previous != nil || neighbors.next != nil {
                nav(classes: .class(DocsTheme.docsPager)) {
                    if let prev = neighbors.previous {
                        SiteLink(to: ApiModuleRoute(slug: prev.slug), classes: .class(DocsTheme.docsPagerCard)) {
                            span("← Previous", classes: .class(DocsTheme.docsPagerLabel))
                            span(prev.shortName, classes: .class(DocsTheme.docsPagerTitle))
                        }
                    } else {
                        div {}
                    }
                    if let next = neighbors.next {
                        SiteLink(
                            to: ApiModuleRoute(slug: next.slug),
                            classes: [DocsTheme.docsPagerCard, DocsTheme.docsPagerNext]
                        ) {
                            span("Next →", classes: .class(DocsTheme.docsPagerLabel))
                            span(next.shortName, classes: .class(DocsTheme.docsPagerTitle))
                        }
                    }
                }
                .ariaLabel("Adjacent modules")
            }
        }
    }

    private func summarySection(
        symbols: [ApiSymbol],
        anchors: [String: String],
        labels: [String: String]
    ) -> HTMLFlow {
        HTMLFlow {
            section(id: "sec-summary", classes: .class(DocsTheme.docsSection)) {
                h2("Summary")
                Table(
                    headers: ["Symbol", "Kind", "Overview"],
                    overflow: .scroll,
                    density: .compact,
                    scrollLabel: "\(module.shortName) symbol summary"
                ) {
                    for sym in symbols {
                        let key = Self.anchorKey(for: sym)
                        let anchor = anchors[key] ?? sym.anchor
                        let label = labels[key] ?? sym.qualifiedName
                        TableRow {
                            TableCell(wrapping: .nowrap) {
                                a(href: "#\(anchor)") { code(label) }
                            }
                            TableCell(
                                SymbolSpecParser.shortKindLabel(for: sym.kind),
                                wrapping: .nowrap,
                                classes: .class(DocsTheme.docsTableKindCol)
                            )
                            TableCell(
                                Self.plainInlineSummary(sym.doc.summary),
                                classes: .class(DocsTheme.docsTableWideCol)
                            )
                        }
                    }
                }
            }
        }
    }

    private func typeGroupSection(
        _ group: TypeGroup,
        anchors: [String: String],
        labels: [String: String]
    ) -> HTMLFlow {
        let typeKey = Self.anchorKey(for: group.typeSymbol)
        let typeAnchor = anchors[typeKey] ?? group.typeSymbol.anchor
        return HTMLFlow {
            section(id: typeAnchor, classes: .class(DocsTheme.docsSection)) {
                h2(group.typeSymbol.qualifiedName)
                symbolBlock(
                    group.typeSymbol,
                    elementID: nil,
                    uniqueLabel: labels[typeKey] ?? group.typeSymbol.qualifiedName,
                    headingLevel: 0
                )
                nestedMemberGroup(title: "Constants", symbols: group.constants, anchors: anchors, labels: labels)
                nestedMemberGroup(title: "Initializers", symbols: group.initializers, anchors: anchors, labels: labels)
                nestedMemberGroup(title: "Methods", symbols: group.methods, anchors: anchors, labels: labels)
            }
        }
    }

    private func nestedMemberGroup(
        title: String,
        symbols: [ApiSymbol],
        anchors: [String: String],
        labels: [String: String]
    ) -> HTMLFlow {
        HTMLFlow {
            if !symbols.isEmpty {
                div(classes: .class(DocsTheme.docsNestedGroup)) {
                    p(title).class(DocsTheme.docsGroupLabel)
                    for sym in symbols {
                        let key = Self.anchorKey(for: sym)
                        symbolBlock(
                            sym,
                            elementID: anchors[key] ?? sym.anchor,
                            uniqueLabel: labels[key] ?? sym.qualifiedName,
                            headingLevel: 3
                        )
                    }
                }
            }
        }
    }

    private func symbolSection(
        id sectionID: String,
        title: String,
        symbols: [ApiSymbol],
        anchors: [String: String],
        labels: [String: String]
    ) -> HTMLFlow {
        section(id: sectionID, classes: .class(DocsTheme.docsSection)) {
            h2(title)
            for sym in symbols {
                let key = Self.anchorKey(for: sym)
                symbolBlock(
                    sym,
                    elementID: anchors[key] ?? sym.anchor,
                    uniqueLabel: labels[key] ?? sym.qualifiedName,
                    headingLevel: 3
                )
            }
        }
    }

    private func symbolBlock(
        _ sym: ApiSymbol,
        elementID: String?,
        uniqueLabel: String,
        headingLevel: Int
    ) -> HTMLFlow {
        let specTags = SymbolSpecParser.parse(specSummary: sym.specSummary, proofStatus: sym.proofStatus)
        let kindChip = SymbolSpecParser.shortKindLabel(for: sym.kind)

        return HTMLFlow {
            article(id: elementID, classes: .class(DocsTheme.docsSymbol)) {
                if headingLevel == 3 {
                    div(classes: .class(DocsTheme.docsSymbolHead)) {
                        div(classes: .class(DocsTheme.docsSymbolTitle)) {
                            span(kindChip, classes: .class(DocsTheme.docsKindChip))
                            h3(sym.owner != nil ? sym.name : sym.qualifiedName)
                            if let elementID {
                                a("#", href: "#\(elementID)", classes: .class(DocsTheme.docsSymbolAnchor))
                                    .ariaLabel("Link to \(uniqueLabel)")
                            }
                        }
                        if !specTags.isEmpty || sym.isNative {
                            renderSpecTags(specTags, isNative: sym.isNative)
                        }
                    }
                } else if !specTags.isEmpty || sym.isNative {
                    div(classes: .class(DocsTheme.docsSymbolHead)) {
                        span(sym.kind, classes: .class(DocsTheme.docsKindChip))
                        renderSpecTags(specTags, isNative: sym.isNative)
                    }
                }
                HighlightedPreView(
                    sym.signature,
                    language: "al",
                    preClasses: [DocsTheme.docsSymbolSig]
                )
                let subLevel = headingLevel == 3 ? 4 : 3
                symbolDocBody(sym, subHeadingLevel: subLevel)
                symbolMembersAndLinks(sym, subHeadingLevel: subLevel)
            }
        }
    }

    private func renderSpecTags(_ tags: [SymbolSpecTag], isNative: Bool) -> HTMLFlow {
        HTMLFlow {
            div(classes: .class(DocsTheme.docsSpecTags)) {
                if isNative {
                    span("Native", classes: .class(DocsTheme.docsTag))
                }
                for tag in tags {
                    let cls: ClassList =
                        switch tag.tone {
                            case .proof: [DocsTheme.docsTag, DocsTheme.docsTagProof]
                            case .guarantee: [DocsTheme.docsTag, DocsTheme.docsTagGuarantee]
                            case .warn: [DocsTheme.docsTag, DocsTheme.docsTagWarn]
                            case .neutral: .class(DocsTheme.docsTag)
                        }
                    span(tag.label, classes: cls)
                }
            }
        }
    }
}
