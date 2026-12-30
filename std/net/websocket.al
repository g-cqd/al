/// RFC 6455 WebSocket Handshake (`Sec-WebSocket-Accept` via `al` SHA-1 + Base64)
/// & Frame Codec (`proven`, `no_alloc`, `no_recursion`, zero external deps).
///
/// Enforces every RFC 6455 §5.1–§5.5 wire invariant:
/// - Rejects non-zero RSV1/RSV2/RSV3 bits when no extension is negotiated.
/// - Enforces client-to-server `MASK == 1` and server-to-client `MASK == 0`.
/// - Enforces control frames (`opcode >= 8`) have `FIN == 1` and `payloadLength <= 125`.
/// - Rejects reserved opcodes (`3..7`, `11..15`) and non-minimal length encodings (`126` < 126, `127` < 65536 or bit 63 set).
///
/// ```al
/// expect(WebSocketOpcode.isValid(WebSocketOpcode.text) && !WebSocketOpcode.isValid(0x3))
/// ```
proven mod al.std.net.websocket

use al.std.encoding.base64
use al.std.text.string

/// RFC 6455 §5.2 WebSocket opcodes (`proven`).
pub struct WebSocketOpcode: Sendable {
    /// Continuation frame (`0x0`).
    pub static let continuation: u8 = 0x0
    /// UTF-8 text frame (`0x1`).
    pub static let text: u8 = 0x1
    /// Binary payload frame (`0x2`).
    pub static let binary: u8 = 0x2
    /// Connection Close control frame (`0x8`).
    pub static let close: u8 = 0x8
    /// Ping control frame (`0x9`).
    pub static let ping: u8 = 0x9
    /// Pong control frame (`0xA`).
    pub static let pong: u8 = 0xA

    /// Returns `true` iff `op` is a valid non-reserved RFC 6455 opcode (`0..2` or `8..10`).
    pub static fun isValid(_ op: u8) -> bool spec { effects no_alloc, no_recursion } {
        op <= 2 || (op >= 8 && op <= 10)
    }
}

/// Decoded RFC 6455 WebSocket frame header & payload offsets.
pub struct WebSocketFrame: Sendable {
    /// `true` when the RFC 6455 frame header passed all wire invariants.
    pub let ok: bool
    /// `true` when the `FIN` bit (`0x80`) marks the final fragment of a message.
    pub let fin: bool
    /// 4-bit frame opcode (see [[WebSocketOpcode]]).
    pub let opcode: u8
    /// `true` when the `MASK` bit (`0x80`) is set (mandatory for client-to-server frames).
    pub let masked: bool
    /// Byte offset of the 4-byte masking key inside the frame buffer (`0` when unmasked).
    pub let maskOffset: usize
    /// Byte offset where payload bytes begin inside the frame buffer.
    pub let payloadOffset: usize
    /// Byte length of the frame payload.
    pub let payloadLength: usize
    /// Total wire bytes occupied by the complete frame (`payloadOffset + payloadLength`).
    pub let frameBytes: usize
}

/// `al` RFC 6455 WebSocket handshake & framing engine (`proven`, zero heap).
pub struct WebSocket: Sendable {
    private static fun rotl32(_ x: u32, _ n: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires n >= 1 && n <= 31
    } {
        (x << n) | (x >> (32 -% n))
    }

    private static fun sha1Round(t: usize, b: u32, c: u32, d: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires t < 80
    } {
        if t < 20 {
            return ((b & c) | ((~b) & d)) +% 0x5A827999
        }
        if t < 40 {
            return (b ^ c ^ d) +% 0x6ED9EBA1
        }
        if t < 60 {
            return ((b & c) | (b & d) | (c & d)) +% 0x8F1BBCDC
        }
        (b ^ c ^ d) +% 0xCA62C1D6
    }

