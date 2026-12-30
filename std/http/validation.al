/// Strict RFC 9110 / RFC 9112 / RFC 3986 validators (`proven`, `no_alloc`, `no_recursion`).
///
/// Covers request-target injection filtering, strict `Host = uri-host [ ":" port ]` (including
/// bracketed IPv6 literals and port `<= 65535`), `absolute-form` authority-vs-`Host` matching
/// (rejecting `@` userinfo per RFC 9110 §4.2.4), and comma-separated `Connection:` option scanning.
///
/// ```al
/// let good: Span<u8> = "example.com:8080"
/// let bad: Span<u8> = "bad host"
/// expect(FieldValidation.isValidHost(good, offset: 0, length: good.count) && !FieldValidation.isValidHost(bad, offset: 0, length: bad.count))
/// ```
proven mod al.std.http.validation

use al.std.core.ops
use al.std.http.headers
use al.std.text.string
use al.std.text.text_stream

/// Result of inspecting an RFC 9110 `Host` header value (`Equatable`, `TextOutputStreamable`, `Sendable`).
pub struct HostValidation: Equatable, TextOutputStreamable, Sendable {
    /// `true` iff the `Host` header is valid per RFC 9110 §7.2 / RFC 3986 §3.2.2.
    pub let valid: bool
    /// `true` iff the host is a bracketed IPv6 literal (`[::1]`).
    pub let isIPv6: bool
    /// `true` iff an explicit `:port` suffix is present.
    pub let hasPort: bool

    /// `TextOutputStreamable`: writes `"HostValidation(valid=<bool>, ipv6=<bool>, port=<bool>)"` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, self.valid ? b"HostValidation(valid=true" : b"HostValidation(valid=false")
            && TextStreamFmt.writeText(to: &stream, self.isIPv6 ? b", ipv6=true" : b", ipv6=false")
            && TextStreamFmt.writeText(to: &stream, self.hasPort ? b", port=true)" : b", port=false)")
    }

    /// Formats host validation classification into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 56)
        _ = self.write(to: &s)
        s
    }
}

/// Strict zero-allocation RFC 9110 / 9112 security validators (`proven`, `no_alloc`, `no_recursion`).
pub struct FieldValidation: Sendable {
    @inline(always)
    private static fun badTargetMask16(_ v: Simd16<u8>, _ vLo: Simd16<u8>, _ vSpan: Simd16<u8>, _ vHash: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } { v.sub(vLo).min(vSpan).eqMask(vSpan) | v.eqMask(vHash) }

