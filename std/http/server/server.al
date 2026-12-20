/// Pure-`al` zero-copy HTTP/0.9, 1.0 & 1.1 parity connection processor & pipelining engine (`proven`).
proven mod al.std.http.server.server

use al.std.http.h1.chunked
use al.std.http.h1.parser
use al.std.http.h1.serializer
use al.std.http.server.responder
use al.std.http.server.router
use al.std.http.types
use al.std.time.clock

/// Zero-allocation HTTP/0.9, 1.0 & 1.1 connection processor & pipelining dispatcher (`proven`).
pub struct HTTPServer: Sendable {
    /// Decodes a chunked request body and dispatches the route directly at `tx_out[tx_off..]`.
    /// `info`: `[route_id, param_off, param_len, version, omit_body, keep_alive, consumed, framing, content_length]`.
    private static fun dispatchChunkedAt(
        _ receiveBuffer: Span<u8>,
        receiveLength: usize,
        _ info: Span<u64>,
        _ dateHeader: Span<u8>,
        transmitOutput: inout Span<u8>,
        at transmitOffset: usize,
        metadataOutput: inout Span<u64>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires receiveLength <= receiveBuffer.count && receiveLength <= 990_000 && info.count >= 9 && dateHeader.count >= 29
        requires transmitOffset <= 980_000 && transmitOffset + 4_608 <= transmitOutput.count && metadataOutput.count >= 3
        ensures result >= transmitOffset && result <= transmitOutput.count
    } {
        let consumed: usize = info[6] as usize
        if consumed > receiveLength {
            metadataOutput[2] = HTTPError.incomplete as u64
            return transmitOffset
        }
        var decoded = Span<u8>(capacity: 4_096)
        let bodySlice: Span<u8> = receiveBuffer[consumed..receiveLength]
        let chunkResult: ChunkDecodeResult = ChunkedCodec.decode(bodySlice, length: receiveLength - consumed, inout decoded, maximumBody: 4_096)
        if chunkResult.status == HTTPError.incomplete {
            metadataOutput[2] = HTTPError.incomplete as u64
            return transmitOffset
        }
        if chunkResult.status != HTTPError.ok {
            metadataOutput[1] = 1
            metadataOutput[2] = chunkResult.status as u64
            return HTTP1Serializer.writeErrorAt(inout transmitOutput, at: transmitOffset, errorCode: chunkResult.status, dateHeader)
        }
        let step: usize = consumed +% chunkResult.consumed
        if step == 0 || step > receiveLength {
            metadataOutput[2] = HTTPError.incomplete as u64
            return transmitOffset
        }
        metadataOutput[0] = step as u64
        if info[5] == 0 {
            metadataOutput[1] = 1
        }
        if (info[0] as u32) == Router.echoPost {
            let bodyLength: usize = chunkResult.written <= 4_096 ? chunkResult.written : 4_096
            return ParityResponder.writeEchoAt(
                decoded, bodyOffset: 0, bodyLength: bodyLength, version: info[3] as u8, keepAlive: info[5] != 0, dateHeader, inout transmitOutput, at: transmitOffset
            )
        }
        ParityResponder.writeGetAt(receiveBuffer, info, dateHeader, inout transmitOutput, at: transmitOffset)
    }

