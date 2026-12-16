internal import Esperluette
internal import Foundation

extension ApiModulePage {
    func resolveWikiLinks(_ source: String) -> String {
        guard source.contains("[[") else { return source }
        var outLines: [String] = []
        var inFence = false
        for rawLine in source.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
            if trimmed.hasPrefix("```") {
                inFence.toggle()
                outLines.append(line)
                continue
            }
            if inFence || !line.contains("[[") {
                outLines.append(line)
                continue
            }
            outLines.append(resolveInlineWikiLinks(in: line))
        }
        return outLines.joined(separator: "\n")
    }

    private func href(for target: ApiTarget) -> String {
        if target.moduleSlug == module.slug {
            return "#\(target.anchor)"
        }
        return "\(routeContext.href(ApiModuleRoute(slug: target.moduleSlug)))#\(target.anchor)"
    }

    private func resolveInlineWikiLinks(in line: String) -> String {
        var out = ""
        out.reserveCapacity(line.count + 32)
        var inInlineCode = false
        var i = line.startIndex
        while i < line.endIndex {
            let ch = line[i]
            if ch == "`" {
                inInlineCode.toggle()
                out.append(ch)
                i = line.index(after: i)
                continue
            }
            if !inInlineCode, ch == "[",
                let next = line.index(i, offsetBy: 1, limitedBy: line.endIndex),
                next < line.endIndex, line[next] == "["
            {
                let startName = line.index(after: next)
                if let close = line[startName...].range(of: "]]") {
                    let symName = String(line[startName ..< close.lowerBound])
                    if !symName.isEmpty, !symName.contains("`"), let target = api.symbolLookup[symName] {
                        out += "[`\(symName)`](\(href(for: target)))"
                    } else if !symName.isEmpty, !symName.contains("`") {
                        out += "`\(symName)`"
                    } else {
                        out += "[[\(symName)]]"
                    }
                    i = close.upperBound
                    continue
                }
            }
            out.append(ch)
            i = line.index(after: i)
        }
        return out
    }

    func renderProseBlock(_ markdown: String) -> HTMLFlow {
        let resolved = resolveWikiLinks(markdown)
        let rendered = MarkdownHTMLRenderer.render(
            resolved,
            siteHost: routeContext.siteHost,
            assetsRoot: assetsRoot
        )
        return HTMLFlow {
            div(classes: .class(DocsTheme.docsProse)) {
                rawHTML(rendered.html, markdownFallback: resolved)
            }
        }
    }

    func symbolDocBody(_ sym: ApiSymbol, subHeadingLevel: Int = 4) -> HTMLFlow {
        HTMLFlow {
            if !sym.doc.summary.isEmpty {
                renderProseBlock(sym.doc.summary)
            }
            if !sym.doc.discussion.isEmpty {
                renderProseBlock(sym.doc.discussion)
            }
            symbolParamsAndThrows(sym, subHeadingLevel: subHeadingLevel)
            for note in sym.doc.noteEntries {
                calloutBox(label: "Note", markdown: note, isWarning: false)
            }
            for warning in sym.doc.warningEntries {
                calloutBox(label: "Warning", markdown: warning, isWarning: true)
            }
        }
    }

    private func calloutBox(label: String, markdown: String, isWarning: Bool) -> HTMLFlow {
        let resolved = resolveWikiLinks(markdown)
        let rendered = MarkdownHTMLRenderer.render(
            resolved,
            siteHost: routeContext.siteHost,
            assetsRoot: assetsRoot
        )
        let boxClasses: ClassList =
            isWarning
            ? [DocsTheme.docsCallout, DocsTheme.docsCalloutWarn]
            : .class(DocsTheme.docsCallout)
        return HTMLFlow {
            aside(classes: boxClasses) {
                span(label, classes: .class(DocsTheme.docsCalloutLabel))
                div(classes: .class(DocsTheme.docsProse)) {
                    rawHTML(rendered.html, markdownFallback: resolved)
                }
            }
        }
    }

    private func subHeading(_ title: String, level: Int) -> HTMLFlow {
        HTMLFlow {
            if level <= 3 {
                h3(title)
            } else {
                h4(title)
            }
        }
    }

    private func symbolParamsAndThrows(_ sym: ApiSymbol, subHeadingLevel: Int) -> HTMLFlow {
        HTMLFlow {
            if !sym.doc.params.isEmpty {
                div(classes: .class(DocsTheme.docsProse)) {
                    subHeading("Parameters", level: subHeadingLevel)
                    ul {
                        for param in sym.doc.params {
                            let resolved = resolveWikiLinks(param.description)
                            let descHTML = MarkdownHTMLRenderer.render(
                                resolved,
                                siteHost: routeContext.siteHost,
                                assetsRoot: assetsRoot
                            )
                            li {
                                code(param.name)
                                " — "
                                rawHTML(Self.stripOuterParagraph(descHTML.html), markdownFallback: resolved)
                            }
                        }
                    }
                }
            }
            if let ret = sym.doc.returns {
                renderProseBlock("**Returns:** \(ret)")
            }
            if !sym.doc.throwsEntries.isEmpty {
                div(classes: .class(DocsTheme.docsProse)) {
                    subHeading("Throws", level: subHeadingLevel)
                    ul {
                        for thr in sym.doc.throwsEntries {
                            let resolved = resolveWikiLinks(thr.description)
                            let thrHTML = MarkdownHTMLRenderer.render(
                                resolved,
                                siteHost: routeContext.siteHost,
                                assetsRoot: assetsRoot
                            )
                            li {
                                if let target = api.symbolLookup[thr.typeName] {
                                    a(href: href(for: target)) { code(thr.typeName) }
                                } else {
                                    code(thr.typeName)
                                }
                                if !thr.description.isEmpty {
                                    " — "
                                    rawHTML(Self.stripOuterParagraph(thrHTML.html), markdownFallback: resolved)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private static func stripOuterParagraph(_ html: String) -> String {
        let trimmed = html.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("<p>"), trimmed.hasSuffix("</p>"),
            trimmed.dropFirst(3).range(of: "<p>") == nil
        {
            return String(trimmed.dropFirst(3).dropLast(4))
        }
        return trimmed
    }

    func symbolMembersAndLinks(_ sym: ApiSymbol, subHeadingLevel: Int = 4) -> HTMLFlow {
        HTMLFlow {
            if !sym.members.isEmpty {
                div(classes: .class(DocsTheme.docsProse)) {
                    subHeading("Members (\(sym.members.count))", level: subHeadingLevel)
                }
                Table(
                    headers: ["Kind", "Declaration", "Summary"],
                    overflow: .scroll,
                    density: .compact,
                    scrollLabel: "\(sym.qualifiedName) members"
                ) {
                    for m in sym.members {
                        TableRow {
                            TableCell(m.kind, wrapping: .nowrap, classes: .class(DocsTheme.docsTableKindCol))
                            TableCell(wrapping: .nowrap) {
                                rawHTML(
                                    AlCodeHighlight.codeHTML(for: m.signature),
                                    markdownFallback: m.signature
                                )
                            }
                            TableCell(classes: .class(DocsTheme.docsTableWideCol)) {
                                if let sum = m.summary, !sum.isEmpty {
                                    let resolved = resolveWikiLinks(sum)
                                    let html = MarkdownHTMLRenderer.render(
                                        resolved,
                                        siteHost: routeContext.siteHost,
                                        assetsRoot: assetsRoot
                                    )
                                    rawHTML(Self.stripOuterParagraph(html.html), markdownFallback: resolved)
                                } else {
                                    "—"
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
                            a(name, href: href(for: target), classes: .class(DocsTheme.docsBadge))
                        } else {
                            span(name, classes: .class(DocsTheme.docsBadge))
                        }
                    }
                }
            }
        }
    }
}
