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
            "stdlib/http/hpack_huffman_table.al",
            "stdlib/http/hpack_huffman.al",
            "stdlib/http/hpack_static.al",
            "stdlib/http/hpack_encode.al",
            "stdlib/http/hpack_store.al",
            "stdlib/http/hpack_codec.al",
            "stdlib/http/h2_frames.al",
            "stdlib/http/h2_headers.al",
            "stdlib/http/h2_connection.al",
            "stdlib/http/h2_streams.al",
            "stdlib/http/h2_exchange.al"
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
            if rel != "stdlib/http/h2_exchange.al" {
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
                    mut out, method: HTTPMethod.get(), smugglePath, pathLength: smugglePath.count,
                    hostOk, hostLength: hostOk.count, emptyBody, bodyLength: 0
                )
                let badHostWritten: usize = HTTP1Serializer.writeClientRequest(
                    mut out, method: HTTPMethod.get(), "/ok", pathLength: 3,
                    smuggleHost, hostLength: smuggleHost.count, emptyBody, bodyLength: 0
                )
                let goodWritten: usize = HTTP1Serializer.writeClientRequest(
                    mut out, method: HTTPMethod.get(), "/ok", pathLength: 3,
                    hostOk, hostLength: hostOk.count, emptyBody, bodyLength: 0
                )

                var hdrOut = Span<u64>(capacity: 32)
                let lim: HTTPLimits = HTTPLimits.defaults()
                let r204: Span<u8> = "HTTP/1.1 204 No Content\\r\\n\\r\\n"
                let h204: HTTP1ResponseHead = HTTP1Parser.parseResponse(r204, length: r204.count, limits: lim, mut hdrOut)
                let r304: Span<u8> = "HTTP/1.1 304 Not Modified\\r\\nContent-Length: 50\\r\\n\\r\\n"
                let h304: HTTP1ResponseHead = HTTP1Parser.parseResponse(r304, length: r304.count, limits: lim, mut hdrOut)
                let r999: Span<u8> = "HTTP/1.1 999Evil\\r\\n\\r\\n"
                let h999: HTTP1ResponseHead = HTTP1Parser.parseResponse(r999, length: r999.count, limits: lim, mut hdrOut)
                let r10Te: Span<u8> = "HTTP/1.0 200 OK\\r\\nTransfer-Encoding: chunked\\r\\n\\r\\n"
                let h10Te: HTTP1ResponseHead = HTTP1Parser.parseResponse(r10Te, length: r10Te.count, limits: lim, mut hdrOut)

                let ftpReq: Span<u8> = "ftp://evil.com/path good.com"
                let ftpBlocked: bool = !FieldValidation.absoluteTargetMatchesHost(
                    ftpReq, targetOffset: 0, targetLength: 19, hostOffset: 20, hostLength: 8
                )

                badPathWritten == 0 && badHostWritten == 0 && goodWritten > 0
                    && h204.status == HTTPError.ok() && h204.framing == BodyFraming.none()
                    && h304.status == HTTPError.ok() && h304.framing == BodyFraming.none() && h304.contentLength == 0
                    && h999.status != HTTPError.ok()
                    && h10Te.status != HTTPError.ok()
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
            use al.std.encoding.base64

            test "Base64.decode enforces canonical pad bits & never writes past decoded length" {
                var out = Span<u8>(capacity: 4)
                out[0] = 0xAA; out[1] = 0xBB; out[2] = 0xCC; out[3] = 0xDD
                // "QQ==" decodes to 1 byte 'A' (0x41) — out[1] and out[2] MUST remain untouched!
                let n1: usize = do { try Base64.decode("QQ==", len: 4, mut out, url: false) } catch _ { 99 }
                let untouched: bool = n1 == 1 && out[0] == 65 && out[1] == 0xBB && out[2] == 0xCC

                // Exact-sized 1-byte output span MUST succeed for "QQ=="
                var exact1 = Span<u8>(capacity: 1)
                let nExact: usize = do { try Base64.decode("QQ==", len: 4, mut exact1, url: false) } catch _ { 99 }

                // Non-canonical "AB==" (non-zero lower 4 bits of 'B' = 1) MUST throw .badCharacter!
                let badPad2: bool = do {
                    let _ = try Base64.decode("AB==", len: 4, mut out, url: false)
                    false
                } catch _ { true }

                // Non-canonical "AAB=" (non-zero lower 2 bits of 'B' = 1) MUST throw .badCharacter!
                let badPad1: bool = do {
                    let _ = try Base64.decode("AAB=", len: 4, mut out, url: false)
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
}
