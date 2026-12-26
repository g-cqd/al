/// Swift-idiomatic zero-allocation borrowed UTF-8 string slice (`Substring`) bridging `Span<u8>` and C `Str`.
///
/// Uses typed `*u8` pointer indexing internally and eliminates hand-rolled `strEq`/`parseU64` helpers across
/// CLIs, parsers, and libraries while keeping zero heap allocation, O(1) `.count`, and bounds safety.
///
/// ```al
/// let s: Substring = "hello,world"
/// expect(s.count == 11 && s.byteAt(0) == 'h' && s.dropFirst(6).count == 5)
/// ```
proven mod al.std.text.substring

use al.std.core.literals

/// Borrowed UTF-8 byte slice `(base, offset, length)` with Swift-like ergonomics (`Copy`, `Sendable`, zero alloc).
pub struct Substring: Sendable, ExpressibleByStringLiteral {
    /// Raw byte address of the slice's first byte (`0` when empty).
    pub let address: u64
    /// Byte count of this slice (`O(1)`).
    pub let count: usize

    /// Constructs a `Substring` directly from a string literal (`let s: Substring = "hello"`, O(1) zero-`strlen`).
    pub init(stringLiteral value: Span<u8>) {
        let addr: u64 = value.count > 0 ? (value.rawPtr as u64) : 0
        Self(address: addr, count: value.count)
    }

    /// Empty `Substring` (`count == 0`).
    pub static var empty: Substring { Substring(address: 0, count: 0) }

    /// `true` iff this slice has zero bytes.
    pub var isEmpty: bool { self.count == 0 }

    /// First byte of the slice, or `0` if empty.
    pub var firstByte: u8 {
        self.count > 0 && self.address != 0 ? unsafe { *(self.address as *u8) } : 0
    }

    /// Last byte of the slice, or `0` if empty.
    pub var lastByte: u8 {
        self.count > 0 && self.address != 0
            ? unsafe { (self.address as *u8)[(self.count -% 1) as u64] }
            : 0
    }

    /// Constructs a `Substring` viewing `bytes[0..bytes.count)` (O(1), zero copy).
    pub init(_ bytes: Span<u8>)
    spec { effects no_alloc, no_recursion } {
        let addr: u64 = bytes.count > 0 ? (bytes.rawPtr as u64) : 0
        Self(address: addr, count: bytes.count)
    }

    /// Creates a `Substring` viewing `bytes[0..bytes.count)` (O(1), zero copy).
    pub static fun fromSpan(_ bytes: Span<u8>) -> Substring
    spec { effects no_alloc, no_recursion } {
        Substring(bytes)
    }

    /// Creates a `Substring` viewing `bytes[start..end)` clamped safely to `bytes.count`.
    pub static fun fromRange(_ bytes: Span<u8>, from start: usize, to end: usize) -> Substring
    spec { effects no_alloc, no_recursion } {
        if start >= bytes.count || end <= start {
            return Substring.empty
        }
        let hi: usize = end <= bytes.count ? end : bytes.count
        let base: u64 = (bytes.rawPtr as u64) +% (start as u64)
        Substring(address: base, count: hi -% start)
    }

    /// Wraps a NUL-terminated C string `raw` (`Str`, e.g. from `argv` or C FFI) into a bounded `Substring`.
    /// Scans via typed `*u8` indexing without manual raw byte-loader shims.
    pub static fun fromCString(_ raw: Str, maxLen: usize = 65_536) -> Substring
    spec { effects no_alloc, no_recursion } {
        let base = raw as u64
        if base == 0 {
            return Substring.empty
        }
        let bytes = raw as *u8
        var n: usize = 0
        while n < maxLen limit 65_536 {
            if bytes[n] == 0 {
                break
            }
            n +%= 1
        }
        Substring(address: base, count: n)
    }

    /// Returns the byte at `index` (or `0` if out of bounds).
    pub fun byteAt(_ index: usize) -> u8
    spec { effects no_alloc, no_recursion } {
        if index >= self.count || self.address == 0 {
            return 0
        }
        unsafe { (self.address as *u8)[index] }
    }

