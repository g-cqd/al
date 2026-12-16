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
            title: "\(module.shortName) · al API",
            description: module.plainSummary.isEmpty ? "API reference for \(module.name)." : module.plainSummary
        )
    }

    var body: some View {
        let publicSyms = module.publicSymbols
        let typeKinds: Set<String> = [
            "struct", "linear struct", "local struct", "enum", "protocol",
            "actor", "global actor", "session", "typealias"
        ]
        let callableKinds: Set<String> = ["function", "method", "initializer", "native fun"]
        let types = publicSyms.filter { typeKinds.contains($0.kind) }
        let constants = publicSyms.filter { $0.kind == "constant" }
        let callables = publicSyms.filter { callableKinds.contains($0.kind) }
        let others = publicSyms.filter {
            !typeKinds.contains($0.kind) && $0.kind != "constant" && !callableKinds.contains($0.kind)
        }

        let uniqueAnchors = Self.makeUniqueAnchors(publicSyms)
        let tocHeadings = Self.buildTOCHeadings(
            hasImports: !module.imports.isEmpty,
            types: types,
            constants: constants,
            callables: callables,
            others: others,
            anchors: uniqueAnchors
        )
        let areaTitle = ApiModule.displayTitle(forArea: module.areaKey)
        let apiHref = routeContext.href(ApiIndexPage.self)
        let neighbors = api.adjacentModules(for: module.slug)

        DocsLayout(showSidebar: true, activeAreaKey: module.areaKey, headings: tocHeadings) {
            nav(classes: .class(DocsTheme.docsCrumbs)) {
                ol(classes: .class(ThemeClasses.plainList)) {
                    li { SiteLink(to: ApiIndexPage.self) { "API Reference" } }
                    li { a(areaTitle, href: "\(apiHref)#area-\(module.areaKey)") }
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
                div(classes: .class(DocsTheme.docsMetaRow)) {
                    span(
                        "policy: \(module.policy)",
                        classes: module.policy == "proven" || module.policy == "sealed"
                            ? [DocsTheme.docsBadge, DocsTheme.docsBadgeProven]
                            : .class(DocsTheme.docsBadge)
                    )
                    span("\(publicSyms.count) public symbols", classes: .class(DocsTheme.docsBadge))
                    if module.docExampleCount > 0 {
                        span(
                            "\(module.docExampleCount) verified \(module.docExampleCount == 1 ? "example" : "examples")",
                            classes: [DocsTheme.docsBadge, DocsTheme.docsBadgeProven]
                        )
                    }
                }
            }

            if !module.imports.isEmpty {
                section(id: "sec-imports", classes: .class(DocsTheme.docsSection)) {
                    h2("Imports")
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

            if !types.isEmpty {
                symbolSection(id: "sec-types", title: "Types", symbols: types, anchors: uniqueAnchors)
            }
            if !constants.isEmpty {
                symbolSection(id: "sec-constants", title: "Constants", symbols: constants, anchors: uniqueAnchors)
            }
            if !callables.isEmpty {
                symbolSection(
                    id: "sec-callables",
                    title: "Functions & Methods",
                    symbols: callables,
                    anchors: uniqueAnchors
                )
            }
            if !others.isEmpty {
                symbolSection(id: "sec-others", title: "Other Declarations", symbols: others, anchors: uniqueAnchors)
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

    private static func anchorKey(for sym: ApiSymbol) -> String {
        "\(sym.id)#\(sym.line)#\(sym.signature)"
    }

    private static func makeUniqueAnchors(_ symbols: [ApiSymbol]) -> [String: String] {
        var seen: [String: Int] = [:]
        var out: [String: String] = [:]
        for sym in symbols {
            let count = seen[sym.anchor, default: 0] + 1
            seen[sym.anchor] = count
            out[anchorKey(for: sym)] = count == 1 ? sym.anchor : "\(sym.anchor)-\(count)"
        }
        return out
    }

    private static func buildTOCHeadings(
        hasImports: Bool,
        types: [ApiSymbol],
        constants: [ApiSymbol],
        callables: [ApiSymbol],
        others: [ApiSymbol],
        anchors: [String: String]
    ) -> [MarkdownHeading] {
        var items: [MarkdownHeading] = []
        var seenTitles: Set<String> = []
        if hasImports {
            items.append(MarkdownHeading(level: 2, title: "Imports", id: "sec-imports"))
        }
        if !types.isEmpty {
            items.append(MarkdownHeading(level: 2, title: "Types (\(types.count))", id: "sec-types"))
            for sym in types where seenTitles.insert(sym.qualifiedName.lowercased()).inserted {
                items.append(
                    MarkdownHeading(
                        level: 3,
                        title: sym.qualifiedName,
                        id: anchors[anchorKey(for: sym)] ?? sym.anchor
                    )
                )
            }
        }
        if !constants.isEmpty {
            items.append(MarkdownHeading(level: 2, title: "Constants (\(constants.count))", id: "sec-constants"))
        }
        if !callables.isEmpty {
            items.append(
                MarkdownHeading(level: 2, title: "Functions & Methods (\(callables.count))", id: "sec-callables")
            )
            var shown = 0
            for sym in callables where shown < 16 {
                guard seenTitles.insert(sym.qualifiedName.lowercased()).inserted else { continue }
                shown += 1
                items.append(
                    MarkdownHeading(
                        level: 3,
                        title: sym.qualifiedName,
                        id: anchors[anchorKey(for: sym)] ?? sym.anchor
                    )
                )
            }
        }
        if !others.isEmpty {
            items.append(MarkdownHeading(level: 2, title: "Other Declarations (\(others.count))", id: "sec-others"))
        }
        return items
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
                symbolCard(sym, elementID: anchors[Self.anchorKey(for: sym)] ?? sym.anchor)
            }
        }
    }

    private func symbolCard(_ sym: ApiSymbol, elementID: String) -> HTMLFlow {
        article(id: elementID, classes: .class(DocsTheme.docsSymbol)) {
            div(classes: .class(DocsTheme.docsSymbolHead)) {
                h3(sym.qualifiedName)
                div(classes: .class(DocsTheme.docsMetaRow)) {
                    span(sym.kind, classes: [DocsTheme.docsBadge, DocsTheme.docsBadgeKind])
                    if let proof = sym.proofStatus {
                        span(proof, classes: [DocsTheme.docsBadge, DocsTheme.docsBadgeProven])
                    }
                    span("L\(sym.line)", classes: .class(DocsTheme.docsBadge))
                }
            }
            div(classes: .class(DocsTheme.docsSymbolSig)) {
                rawHTML(AlCodeHighlight.preHTML(for: sym.signature), markdownFallback: "```al\n\(sym.signature)\n```")
            }
            if let spec = sym.specSummary {
                div(classes: .class(DocsTheme.docsSpecLine)) {
                    rawHTML(
                        AlCodeHighlight.codeHTML(for: "spec { \(spec) }"),
                        markdownFallback: "spec { \(spec) }"
                    )
                }
            }
            symbolDocBody(sym)
            symbolMembersAndLinks(sym)
        }
    }
}
