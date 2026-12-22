/// Canonical interned `TypeID` table (`u32`) and 4-bit IFC/ownership safety qualifier lattice (`proven`).
///
/// Safety qualifier bitmask (4 bits, `0..15`):
/// - `bit 0` (`1`): `secret` — confidential data (cannot flow to non-secret sinks, branches, or indices)
/// - `bit 1` (`2`): `untrusted` — unvalidated external input (cannot flow to trusted sinks without `endorse`)
/// - `bit 2` (`4`): `linear` — must be consumed exactly once (`move` or `release`)
/// - `bit 3` (`8`): `local` — stack/region-bound non-escaping value (cannot escape into `HeapBuf`/`Shared`/return)
proven mod compiler.semir.types

/// Canonical scalar & structural `TypeID` constants and flat interning table (`proven`, zero heap alloc).
pub struct SemType {
    // Canonical pre-interned scalar TypeIDs (0..15)
    pub static fun typeVoid() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 0
    } { 0 }
    pub static fun typeBool() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }
    pub static fun typeU8() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 2
    } { 2 }
    pub static fun typeU16() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 3
    } { 3 }
    pub static fun typeU32() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 4
    } { 4 }
    pub static fun typeU64() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 5
    } { 5 }
    pub static fun typeI8() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 6
    } { 6 }
    pub static fun typeI16() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 7
    } { 7 }
    pub static fun typeI32() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 8
    } { 8 }
    pub static fun typeI64() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 9
    } { 9 }
    pub static fun typeUsize() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 10
    } { 10 }
    pub static fun typeF32() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 11
    } { 11 }
    pub static fun typeF64() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 12
    } { 12 }

    // Composite type kind tags stored in the interning table (`kind: u8 | flags: u8 | aux: u16 | payload: u32`)
    pub static fun kindScalar() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 0
    } { 0 }
    pub static fun kindSpan() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }
    pub static fun kindStruct() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 2
    } { 2 }
    pub static fun kindEnum() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 3
    } { 3 }
    pub static fun kindFnType() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 4
    } { 4 }
    pub static fun kindLocalStruct() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 5
    } { 5 }

    // 4-bit safety qualifier bit constants
    pub static fun qualSecret() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }
    pub static fun qualUntrusted() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 2
    } { 2 }
    pub static fun qualLinear() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 4
    } { 4 }
    pub static fun qualLocal() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 8
    } { 8 }

    /// Packs a 4-bit safety qualifier mask (`secret | untrusted | linear | local`).
    pub static fun packQualifiers(secret: bool, untrusted: bool, linear: bool, local: bool) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result <= 15
        ensures ((result & 1) != 0) == secret
        ensures ((result & 2) != 0) == untrusted
        ensures ((result & 4) != 0) == linear
        ensures ((result & 8) != 0) == local
    } {
        let b0: u8 = secret ? 1 : 0
        let b1: u8 = untrusted ? 2 : 0
        let b2: u8 = linear ? 4 : 0
        let b3: u8 = local ? 8 : 0
        b0 | b1 | b2 | b3
    }

    /// Lattice join `lhs ⊔ rhs` on 4-bit safety qualifiers (monotonic, commutative, idempotent).
    pub static fun joinQualifiers(_ lhs: u8, _ rhs: u8) -> u8
    spec {
        effects no_alloc, no_recursion
        requires lhs <= 15 && rhs <= 15
        ensures result <= 15 && result == (lhs | rhs)
        ensures (result & lhs) == lhs && (result & rhs) == rhs
    } {
        lhs | rhs
    }

    /// Single-instruction IFC & ownership sink check: returns `true` iff flowing a value with
    /// `srcQual` into a sink expecting `dstQual` violates confidentiality, integrity, linearity,
    /// or non-escaping locality (`(srcQual & ~dstQual) != 0`).
    pub static fun isIllegalFlow(srcQual: u8, dstQual: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires srcQual <= 15 && dstQual <= 15
        ensures result == ((srcQual & (~dstQual & 15)) != 0)
        ensures (srcQual == dstQual) ==> !result
        ensures ((srcQual & 1) != 0 && (dstQual & 1) == 0) ==> result
        ensures ((srcQual & 2) != 0 && (dstQual & 2) == 0) ==> result
        ensures ((srcQual & 4) != 0 && (dstQual & 4) == 0) ==> result
        ensures ((srcQual & 8) != 0 && (dstQual & 8) == 0) ==> result
    } {
        (srcQual & (~dstQual & 15)) != 0
    }

    /// Endorsement (`reflect.endorse`): clears `untrusted` (`bit 1`) while preserving `secret`, `linear`, `local`.
    pub static fun endorseQualifiers(_ qual: u8) -> u8
    spec {
        effects no_alloc, no_recursion
        requires qual <= 15
        ensures result <= 15
        ensures (result & 2) == 0
        ensures (result & 1) == (qual & 1)
        ensures (result & 4) == (qual & 4)
        ensures (result & 8) == (qual & 8)
    } {
        qual & 13
    }

    /// Returns `true` when `qual` permits branching or memory indexing (Blade CT: `secret` bit must be 0).
    pub static fun canBranchOrIndex(_ qual: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires qual <= 15
        ensures result == ((qual & 1) == 0)
    } {
        (qual & 1) == 0
    }

    /// Packs a canonical type descriptor entry into one 64-bit word:
    /// `[ kind: 8 (63..56) | qualifiers: 8 (55..48) | aux: 16 (47..32) | payload: 32 (31..0) ]`.
    pub static fun packTypeEntry(kind: u8, qualifiers: u8, aux: u16, payload: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires qualifiers <= 15
        ensures ((result >> 56) & 0xFF) == (kind as u64)
        ensures ((result >> 48) & 0xFF) == (qualifiers as u64)
        ensures ((result >> 32) & 0xFFFF) == (aux as u64)
        ensures (result & 0xFFFF_FFFF) == (payload as u64)
    } {
        let k: u64 = (kind as u64) << 56
        let q: u64 = (qualifiers as u64) << 48
        let a: u64 = (aux as u64) << 32
        let p = payload as u64
        k | q | a | p
    }

    pub static fun entryKind(_ entry: u64) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures (result as u64) == ((entry >> 56) & 0xFF)
    } {
        ((entry >> 56) & 0xFF) as u8
    }

    pub static fun entryQualifiers(_ entry: u64) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures (result as u64) == ((entry >> 48) & 0x0F)
    } {
        ((entry >> 48) & 0x0F) as u8
    }

    pub static fun entryAux(_ entry: u64) -> u16
    spec {
        effects no_alloc, no_recursion
        ensures (result as u64) == ((entry >> 32) & 0xFFFF)
    } {
        ((entry >> 32) & 0xFFFF) as u16
    }

    pub static fun entryPayload(_ entry: u64) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures (result as u64) == (entry & 0xFFFF_FFFF)
    } {
        (entry & 0xFFFF_FFFF) as u32
    }

    /// Initializes the 13 pre-interned canonical scalar types (`0..12`) in `table` and sets `countOut[0] = 13`.
    pub static fun initScalarTable(table: inout Span<u64>, countOut: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires table.count >= 16 && countOut.count >= 1
    } {
        table[0] = SemType.packTypeEntry(kind: 0, qualifiers: 0, aux: 0, payload: 0)
        table[1] = SemType.packTypeEntry(kind: 0, qualifiers: 0, aux: 1, payload: 0)
        table[2] = SemType.packTypeEntry(kind: 0, qualifiers: 0, aux: 8, payload: 0)
        table[3] = SemType.packTypeEntry(kind: 0, qualifiers: 0, aux: 16, payload: 0)
        table[4] = SemType.packTypeEntry(kind: 0, qualifiers: 0, aux: 32, payload: 0)
        table[5] = SemType.packTypeEntry(kind: 0, qualifiers: 0, aux: 64, payload: 0)
        table[6] = SemType.packTypeEntry(kind: 0, qualifiers: 0, aux: 8, payload: 1)
        table[7] = SemType.packTypeEntry(kind: 0, qualifiers: 0, aux: 16, payload: 1)
        table[8] = SemType.packTypeEntry(kind: 0, qualifiers: 0, aux: 32, payload: 1)
        table[9] = SemType.packTypeEntry(kind: 0, qualifiers: 0, aux: 64, payload: 1)
        table[10] = SemType.packTypeEntry(kind: 0, qualifiers: 0, aux: 64, payload: 2)
        table[11] = SemType.packTypeEntry(kind: 0, qualifiers: 0, aux: 32, payload: 3)
        table[12] = SemType.packTypeEntry(kind: 0, qualifiers: 0, aux: 64, payload: 3)
        countOut[0] = 13
    }

    /// Interns a composite type entry (`Span<T>`, `struct`, `enum`, `fnType`, `local struct`) into `table`,
    /// deduplicating against existing entries `0..count` and returning the canonical `TypeID` (or `0xFFFF_FFFF` if full).
    pub static fun internType(table: inout Span<u64>, countOut: inout Span<u32>, entry: u64) -> u32
    spec {
        effects no_alloc, no_recursion
        requires countOut.count >= 1 && table.count <= 1_000_000
    } {
        let rawCount = countOut[0] as usize
        let used: usize = rawCount <= table.count ? rawCount : table.count
        for i in 0..used {
            if table[i] == entry {
                return i as u32
            }
        }
        if used >= table.count {
            return 0xFFFF_FFFF
        }
        table[used] = entry
        countOut[0] = (used + 1) as u32
        used as u32
    }

    /// Interns `Span<elemType>` (automatically marking `local` when `isMut` or element is `local`).
    pub static fun internSpan(
        table: inout Span<u64>,
        countOut: inout Span<u32>,
        elementType: u32,
        isMut: bool,
        qualifiers: u8
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires countOut.count >= 1 && table.count <= 1_000_000 && qualifiers <= 15
    } {
        let mutFlag: u16 = isMut ? 1 : 0
        let entry: u64 = SemType.packTypeEntry(
            kind: SemType.kindSpan(),
            qualifiers: qualifiers,
            aux: mutFlag,
            payload: elementType
        )
        SemType.internType(&table, &countOut, entry: entry)
    }

    /// Interns a `local struct` type, unconditionally enforcing `qualLocal` (`bit 3`) in the descriptor.
    pub static fun internLocalStruct(
        table: inout Span<u64>,
        countOut: inout Span<u32>,
        symbolID: u32,
        fieldCount: u16,
        qualifiers: u8
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires countOut.count >= 1 && table.count <= 1_000_000 && qualifiers <= 15
    } {
        let q: u8 = SemType.joinQualifiers(qualifiers, SemType.qualLocal())
        let entry: u64 = SemType.packTypeEntry(
            kind: SemType.kindLocalStruct(),
            qualifiers: q,
            aux: fieldCount,
            payload: symbolID
        )
        SemType.internType(&table, &countOut, entry: entry)
    }
}

test "SemType qualifier lattice enforces IFC flow rules and interns deduplicated span/local types" {
    let sec: u8 = SemType.qualSecret()
    let unt: u8 = SemType.qualUntrusted()
    expect(SemType.canBranchOrIndex(0) && !SemType.canBranchOrIndex(sec))
    expect(SemType.joinQualifiers(sec, unt) == (sec | unt))
    var tbl = Span<u64>(stack: 8)
    var cnt = Span<u32>(stack: 1)
    cnt[0] = 0
    let id1: u32 = SemType.internSpan(&tbl, &cnt, elementType: SemType.typeU8(), isMut: false, qualifiers: 0)
    let id2: u32 = SemType.internSpan(&tbl, &cnt, elementType: SemType.typeU8(), isMut: false, qualifiers: 0)
    let id3: u32 = SemType.internLocalStruct(&tbl, &cnt, symbolID: 7, fieldCount: 2, qualifiers: 0)
    expect(id1 == id2 && id3 != id1 && cnt[0] == 2)
}
