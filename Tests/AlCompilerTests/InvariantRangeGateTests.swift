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

    @Test(
        "RT CRITICAL-1: an invariant type nested in an FFI signature (return, mut out-param, two levels) withholds !range"
    )
    func perTypeRangeGateRejectsNestedFFI() throws {
        let nested = [
            "pub struct Wrapper { pub let h: Head }\nnative fun leakWrapped() -> Wrapper",
            "pub struct Wrapper { pub let h: Head }\nnative fun fill(_ w: mut Wrapper)",
            "pub struct W2 { pub let h: Head }\npub struct W1 { pub let w: W2 }\nnative fun leakDeep() -> W1"
        ]
        for (idx, extra) in nested.enumerated() {
            let out = try Self.emitWithPerTypeGate(
                Self.perTypeRangeSource(module: "ax2_gate_nested\(idx)", extra: extra)
            )
            #expect(!out.types.contains("Head"), "case \(idx)")
            #expect(!out.llvm.contains("!range"), "case \(idx)")
        }
    }

    @Test("RT MEDIUM-1: a deferred G<u32>(...) construction counts as a producer of the G__u32 specialization")
    func perTypeRangeGateCountsGenericConstruction() throws {
        let src = """
            mod test.ax2_gate_generic
            pub struct G<T> {
                pub let v: u64
                pub let tag: T
                invariant { self.v < 64 }
                pub fun get(self) -> u64 { self.v }
            }
            pub fun bad(_ x: f64) -> G<u32> { G<u32>(v: x as u64, tag: 0) }
            pub fun main() -> i32 { 0 }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "check failed: \(checked.diagnostics)")
        #expect(checked.structInvariants.keys.contains { $0.hasPrefix("G__") }, "no specialization to gate")
        let types = Verifier.provenInvariantTypes(checked, report: Verifier.verify(checked))
        #expect(!types.contains { $0.hasPrefix("G__") }, "types: \(types)")
    }
}
