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

        DocsLayout(showSidebar: true) {
            div(classes: .class(DocsTheme.docsPageHead)) {
                span(ApiModule.displayTitle(forArea: module.areaKey), classes: .class(DocsTheme.docsEyebrow))
                h1(module.name)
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
                    span("std/\(module.relativeFile)", classes: .class(DocsTheme.docsBadge))
                    span("\(publicSyms.count) public symbols", classes: .class(DocsTheme.docsBadge))
                    if module.docExampleCount > 0 {
                        span(
                            "\(module.docExampleCount) verified \(module.docExampleCount == 1 ? "example" : "examples")",
                            classes: [DocsTheme.docsBadge, DocsTheme.docsBadgeProven]
                        )
                    }
                }
                if publicSyms.count >= 4 {
                    div(classes: .class(DocsTheme.docsMetaRow)) {
                        span("Jump to:", classes: .class(DocsTheme.docsCardMeta))
                        if !types.isEmpty {
                            a("Types (\(types.count))", href: "#sec-types", classes: .class(DocsTheme.docsBadge))
                        }
                        if !constants.isEmpty {
                            a(
                                "Constants (\(constants.count))",
                                href: "#sec-constants",
                                classes: .class(DocsTheme.docsBadge)
                            )
                        }
                        if !callables.isEmpty {
                            a(
                                "Functions & Methods (\(callables.count))",
                                href: "#sec-callables",
                                classes: .class(DocsTheme.docsBadge)
                            )
                        }
                        if !others.isEmpty {
                            a("Other (\(others.count))", href: "#sec-others", classes: .class(DocsTheme.docsBadge))
                        }
                    }
                }
            }

            if !module.imports.isEmpty {
                section(classes: .class(DocsTheme.docsSection)) {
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
        }
    }

    private static func makeUniqueAnchors(_ symbols: [ApiSymbol]) -> [String: String] {
        var seen: [String: Int] = [:]
        var out: [String: String] = [:]
        for sym in symbols {
            let count = seen[sym.anchor, default: 0] + 1
            seen[sym.anchor] = count
            let key = "\(sym.id)#\(sym.line)#\(sym.signature)"
            out[key] = count == 1 ? sym.anchor : "\(sym.anchor)-\(count)"
        }
        return out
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
                let key = "\(sym.id)#\(sym.line)#\(sym.signature)"
                symbolCard(sym, elementID: anchors[key] ?? sym.anchor)
            }
        }
    }

    private func symbolCard(_ sym: ApiSymbol, elementID: String) -> HTMLFlow {
        article(id: elementID, classes: .class(DocsTheme.docsSymbol)) {
            div(classes: .class(DocsTheme.docsSymbolHead)) {
                h3(sym.qualifiedName)
                div(classes: .class(DocsTheme.docsMetaRow)) {
                    span(sym.kind, classes: .class(DocsTheme.docsBadge))
                    if let proof = sym.proofStatus {
                        span(proof, classes: [DocsTheme.docsBadge, DocsTheme.docsBadgeProven])
                    }
                    span("L\(sym.line)", classes: .class(DocsTheme.docsBadge))
                }
            }
            pre(classes: .class(DocsTheme.docsSymbolSig)) { code(sym.signature) }
            if let spec = sym.specSummary { p("spec: \(spec)").class(DocsTheme.docsCardMeta) }
            symbolDocBody(sym)
            symbolMembersAndLinks(sym)
        }
    }
}
