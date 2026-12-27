/// Canonical 16-byte typed block-parameter SSA `SemIR v2` instruction pool & CFG helpers (`proven`).
///
/// Each `SemInst` occupies exactly 16 bytes (2 x `u64` words, 8 instructions per 128B Apple Silicon cache line):
/// - `word0`: `[ op: 8 (63..56) | qualifiers: 8 (55..48) | flags: 16 (47..32) | typeID: 32 (31..0) ]`
/// - `word1`: `[ arg0: 32 (63..32) | arg1: 32 (31..0) ]`
/// Parallel SoA side-arrays keep the 16-byte hot layout compact with zero pointer indirection:
/// - `originToks: Span<u32>`: source token index per instruction
/// - `edgeArgs: Span<u32>`: flat branch argument pool referenced by `[offset: 20 | count: 12]` in `opBranch.arg1`
proven mod compiler.semir.inst

use compiler.semir.types

/// Canonical zero-alias `SemIR v2` SSA opcode constants & proof/safety flag bits (`proven`, zero heap alloc).
pub struct SemOp {
    // Core SSA, memory, call, and control-flow opcodes (1..24)
    pub static var opConst: u8 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var opParam: u8 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var opAddChecked: u8 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
    pub static var opAddWrap: u8 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static var opSubChecked: u8 spec { effects no_alloc, no_recursion; ensures result == 5 } { 5 }
    pub static var opMulChecked: u8 spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }
    pub static var opLoadSpan: u8 spec { effects no_alloc, no_recursion; ensures result == 7 } { 7 }
    pub static var opStoreSpan: u8 spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }
    pub static var opLoadField: u8 spec { effects no_alloc, no_recursion; ensures result == 9 } { 9 }
    pub static var opStoreField: u8 spec { effects no_alloc, no_recursion; ensures result == 10 } { 10 }
    pub static var opMove: u8 spec { effects no_alloc, no_recursion; ensures result == 11 } { 11 }
    pub static var opRelease: u8 spec { effects no_alloc, no_recursion; ensures result == 12 } { 12 }
    pub static var opCall: u8 spec { effects no_alloc, no_recursion; ensures result == 13 } { 13 }
    /// Unconditional branch (`arg0 = targetBlockID`, `arg1 = packEdgeSlice(offset, count)`).
    pub static var opBranch: u8 spec { effects no_alloc, no_recursion; ensures result == 14 } { 14 }
    /// Conditional branch (`arg0 = condVal`, `arg1 = packCondTargets(thenBlk, elseBlk)`).
    pub static var opCondBr: u8 spec { effects no_alloc, no_recursion; ensures result == 15 } { 15 }
    pub static var opRet: u8 spec { effects no_alloc, no_recursion; ensures result == 16 } { 16 }
    pub static var opThrow: u8 spec { effects no_alloc, no_recursion; ensures result == 17 } { 17 }
    pub static var opDeferEdge: u8 spec { effects no_alloc, no_recursion; ensures result == 18 } { 18 }
    pub static var opAsyncSpawn: u8 spec { effects no_alloc, no_recursion; ensures result == 19 } { 19 }
    pub static var opAsyncJoin: u8 spec { effects no_alloc, no_recursion; ensures result == 20 } { 20 }
    /// Bitwise OR (`|`).
    pub static var opOr: u8 spec { effects no_alloc, no_recursion; ensures result == 21 } { 21 }
    pub static var opLshr: u8 spec { effects no_alloc, no_recursion; ensures result == 22 } { 22 }
    pub static var opUdiv: u8 spec { effects no_alloc, no_recursion; ensures result == 23 } { 23 }
    pub static var opZext: u8 spec { effects no_alloc, no_recursion; ensures result == 24 } { 24 }

    // Block-parameter SSA & integer/control extensions (25..40)
    /// Typed basic-block SSA parameter (`arg0 = paramIndex`, `arg1 = owningBlockID`).
    pub static var opBlockParam: u8 spec { effects no_alloc, no_recursion; ensures result == 25 } { 25 }
    /// Multi-way CFG switch terminator (`arg0 = scrutinee`, `arg1 = armCount`).
    pub static var opSwitch: u8 spec { effects no_alloc, no_recursion; ensures result == 26 } { 26 }
    /// Wrapping subtraction (`-%`).
    pub static var opSubWrap: u8 spec { effects no_alloc, no_recursion; ensures result == 27 } { 27 }
    /// Wrapping multiplication (`*%`).
    pub static var opMulWrap: u8 spec { effects no_alloc, no_recursion; ensures result == 28 } { 28 }
    /// Bitwise AND (`&`).
    pub static var opBitAnd: u8 spec { effects no_alloc, no_recursion; ensures result == 29 } { 29 }
    /// Bitwise XOR (`^`).
    pub static var opBitXor: u8 spec { effects no_alloc, no_recursion; ensures result == 30 } { 30 }
    /// Logical shift left (`<<`).
    pub static var opShl: u8 spec { effects no_alloc, no_recursion; ensures result == 31 } { 31 }
    /// Integer comparison (`arg0 = lhs`, `arg1 = rhs`; `flags` low bits store predicate `icmp*`).
    pub static var opIcmp: u8 spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    /// Branchless select (`arg0 = cond`, `arg1 = packed/trueVal`).
    pub static var opSelect: u8 spec { effects no_alloc, no_recursion; ensures result == 33 } { 33 }
    /// Sub-span slice (`arg0 = baseSpan`, `arg1 = len`).
    pub static var opSlice: u8 spec { effects no_alloc, no_recursion; ensures result == 34 } { 34 }
    /// High 64 bits of unsigned 64x64 multiply (`UMULH`).
    pub static var opMulhU64: u8 spec { effects no_alloc, no_recursion; ensures result == 35 } { 35 }
    /// 64-bit unsigned add-with-carry (`ADCS`).
    pub static var opAddcU64: u8 spec { effects no_alloc, no_recursion; ensures result == 36 } { 36 }
    /// 128-bit portable integer SIMD lane operation (`NEON` / `SSE`).
    pub static var opSimd16: u8 spec { effects no_alloc, no_recursion; ensures result == 37 } { 37 }
    /// RC11 / ARMv8 hardware atomic operation.
    pub static var opAtomic: u8 spec { effects no_alloc, no_recursion; ensures result == 38 } { 38 }
    /// Constant-time hardware DIT entry (`MSR DIT, #1`).
    pub static var opDitEnter: u8 spec { effects no_alloc, no_recursion; ensures result == 39 } { 39 }
    /// Constant-time hardware DIT exit (`MSR DIT, #0`).
    pub static var opDitExit: u8 spec { effects no_alloc, no_recursion; ensures result == 40 } { 40 }

    // SemIR v2 IEEE-754 FP, explicit stack slots, indirect calls, SIMD FP & trap (41..52)
    /// IEEE-754 floating-point add (`f32`/`f64`).
    pub static var opFadd: u8 spec { effects no_alloc, no_recursion; ensures result == 41 } { 41 }
    /// IEEE-754 floating-point subtract (`f32`/`f64`).
    pub static var opFsub: u8 spec { effects no_alloc, no_recursion; ensures result == 42 } { 42 }
    /// IEEE-754 floating-point multiply (`f32`/`f64`).
    pub static var opFmul: u8 spec { effects no_alloc, no_recursion; ensures result == 43 } { 43 }
    /// IEEE-754 floating-point divide (`f32`/`f64`).
    pub static var opFdiv: u8 spec { effects no_alloc, no_recursion; ensures result == 44 } { 44 }
    /// IEEE-754 floating-point comparison (`arg0 = lhs`, `arg1 = rhs`; `flags` stores `icmp*` predicate).
    pub static var opFcmp: u8 spec { effects no_alloc, no_recursion; ensures result == 45 } { 45 }
    /// Explicit stack-frame slot (`arg0 = byteSize`, `arg1 = alignLog2`).
    pub static var opSlotAlloc: u8 spec { effects no_alloc, no_recursion; ensures result == 46 } { 46 }
    /// Load from explicit stack slot (`arg0 = slotID`, `arg1 = byteOffset`).
    pub static var opSlotLoad: u8 spec { effects no_alloc, no_recursion; ensures result == 47 } { 47 }
    /// Store to explicit stack slot (`arg0 = slotID`, `arg1 = valID`).
    pub static var opSlotStore: u8 spec { effects no_alloc, no_recursion; ensures result == 48 } { 48 }
    /// Indirect function call (`arg0 = fnPtrVal`, `arg1 = packEdgeSlice(offset, count)`).
    pub static var opCallIndirect: u8 spec { effects no_alloc, no_recursion; ensures result == 49 } { 49 }
    /// 128-bit portable `Simd4<f32>` lane op (`arg0 = lhs`, `arg1 = rhs`; `flags` selects sub-op).
    pub static var opSimdF32x4: u8 spec { effects no_alloc, no_recursion; ensures result == 50 } { 50 }
    /// 128-bit portable `Simd2<f64>` lane op (`arg0 = lhs`, `arg1 = rhs`; `flags` selects sub-op).
    pub static var opSimdF64x2: u8 spec { effects no_alloc, no_recursion; ensures result == 51 } { 51 }
    /// Unconditional trap terminator (`arg0 = trapCode`, `arg1 = 0`).
    pub static var opTrap: u8 spec { effects no_alloc, no_recursion; ensures result == 52 } { 52 }
    /// Highest valid `SemIR v2` opcode value.
    pub static var maxOp: u8 spec { effects no_alloc, no_recursion; ensures result == 52 } { 52 }

    // Integer / float comparison predicate codes (stored in `flags` for `opIcmp` / `opFcmp`)
    pub static var icmpEq: u16 spec { effects no_alloc, no_recursion } { 1 }
    pub static var icmpNe: u16 spec { effects no_alloc, no_recursion } { 2 }
    pub static var icmpLt: u16 spec { effects no_alloc, no_recursion } { 3 }
    pub static var icmpLe: u16 spec { effects no_alloc, no_recursion } { 4 }
    pub static var icmpGt: u16 spec { effects no_alloc, no_recursion } { 5 }
    pub static var icmpGe: u16 spec { effects no_alloc, no_recursion } { 6 }

    // 16-bit instruction proof/safety flags (bits 0..3: core safety; bits 4..11: AX-1 opt; bit 12: provenance)
    pub static var flagOverflowProven: u16 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var flagBoundsProven: u16 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var flagDmpSafe: u16 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static var flagCtMasked: u16 spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }
    pub static var flagNuw: u16 spec { effects no_alloc, no_recursion; ensures result == 16 } { 16 }
    pub static var flagNsw: u16 spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    pub static var flagNonZero: u16 spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }
    pub static var flagExact: u16 spec { effects no_alloc, no_recursion; ensures result == 128 } { 128 }
    pub static var flagNneg: u16 spec { effects no_alloc, no_recursion; ensures result == 256 } { 256 }
    pub static var flagDisjoint: u16 spec { effects no_alloc, no_recursion; ensures result == 512 } { 512 }
    pub static var flagAlign16: u16 spec { effects no_alloc, no_recursion; ensures result == 1024 } { 1024 }
    pub static var flagFiniteFloat: u16 spec { effects no_alloc, no_recursion; ensures result == 2048 } { 2048 }
    /// Bitmask of ALL AX-1 proof-driven LLVM optimization flags (`bits 4..11 == 0x0FF0`).
    pub static var flagProofOptMask: u16 spec { effects no_alloc, no_recursion; ensures result == 0x0FF0 } { 0x0FF0 }
    /// Proof provenance attestation bit (bit 12, `0x1000`): MUST accompany `flagOverflowProven`/`flagBoundsProven`.
    pub static var flagProofProvenance: u16 spec { effects no_alloc, no_recursion; ensures result == 4096 } { 4096 }

    /// Returns `true` iff `op` is a valid `SemIR v2` opcode (`1..52`).
    pub static fun isValidOp(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion; ensures result == (op >= 1 && op <= 52) } {
        op >= 1 && op <= 52
    }

    /// Returns `true` for CFG terminator opcodes (`opBranch`, `opCondBr`, `opRet`, `opThrow`, `opSwitch`, `opTrap`).
    pub static fun isTerminator(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (op >= 14 && op <= 17) || op == 26 || op == 52
    }

    /// Returns `true` for exit opcodes that must execute active `defer` / `async let` join edges (`opRet`, `opThrow`).
    pub static fun isFunctionExit(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion; ensures result == (op == 16 || op == 17) } {
        op == 16 || op == 17
    }

    /// Returns `true` for wrapping modular arithmetic opcodes (`opAddWrap`, `opSubWrap`, `opMulWrap`).
    pub static fun isWrappingArith(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        op == 4 || op == 27 || op == 28
    }

    /// Returns `true` for IEEE-754 floating-point arithmetic/comparison opcodes (`opFadd..opFcmp`).
    pub static fun isFloatOp(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        op >= 41 && op <= 45
    }
}

