internal import Esperluette
internal import Foundation

extension ApiModulePage {
    struct TypeGroup {
        let typeSymbol: ApiSymbol
        let constants: [ApiSymbol]
        let initializers: [ApiSymbol]
        let methods: [ApiSymbol]
    }

    struct ModuleOutline {
        let typeGroups: [TypeGroup]
        let freeConstants: [ApiSymbol]
        let freeCallables: [ApiSymbol]
        let others: [ApiSymbol]
    }

    static func buildOutline(from symbols: [ApiSymbol]) -> ModuleOutline {
        let typeKinds: Set<String> = [
            "struct", "linear struct", "local struct", "enum", "protocol",
            "actor", "global actor", "session", "typealias"
        ]
        let callableKinds: Set<String> = ["function", "method", "initializer", "native fun"]
        let types = symbols.filter { typeKinds.contains($0.kind) }
        let typeNames = Set(types.map(\.name))

        var ownedByType: [String: [ApiSymbol]] = [:]
        var freeConstants: [ApiSymbol] = []
        var freeCallables: [ApiSymbol] = []
        var others: [ApiSymbol] = []

        for sym in symbols where !typeKinds.contains(sym.kind) {
            if let owner = sym.owner, typeNames.contains(owner) {
                ownedByType[owner, default: []].append(sym)
            } else if sym.kind == "constant" {
                freeConstants.append(sym)
            } else if callableKinds.contains(sym.kind) {
                freeCallables.append(sym)
            } else {
                others.append(sym)
            }
        }

        let typeGroups: [TypeGroup] = types.map { t in
            let members = ownedByType[t.name] ?? []
            return TypeGroup(
                typeSymbol: t,
                constants: members.filter { $0.kind == "constant" },
                initializers: members.filter { $0.kind == "initializer" },
                methods: members.filter { $0.kind != "constant" && $0.kind != "initializer" }
            )
        }
        return ModuleOutline(
            typeGroups: typeGroups,
            freeConstants: freeConstants,
            freeCallables: freeCallables,
            others: others
        )
    }

    static func anchorKey(for sym: ApiSymbol) -> String {
        "\(sym.id)#\(sym.line)#\(sym.signature)"
    }

    static func makeUniqueAnchors(_ symbols: [ApiSymbol]) -> [String: String] {
        var seen: [String: Int] = [:]
        var out: [String: String] = [:]
        for sym in symbols {
            let count = seen[sym.anchor, default: 0] + 1
            seen[sym.anchor] = count
            out[anchorKey(for: sym)] = count == 1 ? sym.anchor : "\(sym.anchor)-\(count)"
        }
        return out
    }

    static func makeUniqueLabels(_ symbols: [ApiSymbol]) -> [String: String] {
        var counts: [String: Int] = [:]
        for sym in symbols { counts[sym.qualifiedName, default: 0] += 1 }
        var seen: [String: Int] = [:]
        var used: Set<String> = []
        var out: [String: String] = [:]
        for sym in symbols {
            let key = anchorKey(for: sym)
            if (counts[sym.qualifiedName] ?? 0) <= 1 {
                out[key] = sym.qualifiedName
                used.insert(sym.qualifiedName)
            } else {
                let idx = seen[sym.qualifiedName, default: 0] + 1
                seen[sym.qualifiedName] = idx
                let params = extractParameterHint(from: sym.signature)
                let base = params.isEmpty ? "\(sym.qualifiedName) (#\(idx))" : "\(sym.qualifiedName)(\(params))"
                let finalLabel = used.contains(base) ? "\(base) #\(idx)" : base
                out[key] = finalLabel
                used.insert(finalLabel)
            }
        }
        return out
    }

    private static func extractParameterHint(from signature: String) -> String {
        guard let open = signature.firstIndex(of: "("),
            let close = signature[signature.index(after: open)...].firstIndex(of: ")")
        else { return "" }
        let raw = signature[signature.index(after: open) ..< close]
        let names: [String] = raw.split(separator: ",")
            .compactMap { part in
                let trimmed = part.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty, trimmed != "self", trimmed != "mut self" else { return nil }
                let beforeColon = trimmed.split(separator: ":", maxSplits: 1).first ?? ""
                let tokens = beforeColon.split(separator: " ")
                if tokens.last == "self" { return nil }
                guard let first = tokens.first else { return nil }
                if first == "_", tokens.count >= 2 {
                    return "\(tokens[1]):"
                }
                return "\(first):"
            }
        return names.joined()
    }

    static func buildTOCHeadings(
        showSummary: Bool,
        outline: ModuleOutline,
        hasImports: Bool,
        anchors: [String: String],
        labels: [String: String]
    ) -> [MarkdownHeading] {
        var headings: [MarkdownHeading] = []
        if showSummary {
            headings.append(MarkdownHeading(level: 2, title: "Summary", id: "sec-summary"))
        }
        for group in outline.typeGroups {
            let tKey = anchorKey(for: group.typeSymbol)
            let tAnchor = anchors[tKey] ?? group.typeSymbol.anchor
            headings.append(
                MarkdownHeading(level: 2, title: labels[tKey] ?? group.typeSymbol.qualifiedName, id: tAnchor)
            )
            for sym in (group.constants + group.initializers + group.methods).prefix(10) {
                let key = anchorKey(for: sym)
                let id = anchors[key] ?? sym.anchor
                headings.append(MarkdownHeading(level: 3, title: labels[key] ?? sym.qualifiedName, id: id))
            }
        }
        if !outline.freeConstants.isEmpty {
            headings.append(MarkdownHeading(level: 2, title: "Constants", id: "sec-constants"))
        }
        if !outline.freeCallables.isEmpty {
            headings.append(MarkdownHeading(level: 2, title: "Functions", id: "sec-functions"))
            for sym in outline.freeCallables.prefix(10) {
                let key = anchorKey(for: sym)
                let id = anchors[key] ?? sym.anchor
                headings.append(MarkdownHeading(level: 3, title: labels[key] ?? sym.qualifiedName, id: id))
            }
        }
        if !outline.others.isEmpty {
            headings.append(MarkdownHeading(level: 2, title: "Other Declarations", id: "sec-others"))
        }
        if hasImports {
            headings.append(MarkdownHeading(level: 2, title: "Module Dependencies", id: "sec-imports"))
        }
        return headings
    }

    static func plainInlineSummary(_ summary: String) -> String {
        let cleaned =
            summary
            .replacingOccurrences(of: "[[", with: "")
            .replacingOccurrences(of: "]]", with: "")
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "—" : cleaned
    }
}
