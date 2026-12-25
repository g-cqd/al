/// End-to-End Test Suite for Swift-Style `Codable`, `Encodable`, and `Decodable` Synthesis (`proven`, zero-alloc fast paths).
///
/// Exercises:
/// - `: Codable`, `: Encodable`, `: Decodable` protocol synthesis across JSON, Protobuf, TOML, and YAML
/// - Zero-alloc pre-quoted `encodeJsonBytes` + single-pass O(N) `decodeJson` / `decodeProto` / `decodeToml` / `decodeTomlSection` / `decodeYaml`
/// - All numeric widths (`bool`, `i8..i64`, `u8..u64`, `f64`), `Substring`, optional fields (`T?`), nested `Codable` structs
/// - Typed `throws(CodingError)` failure modes (`invalidSyntax`, `missingKey`, `typeMismatch`, `integerOverflow`)
/// - Manual per-method override precedence and `0 allocs, 0 frees` under `--check-leaks`.
proven mod compiler.tests.t_swift_codable_suite

use al.std.core.bytes
use al.std.core.protocols
use al.std.encoding.codable
use al.std.text.substring

/// Full multi-type configuration record synthesized directly from Swift-style `: Codable`.
pub struct ServerConfig: Codable {
    @field(1) pub let port: u32
    @field(2) pub let drift: i64
    @field(3) pub let tls: bool
    @field(4) pub let timeout: f64
    @field(5) pub let host: Substring
    @field(6) pub let maxConn: u16
    @field(7) pub let priority: i8
}

/// Optional-field model verifying `T?` omit-on-encode, `null`/absent -> `nil`, and present round-trips.
pub struct OptProfile: Codable {
    pub let id: u64
    pub let retries: u32?
    pub let enabled: bool?
    pub let ratio: f64?
}

/// Nested `Codable` child struct.
pub struct GeoPoint: Codable, Equatable {
    @field(1) pub let x: i32
    @field(2) pub let y: i32
}

/// Outer struct containing a nested `Codable` struct field.
pub struct GeoEvent: Codable {
    @field(1) pub let seq: u64
    @field(2) pub let origin: GeoPoint
    @field(3) pub let ok: bool
}

/// Encode-only directional protocol conformance (`: Encodable`).
pub struct MetricSample: Encodable {
    pub let ts: u64
    pub let value: i64
}

/// Decode-only directional protocol conformance (`: Decodable`).
pub struct WirePeer: Decodable {
    pub let port: u16
    pub let keepalive: u32
    pub let enabled: bool
}

/// Manual per-method override: custom `encodeJsonBytes` wins while synthesized `decodeJson` / `encodeToml` / `decodeToml` remain active.
pub struct CustomTagged: Codable {
    pub let code: u32

    pub fun encodeJsonBytes(out: inout Span<u8>, at start: usize = 0) -> usize {
        var p: usize = JSONBuilder.raw(&out, at: start, b"{\"code\":")
        p = JSONBuilder.uint64(&out, at: p, (self.code +% 100) as u64)
        p = JSONBuilder.byte(&out, at: p, '}')
        p > out.count ? 0 : (p -% start)
    }
}

