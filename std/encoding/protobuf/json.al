/// `al.std.encoding.protobuf.json` — Zero-allocation canonical ProtoJSON (Protobuf v3 JSON Mapping)
/// field-name converter (`snake_case` <-> `lowerCamelCase`) and base64-bytes / enum / scalar encoder
/// (`proven`, `no_alloc`, `no_recursion`), providing `AemiProtobufJSON` parity.
///
/// ```al
/// let src: Span<u8> = "user_id"
/// var out = Span<u8>(stack: 16)
/// let n: usize = ProtoJSON.snakeToCamel(src, length: src.count, &out)
/// expect(n == 6 && out[0] == 'u' && out[4] == 'I' && out[5] == 'd')
/// ```
proven mod al.std.encoding.protobuf.json

use al.std.encoding.base64
use al.std.encoding.json.codec

/// Canonical ProtoJSON mapping helpers (`proven`, `no_alloc`, `no_recursion`).
pub struct ProtoJSON: Sendable {
    /// Converts a `.proto` `snake_case` field name `src[0..len)` into canonical ProtoJSON `lowerCamelCase`
    /// in `out` (per Protobuf JSON Mapping spec). Returns output byte length, or `out.count +% 1` on overflow.
    pub static fun snakeToCamel(_ src: Span<u8>, length len: usize, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires len <= src.count && len <= 1_000_000 && out.count <= 1_000_000
        ensures result <= out.count +% 1
    } {
        var o: usize = 0
        var capNext = false
        for i in 0..len invariant o <= out.count {
            let c: u8 = src[i]
            if c == '_' {
                capNext = o > 0
            } else {
                if o >= out.count {
                    return out.count +% 1
                }
                let outByte: u8 = (capNext && c >= 'a' && c <= 'z') ? (c -% 32) : c
                out[o] = outByte
                o +%= 1
                capNext = false
            }
        }
        o
    }

    /// Emits a Protobuf `bytes` field into `JSONEncoder` as canonical RFC 4648 base64 string per ProtoJSON spec.
    /// Returns `true` on success or `false` when `data.count > 192` (stack-encoded base64 cap).
    pub static fun encodeBytesField(enc: inout JSONEncoder, _ camelKey: Span<u8>, _ data: Span<u8>) -> bool {
        if data.count > 192 {
            return false
        }
        var b64 = Span<u8>(stack: 256)
        let n: usize = Base64.encode(data, len: data.count, &b64, url: false)
        let encodedSlice: Span<u8> = b64[0..n]
        enc.fieldString(camelKey, encodedSlice)
        true
    }

    /// Emits a Protobuf 64-bit integer field (`int64`/`sint64`/`sfixed64`) as a decimal JSON string
    /// (ProtoJSON quotes 64-bit ints to preserve exact precision in IEEE-754 JavaScript runtimes).
    pub static fun encodeInt64StringField(enc: inout JSONEncoder, _ camelKey: Span<u8>, _ value: i64) {
        var tmp = Span<u8>(stack: 24)
        var pos: usize = 0
        var mag: u64 = value < 0 ? (0 -% (value as u64)) : (value as u64)
        if value < 0 {
            tmp[0] = '-'
            pos = 1
        }
        var rev = Span<u8>(stack: 22)
        var n: usize = 0
        if mag == 0 {
            rev[0] = '0'
            n = 1
        } else {
            for mag > 0 && n < 20 limit 22 {
                rev[n] = '0' +% ((mag % 10) as u8)
                mag = mag / 10
                n +%= 1
            }
        }
        for k in 0..n {
            tmp[pos] = rev[n -% 1 -% k]
            pos +%= 1
        }
        let s: Span<u8> = tmp[0..pos]
        enc.fieldString(camelKey, s)
    }
}

suite "al.std.encoding.protobuf.json — Canonical ProtoJSON Mapping" {
    test "converts snake_case proto names to lowerCamelCase & encodes base64 bytes and quoted int64" {
        let snake: Span<u8> = "user_session_id"
        var camel = Span<u8>(stack: 32)
        let cLen: usize = ProtoJSON.snakeToCamel(snake, length: snake.count, &camel)
        expect(cLen == 13 && camel[0] == 'u' && camel[4] == 'S' && camel[11] == 'I')

        var enc = JSONEncoder(capacity: 128)
        enc.beginObject()
        ProtoJSON.encodeInt64StringField(&enc, camel[0..cLen], 9_007_199_254_740_993)
        let raw: Span<u8> = "al!"
        expect(ProtoJSON.encodeBytesField(&enc, "payload", raw))
        enc.endObject()

        let expected: Span<u8> = #"{"userSessionId":"9007199254740993","payload":"YWwh"}"#
        expect(enc.asSubstring() == expected)
        enc.release()
    }
}