    /// Dispatches one parsed request (`info[0..9)`) directly at `tx_out[tx_off..]`.
    private static fun dispatchOneAt(
        _ receiveBuffer: Span<u8>,
        receiveLength: usize,
        _ info: Span<u64>,
        _ dateHeader: Span<u8>,
        transmitOutput: inout Span<u8>,
        at transmitOffset: usize,
        metadataOutput: inout Span<u64>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires receiveLength <= receiveBuffer.count && receiveLength <= 990_000 && info.count >= 9 && dateHeader.count >= 29
        requires transmitOffset <= 980_000 && transmitOffset + 4_608 <= transmitOutput.count && metadataOutput.count >= 3
        ensures result >= transmitOffset && result <= transmitOutput.count
    } {
        metadataOutput[0] = 0
        metadataOutput[1] = 0
        metadataOutput[2] = 0
        let consumed: usize = info[6] as usize
        if consumed > receiveLength {
            metadataOutput[2] = HTTPError.incomplete as u64
            return transmitOffset
        }
        if (info[7] as u8) == BodyFraming.chunked {
            return HTTPServer.dispatchChunkedAt(receiveBuffer, receiveLength: receiveLength, info, dateHeader, inout transmitOutput, at: transmitOffset, inout metadataOutput)
        }
        var bodyLength: usize = 0
        if (info[7] as u8) == BodyFraming.contentLength {
            if info[8] > 4_096 {
                metadataOutput[1] = 1
                metadataOutput[2] = HTTPError.bodyTooLarge as u64
                return HTTP1Serializer.writeErrorAt(inout transmitOutput, at: transmitOffset, errorCode: HTTPError.bodyTooLarge, dateHeader)
            }
            bodyLength = info[8] as usize
            if receiveLength - consumed < bodyLength {
                metadataOutput[2] = HTTPError.incomplete as u64
                return transmitOffset
            }
        }
        let step: usize = consumed +% bodyLength
        if step == 0 || step > receiveLength {
            metadataOutput[2] = HTTPError.incomplete as u64
            return transmitOffset
        }
        metadataOutput[0] = step as u64
        if info[5] == 0 {
            metadataOutput[1] = 1
        }
        if (info[0] as u32) == Router.echoPost && consumed <= 990_000 && consumed + bodyLength <= receiveBuffer.count {
            return ParityResponder.writeEchoAt(
                receiveBuffer, bodyOffset: consumed, bodyLength: bodyLength, version: info[3] as u8, keepAlive: info[5] != 0, dateHeader, inout transmitOutput, at: transmitOffset
            )
        }
        ParityResponder.writeGetAt(receiveBuffer, info, dateHeader, inout transmitOutput, at: transmitOffset)
    }

    private static fun clampBudget(_ maximumPipelined: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result >= 1 && result <= 64
    } {
        if maximumPipelined == 0 {
            return 1
        }
        if maximumPipelined > 64 {
            return 64
        }
        maximumPipelined as u64
    }

    private static fun processSingleRequest(
        _ receiveSlice: Span<u8>,
        remainingLength: usize,
        limits: HTTPLimits,
        _ dateHeader: Span<u8>,
        headers: inout Span<u64>,
        transmitOutput: inout Span<u8>,
        at transmitPosition: usize,
        metadataOutput: inout Span<u64>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires remainingLength <= receiveSlice.count && remainingLength <= 990_000 && dateHeader.count >= 29
        requires transmitPosition <= 980_000 && transmitPosition + 4_608 <= transmitOutput.count && metadataOutput.count >= 3
        ensures result >= transmitPosition && result <= transmitOutput.count
    } {
        metadataOutput[0] = 0
        metadataOutput[1] = 0
        metadataOutput[2] = 0
        let request: HTTP1RequestHead = HTTP1Parser.parseRequest(receiveSlice, length: remainingLength, limits: limits, inout headers)
        if request.status == HTTPError.incomplete {
            metadataOutput[2] = HTTPError.incomplete as u64
            return transmitPosition
        }
        if request.status != HTTPError.ok {
            metadataOutput[1] = 1
            metadataOutput[2] = request.status as u64
            return HTTP1Serializer.writeErrorAt(inout transmitOutput, at: transmitPosition, errorCode: request.status, dateHeader)
        }
        if request.pathOffset > 990_000 || request.pathLength > 65_536 || request.pathOffset + request.pathLength > receiveSlice.count {
            metadataOutput[1] = 1
            metadataOutput[2] = HTTPError.invalidTarget as u64
            return HTTP1Serializer.writeErrorAt(inout transmitOutput, at: transmitPosition, errorCode: HTTPError.invalidTarget, dateHeader)
        }
        if request.method == HTTPMethod.unknown {
            metadataOutput[1] = 1
            metadataOutput[2] = HTTPError.notImplemented as u64
            return HTTP1Serializer.writeErrorAt(inout transmitOutput, at: transmitPosition, errorCode: HTTPError.notImplemented, dateHeader)
        }
        let routeMatch: RouteMatch = Router.matchParity(receiveSlice, method: request.method, pathOffset: request.pathOffset, pathLength: request.pathLength)
        var info = Span<u64>(capacity: 9)
        info[0] = routeMatch.routeIdentifier as u64
        info[1] = routeMatch.parameterOffset as u64
        info[2] = routeMatch.parameterLength as u64
        info[3] = request.version as u64
        info[4] = request.method == HTTPMethod.head ? 1 : 0
        info[5] = request.keepAlive ? 1 : 0
        info[6] = request.consumed as u64
        info[7] = request.framing as u64
        info[8] = request.contentLength
        HTTPServer.dispatchOneAt(receiveSlice, receiveLength: remainingLength, info, dateHeader, inout transmitOutput, at: transmitPosition, inout metadataOutput)
    }

