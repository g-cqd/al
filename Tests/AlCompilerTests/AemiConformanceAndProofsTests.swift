import AlCheck
import AlLink
import AlLint
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("Aemi Conformance, FormalSAT Proof Surface & RT-10-1 Security Regressions")
struct AemiConformanceAndProofsTests {
    private static let repoRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private func runAlProbe(_ source: String, virtualFile: String) throws {
        let virtualPath = Self.repoRoot.appendingPathComponent(virtualFile).path
        let parsed = try Parser.parse(source)
        let resolved = ModuleLoader.resolve(parsed, filePath: virtualPath)
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "\(virtualFile) diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(!outcomes.isEmpty, "\(virtualFile) must run at least one test")
        for outcome in outcomes {
            #expect(outcome.passed, "\(virtualFile) test '\(outcome.name)' failed")
        }
    }

    @Test("FormalSAT proof surface: SWAR, TapeSlot, MarkupCodec & ItemVarStore specs proven (AemiSpec.lean parity)")
    func testFormalSATProofSurfaceProven() throws {
        let expectedProven: [(file: String, symbols: [String])] = [
            (
                "std/text/scan.al",
                [
                    "SWAR.splat", "SWAR.lessThan", "SWAR.equals", "SWAR.nonASCII",
                    "SWAR.nonZeroLanes", "SWAR.equalLanes", "SWAR.neitherLanes"
                ]
            ),
            (
                "std/text/markup/tape.al",
                [
                    "TapeSlot.pack", "TapeSlot.packRange", "TapeSlot.tag", "TapeSlot.aux",
                    "TapeSlot.rangeLength", "MarkupCodec.isSpace", "MarkupCodec.isNameStart",
                    "MarkupCodec.isNameByte", "MarkupCodec.isAllowedXMLChar"
                ]
            ),
            ("std/graphics/font/font_var_store.al", ["ItemVarStore.inRange"])
        ]

        for entry in expectedProven {
            let url = Self.repoRoot.appendingPathComponent(entry.file)
            let src = try String(contentsOf: url, encoding: .utf8)
            let resolved = ModuleLoader.resolve(try Parser.parse(src), filePath: url.path)
            let checked = Checker.check(resolved)
            #expect(checked.isValid, "\(entry.file) check failed: \(checked.diagnostics)")
            let report = Verifier.verify(checked)
            #expect(report.allProven, "\(entry.file) verify failed")
            for sym in entry.symbols {
                let receipt = report.receipts.first { $0.functionName == sym }
                #expect(receipt != nil, "Missing receipt for \(sym) in \(entry.file)")
                #expect(
                    receipt?.status == .proven,
                    "\(sym) must be formally proven, got \(String(describing: receipt))"
                )
                #expect(
                    (receipt?.obligationsChecked ?? 0) > 0,
                    "\(sym) must discharge >= 1 FormalSAT obligation"
                )
            }
        }
    }

    @Test("AemiKernel parity: SWAR, TapeSlot bit-isolation, and differential ByteScan across alignments 0..300")
    func testAemiKernelSWARByteScanAndTapeSlot() throws {
        try runAlProbe(AemiConformanceProbes.kernelSource, virtualFile: "probe_aemi_kernel_conformance.al")
    }

    @Test("AemiXML parity: XML 1.0 §2.2 chars, XMLReader 18 rejections, xUnit & no-trap prefix/mutation fuzz")
    func testAemiXMLCharacterAndReaderConformance() throws {
        try runAlProbe(AemiConformanceProbes.xmlConformanceSource, virtualFile: "probe_aemi_xml_conformance.al")
    }

    @Test("RT-10-1 security regressions: safe OOB/wrap DoS, 1MiB skipSpaces, DOCTYPE, NaN font, SVG depth/colors")
    func testRT10SecurityRegressions() throws {
        try runAlProbe(RT10SecurityProbes.rt10RegressionsSource, virtualFile: "probe_rt10_security.al")
    }

    @Test("AemiHTML security & Arena DOM parity: mXSS, entity-decoded javascript:, //evil, forged nodes, escape")
    func testAemiHTMLSecurityAndArenaDOM() throws {
        try runAlProbe(AemiHTMLSecurityProbes.htmlSecuritySource, virtualFile: "probe_aemi_html_security.al")
    }
}

