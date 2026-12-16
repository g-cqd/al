internal import AlCheck
internal import AlLink
internal import AlParse
internal import Foundation
internal import Testing

/// `al.std.core.raw_address`: making an address is unsafe, reading it is safe, and it is not `Sendable`.
@Suite("RawAddress (std/core/raw_address.al)")
struct RawAddressTests {
    private static func check(_ body: String) throws -> CheckedModule {
        let src = "mod probe.raw_address\nuse al.std.core.raw_address\n\n" + body
        let resolved = ModuleLoader.resolve(try Parser.parse(src), searchRoots: [TestSupport.repoRoot.path])
        return Checker.check(resolved)
    }

    @Test("Round-trips through the heap like a u64 and lowers to one i64 field")
    func roundTrip() throws {
        let checked = try Self.check(
            """
            pub fun main() -> i32 spec { effects unsafe } {
                let a = RawAddress.allocate(bytes: 16)
                if a.isNull { return 2 }
                UnsafeRawBuffer.store<u64>(a.bits, at: 1, 42)
                let v: u64 = UnsafeRawBuffer.load<u64>(a.bits, at: 1)
                a.free()
                (v == 42 && RawAddress(bits: 7).bits == 7) ? 0 : 1
            }
            """
        )
        #expect(checked.isValid, "errors: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("Making one needs effects unsafe, the field stays private, and it cannot be shared across tasks")
    func unsafeToMakeAndNotSendable() throws {
        let messages =
            try Self.check(
                """
                pub struct TaskGroup<T> { pub let dummy: u64 }
                pub fun make(_ n: u64) -> u64 { RawAddress(bits: n).bits }
                pub fun forge() -> u64 { RawAddress(raw: 5).bits }
                pub fun share(_ a: RawAddress) {
                    TaskGroup<u64>.run(workers: 2) { wid in
                        let b: u64 = a.bits
                    }
                }
                """
            )
            .diagnostics.map { "\($0.functionName ?? ""): \($0.message)" }
        #expect(messages.contains { $0.hasPrefix("make:") && $0.contains("'effects unsafe'") }, "\(messages)")
        #expect(messages.contains { $0.hasPrefix("forge:") && $0.contains("memberwise outside the type") })
        #expect(messages.contains { $0.hasPrefix("share:") && $0.contains("a 'RawAddress' reaches memory") })
    }
}
