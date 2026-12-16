public import AlCheck
internal import AlParse
internal import Foundation

/// A fenced `al` code block extracted from `///` or `//!` documentation comments.
public struct AlDocExample: Sendable, Equatable {
    public let line: Int
    public let code: String
    public let noRun: Bool
    public let ignore: Bool
    public let isUnclosed: Bool
    public let ownerHint: String

    public init(
        line: Int,
        code: String,
        noRun: Bool,
        ignore: Bool,
        isUnclosed: Bool = false,
        ownerHint: String
    ) {
        self.line = line
        self.code = code
        self.noRun = noRun
        self.ignore = ignore
        self.isUnclosed = isUnclosed
        self.ownerHint = ownerHint
    }
}

/// Result of parsing, resolving, and type-checking an `AlDocExample` under standard test rules.
public struct AlDocPreparedExample: Sendable {
    public let example: AlDocExample
    public let checked: CheckedModule?
    public let shouldRun: Bool
    public let error: String?

    public var isValid: Bool { error == nil }
}

/// Extracts and prepares fenced ` ```al ` documentation examples for checking & native test execution.
public enum AlDocExampleExtractor {
    /// Extracts all fenced `al` code examples from `///` and `//!` doc comment blocks in `source`,
    /// ignoring any fake comment lines inside `"""..."""` strings or `/* ... */` block comments.
    public static func extract(from source: String) -> [AlDocExample] {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var out: [AlDocExample] = []
        var blockLines: [(line: Int, text: String)] = []
        var bc = 0
        var tq = false

        func flushBlock(nextCodeLine: String?) {
            guard !blockLines.isEmpty else { return }
            let hint = ownerHint(from: nextCodeLine)
            extractFromDocBlock(blockLines, ownerHint: hint, into: &out)
            blockLines.removeAll(keepingCapacity: true)
        }

        for (idx, rawLine) in lines.enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if bc == 0, !tq, trimmed.hasPrefix("///") || trimmed.hasPrefix("//!") {
                let body = String(trimmed.dropFirst(3))
                let stripped = body.hasPrefix(" ") ? String(body.dropFirst()) : body
                blockLines.append((idx + 1, stripped))
                continue
            }
            if !blockLines.isEmpty {
                flushBlock(nextCodeLine: trimmed.isEmpty ? nil : trimmed)
            }
            _ = AlDocIndexer.stripCommentsAndLiterals(rawLine, blockCommentDepth: &bc, inTripleQuote: &tq)
        }
        flushBlock(nextCodeLine: nil)
        return out
    }

    /// Parses, resolves imports, and type-checks `example` using the same effect & capability rules as `al test`.
    /// When `!example.noRun` and the snippet ends in an expression, sets `shouldRun = true` and produces
    /// a `CheckedModule` ready for `AlTestRunner.runTests(_:)`.
    public static func prepare(
        _ example: AlDocExample,
        moduleName: String,
        filePath: String
    ) -> AlDocPreparedExample {
        if example.isUnclosed {
            return failed(example, "unclosed ```al documentation fence")
        }
        if example.ignore {
            return AlDocPreparedExample(example: example, checked: nil, shouldRun: false, error: nil)
        }
        let trimmedCode = example.code.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedCode.isEmpty {
            return failed(example, "empty ```al documentation example")
        }
        if isStandaloneModule(trimmedCode) {
            return prepareStandaloneModule(example, filePath: filePath)
        }
        return prepareSnippet(example, moduleName: moduleName, filePath: filePath)
    }

    private static func failed(_ example: AlDocExample, _ message: String) -> AlDocPreparedExample {
        AlDocPreparedExample(example: example, checked: nil, shouldRun: false, error: message)
    }

    private static func extractFromDocBlock(
        _ block: [(line: Int, text: String)],
        ownerHint: String,
        into out: inout [AlDocExample]
    ) {
        var idx = 0
        while idx < block.count {
            let trimmed = block[idx].text.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("```") else {
                idx += 1
                continue
            }
            let info = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
            let tokens = info.split { $0 == " " || $0 == "\t" || $0 == "," }.map { $0.lowercased() }
            let openLine = block[idx].line
            idx += 1

            var body: [String] = []
            var closed = false
            while idx < block.count {
                if block[idx].text.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    closed = true
                    idx += 1
                    break
                }
                body.append(block[idx].text)
                idx += 1
            }
            guard tokens.first == "al" else { continue }
            let mods = Set(tokens.dropFirst())
            out.append(
                AlDocExample(
                    line: openLine,
                    code: body.joined(separator: "\n"),
                    noRun: mods.contains("no-run") || mods.contains("no_run"),
                    ignore: mods.contains("ignore"),
                    isUnclosed: !closed,
                    ownerHint: ownerHint
                )
            )
        }
    }

    private static func ownerHint(from nextCodeLine: String?) -> String {
        guard let line = nextCodeLine else { return "module" }
        let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        for (i, w) in words.enumerated()
        where (w == "fun" || w == "struct" || w == "enum" || w == "protocol" || w == "actor" || w == "session")
            && i + 1 < words.count
        {
            let raw = words[i + 1]
            let stop = raw.firstIndex { !$0.isLetter && !$0.isNumber && $0 != "_" } ?? raw.endIndex
            let name = String(raw[..<stop])
            if !name.isEmpty { return name }
        }
        return "module"
    }

    private static func isStandaloneModule(_ code: String) -> Bool {
        for line in code.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("//") { continue }
            return t.hasPrefix("mod ") || t.hasPrefix("draft mod ") || t.hasPrefix("safe mod ")
                || t.hasPrefix("proven mod ") || t.hasPrefix("verified mod ") || t.hasPrefix("sealed mod ")
        }
        return false
    }

    private static func containsNativeDecl(_ mod: ModuleFile) -> Bool {
        mod.declarations.contains { decl in
            if case .function(let fn) = decl { return fn.isNative }
            return false
        }
    }

    private static func resolveAndCheck(
        _ mod: ModuleFile,
        filePath: String
    ) -> (checked: CheckedModule?, error: String?) {
        let (resolved, importDiags) = ModuleLoader.resolveWithDiagnostics(mod, filePath: filePath)
        guard importDiags.isEmpty else {
            return (nil, importDiags.map(\.message).joined(separator: "; "))
        }
        let checked = Checker.check(resolved)
        guard checked.isValid else {
            return (nil, checked.diagnostics.map(\.message).joined(separator: "; "))
        }
        return (checked, nil)
    }

    private static func prepareStandaloneModule(
        _ example: AlDocExample,
        filePath: String
    ) -> AlDocPreparedExample {
        let parsed: ModuleFile
        do {
            parsed = try Parser.parse(example.code)
        } catch {
            return failed(example, "\(error)")
        }
        if parsed.policy == .draft {
            return failed(example, "doc examples must use 'safe', 'proven', or 'sealed' policy (not 'draft')")
        }
        if containsNativeDecl(parsed) {
            return failed(example, "doc examples cannot declare native FFI functions")
        }
        if moduleContainsUnsafe(parsed) {
            return failed(example, "doc examples cannot use unsafe blocks or raw memory intrinsics")
        }
        let res = resolveAndCheck(parsed, filePath: filePath)
        guard let checked = res.checked else {
            return failed(example, res.error ?? "doc example check failed")
        }
        let hasTests = checked.module.declarations.contains {
            if case .testDecl = $0 { return true }
            if case .suiteDecl = $0 { return true }
            return false
        }
        return AlDocPreparedExample(
            example: example,
            checked: checked,
            shouldRun: !example.noRun && hasTests,
            error: nil
        )
    }

    private static func splitImportsAndBody(code: String, moduleName: String) -> (imports: String, body: String) {
        var useLines: [String] = []
        var bodyLines: [String] = []
        var sawBody = false
        for rawLine in code.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if !sawBody, trimmed.hasPrefix("use ") {
                useLines.append(trimmed)
            } else if !sawBody, trimmed.isEmpty || trimmed.hasPrefix("//") {
                bodyLines.append(rawLine)
            } else {
                sawBody = true
                bodyLines.append(rawLine)
            }
        }
        if !moduleName.isEmpty, !moduleName.hasPrefix("al.std.intrinsics.") {
            let selfImport = "use \(moduleName)"
            if !useLines.contains(selfImport) { useLines.insert(selfImport, at: 0) }
        }
        return (useLines.joined(separator: "\n"), bodyLines.map { "    \($0)" }.joined(separator: "\n"))
    }

    private static func prepareSnippet(
        _ example: AlDocExample,
        moduleName: String,
        filePath: String
    ) -> AlDocPreparedExample {
        let (importsBlock, indentedBody) = splitImportsAndBody(code: example.code, moduleName: moduleName)
        let label = "doc:\(example.ownerHint):line_\(example.line)"
        let probeSrc = "mod al_doctest_probe\n\(importsBlock)\ntest \"\(label)\" {\n\(indentedBody)\n}\n"

        let parsed: ModuleFile
        do {
            parsed = try Parser.parse(probeSrc)
        } catch {
            return failed(example, "\(error)")
        }
        guard parsed.declarations.count == 1, case .testDecl(let parsedTest) = parsed.declarations.first else {
            return failed(example, "doc example escaped wrapper test block (unbalanced braces or extra declarations)")
        }
        if containsForbiddenUnsafeInBlock(parsedTest.body) {
            return failed(example, "doc examples cannot use unsafe blocks or raw memory intrinsics")
        }

        let needsThrows = blockContainsTry(parsedTest.body)
        if parsedTest.body.trailingExpr != nil || blockContainsReturn(parsedTest.body),
            let checked = tryCheckDirectBoolSnippet(
                parsed: parsed,
                test: parsedTest,
                label: label,
                needsThrows: needsThrows,
                filePath: filePath
            )
        {
            return AlDocPreparedExample(example: example, checked: checked, shouldRun: !example.noRun, error: nil)
        }
        return checkWrappedSnippet(
            example: example,
            parsed: parsed,
            test: parsedTest,
            label: label,
            needsThrows: needsThrows,
            filePath: filePath
        )
    }
}