    /// RFC 9112 §3.2 request-target validation (`@target(simd)` 64B/16B `Simd16<u8>`): visible ASCII `0x21..0x7E`, no `#`.
    pub @target(simd) static fun isValidRequestTarget(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec { effects no_alloc, no_recursion; requires offset <= 1_000_000 && n <= 65_536 && offset + n <= buffer.count } {
        if n == 0 { return false }
        let vLo = Simd16<u8>.splat(0x21)
        let vSpan = Simd16<u8>.splat(94)
        let vHash = Simd16<u8>.splat('#')
        var i: usize = 0
        while i + 64 <= n invariant i <= n limit n - i {
            let m0 = FieldValidation.badTargetMask16(Simd16<u8>.load(buffer, at: offset + i), vLo, vSpan, vHash)
            let m1 = FieldValidation.badTargetMask16(Simd16<u8>.load(buffer, at: offset + i + 16), vLo, vSpan, vHash)
            let m2 = FieldValidation.badTargetMask16(Simd16<u8>.load(buffer, at: offset + i + 32), vLo, vSpan, vHash)
            let m3 = FieldValidation.badTargetMask16(Simd16<u8>.load(buffer, at: offset + i + 48), vLo, vSpan, vHash)
            if (m0 | m1 | m2 | m3).anyNonzero() { return false }
            i += 64
        }
        while i + 16 <= n invariant i <= n limit n - i {
            if FieldValidation.badTargetMask16(Simd16<u8>.load(buffer, at: offset + i), vLo, vSpan, vHash).anyNonzero() { return false }
            i += 16
        }
        while i < n invariant i <= n limit 16 {
            let b: u8 = buffer[offset + i]
            if b <= ' ' || b >= 0x7F || b == '#' { return false }
            i += 1
        }
        true
    }

    /// RFC 9112 §3.2 request-target validation (`@target(scalar)` reference).
    pub @target(scalar) static fun isValidRequestTarget(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec { effects no_alloc, no_recursion; requires offset <= 1_000_000 && n <= 65_536 && offset + n <= buffer.count } {
        if n == 0 { return false }
        for i in 0..n {
            let b: u8 = buffer[offset + i]
            if b <= ' ' || b >= 0x7F || b == '#' { return false }
        }
        true
    }

    /// Validates an optional numeric TCP port slice `buf[off..off+n)` (`1..=65535`, digits only).
    pub static fun isValidPort(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec { effects no_alloc, no_recursion; requires offset <= 1_000_255 && n <= 255 && offset + n <= buffer.count } {
        if n == 0 || n > 5 { return false }
        var accumulator: u32 = 0
        for i in 0..n {
            let b: u8 = buffer[offset + i]
            if b < '0' || b > '9' { return false }
            accumulator = (accumulator *% 10) +% ((b -% '0') as u32)
        }
        accumulator >= 1 && accumulator <= 65_535
    }

    private static fun isHexDigit(_ b: u8) -> bool spec { effects no_alloc, no_recursion } {
        (b >= '0' && b <= '9') || (b >= 'A' && b <= 'F') || (b >= 'a' && b <= 'f')
    }

    private static fun isIPv6Byte(_ b: u8) -> bool spec { effects no_alloc, no_recursion } { FieldValidation.isHexDigit(b) || b == ':' || b == '.' }

    private static fun isRegisteredHostByte(_ b: u8) -> bool spec { effects no_alloc, no_recursion } {
        if (b >= '0' && b <= '9') || (b >= 'A' && b <= 'Z') || (b >= 'a' && b <= 'z') { return true }
        switch b {
            case '!', '$', '%', '&', '\'', '(', ')', '*', '+', ',', '-', '.', ';', '=', '_', '~' { true }
            default { false }
        }
    }

    private static fun isPercentTriplet(_ buffer: Span<u8>, at position: usize, end: usize) -> bool
    spec { effects no_alloc, no_recursion; requires position <= 1_010_000 && end <= buffer.count && end <= 1_010_000 } {
        position + 2 < end && FieldValidation.isHexDigit(buffer[position + 1]) && FieldValidation.isHexDigit(buffer[position + 2])
    }

    private static fun isDigit(_ b: u8) -> bool spec { effects no_alloc, no_recursion } { b >= '0' && b <= '9' }

    /// Parses one RFC 3986 decimal octet (`0..255`, no leading zeros); returns new offset, or `pos` if invalid.
    private static fun scanIPv4Octet(_ buffer: Span<u8>, from pos: usize, to end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= end && end <= buffer.count && end <= 1_000_255; ensures result >= pos && result <= end } {
        if pos >= end || !FieldValidation.isDigit(buffer[pos]) { return pos }
        let firstZero: bool = buffer[pos] == '0'
        var val: u32 = 0
        var p: usize = pos
        while p < end && FieldValidation.isDigit(buffer[p]) invariant p >= pos && p <= end limit (end -% p) +% 1 {
            if p -% pos >= 3 { return pos }
            val = (val *% 10) +% ((buffer[p] -% '0') as u32)
            p +%= 1
        }
        let digits: usize = p -% pos
        if (firstZero && digits > 1) || val > 255 { return pos }
        p
    }

    private static fun isValidIPv4Range(_ buffer: Span<u8>, from start: usize, to end: usize) -> bool
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buffer.count && end <= 1_000_255 } {
        var pos: usize = start
        for octet in 0..4 {
            if octet > 0 {
                if pos >= end || buffer[pos] != '.' { return false }
                pos +%= 1
            }
            let next: usize = FieldValidation.scanIPv4Octet(buffer, from: pos, to: end)
            if next == pos { return false }
            pos = next
        }
        pos == end
    }

    private static fun scanIPv6Hextet(_ buffer: Span<u8>, from pos: usize, to end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= end && end <= buffer.count && end <= 1_000_255; ensures result >= pos && result <= end } {
        var p: usize = pos
        while p < end && FieldValidation.isHexDigit(buffer[p]) invariant p >= pos && p <= end limit (end -% p) +% 1 {
            if p -% pos >= 4 { return pos }
            p +%= 1
        }
        p
    }

    /// Consumes a `:` or `::` separator at `pos`; returns new offset, or `end +% 1` on error.
    private static fun stepIPv6Sep(_ buffer: Span<u8>, at pos: usize, to end: usize, hasDC: inout Span<bool>) -> usize
    spec { effects no_alloc, no_recursion; requires pos < end && end <= buffer.count && end <= 1_000_255 && hasDC.count >= 1; ensures result <= end +% 1 } {
        if buffer[pos] != ':' || pos +% 1 >= end { return end +% 1 }
        if buffer[pos +% 1] != ':' { return pos +% 1 }
        if hasDC[0] { return end +% 1 }
        hasDC[0] = true
        pos +% 2
    }

    private static fun isValidEmbeddedIPv4(_ buffer: Span<u8>, from pos: usize, to end: usize, groups: usize, hasDC: bool) -> bool
    spec { effects no_alloc, no_recursion; requires pos <= end && end <= buffer.count && end <= 1_000_255 } {
        groups <= 6 && FieldValidation.isValidIPv4Range(buffer, from: pos, to: end) && (hasDC ? (groups < 6) : (groups == 6))
    }

    private static fun isValidIPv6Body(_ buffer: Span<u8>, from start: usize, to end: usize, hasDC: inout Span<bool>) -> bool
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buffer.count && end <= 1_000_255 && hasDC.count >= 1 } {
        var pos: usize = start
        var groups: usize = 0
        while pos < end invariant pos >= start && pos <= end limit (end -% pos) +% 1 {
            if groups >= 8 { return false }
            let hexEnd: usize = FieldValidation.scanIPv6Hextet(buffer, from: pos, to: end)
            if hexEnd < end && buffer[hexEnd] == '.' {
                return FieldValidation.isValidEmbeddedIPv4(buffer, from: pos, to: end, groups: groups, hasDC: hasDC[0])
            }
            if hexEnd == pos { return false }
            groups +%= 1
            if hexEnd == end { break }
            pos = FieldValidation.stepIPv6Sep(buffer, at: hexEnd, to: end, &hasDC)
            if pos > end { return false }
        }
        hasDC[0] ? (groups < 8) : (groups == 8)
    }

    private static fun isValidIPv6Address(_ buffer: Span<u8>, from start: usize, to end: usize) -> bool
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buffer.count && end <= 1_000_255 } {
        if end -% start < 2 { return false }
        var hasDC: Span<bool> = [false]
        var pos: usize = start
        if buffer[pos] == ':' {
            if pos +% 1 >= end || buffer[pos +% 1] != ':' { return false }
            hasDC[0] = true
            pos +%= 2
            if pos == end { return true }
        }
        FieldValidation.isValidIPv6Body(buffer, from: pos, to: end, &hasDC)
    }