/// Formally verified 16-byte `SemInst` pack/unpack, flat buffer append, edge-arg pool, and CFG block helpers.
pub struct SemInstBuf {
    /// Packs `word0` (`[op: 8 | qualifiers: 8 | flags: 16 | typeID: 32]`) with zero bit overlap.
    pub static fun packWord0(op: u8, qualifiers: u8, flags: u16, typeID: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires qualifiers <= 15
        ensures ((result >> 56) & 0xFF) == (op as u64)
        ensures ((result >> 48) & 0xFF) == (qualifiers as u64)
        ensures ((result >> 32) & 0xFFFF) == (flags as u64)
        ensures (result & 0xFFFF_FFFF) == (typeID as u64)
    } {
        ((op as u64) << 56) | ((qualifiers as u64) << 48) | ((flags as u64) << 32) | (typeID as u64)
    }

    /// Packs `word1` (`[arg0: 32 | arg1: 32]`) with zero bit overlap.
    pub static fun packWord1(arg0: u32, arg1: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures ((result >> 32) & 0xFFFF_FFFF) == (arg0 as u64)
        ensures (result & 0xFFFF_FFFF) == (arg1 as u64)
    } {
        ((arg0 as u64) << 32) | (arg1 as u64)
    }

    /// Packs a flat `edgeArgs` slice `[offset: 20 | count: 12]` into one `u32` (`0` iff empty at offset 0).
    pub static fun packEdgeSlice(offset: u32, count: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires offset < 1_048_576 && count < 4_096
        ensures (result >> 12) == offset
        ensures (result & 0xFFF) == count
    } {
        ((offset & 0xF_FFFF) << 12) | (count & 0xFFF)
    }