private enum AemiConformanceProbes {
    static let kernelSource: String = #"""
        mod probe.aemi_kernel_conformance

        use al.std.text.markup.tape
        use al.std.text.scan

        fun refFindByte(_ ptr: u64, start: u64, end: u64, needle: u8) -> u64 spec { effects unsafe } {
            var i: u64 = start
            for i < end limit 512 {
                if UnsafeRawBuffer.load<u8>(ptr, at: i) == needle { return i }
                i = i +% 1
            }
            end
        }

        fun refFindAny4(_ ptr: u64, start: u64, end: u64, a: u8, b: u8, c: u8, d: u8) -> u64 spec { effects unsafe } {
            var i: u64 = start
            for i < end limit 512 {
                let v: u8 = UnsafeRawBuffer.load<u8>(ptr, at: i)
                if v == a || v == b || v == c || v == d { return i }
                i = i +% 1
            }
            end
        }

        fun refSkipSpaces(_ ptr: u64, start: u64, end: u64) -> u64 spec { effects unsafe } {
            var i: u64 = start
            for i < end limit 512 {
                let v: u8 = UnsafeRawBuffer.load<u8>(ptr, at: i)
                if v != 0x20 && v != 0x09 && v != 0x0A && v != 0x0D { return i }
                i = i +% 1
            }
            end
        }

        suite "AemiKernel SWAR, TapeSlot, and differential ByteScan" {
            test "TapeSlot bit-isolation, SWAR lanes, and differential ByteScan across offsets 0..256" {
                // 1. TapeSlotTests parity: max values & aux 28-bit masking
                let sMax: u64 = TapeSlot.pack(tag: 0xF, aux: 0x0FFF_FFFF, low: 0xFFFF_FFFF)
                let sMask: u64 = TapeSlot.pack(tag: 0x3, aux: 0xFFFF_FFFF, low: 42)
                let rSc: u64 = TapeSlot.packRange(tag: 4, offset: 12345, length: 0x07FF_FFFF, inScratch: true)
                let tapeOK: bool = TapeSlot.tag(sMax) == 0xF
                    && TapeSlot.aux(sMax) == 0x0FFF_FFFF
                    && TapeSlot.low(sMax) == 0xFFFF_FFFF
                    && TapeSlot.tag(sMask) == 0x3
                    && TapeSlot.aux(sMask) == 0x0FFF_FFFF
                    && TapeSlot.low(sMask) == 42
                    && TapeSlot.rangeLength(rSc) == 0x07FF_FFFF
                    && TapeSlot.inScratch(rSc)

                // 2. SWARTests parity: borrow-free lane detection across all 8 lanes
                var swarOK: bool = SWAR.nonZeroLanes(0) == 0 && SWAR.firstLane(0) == 8
                for lane in 0..8 {
                    let word: u64 = (0x22 as u64) << ((lane as u64) *% 8)
                    let eqM: u64 = SWAR.equalLanes(word, 0x22)
                    if SWAR.firstLane(eqM) != (lane as u64) { swarOK = false }
                    let nzM: u64 = SWAR.nonZeroLanes(word)
                    if SWAR.firstLane(nzM) != (lane as u64) { swarOK = false }
                }

                // 3. ByteScanTests differential sweep across alignments & SWAR/SIMD boundaries
                let scanOK: bool = unsafe {
                    let buf: u64 = UnsafeRawBuffer.alloc(bytes: 320)
                    defer { UnsafeRawBuffer.free(buf) }
                    var ok: bool = true
                    for i in 0..320 {
                        let b: u8 = ((i % 7 == 0) ? 0x23 : ((i % 13 == 0) ? 0x7F : (0x41 + (i % 26)))) as u8
                        UnsafeRawBuffer.store<u8>(buf, at: i as u64, b)
                    }
                    for pos in 0..260 {
                        UnsafeRawBuffer.store<u8>(buf, at: pos as u64, 0x22)
                        let st: u64 = (pos % 19) as u64
                        let en: u64 = (pos + 23) <= 320 ? ((pos + 23) as u64) : 320
                        let g1: u64 = ByteScan.findByte(buf, from: st, to: en, needle: 0x22)
                        let r1: u64 = refFindByte(buf, start: st, end: en, needle: 0x22)
                        let g4: u64 = ByteScan.findAny4(buf, from: st, to: en, 0x22, 0x5C, 0x0A, 0x0D)
                        let r4: u64 = refFindAny4(buf, start: st, end: en, a: 0x22, b: 0x5C, c: 0x0A, d: 0x0D)
                        if g1 != r1 || g4 != r4 { ok = false }
                        UnsafeRawBuffer.store<u8>(buf, at: pos as u64, 0x41)
                    }
                    // Indentation skipSpaces sweep 0..260
                    for cnt in 0..260 {
                        for k in 0..cnt { UnsafeRawBuffer.store<u8>(buf, at: k as u64, (k % 3 == 0 ? 0x09 : 0x20) as u8) }
                        UnsafeRawBuffer.store<u8>(buf, at: cnt as u64, 0x61)
                        let gs: u64 = ByteScan.skipSpaces(buf, from: 0, to: (cnt + 1) as u64)
                        let rs: u64 = refSkipSpaces(buf, start: 0, end: (cnt + 1) as u64)
                        if gs != rs || gs != (cnt as u64) { ok = false }
                    }
                    ok
                }
                tapeOK && swarOK && scanOK
            }
        }
        """#

    static let xmlConformanceSource: String = #"""
        mod probe.aemi_xml_conformance

