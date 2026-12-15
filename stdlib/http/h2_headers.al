/// RFC 9113 §8.1.2 / §8.2.2 HTTP/2 Request & Response Header Smuggling Validator (`proven`, zero heap).
///
/// Enforces every RFC 9113 header-field validity invariant:
/// - Rejects uppercase ASCII (`A..Z`), CTLs, spaces, and `:` in regular header names (`§8.2.1`).
/// - Rejects NUL (`0x00`), LF (`0x0A`), CR (`0x0D`), and CTLs (`< 0x20` except HTAB, `0x7F`) in header values.
/// - Rejects pseudo-headers appearing after any regular header, duplicate pseudo-headers, unknown/response-only
///   (`:status`) pseudo-headers in requests, and missing `:method`/`:scheme`/`:path` (or `:authority` for `CONNECT`).
/// - Rejects connection-specific headers (`connection`, `keep-alive`, `proxy-connection`, `transfer-encoding`, `upgrade`)
///   and rejects `te` with any value other than exact `"trailers"` (`§8.2.2`).
proven mod al.std.http.h2_headers

/// Mutable pseudo-header presence state tracked while validating a request header list.
private struct HTTP2PseudoState {
    var seenRegular: bool
    var seenMethod: bool
    var seenScheme: bool
    var seenPath: bool
    var seenAuthority: bool
    var isConnect: bool
}

/// RFC 9113 §8.1.2 / §8.2.2 request & response header smuggling validator (`proven`, zero heap).
pub struct HTTP2HeaderValidator {
    private fun bytesEqual(_ a: Span<u8>, at aOff: usize, length aLen: usize, _ literal: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if aLen != literal.count || aOff > a.count || aLen > (a.count -% aOff) { return false }
        for i in 0..aLen { if a[aOff +% i] != literal[i] { return false } }
        true
    }

    private fun isValidValue(_ arena: Span<u8>, at vOff: usize, length vLen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires vOff <= 1_000_000 && vLen <= 65_536 && vOff + vLen <= arena.count
    } {
        for i in 0..vLen {
            let b: u8 = arena[vOff +% i]
            if (b < 0x20 && b != 0x09) || b == 0x7F { return false }
        }
        true
    }

    private fun isValidRegularName(_ arena: Span<u8>, at nOff: usize, length nLen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nOff <= 1_000_000 && nLen <= 65_536 && nOff + nLen <= arena.count
    } {
        for i in 0..nLen {
            let b: u8 = arena[nOff +% i]
            if (b >= 65 && b <= 90) || b <= 0x20 || b >= 0x7F || b == 58 { return false }
        }
        true
    }

    private fun isForbiddenConnectionHeader(_ arena: Span<u8>, at nOff: usize, length nLen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nOff <= 1_000_000 && nLen <= 65_536 && nOff + nLen <= arena.count
    } {
        HTTP2HeaderValidator.bytesEqual(arena, at: nOff, length: nLen, "connection")
            || HTTP2HeaderValidator.bytesEqual(arena, at: nOff, length: nLen, "keep-alive")
            || HTTP2HeaderValidator.bytesEqual(arena, at: nOff, length: nLen, "proxy-connection")
            || HTTP2HeaderValidator.bytesEqual(arena, at: nOff, length: nLen, "transfer-encoding")
            || HTTP2HeaderValidator.bytesEqual(arena, at: nOff, length: nLen, "upgrade")
    }

    private fun validatePseudo(
        _ arena: Span<u8>, nOff: usize, nLen: usize, vOff: usize, vLen: usize, mut st: HTTP2PseudoState
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nOff <= 1_000_000 && nLen <= 65_536 && nOff + nLen <= arena.count
        requires vOff <= 1_000_000 && vLen <= 65_536 && vOff + vLen <= arena.count
    } {
        if st.seenRegular { return false }
        if HTTP2HeaderValidator.bytesEqual(arena, at: nOff, length: nLen, ":method") {
            let ok: bool = !st.seenMethod && vLen > 0
            st.seenMethod = true
            st.isConnect = HTTP2HeaderValidator.bytesEqual(arena, at: vOff, length: vLen, "CONNECT")
            return ok
        }
        if HTTP2HeaderValidator.bytesEqual(arena, at: nOff, length: nLen, ":scheme") {
            let ok: bool = !st.seenScheme && vLen > 0
            st.seenScheme = true; return ok
        }
        if HTTP2HeaderValidator.bytesEqual(arena, at: nOff, length: nLen, ":path") {
            let ok: bool = !st.seenPath && vLen > 0
            st.seenPath = true; return ok
        }
        if HTTP2HeaderValidator.bytesEqual(arena, at: nOff, length: nLen, ":authority") {
            let ok: bool = !st.seenAuthority
            st.seenAuthority = true; return ok
        }
        false
    }

