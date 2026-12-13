/// Zero-copy HTTP/0.9, 1.0 & 1.1 parity route responder (`proven`, modern `al` `Span<u8>` literals).
///
/// Uses zero-copy `.rodata` `Span<u8>` string literal templates (`al` `941d23d`) to emit `/plaintext`,
/// `/json`, and `/payload` HTTP/1.1 keep-alive responses in 3 contiguous copies with zero decimal
/// formatting, zero intermediate buffers, and full RFC 9112 §6.3 `HEAD` (0-body) conformance.
proven mod al.std.http.server.responder

use al.std.http.types
use al.std.http.h1.serializer

/// Direct-into-TX parity route responder (`proven`, `no_alloc`, `no_recursion`).
pub struct ParityResponder {
    /// Emits `prefix + date29 + suffix` directly into `tx[off..]` (single-pass hot path!).
    private fun emit_template(
        mut tx: Span<u8>,
        at off: usize,
        _ prefix: Span<u8>,
        _ date29: Span<u8>,
        _ suffix: Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires off <= 980_000 && prefix.count <= 128 && date29.count >= 29 && suffix.count <= 128
        requires off + prefix.count + 29 + suffix.count <= tx.count
        ensures  result == off + prefix.count + 29 + suffix.count
    } {
        var p: usize = H1Serializer.put_bytes(mut tx, at: off, prefix, len: prefix.count)
        p = H1Serializer.put_bytes(mut tx, at: p, date29, len: 29)
        H1Serializer.put_bytes(mut tx, at: p, suffix, len: suffix.count)
    }

    private fun write_static_body(
        version: u8,
        omit_body: bool,
        keep_alive: bool,
        ct_kind: u8,
        _ fast_pre: Span<u8>,
        _ fast_suf: Span<u8>,
        _ body: Span<u8>,
        _ date29: Span<u8>,
        mut tx: Span<u8>,
        at tx_off: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires fast_pre.count <= 128 && fast_suf.count <= 128 && body.count <= 128
        requires date29.count >= 29 && tx_off <= 980_000 && tx_off + 2_048 <= tx.count
        ensures  result >= tx_off && result <= tx.count
    } {
        if version == HttpVersion.http11() && keep_alive && !omit_body {
            return ParityResponder.emit_template(mut tx, at: tx_off, fast_pre, date29, fast_suf)
        }
        let p: usize = H1Serializer.write_head_at(
            mut tx, at: tx_off, version: version, status: 200,
            content_type_kind: ct_kind, blen: body.count, date29, keep_alive: keep_alive
        )
        if omit_body { return p }
        H1Serializer.put_bytes(mut tx, at: p, body, len: body.count)
    }

    private fun write_payload(
        version: u8, omit_body: bool, keep_alive: bool,
        _ date29: Span<u8>, mut tx: Span<u8>, at tx_off: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires date29.count >= 29 && tx_off <= 980_000 && tx_off + 2_048 <= tx.count
        ensures  result >= tx_off && result <= tx.count
    } {
        var p: usize = tx_off
        if version == HttpVersion.http11() && keep_alive {
            let pre: Span<u8> = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: 1024\r\nDate: "
            let crlfcrlf: Span<u8> = "\r\n\r\n"
            p = ParityResponder.emit_template(mut tx, at: tx_off, pre, date29, crlfcrlf)
        } else {
            p = H1Serializer.write_head_at(
                mut tx, at: tx_off, version: version, status: 200,
                content_type_kind: 2, blen: 1_024, date29, keep_alive: keep_alive
            )
        }
        if omit_body { return p }
        for i in 0..1_024 { tx[p + i] = 97 }
        p + 1_024
    }

    private fun put_hello_body(_ rx: Span<u8>, param_off: usize, param_len: usize, mut tx: Span<u8>, at off: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires param_off <= 990_000 && param_len <= 1_000 && param_off + param_len <= rx.count
        requires off <= 990_000 && off + param_len + 8 <= tx.count
        ensures  result == off + param_len + 8
    } {
        let greeting: Span<u8> = "Hello, "
        let p0: usize = H1Serializer.put_bytes(mut tx, at: off, greeting, len: 7)
        for i in 0..param_len { tx[p0 + i] = rx[param_off + i] }
        tx[p0 + param_len] = 33
        off + param_len + 8
    }

