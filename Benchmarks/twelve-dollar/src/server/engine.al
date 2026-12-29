/// Connection processor: std `HTTP1Parser` (RFC 9112 head parsing, smuggling defenses) feeding the challenge `Api` (`proven`).
proven mod src.server.engine

use al.std.http.h1.parser
use al.std.http.h1.serializer
use al.std.http.types
use src.app.api

private struct HeadValidation: Sendable {
    let err: u32
    let bodyLength: usize
}

/// Zero-allocation pipelined HTTP/1.x request dispatcher (`proven`, `no_alloc`, `no_recursion`).
pub struct Engine {
    private static fun validateHeadAndBody(
        request: HTTP1RequestHead, sliceCount: usize, remainingLength: usize
    ) -> HeadValidation
    spec { effects no_alloc, no_recursion } {
        guard request.status == HTTPError.ok else { return HeadValidation(err: request.status as u32, bodyLength: 0) }
        guard request.pathOffset <= sliceCount, request.pathLength <= sliceCount - request.pathOffset else {
            return HeadValidation(err: HTTPError.invalidTarget as u32, bodyLength: 0)
        }
        if request.framing == BodyFraming.chunked {
            return HeadValidation(err: HTTPError.unsupportedTransferEncoding as u32, bodyLength: 0)
        }
        if request.framing == BodyFraming.contentLength {
            guard request.contentLength <= 4_096 else { return HeadValidation(err: HTTPError.bodyTooLarge as u32, bodyLength: 0) }
            let bl = request.contentLength as usize
            guard request.consumed <= remainingLength, remainingLength - request.consumed >= bl else {
                return HeadValidation(err: HTTPError.incomplete as u32, bodyLength: 0)
            }
            return HeadValidation(err: HTTPError.ok as u32, bodyLength: bl)
        }
        HeadValidation(err: HTTPError.ok as u32, bodyLength: 0)
    }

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
    ) -> usize
    spec {
        effects io.clock, no_alloc, no_recursion
        requires metadataOutput.count >= 3 && appCtx.count >= 8 && work.count >= 38_144 && dateHeader.count >= 29
    } {
        metadataOutput[0] = 0
        metadataOutput[1] = 0
        metadataOutput[2] = 0
        let request: HTTP1RequestHead = HTTP1Parser.parseRequest(receiveSlice, length: remainingLength, limits: limits, &headers)
        let hv: HeadValidation = Engine.validateHeadAndBody(request: request, sliceCount: receiveSlice.count, remainingLength: remainingLength)
        if hv.err == (HTTPError.incomplete as u32) {
            metadataOutput[2] = HTTPError.incomplete as u64
            return transmitPosition
        }
        if hv.err != (HTTPError.ok as u32) {
            metadataOutput[1] = 1
            metadataOutput[2] = hv.err as u64
            return HTTP1Serializer.writeErrorAt(&transmitOutput, at: transmitPosition, errorCode: hv.err as u16, dateHeader)
        }
        let bodyLength: usize = hv.bodyLength
        let step: usize = request.consumed +% bodyLength
        if step == 0 || step > remainingLength {
            metadataOutput[2] = HTTPError.incomplete as u64
            return transmitPosition
        }
        metadataOutput[0] = step as u64
        if !request.keepAlive { metadataOutput[1] = 1 }
        var info = Span<u64>(stack: 8)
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
    )
    spec {
        effects io.clock, no_alloc, no_recursion
        requires resultOutput.count >= 4 && appCtx.count >= 8 && work.count >= 38_144 && dateHeader.count >= 29
        requires receiveLength <= receiveBuffer.count && transmitStart <= transmitOutput.count
    } {
        resultOutput[0] = 0
        resultOutput[1] = transmitStart as u64
        resultOutput[2] = 0
        resultOutput[3] = 0
        var headers = Span<u64>(stack: 128)
        var metadata = Span<u64>(stack: 3)
        var receivePosition: usize = 0
        var transmitPosition: usize = transmitStart
        var served: u64 = 0
        let budget: u64 = maximumPipelined == 0 ? 1 : (maximumPipelined > 64 ? 64 : (maximumPipelined as u64))
        for _ in 0..64 {
            if served >= budget || receivePosition >= receiveLength { break }
            if transmitPosition > transmitOutput.count || transmitOutput.count - transmitPosition < 4_608 { break }
            let remainingLength: usize = receiveLength - receivePosition
            let receiveSlice: Span<u8> = receiveBuffer[receivePosition..receiveLength]
            let nextTransmit: usize = Engine.processSingle(
                receiveSlice, remainingLength: remainingLength, limits: limits, dateHeader, &headers, &transmitOutput, at: transmitPosition, &metadata,
                appCtx, secret, &work
            )
            if metadata[2] == (HTTPError.incomplete as u64) { break }
            transmitPosition = nextTransmit
            served = served +% 1
            if metadata[1] != 0 {
                resultOutput[3] = 1
                break
            }
            let step = metadata[0] as usize
            if step == 0 || step > receiveLength - receivePosition { break }
            receivePosition = receivePosition +% step
        }
        resultOutput[0] = receivePosition as u64
        resultOutput[1] = transmitPosition as u64
        resultOutput[2] = served
    }
}

test "Engine processes pipelined HTTP/1.1 requests zero-alloc" {
    let req: Span<u8> = b"GET /missing HTTP/1.1\r\nHost: localhost\r\n\r\nGET /other HTTP/1.1\r\nHost: localhost\r\n\r\n"
    var tx = Span<u8>.allocate(count: 16_384)
    defer { tx.deallocate() }
    var work = Span<u8>.allocate(count: 40_960)
    defer { work.deallocate() }
    var ctx = Span<u64>(stack: 9)
    var res = Span<u64>(stack: 4)
    let date29: Span<u8> = b"Sun, 06 Nov 1994 08:49:37 GMT"
    Engine.processConnectionReceive(req, receiveLength: req.count, limits: HTTPLimits.defaults, date29, maximumPipelined: 16, &tx, transmitStart: 0, &res, ctx, b"secret", &work)
    expect(res[0] == (req.count as u64) && res[2] == 2 && res[3] == 0)
}