extension AlDocExampleExtractor {
    private static func tryCheckDirectBoolSnippet(
        parsed: ModuleFile,
        test: TestDecl,
        label: String,
        needsThrows: Bool,
        filePath: String
    ) -> CheckedModule? {
        let boolProbeFn = FunctionDecl(
            isThrows: needsThrows,
            target: nil,
            name: "__al_doctest_bool_probe",
            genericParams: [],
            params: [],
            returnType: .named(name: "bool", args: []),
            spec: nil,
            body: test.body
        )
        let boolProbeMod = ModuleFile(
            policy: .safe,
            isSeam: false,
            name: parsed.name,
            imports: parsed.imports,
            declarations: [.function(boolProbeFn)]
        )
        guard resolveAndCheck(boolProbeMod, filePath: filePath).checked != nil else { return nil }
        let direct = ModuleFile(
            policy: .safe,
            isSeam: false,
            name: parsed.name,
            imports: parsed.imports,
            declarations: [.testDecl(TestDecl(name: label, isThrows: needsThrows, body: test.body))]
        )
        return resolveAndCheck(direct, filePath: filePath).checked
    }

    private static func checkWrappedSnippet(
        example: AlDocExample,
        parsed: ModuleFile,
        test: TestDecl,
        label: String,
        needsThrows: Bool,
        filePath: String
    ) -> AlDocPreparedExample {
        let wrappedStmts =
            test.body.statements
            + (test.body.trailingExpr.map { [.letBind(name: "_", type: nil, value: $0)] } ?? [])
        let wrappedBody = BlockExpr(statements: wrappedStmts, trailingExpr: .boolLit(true))
        let safetyFn = FunctionDecl(
            isThrows: needsThrows,
            target: nil,
            name: "__al_doctest_safety_probe",
            genericParams: [],
            params: [],
            returnType: .named(name: "bool", args: []),
            spec: nil,
            body: wrappedBody
        )
        let safetyMod = ModuleFile(
            policy: .safe,
            isSeam: false,
            name: parsed.name,
            imports: parsed.imports,
            declarations: [.function(safetyFn)]
        )
        let safetyRes = resolveAndCheck(safetyMod, filePath: filePath)
        guard safetyRes.checked != nil else {
            return failed(example, safetyRes.error ?? "doc example failed safe policy check")
        }
        let wrappedMod = ModuleFile(
            policy: .safe,
            isSeam: false,
            name: parsed.name,
            imports: parsed.imports,
            declarations: [.testDecl(TestDecl(name: label, isThrows: needsThrows, body: wrappedBody))]
        )
        let res = resolveAndCheck(wrappedMod, filePath: filePath)
        guard let checked = res.checked else {
            return failed(example, res.error ?? "doc example check failed")
        }
        return AlDocPreparedExample(example: example, checked: checked, shouldRun: !example.noRun, error: nil)
    }
}
