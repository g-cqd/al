/// Formally verified pure-`al` inline test suite for `bootstrap/semir/{types,inst,hash}.al` (`proven`).
proven mod bootstrap.semir.tests

use bootstrap.semir.hash
use bootstrap.semir.inst
use bootstrap.semir.types

private fun checkLatticeRules() -> bool
spec {
    effects no_alloc, no_recursion
} {
    let secretUntrusted: u8 = SemType.packQualifiers(secret: true, untrusted: true, linear: false, local: false)
    let endorsed: u8 = SemType.endorseQualifiers(secretUntrusted)
    if endorsed != SemType.qualSecret() {
        return false
    }
    if !SemType.isIllegalFlow(srcQual: SemType.qualSecret(), dstQual: 0) {
        return false
    }
    if !SemType.isIllegalFlow(srcQual: SemType.qualLocal(), dstQual: 0) {
        return false
    }
    if SemType.isIllegalFlow(srcQual: secretUntrusted, dstQual: secretUntrusted) {
        return false
    }
    if SemType.canBranchOrIndex(SemType.qualSecret()) {
        return false
    }
    SemType.canBranchOrIndex(SemType.qualUntrusted())
}

/// Verifies canonical `TypeID` interning, deduplication, `local struct`, and 4-bit IFC lattice soundness.
pub fun checkTypesAndLattice() -> bool
spec {
    effects no_alloc, no_recursion
} {
    var table: Span<u64> = Span<u64>(stack: 32)
    var count: Span<u32> = Span<u32>(stack: 2)
    SemType.initScalarTable(inout table, inout count)
    if count[0] != 13 {
        return false
    }

    let spanU8: u32 = SemType.internSpan(inout table, inout count, elementType: SemType.typeU8(), isMut: false, qualifiers: 0)
    let spanU8Dup: u32 = SemType.internSpan(inout table, inout count, elementType: SemType.typeU8(), isMut: false, qualifiers: 0)
    let locStruct: u32 = SemType.internLocalStruct(inout table, inout count, symbolID: 42, fieldCount: 3, qualifiers: SemType.qualSecret())
    if spanU8 != 13 || spanU8Dup != 13 || locStruct != 14 {
        return false
    }

    let locQual: u8 = SemType.entryQualifiers(table[14])
    let expectedLocQual: u8 = SemType.packQualifiers(secret: true, untrusted: false, linear: false, local: true)
    if locQual != expectedLocQual {
        return false
    }
    checkLatticeRules()
}

private fun verifyInstRoundTrip(_ words: Span<u64>, id: u32) -> bool
spec {
    effects no_alloc, no_recursion
    requires words.count <= 2_000_000
} {
    let w0: u64 = SemInstBuf.readWord0(words, id: id)
    let w1: u64 = SemInstBuf.readWord1(words, id: id)
    let expectedFlags: u16 = SemOp.flagDmpSafe() | SemOp.flagOverflowProven() | SemOp.flagCtMasked()
    if SemInstBuf.unpackOp(w0) != SemOp.opAddChecked() {
        return false
    }
    if SemInstBuf.unpackQualifiers(w0) != SemType.qualSecret() {
        return false
    }
    if SemInstBuf.unpackFlags(w0) != expectedFlags {
        return false
    }
    if SemInstBuf.unpackTypeID(w0) != SemType.typeU64() {
        return false
    }
    SemInstBuf.unpackArg0(w1) == 11 && SemInstBuf.unpackArg1(w1) == 22
}