    /// Returns a sub-slice `[start..end)` clamped safely to `self.count` (`result.count <= self.count`).
    pub fun slice(from start: usize, to end: usize) -> Substring
    spec {
        effects no_alloc, no_recursion
        ensures result.count <= self.count
    } {
        if start >= self.count || end <= start || self.address == 0 {
            return Substring.empty
        }
        let hi: usize = end <= self.count ? end : self.count
        Substring(address: self.address +% (start as u64), count: hi -% start)
    }

    /// Drops the first `k` bytes (`result.count <= self.count`).
    pub fun dropFirst(_ k: usize = 1) -> Substring
    spec {
        effects no_alloc, no_recursion
        ensures result.count <= self.count
    } {
        self.slice(from: k, to: self.count)
    }

    /// Drops the last `k` bytes (`result.count <= self.count`).
    pub fun dropLast(_ k: usize = 1) -> Substring
    spec {
        effects no_alloc, no_recursion
        ensures result.count <= self.count
    } {
        k >= self.count ? Substring.empty : self.slice(from: 0, to: self.count -% k)
    }

    private static fun isAsciiSpace(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == ' ' || b == '\t' || b == '\n' || b == '\r'
    }

    /// Strips leading and trailing ASCII whitespace (`' '`, `'\t'`, `'\n'`, `'\r'`).
    pub fun trimmed() -> Substring
    spec { effects no_alloc, no_recursion } {
        var lo: usize = 0
        while lo < self.count && Substring.isAsciiSpace(self.byteAt(lo)) limit 65_536 {
            lo +%= 1
        }
        var hi: usize = self.count
        while hi > lo && Substring.isAsciiSpace(self.byteAt(hi -% 1)) limit 65_536 {
            hi -%= 1
        }
        self.slice(from: lo, to: hi)
    }

