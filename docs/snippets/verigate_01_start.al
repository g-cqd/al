/// VeriGate Chapter 1: First program & verified payload budget.
// al:region packet_header
mod verigate.start

pub struct PacketHeader {
    pub let version: u8
    pub let payloadBytes: i32
}

/// Returns the larger of two payload sizes.
pub fun largerPayload(_ a: i32, _ b: i32) -> i32 {
    a >= b ? a : b
}

pub fun main() -> i32 {
    let hdr = PacketHeader(version: 1, payloadBytes: largerPayload(256, 1024))
    hdr.payloadBytes == 1024 ? 0 : 1
}
// al:endregion packet_header

// al:region packet_test
pub fun maxBurst(_ a: i32, _ b: i32) -> i32 {
    a >= b ? a : b
}

test "VeriGate picks the greater burst size" {
    expect(maxBurst(256, 1024) == 1024)
    expect(maxBurst(4096, 512) == 4096)
}
// al:endregion packet_test
