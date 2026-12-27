/// VeriGate Tour 4: Formal Contracts, Extended Compile-Time Reflection (`reflect.*`),
/// Transitive `effects io.*` Capabilities, and Fail-Closed `@budget(maxTraps, maxHeapAllocs)`.
// al:region tour4_contracts
proven mod verigate.tour.contracts

use al.std.core.object_pool
use al.std.core.shared
use al.std.intrinsics.simd
use al.std.io.stdio

@packed(be) pub struct WireTag {
    pub let version: u8
    pub let flags: u8
    pub let streamId: u32
}

pub linear struct AuditToken {
    pub let seq: u64
    pub consuming fun consumeToken() { let _ = self.seq }
}

pub actor GateStats {
    pub var hits: u64
    pub mutating fun bump() -> u64 {
        self.hits +%= 1
        self.hits
    }
}

pub enum GateRoute {
    case health
    case ingress
    case telemetry
}

/// Mathematically verified ring-buffer slot mapping (`0` division instructions).
pub fun ringSlot(_ seq: usize, capacity: usize) -> usize
spec {
    requires capacity > 0 && (capacity & (capacity - 1)) == 0
    ensures  result < capacity
} {
    seq & (capacity - 1)
}

/// Fail-closed `@budget(maxTraps: 0, maxHeapAllocs: 0)` verified at compile time.
@budget(maxTraps: 0, maxHeapAllocs: 0)
pub fun pureMix(_ a: u64, _ b: u64) -> u64
spec {
    effects no_alloc, no_recursion
} {
    Bits.clmul64(a, b)
}

/// Transitive `effects io.*` enforcement: callers of `sendNet` must also declare `io.net`.
pub struct GateTransport {
    pub static fun sendNet(_ seq: u64) -> u64
    spec { effects io.net } {
        seq +% 1
    }

    pub static fun sendAudited(_ seq: u64) -> u64
    spec { effects io.net, io.stdio } {
        if seq == 999_999 {
            IO.println("audit")
        }
        GateTransport.sendNet(seq)
    }
}

// Zero-cost compile-time reflection (local AND cross-module imported stdlib types):
#assert(reflect.sizeOf(WireTag) == 6)
#assert(reflect.alignOf(WireTag) == 1)
#assert(reflect.layout(WireTag).bytes == 6)
#assert(reflect.layout(WireTag).isPacked)
#assert(reflect.hasField(WireTag, "streamId"))
#assert(!reflect.hasField(WireTag, "missing"))
#assert(reflect.fieldCount(ObjectHandle) == 2)
#assert(reflect.fieldName(ObjectHandle, 0) == "index")
#assert(reflect.caseCount(GateRoute) == 3)
#assert(reflect.caseName(GateRoute, 1) == "ingress")
#assert(reflect.isLinear(AuditToken))
#assert(reflect.isLinear(Shared))
#assert(!reflect.isLinear(WireTag))
#assert(reflect.isActor(GateStats))
#assert(!reflect.isValueType(GateStats))
#assert(reflect.isValueType(WireTag))
#assert(reflect.isValueType(GateRoute))
#assert(reflect.policy(pureMix) >= .proven)
#assert(reflect.effects(pureMix).contains(.noAlloc))
#assert(reflect.effects(pureMix).isTotal)

test "Tour 4: verified ringSlot, @budget pureMix & transitive effects io.net" {
    expect(ringSlot(19, capacity: 16) == 3)
    expect(pureMix(3, 3) == 5)
    expect(GateTransport.sendAudited(41) == 42)
    let tok = AuditToken(seq: 1)
    tok.consumeToken()
}
// al:endregion tour4_contracts
