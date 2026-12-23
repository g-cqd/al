/// Phase 41 E2E Lock: `Self.<static>` / `Self(...)` receiver chains, general binary peer dot-shorthand
/// (`Meters.zero == .zero`, cross-module `Meters.zero.toMillimeters() == .zero`), cross-module call-argument
/// dot-shorthand (`LlvmOp.isCmp(.icmpEqOp)`, `LlvmTy.isFloat(.f64Ty)`), zero-cost nominal IR `==`/`!=`
/// (`LlvmOp`/`LlvmTy`), `AttrSynth` comment-safe `OptionSet` synthesis, and chained struct computed properties.
proven mod compiler.tests.sh51_phase41_self_dot_chains_and_ir_eq

use al.std.core.ops
use al.std.core.range
use al.std.core.units
use al.std.process.types
use compiler.emit.llvm_ir_ty

/// OptionSet with doc comment mentioning `isEmpty` — verifies `AttrSynth` ignores comments!
pub struct GateFlags: OptionSet, Equatable, Hashable {
    /// Raw bitmask for `OptionSet` (`isEmpty`, `contains`, `union`, `intersection` synthesized).
    pub let rawValue: u64
    pub static let none: GateFlags = GateFlags(rawValue: 0)
    pub static let tls: GateFlags = GateFlags(rawValue: 1)
    pub static let audit: GateFlags = GateFlags(rawValue: 2)
    pub static let strict: GateFlags = GateFlags(rawValue: 4)

    pub var isSingleBit: bool { self.rawValue != 0 && (self.rawValue & (self.rawValue -% 1)) == 0 }

    pub static fun checkSelf() -> bool {
        Self.none.isEmpty()
            && Self.tls.isSingleBit
            && !Self.none.isSingleBit
            && Self.tls.union(.audit).contains(.tls)
            && Self.tls.union(.audit).contains(.audit)
            && Self(rawValue: 3) == Self.tls.union(.audit)
            && Self.none == .none
            && Self.tls != .audit
    }
}

pub enum LocalMode: CaseIterable, RawRepresentable, Equatable {
    case fast
    case safe
    case strict
}

pub struct WindowBox {
    pub let lo: usize
    pub let hi: usize
    pub var spanRange: Range { Range(lowerBound: self.lo, upperBound: self.hi) }
}

pub fun isAddOp(_ op: LlvmOp) -> bool { op == .addOp }
pub fun isNotSubOp(_ op: LlvmOp) -> bool { op != .subOp }
pub fun isI32Ty(_ ty: LlvmTy) -> bool { ty == .i32Ty }

test "Phase 41: Self chains, cross-module binary & call-arg dot-shorthand, nominal IR ==, comment-safe OptionSet & chained computed props" {
    expect(GateFlags.checkSelf())
    expect(GateFlags.none.isEmpty())
    expect(LocalMode.strict.rawValue() == 2)
    expect(ProcessError.timedOut.rawValue() == 4)

    expect(Meters.zero == .zero)
    expect(Meters(value: 0) == .zero)
    expect(Meters.zero.toMillimeters() == .zero)
    expect(PortNumber.https == .https)
    expect(PortNumber.http != .https)
    expect(PortNumber.http < .https)

    let o: LlvmOp = .addOp
    expect(o == .addOp)
    expect(o != .subOp)
    expect(isAddOp(.addOp))
    expect(!isAddOp(.subOp))
    expect(isNotSubOp(.addOp))
    expect(LlvmOp.icmpEqOp == .icmpEqOp)
    expect(LlvmOp.icmpEqOp != .icmpNeOp)
    expect(LlvmOp.icmpEqOp.isComparison)

    let t: LlvmTy = .i32Ty
    expect(t == .i32Ty)
    expect(t != .i64Ty)
    expect(isI32Ty(.i32Ty))
    expect(LlvmTy.i32Ty == .i32Ty)
    expect(LlvmTy.i32Ty.bitWidth == 32)
    expect(LlvmOp.isCmp(.icmpEqOp))
    expect(!LlvmOp.isCmp(.addOp))
    expect(LlvmTy.isFloat(.f64Ty))
    expect(!LlvmTy.isFloat(.i64Ty))

    let emptyBox = WindowBox(lo: 5, hi: 5)
    let fullBox = WindowBox(lo: 2, hi: 9)
    expect(emptyBox.spanRange.isEmpty)
    expect(!fullBox.spanRange.isEmpty)
    expect(fullBox.spanRange.count == 7)
}
