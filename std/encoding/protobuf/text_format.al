/// Protocol Buffers Text Format tokenizer, scalar/streaming `TextOutputStream` printer,
/// and wire-level descriptor schema checker (`proven`, zero-heap).
///
/// ```al
/// expect(ProtoTextFormat.isCompatibleWireType(descriptorType: 3, wireType: WireType.varint, repeated: false))
/// expect(!ProtoTextFormat.isCompatibleWireType(descriptorType: 9, wireType: WireType.varint, repeated: false))
/// ```
proven mod al.std.encoding.protobuf.text_format

use al.std.encoding.json.builder
use al.std.encoding.protobuf.wire
use al.std.text.text_stream

/// Protobuf text-format token kinds.
pub struct ProtoTextTokenKind: Sendable {
    /// End of input (`0`).
    pub static let eof: u32 = 0
    /// Malformed token (`1`).
    pub static let invalid: u32 = 1
    /// Identifier (`[A-Za-z_][A-Za-z0-9_]*`, `2`).
    pub static let identifier: u32 = 2
    /// Number literal (decimal, hex, signed, or float, `3`).
    pub static let number: u32 = 3
    /// Quoted string literal (`"..."` or `'...'`, `4`).
    pub static let string: u32 = 4
    /// Single punctuation character (`:`, `{`, `}`, `[`, `]`, `<`, `>`, `,`, `;`, `5`).
    pub static let punctuation: u32 = 5
}

/// One scanned Protobuf text-format token.
pub struct ProtoTextToken: Sendable {
    /// Token kind (`ProtoTextTokenKind.*`).
    pub let kind: u32
    /// Start byte offset in source buffer.
    pub let start: usize
    /// End byte offset (exclusive) in source buffer.
    pub let end: usize

    /// Zero-copy borrowed token bytes within `buf`.
    @inline(always) pub fun span(_ buf: Span<u8>) -> Span<u8>
    spec { effects no_alloc, no_recursion; requires self.start <= self.end && self.end <= buf.count } {
        buf[self.start..self.end]
    }
}

/// Protobuf Text Format lexer, scalar & `TextOutputStream` emitter, and wire-type schema rule validator.
pub struct ProtoTextFormat: Sendable {
    private static fun isSpace(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } { c == ' ' || c == '\t' || c == '\n' || c == '\r' }