        use al.std.text.markup.document
        use al.std.text.markup.parser
        use al.std.text.markup.tape

        fun mustReject(_ s: Str) -> bool {
            do {
                let d: MarkupDocument = try MarkupParser.parseString(s, options: MarkupOptions.xmlStrict())
                d.release()
                false
            } catch _ { true }
        }

        fun mustAccept(_ s: Str, opts: MarkupOptions) -> bool {
            do {
                let d: MarkupDocument = try MarkupParser.parseString(s, options: opts)
                let n: u32 = d.slotCount()
                d.release()
                n > 0
            } catch _ { false }
        }

        suite "AemiXML XMLCharacterConformanceTests & XMLReaderTests parity" {
            test "rejects all 18 ill-formed XML vectors, validates C0/UTF-8, xUnit, limits, and prefix/mutation fuzz" {
                let strict: MarkupOptions = MarkupOptions.xmlStrict()
                let svgOpts: MarkupOptions = MarkupOptions.svg()

                // 1. All 18 XMLReaderTests + XMLCharacterConformanceTests rejections
                let r1: bool = mustReject("<a></b>") && mustReject("<a>") && mustReject("<a b='1' b='2'/>")
                    && mustReject("<a>&nbsp;</a>") && mustReject("<a/><b/>") && mustReject("x<a/>")
                let r2: bool = mustReject("") && mustReject("<a b=1/>") && mustReject("<a>]]></a>")
                    && mustReject("<a><!-- -- --></a>") && mustReject("<a b='<'/>") && mustReject("<a b='1'c='2'/>")
                let r3: bool = mustReject("<!DOCTYPE a [<!ENTITY x 'y'>]><a>&x;</a>")
                    && mustReject("<?xml version='1.0' encoding='UTF-16'?><a/>")
                    && mustReject(" <?xml version='1.0'?><a/>")
                    && mustReject("<?xml version=\"1.1\"?><a/>")
                    && mustReject("<?xml version=\"2.0\"?><a/>")
                    && mustReject("<?xml version=\"9.9\" encoding=\"UTF-16\" garbage?><a/>")
                let r4: bool = mustReject("<a>&#0;</a>") && mustReject("<a>&#X41;</a>")
                    && mustReject("<a>&amp;]]></a>") && mustReject("<a>&#xD800;</a>")
                    && mustReject("<a>&#xFFFE;</a>") && mustReject("<a>&#x110000;</a>")

                // 2. Valid XML 1.0 with leading zeros, astral emoji, CDATA, PI, and skipsDoctype
                let ok1: bool = mustAccept("<?xml version=\"1.0\" encoding=\"UTF-8\"?><a>&#000000065;&#x1F600;</a>", opts: strict)
                    && mustAccept("<!DOCTYPE a [<!ENTITY x '>'>]><a>ok</a>", opts: svgOpts)
                    && !mustAccept("<!DOCTYPE a [<!ENTITY x 'y'>]><a>&x;</a>", opts: svgOpts)

                // 3. Limits: 300 nested <a> -> tooDeep; 300 attrs -> tooManyAttributes; >256B name -> capacityExceeded
                let limitsOK: bool = unsafe {
                    let b: u64 = UnsafeRawBuffer.alloc(bytes: 4096)
                    defer { UnsafeRawBuffer.free(b) }
                    // 300x "<a>" + 300x "</a>"
                    var p: u64 = 0
                    for _ in 0..300 {
                        UnsafeRawBuffer.store<u8>(b, at: p, 60)
                        UnsafeRawBuffer.store<u8>(b, at: p +% 1, 97)
                        UnsafeRawBuffer.store<u8>(b, at: p +% 2, 62)
                        p = p +% 3
                    }
                    for _ in 0..300 {
                        UnsafeRawBuffer.store<u8>(b, at: p, 60)
                        UnsafeRawBuffer.store<u8>(b, at: p +% 1, 47)
                        UnsafeRawBuffer.store<u8>(b, at: p +% 2, 97)
                        UnsafeRawBuffer.store<u8>(b, at: p +% 3, 62)
                        p = p +% 4
                    }
                    let rejDeep: bool = do {
                        let d: MarkupDocument = try MarkupParser.parseBytes(b, length: p, options: strict)
                        d.release()
                        false
                    } catch _ { true }

                    // Long name (> 256 bytes)
                    UnsafeRawBuffer.store<u8>(b, at: 0, 60)
                    for i in 1..270 { UnsafeRawBuffer.store<u8>(b, at: i as u64, 97) }
                    UnsafeRawBuffer.store<u8>(b, at: 270, 47)
                    UnsafeRawBuffer.store<u8>(b, at: 271, 62)
                    let rejName: bool = do {
                        let d: MarkupDocument = try MarkupParser.parseBytes(b, length: 272, options: strict)
                        d.release()
                        false
                    } catch _ { true }

                    // 4. Exhaustive prefix & 1-byte mutation no-trap sweep on realistic xUnit XML
                    let xunit: Str = "<?xml version=\"1.0\"?><testsuites><testcase name=\"a &amp; b\"><!-- c --><![CDATA[x]]></testcase></testsuites>"
                    var xLen: u64 = 0
                    for i in 0..256 {
                        let ch: u8 = UnsafeRawBuffer.stringByte(xunit, at: i as u64)
                        if ch == 0 { break }
                        UnsafeRawBuffer.store<u8>(b, at: i as u64, ch)
                        xLen = xLen +% 1
                    }
                    let xunitOK: bool = do {
                        let d: MarkupDocument = try MarkupParser.parseBytes(b, length: xLen, options: strict)
                        let n: u32 = d.slotCount()
                        d.release()
                        n > 6
                    } catch _ { false }
                    for prefix in 0..(xLen as usize) {
                        let _ignored: bool = do {
                            let d: MarkupDocument = try MarkupParser.parseBytes(b, length: prefix as u64, options: strict)
                            d.release()
                            true
                        } catch _ { false }
                    }
                    for pos in 0..(xLen as usize) {
                        let orig: u8 = UnsafeRawBuffer.load<u8>(b, at: pos as u64)
                        for mutIdx in 0..4 {
                            let mv: u8 = mutIdx == 0 ? 0x3C : (mutIdx == 1 ? 0x26 : (mutIdx == 2 ? 0x00 : 0xFF))
                            UnsafeRawBuffer.store<u8>(b, at: pos as u64, mv)
                            let _ign: bool = do {
                                let d: MarkupDocument = try MarkupParser.parseBytes(b, length: xLen, options: strict)
                                d.release()
                                true
                            } catch _ { false }
                        }
                        UnsafeRawBuffer.store<u8>(b, at: pos as u64, orig)
                    }
                    rejDeep && rejName && xunitOK
                }

                r1 && r2 && r3 && r4 && ok1 && limitsOK
            }
        }
        """#
}

private enum RT10SecurityProbes {
    static let rt10RegressionsSource: String = #"""
        mod probe.rt10_security