suite "Swift-Style Codable / Encodable / Decodable Synthesis (JSON, Protobuf, TOML, YAML)" {
    test "ServerConfig round-trips JSON, Protobuf, TOML (root + section) & YAML with zero heap allocations" {
        let cfg = ServerConfig(
            port: 8443,
            drift: -123_456,
            tls: true,
            timeout: 2.5,
            host: Substring.fromSpan(b"warp.example"),
            maxConn: 4096,
            priority: -5
        )

        // 1. JSON fast path (pre-quoted compile-time keys, zero heap)
        var jBuf = Span<u8>(stack: 256)
        let jLen: usize = cfg.encodeJsonBytes(&jBuf)
        expect(jLen > 40)
        let jDec: ServerConfig = try ServerConfig.decodeJson(jBuf[0..jLen])
        expect(jDec.port == 8443 && jDec.drift == -123_456 && jDec.tls)
        expect(jDec.timeout > 2.49 && jDec.timeout < 2.51)
        expect(jDec.host == b"warp.example" && jDec.maxConn == 4096 && jDec.priority == -5)

        // 2. Protobuf zero-index single-pass streaming fast path
        var pBuf = Span<u8>(stack: 256)
        let pLen: usize = cfg.encodeProto(&pBuf)
        expect(pLen > 16)
        let pDec: ServerConfig = try ServerConfig.decodeProto(pBuf, length: pLen)
        expect(pDec.port == 8443 && pDec.drift == -123_456 && pDec.tls)
        expect(pDec.timeout > 2.49 && pDec.timeout < 2.51)
        expect(pDec.host == b"warp.example" && pDec.maxConn == 4096 && pDec.priority == -5)

        // 3. TOML root + [section] fast path
        var tBuf = Span<u8>(stack: 256)
        let tLen: usize = cfg.encodeToml(&tBuf)
        expect(tLen > 40)
        let tDec: ServerConfig = try ServerConfig.decodeToml(tBuf[0..tLen])
        expect(tDec.port == 8443 && tDec.drift == -123_456 && tDec.tls)
        expect(tDec.host == b"warp.example" && tDec.maxConn == 4096 && tDec.priority == -5)

        let secDoc: Span<u8> = """
            [other]
            port = 1111
            [server]
            port = 9443
            drift = -9
            tls = false
            timeout = 1.25
            host = "edge.local"
            maxConn = 512
            priority = 3
            """
        let sDec: ServerConfig = try ServerConfig.decodeTomlSection(secDoc, section: b"server")
        expect(sDec.port == 9443 && sDec.drift == -9 && !sDec.tls)
        expect(sDec.host == b"edge.local" && sDec.maxConn == 512 && sDec.priority == 3)

        // 4. YAML fast path
        var yBuf = Span<u8>(stack: 256)
        let yLen: usize = cfg.encodeYaml(&yBuf)
        expect(yLen > 40)
        let yDec: ServerConfig = try ServerConfig.decodeYaml(yBuf[0..yLen])
        expect(yDec.port == 8443 && yDec.drift == -123_456 && yDec.tls)
        expect(yDec.host == b"warp.example" && yDec.maxConn == 4096 && yDec.priority == -5)
    }

    test "Optional fields, nested Codable structs, directional Encodable/Decodable & manual overrides work cleanly" {
        let pNil = OptProfile(id: 7, retries: nil, enabled: nil, ratio: nil)
        var j1 = Span<u8>(stack: 128)
        let n1: usize = pNil.encodeJsonBytes(&j1)
        expect(Bytes.equals(j1, at: 0, len: n1, b"{\"id\":7}"))
        let d1: OptProfile = try OptProfile.decodeJson(j1[0..n1])
        expect(d1.id == 7 && d1.retries == nil && d1.enabled == nil && d1.ratio == nil)

        let pFull = OptProfile(id: 9, retries: 3, enabled: true, ratio: 0.75)
        var j2 = Span<u8>(stack: 128)
        let n2: usize = pFull.encodeJsonBytes(&j2)
        let d2: OptProfile = try OptProfile.decodeJson(j2[0..n2])
        expect(d2.id == 9 && (d2.retries ?? 0) == 3 && (d2.enabled ?? false))
        let r2: f64 = d2.ratio ?? 0.0
        expect(r2 > 0.74 && r2 < 0.76)

        // Nested Codable struct over JSON + Protobuf
        let ev = GeoEvent(seq: 55, origin: GeoPoint(x: -12, y: 34), ok: true)
        var ej = Span<u8>(stack: 128)
        let ejLen: usize = ev.encodeJsonBytes(&ej)
        let evJ: GeoEvent = try GeoEvent.decodeJson(ej[0..ejLen])
        expect(evJ.seq == 55 && evJ.origin == GeoPoint(x: -12, y: 34) && evJ.ok)

        var ep = Span<u8>(stack: 128)
        let epLen: usize = ev.encodeProto(&ep)
        let evP: GeoEvent = try GeoEvent.decodeProto(ep, length: epLen)
        expect(evP.seq == 55 && evP.origin == GeoPoint(x: -12, y: 34) && evP.ok)

        // Directional Encodable + Decodable + manual override
        let m = MetricSample(ts: 1000, value: -5)
        var mb = Span<u8>(stack: 64)
        let mn: usize = m.encodeJsonBytes(&mb)
        expect(Bytes.equals(mb, at: 0, len: mn, b"{\"ts\":1000,\"value\":-5}"))

        let peerToml: Span<u8> = "[Peer]\nport = 51820\nkeepalive = 25\nenabled = true\n"
        let peer: WirePeer = try WirePeer.decodeTomlSection(peerToml, section: b"Peer")
        expect(peer.port == 51820 && peer.keepalive == 25 && peer.enabled)

        let ct = CustomTagged(code: 7)
        var cb = Span<u8>(stack: 64)
        let cn: usize = ct.encodeJsonBytes(&cb)
        expect(Bytes.equals(cb, at: 0, len: cn, b"{\"code\":107}"))
        let ctDec: CustomTagged = try CustomTagged.decodeJson(cb[0..cn])
        expect(ctDec.code == 107)
    }

    test "Typed CodingError catches missingKey, typeMismatch, integerOverflow & invalidSyntax cleanly" {
        var missingErr = false
        do {
            let _x: GeoPoint = try GeoPoint.decodeJson(b"{\"x\":1}")
        } catch e {
            missingErr = e == CodingError.missingKey
        }
        expect(missingErr)

        var typeErr = false
        do {
            let _x: GeoPoint = try GeoPoint.decodeJson(b"{\"x\":\"bad\",\"y\":2}")
        } catch e {
            typeErr = e == CodingError.typeMismatch
        }
        expect(typeErr)

        var ovfErr = false
        do {
            let _p: WirePeer = try WirePeer.decodeToml(b"port = 70000\nkeepalive = 25\nenabled = true\n")
        } catch e {
            ovfErr = e == CodingError.integerOverflow
        }
        expect(ovfErr)

        var synErr = false
        do {
            let _p: GeoPoint = try GeoPoint.decodeJson(b"{broken")
        } catch e {
            synErr = e == CodingError.invalidSyntax
        }
        expect(synErr)
    }
}