    pub static fun unpackEdgeOffset(_ packed: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result == (packed >> 12) } {
        packed >> 12
    }

    pub static fun unpackEdgeCount(_ packed: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result == (packed & 0xFFF) } {
        packed & 0xFFF
    }

    /// Packs `opCondBr` `(thenBlk, elseBlk)` target block IDs `[elseBlk: 16 | thenBlk: 16]` into `arg1`.
    pub static fun packCondTargets(thenBlk: u32, elseBlk: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires thenBlk < 65_536 && elseBlk < 65_536
        ensures (result & 0xFFFF) == thenBlk
        ensures ((result >> 16) & 0xFFFF) == elseBlk
    } {
        (thenBlk & 0xFFFF) | ((elseBlk & 0xFFFF) << 16)
    }

    pub static fun unpackCondThen(_ packed: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result == (packed & 0xFFFF) } {
        packed & 0xFFFF
    }

    pub static fun unpackCondElse(_ packed: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result == ((packed >> 16) & 0xFFFF) } {
        (packed >> 16) & 0xFFFF
    }

    pub static fun unpackOp(_ word0: u64) -> u8
    spec { effects no_alloc, no_recursion; ensures (result as u64) == ((word0 >> 56) & 0xFF) } {
        ((word0 >> 56) & 0xFF) as u8
    }

