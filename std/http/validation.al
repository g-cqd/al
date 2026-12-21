// style:disable:file lint cyclomatic_complexity -- RFC 9112 request-target & Host validator; multiline formatted
/// Strict RFC 9110 / RFC 9112 / RFC 3986 validators (`AemiHTTP` security parity, 100% `proven`).
///
/// Covers request-target injection filtering, strict `Host = uri-host [ ":" port ]` (including
/// bracketed IPv6 literals and port `<= 65535`), `absolute-form` authority-vs-`Host` matching
/// (rejecting `@` userinfo per RFC 9110 §4.2.4), and comma-separated `Connection:` option scanning.
proven mod al.std.http.validation

use al.std.http.headers

/// Strict zero-allocation RFC 9110 / 9112 security validators (`proven`, `no_alloc`, `no_recursion`).
pub struct FieldValidation: Sendable {
    /// RFC 9112 §3.2 request-target validation: non-empty visible ASCII (`0x21..0x7E`, no CTLs/SP/DEL) without `#` (a fragment is never sent).
    pub static fun isValidRequestTarget(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 65_536 && offset + n <= buffer.count
    } {
        if n == 0 {
            return false
        }
        for i in 0..n {
            let b: u8 = buffer[offset + i]
            if b <= ' ' || b >= 0x7F || b == '#' {
                return false
            }
        }
        true
    }

    /// Validates an optional numeric TCP port slice `buf[off..off+n)` (`0..=65535`, digits only).
    pub static fun isValidPort(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_255 && n <= 255 && offset + n <= buffer.count
    } {
        if n == 0 || n > 5 {
            return false
        }
        var accumulator: u32 = 0
        for i in 0..n {
            let b: u8 = buffer[offset + i]
            if b < '0' || b > '9' {
                return false
            }
            accumulator = (accumulator *% 10) +% ((b -% '0') as u32)
        }
        accumulator <= 65_535
    }

