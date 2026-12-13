public import AlParse

/// Drift-resilient anchor identifying a mutation site in `.al-mutate-accepted.json`.
public struct AlMutationAnchor: Sendable, Equatable, Hashable, Codable {
    public let filePath: String
    public let functionName: String
    public let rule: AlMutateRule
    public let line: Int
    public let original: String
    public let replacement: String

    public init(
        filePath: String,
        functionName: String,
        rule: AlMutateRule,
        line: Int,
        original: String,
        replacement: String
    ) {
        self.filePath = filePath
        self.functionName = functionName
        self.rule = rule
        self.line = line
        self.original = original
        self.replacement = replacement
    }
}

/// A planned, content-addressed AST mutation site strictly within a local target file declaration.
public struct AlMutationSite: Sendable {
    /// Deterministic 16-hex content-addressed mutant identifier.
    public let id: String
    /// Dense 1-based dispatch index used by `@__al_active_mutant_id` & `@__al_site_hit`.
    public let siteIndex: Int
    public let filePath: String
    public let functionName: String
    /// Index in the *resolved* `ModuleFile.declarations` (>= `localDeclStartIndex`).
    public let declIndex: Int
    public let methodIndex: Int?
    public let rule: AlMutateRule
    public let domain: AlMutationDomain
    public let tier: AlMutateTier
    public let span: SourceSpan
    public let line: Int
    public let column: Int
    /// Unique pre-order AST path inside the function (never keyed by `Expr` value!).
    public let astPath: String
    public let original: String
    public let replacement: String
    public let description: String
    /// Complete mutated function declaration (ready for Checker/Verifier/LLVMEmitter without disk mutation).
    public let mutatedFunction: FunctionDecl
    /// Original function declaration (for equivalence proving and diagnostics).
    public let originalFunction: FunctionDecl

    public var anchor: AlMutationAnchor {
        AlMutationAnchor(
            filePath: filePath,
            functionName: functionName,
            rule: rule,
            line: line,
            original: original,
            replacement: replacement
        )
    }

    public static func stableID(
        filePath: String,
        functionName: String,
        astPath: String,
        rule: AlMutateRule,
        original: String,
        replacement: String
    ) -> String {
        let payload = "\(filePath)|\(functionName)|\(astPath)|\(rule.rawValue)|\(original)|\(replacement)"
        return fnv1a64Hex(payload)
    }

    public static func fnv1a64Hex(_ text: String) -> String {
        var h: UInt64 = 14_695_981_039_346_656_037
        for b in text.utf8 {
            h ^= UInt64(b)
            h &*= 1_099_511_628_211
        }
        let hex = String(h, radix: 16, uppercase: false)
        return String(repeating: "0", count: max(0, 16 - hex.count)) + hex
    }
}

/// Summary of planned mutation sites for a target file before execution.
public struct AlMutationPlan: Sendable {
    public let filePath: String
    public let sites: [AlMutationSite]
    public let subsumedCount: Int
    public let filteredOutByDiff: Int
    /// Mutants generated but not planned because a function had more than `maxMutantsPerFunction`.
    public let truncatedCount: Int

    public init(
        filePath: String,
        sites: [AlMutationSite],
        subsumedCount: Int,
        filteredOutByDiff: Int = 0,
        truncatedCount: Int = 0
    ) {
        self.filePath = filePath
        self.sites = sites
        self.subsumedCount = subsumedCount
        self.filteredOutByDiff = filteredOutByDiff
        self.truncatedCount = truncatedCount
    }
}

/// Complete evaluated outcome for one mutation site (serializable to JSON & `.al-mutate-cache/store.json`).
public struct AlMutantOutcome: Sendable, Equatable, Codable {
    public let id: String
    public let filePath: String
    public let functionName: String
    public let rule: AlMutateRule
    public let domain: AlMutationDomain
    public let tier: AlMutateTier
    public let line: Int
    public let column: Int
    public let astPath: String
    public let original: String
    public let replacement: String
    public let description: String
    public let verdict: AlMutantVerdict
    public let detail: String?
    public let smtHash: String?
    public let elapsedMicros: UInt64
    public let fromCache: Bool
    /// `true` when the function had a `spec`, survived `FormalSAT`, and was caught only by runtime tests.
    public let specWeakness: Bool

    public init(
        site: AlMutationSite,
        verdict: AlMutantVerdict,
        detail: String? = nil,
        smtHash: String? = nil,
        elapsedMicros: UInt64 = 0,
        fromCache: Bool = false,
        specWeakness: Bool = false
    ) {
        self.id = site.id
        self.filePath = site.filePath
        self.functionName = site.functionName
        self.rule = site.rule
        self.domain = site.domain
        self.tier = site.tier
        self.line = site.line
        self.column = site.column
        self.astPath = site.astPath
        self.original = site.original
        self.replacement = site.replacement
        self.description = site.description
        self.verdict = verdict
        self.detail = detail
        self.smtHash = smtHash
        self.elapsedMicros = elapsedMicros
        self.fromCache = fromCache
        self.specWeakness = specWeakness
    }

    public init(
        id: String,
        filePath: String,
        functionName: String,
        rule: AlMutateRule,
        domain: AlMutationDomain,
        tier: AlMutateTier,
        line: Int,
        column: Int,
        astPath: String,
        original: String,
        replacement: String,
        description: String,
        verdict: AlMutantVerdict,
        detail: String? = nil,
        smtHash: String? = nil,
        elapsedMicros: UInt64 = 0,
        fromCache: Bool = false,
        specWeakness: Bool = false
    ) {
        self.id = id
        self.filePath = filePath
        self.functionName = functionName
        self.rule = rule
        self.domain = domain
        self.tier = tier
        self.line = line
        self.column = column
        self.astPath = astPath
        self.original = original
        self.replacement = replacement
        self.description = description
        self.verdict = verdict
        self.detail = detail
        self.smtHash = smtHash
        self.elapsedMicros = elapsedMicros
        self.fromCache = fromCache
        self.specWeakness = specWeakness
    }
}

extension AlMutationSite {
    /// The same site under another dispatch index (indices are dense over the sites actually planned).
    func withSiteIndex(_ index: Int) -> AlMutationSite { copy(siteIndex: index, mutatedFunction: mutatedFunction) }

    /// The same site compiling `function` (the checker-normalized form of the mutant) instead.
    func withMutatedFunction(_ function: FunctionDecl) -> AlMutationSite {
        copy(siteIndex: siteIndex, mutatedFunction: function)
    }

    private func copy(siteIndex index: Int, mutatedFunction function: FunctionDecl) -> AlMutationSite {
        AlMutationSite(
            id: id,
            siteIndex: index,
            filePath: filePath,
            functionName: functionName,
            declIndex: declIndex,
            methodIndex: methodIndex,
            rule: rule,
            domain: domain,
            tier: tier,
            span: span,
            line: line,
            column: column,
            astPath: astPath,
            original: original,
            replacement: replacement,
            description: description,
            mutatedFunction: function,
            originalFunction: originalFunction
        )
    }
}
