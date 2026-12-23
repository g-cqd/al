/// VeriGate Chapter 2: A Tour of `al` through the VeriGate packet gateway.
proven mod verigate.tour

// al:region values
pub fun computeFrameBytes() -> i32 {
    let headerBytes: i32 = 16
    var chunkCount: i32 = 3
    chunkCount += 1

    let totalBytes: i32 = headerBytes * chunkCount
    totalBytes
}
// al:endregion values

// al:region functions
pub fun clampPayload(_ bytes: i32, min lower: i32, max upper: i32) -> i32 {
    if bytes < lower { return lower }
    if bytes > upper { return upper }
    bytes
}

test "VeriGate clampPayload stays within MTU bounds" {
    expect(clampPayload(-4, min: 0, max: 1500) == 0)
    expect(clampPayload(512, min: 0, max: 1500) == 512)
    expect(clampPayload(9000, min: 0, max: 1500) == 1500)
}
// al:endregion functions

// al:region control
pub fun sumOffsets(_ count: usize) -> usize {
    var total: usize = 0
    for i in 0..count {
        total = total +% i
    }
    total
}

pub fun portClass(_ port: i32) -> i32 {
    switch port {
        case 80 { 1 }
        case 443 { 2 }
        default { 0 }
    }
}
// al:endregion control

// al:region structs
pub struct PacketCounter {
    pub static let maxBurst: u32 = 100
    pub var accepted: u32

    pub init(start: u32 = 0) {
        Self(accepted: start)
    }

    pub mutating fun record(packets: u32 = 1) {
        let next: u32 = self.accepted +% packets
        self.accepted = next <= PacketCounter.maxBurst ? next : PacketCounter.maxBurst
    }
}

test "VeriGate PacketCounter caps at maxBurst" {
    var c = PacketCounter(start: 95)
    c.record(packets: 10)
    expect(c.accepted == 100)
}
// al:endregion structs

// al:region enums
pub enum FrameDecision {
    case allow
    case throttle(u32)
    case drop(i32)
}

pub fun decisionCode(_ decision: FrameDecision) -> i32 {
    switch decision {
        case .allow { 0 }
        case .throttle(delayMs) { delayMs as i32 }
        case .drop(errCode) { errCode }
    }
}
// al:endregion enums

// al:region errors
pub enum IngressError {
    case emptyFrame
    case oversized(u32)
}

pub fun checkPayload(_ bytes: u32, max: u32) throws(IngressError) -> u32 {
    if bytes == 0 { throw .emptyFrame }
    if bytes > max { throw .oversized(bytes) }
    bytes
}

pub fun payloadOrZero(_ bytes: u32) -> u32 {
    do {
        try checkPayload(bytes, max: 1500)
    } catch _ {
        0
    }
}
// al:endregion errors

// al:region verified
pub fun midpointSeq(_ lo: u32, _ hi: u32) -> u32
spec {
    requires lo <= hi
    ensures  result >= lo && result <= hi
} {
    lo + ((hi - lo) / 2)
}
// al:endregion verified

// al:region actors
pub actor IngressStats {
    var hits: u64

    pub mutating fun hit() -> u64 {
        self.hits = self.hits +% 1
        self.hits
    }
}

pub async fun recordTwoPackets() -> u64 {
    var stats = IngressStats(hits: 0)
    let _ = await stats.hit()
    await stats.hit()
}
// al:endregion actors

test "VeriGate tour helpers execute accurately" {
    expect(computeFrameBytes() == 64)
    expect(sumOffsets(5) == 10)
    expect(portClass(443) == 2 && portClass(8080) == 0)
    expect(decisionCode(.throttle(25)) == 25)
    expect(payloadOrZero(512) == 512 && payloadOrZero(0) == 0)
    expect(midpointSeq(10, 20) == 15)
}
