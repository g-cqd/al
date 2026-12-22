safe mod src.server.engine

use al.std.http.h1.parser
use al.std.http.h1.serializer
use al.std.http.types
use src.app.api

/// Connection processor: std `HTTP1Parser` (RFC 9112 head parsing, smuggling defenses) feeding the challenge `Api`.
/// Mirrors `al.std.http.server.server.HTTPServer.processConnectionReceive` (pipelining, Content-Length bodies)
/// but dispatches to `Api.handle` instead of the parity responder.
pub struct Engine {
    private static fun processSingle(
        _ receiveSlice: Span<u8>,
        remainingLength: usize,
        limits: HTTPLimits,
        _ dateHeader: Span<u8>,
        headers: inout Span<u64>,
        transmitOutput: inout Span<u8>,
        at transmitPosition: usize,
        metadataOutput: inout Span<u64>,
        _ appCtx: Span<u64>,
        _ secret: Span<u8>,
        work: inout Span<u8>
    ) -> usize {
        metadataOutput[0] = 0
        metadataOutput[1] = 0
        metadataOutput[2] = 0
        let request: HTTP1RequestHead = HTTP1Parser.parseRequest(receiveSlice, length: remainingLength, limits: limits, &headers)
        if request.status == HTTPError.incomplete {
            metadataOutput[2] = HTTPError.incomplete as u64
            return transmitPosition
        }
        if request.status != HTTPError.ok {
            metadataOutput[1] = 1
            metadataOutput[2] = request.status as u64
            return HTTP1Serializer.writeErrorAt(&transmitOutput, at: transmitPosition, errorCode: request.status, dateHeader)
        }
        if request.pathOffset + request.pathLength > receiveSlice.count {
            metadataOutput[1] = 1
            metadataOutput[2] = HTTPError.invalidTarget as u64
            return HTTP1Serializer.writeErrorAt(&transmitOutput, at: transmitPosition, errorCode: HTTPError.invalidTarget, dateHeader)
        }
        if request.framing == BodyFraming.chunked {
            metadataOutput[1] = 1
            metadataOutput[2] = HTTPError.unsupportedTransferEncoding as u64
            return HTTP1Serializer.writeErrorAt(&transmitOutput, at: transmitPosition, errorCode: HTTPError.unsupportedTransferEncoding, dateHeader)
        }
        var bodyLength: usize = 0
        if request.framing == BodyFraming.contentLength {
            if request.contentLength > 4_096 {
                metadataOutput[1] = 1
                metadataOutput[2] = HTTPError.bodyTooLarge as u64
                return HTTP1Serializer.writeErrorAt(&transmitOutput, at: transmitPosition, errorCode: HTTPError.bodyTooLarge, dateHeader)
            }
            bodyLength = request.contentLength as usize
            if remainingLength - request.consumed < bodyLength {
                metadataOutput[2] = HTTPError.incomplete as u64
                return transmitPosition
            }
        }
        let step: usize = request.consumed + bodyLength
        if step == 0 || step > remainingLength {
            metadataOutput[2] = HTTPError.incomplete as u64
            return transmitPosition
        }
        metadataOutput[0] = step as u64
        if !request.keepAlive {
            metadataOutput[1] = 1
        }
        var info = Span<u64>(capacity: 8)
        info[0] = request.method as u64
        info[1] = request.pathOffset as u64
        info[2] = request.pathLength as u64
        info[3] = request.version as u64
        info[4] = request.keepAlive ? 1 : 0
        info[5] = request.consumed as u64
        info[6] = bodyLength as u64
        info[7] = request.headerCount as u64
        Api.handle(receiveSlice, info, headers, appCtx, secret, &work, dateHeader, &transmitOutput, at: transmitPosition)
    }

    /// Processes up to `maximumPipelined` consecutive requests in `receiveBuffer[0..receiveLength)` into `transmitOutput[transmitStart..)`.
    /// `resultOutput = [rx_consumed, new_tx_len, served_count, should_close]`.
    pub static fun processConnectionReceive(
        _ receiveBuffer: Span<u8>,
        receiveLength: usize,
        limits: HTTPLimits,
        _ dateHeader: Span<u8>,
        maximumPipelined: u32,
        transmitOutput: inout Span<u8>,
        transmitStart: usize,
        resultOutput: inout Span<u64>,
        _ appCtx: Span<u64>,
        _ secret: Span<u8>,
        work: inout Span<u8>
    ) {
        resultOutput[0] = 0
        resultOutput[1] = transmitStart as u64
        resultOutput[2] = 0
        resultOutput[3] = 0
        var headers = Span<u64>(capacity: 128)
        var metadata = Span<u64>(capacity: 3)
        var receivePosition: usize = 0
        var transmitPosition: usize = transmitStart
        var served: u64 = 0
        let budget: u64 = maximumPipelined == 0 ? 1 : (maximumPipelined > 64 ? 64 : (maximumPipelined as u64))
        for _ in 0..64 {
            if served >= budget || receivePosition >= receiveLength {
                break
            }
            if transmitOutput.count - transmitPosition < 4_608 {
                break
            }
            let remainingLength: usize = receiveLength - receivePosition
            let receiveSlice: Span<u8> = receiveBuffer[receivePosition..receiveLength]
            let nextTransmit: usize = Engine.processSingle(
                receiveSlice, remainingLength: remainingLength, limits: limits, dateHeader, &headers, &transmitOutput, at: transmitPosition, &metadata,
                appCtx, secret, &work
            )
            if metadata[2] == (HTTPError.incomplete as u64) {
                break
            }
            transmitPosition = nextTransmit
            served = served + 1
            if metadata[1] != 0 {
                resultOutput[3] = 1
                break
            }
            let step = metadata[0] as usize
            if step == 0 || step > receiveLength - receivePosition {
                break
            }
            receivePosition = receivePosition + step
        }
        resultOutput[0] = receivePosition as u64
        resultOutput[1] = transmitPosition as u64
        resultOutput[2] = served
    }
}
