internal import AlCheck
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("OPEN-04: narrow effects unsafe capture check & surface unsafe Sendable in TrustBoundaryAuditor (t264)")
struct Open04UnsafeCaptureAndSendableAuditTests {
    @Test("effects unsafe function still rejects mutable concurrent capture outside explicit unsafe { } block")
    func requiresExplicitUnsafeBlockForMutableCapture() throws {
        let unguarded = """
            safe mod probe.open04_bad
            pub async fun raceIt() -> u64
            spec { effects unsafe } {
                var counter: u64 = 0
                async let child: u64 = {
                    counter = counter +% 1
                    counter
                }
                await child
            }
            """
        let cBad = Checker.check(try Parser.parse(unguarded))
        #expect(!cBad.isValid, "expected mutable capture in async let outside unsafe { } to be rejected")

        let guarded = """
            safe mod probe.open04_ok
            pub async fun raceGuarded() -> u64
            spec { effects unsafe } {
                var counter: u64 = 0
                unsafe {
                    async let child: u64 = {
                        counter = counter +% 1
                        counter
                    }
                    return await child
                }
            }
            """
        let cGood = Checker.check(try Parser.parse(guarded))
        #expect(cGood.isValid, "diagnostics: \(cGood.diagnostics)")
    }

    @Test("TrustBoundaryAuditor surfaces unsafe Sendable declarations in text and JSON reports")
    func surfacesUnsafeSendableInTrustBoundaryReport() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-t264-audit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let file = tmp.appendingPathComponent("handle.al").path
        try """
        safe mod probe.t264_sendable
        pub struct RawHandle : unsafe Sendable {
            pub let addr: u64
        }
        pub fun id(_ h: RawHandle) -> u64 { h.addr }
        """
        .write(toFile: file, atomically: true, encoding: .utf8)

        let report = TrustBoundaryAuditor.audit(paths: [file], baseDir: tmp.path)
        #expect(report.totalUnsafeSendableTypes == 1)
        #expect(report.files.first?.unsafeSendableTypes == ["RawHandle"])
        #expect(report.formatText().contains("unsafe_sendable=1"))
        let json = try report.encodeJSON()
        #expect(json.contains("\"unsafeSendableTypes\""))
        #expect(json.contains("\"RawHandle\""))
    }
}
