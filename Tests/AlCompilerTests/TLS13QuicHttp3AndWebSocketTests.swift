import AlCheck
import AlLink
import AlParse
import AlVerify
import Foundation
import Testing

@Suite(
    "t167–t169 Pure-al TLS 1.3 (X25519 + AES-GCM + PQ Hybrid), QUIC v1 / QPACK / HTTP/3, WebSocket, SSE & Supervision"
)
struct TLS13QuicHttp3AndWebSocketTests {
    @Test("t167–t169: All 8 new pure-al protocol & crypto modules pass verify, lint & live loopback tests")
    func testTLS13QuicHttp3WebSocketSseEndToEnd() throws {
        let root = TestSupport.repoRoot
        let modules = [
            "std/crypto/x25519.al",
            "std/crypto/aes_gcm.al",
            "std/net/tls/tls13_record.al",
            "std/net/tls/tls13_keys.al",
            "std/net/quic/quic_packet.al",
            "std/http/h3/qpack.al",
            "std/http/h3/h3_exchange.al",
            "std/net/websocket.al",
            "std/http/sse.al"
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
            if rel != "std/http/h3/h3_exchange.al" {
                #expect(report.allProven, "\(rel) expected allProven: \(report.receipts)")
            }
            let outcomes = try AlTestRunner.runTests(checked)
            #expect(!outcomes.isEmpty && outcomes.allSatisfy(\.passed), "\(rel) tests failed: \(outcomes)")
        }
    }

