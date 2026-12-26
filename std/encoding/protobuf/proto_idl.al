/// `al.std.encoding.protobuf.proto_idl` — Zero-allocation `.proto` v2/v3 textual IDL message &
/// field descriptor parser (`proven`, `no_alloc`, `no_recursion`), feeding parsed `ProtoFieldDesc`
/// arrays directly into `ProtoSchemaChecker` (`AemiProtobufSchema` parity).
///
/// ```al
/// expect(ProtoIDLStatus.ok == 0 && ProtoIDLStatus.syntaxError == 1)
/// ```
proven mod al.std.encoding.protobuf.proto_idl

use al.std.encoding.protobuf.schema
use al.std.encoding.protobuf.wire

/// Parse outcome codes returned by `ProtoIDLParser.parseMessage`.
pub struct ProtoIDLStatus: Sendable {
    /// Parsed cleanly (`0`).
    pub static let ok: u8 = 0
    /// Malformed `.proto` syntax (`1`).
    pub static let syntaxError: u8 = 1
    /// Caller's `outFields` span filled before EOF (`2`).
    pub static let bufferFull: u8 = 2
}

/// Summary returned by `ProtoIDLParser.parseMessage`.
pub struct ProtoIDLResult: Sendable {
    /// Parse status (`ProtoIDLStatus.*`).
    pub let status: u8
    /// Number of `ProtoFieldDesc` records written into `outFields[0..fieldCount)`.
    pub let fieldCount: usize

    /// `true` iff parsing succeeded cleanly.
    pub var isOk: bool { self.status == ProtoIDLStatus.ok }
}

/// Zero-allocation `.proto` textual message parser (`proven`, `no_alloc`, `no_recursion`).
pub struct ProtoIDLParser: Sendable {
    /// 64-bit FNV-1a hash of `src[start..end)` for canonical field-name tracking.
    private static fun hashSpan(_ src: Span<u8>, start: usize, end: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000
    } {
        var h: u64 = 14_695_981_039_346_656_037
        for i in start..end {
            h = (h ^ (src[i] as u64)) *% 1_099_511_628_211
        }
        h
    }

    /// Exact ASCII comparison of `src[start..end)` against `word`.
    private static fun eqWord(_ src: Span<u8>, start: usize, end: usize, _ word: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count
    } {
        if end -% start != word.count {
            return false
        }
        for i in 0..word.count {
            if src[start +% i] != word[i] {
                return false
            }
        }
        true
    }

    /// Maps a `.proto` scalar/message type name `src[start..end)` to its Protobuf wire type (`WireType.*`).
    pub static fun wireTypeForTypeName(_ src: Span<u8>, start: usize, end: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count
    } {
        if ProtoIDLParser.eqWord(src, start: start, end: end, "fixed64")
            || ProtoIDLParser.eqWord(src, start: start, end: end, "sfixed64")
            || ProtoIDLParser.eqWord(src, start: start, end: end, "double")
        {
            return WireType.fixed64
        }
        if ProtoIDLParser.eqWord(src, start: start, end: end, "fixed32")
            || ProtoIDLParser.eqWord(src, start: start, end: end, "sfixed32")
            || ProtoIDLParser.eqWord(src, start: start, end: end, "float")
        {
            return WireType.fixed32
        }
        if ProtoIDLParser.eqWord(src, start: start, end: end, "string")
            || ProtoIDLParser.eqWord(src, start: start, end: end, "bytes")
        {
            return WireType.lengthDelimited
        }
        WireType.varint
    }

    /// Returns `true` when `c` is ASCII whitespace (`SP`, `HTAB`, `LF`, `CR`).
    private static fun isSpace(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        c == ' ' || c == '\t' || c == '\n' || c == '\r'
    }

    /// Skips whitespace and `// ... \n` comments in `src[pos..end)`.
    private static fun skipWS(_ src: Span<u8>, from pos: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= end && end <= src.count && end <= 1_000_000
        ensures result >= pos && result <= end
    } {
        var p: usize = pos
        while p < end invariant p >= pos && p <= end limit (end -% p) +% 1 {
            let c: u8 = src[p]
            if ProtoIDLParser.isSpace(c) {
                p +%= 1
            } else if c == '/' && p +% 1 < end && src[p +% 1] == '/' {
                while p < end && src[p] != '\n' invariant p >= pos && p <= end limit (end -% p) +% 1 {
                    p +%= 1
                }
            } else {
                return p
            }
        }
        p
    }

    /// Returns `true` when `c` is a `.proto` identifier character (`[A-Za-z0-9_.]`).
    private static fun isIdentByte(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '.'
    }

