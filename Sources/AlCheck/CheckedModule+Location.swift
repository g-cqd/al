public import AlParse

extension CheckedModule {
    /// 1-based line and column of the declaration a diagnostic is attached to, when it is declared in the
    /// checked file (imported declarations have no position in this file's syntax table).
    public func location(of diagnostic: CheckDiagnostic) -> LineColumn? {
        guard let syntax = module.syntax, let name = diagnostic.functionName else { return nil }
        for candidate in Self.sourceNames(for: name) {
            if let id = syntax.declNodeIDs[candidate], id.isValid {
                return syntax.lineColumn(at: syntax.nodeSpan(id).start)
            }
        }
        return nil
    }

    /// The checker reports overloads under mangled names (`area__ov2_w_h`) and generic specializations
    /// under specialized type names (`Box__u32.get`); map them back to the names written in the source.
    public static func sourceNames(for name: String) -> [String] {
        var names = [name]
        let parts = name.split(separator: ".", maxSplits: 1).map(String.init)
        let owner = parts.count == 2 ? parts[0] : nil
        let member = parts.count == 2 ? parts[1] : parts[0]
        let baseMember = prefix(of: member, before: "__ov")
        let baseOwner = owner.map { prefix(of: $0, before: "__") }
        if let baseOwner {
            names.append("\(baseOwner).\(baseMember)")
            names.append(baseOwner)
        } else {
            names.append(baseMember)
            names.append(prefix(of: name, before: "__"))
        }
        var seen: Set<String> = []
        return names.filter { seen.insert($0).inserted }
    }

    private static func prefix(of text: String, before marker: String) -> String {
        guard let range = text.firstRange(of: marker) else { return text }
        return String(text[..<range.lowerBound])
    }
}
