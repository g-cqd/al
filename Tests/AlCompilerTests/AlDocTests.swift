internal import AlDoc
internal import Foundation
internal import Testing

@Suite("AlDoc Format Parser, Definition/Reference Graph & JSON Export for Esperluette")
struct AlDocTests {
    @Test("AlDocCommentParser extracts summary, Markdown discussion, @param, @returns, @throws, @see & hover Markdown")
    func docCommentParserDirectivesAndHover() {
        let raw = """
            Compiles a compute shader into a [[MetalPipeline]].

            ### Example
            ```al
            let p: MetalPipeline = try dev.compile_pipeline(source: src, entry: "main")
            ```

            @param source MSL shader source string.
            @param entry Entry point kernel function name.
            @returns Linear [[MetalPipeline]] handle.
            @throws MetalError `shader_compile_failed` when MSL fails to compile.
            @effects io<GpuCap>
            @note Always release with `defer { p.release() }`.
            @see MetalEncoder, MetalBuffer
            """
        let doc = AlDocCommentParser.parse(raw)
        #expect(doc.summary == "Compiles a compute shader into a [[MetalPipeline]].")
        #expect(doc.discussion.contains("### Example"))
        #expect(doc.params.count == 2)
        #expect(doc.params[0] == .init(name: "source", description: "MSL shader source string."))
        #expect(doc.returns == "Linear [[MetalPipeline]] handle.")
        #expect(
            doc.throwsList == [
                .init(typeName: "MetalError", description: "`shader_compile_failed` when MSL fails to compile.")
            ]
        )
        #expect(doc.effects == ["io<GpuCap>"])
        #expect(doc.notes.count == 1)
        #expect(doc.seeAlso == ["MetalEncoder", "MetalBuffer"])