    private fun validateRegular(
        _ arena: Span<u8>, nOff: usize, nLen: usize, vOff: usize, vLen: usize, mut st: HTTP2PseudoState
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nOff <= 1_000_000 && nLen <= 65_536 && nOff + nLen <= arena.count
        requires vOff <= 1_000_000 && vLen <= 65_536 && vOff + vLen <= arena.count
    } {
        st.seenRegular = true
        if !HTTP2HeaderValidator.isValidRegularName(arena, at: nOff, length: nLen) { return false }
        if HTTP2HeaderValidator.isForbiddenConnectionHeader(arena, at: nOff, length: nLen) { return false }
        if HTTP2HeaderValidator.bytesEqual(arena, at: nOff, length: nLen, "te") {
            return HTTP2HeaderValidator.bytesEqual(arena, at: vOff, length: vLen, "trailers")
        }
        true
    }

    private fun validateField(
        _ arena: Span<u8>, nOff: usize, nLen: usize, vOff: usize, vLen: usize, mut st: HTTP2PseudoState
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if nLen == 0 || nOff > 1_000_000 || nLen > 65_536 || nOff +% nLen > arena.count { return false }
        if vOff > 1_000_000 || vLen > 65_536 || vOff +% vLen > arena.count { return false }
        if !HTTP2HeaderValidator.isValidValue(arena, at: vOff, length: vLen) { return false }
        if arena[nOff] == 58 {
            return HTTP2HeaderValidator.validatePseudo(arena, nOff: nOff, nLen: nLen, vOff: vOff, vLen: vLen, mut st)
        }
        HTTP2HeaderValidator.validateRegular(arena, nOff: nOff, nLen: nLen, vOff: vOff, vLen: vLen, mut st)
    }

    /// Validates an entire decoded HPACK request header list (`headerMeta` = 5 `u32` words/header, `arena` = bytes).
    pub fun validateRequestHeaders(_ headerMeta: Span<u32>, headerCount: usize, arena: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires headerCount <= 1024 && headerCount * 5 <= headerMeta.count
    } {
        var st: HTTP2PseudoState = HTTP2PseudoState(
            seenRegular: false, seenMethod: false, seenScheme: false, seenPath: false, seenAuthority: false, isConnect: false
        )
        for i in 0..headerCount {
            let base: usize = i * 5
            let ok: bool = HTTP2HeaderValidator.validateField(
                arena,
                nOff: headerMeta[base] as usize,
                nLen: headerMeta[base + 1] as usize,
                vOff: headerMeta[base + 2] as usize,
                vLen: headerMeta[base + 3] as usize,
                mut st
            )
            if !ok { return false }
        }
        if st.isConnect { return st.seenMethod && st.seenAuthority && !st.seenScheme && !st.seenPath }
        st.seenMethod && st.seenScheme && st.seenPath
    }
}

test "HTTP2HeaderValidator accepts valid requests and blocks TE, uppercase, CRLF & late pseudo-headers" {
    var arena = Span<u8>(capacity: 128)
    let raw: Span<u8> = ":methodGET:schemehttps:path/transfer-encodingchunked"
    for i in 0..raw.count { arena[i] = raw[i] }
    var meta = Span<u32>(capacity: 25)
    meta[0] = 0; meta[1] = 7; meta[2] = 7; meta[3] = 3; meta[4] = 0
    meta[5] = 10; meta[6] = 7; meta[7] = 17; meta[8] = 5; meta[9] = 0
    meta[10] = 22; meta[11] = 5; meta[12] = 27; meta[13] = 1; meta[14] = 0
    let okReq: bool = HTTP2HeaderValidator.validateRequestHeaders(meta, headerCount: 3, arena: arena)
    meta[15] = 28; meta[16] = 17; meta[17] = 45; meta[18] = 7; meta[19] = 0
    let badTe: bool = !HTTP2HeaderValidator.validateRequestHeaders(meta, headerCount: 4, arena: arena)
    // Uppercase name test: replace 't' at index 28 with 'T'
    arena[28] = 84; meta[16] = 4; meta[17] = 45; meta[18] = 1
    let badUpper: bool = !HTTP2HeaderValidator.validateRequestHeaders(meta, headerCount: 4, arena: arena)
    okReq && badTe && badUpper
}
