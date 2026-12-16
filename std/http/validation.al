/// Strict RFC 9110 / RFC 9112 / RFC 3986 validators (`AemiHTTP` security parity, 100% `proven`).
///
/// Covers request-target injection filtering, strict `Host = uri-host [ ":" port ]` (including
/// bracketed IPv6 literals and port `<= 65535`), `absolute-form` authority-vs-`Host` matching
/// (rejecting `@` userinfo per RFC 9110 §4.2.4), and comma-separated `Connection:` option scanning.
proven mod al.std.http.validation

use al.std.http.headers

/// Strict zero-allocation RFC 9110 / 9112 security validators (`proven`, `no_alloc`, `no_recursion`).
pub struct FieldValidation: Sendable {
    /// RFC 9112 §3.2 request-target validation: non-empty visible ASCII (`0x21..0x7E`, no CTLs/SP/DEL).
    pub static fun isValidRequestTarget(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 65_536 && offset + n <= buffer.count
    } {
        if n == 0 { return false }
        for i in 0..n {
            let b: u8 = buffer[offset + i]
            if b <= 32 || b >= 127 { return false }
        }
        true
    }

    /// Validates an optional numeric TCP port slice `buf[off..off+n)` (`0..=65535`, digits only).
    pub static fun isValidPort(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_255 && n <= 255 && offset + n <= buffer.count
    } {
        if n == 0 || n > 5 { return false }
        var accumulator: u32 = 0
        for i in 0..n {
            let b: u8 = buffer[offset + i]
            if b < 48 || b > 57 { return false }
            accumulator = (accumulator *% 10) +% ((b -% 48) as u32)
        }
        accumulator <= 65_535
    }

    private static fun isIPv6Byte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (b >= 48 && b <= 57) || (b >= 65 && b <= 70) || (b >= 97 && b <= 102) || b == 58 || b == 46
    }

    private static fun isRegisteredHostByte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b > 32 && b < 127 && b != 64 && b != 47 && b != 63 && b != 35 && b != 92 && b != 91 && b != 93
    }

    /// Validates bracketed IPv6 literal `[::1]` with optional `:port` (RFC 3986 §3.2.2).
    private static fun isValidIPv6Host(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n >= 1 && n <= 255 && offset + n <= buffer.count
    } {
        var close: usize = n
        for i in 1..n {
            if buffer[offset + i] == 93 {
                close = i
                break
            }
            if !FieldValidation.isIPv6Byte(buffer[offset + i]) { return false }
        }
        if close <= 1 || close >= n { return false }
        if close + 1 == n { return true }
        if buffer[offset + close + 1] != 58 { return false }
        let portStart: usize = close + 2
        if portStart > n { return false }
        FieldValidation.isValidPort(buffer, offset: offset + portStart, length: n - portStart)
    }

    /// RFC 9110 §7.2 / RFC 3986 §3.2.2 strict `Host = uri-host [ ":" port ]` validator.
    /// Rejects empty, whitespace, CTLs, `@`, `/`, `?`, `#`, `\`, duplicate `:`, and invalid/overflow ports.
    pub static fun isValidHost(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 4_096 && offset + n <= buffer.count
    } {
        if n == 0 || n > 255 { return false }
        if buffer[offset] == 91 { return FieldValidation.isValidIPv6Host(buffer, offset: offset, length: n) }
        var colon: usize = n
        for i in 0..n {
            let b: u8 = buffer[offset + i]
            if b == 58 {
                if colon != n { return false }
                colon = i
            } else if !FieldValidation.isRegisteredHostByte(b) {
                return false
            }
        }
        if colon == 0 { return false }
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
        ensures  result == 0 || (result >= 7 && result <= 8 && result <= n)
    } {
        if n < 7 { return 0 }
        if HeaderCodec.asciiLowercase(buffer[offset]) != 104 { return 0 }
        if HeaderCodec.equalsWordCaseInsensitive(buffer, offset: offset, length: 7, 0x2F2F3A70747468, wordLength: 7) { return 7 }
        if n >= 8 && HeaderCodec.equalsWordCaseInsensitive(buffer, offset: offset, length: 8, 0x2F2F3A7370747468, wordLength: 8) { return 8 }
        0
    }

    /// Detects any RFC 3986 `scheme "://"` prefix (returns offset right after `://`, or `0` if none).
    private static fun uriSchemeAuthorityStart(_ buffer: Span<u8>, offset: usize, length n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 65_536 && offset + n <= buffer.count
        ensures  result <= n
    } {
        let maxScan: usize = n < 32 ? n : 32
        for i in 0..maxScan {
            let b: u8 = buffer[offset + i]
            if b == 58 {
                if i >= 1 && i + 3 <= n && buffer[offset + i + 1] == 47 && buffer[offset + i + 2] == 47 {
                    return i + 3
                }
                return 0
            }
            if b == 47 || b == 63 || b == 35 { return 0 }
        }
        0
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
        if authorityStart == 0 { return true }
        var authorityEnd: usize = authorityStart
        for i in authorityStart..targetLength {
            let c: u8 = buffer[targetOffset + i]
            if c == 47 || c == 63 || c == 35 { break }
            if c == 64 { return false }
            authorityEnd = i + 1
        }
        if authorityEnd <= authorityStart || authorityEnd > targetLength { return false }
        let authorityLength: usize = authorityEnd - authorityStart
        if authorityLength != hostLength { return false }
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
            if buffer[offset + i] == 44 {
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
            if c != 32 && c != 9 { break }
            tokenStartPosition = i + 1
        }
        var tokenEndPosition: usize = e0
        for _ in 0..e0 invariant tokenEndPosition <= e0 {
            if tokenEndPosition <= tokenStartPosition { break }
            let c: u8 = buffer[offset + (tokenEndPosition - 1)]
            if c != 32 && c != 9 { break }
            tokenEndPosition = tokenEndPosition - 1
        }
        if tokenEndPosition <= tokenStartPosition || tokenEndPosition > e0 || tokenStartPosition > e0 { return 0 }
        FieldValidation.matchConnectionToken(buffer, offset: offset + tokenStartPosition, length: tokenEndPosition - tokenStartPosition)
    }
}

test "FieldValidation validates IPv6 Host, rejects bad port, matches absolute-form & scans Connection tokens" {
    let v6: Span<u8> = "[::1]:8080"
    let invalidPort: Span<u8> = "a:99999"
    let conn: Span<u8> = "keep-alive, close"
    let absoluteURI: Span<u8> = "http://x.com/p"
    var combo = Span<u8>(capacity: 32)
    for i in 0..14 { combo[i] = absoluteURI[i] }
    let validHost: Span<u8> = "X.COM"
    for i in 0..5 { combo[16 + i] = validHost[i] }

    FieldValidation.isValidHost(v6, offset: 0, length: 10)
        && !FieldValidation.isValidHost(invalidPort, offset: 0, length: 7)
        && FieldValidation.scanConnectionFlags(conn, offset: 0, length: 17) == 3
        && FieldValidation.absoluteTargetMatchesHost(combo, targetOffset: 0, targetLength: 14, hostOffset: 16, hostLength: 5)
        && !FieldValidation.absoluteTargetMatchesHost(combo, targetOffset: 0, targetLength: 14, hostOffset: 0, hostLength: 5)
}
