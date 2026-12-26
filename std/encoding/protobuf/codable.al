/// Zero-allocation, zero-index-table Protobuf streaming decoder (`ProtoStream`) and single-pass `ProtoDecoder` (`proven`, `no_alloc`).
///
/// Designed for Swift-style `Codable`/`Decodable` synthesis:
/// - `ProtoStream.nextField` steps one wire field at a time in O(N) with ZERO index buffer allocation and
///   no 128-field cap (skips unknown fields and validates groups cleanly).
/// - `ProtoDecoder` wraps a single `ProtoIndex.index` pass so multi-field manual lookups never re-index the wire buffer.
/// - Exact IEEE-754 `f64`/`f32` helpers via 1-cycle hardware `Math.f64ToBits`/`Math.bitsToF64`.
///
/// ```al
/// var buf = Span<u8>(stack: 32)
/// var enc = ProtoEncoder.begin()
/// expect(enc.putVarint(&buf, field: 1, 77))
/// let tok: ProtoFieldToken = ProtoStream.nextField(buf, at: 0, end: enc.pos)
/// expect(tok.status == WireStatus.ok && tok.fieldNumber == 1 && tok.value == 77)
/// ```
proven mod al.std.encoding.protobuf.codable

use al.std.core.endian
use al.std.encoding.protobuf.codec
use al.std.encoding.protobuf.index
use al.std.encoding.protobuf.wire
use al.std.encoding.scalar_codec
use al.std.intrinsics.simd
use al.std.text.substring

/// Single decoded Protobuf wire field produced by `ProtoStream.nextField` (zero heap, register-friendly).
pub struct ProtoFieldToken: Sendable {
    /// `WireStatus.ok` (`0`) on success, or non-zero error code.
    pub let status: u32
    /// Protobuf field number (`1..536_870_911`).
    pub let fieldNumber: u32
    /// Wire type (`WireType.varint`, `fixed64`, `lengthDelimited`, `fixed32`, ...).
    pub let wireType: u8
    /// Scalar value for `varint`, `fixed32`, or `fixed64` (`0` for length-delimited).
    pub let value: u64
    /// Inclusive payload start offset for `lengthDelimited` fields.
    pub let payloadStart: usize
    /// Exclusive payload end offset for `lengthDelimited` fields.
    pub let payloadEnd: usize
    /// Byte offset immediately following this field.
    pub let nextPos: usize
}

/// Zero-index-table, single-pass Protobuf wire scanner & typed encoder helpers (`proven`, `no_alloc`).
pub struct ProtoStream: Sendable {
    private static fun failToken(_ status: u32, at pos: usize) -> ProtoFieldToken
    spec { effects no_alloc, no_recursion } {
        ProtoFieldToken(status: status, fieldNumber: 0, wireType: 0, value: 0, payloadStart: 0, payloadEnd: 0, nextPos: pos)
    }

    private static fun readLengthDelimited(
        _ buf: Span<u8>, num: u32, bodyPos: usize, limit: usize
    ) -> ProtoFieldToken
    spec {
        effects no_alloc, no_recursion
        requires bodyPos <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        let lenRes: VarintResult = ProtoWire.readVarint(buf, at: bodyPos, end: limit)
        if lenRes.status != WireStatus.ok {
            return ProtoStream.failToken(lenRes.status, at: limit)
        }
        let pStart: usize = bodyPos +% lenRes.consumed
        if pStart > limit || lenRes.value > ((limit -% pStart) as u64) {
            return ProtoStream.failToken(WireStatus.lengthOutOfBounds, at: limit)
        }
        let pEnd: usize = pStart +% (lenRes.value as usize)
        ProtoFieldToken(status: WireStatus.ok, fieldNumber: num, wireType: WireType.lengthDelimited, value: 0, payloadStart: pStart, payloadEnd: pEnd, nextPos: pEnd)
    }