        let hover = doc.toHoverMarkdown()
        #expect(hover.contains("**Parameters**"))
        #expect(hover.contains("**Returns:**"))
        #expect(hover.contains("**Throws**"))
        #expect(hover.contains("**See also:**"))
    }

    @Test("AlDocIndexer indexes stdlib definitions, cross-file references & encodes deterministic JSON for Esperluette")
    func stdlibDocIndexAndJSONExport() throws {
        let stdlibDir = TestSupport.repoRoot.appendingPathComponent("stdlib").path
        let graph = AlDocIndexer.index(rootPath: stdlibDir, title: "al Standard Library API")
        #expect(graph.modules.count >= 28)
        #expect(graph.totalSymbols >= 100)
        #expect(graph.provenSymbols > 0)

        // Verify zero raw Swift AST dumps (`named(`, `TypeExpr`) and zero colliding line numbers across all 28 modules!
        for mod in graph.modules {
            var seenLines: Set<Int> = []
            for sym in mod.symbols {
                #expect(
                    !sym.signature.contains("named("),
                    "raw TypeExpr dump in \(sym.qualifiedName): \(sym.signature)"
                )
                #expect(
                    !sym.signature.contains("TypeExpr"),
                    "raw TypeExpr dump in \(sym.qualifiedName): \(sym.signature)"
                )
                #expect(
                    seenLines.insert(sym.line).inserted,
                    "colliding line \(mod.relativeFile):\(sym.line) on \(sym.qualifiedName)"
                )
            }
        }

        // Cross-file reference check: `MetalDevice` defined in gpu/device.al is referenced in gpu/metal.al!
        let deviceMod = graph.modules.first { $0.name == "al.std.gpu.device" }
        let metalDeviceSym = deviceMod?.symbols.first { $0.qualifiedName == "MetalDevice" }
        #expect(metalDeviceSym != nil)
        #expect(metalDeviceSym?.references.contains { $0.fromFile.hasSuffix("gpu/metal.al") } == true)
        #expect(deviceMod?.symbols.first { $0.qualifiedName == "MetalError" }?.members.count == 6)

        // Symbol lookup resolves both qualified & top-level names for [[Symbol]] cross-links.
        #expect(graph.symbolLookup["MetalDevice"]?.moduleSlug == "al-std-gpu-device")
        #expect(graph.symbolLookup["MetalDevice.compilePipeline"]?.anchor == "metaldevice-compilepipeline")

        // Round-trip JSON encoding for Esperluette consumption.
        let json = try graph.encodeJSON(pretty: false)
        let decoded = try JSONDecoder().decode(AlDocGraph.self, from: Data(json.utf8))
        #expect(decoded == graph)
    }

    @Test("AlDocCommentParser handles empty input, fenced @-directives, @warning/@requires/@ensures, and unknown tags")
    func docCommentEdgeCasesAndFences() {
        let empty = AlDocCommentParser.parse("")
        #expect(empty.isEmpty)
        #expect(empty.toHoverMarkdown().isEmpty)

        let raw = """
            First summary line
            second summary line.

            ```al
            @param not_a_directive inside fence
            @throws NotAnError
            ```

            @param `x`: The x coordinate.
            @return The normalized length.
            @throws JustDescription
            @requires x >= 0
            @ensures result >= 0
            @warning Overflow wraps when unchecked.
            @see [[Vec2]], `Point`
            @customtag kept in prose
            """
        let doc = AlDocCommentParser.parse(raw)
        #expect(doc.summary == "First summary line second summary line.")
        #expect(doc.discussion.contains("@param not_a_directive inside fence"))
        #expect(doc.discussion.contains("@customtag kept in prose"))
        #expect(doc.params == [.init(name: "x", description: "The x coordinate.")])
        #expect(doc.returns == "The normalized length.")
        #expect(doc.throwsList == [.init(typeName: "JustDescription", description: "")])
        #expect(doc.requires == ["x >= 0"])
        #expect(doc.ensures == ["result >= 0"])
        #expect(doc.warnings == ["Overflow wraps when unchecked."])
        #expect(doc.seeAlso == ["Vec2", "Point"])
        let hover = doc.toHoverMarkdown()
        #expect(hover.contains("> **Warning:** Overflow wraps when unchecked."))
        #expect(hover.contains("`Vec2`, `Point`"))
    }

    @Test(
        "AlDocContracts clamps out-of-range line bounds and AlDocIndexer handles malformed/empty directories and special characters"
    )
    func docContractsAndEdgeCaseIndexing() throws {
        // Line clamping boundary cases
        #expect(AlDocContracts.scopeStartIndex(lowerLine: -5, lineCount: 10) == 0)
        #expect(AlDocContracts.scopeStartIndex(lowerLine: 1, lineCount: 10) == 0)
        #expect(AlDocContracts.scopeStartIndex(lowerLine: 5, lineCount: 10) == 4)
        #expect(AlDocContracts.scopeStartIndex(lowerLine: 99, lineCount: 10) == 9)
        #expect(AlDocContracts.scopeEndIndex(upperLine: 0, lineCount: 10) == 0)
        #expect(AlDocContracts.scopeEndIndex(upperLine: 10, lineCount: 10) == 9)
        #expect(AlDocContracts.scopeEndIndex(upperLine: 50, lineCount: 10) == 9)

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-doc-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        // Empty directory produces an empty but valid JSON-encodable graph.
        let emptyGraph = AlDocIndexer.index(rootPath: tmpDir.path, title: "Empty")
        #expect(emptyGraph.modules.isEmpty && emptyGraph.totalSymbols == 0)
        let emptyJSON = try emptyGraph.encodeJSON(pretty: true)
        #expect(emptyJSON.contains("\"rootTitle\""))

        // Directory containing a valid documented module (with quotes/backslashes in docstrings) + an unparseable file.
        let validFile = tmpDir.appendingPathComponent("widget.al")
        try """
        /// Module with "quotes" & \\backslashes\\ in docs.
        proven mod demo.widget

        /// A widget with `escaped` "quotes".
        pub struct Widget {
            /// Width in pixels.
            pub let width: u32

            /// Computes doubled width.
            /// @param scale Multiplier.
            /// @returns Scaled value.
            pub fun scaled(self, scale: u32) -> u32
            spec { requires scale <= 100 && self.width <= 1000 } {
                self.width * scale
            }
        }

        /// Status codes.
        pub enum WidgetState {
            case idle
            case busy(u32)
        }
        """
        .write(to: validFile, atomically: true, encoding: .utf8)

        let brokenFile = tmpDir.appendingPathComponent("broken.al")
        try "this is {{{ not valid al syntax".write(to: brokenFile, atomically: true, encoding: .utf8)

        let graph = AlDocIndexer.index(rootPath: tmpDir.path, title: "Demo \"Docs\"")
        #expect(graph.modules.count == 1)
        let mod = try #require(graph.modules.first)
        #expect(mod.name == "demo.widget")
        #expect(mod.summary.contains("\"quotes\""))
        #expect(graph.symbolLookup["Widget"] != nil)
        #expect(graph.symbolLookup["Widget.scaled"] != nil)
        #expect(graph.symbolLookup["WidgetState"] != nil)

        // Ensure JSON output escapes quotes and backslashes cleanly and round-trips.
        let json = try graph.encodeJSON(pretty: false)
        let roundTrip = try JSONDecoder().decode(AlDocGraph.self, from: Data(json.utf8))
        #expect(roundTrip == graph)
    }

    @Test("AlDocIndexer locates overloaded init(...) declarations on distinct lines and renders init(...) signatures")
    func docIndexerOverloadedInitializers() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-doc-init-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let file = tmpDir.appendingPathComponent("box.al")
        try """
        mod demo.box

        /// A container with multiple overloaded initializers.
        pub struct Box {
            pub let cap: usize

            /// Creates an empty box.
            pub init() {
                Box(cap: 0)
            }

            /// Creates a box with reserved capacity.
            pub init(capacity: usize) {
                Box(cap: capacity)
            }

            /// Creates a box from an unlabeled count.
            init(_ n: usize) {
                Box(cap: n)
            }
        }
        """
        .write(to: file, atomically: true, encoding: .utf8)

        let graph = AlDocIndexer.index(rootPath: tmpDir.path, title: "Box Docs")
        let mod = try #require(graph.modules.first)
        let inits = mod.symbols.filter { $0.kind == "initializer" }
        #expect(inits.count == 3, "expected 3 initializers, got: \(mod.symbols)")
        let lines = Set(inits.map(\.line))
        #expect(lines.count == 3, "overloaded inits must resolve to 3 distinct lines, got \(inits.map(\.line))")
        #expect(inits[0].signature == "pub init()")
        #expect(inits[0].doc.summary == "Creates an empty box.")
        #expect(inits[1].signature == "pub init(capacity: usize)")
        #expect(inits[1].doc.summary == "Creates a box with reserved capacity.")
        #expect(inits[2].signature == "init(_ n: usize)")
        #expect(inits[2].doc.summary == "Creates a box from an unlabeled count.")
    }
}
