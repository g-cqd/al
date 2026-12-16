internal import AlCheck
internal import AlParse
internal import Testing

@Suite("al audit --sendable")
struct SendableAuditTests {
    @Test("Sorts unstated public types into candidates, address holders, blocked, and generic")
    func classifiesPublicTypes() throws {
        let src = """
            mod probe.sendable_audit
            pub struct RawAddress { pub let bits: u64 }
            pub struct Point { pub let x: u64
                pub let y: u64 }
            pub struct Stated: Sendable { pub let x: u64 }
            pub struct Pool { pub let storage: u64
                pub fun free(self) { } }
            pub struct Holder { pub let address: RawAddress }
            pub linear struct Owner { pub let id: u64
                pub consuming fun free() { } }
            pub struct Box<T> { pub let value: T }
            struct Hidden { pub let x: u64 }
            """
        let audit = Checker.auditSendable(Checker.check(try Parser.parse(src)))
        #expect(audit.candidates.contains("Point") && audit.candidates.contains("Pool"), "\(audit)")
        #expect(!audit.candidates.contains("Stated") && !audit.candidates.contains("Hidden"))
        #expect(audit.addressHolders["Pool"] == ["storage"], "\(audit.addressHolders)")
        #expect(audit.addressHolders["Point"] == nil)
        #expect(audit.blocked["Owner"]?.contains("linear") == true)
        #expect(audit.blocked["Holder"]?.contains("RawAddress") == true, "\(audit.blocked)")
        #expect(audit.generic == ["Box"])
    }
}