/// Verifies 16-byte `SemInst` pack/unpack round-trip, proof flag marking, CFG block sealing, and LIFO exit edges.
pub fun checkInstAndCfgEdges() -> bool
spec {
    effects no_alloc, no_recursion
} {
    var words: Span<u64> = Span<u64>(stack: 32)
    var count: Span<u32> = Span<u32>(stack: 2)
    var blocks: Span<u64> = Span<u64>(stack: 4)
    var asyncHandles: Span<u32> = Span<u32>(stack: 4)
    var deferFrames: Span<u32> = Span<u32>(stack: 4)
    count[0] = 0

    let began: bool = SemInstBuf.beginBlock(inout blocks, blockID: 0, count)
    let v0: u32 = SemInstBuf.append(
        inout words, inout count, op: SemOp.opAddChecked(), qualifiers: SemType.qualSecret(),
        flags: SemOp.flagDmpSafe(), typeID: SemType.typeU64(), arg0: 11, arg1: 22
    )
    let marked: bool = SemInstBuf.markFlags(inout words, id: v0, addFlags: SemOp.flagOverflowProven() | SemOp.flagCtMasked())

    asyncHandles[0] = 100
    asyncHandles[1] = 101
    deferFrames[0] = 200
    let edges: usize = SemInstBuf.emitExitEdges(
        inout words, inout count, asyncHandles, asyncCount: 2, deferFrames, deferCount: 1
    )
    let retID: u32 = SemInstBuf.append(
        inout words, inout count, op: SemOp.opRet(), qualifiers: 0, flags: 0,
        typeID: SemType.typeVoid(), arg0: v0, arg1: 0
    )
    let sealed: bool = SemInstBuf.endBlock(inout blocks, blockID: 0, count)
    if !began || !marked || !sealed || edges != 3 || retID != 4 {
        return false
    }
    if !verifyInstRoundTrip(words, id: v0) {
        return false
    }

    // LIFO check: async handle 101 joined before 100, then defer frame 200, then opRet
    let firstJoinArg: u32 = SemInstBuf.unpackArg0(SemInstBuf.readWord1(words, id: 1))
    let secondJoinArg: u32 = SemInstBuf.unpackArg0(SemInstBuf.readWord1(words, id: 2))
    let deferOp: u8 = SemInstBuf.unpackOp(SemInstBuf.readWord0(words, id: 3))
    let blockLen: u32 = SemInstBuf.unpackArg1(blocks[0])
    firstJoinArg == 101 && secondJoinArg == 100 && deferOp == SemOp.opDeferEdge() && blockLen == 5
}

/// Verifies deterministic 128-bit declaration signature/body hashing and sensitivity to IR changes.
pub fun checkDeterministicHashing() -> bool
spec {
    effects no_alloc, no_recursion
} {
    var params: Span<u32> = Span<u32>(stack: 4)
    params[0] = SemType.typeU64()
    params[1] = SemType.typeU32()

    var sigA: Span<u64> = Span<u64>(stack: 2)
    var sigB: Span<u64> = Span<u64>(stack: 2)
    SemHash.hashSignature(nameHash: 0xABCD_1234, returnType: SemType.typeU64(), params, paramCount: 2, effectMask: 3, inout sigA)
    SemHash.hashSignature(nameHash: 0xABCD_1234, returnType: SemType.typeU64(), params, paramCount: 2, effectMask: 3, inout sigB)
    if !SemHash.digestsEqual(sigA, sigB) {
        return false
    }

    var words: Span<u64> = Span<u64>(stack: 8)
    var count: Span<u32> = Span<u32>(stack: 2)
    count[0] = 0
    let v0: u32 = SemInstBuf.append(
        inout words, inout count, op: SemOp.opAddChecked(), qualifiers: 0, flags: 0,
        typeID: SemType.typeU64(), arg0: 1, arg1: 2
    )
    var body1: Span<u64> = Span<u64>(stack: 2)
    var body2: Span<u64> = Span<u64>(stack: 2)
    var bodyMut: Span<u64> = Span<u64>(stack: 2)
    SemHash.hashBody(sigA, words, startInst: 0, instCount: 1, inout body1)
    SemHash.hashBody(sigB, words, startInst: 0, instCount: 1, inout body2)
    let _m: bool = SemInstBuf.markFlags(inout words, id: v0, addFlags: SemOp.flagOverflowProven())
    SemHash.hashBody(sigA, words, startInst: 0, instCount: 1, inout bodyMut)

    SemHash.digestsEqual(body1, body2) && !SemHash.digestsEqual(body1, bodyMut)
}

test "SH-1 SemIR: canonical TypeID interning and 4-bit IFC/ownership lattice" {
    checkTypesAndLattice()
}

test "SH-1 SemIR: 16-byte SemInst pack/unpack, proof flags, CFG blocks and LIFO exit edges" {
    checkInstAndCfgEdges()
}

test "SH-1 SemIR: deterministic 128-bit declaration signature and body hashing" {
    checkDeterministicHashing()
}