    private static fun isIPv6Byte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (b >= '0' && b <= '9') || (b >= 'A' && b <= 'F') || (b >= 'a' && b <= 'f') || b == ':' || b == '.'
    }

    /// RFC 3986 §3.2.2 `reg-name` octet: `unreserved` / `sub-delims` / `%` (the start of a `pct-encoded` triplet).
    private static fun isRegisteredHostByte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        if (b >= '0' && b <= '9') || (b >= 'A' && b <= 'Z') || (b >= 'a' && b <= 'z') {
            return true
        }
        switch b {
            case '!', '$', '%', '&', '\'', '(', ')', '*', '+', ',', '-', '.', ';', '=', '_', '~' { true }
            default { false }
        }
    }

    /// `buffer[at]` is `%` followed by two hex digits inside `buffer[start..end)`.
    private static fun isPercentTriplet(_ buffer: Span<u8>, at position: usize, end: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_010_000 && end <= buffer.count && end <= 1_010_000
    } {
        if position + 2 >= end {
            return false
        }
        let h1: u8 = buffer[position + 1]
        let h2: u8 = buffer[position + 2]
        ((h1 >= '0' && h1 <= '9') || (h1 >= 'A' && h1 <= 'F') || (h1 >= 'a' && h1 <= 'f'))
            && ((h2 >= '0' && h2 <= '9') || (h2 >= 'A' && h2 <= 'F') || (h2 >= 'a' && h2 <= 'f'))
    }

    /// Validates bracketed IPv6 literal `[::1]` with optional `:port` (RFC 3986 §3.2.2).
    private static fun isValidIPv6Host(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n >= 1 && n <= 255 && offset + n <= buffer.count
    } {
        var close: usize = n
        for i in 1..n {
            if buffer[offset + i] == ']' {
                close = i
                break
            }
            if !FieldValidation.isIPv6Byte(buffer[offset + i]) {
                return false
            }
        }
        if close <= 1 || close >= n {
            return false
        }
        if close + 1 == n {
            return true
        }
        if buffer[offset + close + 1] != ':' {
            return false
        }
        let portStart: usize = close + 2
        if portStart > n {
            return false
        }
        FieldValidation.isValidPort(buffer, offset: offset + portStart, length: n - portStart)
    }

    /// RFC 9110 §7.2 / RFC 3986 §3.2.2 strict `Host = uri-host [ ":" port ]` validator.
    /// An empty value is valid (an empty `reg-name`, RFC 9110 §7.2 for a target with an empty authority). Rejects whitespace, CTLs, `@`, `/`, `?`, `#`, `\`, duplicate `:`, and invalid/overflow ports.
    pub static fun isValidHost(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 4_096 && offset + n <= buffer.count
    } {
        if n == 0 {
            return true
        }
        if n > 255 {
            return false
        }
        if buffer[offset] == '[' {
            return FieldValidation.isValidIPv6Host(buffer, offset: offset, length: n)
        }
        var colon: usize = n
        for i in 0..n {
            let b: u8 = buffer[offset + i]
            if b == ':' {
                if colon != n {
                    return false
                }
                colon = i
            } else if !FieldValidation.isRegisteredHostByte(b) {
                return false
            } else if b == '%' && !FieldValidation.isPercentTriplet(buffer, at: offset + i, end: offset + n) {
                return false
            }
        }
        if colon == 0 {
            return false
        }
        if colon < n {
            let portStart: usize = colon + 1
            return FieldValidation.isValidPort(buffer, offset: offset + portStart, length: n - portStart)
        }
        true
    }

    /// Detects `http://` (returns 7) or `https://` (returns 8) scheme prefix; `0` otherwise.
    private static fun httpSchemeLength(_ buffer: Span<u8>, offset: usize, length n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 65_536 && offset + n <= buffer.count
        ensures result == 0 || (result >= 7 && result <= 8 && result <= n)
    } {
        if n < 7 {
            return 0
        }
        if HeaderCodec.asciiLowercase(buffer[offset]) != 'h' {
            return 0
        }
        if HeaderCodec.equalsWordCaseInsensitive(buffer, offset: offset, length: 7, 0x2F2F3A70747468, wordLength: 7) {
            return 7
        }
        if n >= 8 && HeaderCodec.equalsWordCaseInsensitive(buffer, offset: offset, length: 8, 0x2F2F3A7370747468, wordLength: 8) {
            return 8
        }
        0
    }

    /// Detects any RFC 3986 `scheme "://"` prefix (returns offset right after `://`, or `0` if none).
    private static fun uriSchemeAuthorityStart(_ buffer: Span<u8>, offset: usize, length n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 65_536 && offset + n <= buffer.count
        ensures result <= n
    } {
        let maxScan: usize = n < 32 ? n : 32
        for i in 0..maxScan {
            let b: u8 = buffer[offset + i]
            if b == ':' {
                if i >= 1 && i + 3 <= n && buffer[offset + i + 1] == '/' && buffer[offset + i + 2] == '/' {
                    return i + 3
                }
                return 0
            }
            // RFC 3986 §3.1: scheme = ALPHA *( ALPHA / DIGIT / "+" / "-" / "." )
            let alpha: bool = (b >= 'A' && b <= 'Z') || (b >= 'a' && b <= 'z')
            if !(alpha || (i > 0 && ((b >= '0' && b <= '9') || b == '+' || b == '-' || b == '.'))) {
                return 0
            }
        }
        0
    }

    /// RFC 9112 §3.2: the request-target must be `origin-form` (`/…`), `absolute-form` (`scheme://…`), `asterisk-form` (`*`,
    /// `OPTIONS` only) or — for `CONNECT` only, and exclusively — `authority-form` (`host:port`). `buffer[0..methodLength)` is the method.
    pub static fun isValidTargetForm(_ buffer: Span<u8>, methodLength: usize, targetOffset: usize, targetLength: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires methodLength <= 64 && targetOffset <= 1_000_000 && targetLength <= 65_536 && targetOffset + targetLength <= buffer.count
        requires methodLength <= targetOffset
    } {
        if targetLength == 0 {
            return false
        }
        let first: u8 = buffer[targetOffset]
        let connect: Span<u8> = "CONNECT"
        let options: Span<u8> = "OPTIONS"
        let isConnect: bool = methodLength == 7 && buffer[0] == connect[0] && buffer[1] == connect[1] && buffer[2] == connect[2] && buffer[3] == connect[3]
            && buffer[4] == connect[4] && buffer[5] == connect[5] && buffer[6] == connect[6]
        if isConnect {
            return FieldValidation.isAuthorityForm(buffer, offset: targetOffset, length: targetLength)
        }
        if first == '/' {
            return true
        }
        if first == '*' {
            return targetLength == 1 && methodLength == 7 && buffer[0] == options[0] && buffer[1] == options[1] && buffer[2] == options[2]
                && buffer[3] == options[3] && buffer[4] == options[4] && buffer[5] == options[5] && buffer[6] == options[6]
        }
        FieldValidation.uriSchemeAuthorityStart(buffer, offset: targetOffset, length: targetLength) != 0
    }

    /// `authority-form` = `uri-host ":" port`: a non-empty host and a one-to-five digit port (RFC 9112 §3.2.3).
    private static fun isAuthorityForm(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 65_536 && offset + n <= buffer.count
    } {
        if n < 3 || n > 255 {
            return false
        }
        var colon: usize = n
        for i in 0..n {
            if buffer[offset + i] == ':' {
                colon = i
            }
        }
        if colon >= n || colon == 0 || n - colon < 2 {
            return false
        }
        let portStart: usize = colon + 1
        if n - portStart > 5 {
            return false
        }
        for i in portStart..n {
            let d: u8 = buffer[offset + i]
            if d < '0' || d > '9' {
                return false
            }
        }
        FieldValidation.isValidHost(buffer, offset: offset, length: n)
    }

    /// RFC 9112 §3.2.2: if request-target is `absolute-form` (`scheme://authority/...`), rejects `@`
    /// userinfo (RFC 9110 §4.2.4) and verifies authority matches `Host` case-insensitively.
    pub static fun absoluteTargetMatchesHost(
        _ buffer: Span<u8>,
        targetOffset: usize,
        targetLength: usize,
        hostOffset: usize,
        hostLength: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires targetOffset <= 1_000_000 && targetLength <= 65_536 && targetOffset + targetLength <= buffer.count
        requires hostOffset <= 1_000_000 && hostLength <= 4_096 && hostOffset + hostLength <= buffer.count
    } {
        let authorityStart: usize = FieldValidation.uriSchemeAuthorityStart(buffer, offset: targetOffset, length: targetLength)
        if authorityStart == 0 {
            return true
        }
        var authorityEnd: usize = authorityStart
        for i in authorityStart..targetLength {
            let c: u8 = buffer[targetOffset + i]
            if c == '/' || c == '?' || c == '#' {
                break
            }
            if c == '@' {
                return false
            }
            authorityEnd = i + 1
        }
        if authorityEnd > targetLength {
            return false
        }
        if authorityEnd <= authorityStart {
            return hostLength == 0
        }
        let authorityLength: usize = authorityEnd - authorityStart
        if authorityLength != hostLength {
            return false
        }
        for i in 0..authorityLength {
            if HeaderCodec.asciiLowercase(buffer[targetOffset + authorityStart + i]) != HeaderCodec.asciiLowercase(buffer[hostOffset + i]) {
                return false
            }
        }
        true
    }

    private static fun matchConnectionToken(_ buffer: Span<u8>, offset: usize, length n: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_004_096 && n <= 4_096 && offset + n <= buffer.count
    } {
        if n == 5 && offset <= 1_000_000 && HeaderCodec.equalsWordCaseInsensitive(buffer, offset: offset, length: 5, 0x65736F6C63, wordLength: 5) {
            return 1
        }
        if n == 10 && offset <= 1_000_000 && HeaderCodec.equalsPairCaseInsensitive(
            buffer, offset: offset, length: 10, lowWord: 0x696C612D7065656B, highWord: 0x6576, totalLength: 10
        ) {
            return 2
        }
        0
    }

    /// RFC 9110 §7.6.1 comma-separated `Connection:` option scanner (`bit 0 = close`, `bit 1 = keep-alive`).
    pub static fun scanConnectionFlags(_ buffer: Span<u8>, offset: usize, length n: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires offset <= 990_000 && n <= 4_096 && offset + n <= buffer.count
    } {
        var flags: u64 = 0
        var tokenStart: usize = 0
        for i in 0..n invariant tokenStart <= i {
            if buffer[offset + i] == ',' {
                flags = flags | FieldValidation.classifyTrimmedConnection(buffer, offset: offset, from: tokenStart, to: i)
                tokenStart = i + 1
            }
        }
        if tokenStart < n {
            flags = flags | FieldValidation.classifyTrimmedConnection(buffer, offset: offset, from: tokenStart, to: n)
        }
        flags
    }

    private static fun classifyTrimmedConnection(_ buffer: Span<u8>, offset: usize, from s0: usize, to e0: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires offset <= 990_000 && s0 <= e0 && e0 <= 4_096 && offset + e0 <= buffer.count
    } {
        var tokenStartPosition: usize = s0
        for i in s0..e0 invariant tokenStartPosition <= e0 {
            let c: u8 = buffer[offset + i]
            if c != ' ' && c != '\t' {
                break
            }
            tokenStartPosition = i + 1
        }
        var tokenEndPosition: usize = e0
        for _ in 0..e0 invariant tokenEndPosition <= e0 {
            if tokenEndPosition <= tokenStartPosition {
                break
            }
            let c: u8 = buffer[offset + (tokenEndPosition - 1)]
            if c != ' ' && c != '\t' {
                break
            }
            tokenEndPosition = tokenEndPosition - 1
        }
        if tokenEndPosition <= tokenStartPosition || tokenEndPosition > e0 || tokenStartPosition > e0 {
            return 0
        }
        FieldValidation.matchConnectionToken(buffer, offset: offset + tokenStartPosition, length: tokenEndPosition - tokenStartPosition)
    }
}