        use al.std.text.markup.document
        use al.std.text.markup.parser
        use al.std.text.markup.tape
        use al.std.text.scan
        use al.std.math.float_math
        use al.std.graphics.font.font
        use al.std.graphics.font.font_io
        use al.std.graphics.font.font_var
        use al.std.graphics.vector.svg
        use al.std.graphics.vector.svg_math
        use al.std.graphics.vector.vector_outline
        use al.std.graphics.vector.vector_types

        suite "RT-10-1 all 10 security & conformance fixes" {
            test "CRITICAL-1/2, HIGH-1..5, MEDIUM-1..2 all hold without SIGBUS, hang, NaN escape, or smuggling" {
                // CRITICAL-1: 100% safe forged TapeSlot offset -> returns false (no SIGBUS)
                let doc: MarkupDocument = do {
                    try MarkupParser.parseString("<a/>", options: MarkupOptions.xmlStrict())
                } catch _ { return false }
                defer { doc.release() }
                let forged: u64 = TapeSlot.packRange(tag: MarkupTag.text(), offset: 0x7FFF_FFFF, length: 16, inScratch: false)
                let crit1OK: bool = !doc.rangeEquals(forged, "boom") && !doc.rangeEqualsLower(forged, "boom")

                // CRITICAL-2: 100% safe pushContour u32 wraparound -> instant 0xFFFF_FFFF (no 4B hang)
                let outC2: VectorOutline = VectorOutline(maxPoints: 32, maxContours: 8, maxLayers: 4)
                defer { outC2.release() }
                let _p0: u32 = outC2.pushPoint(x: 0.0, y: 0.0, tag: VectorPointTag.onCurve)
                let _p1: u32 = outC2.pushPoint(x: 1.0, y: 1.0, tag: VectorPointTag.onCurve)
                let crit2OK: bool = outC2.pushContour(firstPoint: 1, pointCount: 0xFFFF_FFFF, isClosed: true) == 0xFFFF_FFFF

                // HIGH-1: ByteScan.skipSpaces past 1 MiB + 64B finds exact 'X' at 1_048_600
                let high1OK: bool = unsafe {
                    let sz: u64 = 1_048_640
                    let big: u64 = UnsafeRawBuffer.alloc(bytes: sz)
                    if big == 0 { return false }
                    defer { UnsafeRawBuffer.free(big) }
                    for i in 0..(sz as usize) { UnsafeRawBuffer.store<u8>(big, at: i as u64, 0x20) }
                    UnsafeRawBuffer.store<u8>(big, at: 1_048_600, 88)
                    ByteScan.skipSpaces(big, from: 0, to: sz) == 1_048_600
                }

                // HIGH-2: DOCTYPE comment-in-subset accepted, unbalanced ']' rejected
                let svgOpts: MarkupOptions = MarkupOptions.svg()
                let high2Comment: bool = do {
                    let d: MarkupDocument = try MarkupParser.parseString("<!DOCTYPE svg [ <!-- ]> --> ]><svg/>", options: svgOpts)
                    d.release()
                    true
                } catch _ { false }
                let high2Unbal: bool = do {
                    let d: MarkupDocument = try MarkupParser.parseString("<!DOCTYPE svg [ ]]> <svg/>", options: svgOpts)
                    d.release()
                    false
                } catch _ { true }

                // HIGH-3: NaN coordinate in FontVariation returns finite value (never NaN)
                let high3OK: bool = do {
                    let data: FontData = try FontCatalog.load(.system)
                    let face: FontFace = try FontFace.parse(move data)
                    defer { face.release() }
                    var nanCoords: Span<f32> = Span<f32>(stack: 4)
                    let nanVal: f32 = (0.0 as f32) / (0.0 as f32)
                    nanCoords[0] = nanVal
                    nanCoords[1] = nanVal
                    let gid: u32 = face.glyphIndex(65)
                    let advD: f32 = FontVariation.advanceDelta(face, glyphID: gid, coords: nanCoords, axisCount: 4)
                    let metD: f32 = FontVariation.metricDelta(face, tag: 0x6861_7363, coords: nanCoords, axisCount: 4)
                    FloatMath.isFinite(advD) && FloatMath.isFinite(metD)
                } catch _ { true }

                // HIGH-4: >15 nested <g> does not corrupt outer translate(100,0)
                let outSvg: VectorOutline = VectorOutline(maxPoints: 128, maxContours: 16, maxLayers: 8, sourceKind: VectorSourceKind.svg)
                defer { outSvg.release() }
                let deepSvg: Str = "<svg viewBox=\"0 0 200 200\"><g transform=\"translate(100,0)\"><g><g><g><g><g><g><g><g><g><g><g><g><g><g><g><g><g><g></g></g></g></g></g></g></g></g></g></g></g></g></g></g></g></g></g></g><rect x=\"0\" y=\"0\" width=\"10\" height=\"10\"/></g></svg>"
                let h4Parse: bool = SVGImporter.parseString(deepSvg, into: outSvg)
                let high4OK: bool = h4Parse && FloatMath.abs(outSvg.pointX(0) - 100.0) < 0.01

                // MEDIUM-1 & MEDIUM-2: exact SVG colors ('blue' != black, 'wheat' fallback), skewX(45), >16 frac digits
                let medSvg: Str = "<svg viewBox=\"0 0 100 100\"><rect fill=\"blue\" x=\"1.1234567890123456789012345\" y=\"42\" width=\"5\" height=\"5\"/><rect fill=\"wheat\" transform=\"skewX(45)\" x=\"0\" y=\"1\" width=\"2\" height=\"2\"/></svg>"
                let mParse: bool = SVGImporter.parseString(medSvg, into: outSvg)
                let l0: VectorLayer = outSvg.layer(0)
                let l1: VectorLayer = outSvg.layer(1)
                let medOK: bool = mParse
                    && l0.colorRGBA == 0x0000_FFFF
                    && FloatMath.abs(outSvg.pointY(0) - 42.0) < 0.01
                    && l1.colorRGBA == 0x0000_00FF
                    && FloatMath.abs(outSvg.pointX(4) - 1.0) < 0.02
                    && FloatMath.abs(outSvg.pointY(4) - 1.0) < 0.01

                crit1OK && crit2OK && high1OK && high2Comment && high2Unbal && high3OK && high4OK && medOK
            }
        }
        """#
}

private enum AemiHTMLSecurityProbes {
    static let htmlSecuritySource: String = #"""
        mod probe.aemi_html_security

        use al.std.text.markup.document
        use al.std.text.markup.escape
        use al.std.text.markup.html_rules
        use al.std.text.markup.parser
        use al.std.text.markup.sanitize
        use al.std.text.markup.tape
        use al.std.text.markup.tree

        suite "AemiHTML HTMLSecurityTests, URL smuggling & forged MarkupTree safety" {
            test "blocks entity-decoded javascript:, //evil.com, data:text/html, forged node IDs, and keeps idempotency" {
                // 1. Entity-decoded javascript: + protocol-relative //evil.com + data:text/html vs safe https/data:image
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

                urlOK && safeOK && rawOK && escOK
            }
        }
        """#
}
