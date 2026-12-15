// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// Canonical 16-byte typed SSA `SemIR` instruction pool & CFG block/exit-edge helpers (`proven`).
///
/// Each `SemInst` occupies exactly 16 bytes (2 × `u64` words, 8 instructions per 128B Apple Silicon cache line):
/// - `word0`: `[ op: 8 (63..56) | qualifiers: 8 (55..48) | flags: 16 (47..32) | typeID: 32 (31..0) ]`
/// - `word1`: `[ arg0: 32 (63..32) | arg1: 32 (31..0) ]`
proven mod bootstrap.semir.inst

use bootstrap.semir.types

/// Canonical `SemIR` SSA opcode constants & proof/safety flag bits (`proven`, zero heap alloc).
pub struct SemOp {
    pub fun opConst() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }
    pub fun opParam() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 2
    } { 2 }
    pub fun opAddChecked() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 3
    } { 3 }
    pub fun opAddWrap() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 4
    } { 4 }
    pub fun opSubChecked() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 5
    } { 5 }
    pub fun opMulChecked() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 6
    } { 6 }
    pub fun opLoadSpan() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 7
    } { 7 }
    pub fun opStoreSpan() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 8
    } { 8 }
    pub fun opLoadField() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 9
    } { 9 }
    pub fun opStoreField() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 10
    } { 10 }
    pub fun opMove() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 11
    } { 11 }
    pub fun opRelease() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 12
    } { 12 }
    pub fun opCall() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 13
    } { 13 }
    pub fun opBranch() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 14
    } { 14 }
    pub fun opCondBr() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 15
    } { 15 }
    pub fun opRet() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 16
    } { 16 }
    pub fun opThrow() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 17
    } { 17 }
    pub fun opDeferEdge() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 18
    } { 18 }
    pub fun opAsyncSpawn() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 19
    } { 19 }
    pub fun opAsyncJoin() -> u8 spec {
        effects no_alloc, no_recursion
        ensures result == 20
    } { 20 }

    // 16-bit instruction proof/safety flags
    pub fun flagOverflowProven() -> u16 spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }
    pub fun flagBoundsProven() -> u16 spec {
        effects no_alloc, no_recursion
        ensures result == 2
    } { 2 }
    pub fun flagDmpSafe() -> u16 spec {
        effects no_alloc, no_recursion
        ensures result == 4
    } { 4 }
    pub fun flagCtMasked() -> u16 spec {
        effects no_alloc, no_recursion
        ensures result == 8
    } { 8 }

    /// Returns `true` for CFG terminator opcodes (`opBranch`, `opCondBr`, `opRet`, `opThrow`).
    pub fun isTerminator(_ op: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (op >= 14 && op <= 17)
    } {
        op >= 14 && op <= 17
    }

    /// Returns `true` for exit opcodes that must execute active `defer` / `async let` join edges (`opRet`, `opThrow`).
    pub fun isFunctionExit(_ op: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (op == 16 || op == 17)
    } {
        op == 16 || op == 17
    }
}

/// Formally verified 16-byte `SemInst` pack/unpack, flat buffer append, and CFG block/exit-edge helpers.
pub struct SemInstBuf {
    /// Packs `word0` (`[op: 8 | qualifiers: 8 | flags: 16 | typeID: 32]`) with zero bit overlap.
    pub fun packWord0(op: u8, qualifiers: u8, flags: u16, typeID: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires qualifiers <= 15
        ensures  ((result >> 56) & 0xFF) == (op as u64)
        ensures  ((result >> 48) & 0xFF) == (qualifiers as u64)
        ensures  ((result >> 32) & 0xFFFF) == (flags as u64)
        ensures  (result & 0xFFFF_FFFF) == (typeID as u64)
    } {
        let o: u64 = (op as u64) << 56
        let q: u64 = (qualifiers as u64) << 48
        let f: u64 = (flags as u64) << 32
        let t: u64 = typeID as u64
        o | q | f | t
    }

    /// Packs `word1` (`[arg0: 32 | arg1: 32]`) with zero bit overlap.
    pub fun packWord1(arg0: u32, arg1: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures ((result >> 32) & 0xFFFF_FFFF) == (arg0 as u64)
        ensures (result & 0xFFFF_FFFF) == (arg1 as u64)
    } {
        ((arg0 as u64) << 32) | (arg1 as u64)
    }