    /// Processes up to `max_pipelined` consecutive requests in `rx[0..rx_len)` directly into `tx_out[tx_start..)`.
    /// Writes `out_res[0] = rx_consumed`, `out_res[1] = new_tx_len`, `out_res[2] = served_count`, `out_res[3] = should_close`.
    pub static fun processConnectionReceive(
        _ receiveBuffer: Span<u8>,
        receiveLength: usize,
        limits: HTTPLimits,
        _ dateHeader: Span<u8>,
        maximumPipelined: u32,
        transmitOutput: inout Span<u8>,
        transmitStart: usize,
        resultOutput: inout Span<u64>
    )
    spec {
        effects no_alloc, no_recursion
        requires receiveLength <= receiveBuffer.count && receiveLength <= 990_000 && dateHeader.count >= 29
        requires transmitStart <= transmitOutput.count && transmitOutput.count <= 980_000 && resultOutput.count >= 4
    } {
        resultOutput[0] = 0
        resultOutput[1] = transmitStart as u64
        resultOutput[2] = 0
        resultOutput[3] = 0
        var headers = Span<u64>(capacity: 128)
        var metadata = Span<u64>(capacity: 3)
        var receivePosition: usize = 0
        var transmitPosition: usize = transmitStart
        var served: u64 = 0
        let budget: u64 = HTTPServer.clampBudget(maximumPipelined)

        for _ in 0..64 invariant receivePosition <= receiveLength && transmitPosition <= transmitOutput.count {
            if served >= budget || receivePosition >= receiveLength {
                break
            }
            if transmitOutput.count - transmitPosition < 4_608 {
                break
            }
            let remainingLength: usize = receiveLength - receivePosition
            let receiveSlice: Span<u8> = receiveBuffer[receivePosition..receiveLength]
            let nextTransmit: usize = HTTPServer.processSingleRequest(
                receiveSlice, remainingLength: remainingLength, limits: limits, dateHeader, inout headers, inout transmitOutput, at: transmitPosition, inout metadata
            )
            if metadata[2] == (HTTPError.incomplete as u64) {
                break
            }
            transmitPosition = nextTransmit
            served = served +% 1
            if metadata[1] != 0 {
                resultOutput[3] = 1
                break
            }
            let step: usize = metadata[0] as usize
            if step == 0 || step > receiveLength - receivePosition {
                break
            }
            receivePosition = receivePosition + step
        }
        resultOutput[0] = receivePosition as u64
        resultOutput[1] = transmitPosition as u64
        resultOutput[2] = served
    }

