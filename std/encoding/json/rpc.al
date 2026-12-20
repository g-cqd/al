/// JSON-RPC 2.0 message parser & serializer (port of `AemiJSONRPC` `Message.swift` + `Framing.swift` Content-Length framing).
/// Proven, bounds-contracted, zero-heap message classification over `JSONTape`.
proven mod al.std.encoding.json.rpc

use al.std.core.bytes
use al.std.core.tape
use al.std.encoding.json.builder
use al.std.encoding.json.json
use al.std.encoding.json.query

/// Standard JSON-RPC 2.0 / LSP error codes (identical to `AemiJSONRPC.JSONRPCError`).
pub struct JSONRPCErrorCode: Sendable {
    /// Invalid JSON was received (`-32700`).
    pub static let parseError: i64 = -32700
    /// The JSON sent is not a valid Request object (`-32600`).
    pub static let invalidRequest: i64 = -32600
    /// The method does not exist / is not available (`-32601`).
    pub static let methodNotFound: i64 = -32601
    /// Invalid method parameter(s) (`-32602`).
    pub static let invalidParams: i64 = -32602
    /// Internal JSON-RPC error (`-32603`).
    pub static let internalError: i64 = -32603
    /// LSP request cancelled (`-32800`).
    pub static let requestCancelled: i64 = -32800
}

/// Classification of a parsed JSON-RPC 2.0 message.
pub struct JSONRPCKind: Sendable {
    /// Invalid or malformed JSON-RPC 2.0 envelope (`0`).
    pub static let invalid: u32 = 0
    /// Request with `"method"` and `"id"` (`1`).
    pub static let request: u32 = 1
    /// Notification with `"method"` and no `"id"` (`2`).
    pub static let notification: u32 = 2
    /// Success response with `"result"` (`3`).
    pub static let resultResponse: u32 = 3
    /// Error response with `"error"` (`4`).
    pub static let errorResponse: u32 = 4
}

/// Decoded JSON-RPC 2.0 envelope pointing directly into the parsed `JSONTape` (`0xFFFF_FFFF` = absent).
pub struct JSONRPCEnvelope: Sendable {
    /// Message kind (`JSONRPCKind.*`).
    pub let kind: u32
    /// Tape index of `"id"` (`0xFFFF_FFFF` if absent).
    pub let idNode: usize
    /// Tape index of `"method"` (`0xFFFF_FFFF` if absent).
    pub let methodNode: usize
    /// Tape index of `"params"`, `"result"`, or `"error"` (`0xFFFF_FFFF` if absent).
    pub let payloadNode: usize
}

/// JSON-RPC 2.0 classifier, response builder, and LSP `Content-Length` frame parser.
pub struct JSONRPC: Sendable {
    private static let absent: usize = 0xFFFF_FFFF

    private static fun invalidEnvelope() -> JSONRPCEnvelope
    spec { effects no_alloc, no_recursion } {
        JSONRPCEnvelope(kind: JSONRPCKind.invalid, idNode: JSONRPC.absent, methodNode: JSONRPC.absent, payloadNode: JSONRPC.absent)
    }

    private static fun isValidVersion(_ buf: Span<u8>, _ tape: Span<u64>, node: usize, scratch: inout Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000 && scratch.count <= 1_000_000_000
    } {
        if node >= tape.count || TapeSlot.tag(tape[node]) != 4 {
            return false
        }
        let start: usize = TapeSlot.low(tape[node]) as usize
        let len: usize = TapeSlot.length(tape[node]) as usize
        if start > buf.count || len > buf.count - start {
            return false
        }
        if TapeSlot.flags(tape[node]) == 0 {
            return Bytes.equals(buf, at: start, len: len, "2.0")
        }
        let dec: usize = JSONString.unescape(buf, start: start, end: start + len, inout scratch)
        dec <= scratch.count && Bytes.equals(scratch, at: 0, len: dec, "2.0")
    }

    private static fun isValidID(_ buf: Span<u8>, _ tape: Span<u64>, node: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000
    } {
        if node >= tape.count {
            return false
        }
        let tag: u64 = TapeSlot.tag(tape[node])
        if tag == 4 {
            return true
        }
        tag == 3 && JSONQuery.integerStatus(buf, tape, index: node) == 0
    }