    /// Writes a zero-copy GET/HEAD route response at `tx[tx_off..]`.
    /// `info`: `[route_id, param_off, param_len, version, omit_body_01, keep_alive_01]`.
    pub fun write_get_at(
        _ rx: Span<u8>,
        _ info: Span<u64>,
        _ date29: Span<u8>,
        mut tx: Span<u8>,
        at tx_off: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires info.count >= 6 && date29.count >= 29 && tx_off <= 980_000 && tx_off + 2_048 <= tx.count
        ensures  result >= tx_off && result <= tx.count
    } {
        let route_id: u32 = info[0] as u32
        let param_off: usize = info[1] as usize
        let param_len: usize = info[2] as usize
        let version: u8 = info[3] as u8
        let omit_body: bool = info[4] != 0
        let keep_alive: bool = info[5] != 0
        switch route_id {
            case 1 {
                let pre: Span<u8> = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 13\r\nDate: "
                let suf: Span<u8> = "\r\n\r\nHello, World!"
                let body: Span<u8> = "Hello, World!"
                return ParityResponder.write_static_body(
                    version: version, omit_body: omit_body, keep_alive: keep_alive,
                    ct_kind: 0, pre, suf, body, date29, mut tx, at: tx_off
                )
            }
            case 2 {
                let pre: Span<u8> = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 27\r\nDate: "
                let suf: Span<u8> = "\r\n\r\n{\"message\":\"Hello, World!\"}"
                let body: Span<u8> = "{\"message\":\"Hello, World!\"}"
                return ParityResponder.write_static_body(
                    version: version, omit_body: omit_body, keep_alive: keep_alive,
                    ct_kind: 1, pre, suf, body, date29, mut tx, at: tx_off
                )
            }
            case 3 {
                return ParityResponder.write_payload(
                    version: version, omit_body: omit_body, keep_alive: keep_alive, date29, mut tx, at: tx_off
                )
            }
            case 4 {
                let capped: usize = param_len <= 1_000 ? param_len : 1_000
                if param_off <= 990_000 && param_off + capped <= rx.count {
                    let p: usize = H1Serializer.write_head_at(
                        mut tx, at: tx_off, version: version, status: 200,
                        content_type_kind: 0, blen: capped + 8, date29, keep_alive: keep_alive
                    )
                    return omit_body ? p : ParityResponder.put_hello_body(rx, param_off: param_off, param_len: capped, mut tx, at: p)
                }
                return H1Serializer.write_head_at(
                    mut tx, at: tx_off, version: version, status: 404,
                    content_type_kind: 0, blen: 0, date29, keep_alive: keep_alive
                )
            }
            default {
                let p: usize = H1Serializer.write_head_at(
                    mut tx, at: tx_off, version: version, status: 404,
                    content_type_kind: 0, blen: 9, date29, keep_alive: keep_alive
                )
                if omit_body { return p }
                let nf: Span<u8> = "Not Found"
                return H1Serializer.put_bytes(mut tx, at: p, nf, len: 9)
            }
        }
    }

    /// Writes `POST /echo` response for `body[b_off..b_off+b_len)` directly at `tx[tx_off..]`.
    pub fun write_echo_at(
        _ body: Span<u8>,
        b_off: usize,
        b_len: usize,
        version: u8,
        keep_alive: bool,
        _ date29: Span<u8>,
        mut tx: Span<u8>,
        at tx_off: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires b_off <= 990_000 && b_len <= 4_096 && b_off + b_len <= body.count
        requires date29.count >= 29 && tx_off <= 980_000 && tx_off + 256 + b_len <= tx.count
        ensures  result >= tx_off && result <= tx.count
    } {
        let p: usize = H1Serializer.write_head_at(
            mut tx, at: tx_off, version: version, status: 200,
            content_type_kind: 2, blen: b_len, date29, keep_alive: keep_alive
        )
        for i in 0..b_len { tx[p + i] = body[b_off + i] }
        p + b_len
    }
}
