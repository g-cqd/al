/// VeriGate Chapter 5: Value structs, linear PacketLease, local FrameView, protocols, @derive(6), @propertyWrapper & #macro.
mod verigate.model

// al:region token_bucket
pub struct TokenBucket {
    pub var tokens: f32
    pub var refillRate: f32

    pub init(tokens: f32 = 0.0, refillRate: f32 = 10.0) {
        Self(tokens: tokens, refillRate: refillRate)
    }

    pub mutating fun step(dt: f32) {
        self.tokens = self.tokens + self.refillRate * dt
    }
}
// al:endregion token_bucket

// al:region packet_lease
pub linear struct PacketLease {
    let address: u64
    pub let capacity: usize

    pub init(capacity: usize) {
        let cap: usize = capacity == 0 ? 64 : capacity
        let raw: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: cap as u64) }
        Self(address: raw, capacity: cap)
    }

    pub consuming fun release() {
        if self.address != 0 {
            unsafe { UnsafeRawBuffer.free(self.address) }
        }
    }
}
// al:endregion packet_lease

// al:region frame_view
pub local struct FrameView {
    pub let data: Span<u8>
    pub var offset: usize

    pub fun remaining() -> usize {
        self.offset <= self.data.count ? (self.data.count - self.offset) : 0
    }
}
// al:endregion frame_view

// al:region wire_token
pub enum WireToken {
    case eof
    case streamId(i64)
    case payloadSlice(usize, usize)

    pub fun isEOF() -> bool {
        switch self {
            case .eof { true }
            default { false }
        }
    }
}
// al:endregion wire_token

// al:region protocols_generics
pub protocol Inspectable {
    fun label() -> Str
}

extend Inspectable {
    pub fun isNonEmpty() -> bool { true }
}

pub struct RoutePair<A, B> {
    pub let ingress: A
    pub let egress: B

    pub init(_ ingress: A, _ egress: B) {
        Self(ingress: ingress, egress: egress)
    }
}
// al:endregion protocols_generics

// al:region unified_meta
use al.std.io.stdio
use al.std.ui.core.observation

macro tagHash(x) = x *% 0x9E37_79B9

macro makeScaleFn(name, factor) -> Code {
    Code.quote("pub fun #name(_ v: i64) -> i64 { v *% #factor }")
}

#makeScaleFn(scaleBurstBy4, 4)

@threadLocal var workerPacketSeq: i64 = 10

@derive(CaseIterable)
pub enum GateStage {
    case ingress
    case decode
    case verify
    case forward
}

@derive(OptionSet)
pub struct GateCaps {
    pub let rawValue: u64
}

@derive(Observable)
pub struct GatewayTelemetry {
    pub var activeFlows: u64
    @ignored pub var scratchSeq: u64
}

@propertyWrapper
pub struct ClampedWindow {
    pub var storage: i64
    pub let lo: i64
    pub let hi: i64

    pub init(wrappedValue: i64, lo: i64, hi: i64) {
        let v: i64 = wrappedValue < lo ? lo : (wrappedValue > hi ? hi : wrappedValue)
        ClampedWindow(storage: v, lo: lo, hi: hi)
    }

    pub var wrappedValue: i64 {
        get { self.storage }
        set {
            let v: i64 = newValue < self.lo ? self.lo : (newValue > self.hi ? self.hi : newValue)
            self.storage = v
        }
    }

    pub var projectedValue: bool {
        self.storage == self.lo || self.storage == self.hi
    }
}

pub fun announceReady()
spec {
    effects io.stdio
} {
    IO.println("VeriGate online")
}
// al:endregion unified_meta

test "VeriGate data model, linear lease, local view & unified meta work cleanly" {
    var b = TokenBucket(tokens: 2.0, refillRate: 4.0)
    b.step(dt: 0.5)
    expect(b.tokens == 4.0)

    let lease = PacketLease(capacity: 64)
    expect(lease.capacity == 64)
    lease.release()

    let raw: Span<u8> = b"VG01"
    let view = FrameView(data: raw, offset: 1)
    expect(view.remaining() == 3 && view.data[1] == 'G')

    let eofTok: WireToken = .eof
    let sidTok: WireToken = .streamId(7)
    expect(eofTok.isEOF() && !sidTok.isEOF())

    let pair = RoutePair<u32, u32>(80, 443)
    expect(pair.ingress == 80 && pair.egress == 443)

    @ClampedWindow(lo: 0, hi: 100) var window: i64 = 50
    expect(window == 50 && !$window)
    window = 250
    expect(window == 100 && $window)
    expect(#tagHash(2) == 0x1_3C6E_F372 && scaleBurstBy4(8) == 32)
    expect(GateStage.caseCount() == 4 && GateStage.caseAt(2) == GateStage.verify)
    let rw: GateCaps = GateCaps(rawValue: 1).union(GateCaps(rawValue: 2))
    expect(!rw.isEmpty() && rw.contains(GateCaps(rawValue: 1)))
    workerPacketSeq +%= 5
    expect(workerPacketSeq == 15)
}