    private static fun skipGroupField(
        _ buf: Span<u8>, opened: u32, bodyPos: usize, limit: usize
    ) -> ProtoFieldToken
    spec {
        effects no_alloc, no_recursion
        requires bodyPos <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        var entries = Span<u64>(stack: 4)
        var stack = Span<u32>(stack: 32)
        // Re-index just this single group field starting from its opening tag by scanning its matched endGroup.
        var open: usize = 1
        stack[0] = opened
        var pos: usize = bodyPos
        for _ in 0..(limit -% bodyPos) +% 2 invariant pos >= bodyPos && pos <= limit {
            if pos >= limit { return ProtoStream.failToken(WireStatus.truncated, at: limit) }
            let pk: u64 = ProtoWire.readTagPacked(buf, at: pos, end: limit)
            let st = (pk >> 48) as u32
            if st != WireStatus.ok { return ProtoStream.failToken(st, at: limit) }
            let num = (pk & 0xFFFF_FFFF) as u32
            let wt = ((pk >> 32) & 0xFF) as u8
            let nextB: usize = pos +% (((pk >> 40) & 0xFF) as usize)
            if wt == WireType.startGroup {
                if open >= 32 { return ProtoStream.failToken(WireStatus.depthExceeded, at: limit) }
                stack[open] = num
                open +%= 1
                pos = nextB
            } else if wt == WireType.endGroup {
                if open == 0 || stack[open -% 1] != num { return ProtoStream.failToken(WireStatus.endGroupMismatch, at: limit) }
                open -%= 1
                if open == 0 {
                    let _e: usize = entries.count
                    return ProtoFieldToken(status: WireStatus.ok, fieldNumber: opened, wireType: WireType.startGroup, value: 0, payloadStart: bodyPos, payloadEnd: pos, nextPos: nextB)
                }
                pos = nextB
            } else {
                let inner: ProtoFieldToken = ProtoStream.readNonGroupBody(buf, num: num, wt: wt, bodyPos: nextB, limit: limit)
                if inner.status != WireStatus.ok { return inner }
                pos = inner.nextPos
            }
        }
        ProtoStream.failToken(WireStatus.truncated, at: limit)
    }

    private static fun readNonGroupBody(
        _ buf: Span<u8>, num: u32, wt: u8, bodyPos: usize, limit: usize
    ) -> ProtoFieldToken
    spec {
        effects no_alloc, no_recursion
        requires bodyPos <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        if wt == WireType.varint {
            let n: usize = ProtoWire.varintLength(buf, at: bodyPos, end: limit)
            if n == 0 || bodyPos +% n > limit {
                let st: u32 = ProtoWire.readVarint(buf, at: bodyPos, end: limit).status
                return ProtoStream.failToken(st != 0 ? st : WireStatus.truncated, at: limit)
            }
            let v: u64 = ProtoWire.varintValue(buf, at: bodyPos, length: n)
            return ProtoFieldToken(status: WireStatus.ok, fieldNumber: num, wireType: wt, value: v, payloadStart: 0, payloadEnd: 0, nextPos: bodyPos +% n)
        }
        if wt == WireType.fixed64 {
            if bodyPos +% 8 > limit { return ProtoStream.failToken(WireStatus.truncated, at: limit) }
            let v: u64 = Endian.loadLE64(buf, at: bodyPos)
            return ProtoFieldToken(status: WireStatus.ok, fieldNumber: num, wireType: wt, value: v, payloadStart: 0, payloadEnd: 0, nextPos: bodyPos +% 8)
        }
        if wt == WireType.fixed32 {
            if bodyPos +% 4 > limit { return ProtoStream.failToken(WireStatus.truncated, at: limit) }
            let v = Endian.loadLE32(buf, at: bodyPos) as u64
            return ProtoFieldToken(status: WireStatus.ok, fieldNumber: num, wireType: wt, value: v, payloadStart: 0, payloadEnd: 0, nextPos: bodyPos +% 4)
        }
        if wt == WireType.lengthDelimited {
            return ProtoStream.readLengthDelimited(buf, num: num, bodyPos: bodyPos, limit: limit)
        }
        ProtoStream.failToken(WireStatus.invalidWireType, at: limit)
    }

    /// Reads the next Protobuf wire field starting at `buf[at..end)` in O(1) without allocating an index table.
    /// Matches `ProtoIndex.index` on proto2 groups (`startGroup`..`endGroup`), stray `endGroup`, `malformedVarint`, and `lengthOutOfBounds`.
    pub static fun nextField(_ buf: Span<u8>, at pos: usize, end limit: usize) -> ProtoFieldToken
    spec {
        effects no_alloc, no_recursion
        requires pos < limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        let packed: u64 = ProtoWire.readTagPacked(buf, at: pos, end: limit)
        let tagStatus = (packed >> 48) as u32
        if tagStatus != WireStatus.ok { return ProtoStream.failToken(tagStatus, at: limit) }
        let num = (packed & 0xFFFF_FFFF) as u32
        let wt = ((packed >> 32) & 0xFF) as u8
        let bodyPos: usize = pos +% (((packed >> 40) & 0xFF) as usize)
        if bodyPos > limit { return ProtoStream.failToken(WireStatus.truncated, at: limit) }
        if wt == WireType.endGroup {
            return ProtoStream.failToken(WireStatus.unexpectedEndGroup, at: limit)
        }
        if wt == WireType.startGroup {
            return ProtoStream.skipGroupField(buf, opened: num, bodyPos: bodyPos, limit: limit)
        }
        ProtoStream.readNonGroupBody(buf, num: num, wt: wt, bodyPos: bodyPos, limit: limit)
    }

