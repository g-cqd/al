/// Streaming JSON byte builder (port of `AemiJSON`'s `JSONByteWriter`/`JSONWriter`) and NDJSON (RFC 7464 / JSON Lines) framing.
/// Zero heap allocations; every write is bounds-contracted (`proven`).
///
/// ```al
/// var out = Span<u8>(stack: 32)
/// var p: usize = JSONBuilder.byte(&out, at: 0, '{')
/// p = JSONBuilder.key(&out, at: p, "n", comma: false)
/// p = JSONBuilder.uint64(&out, at: p, 42)
/// p = JSONBuilder.byte(&out, at: p, '}')
/// expect(p == 8 && Bytes.equals(out, at: 0, len: p, #"{"n":42}"#))
/// ```
proven mod al.std.encoding.json.builder

use al.std.core.bytes
use al.std.encoding.json.json
use al.std.encoding.json.json_string

/// Direct zero-allocation JSON serializer writing straight into a caller-provided `Span<u8>`.
/// Every method takes `(out, at: cursor)` and returns the new cursor, or `out.count + 1` on overflow.
pub struct JSONBuilder: Sendable {
    /// Appends raw ASCII literal bytes; returns `out.count + 1` if it does not fit.
    pub static fun raw(out: inout Span<u8>, at cursor: usize, _ literal: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if cursor > out.count || literal.count > out.count - cursor {
            return out.count + 1
        }
        for i in 0..literal.count {
            out[cursor + i] = literal[i]
        }
        cursor + literal.count
    }

    /// Appends a single byte (`{`, `}`, `[`, `]`, `,`, `:`); returns `out.count + 1` on overflow.
    pub static fun byte(out: inout Span<u8>, at cursor: usize, _ value: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if cursor >= out.count {
            return out.count + 1
        }
        out[cursor] = value
        cursor + 1
    }

    /// Appends `"` + escaped `src[0..length)` + `"`.
    pub static fun string(out: inout Span<u8>, at cursor: usize, _ src: Span<u8>, length n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= src.count && src.count <= 1_000_000_000 && cursor <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var o: usize = JSONBuilder.byte(&out, at: cursor, '"')
        if o > out.count {
            return out.count + 1
        }
        o = JSONString.appendEscaped(&out, at: o, src, length: n)
        if o > out.count {
            return out.count + 1
        }
        JSONBuilder.byte(&out, at: o, '"')
    }

    /// Appends an object key `"key":` (optionally prefixed with `,` when `comma` is true).
    pub static fun key(out: inout Span<u8>, at cursor: usize, _ name: Span<u8>, comma: bool) -> usize
    spec {
        effects no_alloc, no_recursion
        requires name.count <= 1_000_000_000 && cursor <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var o: usize = comma ? JSONBuilder.byte(&out, at: cursor, ',') : cursor
        o = JSONBuilder.string(&out, at: o, name, length: name.count)
        JSONBuilder.byte(&out, at: o, ':')
    }

    /// Appends an unsigned 64-bit decimal integer.
    pub static fun uint64(out: inout Span<u8>, at cursor: usize, _ value: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if cursor > out.count {
            return out.count + 1
        }
        let next: usize = Bytes.putDecimal(&out, at: cursor, value)
        next == cursor ? (out.count + 1) : next
    }

    /// Appends a signed 64-bit decimal integer (including `i64.min = -9223372036854775808`).
    pub static fun int64(out: inout Span<u8>, at cursor: usize, _ value: i64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if value >= 0 {
            return JSONBuilder.uint64(&out, at: cursor, value as u64)
        }
        var o: usize = JSONBuilder.byte(&out, at: cursor, '-')
        if o > out.count {
            return out.count + 1
        }
        let mag: u64 = value == (-9_223_372_036_854_775_807 - 1) ? 9_223_372_036_854_775_808 : ((0 - value) as u64)
        JSONBuilder.uint64(&out, at: o, mag)
    }

    /// Appends JSON boolean `true` or `false`.
    pub static fun boolean(out: inout Span<u8>, at cursor: usize, _ value: bool) -> usize
    spec {
        effects no_alloc, no_recursion
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if value {
            return JSONBuilder.raw(&out, at: cursor, "true")
        }
        JSONBuilder.raw(&out, at: cursor, "false")
    }

    /// Appends JSON `null`.
    pub static fun nullValue(out: inout Span<u8>, at cursor: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        JSONBuilder.raw(&out, at: cursor, "null")
    }

    /// Appends indentation (`2 * depth` spaces) for pretty-printed JSON.
    pub static fun indent(out: inout Span<u8>, at cursor: usize, depth: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000 && depth <= 1_024
        ensures result <= out.count + 1
    } {
        let spaces: usize = depth * 2
        if cursor > out.count || spaces > out.count - cursor {
            return out.count + 1
        }
        for i in 0..spaces {
            out[cursor + i] = ' '
        }
        cursor + spaces
    }

    /// Next newline-delimited JSON line in `buf[from..end)`: skips blank lines (`\r`/`\n`), returns `(lineStart << 32) | lineEnd`
    /// (with trailing `\r` stripped), or `0` when no non-empty line remains.
    pub static fun nextNDJSONLine(_ buf: Span<u8>, from start: usize, end limit: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        var s: usize = start
        while s < limit && (buf[s] == '\n' || buf[s] == '\r') invariant s >= start && s <= limit limit limit - s + 1 {
            s += 1
        }
        if s >= limit {
            return 0
        }
        var e: usize = s
        while e < limit && buf[e] != '\n' invariant e >= s && e <= limit limit limit - e + 1 {
            e += 1
        }
        var trimmed: usize = e
        if trimmed > s && buf[trimmed - 1] == '\r' {
            trimmed -= 1
        }
        ((s as u64) << 32) | (trimmed as u64)
    }
}

test "JSONBuilder serializes objects, strings, integers, booleans, nulls and splits NDJSON" {
    var out = Span<u8>(stack: 128)
    var o: usize = 0
    o = JSONBuilder.byte(&out, at: o, '{')
    o = JSONBuilder.key(&out, at: o, "id", comma: false)
    o = JSONBuilder.int64(&out, at: o, -42)
    o = JSONBuilder.key(&out, at: o, "ok", comma: true)
    o = JSONBuilder.boolean(&out, at: o, true)
    o = JSONBuilder.key(&out, at: o, "msg", comma: true)
    let txt: Span<u8> = "hi\n\"!"
    o = JSONBuilder.string(&out, at: o, txt, length: txt.count)
    o = JSONBuilder.byte(&out, at: o, '}')
    let want: Span<u8> = #"{"id":-42,"ok":true,"msg":"hi\n\"!"}"#
    let nd: Span<u8> = "{\"a\":1}\r\n\n{\"b\":2}\n"
    let l1: u64 = JSONBuilder.nextNDJSONLine(nd, from: 0, end: nd.count)
    let l2: u64 = JSONBuilder.nextNDJSONLine(nd, from: ((l1 & 0xFFFF_FFFF) as usize) + 2, end: nd.count)
    expect(o == want.count)
    expect(Bytes.equals(out, at: 0, len: o, want))
    expect((l1 >> 32) == 0)
    expect((l1 & 0xFFFF_FFFF) == 7)
    expect((l2 >> 32) == 10)
    expect((l2 & 0xFFFF_FFFF) == 17)
}
