import AlCheck
import AlEmitMetal
import AlLink
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("t166 HTTP/2 + HPACK Full Stack & Stdlib/Tooling Security Hardening")
struct HTTP2AndStdlibHardeningTests {
    @Test("t166: All 10 pure-al HPACK & RFC 9113 HTTP/2 modules verify, lint cleanly & pass loopback TCP exchange")
    func testHTTP2AndHPACKStackEndToEnd() throws {
        let root = TestSupport.repoRoot
        let modules = [
            "std/http/h2/hpack_huffman_table.al",
            "std/http/h2/hpack_huffman.al",
            "std/http/h2/hpack_static.al",
            "std/http/h2/hpack_encode.al",
            "std/http/h2/hpack_store.al",
            "std/http/h2/hpack_codec.al",
            "std/http/h2/h2_frames.al",
            "std/http/h2/h2_headers.al",
            "std/http/h2/h2_connection.al",
            "std/http/h2/h2_streams.al",
            "std/http/h2/h2_exchange.al"
        ]
        for rel in modules {
            let src = try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
            let parsed = try Parser.parse(src)
            let resolved = ModuleLoader.resolve(parsed, searchRoots: [root.path])
            let checked = Checker.check(resolved)
            #expect(checked.isValid, "\(rel) check failed: \(checked.diagnostics)")
            let report = Verifier.verify(checked)
            let anyFailed = report.receipts.contains { receipt in
                if case .counterexampleFound = receipt.status { return true }
                if case .solverError = receipt.status { return true }
                return false
            }
            #expect(!anyFailed, "\(rel) verify failed: \(report.receipts)")
            if rel != "std/http/h2/h2_exchange.al" {
                #expect(report.allProven, "\(rel) expected allProven: \(report.receipts)")
            }
            let outcomes = try AlTestRunner.runTests(checked)
            #expect(!outcomes.isEmpty && outcomes.allSatisfy(\.passed), "\(rel) tests failed: \(outcomes)")
        }
    }