    /// Scans an identifier token (`[A-Za-z0-9_.]`) starting at `pos`.
    private static fun scanIdent(_ src: Span<u8>, from pos: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= end && end <= src.count && end <= 1_000_000
        ensures result >= pos && result <= end
    } {
        var p: usize = pos
        while p < end && ProtoIDLParser.isIdentByte(src[p]) invariant p >= pos && p <= end limit (end -% p) +% 1 {
            p +%= 1
        }
        p
    }

    /// Parses an unsigned decimal `u32` at `src[pos..end)` into `outVal[0]`, returning end offset.
    private static fun parseU32(_ src: Span<u8>, from pos: usize, end: usize, outVal: inout Span<u32>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= end && end <= src.count && end <= 1_000_000 && outVal.count >= 1
        ensures result >= pos && result <= end
    } {
        var p: usize = pos
        var v: u64 = 0
        while p < end && src[p] >= '0' && src[p] <= '9' invariant p >= pos && p <= end limit (end -% p) +% 1 {
            if v < 600_000_000 {
                v = v *% 10 +% ((src[p] -% '0') as u64)
            }
            p +%= 1
        }
        outVal[0] = v as u32
        p
    }

    /// Parses a `reserved N;` statement starting right after `reserved`, returning next offset or `end +% 1`.
    private static fun parseReserved(
        _ src: Span<u8>,
        from pos: usize,
        end: usize,
        outFields: inout Span<ProtoFieldDesc>,
        countBuf: inout Span<usize>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= end && end <= src.count && end <= 1_000_000 && countBuf.count >= 1
        ensures result >= pos && result <= end +% 1
    } {
        let p: usize = ProtoIDLParser.skipWS(src, from: pos, end: end)
        var num = Span<u32>(stack: 1)
        num[0] = 0
        let p2: usize = ProtoIDLParser.parseU32(src, from: p, end: end, &num)
        if p2 == p {
            return end +% 1
        }
        let p3: usize = ProtoIDLParser.skipWS(src, from: p2, end: end)
        if p3 >= end || src[p3] != ';' {
            return end +% 1
        }
        let idx: usize = countBuf[0]
        if idx >= outFields.count {
            return end +% 1
        }
        outFields[idx] = ProtoFieldDesc(number: num[0], wireType: 0, nameHash: 0, isReserved: true)
        countBuf[0] = idx +% 1
        p3 +% 1
    }

    /// Parses `= <num>;` for a field already typed and named, emitting the descriptor and returning next offset.
    private static fun parseFieldTagAndEmit(
        _ src: Span<u8>,
        from afterName: usize,
        end: usize,
        wt: u8,
        nameHash: u64,
        outFields: inout Span<ProtoFieldDesc>,
        countBuf: inout Span<usize>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires afterName <= end && end <= src.count && end <= 1_000_000 && countBuf.count >= 1
        ensures result >= afterName && result <= end +% 1
    } {
        let eqPos: usize = ProtoIDLParser.skipWS(src, from: afterName, end: end)
        if eqPos >= end || src[eqPos] != '=' {
            return end +% 1
        }
        let numStart: usize = ProtoIDLParser.skipWS(src, from: eqPos +% 1, end: end)
        var num = Span<u32>(stack: 1)
        num[0] = 0
        let numEnd: usize = ProtoIDLParser.parseU32(src, from: numStart, end: end, &num)
        let semiPos: usize = ProtoIDLParser.skipWS(src, from: numEnd, end: end)
        let idx: usize = countBuf[0]
        if numEnd == numStart || semiPos >= end || src[semiPos] != ';' || idx >= outFields.count {
            return end +% 1
        }
        outFields[idx] = ProtoFieldDesc(number: num[0], wireType: wt, nameHash: nameHash, isReserved: false)
        countBuf[0] = idx +% 1
        semiPos +% 1
    }

    /// Parses one `[optional|repeated] <type> <name> = <num>;` field statement starting at `pos`.
    private static fun parseField(
        _ src: Span<u8>,
        from pos: usize,
        end: usize,
        outFields: inout Span<ProtoFieldDesc>,
        countBuf: inout Span<usize>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= end && end <= src.count && end <= 1_000_000 && countBuf.count >= 1
        ensures result >= pos && result <= end +% 1
    } {
        var tStart: usize = pos
        var tEnd: usize = ProtoIDLParser.scanIdent(src, from: tStart, end: end)
        if tEnd == tStart {
            return end +% 1
        }
        if ProtoIDLParser.eqWord(src, start: tStart, end: tEnd, "reserved") {
            return ProtoIDLParser.parseReserved(src, from: tEnd, end: end, &outFields, &countBuf)
        }
        if ProtoIDLParser.eqWord(src, start: tStart, end: tEnd, "optional") || ProtoIDLParser.eqWord(src, start: tStart, end: tEnd, "repeated") {
            tStart = ProtoIDLParser.skipWS(src, from: tEnd, end: end)
            tEnd = ProtoIDLParser.scanIdent(src, from: tStart, end: end)
            if tEnd == tStart {
                return end +% 1
            }
        }
        let nStart: usize = ProtoIDLParser.skipWS(src, from: tEnd, end: end)
        let nEnd: usize = ProtoIDLParser.scanIdent(src, from: nStart, end: end)
        if nEnd == nStart {
            return end +% 1
        }
        let wt: u8 = ProtoIDLParser.wireTypeForTypeName(src, start: tStart, end: tEnd)
        let nh: u64 = ProtoIDLParser.hashSpan(src, start: nStart, end: nEnd)
        ProtoIDLParser.parseFieldTagAndEmit(src, from: nEnd, end: end, wt: wt, nameHash: nh, &outFields, &countBuf)
    }