    /// Encodes an IEEE-754 `f64` field as wire type `fixed64` (1-cycle `Math.f64ToBits`).
    pub static fun putF64(enc: inout ProtoEncoder, out: inout Span<u8>, field: u32, _ value: f64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires field >= 1 && field <= 536_870_911 && out.count <= 1_000_000_000
    } {
        enc.putFixed64(&out, field: field, Math.f64ToBits(value))
    }

    /// Encodes an IEEE-754 `f32` field as wire type `fixed32` (1-cycle `Math.f32ToBits`).
    pub static fun putF32(enc: inout ProtoEncoder, out: inout Span<u8>, field: u32, _ value: f32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires field >= 1 && field <= 536_870_911 && out.count <= 1_000_000_000
    } {
        enc.putFixed32(&out, field: field, Math.f32ToBits(value))
    }

    /// Encodes a borrowed `Substring` as a length-delimited Protobuf string field (zero heap).
    pub static fun putSubstring(enc: inout ProtoEncoder, out: inout Span<u8>, field: u32, _ value: Substring) -> bool
    spec {
        effects no_alloc, no_recursion
        requires field >= 1 && field <= 536_870_911 && out.count <= 1_000_000_000
    } {
        if enc.overflowed || enc.pos > out.count {
            enc.overflowed = true
            return false
        }
        let p1: usize = ProtoWire.putTag(&out, at: enc.pos, number: field, wireType: WireType.lengthDelimited)
        if p1 <= enc.pos || p1 > out.count {
            enc.overflowed = true
            return false
        }
        let p2: usize = ProtoWire.putVarint(&out, at: p1, value.count as u64)
        if p2 <= p1 || p2 > out.count || value.count > out.count - p2 {
            enc.overflowed = true
            return false
        }
        for i in 0..value.count {
            out[p2 + i] = value.byteAt(i)
        }
        enc.pos = p2 + value.count
        true
    }

    /// Encodes a pre-serialized submessage buffer `sub[0..subLen)` as a length-delimited field.
    pub static fun putSubmessage(enc: inout ProtoEncoder, out: inout Span<u8>, field: u32, _ sub: Span<u8>, length subLen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires field >= 1 && field <= 536_870_911 && out.count <= 1_000_000_000 && subLen <= sub.count && sub.count <= 1_000_000_000
    } {
        if enc.overflowed || enc.pos > out.count {
            enc.overflowed = true
            return false
        }
        let p2: usize = ProtoWire.putLengthDelimited(&out, at: enc.pos, number: field, sub, length: subLen)
        if p2 <= enc.pos || p2 > out.count {
            enc.overflowed = true
            return false
        }
        enc.pos = p2
        true
    }

    /// Decodes a ZigZag `sint64` from raw `varint` word (exact for all 64-bit values including `i64.min`).
    pub static fun unzigzag64(_ raw: u64) -> i64
    spec { effects no_alloc, no_recursion } { ProtoWire.unzigzag64(raw) }

    /// Decodes an IEEE-754 `f64` from raw `fixed64` word.
    pub static fun bitsToF64(_ raw: u64) -> f64
    spec { effects no_alloc, no_recursion } { Math.bitsToF64(raw) }

    /// Decodes an IEEE-754 `f32` from raw `fixed32` word.
    pub static fun bitsToF32(_ raw: u64) -> f32
    spec { effects no_alloc, no_recursion } { Math.bitsToF32(raw as u32) }
}

/// Single-pass indexed Protobuf decoder (`ProtoIndex.index` runs ONCE; O(entries) lookups with exact `i64.min` support).
pub struct ProtoDecoder: Sendable {
    /// `true` iff `ProtoIndex.index` succeeded without wire errors.
    pub let isValid: bool
    /// Number of indexed top-level fields.
    pub let count: usize