    private static fun isIdentStart(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } { (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '_' }

    private static fun isIdentContinue(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } { ProtoTextFormat.isIdentStart(c) || (c >= '0' && c <= '9') }

    private static fun isPunct(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        switch c {
            case ':', '{', '}', '[', ']', '<', '>', ',', ';' { true }
            default { false }
        }
    }

    private static fun skipLineComment(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start < limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures result > start && result <= limit
    } {
        var p: usize = start + 1
        while p < limit && buf[p] != '\n' invariant p > start && p <= limit limit limit - p + 1 { p += 1 }
        p
    }

    private static fun skipTrivia(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= limit
    } {
        var p: usize = start
        while p < limit invariant p >= start && p <= limit limit limit - p + 1 {
            if ProtoTextFormat.isSpace(buf[p]) {
                p += 1
            } else if buf[p] == '#' {
                let next: usize = ProtoTextFormat.skipLineComment(buf, from: p, end: limit)
                guard next > p, next <= limit else { return limit }
                p = next
            } else { break }
        }
        p < start ? start : (p > limit ? limit : p)
    }

    private static fun scanQuoted(_ buf: Span<u8>, from start: usize, end limit: usize) -> ProtoTextToken
    spec { effects no_alloc, no_recursion; requires start < limit && limit <= buf.count && buf.count <= 1_000_000_000 } {
        let quote: u8 = buf[start]
        var p: usize = start + 1
        while p < limit invariant p > start && p <= limit limit limit - p + 1 {
            let c: u8 = buf[p]
            if c == '\n' || c == '\r' { return ProtoTextToken(kind: ProtoTextTokenKind.invalid, start: start, end: p) }
            if c == quote { return ProtoTextToken(kind: ProtoTextTokenKind.string, start: start, end: p + 1) }
            if c == '\\' {
                guard p + 1 < limit else { return ProtoTextToken(kind: ProtoTextTokenKind.invalid, start: start, end: limit) }
                p += 2
            } else { p += 1 }
        }
        ProtoTextToken(kind: ProtoTextTokenKind.invalid, start: start, end: limit)
    }

    private static fun isNumberByte(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (c >= '0' && c <= '9') || c == '.' || c == '+' || c == '-' || c == 'x' || c == 'X' || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
    }

    private static fun scanIdentOrNumber(_ buf: Span<u8>, from p: usize, end limit: usize) -> ProtoTextToken
    spec { effects no_alloc, no_recursion; requires p < limit && limit <= buf.count && buf.count <= 1_000_000_000 } {
        let c: u8 = buf[p]
        if ProtoTextFormat.isIdentStart(c) {
            var e: usize = p + 1
            while e < limit && ProtoTextFormat.isIdentContinue(buf[e]) invariant e > p && e <= limit limit limit - e + 1 { e += 1 }
            return ProtoTextToken(kind: ProtoTextTokenKind.identifier, start: p, end: e)
        }
        if (c >= '0' && c <= '9') || c == '-' || c == '.' {
            var e: usize = p + 1
            while e < limit && ProtoTextFormat.isNumberByte(buf[e]) invariant e > p && e <= limit limit limit - e + 1 { e += 1 }
            return ProtoTextToken(kind: ProtoTextTokenKind.number, start: p, end: e)
        }
        ProtoTextToken(kind: ProtoTextTokenKind.invalid, start: p, end: p + 1)
    }

    /// Scans the next Protobuf Text Format token at `buf[from..end)`, skipping whitespace and `#` line comments.
    pub static fun nextToken(_ buf: Span<u8>, from start: usize, end limit: usize) -> ProtoTextToken
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 } {
        let p: usize = ProtoTextFormat.skipTrivia(buf, from: start, end: limit)
        guard p < limit else { return ProtoTextToken(kind: ProtoTextTokenKind.eof, start: p, end: p) }
        let c: u8 = buf[p]
        if ProtoTextFormat.isPunct(c) { return ProtoTextToken(kind: ProtoTextTokenKind.punctuation, start: p, end: p + 1) }
        if c == '"' || c == '\'' { return ProtoTextFormat.scanQuoted(buf, from: p, end: limit) }
        ProtoTextFormat.scanIdentOrNumber(buf, from: p, end: limit)
    }

    /// Emits `fieldName: <int64>\n` in canonical protobuf text format.
    pub static fun writeIntField(out: inout Span<u8>, at cursor: usize, _ name: Span<u8>, value: i64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000 && name.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var o: usize = JSONBuilder.raw(&out, at: cursor, name)
        o = JSONBuilder.raw(&out, at: o, b": ")
        o = JSONBuilder.int64(&out, at: o, value)
        JSONBuilder.byte(&out, at: o, '\n')
    }

    /// Emits `fieldName: "<escaped>"\n` in canonical protobuf text format.
    pub static fun writeStringField(out: inout Span<u8>, at cursor: usize, _ name: Span<u8>, _ value: Span<u8>, length n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= value.count && value.count <= 1_000_000_000 && name.count <= 1_000_000_000
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var o: usize = JSONBuilder.raw(&out, at: cursor, name)
        o = JSONBuilder.raw(&out, at: o, b": ")
        o = JSONBuilder.string(&out, at: o, value, length: n)
        JSONBuilder.byte(&out, at: o, '\n')
    }

    /// Streams `fieldName: <int64>\n` directly into any `TextOutputStream` (`TextSpanSink`, `OutputRawSpan`, `String`, `File`; zero caller scratch!).
    pub static fun writeInt(to out: inout some TextOutputStream, _ name: Span<u8>, value: i64) -> bool
    spec { effects no_alloc, no_recursion } {
        var num = Span<u8>(stack: 24)
        let n: usize = TextFormatBuf.formatI64(value, into: &num)
        out.write(text: name) && out.write(text: b": ") && out.write(text: num[0..n]) && out.write(text: b"\n")
    }

    /// Streams `fieldName: "<escaped>"\n` directly into any `TextOutputStream` with zero caller scratch buffer.
    pub static fun writeString(to out: inout some TextOutputStream, _ name: Span<u8>, _ value: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        guard out.write(text: name), out.write(text: b": \"") else { return false }
        var esc = Span<u8>(stack: 8)
        for i in 0..value.count {
            let n: usize = JSONBuilder.string(&esc, at: 0, value[i..(i +% 1)], length: 1)
            guard n >= 2, n <= esc.count, out.write(text: esc[1..(n -% 1)]) else { return false }
        }
        out.write(text: b"\"\n")
    }