    pub static fun unpackQualifiers(_ word0: u64) -> u8
    spec { effects no_alloc, no_recursion; ensures (result as u64) == ((word0 >> 48) & 0x0F) } {
        ((word0 >> 48) & 0x0F) as u8
    }

    pub static fun unpackFlags(_ word0: u64) -> u16
    spec { effects no_alloc, no_recursion; ensures (result as u64) == ((word0 >> 32) & 0xFFFF) } {
        ((word0 >> 32) & 0xFFFF) as u16
    }

    pub static fun unpackTypeID(_ word0: u64) -> u32
    spec { effects no_alloc, no_recursion; ensures (result as u64) == (word0 & 0xFFFF_FFFF) } {
        (word0 & 0xFFFF_FFFF) as u32
    }

    pub static fun unpackArg0(_ word1: u64) -> u32
    spec { effects no_alloc, no_recursion; ensures (result as u64) == ((word1 >> 32) & 0xFFFF_FFFF) } {
        ((word1 >> 32) & 0xFFFF_FFFF) as u32
    }

    pub static fun unpackArg1(_ word1: u64) -> u32
    spec { effects no_alloc, no_recursion; ensures (result as u64) == (word1 & 0xFFFF_FFFF) } {
        (word1 & 0xFFFF_FFFF) as u32
    }

