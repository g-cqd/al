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
                let importDecl = "use \(module.name)"
                div(classes: .class(DocsTheme.docsImportStrip)) {
                    rawHTML(AlCodeHighlight.preHTML(for: importDecl), markdownFallback: "```al\n\(importDecl)\n```")
                }
                if !module.summary.isEmpty {
                    let resolved = resolveWikiLinks(module.summary)
                    let ledeHTML = MarkdownHTMLRenderer.render(
                        resolved,
                        siteHost: routeContext.siteHost,
                        assetsRoot: assetsRoot
                    )
                    div(classes: [DocsTheme.docsLede, DocsTheme.docsProse]) {
                        rawHTML(ledeHTML.html, markdownFallback: resolved)
                    }
                }
                p("policy: \(module.policy) · \(publicSyms.count) public APIs\(exSuffix)")
                    .class(DocsTheme.docsQuietMeta)
            }

            if showSummary {
                summarySection(symbols: publicSyms, anchors: uniqueAnchors, labels: uniqueLabels)
            }

            for group in outline.typeGroups {
                typeGroupSection(group, anchors: uniqueAnchors)
            }

            if !outline.freeConstants.isEmpty {
                symbolSection(
                    id: "sec-constants",
                    title: "Constants",
                    symbols: outline.freeConstants,
                    anchors: uniqueAnchors
                )
            }
            if !outline.freeCallables.isEmpty {
                symbolSection(
                    id: "sec-functions",
                    title: "Functions",
                    symbols: outline.freeCallables,
                    anchors: uniqueAnchors
                )
            }
            if !outline.others.isEmpty {
                symbolSection(
                    id: "sec-others",
                    title: "Other Declarations",
                    symbols: outline.others,
                    anchors: uniqueAnchors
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
                            TableCell(wrapping: .anywhere) {
                                a(href: "#\(anchor)") { code(label) }
                            }
                            TableCell(sym.kind, wrapping: .nowrap)
                            TableCell(Self.plainInlineSummary(sym.doc.summary))
                        }
                    }
                }
            }
        }
    }

    private func typeGroupSection(_ group: TypeGroup, anchors: [String: String]) -> HTMLFlow {
        let typeAnchor = anchors[Self.anchorKey(for: group.typeSymbol)] ?? group.typeSymbol.anchor
        return HTMLFlow {
            section(id: typeAnchor, classes: .class(DocsTheme.docsSection)) {
                h2(group.typeSymbol.qualifiedName)
                symbolBlock(group.typeSymbol, elementID: nil, headingLevel: 0)
                if !group.constants.isEmpty || !group.initializers.isEmpty || !group.methods.isEmpty {
                    div(classes: .class(DocsTheme.docsNestedGroup)) {
                        for sym in group.constants + group.initializers + group.methods {
                            let key = Self.anchorKey(for: sym)
                            symbolBlock(sym, elementID: anchors[key] ?? sym.anchor, headingLevel: 3)
                        }
                    }
                }
            }
        }
    }

    private func symbolSection(
        id sectionID: String,
        title: String,
        symbols: [ApiSymbol],
        anchors: [String: String]
    ) -> HTMLFlow {
        section(id: sectionID, classes: .class(DocsTheme.docsSection)) {
            h2(title)
            for sym in symbols {
                let key = Self.anchorKey(for: sym)
                symbolBlock(sym, elementID: anchors[key] ?? sym.anchor, headingLevel: 3)
            }
        }
    }

    private func symbolBlock(_ sym: ApiSymbol, elementID: String?, headingLevel: Int) -> HTMLFlow {
        let isProven =
            sym.proofStatus?.contains("PROVEN") == true
            || sym.proofStatus?.contains("VERIFIED") == true
        let metaText: String = {
            var parts: [String] = [sym.kind]
            if sym.isNative { parts.append("native") }
            if let proof = sym.proofStatus, !proof.isEmpty { parts.append(proof) }
            return parts.joined(separator: " · ")
        }()

        return HTMLFlow {
            article(id: elementID, classes: .class(DocsTheme.docsSymbol)) {
                if headingLevel == 3 {
                    div(classes: .class(DocsTheme.docsSymbolHead)) {
                        h3(sym.owner != nil ? sym.name : sym.qualifiedName)
                        span(
                            metaText,
                            classes: isProven
                                ? [DocsTheme.docsSymbolMeta, DocsTheme.docsSymbolMetaProven]
                                : .class(DocsTheme.docsSymbolMeta)
                        )
                    }
                } else {
                    p(metaText)
                        .class(isProven ? DocsTheme.docsSymbolMetaProven : DocsTheme.docsQuietMeta)
                }
                div(classes: .class(DocsTheme.docsSymbolSig)) {
                    rawHTML(
                        AlCodeHighlight.preHTML(for: sym.signature),
                        markdownFallback: "```al\n\(sym.signature)\n```"
                    )
                }
                if let spec = sym.specSummary {
                    div(classes: .class(DocsTheme.docsSpecLine)) {
                        rawHTML(
                            AlCodeHighlight.codeHTML(for: "spec { \(spec) }"),
                            markdownFallback: "`spec { \(spec) }`"
                        )
                    }
                }
                let subLevel = headingLevel == 3 ? 4 : 3
                symbolDocBody(sym, subHeadingLevel: subLevel)
                symbolMembersAndLinks(sym, subHeadingLevel: subLevel)
            }
        }
    }
}
