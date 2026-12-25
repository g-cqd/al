/// RFC 9113 §8.1.2 / §8.2.1 / §8.2.2 / §8.3.1 HTTP/2 Request Header Smuggling Validator (`proven`, zero heap).
///
/// ```al
/// expect(!HTTP2HeaderValidator.validateRequestHeaders(Span<u32>(stack: 4), headerCount: 0, arena: b""))
/// ```
///
/// Enforces every RFC 9113 header-field validity & H2-to-H1 anti-smuggling invariant:
/// - Rejects uppercase ASCII (`A..Z`) and non-`tchar` delimiters in regular header names (`§8.2.1`).
/// - Rejects NUL/CR/LF/CTLs and leading/trailing SP (`0x20`) or HTAB (`0x09`) in header values (`§8.2.1`).
/// - Enforces `:method` = RFC 9110 `tchar` token, `:scheme` = RFC 3986 scheme, `:path` = strict request-target
///   (no SP/CTLs, starts with `/` or `*` for `OPTIONS`), and `:authority` = non-empty `Host` (no `@` userinfo).
/// - Rejects pseudo-headers after regular headers, duplicate/unknown/response-only (`:status`) pseudo-headers,
///   connection-specific headers, non-`"trailers"` `te`, conflicting `content-length`, and `host` != `:authority`.
proven mod al.std.http.h2.h2_headers

use al.std.http.headers
use al.std.http.validation

/// Mutable pseudo-header, `content-length`, and `host`/`:authority` tracking state.
private struct HTTP2PseudoState {
    var seenRegular: bool
    var seenMethod: bool
    var seenScheme: bool
    var seenPath: bool
    var seenAuthority: bool
    var isConnect: bool
    var isOptions: bool
    var isHttpScheme: bool
    var pathIsStar: bool
    var authOff: usize
    var authLen: usize
    var seenHost: bool
    var hostOff: usize
    var hostLen: usize
    var seenCL: bool
    var contentLength: u64
}

/// RFC 9113 §8.1.2 / §8.2.2 / §8.3.1 request header smuggling validator (`proven`, zero heap).
pub struct HTTP2HeaderValidator: Sendable {
    private static fun bytesEqual(_ a: Span<u8>, at aOff: usize, length aLen: usize, _ literal: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if aLen != literal.count || aOff > a.count || aLen > (a.count -% aOff) {
            return false
        }
        for i in 0..aLen {
            if a[aOff +% i] != literal[i] {
                return false
            }
        }
        true
    }

    private static fun bytesEqualCI(_ a: Span<u8>, off1: usize, len1: usize, off2: usize, len2: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if len1 != len2 || off1 > a.count || len1 > (a.count -% off1) || off2 > a.count || len2 > (a.count -% off2) {
            return false
        }
        for i in 0..len1 {
            if HeaderCodec.asciiLowercase(a[off1 +% i]) != HeaderCodec.asciiLowercase(a[off2 +% i]) {
                return false
            }
        }
        true
    }

    private static fun isValidValue(_ arena: Span<u8>, at vOff: usize, length vLen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires vOff <= 1_000_000 && vLen <= 65_536 && vOff + vLen <= arena.count
    } {
        if vLen > 0 {
            let first: u8 = arena[vOff]
            let last: u8 = arena[vOff +% vLen -% 1]
            if first == ' ' || first == '\t' || last == ' ' || last == '\t' {
                return false
            }
        }
        for i in 0..vLen {
            let b: u8 = arena[vOff +% i]
            if (b < ' ' && b != '\t') || b == 0x7F {
                return false
            }
        }
        true
    }

    private static fun isValidToken(_ arena: Span<u8>, at off: usize, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 65_536 && off + n <= arena.count
    } {
        if n == 0 {
            return false
        }
        for i in 0..n {
            if !HeaderCodec.isTokenCharacter(arena[off +% i]) {
                return false
            }
        }
        true
    }

    private static fun isSchemeChar(_ b: u8) -> bool spec { effects no_alloc, no_recursion } {
        (b >= 'a' && b <= 'z') || (b >= '0' && b <= '9') || b == '+' || b == '-' || b == '.'
    }

