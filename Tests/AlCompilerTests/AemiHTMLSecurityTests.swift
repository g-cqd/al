import AlCheck
import AlLink
import AlParse
import Foundation
import Testing

@Suite("AemiHTML Security, mXSS, Arena DOM & RT-10-5 Regression Suite")
struct AemiHTMLSecurityTests {
    private static let repoRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    @Test("AemiHTML security & RT-10-5 parity: srcset, <body> hijack, <script/>, /\\evil, overflow, mXSS")
    func testAemiHTMLSecurityAndRT105Regressions() throws {
        let virtualPath = Self.repoRoot.appendingPathComponent("probe_aemi_html_security.al").path
        let parsed = try Parser.parse(AemiHTMLSecurityProbeSource.htmlSecuritySource)
        let resolved = ModuleLoader.resolve(parsed, filePath: virtualPath)
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "probe_aemi_html_security diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1)
        #expect(outcomes[0].passed, "AemiHTML security & RT-10-5 probe failed")
    }
}

private enum AemiHTMLSecurityProbeSource {
    static let htmlSecuritySource: String = #"""
        mod probe.aemi_html_security

        use al.std.text.markup.document
        use al.std.text.markup.escape
        use al.std.text.markup.extract
        use al.std.text.markup.html_rules
        use al.std.text.markup.parser
        use al.std.text.markup.sanitize
        use al.std.text.markup.tape
        use al.std.text.markup.tree