    /// FIPS 180-4 SHA-1 for RFC 6455 §1.3 `Sec-WebSocket-Accept` handshake key derivation (`len <= 119`).
    private static fun sha1Short(_ msg: Span<u8>, length: usize, digest20: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires length <= 119 && length <= msg.count && digest20.count >= 20
    } {
        var padded = Span<u8>(stack: 128)
        for i in 0..128 {
            padded[i] = 0
        }
        for i in 0..length {
            padded[i] = msg[i]
        }
        padded[length] = 0x80
        let totalBlocks: usize = length < 56 ? 1 : 2
        let bitLen: u64 = (length as u64) << 3
        let lenOff: usize = (totalBlocks * 64) -% 8
        for i in 0..8 {
            padded[lenOff +% i] = ((bitLen >> (((7 -% i) *% 8) as u64)) & 0xFF) as u8
        }

        var h0: u32 = 0x67452301
        var h1: u32 = 0xEFCDAB89
        var h2: u32 = 0x98BADCFE
        var h3: u32 = 0x10325476
        var h4: u32 = 0xC3D2E1F0
        var w = Span<u32>(stack: 80)
        for blk in 0..totalBlocks {
            let base: usize = blk * 64
            for i in 0..16 {
                let p: usize = base +% (i * 4)
                w[i] = ((padded[p] as u32) << 24) | ((padded[p + 1] as u32) << 16) | ((padded[p + 2] as u32) << 8) | (padded[p + 3] as u32)
            }
            for i in 16..80 {
                w[i] = WebSocket.rotl32(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1)
            }
            var a: u32 = h0
            var b: u32 = h1
            var c: u32 = h2
            var d: u32 = h3
            var e: u32 = h4
            for t in 0..80 {
                let tmp: u32 = WebSocket.rotl32(a, 5) +% WebSocket.sha1Round(t: t, b: b, c: c, d: d) +% e +% w[t]
                e = d
                d = c
                c = WebSocket.rotl32(b, 30)
                b = a
                a = tmp
            }
            h0 +%= a
            h1 +%= b
            h2 +%= c
            h3 +%= d
            h4 +%= e
        }
        var hs = Span<u32>(stack: 5)
        hs[0] = h0
        hs[1] = h1
        hs[2] = h2
        hs[3] = h3
        hs[4] = h4
        for i in 0..5 {
            let v: u32 = hs[i]
            digest20[i * 4] = ((v >> 24) & 0xFF) as u8
            digest20[i * 4 + 1] = ((v >> 16) & 0xFF) as u8
            digest20[i * 4 + 2] = ((v >> 8) & 0xFF) as u8
            digest20[i * 4 + 3] = (v & 0xFF) as u8
        }
    }

    /// Computes RFC 6455 §1.3 28-byte `Sec-WebSocket-Accept = Base64(SHA1(key24 || GUID))`.
    pub static fun computeAcceptKey(_ clientKey: Span<u8>, length: usize, acceptOut28: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires length == 24 && clientKey.count >= 24 && acceptOut28.count >= 28
    } {
        let guid: Span<u8> = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        var combined = Span<u8>(stack: 60)
        for i in 0..24 {
            combined[i] = clientKey[i]
        }
        for i in 0..36 {
            combined[24 + i] = guid[i]
        }
        var sha = Span<u8>(stack: 20)
        WebSocket.sha1Short(combined, length: 60, &sha)
        Base64.encode(sha[0..20], &acceptOut28)
    }

    /// Buffer-free RFC 6455 §1.3 `Sec-WebSocket-Accept` helper returning the 28-byte Base64 SHA-1 key as a `String`.
    /// Returns `nil` when `clientKey.count != 24` or contains invalid non-Base64/control bytes.
    pub static fun acceptKeyString(_ clientKey: Span<u8>) -> String? {
        if clientKey.count != 24 { return nil }
        for i in 0..24 {
            let b: u8 = clientKey[i]
            if b != '=' && Base64.value(b, url: false) == 64 { return nil }
        }
        var out28 = Span<u8>(stack: 28)
        let n: usize = WebSocket.computeAcceptKey(clientKey, length: 24, &out28)
        if n != 28 { return nil }
        var s = String(capacity: 28)
        s.appendBytes(out28[0..28])
        s
    }

    private static var failFrame: WebSocketFrame spec { effects no_alloc, no_recursion } {
        WebSocketFrame(ok: false, fin: false, opcode: 0, masked: false, maskOffset: 0, payloadOffset: 0, payloadLength: 0, frameBytes: 0)
    }