    /// Parses the `message Name {` header, returning the byte offset immediately after `{` or `length +% 1`.
    private static fun parseMessageHeader(_ src: Span<u8>, length: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires length <= src.count && length <= 1_000_000
        ensures result <= length +% 1
    } {
        let p0: usize = ProtoIDLParser.skipWS(src, from: 0, end: length)
        let kwEnd: usize = ProtoIDLParser.scanIdent(src, from: p0, end: length)
        if !ProtoIDLParser.eqWord(src, start: p0, end: kwEnd, "message") {
            return length +% 1
        }
        let nameStart: usize = ProtoIDLParser.skipWS(src, from: kwEnd, end: length)
        let nameEnd: usize = ProtoIDLParser.scanIdent(src, from: nameStart, end: length)
        let openPos: usize = ProtoIDLParser.skipWS(src, from: nameEnd, end: length)
        if nameEnd == nameStart || openPos >= length || src[openPos] != '{' {
            return length +% 1
        }
        openPos +% 1
    }

    /// Parses a `.proto` `message Name { ... }` block in `src[0..length)` into `outFields` for `ProtoSchemaChecker`.
    pub static fun parseMessage(_ src: Span<u8>, length: usize, outFields: inout Span<ProtoFieldDesc>) -> ProtoIDLResult
    spec {
        effects no_alloc, no_recursion
        requires length <= src.count && length <= 1_000_000
    } {
        let bodyStart: usize = ProtoIDLParser.parseMessageHeader(src, length: length)
        if bodyStart > length {
            return ProtoIDLResult(status: ProtoIDLStatus.syntaxError, fieldCount: 0)
        }
        var p: usize = bodyStart
        var countBuf = Span<usize>(stack: 1)
        countBuf[0] = 0
        for _ in 0..(length +% 1) invariant p <= length {
            p = ProtoIDLParser.skipWS(src, from: p, end: length)
            if p >= length {
                return ProtoIDLResult(status: ProtoIDLStatus.syntaxError, fieldCount: countBuf[0])
            }
            if src[p] == '}' {
                return ProtoIDLResult(status: ProtoIDLStatus.ok, fieldCount: countBuf[0])
            }
            let nextP: usize = ProtoIDLParser.parseField(src, from: p, end: length, &outFields, &countBuf)
            if nextP > length || nextP <= p {
                return ProtoIDLResult(status: ProtoIDLStatus.syntaxError, fieldCount: countBuf[0])
            }
            p = nextP
        }
        ProtoIDLResult(status: ProtoIDLStatus.syntaxError, fieldCount: countBuf[0])
    }
}

suite "al.std.encoding.protobuf.proto_idl — .proto IDL Parser -> ProtoSchemaChecker Pipeline" {
    test "parses .proto v1 & v2 messages and detects wire-breaking changes end-to-end" {
        let v1Src: Span<u8> = "message User {\n  uint64 id = 1;\n  string email = 2;\n  reserved 3;\n}\n"
        let v2Src: Span<u8> = "message User {\n  fixed64 id = 1;\n  string email = 2;\n  optional bool active = 4;\n}\n"
        var f1 = Span<ProtoFieldDesc>(stack: 8)
        var f2 = Span<ProtoFieldDesc>(stack: 8)
        let r1: ProtoIDLResult = ProtoIDLParser.parseMessage(v1Src, length: v1Src.count, &f1)
        let r2: ProtoIDLResult = ProtoIDLParser.parseMessage(v2Src, length: v2Src.count, &f2)
        expect(r1.isOk && r1.fieldCount == 3 && r2.isOk && r2.fieldCount == 3)
        var breaks = Span<ProtoBreakFinding>(stack: 8)
        let nBreaks: usize = ProtoSchemaChecker.checkBreakingChanges(f1, oldCount: r1.fieldCount, f2, newCount: r2.fieldCount, &breaks)
        // Field 1 changed uint64 (varint) -> fixed64 (wireType 1)!
        expect(nBreaks == 1)
        let b0: ProtoBreakFinding = breaks[0]
        expect(b0.kind == ProtoBreakKind.wireTypeChanged && b0.fieldNumber == 1)
    }
}