    /// Streams a nested message header `name {\n` directly into any `TextOutputStream`.
    pub static fun beginMessage(to out: inout some TextOutputStream, _ name: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        out.write(text: name) && out.write(text: b" {\n")
    }

    /// Streams a nested message close `}\n` directly into any `TextOutputStream`.
    pub static fun endMessage(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } { out.write(text: b"}\n") }

    private static fun isCompatibleScalar(descriptorType: u32, wireType: u8, repeated: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        let packed: bool = repeated && wireType == WireType.lengthDelimited
        switch descriptorType {
            case 1, 6, 16 { wireType == WireType.fixed64 || packed }
            case 2, 7, 15 { wireType == WireType.fixed32 || packed }
            default { descriptorType >= 3 && descriptorType <= 18 && (wireType == WireType.varint || packed) }
        }
    }

    /// Validates whether `wireType` is legal for a descriptor field of `descriptorType` (proto `FieldDescriptorProto.Type`:
    /// 1=double, 2=float, 3=int64, 4=uint64, 5=int32, 6=fixed64, 7=fixed32, 8=bool, 9=string, 10=group, 11=message,
    /// 12=bytes, 13=uint32, 14=enum, 15=sfixed32, 16=sfixed64, 17=sint32, 18=sint64). Packed repeated allows wire type 2.
    pub static fun isCompatibleWireType(descriptorType: u32, wireType: u8, repeated: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        switch descriptorType {
            case 9, 11, 12 { wireType == WireType.lengthDelimited }
            case 10 { wireType == WireType.startGroup }
            default { ProtoTextFormat.isCompatibleScalar(descriptorType: descriptorType, wireType: wireType, repeated: repeated) }
        }
    }
}

test "ProtoTextFormat tokenizes textproto, emits fields via Span & TextOutputStream, and validates descriptor wire types" {
    let src: Span<u8> = """
        # header
        id: 42
        name: "hi"
        """
    let t1: ProtoTextToken = ProtoTextFormat.nextToken(src, from: 0, end: src.count)
    let t2: ProtoTextToken = ProtoTextFormat.nextToken(src, from: t1.end, end: src.count)
    let t3: ProtoTextToken = ProtoTextFormat.nextToken(src, from: t2.end, end: src.count)
    let t4: ProtoTextToken = ProtoTextFormat.nextToken(src, from: t3.end, end: src.count)
    let t5: ProtoTextToken = ProtoTextFormat.nextToken(src, from: t4.end, end: src.count)
    let t6: ProtoTextToken = ProtoTextFormat.nextToken(src, from: t5.end, end: src.count)
    var out = Span<u8>(stack: 64)
    var o: usize = ProtoTextFormat.writeIntField(&out, at: 0, b"id", value: 42)
    o = ProtoTextFormat.writeStringField(&out, at: o, b"name", b"hi", length: 2)
    let want: Span<u8> = b"id: 42\nname: \"hi\"\n"
    expect(t1.kind == ProtoTextTokenKind.identifier && t1.span(src) == b"id" && t2.kind == ProtoTextTokenKind.punctuation)
    expect(t3.kind == ProtoTextTokenKind.number && t3.span(src) == b"42" && t4.span(src) == b"name" && t6.span(src) == b"\"hi\"")
    expect(o == want.count && out[0..o] == want)
    var sBuf = Span<u8>(stack: 64)
    var sink = TextSpanSink(buffer: sBuf)
    expect(ProtoTextFormat.writeInt(to: &sink, b"id", value: 42) && ProtoTextFormat.writeString(to: &sink, b"name", b"hi"))
    expect(sink.written == want)
    expect(ProtoTextFormat.isCompatibleWireType(descriptorType: 3, wireType: WireType.varint, repeated: false))
    expect(ProtoTextFormat.isCompatibleWireType(descriptorType: 3, wireType: WireType.lengthDelimited, repeated: true))
    expect(!ProtoTextFormat.isCompatibleWireType(descriptorType: 9, wireType: WireType.varint, repeated: false))
}