    private static fun decodePayloadLength(_ buf: Span<u8>, len7: u8, available: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires available >= 2 && available <= buf.count
    } {
        if len7 < 126 {
            return len7 as u64
        }
        if len7 == 126 {
            if available < 4 {
                return 0xFFFF_FFFF_FFFF_FFFF
            }
            let v: u64 = ((buf[2] as u64) << 8) | (buf[3] as u64)
            return v >= 126 ? v : 0xFFFF_FFFF_FFFF_FFFF
        }
        if available < 10 || (buf[2] & 0x80) != 0 {
            return 0xFFFF_FFFF_FFFF_FFFF
        }
        let hi: u64 = ((buf[2] as u64) << 56) | ((buf[3] as u64) << 48) | ((buf[4] as u64) << 40) | ((buf[5] as u64) << 32)
        let lo: u64 = ((buf[6] as u64) << 24) | ((buf[7] as u64) << 16) | ((buf[8] as u64) << 8) | (buf[9] as u64)
        let v: u64 = hi | lo
        v >= 65_536 ? v : 0xFFFF_FFFF_FFFF_FFFF
    }

    private static fun isValidFrameHeader(b0: u8, b1: u8, expectMasked: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        (b0 & 0x70) == 0 && WebSocketOpcode.isValid(b0 & 0x0F) && (((b1 & 0x80) != 0) == expectMasked)
    }

    private static fun isValidControlPayload(opcode: u8, fin: bool, payLen: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        if opcode < 8 {
            return true
        }
        fin && payLen <= 125 && !(opcode == WebSocketOpcode.close && payLen == 1)
    }

    /// Parses and validates one RFC 6455 WebSocket frame from `buf[0..available)`.
    /// `expectMasked` MUST be `true` on servers (client->server frames) and `false` on clients (server->client frames).
    pub static fun decodeFrame(_ buf: Span<u8>, available: usize, expectMasked: bool, maxPayload: usize) -> WebSocketFrame
    spec {
        effects no_alloc, no_recursion
        requires available <= buf.count && available <= 1_000_000 && maxPayload <= 1_000_000
    } {
        if available < 2 || !WebSocket.isValidFrameHeader(b0: buf[0], b1: buf[1], expectMasked: expectMasked) {
            return WebSocket.failFrame
        }
        let fin: bool = (buf[0] & 0x80) != 0
        let opcode: u8 = buf[0] & 0x0F
        let masked: bool = (buf[1] & 0x80) != 0
        let len7: u8 = buf[1] & 0x7F
        let payLen64: u64 = WebSocket.decodePayloadLength(buf, len7: len7, available: available)
        if payLen64 > (maxPayload as u64) || !WebSocket.isValidControlPayload(opcode: opcode, fin: fin, payLen: payLen64) {
            return WebSocket.failFrame
        }
        let maskOff: usize = 2 +% (len7 < 126 ? 0 : (len7 == 126 ? 2 : 8))
        let payOff: usize = maskOff +% (masked ? 4 : 0)
        let payLen = payLen64 as usize
        if payOff +% payLen > available {
            return WebSocket.failFrame
        }
        WebSocketFrame(ok: true, fin: fin, opcode: opcode, masked: masked, maskOffset: maskOff, payloadOffset: payOff, payloadLength: payLen, frameBytes: payOff +% payLen)
    }

    /// Scalar reference for RFC 6455 §5.3 4-byte XOR masking/unmasking (`src[srcOff..srcOff+len)` -> `dst[0..len)`).
    pub static fun applyMaskScalar(_ src: Span<u8>, at srcOff: usize, length: usize, _ maskKey: Span<u8>, at maskOff: usize, dst: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires srcOff <= 1_000_000 && length <= 1_000_000 && srcOff + length <= src.count && length <= dst.count
        requires maskOff <= 1_000_000 && maskOff + 4 <= maskKey.count
    } {
        for i in 0..length {
            dst[i] = src[srcOff +% i] ^ maskKey[maskOff +% (i & 3)]
        }
    }

