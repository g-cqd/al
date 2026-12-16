internal import AlCheck
internal import AlEmitLLVM
internal import AlParse
internal import AlVerify
internal import Testing

/// AX-2 R5: `!range` on invariant-constrained fields is granted per type, from the proof receipts of every
/// function that can produce a value of it, so `al build` / `--opt` get it without whole-module verified assumes.
@Suite("AX-2 per-type !range gate (Verifier.provenInvariantTypes)")
struct InvariantRangeGateTests {
    private static func perTypeRangeSource(module: String, extra: String) -> String {
        """
        mod test.\(module)

        pub struct Head {
            private var head: u64
            invariant { self.head < 64 }
            pub init() { Head(head: 0) }
            pub fun bump(mut self)
            spec { effects no_alloc, no_recursion } {
                if self.head < 63 { self.head = self.head + 1 }
            }
            pub fun get(self) -> u64 { self.head }
        }

        \(extra)

        pub fun main() -> i32 {
            var h = Head()
            h.bump()
            h.get() as i32
        }
        """
    }

    private static func emitWithPerTypeGate(_ source: String) throws -> (types: Set<String>, llvm: String) {
        let checked = Checker.check(try Parser.parse(source))
        #expect(checked.isValid, "check failed: \(checked.diagnostics)")
        let types = Verifier.provenInvariantTypes(checked, report: Verifier.verify(checked))
        return (types, LLVMEmitter.emit(checked, provenInvariantTypes: types))
    }

    @Test("R5 per-type gate: !range when every Head construction/mutation site is proven, despite an async fn")
    func perTypeRangeGateAllowsProvenType() throws {
        let src = Self.perTypeRangeSource(module: "ax2_gate_pos", extra: "pub async fun tick() -> u64 { 1 }")
        let checked = Checker.check(try Parser.parse(src))
        #expect(!LLVMEmitter.emit(checked).contains("!range"), "whole-module gate alone must not qualify")
        let (types, llvm) = try Self.emitWithPerTypeGate(src)
        #expect(types == ["Head"])
        #expect(llvm.contains("!range !100000"))
        #expect(llvm.contains("!{i64 0, i64 64}"))
    }

    @Test("R5 per-type gate: a deferred (effects unsafe) mutator or an FFI signature withholds !range")
    func perTypeRangeGateRejectsDeferredOrFFI() throws {
        let unsafeMutator = """
            extend Head {
                pub fun sneak(mut self)
                spec { effects unsafe } { self.head = 99 }
            }
            """
        let deferred = try Self.emitWithPerTypeGate(
            Self.perTypeRangeSource(module: "ax2_gate_unsafe", extra: unsafeMutator)
        )
        #expect(deferred.types.isEmpty)
        #expect(!deferred.llvm.contains("!range"))

        let ffi = try Self.emitWithPerTypeGate(
            Self.perTypeRangeSource(module: "ax2_gate_ffi", extra: "native fun leakHead() -> Head")
        )
        #expect(ffi.types.isEmpty)
        #expect(!ffi.llvm.contains("!range"))
    }

    @Test(
        "R5 per-type gate: an unproven caller of a requirement-free init keeps !range; of a requires-init withholds it"
    )
    func perTypeRangeGateExternalConstruction() throws {
        let unprovenCaller = """
            pub fun spawn() -> u64
            spec { effects unsafe } {
                var h = Head()
                h.bump()
                h.get()
            }
            """
        let freeInit = try Self.emitWithPerTypeGate(
            Self.perTypeRangeSource(module: "ax2_gate_free_init", extra: unprovenCaller)
        )
        #expect(freeInit.types == ["Head"])
        #expect(freeInit.llvm.contains("!range !100000"))

        let guardedInit = """
            extend Head {
                pub init(start: u64)
                spec { requires start < 64 } { Head(head: start) }
            }
            pub fun spawnAt(_ n: u64) -> u64
            spec { effects unsafe } { Head(start: n).get() }
            """
        let withRequires = try Self.emitWithPerTypeGate(
            Self.perTypeRangeSource(module: "ax2_gate_requires_init", extra: guardedInit)
        )
        #expect(withRequires.types.isEmpty)
        #expect(!withRequires.llvm.contains("!range"))
    }
}
