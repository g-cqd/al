internal import Esperluette
internal import Foundation

@Page(parent: ApiIndexPage.self)
struct ApiModulePage: DynamicPage {
    @Environment(\.route) private var routeContext
    @Environment(\.rootDirectory) private var assetsRoot
    @Store(ApiIndexStore.self) private var api

    let module: ApiModule

    var route: ApiModuleRoute { ApiModuleRoute(slug: module.slug) }

    var metadata: PageMetadata {
        PageMetadata(
            title: "\(module.shortName) · al API",
            description: module.summary.isEmpty ? "API reference for \(module.name)." : module.summary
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
                span(module.category, classes: .class(DocsTheme.docsEyebrow))
                h1(module.name)
                if !module.summary.isEmpty {
                    p(module.summary).class(DocsTheme.docsLede)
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
                symbolSection(title: "Types", symbols: types, anchors: uniqueAnchors)
            }
            if !constants.isEmpty {
                symbolSection(title: "Constants", symbols: constants, anchors: uniqueAnchors)
            }
            if !callables.isEmpty {
                symbolSection(title: "Functions & Methods", symbols: callables, anchors: uniqueAnchors)
            }
            if !others.isEmpty {
                symbolSection(title: "Other Declarations", symbols: others, anchors: uniqueAnchors)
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

    private func symbolSection(title: String, symbols: [ApiSymbol], anchors: [String: String]) -> HTMLFlow {
        section(classes: .class(DocsTheme.docsSection)) {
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

    private func resolveWikiLinks(_ source: String) -> String {
        guard source.contains("[[") else { return source }
        var out = ""
        out.reserveCapacity(source.count + 32)
        var i = source.startIndex
        while i < source.endIndex {
            if source[i] == "[",
                let next = source.index(i, offsetBy: 1, limitedBy: source.endIndex),
                next < source.endIndex, source[next] == "["
            {
                let startName = source.index(after: next)
                if let close = source[startName...].range(of: "]]") {
                    let symName = String(source[startName ..< close.lowerBound])
                    if !symName.isEmpty, !symName.contains("\n"), let target = api.symbolLookup[symName] {
                        let href = "\(routeContext.href(ApiModuleRoute(slug: target.moduleSlug)))#\(target.anchor)"
                        out += "[`\(symName)`](\(href))"
                    } else {
                        out += "`\(symName)`"
                    }
                    i = close.upperBound
                    continue
                }
            }
            out.append(source[i])
            i = source.index(after: i)
        }
        return out
    }

    private func symbolDocBody(_ sym: ApiSymbol) -> HTMLFlow {
        HTMLFlow {
            if !sym.doc.summary.isEmpty {
                let resolved = resolveWikiLinks(sym.doc.summary)
                let summaryHTML = MarkdownHTMLRenderer.render(
                    resolved,
                    siteHost: routeContext.siteHost,
                    assetsRoot: assetsRoot
                )
                div(classes: .class(DocsTheme.docsProse)) {
                    rawHTML(summaryHTML.html, markdownFallback: resolved)
                }
            }
            if !sym.doc.discussion.isEmpty {
                let resolved = resolveWikiLinks(sym.doc.discussion)
                let discHTML = MarkdownHTMLRenderer.render(
                    resolved,
                    siteHost: routeContext.siteHost,
                    assetsRoot: assetsRoot
                )
                div(classes: .class(DocsTheme.docsProse)) {
                    rawHTML(discHTML.html, markdownFallback: resolved)
                }
            }
            if !sym.doc.params.isEmpty {
                h4("Parameters")
                ul {
                    for param in sym.doc.params {
                        li {
                            code(param.name)
                            " — \(param.description)"
                        }
                    }
                }
            }
            if let ret = sym.doc.returns {
                p {
                    strong("Returns: ")
                    ret
                }
            }
            if let thr = sym.doc.throwsDoc {
                p {
                    strong("Throws: ")
                    thr
                }
            }
        }
    }

    private func symbolMembersAndLinks(_ sym: ApiSymbol) -> HTMLFlow {
        HTMLFlow {
            if !sym.members.isEmpty {
                h4("Members")
                table(classes: .class(DocsTheme.docsMemberTable)) {
                    thead {
                        tr {
                            th { "Kind" }
                            th { "Declaration" }
                            th { "Summary" }
                        }
                    }
                    tbody {
                        for m in sym.members {
                            tr {
                                td { m.kind }
                                td { code(m.signature) }
                                td {
                                    if let sum = m.summary, !sum.isEmpty {
                                        let resolved = resolveWikiLinks(sum)
                                        let html = MarkdownHTMLRenderer.render(
                                            resolved,
                                            siteHost: routeContext.siteHost,
                                            assetsRoot: assetsRoot
                                        )
                                        rawHTML(html.html, markdownFallback: resolved)
                                    } else {
                                        "—"
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if !sym.doc.seeAlso.isEmpty {
                div(classes: .class(DocsTheme.docsMetaRow)) {
                    span("See also:", classes: .class(DocsTheme.docsCardMeta))
                    for name in sym.doc.seeAlso {
                        if let target = api.symbolLookup[name] {
                            let href = "\(routeContext.href(ApiModuleRoute(slug: target.moduleSlug)))#\(target.anchor)"
                            a(name, href: href, classes: .class(DocsTheme.docsBadge))
                        } else {
                            span(name, classes: .class(DocsTheme.docsBadge))
                        }
                    }
                }
            }
        }
    }
}