    /// Single-proxy `@target(simd)` 64B/16B `Simd16<u8>` XOR masking/unmasking (`src[srcOff..srcOff+len)` -> `dst[0..len)`).
    /// Loads all 4 vectors before storing so overlapping/in-place spans remain bit-exact.
    pub @target(simd) static fun applyMask(_ src: Span<u8>, at srcOff: usize, length: usize, _ maskKey: Span<u8>, at maskOff: usize, dst: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires srcOff <= 1_000_000 && length <= 1_000_000 && srcOff + length <= src.count && length <= dst.count
        requires maskOff <= 1_000_000 && maskOff + 4 <= maskKey.count
    } {
        let m0: u8 = maskKey[maskOff]
        let m1: u8 = maskKey[maskOff +% 1]
        let m2: u8 = maskKey[maskOff +% 2]
        let m3: u8 = maskKey[maskOff +% 3]
        let vMask = Simd16<u8>.make(m0, m1, m2, m3, m0, m1, m2, m3, m0, m1, m2, m3, m0, m1, m2, m3)
        var i: usize = 0
        while i + 64 <= length invariant i <= length limit length - i {
            let c0 = Simd16<u8>.load(src, at: srcOff + i)
            let c1 = Simd16<u8>.load(src, at: srcOff + i + 16)
            let c2 = Simd16<u8>.load(src, at: srcOff + i + 32)
            let c3 = Simd16<u8>.load(src, at: srcOff + i + 48)
            (c0 ^ vMask).store(&dst, at: i)
            (c1 ^ vMask).store(&dst, at: i + 16)
            (c2 ^ vMask).store(&dst, at: i + 32)
            (c3 ^ vMask).store(&dst, at: i + 48)
            i += 64
        }
        while i + 16 <= length invariant i <= length limit length - i {
            (Simd16<u8>.load(src, at: srcOff + i) ^ vMask).store(&dst, at: i)
            i += 16
        }
        while i < length invariant i <= length limit 16 {
            dst[i] = src[srcOff + i] ^ maskKey[maskOff + (i & 3)]
            i += 1
        }
    }

    /// Single-proxy `@target(scalar)` fallback for `applyMask`.
    pub @target(scalar) static fun applyMask(_ src: Span<u8>, at srcOff: usize, length: usize, _ maskKey: Span<u8>, at maskOff: usize, dst: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires srcOff <= 1_000_000 && length <= 1_000_000 && srcOff + length <= src.count && length <= dst.count
        requires maskOff <= 1_000_000 && maskOff + 4 <= maskKey.count
    } {
        WebSocket.applyMaskScalar(src, at: srcOff, length: length, maskKey, at: maskOff, &dst)
    }

    /// Encodes one server-to-client (unmasked) or client-to-server (masked) RFC 6455 frame into `out[0..)`.
    pub static fun encodeFrame(
        out: inout Span<u8>, fin: bool, opcode: u8, masked: bool,
        _ maskKey4: Span<u8>, _ payload: Span<u8>, payLen: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires payLen <= 65_535 && payLen <= payload.count && maskKey4.count >= 4 && out.count >= 10 + payLen
    } {
        if !WebSocketOpcode.isValid(opcode) || !WebSocket.isValidControlPayload(opcode: opcode, fin: fin, payLen: payLen as u64) {
            return 0
        }
        out[0] = (fin ? 0x80 : 0x00) | (opcode & 0x0F)
        let mBit: u8 = masked ? 0x80 : 0x00
        var p: usize = 2
        if payLen < 126 {
            out[1] = mBit | (payLen as u8)
        } else {
            out[1] = mBit | 126
            out[2] = ((payLen >> 8) & 0xFF) as u8
            out[3] = (payLen & 0xFF) as u8
            p = 4
        }
        if masked {
            for i in 0..4 {
                out[p +% i] = maskKey4[i]
            }
            p +%= 4
            var payloadDst: Span<u8> = out[p..(p +% payLen)]
            WebSocket.applyMask(payload, at: 0, length: payLen, maskKey4, at: 0, &payloadDst)
        } else {
            for i in 0..payLen {
                out[p +% i] = payload[i]
            }
        }
        p +% payLen
    }
}

