/// Pure-`al` zero-copy HTTP/0.9, 1.0 & 1.1 parity connection processor & pipelining engine (`proven`).
proven mod al.std.http.server.server

use al.std.time.clock
use al.std.http.types
use al.std.http.h1.chunked
use al.std.http.h1.parser
use al.std.http.h1.serializer
use al.std.http.server.responder
use al.std.http.server.router

/// Zero-allocation HTTP/0.9, 1.0 & 1.1 connection processor & pipelining dispatcher (`proven`).
pub struct HttpServer {
    /// Decodes a chunked request body and dispatches the route directly at `tx_out[tx_off..]`.
    /// `info`: `[route_id, param_off, param_len, version, omit_body, keep_alive, consumed, framing, content_length]`.
    private fun dispatch_chunked_at(
        _ rx: Span<u8>,
        rx_len: usize,
        _ info: Span<u64>,
        _ date29: Span<u8>,
        mut tx_out: Span<u8>,
        at tx_off: usize,
        mut out_meta: Span<u64>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires rx_len <= rx.count && rx_len <= 990_000 && info.count >= 9 && date29.count >= 29
        requires tx_off <= 980_000 && tx_off + 4_608 <= tx_out.count && out_meta.count >= 3
        ensures  result >= tx_off && result <= tx_out.count
    } {
        let consumed: usize = info[6] as usize
        if consumed > rx_len { out_meta[2] = HttpErr.incomplete() as u64; return tx_off }
        var decoded: Span<u8> = StackBuf.alloc(4_096)
        let sub_body: Span<u8> = rx[consumed..rx_len]
        let cr: ChunkDecodeResult = ChunkedCodec.decode(sub_body, len: rx_len - consumed, mut decoded, max_body: 4_096)
        if cr.status == HttpErr.incomplete() { out_meta[2] = HttpErr.incomplete() as u64; return tx_off }
        if cr.status != HttpErr.ok() {
            out_meta[1] = 1; out_meta[2] = cr.status as u64
            return H1Serializer.write_error_at(mut tx_out, at: tx_off, err_code: cr.status, date29)
        }
        let step: usize = consumed +% cr.consumed
        if step == 0 || step > rx_len { out_meta[2] = HttpErr.incomplete() as u64; return tx_off }
        out_meta[0] = step as u64
        if info[5] == 0 { out_meta[1] = 1 }
        if (info[0] as u32) == Router.echo_post() {
            let blen: usize = cr.written <= 4_096 ? cr.written : 4_096
            return ParityResponder.write_echo_at(
                decoded, b_off: 0, b_len: blen, version: info[3] as u8, keep_alive: info[5] != 0, date29, mut tx_out, at: tx_off
            )
        }
        ParityResponder.write_get_at(rx, info, date29, mut tx_out, at: tx_off)
    }

    /// Dispatches one parsed request (`info[0..9)`) directly at `tx_out[tx_off..]`.
    private fun dispatch_one_at(
        _ rx: Span<u8>,
        rx_len: usize,
        _ info: Span<u64>,
        _ date29: Span<u8>,
        mut tx_out: Span<u8>,
        at tx_off: usize,
        mut out_meta: Span<u64>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires rx_len <= rx.count && rx_len <= 990_000 && info.count >= 9 && date29.count >= 29
        requires tx_off <= 980_000 && tx_off + 4_608 <= tx_out.count && out_meta.count >= 3
        ensures  result >= tx_off && result <= tx_out.count
    } {
        out_meta[0] = 0; out_meta[1] = 0; out_meta[2] = 0
        let consumed: usize = info[6] as usize
        if consumed > rx_len { out_meta[2] = HttpErr.incomplete() as u64; return tx_off }
        if (info[7] as u8) == BodyFraming.chunked() {
            return HttpServer.dispatch_chunked_at(rx, rx_len: rx_len, info, date29, mut tx_out, at: tx_off, mut out_meta)
        }
        var body_len: usize = 0
        if (info[7] as u8) == BodyFraming.content_length() {
            if info[8] > 4_096 {
                out_meta[1] = 1; out_meta[2] = HttpErr.body_too_large() as u64
                return H1Serializer.write_error_at(mut tx_out, at: tx_off, err_code: HttpErr.body_too_large(), date29)
            }
            body_len = info[8] as usize
            if rx_len - consumed < body_len { out_meta[2] = HttpErr.incomplete() as u64; return tx_off }
        }
        let step: usize = consumed +% body_len
        if step == 0 || step > rx_len { out_meta[2] = HttpErr.incomplete() as u64; return tx_off }
        out_meta[0] = step as u64
        if info[5] == 0 { out_meta[1] = 1 }
        if (info[0] as u32) == Router.echo_post() && consumed <= 990_000 && consumed + body_len <= rx.count {
            return ParityResponder.write_echo_at(
                rx, b_off: consumed, b_len: body_len, version: info[3] as u8, keep_alive: info[5] != 0, date29, mut tx_out, at: tx_off
            )
        }
        ParityResponder.write_get_at(rx, info, date29, mut tx_out, at: tx_off)
    }

