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
        let stdlibDir = TestSupport.repoRoot.appendingPathComponent("std").path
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
        let deviceMod = graph.modules.first { $0.name == "al.std.platform.gpu.device" }
        let metalDeviceSym = deviceMod?.symbols.first { $0.qualifiedName == "MetalDevice" }
        #expect(metalDeviceSym != nil)
        #expect(metalDeviceSym?.references.contains { $0.fromFile.hasSuffix("gpu/metal.al") } == true)
        #expect(deviceMod?.symbols.first { $0.qualifiedName == "MetalError" }?.members.count == 6)

        // Symbol lookup resolves both qualified & top-level names for [[Symbol]] cross-links.
        #expect(graph.symbolLookup["MetalDevice"]?.moduleSlug == "al-std-platform-gpu-device")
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
        let widgetSym = try #require(mod.symbols.first { $0.qualifiedName == "Widget" })
        #expect(widgetSym.members.first?.summary == "Width in pixels.")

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

@Suite("AlDoc Member Comment Extraction (Slice D1)")
struct AlDocMemberTests {
    private static let memberFixtureSource = """
        /// Member doc fixture.
        mod demo.members

        /// Enclosing struct doc must never leak to undocumented fields.
        observable
        pub struct Frame {
            pub fun helper(
                mut height: u32
            ) -> u32 {
                let fakeBrace: Str = "{ not a brace }"
                /* { nested /* } */ comment } */
                /// Local comment must NOT attach to struct field!
                let width: u32 = height
                width
            }

            /// Width in logical points.
            pub let width: u32
            pub var height: u32
        }

        /// Connection phase enum.
        pub enum Phase {
            /// Ready to accept requests.
            case idle
            case closed(code: u32)

            /// Returns numeric code.
            pub fun rawCode(self) -> u32 {
                switch self {
                    /// Switch arm comment must NOT attach to enum case!
                    case .idle { 0 }
                    case .closed(c) { c }
                }
            }
        }

        /// Streaming protocol with overloaded requirements.
        pub protocol Codec {
            /// Encodes a single byte.
            fun encode(self, _ byte: u8) -> u32
            /// Encodes a span of bytes.
            fun encode(self, _ bytes: Span<u8>) -> u32
            fun reset(mut self)
        }

        /// Background counter actor.
        pub actor Counter {
            /// Current count.
            pub var count: u64
            pub let tag: u32
        }

        /// Handshake state machine.
        pub session Handshake {
            /// Moves from start to active.
            state start -> active
            state active -> done
        }
        """

    @Test(
        "Slice D1: AlDoc attaches /// summaries to fields, enum cases, protocol requirements, actor fields & session transitions without scope leakage"
    )
    func docIndexerExtractsMemberSummariesAndIsolatesScopes() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-doc-d1-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        try Self.memberFixtureSource.write(
            to: tmpDir.appendingPathComponent("members.al"),
            atomically: true,
            encoding: .utf8
        )
        let graph = AlDocIndexer.index(rootPath: tmpDir.path, title: "Member Docs")
        let mod = try #require(graph.modules.first)

        let frame = try #require(mod.symbols.first { $0.qualifiedName == "Frame" })
        #expect(frame.doc.summary == "Enclosing struct doc must never leak to undocumented fields.")
        // `observable` injects synthetic `obs_revision`/`obs_dirty_mask` fields; verify user fields match cleanly.
        let userFields = frame.members.filter { !$0.signature.contains("obs_") }
        #expect(userFields.map(\.summary) == ["Width in logical points.", nil])

        let phase = try #require(mod.symbols.first { $0.qualifiedName == "Phase" })
        #expect(phase.members.map(\.summary) == ["Ready to accept requests.", nil])

        let codec = try #require(mod.symbols.first { $0.qualifiedName == "Codec" })
        #expect(codec.members.map(\.summary) == ["Encodes a single byte.", "Encodes a span of bytes.", nil])

        let counter = try #require(mod.symbols.first { $0.qualifiedName == "Counter" })
        #expect(counter.members.map(\.summary) == ["Current count.", nil])

        let handshake = try #require(mod.symbols.first { $0.qualifiedName == "Handshake" })
        #expect(handshake.members.map(\.summary) == ["Moves from start to active.", nil])
    }

    @Test("AlDoc indexes member symbol targets (Enum.case, Struct.field) and AlDocAuditor flags broken wiki/@see links")
    func docIndexerMemberLookupAndBrokenLinkAudit() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-doc-links-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        try """
        mod demo.links

        /// Error enum with documented cases.
        pub enum ParseError {
            /// Unexpected end of input.
            case unexpectedEOF
        }

        /// Parses input, throwing [[ParseError.unexpectedEOF]] on truncation.
        ///
        /// Code spans like `[[notALink]]` and fenced blocks are ignored:
        /// ```al
        /// let ok: bool = true // [[alsoIgnored]]
        /// ok
        /// ```
        ///
        /// @throws ParseError [[ParseError.unexpectedEOF]] when empty.
        /// @see ParseError
        pub fun parseValid() -> bool { true }

        /// References [[MissingType.nope]] and broken see-also.
        ///
        /// @see DoesNotExist
        pub fun parseBroken() -> bool { false }
        """
        .write(to: tmpDir.appendingPathComponent("links.al"), atomically: true, encoding: .utf8)

        let graph = AlDocIndexer.index(rootPath: tmpDir.path, title: "Link Docs")
        #expect(graph.symbolLookup["ParseError.unexpectedEOF"] != nil)

        let broken = AlDocAuditor.findBrokenLinks(in: graph)
        #expect(broken.count == 2, "Expected exactly 2 broken links, got: \(broken)")
        #expect(broken.contains { $0.message.contains("MissingType.nope") })
        #expect(broken.contains { $0.message.contains("DoesNotExist") })
    }

    @Test("AlDocIndexer renders the 'sendable' marker on function-typed parameters")
    func docIndexerRendersSendableParameters() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-doc-sendable-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        try """
        mod demo.runner

        /// Runs `work` on other tasks.
        pub fun runs(_ work: sendable () -> void) { }

        /// Runs `work` here.
        pub fun runsHere(_ work: () -> void) { }
        """
        .write(to: tmpDir.appendingPathComponent("runner.al"), atomically: true, encoding: .utf8)

        let graph = AlDocIndexer.index(rootPath: tmpDir.path, title: "Runner Docs")
        let symbols = try #require(graph.modules.first).symbols
        #expect(symbols.first { $0.name == "runs" }?.signature.contains("work: sendable ") == true, "\(symbols)")
        #expect(symbols.first { $0.name == "runsHere" }?.signature.contains("sendable") == false, "\(symbols)")
    }
}