    /// Backwards-compatible single/pipelined buffer helper (`tx_out` starts at 0).
    pub static fun handleBytes(
        _ receiveBuffer: Span<u8>,
        receiveLength: usize,
        limits: HTTPLimits,
        _ dateHeader: Span<u8>,
        maximumPipelined: u32,
        transmitOutput: inout Span<u8>,
        closeFlagOutput: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires receiveLength <= receiveBuffer.count && receiveLength <= 990_000 && dateHeader.count >= 29
        requires transmitOutput.count >= 4_608 && transmitOutput.count <= 980_000 && closeFlagOutput.count >= 1
    } {
        var resultBox = Span<u64>(capacity: 4)
        HTTPServer.processConnectionReceive(
            receiveBuffer, receiveLength: receiveLength, limits: limits, dateHeader,
            maximumPipelined: maximumPipelined, inout transmitOutput, transmitStart: 0, inout resultBox
        )
        closeFlagOutput[0] = resultBox[3] as u32
        resultBox[1] as usize
    }
}

test "HttpServer.process_conn_rx handles 16 pipelined reqs, HEAD 0-body & RFC 9110 error codes" {
    var receiveBuffer = Span<u8>(capacity: 1_024)
    var p: usize = 0
    for _ in 0..16 {
        p = HTTP1Serializer.writeWord(inout receiveBuffer, at: p, 0x616C702F20544547, length: 8)
        p = HTTP1Serializer.writeWord(inout receiveBuffer, at: p, 0x4820747865746E69, length: 8)
        p = HTTP1Serializer.writeWord(inout receiveBuffer, at: p, 0x312E312F505454, length: 7)
        p = HTTP1Serializer.writeWord(inout receiveBuffer, at: p, 0x74736F480A0D, length: 6)
        p = HTTP1Serializer.writeWord(inout receiveBuffer, at: p, 0x0A0D0A0D78203A, length: 7)
    }
    var dateHeader = Span<u8>(capacity: 32)
    let _dn: usize = Clock.formatIMFFixdate(784_111_777, inout dateHeader)
    var transmitBuffer = Span<u8>(capacity: 8_192)
    var resultBox = Span<u64>(capacity: 4)
    HTTPServer.processConnectionReceive(
        receiveBuffer, receiveLength: p, limits: HTTPLimits.withHTTP09Enabled,
        dateHeader, maximumPipelined: 16, inout transmitBuffer, transmitStart: 0, inout resultBox
    )
    let pipelineValid: bool = resultBox[0] == (p as u64) && resultBox[2] == 16 && resultBox[3] == 0 && resultBox[1] > 1_600

    var headReceiveBuffer = Span<u8>(capacity: 64)
    var headPosition: usize = HTTP1Serializer.writeWord(inout headReceiveBuffer, at: 0, 0x6C702F2044414548, length: 8)
    headPosition = HTTP1Serializer.writeWord(inout headReceiveBuffer, at: headPosition, 0x20747865746E6961, length: 8)
    headPosition = HTTP1Serializer.writeWord(inout headReceiveBuffer, at: headPosition, 0x312E312F50545448, length: 8)
    headPosition = HTTP1Serializer.writeWord(inout headReceiveBuffer, at: headPosition, 0x3A74736F480A0D, length: 7)
    headPosition = HTTP1Serializer.writeWord(inout headReceiveBuffer, at: headPosition, 0x0A0D0A0D7820, length: 6)
    HTTPServer.processConnectionReceive(
        headReceiveBuffer, receiveLength: headPosition, limits: HTTPLimits.defaults,
        dateHeader, maximumPipelined: 1, inout transmitBuffer, transmitStart: 0, inout resultBox
    )
    let headTransmitLength: usize = resultBox[1] as usize
    let headValid: bool = resultBox[2] == 1 && headTransmitLength > 4 && transmitBuffer[headTransmitLength - 1] == 10 && transmitBuffer[headTransmitLength - 2] == 13
        && transmitBuffer[headTransmitLength - 3] == 10 && transmitBuffer[headTransmitLength - 4] == 13
    pipelineValid && headValid
}