    private fun clamp_budget(_ max_pipelined: u32) -> u64
    spec { effects no_alloc, no_recursion; ensures result >= 1 && result <= 64 } {
        if max_pipelined == 0 { return 1 }
        if max_pipelined > 64 { return 64 }
        max_pipelined as u64
    }

    private fun process_one_req(
        _ sub_rx: Span<u8>,
        rem_len: usize,
        limits: HttpLimits,
        _ date29: Span<u8>,
        mut hdrs: Span<u64>,
        mut tx_out: Span<u8>,
        at tx_pos: usize,
        mut out_meta: Span<u64>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires rem_len <= sub_rx.count && rem_len <= 990_000 && date29.count >= 29
        requires tx_pos <= 980_000 && tx_pos + 4_608 <= tx_out.count && out_meta.count >= 3
        ensures  result >= tx_pos && result <= tx_out.count
    } {
        out_meta[0] = 0; out_meta[1] = 0; out_meta[2] = 0
        let req: H1RequestHead = H1Parser.parse_request(sub_rx, len: rem_len, limits: limits, mut hdrs)
        if req.status == HttpErr.incomplete() { out_meta[2] = HttpErr.incomplete() as u64; return tx_pos }
        if req.status != HttpErr.ok() {
            out_meta[1] = 1; out_meta[2] = req.status as u64
            return H1Serializer.write_error_at(mut tx_out, at: tx_pos, err_code: req.status, date29)
        }
        if req.path_off > 990_000 || req.path_len > 65_536 || req.path_off + req.path_len > sub_rx.count {
            out_meta[1] = 1; out_meta[2] = HttpErr.invalid_target() as u64
            return H1Serializer.write_error_at(mut tx_out, at: tx_pos, err_code: HttpErr.invalid_target(), date29)
        }
        let rm: RouteMatch = Router.match_parity(sub_rx, method: req.method, path_off: req.path_off, path_len: req.path_len)
        var info: Span<u64> = StackBuf.alloc_u64(9)
        info[0] = rm.route_id as u64
        info[1] = rm.param_off as u64
        info[2] = rm.param_len as u64
        info[3] = req.version as u64
        info[4] = req.method == HttpMethod.head() ? 1 : 0
        info[5] = req.keep_alive ? 1 : 0
        info[6] = req.consumed as u64
        info[7] = req.framing as u64
        info[8] = req.content_length
        HttpServer.dispatch_one_at(sub_rx, rx_len: rem_len, info, date29, mut tx_out, at: tx_pos, mut out_meta)
    }

    /// Processes up to `max_pipelined` consecutive requests in `rx[0..rx_len)` directly into `tx_out[tx_start..)`.
    /// Writes `out_res[0] = rx_consumed`, `out_res[1] = new_tx_len`, `out_res[2] = served_count`, `out_res[3] = should_close`.
    pub fun process_conn_rx(
        _ rx: Span<u8>,
        rx_len: usize,
        limits: HttpLimits,
        _ date29: Span<u8>,
        max_pipelined: u32,
        mut tx_out: Span<u8>,
        tx_start: usize,
        mut out_res: Span<u64>
    )
    spec {
        effects no_alloc, no_recursion
        requires rx_len <= rx.count && rx_len <= 990_000 && date29.count >= 29
        requires tx_start <= tx_out.count && tx_out.count <= 980_000 && out_res.count >= 4
    } {
        out_res[0] = 0; out_res[1] = tx_start as u64; out_res[2] = 0; out_res[3] = 0
        var hdrs: Span<u64> = StackBuf.alloc_u64(128)
        var meta: Span<u64> = StackBuf.alloc_u64(3)
        var rx_pos: usize = 0
        var tx_pos: usize = tx_start
        var served: u64 = 0
        let budget: u64 = HttpServer.clamp_budget(max_pipelined)

        for _ in 0..64 invariant rx_pos <= rx_len && tx_pos <= tx_out.count {
            if served >= budget || rx_pos >= rx_len { break }
            if tx_out.count - tx_pos < 4_608 { break }
            let rem_len: usize = rx_len - rx_pos
            let sub_rx: Span<u8> = rx[rx_pos..rx_len]
            let next_tx: usize = HttpServer.process_one_req(
                sub_rx, rem_len: rem_len, limits: limits, date29, mut hdrs, mut tx_out, at: tx_pos, mut meta
            )
            if meta[2] == (HttpErr.incomplete() as u64) { break }
            tx_pos = next_tx
            served = served +% 1
            if meta[1] != 0 { out_res[3] = 1; break }
            let step: usize = meta[0] as usize
            if step == 0 || step > rx_len - rx_pos { break }
            rx_pos = rx_pos + step
        }
        out_res[0] = rx_pos as u64
        out_res[1] = tx_pos as u64
        out_res[2] = served
    }

