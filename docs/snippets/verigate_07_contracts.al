/// VeriGate Chapter 7 (Part 2): `#assert(reflect.*)`, `@budget(maxTraps, maxHeapAllocs)`, and transitive `effects io.*`.
// al:region reflect_caps_budget
proven mod verigate.contracts

use al.std.intrinsics.simd

@packed(be) pub struct PacketTag {
    pub let version: u8
    pub let streamHash: u64
}

pub struct VeriGateNet {
    /// Declares `effects io.net`; any caller must also declare `io.net` or fail `al check`/`al verify`.
    pub static fun dispatchPacket(_ seq: u64) -> u64
    spec {
        effects io.net
    } {
        seq +% 1
    }

    pub static fun forwardLogged(_ seq: u64) -> u64
    spec {
        effects io.net, io.stdio
    } {
        VeriGateNet.dispatchPacket(seq)
    }
}

/// Compile-time trap and heap-allocation budgets enforced by `al check`/`al verify`/`al build`.
@budget(maxTraps: 0, maxHeapAllocs: 0)
pub fun pureTagMix(_ a: u64, _ b: u64) -> u64
spec {
    effects no_alloc, no_recursion
} {
    Bits.clmul64(a, b)
}

#assert(reflect.policy(pureTagMix) >= .proven)
#assert(!reflect.effects(pureTagMix).contains(.unsafe))
#assert(reflect.effects(pureTagMix).contains(.noAlloc))
#assert(reflect.effects(pureTagMix).isTotal)
#assert(reflect.layout(PacketTag).bytes == 9)
#assert(reflect.layout(PacketTag).bits == 72)
#assert(reflect.layout(PacketTag).fieldCount == 2)
#assert(reflect.layout(PacketTag).isPacked)
#assert(reflect.typeName(PacketTag) == "PacketTag")

test "VeriGate transitive io.*, @budget & reflect contracts hold" {
    expect(VeriGateNet.forwardLogged(41) == 42)
    expect(pureTagMix(3, 3) == 5)
}
// al:endregion reflect_caps_budget