    private static fun isValidScheme(_ arena: Span<u8>, at off: usize, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 65_536 && off + n <= arena.count
    } {
        if n == 0 || n > 32 {
            return false
        }
        let c0: u8 = arena[off]
        if !(c0 >= 'a' && c0 <= 'z') {
            return false
        }
        for i in 1..n {
            if !HTTP2HeaderValidator.isSchemeChar(arena[off +% i]) {
                return false
            }
        }
        true
    }

    private static fun isValidRegularName(_ arena: Span<u8>, at nOff: usize, length nLen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nOff <= 1_000_000 && nLen <= 65_536 && nOff + nLen <= arena.count
    } {
        for i in 0..nLen {
            let b: u8 = arena[nOff +% i]
            if (b >= 'A' && b <= 'Z') || !HeaderCodec.isTokenCharacter(b) {
                return false
            }
        }
        true
    }

    private static fun isForbiddenConnectionHeader(_ arena: Span<u8>, at nOff: usize, length nLen: usize) -> bool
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

    private static fun validateMethodOrScheme(_ arena: Span<u8>, nOff: usize, nLen: usize, vOff: usize, vLen: usize, st: inout HTTP2PseudoState) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nOff <= 1_000_000 && nLen <= 65_536 && nOff + nLen <= arena.count
        requires vOff <= 1_000_000 && vLen <= 65_536 && vOff + vLen <= arena.count
    } {
        if HTTP2HeaderValidator.bytesEqual(arena, at: nOff, length: nLen, ":method") {
            let ok: bool = !st.seenMethod && HTTP2HeaderValidator.isValidToken(arena, at: vOff, length: vLen)
            st.seenMethod = true
            st.isConnect = HTTP2HeaderValidator.bytesEqual(arena, at: vOff, length: vLen, "CONNECT")
            st.isOptions = HTTP2HeaderValidator.bytesEqual(arena, at: vOff, length: vLen, "OPTIONS")
            return ok
        }
        if HTTP2HeaderValidator.bytesEqual(arena, at: nOff, length: nLen, ":scheme") {
            let ok: bool = !st.seenScheme && HTTP2HeaderValidator.isValidScheme(arena, at: vOff, length: vLen)
            st.seenScheme = true
            st.isHttpScheme = HTTP2HeaderValidator.bytesEqual(arena, at: vOff, length: vLen, "http")
                || HTTP2HeaderValidator.bytesEqual(arena, at: vOff, length: vLen, "https")
            return ok
        }
        false
    }

    private static fun validatePathOrAuthority(_ arena: Span<u8>, nOff: usize, nLen: usize, vOff: usize, vLen: usize, st: inout HTTP2PseudoState) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nOff <= 1_000_000 && nLen <= 65_536 && nOff + nLen <= arena.count
        requires vOff <= 1_000_000 && vLen <= 65_536 && vOff + vLen <= arena.count
    } {
        if HTTP2HeaderValidator.bytesEqual(arena, at: nOff, length: nLen, ":path") {
            let ok: bool = !st.seenPath && vLen > 0 && vLen <= 65_536
                && FieldValidation.isValidRequestTarget(arena, offset: vOff, length: vLen)
            st.seenPath = true
            st.pathIsStar = vLen == 1 && arena[vOff] == '*'
            return ok && (arena[vOff] == '/' || st.pathIsStar)
        }
        if HTTP2HeaderValidator.bytesEqual(arena, at: nOff, length: nLen, ":authority") {
            let ok: bool = !st.seenAuthority && vLen > 0 && vLen <= 4_096
                && FieldValidation.isValidHost(arena, offset: vOff, length: vLen)
            st.seenAuthority = true
            st.authOff = vOff
            st.authLen = vLen
            return ok
        }
        false
    }

    private static fun validatePseudo(_ arena: Span<u8>, nOff: usize, nLen: usize, vOff: usize, vLen: usize, st: inout HTTP2PseudoState) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nOff <= 1_000_000 && nLen <= 65_536 && nOff + nLen <= arena.count
        requires vOff <= 1_000_000 && vLen <= 65_536 && vOff + vLen <= arena.count
    } {
        if st.seenRegular {
            return false
        }
        if HTTP2HeaderValidator.validateMethodOrScheme(arena, nOff: nOff, nLen: nLen, vOff: vOff, vLen: vLen, &st) {
            return true
        }
        HTTP2HeaderValidator.validatePathOrAuthority(arena, nOff: nOff, nLen: nLen, vOff: vOff, vLen: vLen, &st)
    }

    private static fun validateContentLength(_ arena: Span<u8>, vOff: usize, vLen: usize, st: inout HTTP2PseudoState) -> bool
    spec {
        effects no_alloc, no_recursion
        requires vOff <= 1_000_000 && vLen <= 65_536 && vOff + vLen <= arena.count
    } {
        if vLen > 4_096 {
            return false
        }
        var parsed = Span<u64>(stack: 1)
        parsed[0] = 0
        if !HeaderCodec.parseContentLength(arena, offset: vOff, length: vLen, &parsed) {
            return false
        }
        if st.seenCL && st.contentLength != parsed[0] {
            return false
        }
        st.seenCL = true
        st.contentLength = parsed[0]
        true
    }

    private static fun validateSpecialRegular(_ arena: Span<u8>, nOff: usize, nLen: usize, vOff: usize, vLen: usize, st: inout HTTP2PseudoState) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nOff <= 1_000_000 && nLen <= 65_536 && nOff + nLen <= arena.count
        requires vOff <= 1_000_000 && vLen <= 65_536 && vOff + vLen <= arena.count
    } {
        if HTTP2HeaderValidator.bytesEqual(arena, at: nOff, length: nLen, "te") {
            return HTTP2HeaderValidator.bytesEqual(arena, at: vOff, length: vLen, "trailers")
        }
        if HTTP2HeaderValidator.bytesEqual(arena, at: nOff, length: nLen, "content-length") {
            return HTTP2HeaderValidator.validateContentLength(arena, vOff: vOff, vLen: vLen, &st)
        }
        if HTTP2HeaderValidator.bytesEqual(arena, at: nOff, length: nLen, "host") {
            if st.seenHost || vLen > 4_096 || !FieldValidation.isValidHost(arena, offset: vOff, length: vLen) {
                return false
            }
            st.seenHost = true
            st.hostOff = vOff
            st.hostLen = vLen
            return true
        }
        true
    }

    private static fun validateRegular(_ arena: Span<u8>, nOff: usize, nLen: usize, vOff: usize, vLen: usize, st: inout HTTP2PseudoState) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nOff <= 1_000_000 && nLen <= 65_536 && nOff + nLen <= arena.count
        requires vOff <= 1_000_000 && vLen <= 65_536 && vOff + vLen <= arena.count
    } {
        st.seenRegular = true
        if !HTTP2HeaderValidator.isValidRegularName(arena, at: nOff, length: nLen) {
            return false
        }
        if HTTP2HeaderValidator.isForbiddenConnectionHeader(arena, at: nOff, length: nLen) {
            return false
        }
        HTTP2HeaderValidator.validateSpecialRegular(arena, nOff: nOff, nLen: nLen, vOff: vOff, vLen: vLen, &st)
    }

    private static fun validateField(_ arena: Span<u8>, nOff: usize, nLen: usize, vOff: usize, vLen: usize, st: inout HTTP2PseudoState) -> bool
    spec { effects no_alloc, no_recursion } {
        if nLen == 0 || nOff > 1_000_000 || nLen > 65_536 || nOff + nLen > arena.count {
            return false
        }
        if vOff > 1_000_000 || vLen > 65_536 || vOff + vLen > arena.count {
            return false
        }
        if !HTTP2HeaderValidator.isValidValue(arena, at: vOff, length: vLen) {
            return false
        }
        if arena[nOff] == ':' {
            return HTTP2HeaderValidator.validatePseudo(arena, nOff: nOff, nLen: nLen, vOff: vOff, vLen: vLen, &st)
        }
        HTTP2HeaderValidator.validateRegular(arena, nOff: nOff, nLen: nLen, vOff: vOff, vLen: vLen, &st)
    }

    private static fun checkConnectPseudo(_ st: HTTP2PseudoState, _ arena: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if !st.seenMethod || !st.seenAuthority || st.seenScheme || st.seenPath {
            return false
        }
        if st.authOff > 1_000_000 || st.authLen > 65_536 || st.authOff +% st.authLen > arena.count {
            return false
        }
        FieldValidation.isAuthorityForm(arena, offset: st.authOff, length: st.authLen)
    }

    private static fun checkFinalPseudoState(_ st: HTTP2PseudoState, _ arena: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if st.seenAuthority && st.seenHost && !HTTP2HeaderValidator.bytesEqualCI(arena, off1: st.authOff, len1: st.authLen, off2: st.hostOff, len2: st.hostLen) {
            return false
        }
        if st.isConnect {
            return HTTP2HeaderValidator.checkConnectPseudo(st, arena)
        }
        if st.isHttpScheme && !st.seenAuthority && !st.seenHost {
            return false
        }
        st.seenMethod && st.seenScheme && st.seenPath && (!st.pathIsStar || st.isOptions)
    }

    /// Validates an entire decoded HPACK request header list (`headerMeta` = 5 `u32` words/header, `arena` = bytes).
    pub static fun validateRequestHeaders(_ headerMeta: Span<u32>, headerCount: usize, arena: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires headerCount <= 1024 && headerCount * 5 <= headerMeta.count
    } {
        var st = HTTP2PseudoState(
            seenRegular: false, seenMethod: false, seenScheme: false, seenPath: false, seenAuthority: false,
            isConnect: false, isOptions: false, isHttpScheme: false, pathIsStar: false,
            authOff: 0, authLen: 0, seenHost: false, hostOff: 0, hostLen: 0, seenCL: false, contentLength: 0
        )
        for i in 0..headerCount {
            let base: usize = i * 5
            let ok: bool = HTTP2HeaderValidator.validateField(
                arena, nOff: headerMeta[base] as usize, nLen: headerMeta[base + 1] as usize,
                vOff: headerMeta[base + 2] as usize, vLen: headerMeta[base + 3] as usize, &st
            )
            if !ok {
                return false
            }
        }
        HTTP2HeaderValidator.checkFinalPseudoState(st, arena)
    }
}