    pub fun unpackOp(_ word0: u64) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures (result as u64) == ((word0 >> 56) & 0xFF)
    } {
        ((word0 >> 56) & 0xFF) as u8
    }

    pub fun unpackQualifiers(_ word0: u64) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures (result as u64) == ((word0 >> 48) & 0x0F)
    } {
        ((word0 >> 48) & 0x0F) as u8
    }

    pub fun unpackFlags(_ word0: u64) -> u16
    spec {
        effects no_alloc, no_recursion
        ensures (result as u64) == ((word0 >> 32) & 0xFFFF)
    } {
        ((word0 >> 32) & 0xFFFF) as u16
    }

    pub fun unpackTypeID(_ word0: u64) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures (result as u64) == (word0 & 0xFFFF_FFFF)
    } {
        (word0 & 0xFFFF_FFFF) as u32
    }

    pub fun unpackArg0(_ word1: u64) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures (result as u64) == ((word1 >> 32) & 0xFFFF_FFFF)
    } {
        ((word1 >> 32) & 0xFFFF_FFFF) as u32
    }

    pub fun unpackArg1(_ word1: u64) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures (result as u64) == (word1 & 0xFFFF_FFFF)
    } {
        (word1 & 0xFFFF_FFFF) as u32
    }

    /// Maximum number of 16-byte `SemInst` entries storable in `words` (`words.count / 2`).
    pub fun capacity(_ words: Span<u64>) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == (words.count >> 1)
    } {
        words.count >> 1
    }

    /// Appends one 16-byte `SemInst` to `words` (incrementing `countOut[0]`), returning its SSA `ValueID`
    /// or `0xFFFF_FFFF` if the buffer is full.
    pub fun append(
        mut words: Span<u64>,
        mut countOut: Span<u32>,
        op: u8,
        qualifiers: u8,
        flags: u16,
        typeID: u32,
        arg0: u32,
        arg1: u32
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires countOut.count >= 1 && words.count <= 2_000_000 && qualifiers <= 15
    } {
        let idx: usize = countOut[0] as usize
        let cap: usize = words.count >> 1
        if idx >= cap { return 0xFFFF_FFFF }
        let base: usize = idx << 1
        words[base] = SemInstBuf.packWord0(op: op, qualifiers: qualifiers, flags: flags, typeID: typeID)
        words[base + 1] = SemInstBuf.packWord1(arg0: arg0, arg1: arg1)
        countOut[0] = (idx + 1) as u32
        idx as u32
    }

    /// Reads `word0` of instruction `id` (`0` if out of bounds).
    pub fun readWord0(_ words: Span<u64>, id: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000
    } {
        let idx: usize = id as usize
        let cap: usize = words.count >> 1
        if idx >= cap { return 0 }
        words[idx << 1]
    }

    /// Reads `word1` of instruction `id` (`0` if out of bounds).
    pub fun readWord1(_ words: Span<u64>, id: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000
    } {
        let idx: usize = id as usize
        let cap: usize = words.count >> 1
        if idx >= cap { return 0 }
        words[(idx << 1) + 1]
    }

    /// Sets proof/safety flag bits (`flagOverflowProven`, `flagBoundsProven`, `flagDmpSafe`, `flagCtMasked`)
    /// on an existing instruction `id` in-place (preserving `op`, `qualifiers`, and `typeID`).
    pub fun markFlags(mut words: Span<u64>, id: u32, addFlags: u16) -> bool
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000
    } {
        let idx: usize = id as usize
        let cap: usize = words.count >> 1
        if idx >= cap { return false }
        let base: usize = idx << 1
        let w0: u64 = words[base]
        words[base] = w0 | ((addFlags as u64) << 32)
        true
    }

    /// Packs a CFG basic-block descriptor `[ startInst: 32 | instCount: 32 ]` into one `u64`.
    pub fun packBlock(startInst: u32, instCount: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures ((result >> 32) & 0xFFFF_FFFF) == (startInst as u64)
        ensures (result & 0xFFFF_FFFF) == (instCount as u64)
    } {
        ((startInst as u64) << 32) | (instCount as u64)
    }

    /// Begins a CFG basic block in `blocks[blockID]` starting at the current instruction cursor `instCount[0]`.
    pub fun beginBlock(mut blocks: Span<u64>, blockID: usize, _ instCount: Span<u32>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires instCount.count >= 1
    } {
        if blockID >= blocks.count { return false }
        blocks[blockID] = SemInstBuf.packBlock(startInst: instCount[0], instCount: 0)
        true
    }

    /// Seals a CFG basic block in `blocks[blockID]` with its instruction count `endInst - startInst`.
    pub fun endBlock(mut blocks: Span<u64>, blockID: usize, _ instCount: Span<u32>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires instCount.count >= 1
    } {
        if blockID >= blocks.count { return false }
        let startInst: u32 = SemInstBuf.unpackArg0(blocks[blockID])
        let cur: u32 = instCount[0]
        let len: u32 = cur >= startInst ? (cur - startInst) : 0
        blocks[blockID] = SemInstBuf.packBlock(startInst: startInst, instCount: len)
        true
    }

    /// Emits explicit `opAsyncJoin` edges for all active `async let` handles (LIFO) followed by
    /// `opDeferEdge` frames (LIFO) before a function exit (`opRet` / `opThrow`).
    /// Returns the total number of exit cleanup edges appended.
    pub fun emitExitEdges(
        mut words: Span<u64>,
        mut countOut: Span<u32>,
        _ activeAsyncHandles: Span<u32>,
        asyncCount: usize,
        _ activeDefers: Span<u32>,
        deferCount: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires countOut.count >= 1 && words.count <= 2_000_000
        requires asyncCount <= 256 && deferCount <= 256
        ensures  result <= asyncCount + deferCount
    } {
        var emitted: usize = 0
        for step in 0..asyncCount invariant emitted <= step {
            let idx: usize = asyncCount - 1 - step
            if idx < activeAsyncHandles.count {
                let h: u32 = activeAsyncHandles[idx]
                let id: u32 = SemInstBuf.append(
                    mut words, mut countOut, op: SemOp.opAsyncJoin(), qualifiers: 0, flags: 0,
                    typeID: SemType.typeVoid(), arg0: h, arg1: 0
                )
                if id != 0xFFFF_FFFF { emitted += 1 }
            }
        }
        for step in 0..deferCount invariant emitted <= asyncCount + step {
            let idx: usize = deferCount - 1 - step
            if idx < activeDefers.count {
                let d: u32 = activeDefers[idx]
                let id: u32 = SemInstBuf.append(
                    mut words, mut countOut, op: SemOp.opDeferEdge(), qualifiers: 0, flags: 0,
                    typeID: SemType.typeVoid(), arg0: d, arg1: 0
                )
                if id != 0xFFFF_FFFF { emitted += 1 }
            }
        }
        emitted
    }
}