    /// Maximum number of 16-byte `SemInst` entries storable in `words` (`words.count / 2`).
    pub static fun capacity(_ words: Span<u64>) -> usize
    spec { effects no_alloc, no_recursion; ensures result == (words.count >> 1) } {
        words.count >> 1
    }

    /// Appends `vals[0..count)` to flat `edgeArgs` and returns packed `[offset: 20 | count: 12]`.
    pub static fun appendEdgeArgs(
        edgeArgs: inout Span<u32>, edgeCount: inout Span<u32>,
        _ vals: Span<u32>, count: usize, overflow: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires edgeCount.count >= 1 && count < 4_096 && vals.count <= 2_000_000
    } {
        if count == 0 { return 0 }
        let start = edgeCount[0] as usize
        if start >= 1_048_576 || start > edgeArgs.count || count > edgeArgs.count - start || count > vals.count {
            if overflow.count >= 1 { overflow[0] = 1 }
            return 0
        }
        for i in 0..count {
            edgeArgs[start + i] = vals[i]
        }
        edgeCount[0] = (start + count) as u32
        SemInstBuf.packEdgeSlice(offset: start as u32, count: count as u32)
    }

    /// Fast-path append of a single branch edge argument to `edgeArgs`, returning packed slice.
    pub static fun appendEdgeArg1(
        edgeArgs: inout Span<u32>, edgeCount: inout Span<u32>, val0: u32, overflow: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires edgeCount.count >= 1 } {
        let start = edgeCount[0] as usize
        if start >= 1_048_576 || start >= edgeArgs.count {
            if overflow.count >= 1 { overflow[0] = 1 }
            return 0
        }
        edgeArgs[start] = val0
        edgeCount[0] = (start + 1) as u32
        SemInstBuf.packEdgeSlice(offset: start as u32, count: 1)
    }