    @Test(
        "RT-19 #1–#7: QPACK S=1/static values, TLS13 cipher check, H3 truncated DATA/fake :status, SSE bare CR, WS 1B Close, QUIC KeyPhase"
    )
    func testRt19ProtocolSecurityFixes() throws {
        let root = TestSupport.repoRoot
        let probe = """
            mod probe.rt19_all
            use al.std.http.h3.qpack
            use al.std.net.tls.tls13_record
            use al.std.http.h3.h3
            use al.std.http.h3.h3_exchange
            use al.std.http.sse
            use al.std.net.websocket
            use al.std.net.quic.quic_packet

            test "RT-19 #1-#6 security reproducers all strictly rejected" {
                // #1: QPACK S=1 (0x80) rejected AND static index 31 decodes to "gzip, deflate, br" (17 bytes, NOT empty!)
                var qBad = Span<u8>(capacity: 4)
                qBad[0] = 0
                qBad[1] = 0x80
                qBad[2] = 0xDF
                var meta = Span<u32>(capacity: 40)
                var arena = Span<u8>(capacity: 256)
                let qSignRej: bool = !QPACKCodec.decodeFieldSection(qBad, length: 3, maxHeaderListSize: 4096, inout meta, inout arena).ok
                qBad[1] = 0x00
                let q31: QPACKDecodeResult = QPACKCodec.decodeFieldSection(qBad, length: 3, maxHeaderListSize: 4096, inout meta, inout arena)
                let q31Ok: bool = q31.ok && q31.headerCount == 1 && meta[3] == 17 && arena[meta[2] as usize] == 103

                // #2: TLS 1.3 unsupported cipher suite 0x1302 MUST return 0 (never silently fall back to ChaCha20!)
                var key = Span<u8>(capacity: 32)
                var iv = Span<u8>(capacity: 12)
                var rec = Span<u8>(capacity: 128)
                for i in 0..32 { key[i] = 1 }
                for i in 0..12 { iv[i] = 2 }
                let badCipherSeal: usize = TLS13RecordLayer.sealRecord(0x1302, key, iv, seq: 0, contentType: 23, "hi", ptLen: 2, inout rec)

                // #3: HTTP/3 verify200Response rejects fake `x-fake: 200` AND truncated DATA frame
                var fakeH3 = Span<u8>(capacity: 64)
                var qFake = Span<u8>(capacity: 32)
                var qPos: usize = QPACKCodec.encodePrefixZero(inout qFake, at: 0)
                qPos = qPos +% QPACKCodec.encodeStaticNameLiteral(inout qFake, at: qPos, staticIndex: 0, value: "200", useHuffman: false)
                let hLen: usize = HTTP3Codec.encodeFrameHeader(inout fakeH3, at: 0, frameType: HTTP3FrameType.headers, payloadLength: qPos as u64)
                for i in 0..qPos { fakeH3[hLen +% i] = qFake[i] }
                let dLen: usize = HTTP3Codec.encodeFrameHeader(inout fakeH3, at: hLen +% qPos, frameType: HTTP3FrameType.data, payloadLength: 17)
                let h3SpoofRej: bool = !HTTP3Exchange.verify200Response(fakeH3, length: hLen +% qPos +% dLen, expectedBodyLength: 17)

                // #4: SSE bare CR splits lines ("a\\rb" -> "data: a\\ndata: b\\n\\n" == 17 bytes) & CRLF splits once
                var sseOut = Span<u8>(capacity: 1024)
                let crLen: usize = SSECodec.encodeEvent(inout sseOut, "", eventLen: 0, "", idLen: 0, "a\\rb", dataLen: 3)
                let crlfLen: usize = SSECodec.encodeEvent(inout sseOut, "", eventLen: 0, "", idLen: 0, "a\\r\\nb", dataLen: 4)
                let sseOk: bool = crLen == 17 && crlfLen == 17

                // #5: WebSocket rejects illegal 1-byte Close frame (RFC 6455 §5.5.1)
                var badClose = Span<u8>(capacity: 4)
                badClose[0] = 0x88
                badClose[1] = 0x01
                badClose[2] = 0x03
                let wsCloseRej: bool = !WebSocket.decodeFrame(badClose, available: 3, expectMasked: false, maxPayload: 125).ok

                // #6: QUIC Short-Header rejects Key Phase = 1 bit under Phase-0 keys
                var dcid = Span<u8>(capacity: 8)
                var cKey = Span<u8>(capacity: 16)
                var cIv = Span<u8>(capacity: 12)
                var cHp = Span<u8>(capacity: 16)
                for i in 0..8 { dcid[i] = i as u8 }
                QUICPacket.deriveInitialKeys(dcid, dcidLen: 8, forClient: true, inout cKey, inout cIv, inout cHp)
                var pkt = Span<u8>(capacity: 64)
                var dec = Span<u8>(capacity: 1500)
                let pLen: usize = QUICPacket.protectShortPacket(cKey, cIv, cHp, dcid, dcidLen: 8, packetNumber: 1, "abcd", payloadLen: 4, inout pkt)
                pkt[0] = pkt[0] ^ 0x04 // flip protected Key Phase bit -> decrypted Key Phase becomes 1!
                let kpRej: bool = !QUICPacket.unprotectShortPacket(cKey, cIv, cHp, dcidLen: 8, pkt, packetLen: pLen, inout dec).ok

                qSignRej && q31Ok && badCipherSeal == 0 && h3SpoofRej && sseOk && wsCloseRej && kpRej
            }
            """
        let checked = Checker.check(ModuleLoader.resolve(try Parser.parse(probe), searchRoots: [root.path]))
        #expect(checked.isValid, "errors: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test(
        "Proactive Audit #2: Runtime bounds guards block File/TCP/CSPRNG/Kqueue OOB, StagedFile symlink & invalid Argon2 variant"
    )
    func testProactiveAudit2StdlibMemorySafety() throws {
        let root = TestSupport.repoRoot
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-audit2-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let victimPath = tmpDir.appendingPathComponent("victim.txt").path
        let symlinkPath = tmpDir.appendingPathComponent("staging.link").path
        let scratchPath = tmpDir.appendingPathComponent("scratch.txt").path
        try "SECRET_ORIGINAL!".write(toFile: victimPath, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(atPath: symlinkPath, withDestinationPath: victimPath)

        let probe = """
            draft mod probe.audit2_mem
            use al.std.io.file
            use al.std.io.atomic_file
            use al.std.crypto.csprng
            use al.std.crypto.argon2
            use al.std.net.tcp
            use al.std.net.reactor

            test "all FFI bounds guards & O_NOFOLLOW symlink defense fire at runtime even from draft mod" {
                var small4 = Span<u8>(capacity: 4)
                let fileChecks: bool = do {
                    let wf: File = try File.createWrite(path: "\(scratchPath)")
                    defer { wf.release() }
                    let oobWrite: bool = do { let _ = try wf.writeString("hi", len: 256)
                        false } catch _ { true }
                    let _ = try wf.writeString("0123456789abcdef", len: 16)
                    let rf: File = try File.openRead(path: "\(scratchPath)")
                    defer { rf.release() }
                    let oobRead: bool = do { let _ = try rf.readInto(inout small4, len: 16)
                        false } catch _ { true }
                    oobWrite && oobRead
                } catch _ { false }

                let symBlocked: bool = do {
                    let s: StagedFile = try StagedFile.begin(staging: "\(symlinkPath)")
                    s.abandon(staging: "\(symlinkPath)")
                    false
                } catch _ { true }

                let csprngBlocked: bool = do { try CSPRNG.fill(inout small4, length: 64)
                    false } catch _ { true }

                let tcpOobBlocked: bool = do {
                    let lis: TCPListener = try TCPListener.bindLoopback(port: 0, backlog: 8)
                    defer { lis.release() }
                    let cli: TCPStream = try TCPStream.connectLoopback(port: lis.port())
                    defer { cli.release() }
                    let srv: TCPStream = try lis.acceptStream()
                    defer { srv.release() }
                    do { let _ = try cli.sendString("hi", length: 256)
                        false } catch _ { true }
                } catch _ { false }

                let kqOobBlocked: bool = if Target.os == .linux {
                    true
                } else {
                    do {
                        let kq: KqueueReactor = try KqueueReactor()
                        defer { kq.release() }
                        var tinyChanges = Span<u8>(capacity: 8)
                        var tinyEvents = Span<u8>(capacity: 8)
                        do {
                            let _ = try kq.pollBatch(tinyChanges, changeCount: 1, inout tinyEvents, maximumEvents: 1, timeoutMilliseconds: 0)
                            false
                        } catch _ { true }
                    } catch _ { false }
                }

                var tag = Span<u8>(capacity: 32)
                let argonBadVar: bool = Argon2.hash("pw", "saltsalt", "", "", memoryKib: 32, passes: 1, lanes: 1, variant: 99, threads: 1, inout tag) == -1

                fileChecks && symBlocked && csprngBlocked && tcpOobBlocked && kqOobBlocked && argonBadVar
            }
            """
        let checked = Checker.check(ModuleLoader.resolve(try Parser.parse(probe), searchRoots: [root.path]))
        #expect(checked.isValid, "errors: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
        // Verify victim file behind symlink was NOT truncated or modified!
        let victimAfter = try String(contentsOfFile: victimPath, encoding: .utf8)
        #expect(victimAfter == "SECRET_ORIGINAL!")
    }
}