    /// Validates bracketed IPv6 literal `[::1]` with optional `:port` (RFC 3986 §3.2.2).
    private static fun isValidIPv6Host(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec { effects no_alloc, no_recursion; requires offset <= 1_000_000 && n >= 1 && n <= 255 && offset + n <= buffer.count } {
        var close: usize = n
        for i in 1..n {
            if buffer[offset + i] == ']' {
                close = i
                break
            }
            if !FieldValidation.isIPv6Byte(buffer[offset + i]) { return false }
        }
        if close <= 1 || close >= n || !FieldValidation.isValidIPv6Address(buffer, from: offset + 1, to: offset + close) { return false }
        if close + 1 == n { return true }
        if buffer[offset + close + 1] != ':' || close + 2 > n { return false }
        FieldValidation.isValidPort(buffer, offset: offset + close + 2, length: n - (close + 2))
    }

    /// RFC 9110 §7.2 / RFC 3986 §3.2.2 strict `Host = uri-host [ ":" port ]` validator.
    /// An empty value is valid (an empty `reg-name`, RFC 9110 §7.2 for a target with an empty authority). Rejects whitespace, CTLs, `@`, `/`, `?`, `#`, `\`, duplicate `:`, and invalid/overflow ports.
    pub static fun isValidHost(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec { effects no_alloc, no_recursion; requires offset <= 1_000_000 && n <= 4_096 && offset + n <= buffer.count } {
        if n == 0 { return true }
        if n > 255 { return false }
        if buffer[offset] == '[' { return FieldValidation.isValidIPv6Host(buffer, offset: offset, length: n) }
        var colon: usize = n
        for i in 0..n {
            let b: u8 = buffer[offset + i]
            if b == ':' {
                if colon != n { return false }
                colon = i
            } else if !FieldValidation.isRegisteredHostByte(b) { return false }
            else if b == '%' && !FieldValidation.isPercentTriplet(buffer, at: offset + i, end: offset + n) { return false }
        }
        if colon == 0 { return false }
        colon < n ? FieldValidation.isValidPort(buffer, offset: offset + colon + 1, length: n - (colon + 1)) : true
    }

    /// Validates & classifies `Host` header `buffer[offset..offset+n)` into a `TextOutputStreamable` `HostValidation`.
    pub static fun inspectHost(_ buffer: Span<u8>, offset: usize, length n: usize) -> HostValidation
    spec { effects no_alloc, no_recursion; requires offset <= 1_000_000 && n <= 4_096 && offset + n <= buffer.count } {
        if !FieldValidation.isValidHost(buffer, offset: offset, length: n) {
            return HostValidation(valid: false, isIPv6: false, hasPort: false)
        }
        if n == 0 { return HostValidation(valid: true, isIPv6: false, hasPort: false) }
        let isV6: bool = buffer[offset] == '['
        let colon: usize = FieldValidation.findAuthorityColon(buffer, offset: offset, length: n)
        HostValidation(valid: true, isIPv6: isV6, hasPort: colon < n)
    }

    private static fun isSchemeByte(_ b: u8, at index: usize) -> bool spec { effects no_alloc, no_recursion } {
        if (b >= 'A' && b <= 'Z') || (b >= 'a' && b <= 'z') { return true }
        index != 0 && ((b >= '0' && b <= '9') || b == '+' || b == '-' || b == '.')
    }

    private static fun uriSchemeAuthorityStart(_ buffer: Span<u8>, offset: usize, length n: usize) -> usize
    spec { effects no_alloc, no_recursion; requires offset <= 1_000_000 && n <= 65_536 && offset + n <= buffer.count; ensures result <= n } {
        let maxScan: usize = n < 32 ? n : 32
        for i in 0..maxScan {
            let b: u8 = buffer[offset + i]
            if b == ':' {
                return (i >= 1 && i + 3 <= n && buffer[offset + i + 1] == '/' && buffer[offset + i + 2] == '/') ? (i + 3) : 0
            }
            if !FieldValidation.isSchemeByte(b, at: i) { return 0 }
        }
        0
    }

    private static fun matchesMethod(_ buffer: Span<u8>, methodLength: usize, _ literal: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires methodLength <= 64 && methodLength <= buffer.count } {
        if methodLength != literal.count { return false }
        for i in 0..methodLength {
            if buffer[i] != literal[i] { return false }
        }
        true
    }

    /// RFC 9112 §3.2: the request-target must be `origin-form` (`/…`), `absolute-form` (`scheme://…`), `asterisk-form` (`*`,
    /// `OPTIONS` only) or — for `CONNECT` only, and exclusively — `authority-form` (`host:port`). `buffer[0..methodLength)` is the method.
    pub static fun isValidTargetForm(_ buffer: Span<u8>, methodLength: usize, targetOffset: usize, targetLength: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires methodLength <= 64 && targetOffset <= 1_000_000 && targetLength <= 65_536 && targetOffset + targetLength <= buffer.count
        requires methodLength <= targetOffset
    } {
        if targetLength == 0 { return false }
        if FieldValidation.matchesMethod(buffer, methodLength: methodLength, "CONNECT") {
            return FieldValidation.isAuthorityForm(buffer, offset: targetOffset, length: targetLength)
        }
        let first: u8 = buffer[targetOffset]
        if first == '/' { return true }
        if first == '*' { return targetLength == 1 && FieldValidation.matchesMethod(buffer, methodLength: methodLength, "OPTIONS") }
        FieldValidation.uriSchemeAuthorityStart(buffer, offset: targetOffset, length: targetLength) != 0
    }

    private static fun findAuthorityColon(_ buffer: Span<u8>, offset: usize, length n: usize) -> usize
    spec { effects no_alloc, no_recursion; requires offset <= 1_000_000 && n >= 1 && n <= 255 && offset + n <= buffer.count; ensures result <= n } {
        if buffer[offset] == '[' {
            for i in 1..n {
                if buffer[offset + i] == ']' { return (i + 2 < n && buffer[offset + i + 1] == ':') ? (i + 1) : n }
            }
            return n
        }
        var colon: usize = n
        for i in 0..n { if buffer[offset + i] == ':' { colon = i } }
        colon
    }

    /// `authority-form` = `uri-host ":" port`: a non-empty host and a one-to-five digit port (RFC 9112 §3.2.3).
    pub static fun isAuthorityForm(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec { effects no_alloc, no_recursion; requires offset <= 1_000_000 && n <= 65_536 && offset + n <= buffer.count } {
        if n < 3 || n > 255 { return false }
        let colon: usize = FieldValidation.findAuthorityColon(buffer, offset: offset, length: n)
        if colon >= n || colon == 0 || n - colon < 2 || n - (colon + 1) > 5 { return false }
        FieldValidation.isValidPort(buffer, offset: offset + colon + 1, length: n - (colon + 1))
            && FieldValidation.isValidHost(buffer, offset: offset, length: n)
    }

    /// RFC 9112 §3.2.2: if request-target is `absolute-form` (`scheme://authority/...`), rejects `@`
    /// userinfo (RFC 9110 §4.2.4) and verifies authority matches `Host` case-insensitively.
    pub static fun absoluteTargetMatchesHost(_ buffer: Span<u8>, targetOffset: usize, targetLength: usize, hostOffset: usize, hostLength: usize) -> bool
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
            if c == '/' || c == '?' || c == '#' { break }
            if c == '@' { return false }
            authorityEnd = i + 1
        }
        if authorityEnd > targetLength { return false }
        if authorityEnd <= authorityStart { return hostLength == 0 }
        let authorityLength: usize = authorityEnd - authorityStart
        if authorityLength != hostLength { return false }
        for i in 0..authorityLength {
            if HeaderCodec.asciiLowercase(buffer[targetOffset + authorityStart + i]) != HeaderCodec.asciiLowercase(buffer[hostOffset + i]) { return false }
        }
        true
    }

    private static fun matchConnectionToken(_ buffer: Span<u8>, offset: usize, length n: usize) -> u64
    spec { effects no_alloc, no_recursion; requires offset <= 1_004_096 && n <= 4_096 && offset + n <= buffer.count } {
        if n == 5 && offset <= 1_000_000 && HeaderCodec.equalsWordCaseInsensitive(buffer, offset: offset, length: 5, 0x65736F6C63, wordLength: 5) { return 1 }
        if n == 10 && offset <= 1_000_000 && HeaderCodec.equalsPairCaseInsensitive(buffer, offset: offset, length: 10, lowWord: 0x696C612D7065656B, highWord: 0x6576, totalLength: 10) { return 2 }
        0
    }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` + 16B scan for `,` inside `buffer[offset + start .. offset + n)`.
    private @target(simd) static fun findComma64(_ buffer: Span<u8>, offset: usize, from start: usize, length n: usize) -> usize
    spec { effects no_alloc, no_recursion; requires offset <= 990_000 && start <= n && n <= 4_096 && offset + n <= buffer.count; ensures result >= start && result <= n } {
        var i: usize = start
        let vComma = Simd16<u8>.splat(',')
        while i + 64 <= n invariant i >= start && i <= n limit n - i {
            let m0 = Simd16<u8>.load(buffer, at: offset + i).eqMask(vComma)
            let m1 = Simd16<u8>.load(buffer, at: offset + i + 16).eqMask(vComma)
            let m2 = Simd16<u8>.load(buffer, at: offset + i + 32).eqMask(vComma)
            let m3 = Simd16<u8>.load(buffer, at: offset + i + 48).eqMask(vComma)
            if (m0 | m1 | m2 | m3).anyNonzero() {
                let hit: usize = i + (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize)
                return hit <= n ? hit : n
            }
            i += 64
        }
        while i + 16 <= n invariant i >= start && i <= n limit n - i {
            let mask: u32 = Simd16<u8>.load(buffer, at: offset + i).eqMask(vComma).movemask()
            if mask != 0 {
                let hit: usize = i + (Bits.trailingZeros32(mask) as usize)
                return hit <= n ? hit : n
            }
            i += 16
        }
        while i < n invariant i >= start && i <= n limit 16 {
            if buffer[offset + i] == ',' { return i }
            i += 1
        }
        n
    }

    private @target(scalar) static fun findComma64(_ buffer: Span<u8>, offset: usize, from start: usize, length n: usize) -> usize
    spec { effects no_alloc, no_recursion; requires offset <= 990_000 && start <= n && n <= 4_096 && offset + n <= buffer.count; ensures result >= start && result <= n } {
        var i: usize = start
        while i < n invariant i >= start && i <= n limit n - i {
            if buffer[offset + i] == ',' { return i }
            i += 1
        }
        n
    }

    /// RFC 9110 §7.6.1 comma-separated `Connection:` option scanner (`bit 0 = close`, `bit 1 = keep-alive`, 64B SIMD `,` scan).
    pub static fun scanConnectionFlags(_ buffer: Span<u8>, offset: usize, length n: usize) -> u64
    spec { effects no_alloc, no_recursion; requires offset <= 990_000 && n <= 4_096 && offset + n <= buffer.count } {
        var flags: u64 = 0
        var tokenStart: usize = 0
        while tokenStart < n invariant tokenStart <= n limit n - tokenStart + 1 {
            let comma: usize = FieldValidation.findComma64(buffer, offset: offset, from: tokenStart, length: n)
            flags |= FieldValidation.classifyTrimmedConnection(buffer, offset: offset, from: tokenStart, to: comma)
            if comma >= n { break }
            tokenStart = comma + 1
        }
        flags
    }

    private static fun classifyTrimmedConnection(_ buffer: Span<u8>, offset: usize, from s0: usize, to e0: usize) -> u64
    spec { effects no_alloc, no_recursion; requires offset <= 990_000 && s0 <= e0 && e0 <= 4_096 && offset + e0 <= buffer.count } {
        var tokenStartPosition: usize = s0
        for i in s0..e0 invariant tokenStartPosition <= e0 {
            let c: u8 = buffer[offset + i]
            if c != ' ' && c != '\t' { break }
            tokenStartPosition = i + 1
        }
        var tokenEndPosition: usize = e0
        for _ in 0..e0 invariant tokenEndPosition <= e0 {
            if tokenEndPosition <= tokenStartPosition { break }
            let c: u8 = buffer[offset + (tokenEndPosition - 1)]
            if c != ' ' && c != '\t' { break }
            tokenEndPosition -= 1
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
    var combo = Span<u8>(stack: 32)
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

    // RFC 3986 §3.2.2 strict IPv6 literal checks
    let g1: Span<u8> = "[2001:db8::1]:443"
    let g2: Span<u8> = "[::ffff:192.0.2.1]"
    let g3: Span<u8> = "[::]"
    let b1: Span<u8> = "[:::::]"
    let b2: Span<u8> = "[.]"
    let b3: Span<u8> = "[1.2.3.4]"
    let b4: Span<u8> = "[::1::2]"
    let b5: Span<u8> = "[1:2:3:4:5:6:7]"
    expect(FieldValidation.isValidHost(g1, offset: 0, length: g1.count) && FieldValidation.isValidHost(g2, offset: 0, length: g2.count) && FieldValidation.isValidHost(g3, offset: 0, length: g3.count))
    expect(!FieldValidation.isValidHost(b1, offset: 0, length: b1.count) && !FieldValidation.isValidHost(b2, offset: 0, length: b2.count) && !FieldValidation.isValidHost(b3, offset: 0, length: b3.count))
    expect(!FieldValidation.isValidHost(b4, offset: 0, length: b4.count) && !FieldValidation.isValidHost(b5, offset: 0, length: b5.count))
}