test "WebSocket matches official RFC 6455 §1.3 Sec-WebSocket-Accept vector & enforces masking, RSV & control-frame rules" {
    // Official RFC 6455 §1.3 test vector:
    // Sec-WebSocket-Key:    "dGhlIHNhbXBsZSBub25jZQ=="
    // Sec-WebSocket-Accept: "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="
    let key: Span<u8> = "dGhlIHNhbXBsZSBub25jZQ=="
    let expected: Span<u8> = "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="
    var accept = Span<u8>(stack: 28)
    let aLen: usize = WebSocket.computeAcceptKey(key, length: 24, &accept)
    var acceptOk: bool = aLen == 28
    for i in 0..28 {
        if accept[i] != expected[i] {
            acceptOk = false
        }
    }

    // Masked client->server TEXT frame round-trip
    var maskKey = Span<u8>(stack: 4)
    maskKey[0] = 0x37
    maskKey[1] = 0xFA
    maskKey[2] = 0x21
    maskKey[3] = 0x3D
    let msg: Span<u8> = "Hello-WS!"
    var wire = Span<u8>(stack: 64)
    var decoded = Span<u8>(stack: 64)
    let wLen: usize = WebSocket.encodeFrame(&wire, fin: true, opcode: WebSocketOpcode.text, masked: true, maskKey, msg, payLen: msg.count)
    let f: WebSocketFrame = WebSocket.decodeFrame(wire, available: wLen, expectMasked: true, maxPayload: 4096)
    WebSocket.applyMask(wire, at: f.payloadOffset, length: f.payloadLength, wire, at: f.maskOffset, &decoded)
    var msgOk: bool = f.ok && f.fin && f.opcode == 1 && f.payloadLength == 9
    for i in 0..9 {
        if decoded[i] != msg[i] {
            msgOk = false
        }
    }

    // Security rejections: unmasked client frame, non-zero RSV1, fragmented PING (FIN=0)
    let unmaskedRej: bool = !WebSocket.decodeFrame(wire, available: wLen, expectMasked: false, maxPayload: 4096).ok
    wire[0] |= 0x40 // RSV1 = 1
    let rsvRej: bool = !WebSocket.decodeFrame(wire, available: wLen, expectMasked: true, maxPayload: 4096).ok
    var badPing = Span<u8>(stack: 8)
    badPing[0] = 0x09
    badPing[1] = 0x80 // FIN=0 PING
    let fragPingRej: bool = !WebSocket.decodeFrame(badPing, available: 6, expectMasked: true, maxPayload: 4096).ok

    expect(acceptOk)
    expect(msgOk)
    expect(unmaskedRej)
    expect(rsvRej)
    expect(fragPingRej)
}

test "WebSocket round-trips 16-bit extended payload (160B) & rejects oversized frames and reserved opcodes" {
    var payload = Span<u8>(stack: 160)
    for i in 0..160 {
        payload[i] = ((i *% 7) & 0x7F) as u8
    }
    var maskKey = Span<u8>(stack: 4)
    maskKey[0] = 0x12
    maskKey[1] = 0x34
    maskKey[2] = 0x56
    maskKey[3] = 0x78
    var wire = Span<u8>(stack: 200)
    var decoded = Span<u8>(stack: 200)
    let wLen: usize = WebSocket.encodeFrame(&wire, fin: true, opcode: WebSocketOpcode.binary, masked: true, maskKey, payload, payLen: 160)
    let f: WebSocketFrame = WebSocket.decodeFrame(wire, available: wLen, expectMasked: true, maxPayload: 512)
    expect(f.ok && f.payloadLength == 160 && f.opcode == WebSocketOpcode.binary)
    WebSocket.applyMask(wire, at: f.payloadOffset, length: f.payloadLength, wire, at: f.maskOffset, &decoded)
    expect(decoded[0] == payload[0] && decoded[159] == payload[159])
    expect(!WebSocket.decodeFrame(wire, available: wLen, expectMasked: true, maxPayload: 64).ok)
    wire[0] = 0x83 // FIN=1, reserved non-control opcode 0x3
    expect(!WebSocket.decodeFrame(wire, available: wLen, expectMasked: true, maxPayload: 512).ok)
}