    /// Indexes `buf[0..length)` ONCE into `entries` using `stack`.
    pub static fun parse(
        _ buf: Span<u8>, length: usize, entries: inout Span<u64>, stack: inout Span<u32>, maxDepth: usize = 32
    ) -> ProtoDecoder
    spec {
        effects no_alloc, no_recursion
        requires length <= buf.count && buf.count <= 1_000_000_000 && entries.count <= 400_000_000 && stack.count <= 1_000_000
    } {
        let md: usize = maxDepth <= stack.count ? maxDepth : stack.count
        let r: u64 = ProtoIndex.index(buf, start: 0, end: length, &entries, &stack, maxDepth: md)
        let ok: bool = (r >> 32) == (WireStatus.ok as u64)
        ProtoDecoder(isValid: ok, count: ok ? ((r & 0xFFFF_FFFF) as usize) : 0)
    }

    private fun findLast(_ entries: Span<u64>, field: u32, wireType: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires self.count <= 100_000_000 && self.count * 4 <= entries.count && entries.count <= 400_000_000
    } {
        if !self.isValid { return 0xFFFF_FFFF }
        var found: usize = 0xFFFF_FFFF
        for i in 0..self.count {
            let head: u64 = entries[i * 4]
            let num = (head & 0xFFFF_FFFF) as u32
            let wt = ((head >> 32) & 0xFF) as u8
            if num == field && wt == wireType { found = i }
        }
        found
    }

    /// Decodes the last `varint` (`u64`) for `field`, or `nil` if absent.
    pub fun decodeU64(_ entries: Span<u64>, field: u32) -> u64?
    spec {
        effects no_alloc, no_recursion
        requires self.count <= 100_000_000 && self.count * 4 <= entries.count && entries.count <= 400_000_000
    } {
        let idx: usize = self.findLast(entries, field: field, wireType: WireType.varint)
        guard idx != 0xFFFF_FFFF && idx * 4 + 1 < entries.count else { return nil }
        entries[idx * 4 + 1]
    }

    /// Decodes the last ZigZag `sint64` (`i64`) for `field` (exact for `i64.min`!), or `nil` if absent.
    pub fun decodeI64(_ entries: Span<u64>, field: u32) -> i64?
    spec {
        effects no_alloc, no_recursion
        requires self.count <= 100_000_000 && self.count * 4 <= entries.count && entries.count <= 400_000_000
    } {
        let rawOpt: u64? = self.decodeU64(entries, field: field)
        guard rawOpt != nil else { return nil }
        ProtoWire.unzigzag64(rawOpt ?? 0)
    }

    /// Decodes the last `bool` varint for `field`, or `nil` if absent.
    pub fun decodeBool(_ entries: Span<u64>, field: u32) -> bool?
    spec {
        effects no_alloc, no_recursion
        requires self.count <= 100_000_000 && self.count * 4 <= entries.count && entries.count <= 400_000_000
    } {
        let rawOpt: u64? = self.decodeU64(entries, field: field)
        guard rawOpt != nil else { return nil }
        (rawOpt ?? 0) != 0
    }

    /// Decodes the last `fixed64` (`f64`) for `field`, or `nil` if absent.
    pub fun decodeF64(_ entries: Span<u64>, field: u32) -> f64?
    spec {
        effects no_alloc, no_recursion
        requires self.count <= 100_000_000 && self.count * 4 <= entries.count && entries.count <= 400_000_000
    } {
        let idx: usize = self.findLast(entries, field: field, wireType: WireType.fixed64)
        guard idx != 0xFFFF_FFFF && idx * 4 + 1 < entries.count else { return nil }
        Math.bitsToF64(entries[idx * 4 + 1])
    }

    /// Decodes the last length-delimited `bytes`/`string` slice for `field`.
    pub fun decodeSlice(_ entries: Span<u64>, field: u32) -> CodingSlice
    spec {
        effects no_alloc, no_recursion
        requires self.count <= 100_000_000 && self.count * 4 <= entries.count && entries.count <= 400_000_000
    } {
        let idx: usize = self.findLast(entries, field: field, wireType: WireType.lengthDelimited)
        guard idx != 0xFFFF_FFFF && idx * 4 + 3 < entries.count else { return CodingSlice.none }
        CodingSlice(ok: true, start: entries[idx * 4 + 2] as usize, end: entries[idx * 4 + 3] as usize)
    }
}