    /// Appends one 16-byte `SemInst` to `words` (incrementing `countOut[0]`), returning its SSA `ValueID`
    /// or `0xFFFF_FFFF` if the buffer is full.
    pub static fun append(
        words: inout Span<u64>, countOut: inout Span<u32>,
        op: u8, qualifiers: u8, flags: u16, typeID: u32, arg0: u32, arg1: u32
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires countOut.count >= 1 && words.count <= 2_000_000 && qualifiers <= 15
    } {
        let idx = countOut[0] as usize
        let cap: usize = words.count >> 1
        if idx >= cap { return 0xFFFF_FFFF }
        let base: usize = idx << 1
        words[base] = SemInstBuf.packWord0(op: op, qualifiers: qualifiers, flags: flags, typeID: typeID)
        words[base + 1] = SemInstBuf.packWord1(arg0: arg0, arg1: arg1)
        countOut[0] = (idx + 1) as u32
        idx as u32
    }

    /// Appends one 16-byte `SemInst` AND records its source token in parallel SoA `originToks[idx]`.
    /// Sets `overflow[0] = 1` and returns `0xFFFF_FFFF` fail-closed if `words` or `originToks` is full.
    pub static fun appendWithOrigin(
        words: inout Span<u64>, countOut: inout Span<u32>,
        originToks: inout Span<u32>, overflow: inout Span<u32>,
        op: u8, qualifiers: u8, flags: u16, typeID: u32, arg0: u32, arg1: u32, originTok: u32
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires countOut.count >= 1 && words.count <= 2_000_000 && qualifiers <= 15
    } {
        let idx = countOut[0] as usize
        let id: u32 = SemInstBuf.append(
            &words, &countOut, op: op, qualifiers: qualifiers, flags: flags, typeID: typeID, arg0: arg0, arg1: arg1
        )
        if id == 0xFFFF_FFFF || idx >= originToks.count {
            if overflow.count >= 1 { overflow[0] = 1 }
            return 0xFFFF_FFFF
        }
        originToks[idx] = originTok
        id
    }

    /// Patches `arg0`/`arg1` of an existing instruction `id` (e.g., `opBranch`/`opCondBr` targets or edge slices).
    pub static fun patchArgs(words: inout Span<u64>, id: u32, arg0: u32, arg1: u32) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 } {
        let idx = id as usize
        if idx >= (words.count >> 1) { return false }
        words[(idx << 1) +% 1] = SemInstBuf.packWord1(arg0: arg0, arg1: arg1)
        true
    }

    pub static fun readWord0(_ words: Span<u64>, id: u32) -> u64
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 } {
        let idx = id as usize
        idx >= (words.count >> 1) ? 0 : words[idx << 1]
    }

    pub static fun readWord1(_ words: Span<u64>, id: u32) -> u64
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 } {
        let idx = id as usize
        idx >= (words.count >> 1) ? 0 : words[(idx << 1) + 1]
    }

    /// Sets proof/safety flag bits on an existing instruction `id` in-place.
    pub static fun markFlags(words: inout Span<u64>, id: u32, addFlags: u16) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 } {
        let idx = id as usize
        if idx >= (words.count >> 1) { return false }
        let base: usize = idx << 1
        words[base] = words[base] | ((addFlags as u64) << 32)
        true
    }

    /// Packs a CFG basic-block descriptor `[ startInst: 32 | instCount: 32 ]` into one `u64`.
    pub static fun packBlock(startInst: u32, instCount: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures ((result >> 32) & 0xFFFF_FFFF) == (startInst as u64)
        ensures (result & 0xFFFF_FFFF) == (instCount as u64)
    } {
        ((startInst as u64) << 32) | (instCount as u64)
    }

    pub static fun beginBlock(blocks: inout Span<u64>, blockID: usize, _ instCount: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires instCount.count >= 1 } {
        if blockID >= blocks.count { return false }
        blocks[blockID] = SemInstBuf.packBlock(startInst: instCount[0], instCount: 0)
        true
    }

    pub static fun endBlock(blocks: inout Span<u64>, blockID: usize, _ instCount: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires instCount.count >= 1 } {
        if blockID >= blocks.count { return false }
        let startInst: u32 = SemInstBuf.unpackArg0(blocks[blockID])
        let cur: u32 = instCount[0]
        let len: u32 = cur >= startInst ? (cur - startInst) : 0
        blocks[blockID] = SemInstBuf.packBlock(startInst: startInst, instCount: len)
        true
    }

    /// Emits explicit `opAsyncJoin` edges (LIFO) followed by `opDeferEdge` frames (LIFO) before function exit.
    pub static fun emitExitEdges(
        words: inout Span<u64>, countOut: inout Span<u32>,
        _ activeAsyncHandles: Span<u32>, asyncCount: usize,
        _ activeDefers: Span<u32>, deferCount: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires countOut.count >= 1 && words.count <= 2_000_000
        requires asyncCount <= 256 && deferCount <= 256
        ensures result <= asyncCount + deferCount
    } {
        var emitted: usize = 0
        for step in 0..asyncCount invariant emitted <= step {
            let idx: usize = asyncCount - 1 - step
            if idx < activeAsyncHandles.count {
                let id: u32 = SemInstBuf.append(
                    &words, &countOut, op: SemOp.opAsyncJoin, qualifiers: 0, flags: 0,
                    typeID: SemType.typeVoid, arg0: activeAsyncHandles[idx], arg1: 0
                )
                if id != 0xFFFF_FFFF { emitted += 1 }
            }
        }
        for step in 0..deferCount invariant emitted <= asyncCount + step {
            let idx: usize = deferCount - 1 - step
            if idx < activeDefers.count {
                let id: u32 = SemInstBuf.append(
                    &words, &countOut, op: SemOp.opDeferEdge, qualifiers: 0, flags: 0,
                    typeID: SemType.typeVoid, arg0: activeDefers[idx], arg1: 0
                )
                if id != 0xFFFF_FFFF { emitted += 1 }
            }
        }
        emitted
    }
}

