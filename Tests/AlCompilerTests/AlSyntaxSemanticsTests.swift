import AlCheck
import AlMutate
import AlParse
import Foundation
import Testing

@Suite("AlSyntax Flat SoA Spans & AlSemantics Dense Side-Tables (Zero IndexStoreDB)")
struct AlSyntaxSemanticsTests {
    @Test("AlSyntaxTable provides zero-copy byte/line/col spans, lossless trivia & inline directives")
    func syntaxTableZeroCopyAndLosslessTrivia() throws {
        let src = """
            proven mod demo.syntax

            // leading doc comment
            pub fun add_twice(_ a: u32, _ b: u32) -> u32
            spec {
                requires a <= 100 && b <= 100
                ensures  result == (a + b) + (a + b)
            } {
                // @al:mutate-accept replace-arithmetic
                let x: u32 = a + b
                let y: u32 = a + b
                x + y
            }
            """
        let mod = try Parser.parse(src)
        let syntax = try #require(mod.syntax)

        #expect(syntax.sourceBytes.count == src.utf8.count)
        #expect(syntax.tokenCount > 20)
        #expect(syntax.nodeCount >= 4)
        // Compact flat SoA footprint (no Red/Green heap tree bloat)
        #expect(syntax.estimatedMemoryBytes < src.utf8.count * 6)

        let fnNode = try #require(syntax.declNodeIDs["add_twice"])
        #expect(fnNode.isValid)
        #expect(syntax.nodeKind(fnNode) == .functionDecl)
        let fnText = syntax.nodeText(fnNode)
        #expect(fnText.contains("fun add_twice") && fnText.contains("x + y"))

        // Duplicate `a + b` expressions in body (skipping spec) have distinct byte offsets & lines!
        let firstPlus = try #require(
            syntax.findTokenSpan(inDecl: "add_twice", matchingText: "+", occurrence: 0, skipSpec: true)
        )
        let secondPlus = try #require(
            syntax.findTokenSpan(inDecl: "add_twice", matchingText: "+", occurrence: 1, skipSpec: true)
        )
        #expect(firstPlus.start < secondPlus.start)
        #expect(syntax.sourceSlice(for: firstPlus) == "+")
        #expect(syntax.sourceSlice(for: secondPlus) == "+")
        #expect(syntax.lineColumn(at: firstPlus.start).line < syntax.lineColumn(at: secondPlus.start).line)

        // Lossless trivia extracts inline directives without trivia AST nodes
        let directives = syntax.inlineDirectives(prefix: "@al:mutate-accept")
        #expect(directives.count == 1)
        #expect(directives[0].text.contains("replace-arithmetic"))
    }

    @Test("SemanticSideTable provides O(1) NodeID type/symbol lookup, reverse call graph & static test narrowing")
    func semanticSideTableLookupAndTestNarrowing() throws {
        let src = """
            safe mod demo.semantics

            pub fun leaf(_ x: u32) -> u32
            spec {
                requires x < 1000
                ensures  result == x + 1
            } {
                x + 1
            }

            pub fun caller(_ x: u32) -> u32
            spec {
                requires x < 1000
                ensures  result == x + 1
            } {
                leaf(x)
            }

            pub fun untouched(_ x: u32) -> u32 { x }

            suite "Semantics" {
                test "exercises caller transitively" {
                    caller(41) == 42
                }
            }
            """
        let mod = try Parser.parse(src)
        let checked = Checker.check(mod)
        #expect(checked.isValid)
        let syntax = try #require(mod.syntax)
        let sem = checked.semantics

        let leafNode = try #require(syntax.declNodeIDs["leaf"])
        #expect(sem.type(of: leafNode) == .u32)
        let leafSym = try #require(sem.symbol(of: leafNode))
        #expect(leafSym.qualifiedName == "leaf" && leafSym.hasSpec && leafSym.hasEnsures)

        // Reverse call-graph & transitive static test narrowing
        #expect(sem.directCallees["caller"]?.contains("leaf") == true)
        #expect(sem.directCallers["leaf"]?.contains("caller") == true)
        #expect(sem.testsExercising(function: "leaf") == ["Semantics :: exercises caller transitively"])
        #expect(sem.testsExercising(function: "untouched").isEmpty)

        // SCIP-style compact per-file snapshot round-trips cleanly in < 4 KB
        let snapData = try sem.encodeSnapshot()
        #expect(snapData.count < 4096)
        let decoded = try SemanticSideTable.decodeSnapshot(snapData)
        #expect(decoded.formatVersion == 1)
        #expect(decoded.symbols.count == sem.symbols.count)
    }

    @Test("AlMutationPlanner respects localDeclStartIndex and never mutates imported stdlib modules")
    func plannerExcludesImportedDecls() throws {
        let polyPath = "stdlib/crypto/poly1305.al"
        let src = try String(contentsOfFile: polyPath, encoding: .utf8)
        let parsed = try Parser.parse(src)
        let resolved = ModuleLoader.resolve(parsed, filePath: polyPath)
        #expect(resolved.localDeclStartIndex > 0, "poly1305.al imports chacha20 & constant_time")

        let plan = AlMutationPlanner.plan(resolvedModule: resolved, filePath: polyPath)
        #expect(!plan.sites.isEmpty)
        for site in plan.sites {
            #expect(
                site.functionName.hasPrefix("Poly1305.") || site.functionName.hasPrefix("ChaCha20Poly1305."),
                "Planner must never mutate imported symbol '\(site.functionName)'"
            )
        }
    }

    @Test("The call graph uses the callee the checker resolved, even for same-named methods, overloads and generics")
    func resolvedCallGraph() throws {
        let src = """
            safe mod demo.calls

            struct Meters {
                let v: u32
                pub fun scaled(self, by k: u32) -> u32 { self.v *% k }
            }
            struct Seconds {
                let v: u32
                pub fun scaled(self, by k: u32) -> u32 { self.v +% k }
            }
            struct Box<T> {
                let v: T
                pub fun get(self) -> T { self.v }
            }
            fun area(w: u32) -> u32 { w }
            fun area(w: u32, h: u32) -> u32 { w *% h }

            pub fun distance(_ m: Meters) -> u32 { m.scaled(by: 2) }
            pub fun boxed() -> u32 {
                let b: Box<u32> = Box<u32>(v: 3)
                b.get() +% area(w: 2, h: 3)
            }

            suite "Calls" {
                test "duration only" {
                    let s: Seconds = Seconds(v: 1)
                    s.scaled(by: 1) == 2
                }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diags: \(checked.diagnostics)")
        let sem = checked.semantics
        #expect(sem.directCallees["distance"] == ["Meters.scaled"])
        #expect(sem.directCallees["boxed"]?.contains("Box.get") == true)
        #expect(sem.directCallees["boxed"]?.contains { $0.hasPrefix("area") } == true)
        #expect(sem.directCallers["Seconds.scaled"] == nil)
        #expect(sem.testsExercising(function: "Seconds.scaled") == ["Calls :: duration only"])
        #expect(sem.testsExercising(function: "Meters.scaled").isEmpty)
    }
}