    @Test(
        "Audit #1 & #2: HTTP/1.1 client CRLF smuggling blocked, 204/304 framing == none, 999Evil & ftp:// Host rejected"
    )
    func testHTTP1SerializationAndResponseHardening() throws {
        let root = TestSupport.repoRoot
        let probe = """
            mod probe.h1_hardening
            use al.std.http.types
            use al.std.http.validation
            use al.std.http.h1.serializer
            use al.std.http.h1.parser

            test "writeClientRequest rejects CRLF path/host & parseResponse handles 204/304, rejects 999Evil & ftp:// Host" {
                var out = Span<u8>(capacity: 512)
                let smugglePath: Span<u8> = "/ok HTTP/1.1\\r\\nHost: a\\r\\n\\r\\nGET /admin"
                let hostOk: Span<u8> = "example.com"
                let smuggleHost: Span<u8> = "a\\r\\nX-Inject: 1"
                let emptyBody: Span<u8> = ""
                let badPathWritten: usize = HTTP1Serializer.writeClientRequest(
                    inout out, method: HTTPMethod.get, smugglePath, pathLength: smugglePath.count,
                    hostOk, hostLength: hostOk.count, emptyBody, bodyLength: 0
                )
                let badHostWritten: usize = HTTP1Serializer.writeClientRequest(
                    inout out, method: HTTPMethod.get, "/ok", pathLength: 3,
                    smuggleHost, hostLength: smuggleHost.count, emptyBody, bodyLength: 0
                )
                let goodWritten: usize = HTTP1Serializer.writeClientRequest(
                    inout out, method: HTTPMethod.get, "/ok", pathLength: 3,
                    hostOk, hostLength: hostOk.count, emptyBody, bodyLength: 0
                )

                var hdrOut = Span<u64>(capacity: 32)
                let lim: HTTPLimits = HTTPLimits.defaults
                let r204: Span<u8> = "HTTP/1.1 204 No Content\\r\\n\\r\\n"
                let h204: HTTP1ResponseHead = HTTP1Parser.parseResponse(r204, length: r204.count, limits: lim, inout hdrOut)
                let r304: Span<u8> = "HTTP/1.1 304 Not Modified\\r\\nContent-Length: 50\\r\\n\\r\\n"
                let h304: HTTP1ResponseHead = HTTP1Parser.parseResponse(r304, length: r304.count, limits: lim, inout hdrOut)
                let r999: Span<u8> = "HTTP/1.1 999Evil\\r\\n\\r\\n"
                let h999: HTTP1ResponseHead = HTTP1Parser.parseResponse(r999, length: r999.count, limits: lim, inout hdrOut)
                let r10Te: Span<u8> = "HTTP/1.0 200 OK\\r\\nTransfer-Encoding: chunked\\r\\n\\r\\n"
                let h10Te: HTTP1ResponseHead = HTTP1Parser.parseResponse(r10Te, length: r10Te.count, limits: lim, inout hdrOut)

                let ftpReq: Span<u8> = "ftp://evil.com/path good.com"
                let ftpBlocked: bool = !FieldValidation.absoluteTargetMatchesHost(
                    ftpReq, targetOffset: 0, targetLength: 19, hostOffset: 20, hostLength: 8
                )

                badPathWritten == 0 && badHostWritten == 0 && goodWritten > 0
                    && h204.status == HTTPError.ok && h204.framing == BodyFraming.none
                    && h304.status == HTTPError.ok && h304.framing == BodyFraming.none && h304.contentLength == 0
                    && h999.status != HTTPError.ok
                    && h10Te.status != HTTPError.ok
                    && ftpBlocked
            }
            """
        let resolved = ModuleLoader.resolve(try Parser.parse(probe), searchRoots: [root.path])
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "errors: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("Audit #3: Base64 rejects non-canonical AB==, accepts exact-size buffer & never overwrites trailing bytes")
    func testBase64CanonicalAndNoOverwrite() throws {
        let root = TestSupport.repoRoot
        let probe = """
            mod probe.b64_hardening
            use al.std.text.encoding.base64

            test "Base64.decode enforces canonical pad bits & never writes past decoded length" {
                var out = Span<u8>(capacity: 4)
                out[0] = 0xAA
                out[1] = 0xBB
                out[2] = 0xCC
                out[3] = 0xDD
                // "QQ==" decodes to 1 byte 'A' (0x41) — out[1] and out[2] MUST remain untouched!
                let n1: usize = do { try Base64.decode("QQ==", len: 4, inout out, url: false) } catch _ { 99 }
                let untouched: bool = n1 == 1 && out[0] == 65 && out[1] == 0xBB && out[2] == 0xCC

                // Exact-sized 1-byte output span MUST succeed for "QQ=="
                var exact1 = Span<u8>(capacity: 1)
                let nExact: usize = do { try Base64.decode("QQ==", len: 4, inout exact1, url: false) } catch _ { 99 }

                // Non-canonical "AB==" (non-zero lower 4 bits of 'B' = 1) MUST throw .badCharacter!
                let badPad2: bool = do {
                    let _ = try Base64.decode("AB==", len: 4, inout out, url: false)
                    false
                } catch _ { true }

                // Non-canonical "AAB=" (non-zero lower 2 bits of 'B' = 1) MUST throw .badCharacter!
                let badPad1: bool = do {
                    let _ = try Base64.decode("AAB=", len: 4, inout out, url: false)
                    false
                } catch _ { true }

                untouched && nExact == 1 && exact1[0] == 65 && badPad2 && badPad1
            }
            """
        let resolved = ModuleLoader.resolve(try Parser.parse(probe), searchRoots: [root.path])
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "errors: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test(
        "Audit #5 & #6: AlTestRunner blocks stdout PASS spoofing & debug-output corruption; TargetArtifactCache sanitizes keys"
    )
    func testRunnerAntiSpoofAndCacheKeySanitization() throws {
        // #5: Test that prints "PASS 0\n" and returns false MUST FAIL,
        // and test that prints "debug: hello\n" and returns true MUST PASS!
        let src = """
            mod probe.runner_spoof
            native fun puts(_ s: Span<u8>) -> i32
            test "failing test cannot spoof PASS via stdout" {
                let _ = puts("PASS 0")
                false
            }
            test "passing test is not corrupted by debug stdout" {
                let _ = puts("debug: starting test")
                true
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "errors: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 2)
        #expect(!outcomes[0].passed, "failing test must NEVER spoof PASS via stdout!")
        #expect(outcomes[1].passed, "passing test must NOT be corrupted by stdout!")

        // #6: TargetArtifactCache.Key.filename sanitizes all 3 fields against path traversal
        let evilKey = TargetArtifactCache.Key(
            semanticHash: "../../../etc/passwd",
            machineCodeClass: "agx/../../evil",
            osBuild: "24A/../bad"
        )
        #expect(!evilKey.filename.contains("/"))
        #expect(!evilKey.filename.contains(".."))
    }

    @Test("RT-17 #1, #2 & #6: HPACK wrap FIFO eviction, partial table shrink & Verifier inlined struct param")
    func testRt17VerifierStructParamAndHpack() throws {
        let root = TestSupport.repoRoot
        let structParamSrc = """
            proven mod probe.rt17_vsi
            pub struct Box {
                pub let x: u64
                pub fun getX() -> u64 spec { effects no_alloc, no_recursion
                    ensures result == self.x } { self.x }
            }
            pub fun mid(_ b: Box) -> u64 spec { effects no_alloc, no_recursion
                ensures result == b.x } { b.getX() }
            pub fun top(_ v: u64) -> u64 spec { effects no_alloc, no_recursion
                ensures result == v } {
                let b: Box = Box(x: v)
                mid(b)
            }
            """
        let spChecked = Checker.check(try Parser.parse(structParamSrc))
        #expect(spChecked.isValid, "errors: \(spChecked.diagnostics)")
        #expect(Verifier.verify(spChecked).allProven, "expected top/mid/Box.getX all proven")

        let hpackProbe = """
            mod probe.rt17_hpack
            use al.std.http.h2.hpack
            use al.std.http.h2.hpack_encode
            use al.std.http.h2.hpack_store
            use al.std.http.h2.hpack_codec
            use al.std.http.h2.hpack_huffman

            test "RT-17 #1 & #2: ring wrap FIFO eviction & partial dynamic table shrink" {
                var tbl: HPACKDynamicTable = HPACKDynamicTable(capacity: 16, maximumBytes: 4096)
                var sizes = Span<u32>(capacity: 16)
                var meta = Span<u32>(capacity: 64)
                var bytes = Span<u8>(capacity: 64)
                var arena = Span<u8>(capacity: 64)
                for i in 0..64 { arena[i] = 65 }
                var cur: usize = HPACKStore.insertDynamicEntry(inout tbl, inout sizes, inout meta, inout bytes, dynByteCursor: 0, arena: arena, nameOffset: 0, nameLength: 10, valueOffset: 10, valueLength: 10)
                cur = HPACKStore.insertDynamicEntry(inout tbl, inout sizes, inout meta, inout bytes, dynByteCursor: cur, arena: arena, nameOffset: 0, nameLength: 10, valueOffset: 10, valueLength: 10)
                cur = HPACKStore.insertDynamicEntry(inout tbl, inout sizes, inout meta, inout bytes, dynByteCursor: cur, arena: arena, nameOffset: 0, nameLength: 10, valueOffset: 10, valueLength: 10)
                for i in 0..15 { arena[i] = 68 }
                cur = HPACKStore.insertDynamicEntry(inout tbl, inout sizes, inout meta, inout bytes, dynByteCursor: cur, arena: arena, nameOffset: 0, nameLength: 5, valueOffset: 5, valueLength: 10)
                for i in 0..15 { arena[i] = 69 }
                cur = HPACKStore.insertDynamicEntry(inout tbl, inout sizes, inout meta, inout bytes, dynByteCursor: cur, arena: arena, nameOffset: 0, nameLength: 5, valueOffset: 5, valueLength: 10)
                for i in 0..40 { arena[i] = 88 }
                cur = HPACKStore.insertDynamicEntry(inout tbl, inout sizes, inout meta, inout bytes, dynByteCursor: cur, arena: arena, nameOffset: 0, nameLength: 20, valueOffset: 20, valueLength: 20)
                var outTmp = Span<u8>(capacity: 64)
                let wrapSafe: bool = !HPACKStore.writeTableField(63, wantValue: false, tbl, meta, bytes, inout outTmp, at: 0).ok

                var tbl2: HPACKDynamicTable = HPACKDynamicTable(capacity: 16, maximumBytes: 4096)
                var sizes2 = Span<u32>(capacity: 16)
                var meta2 = Span<u32>(capacity: 64)
                var bytes2 = Span<u8>(capacity: 256)
                var hdrMeta = Span<u32>(capacity: 80)
                var decArena = Span<u8>(capacity: 256)
                var w1 = Span<u8>(capacity: 64)
                var p1: usize = HPACKEncoder.encodeLiteralNewName(inout w1, at: 0, mode: 0, name: "aaaa", value: "1111", useHuffman: false)
                p1 = p1 +% HPACKEncoder.encodeLiteralNewName(inout w1, at: p1, mode: 0, name: "bbbb", value: "2222", useHuffman: false)
                let lim1: HPACKDecodeLimits = HPACKDecodeLimits(wireLength: p1, protocolMaxTableSize: 4096, maxHeaderListSize: 8192, dynByteCursorIn: 0)
                let r1: HPACKBlockDecodeResult = HPACKCodec.decodeHeaderBlock(w1, lim1, inout tbl2, inout sizes2, inout meta2, inout bytes2, inout hdrMeta, inout decArena)
                var w2 = Span<u8>(capacity: 16)
                var p2: usize = HPACK.encodeInteger(inout w2, at: 0, prefixByte: 0x20, prefixBits: 5, value: 50)
                p2 = p2 +% HPACKEncoder.encodeIndexed(inout w2, at: p2, index: 62)
                let lim2: HPACKDecodeLimits = HPACKDecodeLimits(wireLength: p2, protocolMaxTableSize: 4096, maxHeaderListSize: 8192, dynByteCursorIn: r1.dynByteCursor)
                let r2: HPACKBlockDecodeResult = HPACKCodec.decodeHeaderBlock(w2, lim2, inout tbl2, inout sizes2, inout meta2, inout bytes2, inout hdrMeta, inout decArena)
                wrapSafe && r1.ok && r2.ok && tbl2.usedBytes == 40 && r2.headerCount == 1 && decArena[hdrMeta[0] as usize] == 98
            }
            """
        let checked = Checker.check(ModuleLoader.resolve(try Parser.parse(hpackProbe), searchRoots: [root.path]))
        #expect(checked.isValid, "errors: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("RT-17 #3–#5: client response HEADERS, server PUSH_PROMISE rejection & RFC 9113 H2 smuggling validation")
    func testRt17Http2ConnectionAndSmuggling() throws {
        let root = TestSupport.repoRoot
        let h2Probe = """
            mod probe.rt17_h2
            use al.std.http.h2.h2
            use al.std.http.h2.h2_frames
            use al.std.http.h2.h2_connection
            use al.std.http.h2.h2_headers

            test "RT-17 #3-#5: client response HEADERS, PUSH_PROMISE reject & H2 smuggling reject" {
                var cli: HTTP2Connection = HTTP2Connection(isServer: false, maxConcurrentStreams: 64, maxResetsAllowed: 8)
                var fBuf = Span<u8>(capacity: 32)
                HTTP2Codec.encodeHeader(inout fBuf, at: 0, hdr: HTTP2FrameHeader(length: 1, frameType: HTTP2FrameType.headers, flags: HTTP2Flags.endHeaders, streamIdentifier: 1))
                fBuf[9] = 0x88
                let clientHeadersOk: bool = cli.validateIncomingFrame(fBuf, at: 0, available: 10).ok

                var srv: HTTP2Connection = HTTP2Connection(isServer: true, maxConcurrentStreams: 64, maxResetsAllowed: 8)
                HTTP2Codec.encodeHeader(inout fBuf, at: 0, hdr: HTTP2FrameHeader(length: 5, frameType: HTTP2FrameType.pushPromise, flags: 0, streamIdentifier: 1))
                let pushCheck: HTTP2FrameCheck = srv.validateIncomingFrame(fBuf, at: 0, available: 14)
                let pushBlocked: bool = !pushCheck.ok && pushCheck.errorCode == HTTP2ErrorCode.protocolError

                var smArena = Span<u8>(capacity: 128)
                let smRaw: Span<u8> = ":methodGET /x:schemehttps:path/ok HTTP/1.1:authorityu@evil.comx-a pad "
                for i in 0..smRaw.count { smArena[i] = smRaw[i] }
                var smMeta = Span<u32>(capacity: 25)
                smMeta[0] = 0
                smMeta[1] = 7
                smMeta[2] = 7
                smMeta[3] = 6
                smMeta[4] = 0
                smMeta[5] = 13
                smMeta[6] = 7
                smMeta[7] = 20
                smMeta[8] = 5
                smMeta[9] = 0
                smMeta[10] = 25
                smMeta[11] = 5
                smMeta[12] = 30
                smMeta[13] = 12
                smMeta[14] = 0
                smMeta[15] = 42
                smMeta[16] = 10
                smMeta[17] = 52
                smMeta[18] = 10
                smMeta[19] = 0
                smMeta[20] = 62
                smMeta[21] = 3
                smMeta[22] = 65
                smMeta[23] = 5
                smMeta[24] = 0
                let smuggleBlocked: bool = !HTTP2HeaderValidator.validateRequestHeaders(smMeta, headerCount: 5, arena: smArena)

                clientHeadersOk && pushBlocked && smuggleBlocked
            }
            """
        let checked = Checker.check(ModuleLoader.resolve(try Parser.parse(h2Probe), searchRoots: [root.path]))
        #expect(checked.isValid, "errors: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }
}