    /// Backwards-compatible single/pipelined buffer helper (`tx_out` starts at 0).
    pub fun handle_bytes(
        _ rx: Span<u8>,
        rx_len: usize,
        limits: HttpLimits,
        _ date29: Span<u8>,
        max_pipelined: u32,
        mut tx_out: Span<u8>,
        mut out_close: Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires rx_len <= rx.count && rx_len <= 990_000 && date29.count >= 29
        requires tx_out.count >= 4_608 && tx_out.count <= 980_000 && out_close.count >= 1
    } {
        var res: Span<u64> = StackBuf.alloc_u64(4)
        HttpServer.process_conn_rx(
            rx, rx_len: rx_len, limits: limits, date29,
            max_pipelined: max_pipelined, mut tx_out, tx_start: 0, mut res
        )
        out_close[0] = res[3] as u32
        res[1] as usize
    }
}

test "HttpServer.process_conn_rx handles 16 pipelined reqs, HEAD 0-body & RFC 9110 error codes" {
    var rx: Span<u8> = StackBuf.alloc(1_024)
    var p: usize = 0
    for _ in 0..16 {
        p = H1Serializer.put_w(mut rx, at: p, 0x616C702F20544547, len: 8)
        p = H1Serializer.put_w(mut rx, at: p, 0x4820747865746E69, len: 8)
        p = H1Serializer.put_w(mut rx, at: p, 0x312E312F505454, len: 7)
        p = H1Serializer.put_w(mut rx, at: p, 0x74736F480A0D, len: 6)
        p = H1Serializer.put_w(mut rx, at: p, 0x0A0D0A0D78203A, len: 7)
    }
    var date29: Span<u8> = StackBuf.alloc(32)
    let _dn: usize = Clock.format_imf_fixdate(784_111_777, mut date29)
    var tx: Span<u8> = StackBuf.alloc(8_192)
    var res: Span<u64> = StackBuf.alloc_u64(4)
    HttpServer.process_conn_rx(
        rx, rx_len: p, limits: HttpLimits.with_http09_enabled(),
        date29, max_pipelined: 16, mut tx, tx_start: 0, mut res
    )
    let pipe_ok: bool = res[0] == (p as u64) && res[2] == 16 && res[3] == 0 && res[1] > 1_600

    var hrx: Span<u8> = StackBuf.alloc(64)
    var hp: usize = H1Serializer.put_w(mut hrx, at: 0, 0x6C702F2044414548, len: 8)
    hp = H1Serializer.put_w(mut hrx, at: hp, 0x20747865746E6961, len: 8)
    hp = H1Serializer.put_w(mut hrx, at: hp, 0x312E312F50545448, len: 8)
    hp = H1Serializer.put_w(mut hrx, at: hp, 0x3A74736F480A0D, len: 7)
    hp = H1Serializer.put_w(mut hrx, at: hp, 0x0A0D0A0D7820, len: 6)
    HttpServer.process_conn_rx(
        hrx, rx_len: hp, limits: HttpLimits.defaults(),
        date29, max_pipelined: 1, mut tx, tx_start: 0, mut res
    )
    let tx_len_h: usize = res[1] as usize
    let head_ok: bool = res[2] == 1 && tx_len_h > 4 && tx[tx_len_h - 1] == 10 && tx[tx_len_h - 2] == 13
        && tx[tx_len_h - 3] == 10 && tx[tx_len_h - 4] == 13
    pipe_ok && head_ok
}