suite "std.encoding.protobuf.codable — Zero-index ProtoStream & single-pass ProtoDecoder" {
    test "ProtoStream and ProtoDecoder round-trip varint, exact i64.min, bool, f64 & Substring" {
        var buf = Span<u8>(stack: 128)
        var enc = ProtoEncoder.begin()
        let i64Min: i64 = (-9_223_372_036_854_775_807) - 1
        expect(enc.putVarint(&buf, field: 1, 42))
        expect(enc.putSInt64(&buf, field: 2, i64Min))
        expect(enc.putBool(&buf, field: 3, true))
        expect(ProtoStream.putF64(&enc, &buf, field: 4, -3.5))
        expect(ProtoStream.putSubstring(&enc, &buf, field: 5, Substring.fromSpan(b"hello-pb")))
        expect(!enc.overflowed)

        // 1. Zero-index streaming decode
        var pos: usize = 0
        var seen: u32 = 0
        while pos < enc.pos limit 32 {
            let tok: ProtoFieldToken = ProtoStream.nextField(buf, at: pos, end: enc.pos)
            expect(tok.status == WireStatus.ok)
            switch tok.fieldNumber {
                case 1 {
                    expect(tok.value == 42)
                    seen |= 1
                }
                case 2 {
                    expect((ProtoStream.unzigzag64(tok.value) as u64) == 0x8000_0000_0000_0000)
                    seen |= 2
                }
                case 3 {
                    expect(tok.value == 1)
                    seen |= 4
                }
                case 4 {
                    let d: f64 = ProtoStream.bitsToF64(tok.value)
                    expect(d < -3.4 && d > -3.6)
                    seen |= 8
                }
                case 5 {
                    expect(Substring.fromRange(buf, from: tok.payloadStart, to: tok.payloadEnd) == b"hello-pb")
                    seen |= 16
                }
                default {}
            }
            pos = tok.nextPos
        }
        expect(seen == 31)

        // 2. Single-pass indexed ProtoDecoder
        var entries = Span<u64>(stack: 64)
        var stk = Span<u32>(stack: 16)
        let dec: ProtoDecoder = ProtoDecoder.parse(buf, length: enc.pos, &entries, &stk)
        expect(dec.isValid && dec.count == 5)
        expect((dec.decodeU64(entries, field: 1) ?? 0) == 42)
        expect(((dec.decodeI64(entries, field: 2) ?? 0) as u64) == 0x8000_0000_0000_0000)
        expect(dec.decodeBool(entries, field: 3) ?? false)
        let f: f64 = dec.decodeF64(entries, field: 4) ?? 0.0
        expect(f < -3.4 && f > -3.6)
        expect(dec.decodeSlice(entries, field: 5).equals(buf, b"hello-pb"))
    }

    test "regression: ProtoStream.nextField matches ProtoIndex on proto2 groups, stray endGroup, malformedVarint & lengthOutOfBounds" {
        // Proto2 group field 1 (startGroup=0x0B, inner varint field 2=1, endGroup=0x0C) followed by field 3=7
        let grp: Span<u8> = [0x0B, 0x10, 0x01, 0x0C, 0x18, 0x07]
        let t1: ProtoFieldToken = ProtoStream.nextField(grp, at: 0, end: grp.count)
        expect(t1.status == WireStatus.ok && t1.fieldNumber == 1 && t1.wireType == WireType.startGroup && t1.payloadStart == 1 && t1.payloadEnd == 3 && t1.nextPos == 4)
        let t2: ProtoFieldToken = ProtoStream.nextField(grp, at: t1.nextPos, end: grp.count)
        expect(t2.status == WireStatus.ok && t2.fieldNumber == 3 && t2.value == 7 && t2.nextPos == 6)

        // Mismatched group end (start 1, end 2) & stray endGroup
        let badGrp: Span<u8> = [0x0B, 0x14]
        let strayEnd: Span<u8> = [0x0C]
        expect(ProtoStream.nextField(badGrp, at: 0, end: badGrp.count).status == WireStatus.endGroupMismatch)
        expect(ProtoStream.nextField(strayEnd, at: 0, end: strayEnd.count).status == WireStatus.unexpectedEndGroup)

        // Length-delimited payload out of bounds -> lengthOutOfBounds (5); malformed 11-byte varint length -> malformedVarint (2)
        let oobLen: Span<u8> = [0x0A, 0x10, 0x41]
        let badLenVarint: Span<u8> = [0x0A, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x02]
        expect(ProtoStream.nextField(oobLen, at: 0, end: oobLen.count).status == WireStatus.lengthOutOfBounds)
        expect(ProtoStream.nextField(badLenVarint, at: 0, end: badLenVarint.count).status == WireStatus.malformedVarint)
    }
}