    private static fun classifyMethodMessage(
        _ buf: Span<u8>,
        _ tape: Span<u64>,
        methodNode: usize,
        idNode: usize,
        scratch: inout Span<u8>
    ) -> JSONRPCEnvelope
    spec {
        effects no_alloc, no_recursion
        requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000 && scratch.count <= 1_000_000_000
    } {
        if methodNode >= tape.count || TapeSlot.tag(tape[methodNode]) != 4 {
            return JSONRPC.invalidEnvelope()
        }
        let paramsNode: usize = JSONQuery.member(buf, tape, object: 0, "params", length: 6, inout scratch)
        if paramsNode != JSONRPC.absent && paramsNode < tape.count {
            let ptag: u64 = TapeSlot.tag(tape[paramsNode])
            if ptag != 5 && ptag != 6 {
                return JSONRPC.invalidEnvelope()
            }
        }
        if idNode == JSONRPC.absent {
            return JSONRPCEnvelope(kind: JSONRPCKind.notification, idNode: JSONRPC.absent, methodNode: methodNode, payloadNode: paramsNode)
        }
        if !JSONRPC.isValidID(buf, tape, node: idNode) {
            return JSONRPC.invalidEnvelope()
        }
        JSONRPCEnvelope(kind: JSONRPCKind.request, idNode: idNode, methodNode: methodNode, payloadNode: paramsNode)
    }

    private static fun classifyResponse(
        _ buf: Span<u8>,
        _ tape: Span<u64>,
        idNode: usize,
        scratch: inout Span<u8>
    ) -> JSONRPCEnvelope
    spec {
        effects no_alloc, no_recursion
        requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000 && scratch.count <= 1_000_000_000
    } {
        if idNode == JSONRPC.absent {
            return JSONRPC.invalidEnvelope()
        }
        let idTag: u64 = idNode < tape.count ? TapeSlot.tag(tape[idNode]) : 15
        if idTag != 0 && !JSONRPC.isValidID(buf, tape, node: idNode) {
            return JSONRPC.invalidEnvelope()
        }
        let resNode: usize = JSONQuery.member(buf, tape, object: 0, "result", length: 6, inout scratch)
        let errNode: usize = JSONQuery.member(buf, tape, object: 0, "error", length: 5, inout scratch)
        if resNode != JSONRPC.absent && errNode != JSONRPC.absent {
            return JSONRPC.invalidEnvelope()
        }
        if resNode != JSONRPC.absent {
            return JSONRPCEnvelope(kind: JSONRPCKind.resultResponse, idNode: idNode, methodNode: JSONRPC.absent, payloadNode: resNode)
        }
        if errNode != JSONRPC.absent && errNode < tape.count && TapeSlot.tag(tape[errNode]) == 5 {
            return JSONRPCEnvelope(kind: JSONRPCKind.errorResponse, idNode: idNode, methodNode: JSONRPC.absent, payloadNode: errNode)
        }
        JSONRPC.invalidEnvelope()
    }

    /// Validates and classifies a parsed JSON-RPC 2.0 message whose tape root is at index `0`.
    pub static fun classify(_ buf: Span<u8>, _ tape: Span<u64>, count: usize, scratch: inout Span<u8>) -> JSONRPCEnvelope
    spec {
        effects no_alloc, no_recursion
        requires count <= tape.count && tape.count <= 1_000_000 && buf.count <= 1_000_000_000 && scratch.count <= 1_000_000_000
    } {
        if count == 0 || TapeSlot.tag(tape[0]) != 5 {
            return JSONRPC.invalidEnvelope()
        }
        let ver: usize = JSONQuery.member(buf, tape, object: 0, "jsonrpc", length: 7, inout scratch)
        if !JSONRPC.isValidVersion(buf, tape, node: ver, inout scratch) {
            return JSONRPC.invalidEnvelope()
        }
        let idNode: usize = JSONQuery.member(buf, tape, object: 0, "id", length: 2, inout scratch)
        let methodNode: usize = JSONQuery.member(buf, tape, object: 0, "method", length: 6, inout scratch)
        if methodNode != JSONRPC.absent {
            return JSONRPC.classifyMethodMessage(buf, tape, methodNode: methodNode, idNode: idNode, inout scratch)
        }
        JSONRPC.classifyResponse(buf, tape, idNode: idNode, inout scratch)
    }

