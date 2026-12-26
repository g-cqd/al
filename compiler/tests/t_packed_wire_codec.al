/// E2E Regression Suite — `@packed(be|le) struct` + `@bits(N)` Zero-UB RUP-Verified Wire Codecs (`t821`).
///
/// Exercises:
/// 1. Real RFC 9113 HTTP/2 9-byte Frame Header (`@packed(be)`, MSB-first network order) with
///    `@bits(24) length`, `u8 frameType`, `u8 flags`, `@bits(1) reserved`, `@bits(31) streamId`:
///    - `#assert(reflect.sizeOf(H2FrameHdr) == 9 && reflect.alignOf(H2FrameHdr) == 1)`
///    - `#assert(reflect.layout(H2FrameHdr).bits == 72 && reflect.layout(H2FrameHdr).isPacked)`
///    - Synthesized `H2FrameHdr.wireSize == 9`, exact wire-byte `decode`, exact `encode` roundtrip at offset `0` and non-zero offset!
/// 2. Real 4-byte `@packed(le)` hardware descriptor (LSB-first bit order) with
///    `@bits(3) mode`, `@bits(5) prio`, `@bits(12) tag`, `@bits(12) len`:
///    - `#assert(reflect.sizeOf(HwDescriptor) == 4 && reflect.layout(HwDescriptor).bits == 32)`
///    - Exact LSB-first bit extraction, packing, and roundtrip!
/// 3. Full `proven mod` RUP verification (`al verify --auto` = 0 errors) and C11 `-std=c11 -Wpedantic -Werror` parity.
proven mod compiler.tests.t_packed_wire_codec

@packed(be)
pub struct H2FrameHdr {
    @bits(24) pub var length: u32
    pub var frameType: u8
    pub var flags: u8
    @bits(1) pub var reserved: u8
    @bits(31) pub var streamId: u32
}

@packed(le)
pub struct HwDescriptor {
    @bits(3) pub var mode: u8
    @bits(5) pub var prio: u8
    @bits(12) pub var tag: u16
    @bits(12) pub var len: u16
}

#assert(reflect.sizeOf(H2FrameHdr) == 9)
#assert(reflect.alignOf(H2FrameHdr) == 1)
#assert(reflect.layout(H2FrameHdr).bytes == 9)
#assert(reflect.layout(H2FrameHdr).bits == 72)
#assert(reflect.layout(H2FrameHdr).isPacked)

#assert(reflect.sizeOf(HwDescriptor) == 4)
#assert(reflect.alignOf(HwDescriptor) == 1)
#assert(reflect.layout(HwDescriptor).bytes == 4)
#assert(reflect.layout(HwDescriptor).bits == 32)
#assert(reflect.layout(HwDescriptor).isPacked)

test "RFC 9113 HTTP/2 9-byte @packed(be) header decodes & encodes bit-exact wire bytes" {
    expect(H2FrameHdr.wireSize == 9)
    // Wire bytes: length=0x01_23_45 (74565), frameType=0x01 (HEADERS), flags=0x05 (END_STREAM|END_HEADERS),
    // reserved=1 (MSB of byte 5 = 0x80), streamId=0x12_34_56_78 -> byte 5 = 0x92, byte 6 = 0x34, byte 7 = 0x56, byte 8 = 0x78
    let wire: Span<u8> = [0x01, 0x23, 0x45, 0x01, 0x05, 0x92, 0x34, 0x56, 0x78]
    let hdr: H2FrameHdr = H2FrameHdr.decode(wire)
    expect(hdr.length == 0x012345 && hdr.frameType == 1 && hdr.flags == 5)
    expect(hdr.reserved == 1 && hdr.streamId == 0x1234_5678)

    // Roundtrip encode at non-zero offset (at: 3) into a 16-byte buffer!
    var out = Span<u8>(stack: 16)
    hdr.encode(&out, at: 3)
    for i in 0..9 {
        expect(out[3 + i] == wire[i])
    }
    let back: H2FrameHdr = H2FrameHdr.decode(out, at: 3)
    expect(back.length == hdr.length && back.frameType == hdr.frameType && back.flags == hdr.flags)
    expect(back.reserved == hdr.reserved && back.streamId == hdr.streamId)
}

test "4-byte @packed(le) hardware descriptor packs & unpacks exact LSB-first bitfields" {
    expect(HwDescriptor.wireSize == 4)
    // mode=5 (0b101, bits 0..2), prio=22 (0b10110, bits 3..7) -> byte 0 = (22 << 3) | 5 = 0xB5
    // tag=0xABC (bits 8..19) -> byte 1 = 0xBC, byte 2 low nibble = 0xA
    // len=0xDEF (bits 20..31) -> byte 2 high nibble = 0xF (so byte 2 = 0xFA), byte 3 = 0xDE
    let wire: Span<u8> = [0xB5, 0xBC, 0xFA, 0xDE]
    let desc: HwDescriptor = HwDescriptor.decode(wire)
    expect(desc.mode == 5 && desc.prio == 22 && desc.tag == 0x0ABC && desc.len == 0x0DEF)

    // Roundtrip encode at offset 0 and offset 2!
    var out = Span<u8>(stack: 8)
    desc.encode(&out)
    expect(out[0] == 0xB5 && out[1] == 0xBC && out[2] == 0xFA && out[3] == 0xDE)
    desc.encode(&out, at: 2)
    expect(out[2] == 0xB5 && out[3] == 0xBC && out[4] == 0xFA && out[5] == 0xDE)
    let back: HwDescriptor = HwDescriptor.decode(out, at: 2)
    expect(back.mode == 5 && back.prio == 22 && back.tag == 0x0ABC && back.len == 0x0DEF)
}