test "SemInstBuf packs block-param SSA ops, edgeArgs slices, Wave-63 ops, and LIFO exit edges" {
    var words = Span<u64>(stack: 16)
    var cnt = Span<u32>(stack: 1)
    cnt[0] = 0
    var ah = Span<u32>(stack: 2)
    ah[0] = 1
    ah[1] = 2
    var df = Span<u32>(stack: 1)
    df[0] = 3
    let n: usize = SemInstBuf.emitExitEdges(&words, &cnt, ah, asyncCount: 2, df, deferCount: 1)
    expect(n == 3 && cnt[0] == 3)

    var orig = Span<u32>(stack: 8)
    var ov = Span<u32>(stack: 1)
    ov[0] = 0
    let bpID: u32 = SemInstBuf.appendWithOrigin(
        &words, &cnt, &orig, &ov, op: SemOp.opBlockParam, qualifiers: 0, flags: 0,
        typeID: SemType.typeU64, arg0: 0, arg1: 1, originTok: 99
    )
    expect(bpID == 3 && orig[3] == 99 && ov[0] == 0)

    var edgeArgs = Span<u32>(stack: 8)
    var ec = Span<u32>(stack: 1)
    ec[0] = 0
    let sl: u32 = SemInstBuf.appendEdgeArg1(&edgeArgs, &ec, val0: bpID, &ov)
    expect(SemInstBuf.unpackEdgeOffset(sl) == 0 && SemInstBuf.unpackEdgeCount(sl) == 1 && edgeArgs[0] == bpID)
    let tgt: u32 = SemInstBuf.packCondTargets(thenBlk: 2, elseBlk: 3)
    expect(SemInstBuf.unpackCondThen(tgt) == 2 && SemInstBuf.unpackCondElse(tgt) == 3)
    expect(SemOp.isTerminator(SemOp.opSwitch) && SemOp.isTerminator(SemOp.opTrap))
    expect(SemOp.isFloatOp(SemOp.opFadd) && SemOp.isValidOp(SemOp.opSimdF64x2) && !SemOp.isValidOp(0))
}
