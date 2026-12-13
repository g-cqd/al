public import AlParse

/// Finds the source position of each dead store by scanning the tokens of the enclosing declaration in program
/// order: an initializer is the name after `var`/`let`, an assignment is the name directly before `=`. Stores are
/// requested in program order, so each request takes the next unclaimed occurrence.
struct StoreLocator {
    private let syntax: AlSyntaxTable?
    private let tokenRange: Range<Int>
    private var claimed: Set<Int> = []

    init(module: ModuleFile, owner: String) {
        syntax = module.syntax
        guard let syntax = module.syntax else {
            tokenRange = 0 ..< 0
            return
        }
        let candidates = CheckedModuleNames.sourceNames(owner)
        if let id = candidates.lazy.compactMap({ syntax.declNodeIDs[$0] }).first(where: \.isValid),
            id.index < syntax.nodeStartTokens.count
        {
            tokenRange = Int(syntax.nodeStartTokens[id.index]) ..< Int(syntax.nodeEndTokens[id.index])
        } else {
            tokenRange = 0 ..< syntax.tokenCount
        }
    }

    mutating func next(_ name: String, initializer: Bool) -> LineColumn? {
        guard let syntax else { return nil }
        for i in tokenRange where !claimed.contains(i) && syntax.tokenText(at: i) == name {
            let matches =
                initializer
                ? ["var", "let"].contains(syntax.tokenText(at: i - 1))
                : syntax.tokenText(at: i + 1) == "=" && syntax.tokenText(at: i - 1) != "."
            if matches {
                claimed.insert(i)
                return syntax.lineColumn(at: syntax.tokenSpan(at: i).start)
            }
        }
        return nil
    }
}

/// Declaration names as the syntax table records them (`fn`, `Type.method`); tests have no named node.
enum CheckedModuleNames {
    static func sourceNames(_ owner: String) -> [String] {
        owner.hasPrefix("test ") ? [] : [owner]
    }
}
