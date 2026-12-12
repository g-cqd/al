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

        // Cross-file reference check: `MetalDevice` defined in gpu/device.al is referenced in gpu/metal.al!
        let deviceMod = graph.modules.first { $0.name == "al.std.gpu.device" }
        let metalDeviceSym = deviceMod?.symbols.first { $0.qualifiedName == "MetalDevice" }
        #expect(metalDeviceSym != nil)
        #expect(metalDeviceSym?.references.contains { $0.fromFile.hasSuffix("gpu/metal.al") } == true)

        // Symbol lookup resolves both qualified & top-level names for [[Symbol]] cross-links.
        #expect(graph.symbolLookup["MetalDevice"]?.moduleSlug == "al-std-gpu-device")
        #expect(graph.symbolLookup["MetalDevice.compile_pipeline"]?.anchor == "metaldevice-compile_pipeline")

        // Round-trip JSON encoding for Esperluette consumption.
        let json = try graph.encodeJSON(pretty: false)
        let decoded = try JSONDecoder().decode(AlDocGraph.self, from: Data(json.utf8))
        #expect(decoded == graph)
    }
}