test "FieldValidation validates IPv6 Host, rejects bad port, matches absolute-form & scans Connection tokens" {
    let v6: Span<u8> = "[::1]:8080"
    let invalidPort: Span<u8> = "a:99999"
    let conn: Span<u8> = "keep-alive, close"
    let absoluteURI: Span<u8> = "http://x.com/p"
    var combo = Span<u8>(capacity: 32)
    for i in 0..14 {
        combo[i] = absoluteURI[i]
    }
    let validHost: Span<u8> = "X.COM"
    for i in 0..5 {
        combo[16 + i] = validHost[i]
    }

    expect(FieldValidation.isValidHost(v6, offset: 0, length: 10))
    expect(!FieldValidation.isValidHost(invalidPort, offset: 0, length: 7))
    expect(FieldValidation.scanConnectionFlags(conn, offset: 0, length: 17) == 3)
    expect(
        FieldValidation.absoluteTargetMatchesHost(combo, targetOffset: 0, targetLength: 14, hostOffset: 16, hostLength: 5)
    )
    expect(
        !FieldValidation.absoluteTargetMatchesHost(combo, targetOffset: 0, targetLength: 14, hostOffset: 0, hostLength: 5)
    )
}

test "regression: Host reg-name follows RFC 3986 — unreserved/sub-delims/pct-encoded only; empty Host is valid" {
    var ok = true
    let good: Span<u8> = "ex-am_ple.~com!$&'()*+,;=%2e"
    ok = ok && FieldValidation.isValidHost(good, offset: 0, length: good.count) && FieldValidation.isValidHost(good, offset: 0, length: 0)
    let bad: Span<u8> = "a`b"
    let pipe: Span<u8> = "a|b"
    let caret: Span<u8> = "a^b"
    let brace: Span<u8> = "a{b}"
    let quote: Span<u8> = "a\"b"
    let angle: Span<u8> = "a<b>"
    let pct1: Span<u8> = "a%zz"
    let pct2: Span<u8> = "a%2"
    let pct3: Span<u8> = "a%"
    ok = ok && !FieldValidation.isValidHost(bad, offset: 0, length: 3) && !FieldValidation.isValidHost(pipe, offset: 0, length: 3)
    ok = ok && !FieldValidation.isValidHost(caret, offset: 0, length: 3) && !FieldValidation.isValidHost(brace, offset: 0, length: 4)
    ok = ok && !FieldValidation.isValidHost(quote, offset: 0, length: 3) && !FieldValidation.isValidHost(angle, offset: 0, length: 4)
    expect(ok)
    expect(!FieldValidation.isValidHost(pct1, offset: 0, length: 4))
    expect(!FieldValidation.isValidHost(pct2, offset: 0, length: 3))
    expect(!FieldValidation.isValidHost(pct3, offset: 0, length: 2))
}
