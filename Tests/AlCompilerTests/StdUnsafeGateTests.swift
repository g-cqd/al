internal import AlCheck
internal import AlParse
internal import Testing

@Suite("The raw-primitive gate applies to std and bootstrap modules too")
struct StdUnsafeGateTests {
    private func messages(_ src: String) throws -> [String] {
        Checker.check(try Parser.parse(src)).diagnostics.map(\.message)
    }

    @Test("A std or bootstrap function using a raw primitive needs `effects unsafe` or an `unsafe { }` block")
    func rawPrimitiveNeedsMarker() throws {
        for mod in ["al.std.probe_gate", "al.bootstrap.probe_gate", "bootstrap.probe_gate"] {
            let bare = try messages(
                """
                mod \(mod)
                pub fun grab() -> u64 { UnsafeRawBuffer.alloc(bytes: 8) }
                """
            )
            #expect(bare.contains { $0.contains("raw primitive 'UnsafeRawBuffer.alloc'") }, "\(mod): \(bare)")
            let blocked = try messages(
                """
                mod \(mod)
                pub fun grab() -> u64 { unsafe { UnsafeRawBuffer.alloc(bytes: 8) } }
                """
            )
            #expect(blocked.isEmpty, "\(mod): \(blocked)")
            let signed = try messages(
                """
                mod \(mod)
                pub fun grab() -> u64 spec { effects unsafe } { UnsafeRawBuffer.alloc(bytes: 8) }
                """
            )
            #expect(signed.isEmpty, "\(mod): \(signed)")
        }
    }

    @Test("A `proven` function needs `effects unsafe` even around an `unsafe { }` block; a `test` needs only the block")
    func provenFunctionVersusTest() throws {
        let fn = try messages(
            """
            proven mod al.std.probe_proven
            pub fun grab() -> u64 spec { effects no_alloc } { unsafe { UnsafeRawBuffer.alloc(bytes: 8) } }
            """
        )
        #expect(fn.contains { $0.contains("proven module requires 'effects unsafe'") }, "\(fn)")
        let blockTest = try messages(
            """
            proven mod al.std.probe_proven_test
            test "grabs" { let p: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 8) }
            p != 0 }
            """
        )
        #expect(blockTest.isEmpty, "\(blockTest)")
        let bareTest = try messages(
            """
            proven mod al.std.probe_proven_test2
            test "grabs" { let p: u64 = UnsafeRawBuffer.alloc(bytes: 8)
            p != 0 }
            """
        )
        #expect(!bareTest.isEmpty, "a test without an unsafe block must still be diagnosed")
    }
}