    /// Returns `true` iff `self` and `other` contain identical bytes.
    pub fun equals(_ other: Substring) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.count != other.count {
            return false
        }
        for i in 0..self.count {
            if self.byteAt(i) != other.byteAt(i) {
                return false
            }
        }
        true
    }

    /// Returns `true` iff `self` matches byte literal `lit` exactly (`s.equalsLiteral("--json")`).
    pub fun equalsLiteral(_ lit: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        self.equals(Substring.fromSpan(lit))
    }

    /// Returns `true` iff `self` begins with `prefix`.
    pub fun hasPrefix(_ prefix: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if prefix.count > self.count {
            return false
        }
        for i in 0..prefix.count {
            if self.byteAt(i) != prefix[i] {
                return false
            }
        }
        true
    }

    /// Returns `true` iff `self` ends with `suffix`.
    pub fun hasSuffix(_ suffix: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if suffix.count > self.count {
            return false
        }
        let start: usize = self.count -% suffix.count
        for i in 0..suffix.count {
            if self.byteAt(start +% i) != suffix[i] {
                return false
            }
        }
        true
    }

    /// Returns the first byte index of `needle` in `self`, or `0xFFFF_FFFF_FFFF_FFFF` if absent.
    pub fun firstIndex(of needle: u8) -> usize
    spec { effects no_alloc, no_recursion } {
        for i in 0..self.count {
            if self.byteAt(i) == needle {
                return i
            }
        }
        0xFFFF_FFFF_FFFF_FFFF
    }

    /// Returns `true` iff `needle` occurs anywhere in `self`.
    pub fun containsByte(_ needle: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        self.firstIndex(of: needle) != 0xFFFF_FFFF_FFFF_FFFF
    }

    /// Copies `self` into `out[pos..]` without writing past `out.count`; returns updated cursor `>= pos`.
    pub fun copyInto(out: inout Span<u8>, at pos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= out.count
        ensures result >= pos && result <= out.count
    } {
        var c: usize = pos
        for i in 0..self.count {
            if c >= out.count {
                break
            }
            out[c] = self.byteAt(i)
            c +%= 1
        }
        c
    }

    /// Parses an unsigned base-10 integer (`fallback` if empty, non-digit, or > 20 digits).
    pub fun parseUInt64(fallback: u64 = 0) -> u64
    spec { effects no_alloc, no_recursion } {
        if self.count == 0 || self.count > 20 {
            return fallback
        }
        var acc: u64 = 0
        for i in 0..self.count {
            let b: u8 = self.byteAt(i)
            if b < '0' || b > '9' {
                return fallback
            }
            acc = (acc *% 10) +% ((b -% '0') as u64)
        }
        acc
    }

    /// Parses a signed base-10 integer (`fallback` on invalid syntax).
    pub fun parseInt64(fallback: i64 = 0) -> i64
    spec { effects no_alloc, no_recursion } {
        if self.count == 0 {
            return fallback
        }
        let neg: bool = self.firstByte == '-'
        let digits: Substring = neg ? self.dropFirst(1) : self
        if digits.count == 0 || digits.count > 19 {
            return fallback
        }
        var acc: u64 = 0
        for i in 0..digits.count {
            let b: u8 = digits.byteAt(i)
            if b < '0' || b > '9' {
                return fallback
            }
            acc = (acc *% 10) +% ((b -% '0') as u64)
        }
        neg ? (0 -% (acc as i64)) : (acc as i64)
    }

    /// Computes a bounded Damerau/Levenshtein-style mismatch distance (`<= 2` quick check for CLI typo suggestions).
    pub fun editDistance(_ other: Substring) -> usize
    spec { effects no_alloc, no_recursion } {
        let n: usize = self.count
        let m: usize = other.count
        let diff: usize = n >= m ? (n -% m) : (m -% n)
        if diff > 3 || n > 32 || m > 32 {
            return diff +% 4
        }
        var prev = Span<usize>(stack: 34)
        var curr = Span<usize>(stack: 34)
        for j in 0..(m +% 1) {
            prev[j] = j
        }
        for i in 1..(n +% 1) {
            curr[0] = i
            let ci: u8 = self.byteAt(i -% 1)
            for j in 1..(m +% 1) {
                let sub: usize = prev[j -% 1] +% (ci == other.byteAt(j -% 1) ? 0 : 1)
                let del: usize = prev[j] +% 1
                let ins: usize = curr[j -% 1] +% 1
                let best1: usize = del < ins ? del : ins
                curr[j] = sub < best1 ? sub : best1
            }
            for j in 0..(m +% 1) {
                prev[j] = curr[j]
            }
        }
        prev[m]
    }
}

suite "Substring Swift-Idiomatic Slice, Parsing & Typo Distance" {
    test "slices, trims, compares with ==/switch, parses integers, bridges C strings, and computes edit distance" {
        let raw: Span<u8> = "  --rounds=21 \r\n"
        let trimmed: Substring = Substring(raw).trimmed()
        expect(trimmed.hasPrefix("--"))
        expect(trimmed.hasSuffix("21"))
        let eqIdx: usize = trimmed.firstIndex(of: '=')
        require(eqIdx == 8)
        let key: Substring = trimmed.slice(from: 0, to: eqIdx)
        let val: Substring = trimmed.dropFirst(eqIdx +% 1)
        expect(key == "--rounds" && key != "--json")
        expect(val.parseUInt64(fallback: 0) == 21)

        var matched: u32 = 0
        switch key {
            case "--rounds", "-r" { matched = 1 }
            case "--json" { matched = 2 }
            default { matched = 0 }
        }
        expect(matched == 1)

        let neg: Substring = "-4096"
        expect(neg.parseInt64(fallback: 0) == -4096)
        let bad: Substring = "12x"
        expect(bad.parseUInt64(fallback: 99) == 99)

        let cs: Substring = Substring.fromCString("--compare-clusters")
        expect(cs.count == 18 && cs == "--compare-clusters")

        let typo: Substring = "--round"
        expect(typo.editDistance(key) == 1)
    }
}