        suite "AemiHTML HTMLSecurityTests, URL smuggling & RT-10-5 regressions" {
            test "blocks entity javascript:, srcset, <body> hijack, <script/>, /\\evil, forged nodes & overflow" {
                // 1. Entity-decoded javascript: + protocol-relative //evil.com + data:text/html vs safe data:image
                let pEntity: Str = "<a href=\"&#106;avascript:alert(1)\">e1</a><a href=\"//evil.com/x\">e2</a>"
                let pData: Str = "<img src=\"data:text/html,<script>1</script>\"><img src=\"data:image/png;base64,AA\" alt=\"ok\">"
                let cEntity: MarkupBuffer = HTMLSanitizer.sanitize(pEntity)
                let cDataOff: MarkupBuffer = HTMLSanitizer.sanitize(pData, allowDataImages: false)
                let cDataOn: MarkupBuffer = HTMLSanitizer.sanitize(pData, allowDataImages: true)
                defer {
                    cDataOn.release()
                    cDataOff.release()
                    cEntity.release()
                }
                let urlOK: bool = !cEntity.containsLower("javascript:")
                    && !cEntity.containsLower("evil.com")
                    && !cDataOff.containsLower("data:")
                    && !cDataOn.containsLower("text/html")
                    && cDataOn.containsLower("data:image/png;")

                // 2. Forged MarkupNodeID & forged TapeSlot in 100% safe code never trap or OOB read
                let doc: MarkupDocument = do {
                    try MarkupParser.parseString("<div><p>hi</p></div>", options: MarkupOptions.html())
                } catch _ { return false }
                defer { doc.release() }
                let tree: MarkupTree = MarkupTree.build(from: doc)
                defer { tree.release() }
                let forgedSlot: u64 = TapeSlot.packRange(tag: MarkupTag.text(), offset: 0x7FFF_FFFF, length: 64, inScratch: false)
                let safeOK: bool = doc.rangeSafeLength(forgedSlot) == 0
                    && doc.rangeByte(forgedSlot, at: 0) == 0
                    && !doc.rangeHasPrefixLower(forgedSlot, "on")
                    && tree.kind(999_999) == 0
                    && tree.parent(999_999) == MarkupNodeID.none
                    && tree.nextPreorder(after: 999_999, within: 0) == MarkupNodeID.none

                // 3. Raw-text <script> containing '<' and '<!--' does not break HTML parser and is stripped cleanly
                let rawScript: Str = "<script>if (a < b && c <!-- d) { alert(1); }</script><p>visible</p>"
                let cRaw: MarkupBuffer = HTMLSanitizer.sanitize(rawScript)
                defer { cRaw.release() }
                let rawOK: bool = !cRaw.containsLower("alert") && cRaw.containsLower("<p>visible</p>")

                // 4. All-`<!--` worst-case 2.25x expansion in HTMLScriptEscape does not truncate
                let lots: Str = "<!--<!--<!--<!--<!--<!--<!--<!--<!--<!--"
                let esc: MarkupBuffer = HTMLScriptEscape.escapeScript(lots)
                defer { esc.release() }
                let escOK: bool = !esc.containsLower("<!--") && esc.byteCount() == 90

                // 5. RT-10-5 CRITICAL-1 & RT-10-6 HIGH-1: srcset URL sanitization (incl. &#127; DEL & C0 controls)
                let s1: MarkupBuffer = HTMLSanitizer.sanitize("<img srcset=\"javascript:alert(1) 1x, //evil.com/x.png 2x\">")
                let s2: MarkupBuffer = HTMLSanitizer.sanitize("<picture><source srcset=\"javascript:alert(1) 1x\"></picture>")
                let s3: MarkupBuffer = HTMLSanitizer.sanitize("<img srcset=\"https://ok.io/a.png 1x, https://ok.io/b.png 2x\">")
                let s4: MarkupBuffer = HTMLSanitizer.sanitize("<img srcset=\"java&#127;script:alert(1) 1x\">")
                let s5: MarkupBuffer = HTMLSanitizer.sanitize("<img srcset=\"java&#11;script:alert(1) 1x\">")
                defer {
                    s5.release()
                    s4.release()
                    s3.release()
                    s2.release()
                    s1.release()
                }
                let rtC1: bool = !s1.containsLower("javascript:") && !s1.containsLower("evil.com")
                    && !s2.containsLower("javascript:") && s3.containsLower("https://ok.io/b.png")
                    && !s4.containsLower("script:alert") && !s5.containsLower("script:alert")

                // 6. RT-10-5 CRITICAL-2: <body> hijack inside <template>, <noscript>, and <svg><desc>
                let b1: MarkupBuffer = HTMLSanitizer.sanitize("<p>Safe</p><template><body><a href=\"https://evil.com\">HIJACK</a></body></template>")
                let b2: MarkupBuffer = HTMLSanitizer.sanitize("<p>Safe</p><noscript><body><a href=\"https://evil.com\">PWN</a></body></noscript>")
                let b3: MarkupBuffer = HTMLSanitizer.sanitize("<p>Keep</p><svg><desc><body><p>SMUGGLED_SVG_BODY</p></body></desc></svg>")
                defer {
                    b3.release()
                    b2.release()
                    b1.release()
                }
                let rtC2: bool = b1.containsLower("<p>safe</p>") && !b1.containsLower("hijack")
                    && b2.containsLower("<p>safe</p>") && !b2.containsLower("pwn")
                    && b3.containsLower("<p>keep</p>") && !b3.containsLower("smuggled_svg_body")

                // 7. RT-10-5 CRITICAL-3 & MEDIUM-1: HTML5 self-closing slash on <script/>, <iframe/>, <noscript/>
                let sc1: MarkupBuffer = HTMLSanitizer.sanitize("<script/><img src=\"https://evil.com/leak\"><b>ESCAPED_SCRIPT</b></script><p>ok</p>")
                let sc2: MarkupBuffer = HTMLSanitizer.sanitize("<iframe/><b>ESCAPED_IFRAME</b></iframe><p>ok</p>")
                defer {
                    sc2.release()
                    sc1.release()
                }
                let rtC3: bool = !sc1.containsLower("escaped_script") && !sc1.containsLower("evil.com")
                    && sc1.containsLower("<p>ok</p>")
                    && !sc2.containsLower("escaped_iframe") && sc2.containsLower("<p>ok</p>")

                // 8. RT-10-5 HIGH-1: backslash protocol-relative URLs /\evil.com and \\evil.com blocked
                let bs1: MarkupBuffer = HTMLSanitizer.sanitize("<a href=\"/\\evil.com\">a</a><a href=\"\\\\evil.com\">b</a>")
                defer { bs1.release() }
                let rtH1: bool = !bs1.containsLower("evil.com")

                // 9. RT-10-5 HIGH-2: MarkupBuffer sets didOverflow() & fails closed on truncation
                let tiny: MarkupBuffer = MarkupBuffer.create(capacity: 64)
                for _ in 0..80 { tiny.pushByte(65) }
                let rtH2: bool = tiny.didOverflow()

                // 10. RT-10-8 HIGH-1 & MEDIUM-1: root-level HTML fragment text + block-exit newlines
                let f1: MarkupBuffer = HTMLExtractor.extractText("<p>Hello</p>World")
                let f2: MarkupBuffer = HTMLExtractor.extractText("<body><p>Hello</p>World</body>")
                let f3: MarkupBuffer = HTMLSanitizer.sanitize("Hello <b>world</b>!")
                let f4: MarkupBuffer = HTMLSanitizer.sanitize("<p>Hello</p>World")
                let rt108: bool = f1.containsLower("hello\nworld")
                    && f2.containsLower("hello\nworld") && !f2.containsLower("helloworld")
                    && f3.containsLower("hello <b>world</b>!")
                    && f4.containsLower("<p>hello</p>world")

                urlOK && safeOK && rawOK && escOK && rtC1 && rtC2 && rtC3 && rtH1 && rtH2 && rt108
            }
        }
        """#
}