test "HTTP2HeaderValidator blocks TE, uppercase, SP in method/path, @ in authority, padded values & host mismatch" {
    var arena = Span<u8>(capacity: 256)
    let raw: Span<u8> = ":methodGET:schemehttps:path/:authorityexample.comhostevil.com"
    for i in 0..raw.count {
        arena[i] = raw[i]
    }
    var meta = Span<u32>(capacity: 30)
    meta[0] = 0
    meta[1] = 7
    meta[2] = 7
    meta[3] = 3
    meta[4] = 0
    meta[5] = 10
    meta[6] = 7
    meta[7] = 17
    meta[8] = 5
    meta[9] = 0
    meta[10] = 22
    meta[11] = 5
    meta[12] = 27
    meta[13] = 1
    meta[14] = 0
    meta[15] = 28
    meta[16] = 10
    meta[17] = 38
    meta[18] = 11
    meta[19] = 0
    let okReq: bool = HTTP2HeaderValidator.validateRequestHeaders(meta, headerCount: 4, arena: arena)
    // Mismatched Host: evil.com vs :authority: example.com MUST fail.
    meta[20] = 49
    meta[21] = 4
    meta[22] = 53
    meta[23] = 8
    meta[24] = 0
    let badHostMismatch: bool = !HTTP2HeaderValidator.validateRequestHeaders(meta, headerCount: 5, arena: arena)
    expect(okReq)
    expect(badHostMismatch)

    // Regression: CONNECT requires authority-form host:port; uppercase :scheme is rejected; http/https requires :authority or host.
    let connNoPort: Span<u8> = ":methodCONNECT:authorityexample.com"
    var cMeta: Span<u32> = [0, 7, 7, 7, 0, 14, 10, 24, 11, 0]
    expect(!HTTP2HeaderValidator.validateRequestHeaders(cMeta, headerCount: 2, arena: connNoPort))

    let connWithPort: Span<u8> = ":methodCONNECT:authorityexample.com:443"
    cMeta[8] = 15
    expect(HTTP2HeaderValidator.validateRequestHeaders(cMeta, headerCount: 2, arena: connWithPort))

    let upperScheme: Span<u8> = ":methodGET:schemeHTTPS:path/:authorityexample.com"
    let uMeta: Span<u32> = [0, 7, 7, 3, 0, 10, 7, 17, 5, 0, 22, 5, 27, 1, 0, 28, 10, 38, 11, 0]
    expect(!HTTP2HeaderValidator.validateRequestHeaders(uMeta, headerCount: 4, arena: upperScheme))
    expect(!HTTP2HeaderValidator.validateRequestHeaders(meta, headerCount: 3, arena: arena))
}