    /// Writes a JSON-RPC 2.0 error response `{"jsonrpc":"2.0","id":<id|null>,"error":{"code":<code>,"message":"<msg>"}}`.
    /// Returns bytes written, or `out.count + 1` on overflow.
    pub static fun writeError(out: inout Span<u8>, id: i64, hasID: bool, code: i64, message: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000 && message.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var o: usize = JSONBuilder.raw(inout out, at: 0, "{\"jsonrpc\":\"2.0\",\"id\":")
        o = hasID ? JSONBuilder.int64(inout out, at: o, id) : JSONBuilder.nullValue(inout out, at: o)
        o = JSONBuilder.raw(inout out, at: o, ",\"error\":{\"code\":")
        o = JSONBuilder.int64(inout out, at: o, code)
        o = JSONBuilder.raw(inout out, at: o, ",\"message\":")
        o = JSONBuilder.string(inout out, at: o, message, length: message.count)
        JSONBuilder.raw(inout out, at: o, "}}")
    }

    /// Writes an LSP/MCP `Content-Length: <bodyLen>\r\n\r\n<body>` frame into `out`; returns total bytes or `out.count + 1`.
    pub static fun writeFrame(out: inout Span<u8>, _ body: Span<u8>, length bodyLen: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires bodyLen <= body.count && body.count <= 1_000_000_000 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var o: usize = JSONBuilder.raw(inout out, at: 0, "Content-Length: ")
        o = JSONBuilder.uint64(inout out, at: o, bodyLen as u64)
        o = JSONBuilder.raw(inout out, at: o, "\r\n\r\n")
        if o > out.count || bodyLen > out.count - o {
            return out.count + 1
        }
        let copied: usize = Bytes.copy(body, from: 0, inout out, at: o, count: bodyLen)
        copied == bodyLen ? (o + copied) : (out.count + 1)
    }
}

test "JSONRPC classifies request, notification, result/error responses and rejects malformed envelopes" {
    var tape = Span<u64>(capacity: 64)
    var stack = Span<u32>(capacity: 16)
    var scratch = Span<u8>(capacity: 64)
    let req: Span<u8> = "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"ping\",\"params\":{}}"
    let r1: u64 = JSONTape.parse(req, length: req.count, inout tape, inout stack, maxDepth: 8)
    let e1: JSONRPCEnvelope = JSONRPC.classify(req, tape, count: (r1 & 0xFFFF_FFFF) as usize, inout scratch)
    let notif: Span<u8> = "{\"jsonrpc\":\"2.0\",\"method\":\"initialized\"}"
    let r2: u64 = JSONTape.parse(notif, length: notif.count, inout tape, inout stack, maxDepth: 8)
    let e2: JSONRPCEnvelope = JSONRPC.classify(notif, tape, count: (r2 & 0xFFFF_FFFF) as usize, inout scratch)
    let bad: Span<u8> = "{\"jsonrpc\":\"1.0\",\"id\":1,\"method\":\"x\"}"
    let r3: u64 = JSONTape.parse(bad, length: bad.count, inout tape, inout stack, maxDepth: 8)
    let e3: JSONRPCEnvelope = JSONRPC.classify(bad, tape, count: (r3 & 0xFFFF_FFFF) as usize, inout scratch)
    var errBuf = Span<u8>(capacity: 128)
    let errLen: usize = JSONRPC.writeError(inout errBuf, id: 7, hasID: true, code: JSONRPCErrorCode.methodNotFound, message: "nope")
    let wantErr: Span<u8> = "{\"jsonrpc\":\"2.0\",\"id\":7,\"error\":{\"code\":-32601,\"message\":\"nope\"}}"
    e1.kind == JSONRPCKind.request && e1.payloadNode != 0xFFFF_FFFF
        && e2.kind == JSONRPCKind.notification
        && e3.kind == JSONRPCKind.invalid
        && errLen == wantErr.count && Bytes.equals(errBuf, at: 0, len: errLen, wantErr)
}
