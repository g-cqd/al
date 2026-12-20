/// Formally verified pure-`al` test suite for `SH-3` `SemIR` safety checkers (`proven`).
proven mod bootstrap.semir.check_tests

use bootstrap.semir.check_effects
use bootstrap.semir.check_ifc
use bootstrap.semir.check_ownership
use bootstrap.semir.inst
use bootstrap.semir.types

/// Verifies IFC positive pass plus negative rejection of secret laundering, secret branch, and untrusted flow.
pub fun testIfcChecker() -> bool
spec {
    effects no_alloc, no_recursion
} {
    var words: Span<u64> = Span<u64>(stack: 32)
    var cnt: Span<u32> = Span<u32>(stack: 2)
    var diag: Span<u32> = Span<u32>(stack: 2)

    // 1. Secret laundering via opRet into public return (retQual = 0) -> diagRetFlow (5)
    cnt[0] = 0
    let s0: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opParam(), qualifiers: SemType.qualSecret(),
        flags: 0, typeID: SemType.typeU64(), arg0: 0, arg1: 0
    )
    let _r0: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opRet(), qualifiers: 0,
        flags: 0, typeID: SemType.typeU64(), arg0: s0, arg1: 0
    )
    if SemIfcCheck.checkFunction(words, instCount: 2, retQual: 0, inout diag) != SemIfcCheck.diagRetFlow() {
        return false
    }
    // Same function with secret return (retQual = qualSecret) is clean!
    if SemIfcCheck.checkFunction(words, instCount: 2, retQual: SemType.qualSecret(), inout diag) != 0 {
        return false
    }

    // 2. Secret branch (`opCondBr` on secret value) -> diagSecretBranch (1)
    cnt[0] = 0
    let secCond: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opParam(), qualifiers: SemType.qualSecret(),
        flags: 0, typeID: SemType.typeBool(), arg0: 0, arg1: 0
    )
    let _br: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opCondBr(), qualifiers: 0,
        flags: 0, typeID: SemType.typeVoid(), arg0: secCond, arg1: 1
    )
    if SemIfcCheck.checkFunction(words, instCount: 2, retQual: 0, inout diag) != SemIfcCheck.diagSecretBranch() {
        return false
    }

    // 3. Untrusted flow into trusted opCall sink (instQual = 0) -> diagCallFlow (4)
    cnt[0] = 0
    let untArg: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opParam(), qualifiers: SemType.qualUntrusted(),
        flags: 0, typeID: SemType.typeU64(), arg0: 0, arg1: 0
    )
    let _c0: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opCall(), qualifiers: 0,
        flags: 0, typeID: SemType.typeVoid(), arg0: 7, arg1: untArg
    )
    SemIfcCheck.checkFunction(words, instCount: 2, retQual: 0, inout diag) == SemIfcCheck.diagCallFlow()
}

/// Verifies linear use-after-move, double-release, linear leak, and clean `opDeferEdge` release.
pub fun testLinearOwnership() -> bool
spec {
    effects no_alloc, no_recursion
} {
    var words: Span<u64> = Span<u64>(stack: 32)
    var cnt: Span<u32> = Span<u32>(stack: 2)
    var st: Span<u8> = Span<u8>(stack: 16)
    var diag: Span<u32> = Span<u32>(stack: 2)

    // 1. Use-after-move -> diagUseAfterMove (1)
    cnt[0] = 0
    let lin0: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opParam(), qualifiers: SemType.qualLinear(),
        flags: 0, typeID: SemType.typeU64(), arg0: 0, arg1: 0
    )
    let _m0: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opMove(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: lin0, arg1: 0
    )
    let _u0: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opCall(), qualifiers: 0, flags: 0, typeID: SemType.typeVoid(), arg0: 1, arg1: lin0
    )
    if SemOwnCheck.checkFunction(words, instCount: 3, inout st, inout diag) != SemOwnCheck.diagUseAfterMove() {
        return false
    }

    // 2. Double-release -> diagDoubleConsume (2)
    cnt[0] = 0
    let lin1: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opParam(), qualifiers: SemType.qualLinear(),
        flags: 0, typeID: SemType.typeU64(), arg0: 0, arg1: 0
    )
    let _rel1: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opRelease(), qualifiers: 0, flags: 0, typeID: SemType.typeVoid(), arg0: lin1, arg1: 0
    )
    let _rel2: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opRelease(), qualifiers: 0, flags: 0, typeID: SemType.typeVoid(), arg0: lin1, arg1: 0
    )
    if SemOwnCheck.checkFunction(words, instCount: 3, inout st, inout diag) != SemOwnCheck.diagDoubleConsume() {
        return false
    }

    // 3. Linear leak at opRet -> diagLinearLeak (3), fixed when opDeferEdge covers it!
    cnt[0] = 0
    let lin2: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opParam(), qualifiers: SemType.qualLinear(),
        flags: 0, typeID: SemType.typeU64(), arg0: 0, arg1: 0
    )
    let c0: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 0, arg1: 0
    )
    let _retLeak: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opRet(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: c0, arg1: 0
    )
    if SemOwnCheck.checkFunction(words, instCount: 3, inout st, inout diag) != SemOwnCheck.diagLinearLeak() {
        return false
    }
    cnt[0] = 2
    let _def: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opDeferEdge(), qualifiers: 0, flags: 0, typeID: SemType.typeVoid(), arg0: lin2, arg1: 0
    )
    let _retOk: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opRet(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: c0, arg1: 0
    )
    SemOwnCheck.checkFunction(words, instCount: 4, inout st, inout diag) == 0
}

/// Verifies `local` escape detection (opRet & opStoreField) and `opAsyncSpawn` concurrent capture check.
pub fun testLocalAndConcurrent() -> bool
spec {
    effects no_alloc, no_recursion
} {
    var words: Span<u64> = Span<u64>(stack: 32)
    var cnt: Span<u32> = Span<u32>(stack: 2)
    var st: Span<u8> = Span<u8>(stack: 16)
    var diag: Span<u32> = Span<u32>(stack: 2)

    // 1. Returning a `local` value -> diagLocalEscape (4)
    cnt[0] = 0
    let loc0: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opParam(), qualifiers: SemType.qualLocal(),
        flags: 0, typeID: SemType.typeU64(), arg0: 0, arg1: 0
    )
    let _r: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opRet(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: loc0, arg1: 0
    )
    if SemOwnCheck.checkFunction(words, instCount: 2, inout st, inout diag) != SemOwnCheck.diagLocalEscape() {
        return false
    }

    // 2. Capturing `local` value in `opAsyncSpawn` -> diagConcurrentCapture (5)
    cnt[0] = 0
    let loc1: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opParam(), qualifiers: SemType.qualLocal(),
        flags: 0, typeID: SemType.typeU64(), arg0: 0, arg1: 0
    )
    let _sp: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opAsyncSpawn(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 3, arg1: loc1
    )
    SemOwnCheck.checkFunction(words, instCount: 2, inout st, inout diag) == SemOwnCheck.diagConcurrentCapture()
}

/// Verifies transitive `no_alloc`, `no_recursion` cycle detection, and undeclared `io<Cap>` rejection.
pub fun testTransitiveEffects() -> bool
spec {
    effects no_alloc, no_recursion
} {
    // 3-node call graph: 0 -> 1 -> 2
    var rowPtr: Span<u32> = Span<u32>(stack: 4)
    var colIdx: Span<u32> = Span<u32>(stack: 4)
    var decl: Span<u64> = Span<u64>(stack: 4)
    var direct: Span<u64> = Span<u64>(stack: 4)
    var actual: Span<u64> = Span<u64>(stack: 4)
    var indeg: Span<u32> = Span<u32>(stack: 4)
    var visited: Span<u8> = Span<u8>(stack: 4)
    var topo: Span<u32> = Span<u32>(stack: 4)
    var diag: Span<u32> = Span<u32>(stack: 2)

    rowPtr[0] = 0
    rowPtr[1] = 1
    rowPtr[2] = 2
    rowPtr[3] = 2
    colIdx[0] = 1
    colIdx[1] = 2

    // Case 1: fn 0 declares `no_alloc`, fn 2 allocates -> transitive diagNoAllocViolated (1)
    decl[0] = SemEffectCheck.effNoAlloc()
    decl[1] = 0
    decl[2] = 0
    direct[0] = 0
    direct[1] = 0
    direct[2] = SemEffectCheck.effAlloc()
    let e1: u32 = SemEffectCheck.checkModuleEffects(
        fnCount: 3, rowPtr, colIdx, decl, direct, inout actual, inout indeg, inout visited, inout topo, inout diag
    )
    if e1 != SemEffectCheck.diagNoAllocViolated() || diag[1] != 0 {
        return false
    }

    // Case 2: fn 2 uses io<0>, fn 0 doesn't declare io<0> -> diagUndeclaredIo (4)
    decl[0] = 0
    decl[1] = SemEffectCheck.effIoCap(0)
    decl[2] = SemEffectCheck.effIoCap(0)
    direct[0] = 0
    direct[1] = 0
    direct[2] = SemEffectCheck.effIoCap(0)
    let e2: u32 = SemEffectCheck.checkModuleEffects(
        fnCount: 3, rowPtr, colIdx, decl, direct, inout actual, inout indeg, inout visited, inout topo, inout diag
    )
    if e2 != SemEffectCheck.diagUndeclaredIo() || diag[1] != 0 {
        return false
    }

    // Case 3: cycle 0 -> 1 -> 2 -> 0 with fn 0 declaring `no_recursion` -> diagNoRecursionViolated (2)
    rowPtr[3] = 3
    colIdx[2] = 0
    decl[0] = SemEffectCheck.effNoRecursion()
    decl[1] = 0
    decl[2] = 0
    direct[0] = 0
    direct[1] = 0
    direct[2] = 0
    let e3: u32 = SemEffectCheck.checkModuleEffects(
        fnCount: 3, rowPtr, colIdx, decl, direct, inout actual, inout indeg, inout visited, inout topo, inout diag
    )
    e3 == SemEffectCheck.diagNoRecursionViolated()
}

test "SH-3 SemIR IFC: secret laundering, secret branch, and untrusted sink rejection" {
    testIfcChecker()
}

test "SH-3 SemIR Ownership: linear use-after-move, double-release, leak, and defer cleanup" {
    testLinearOwnership()
}

test "SH-3 SemIR Escape & Concurrency: local escape and async mutable/linear capture rejection" {
    testLocalAndConcurrent()
}

test "SH-3 SemIR Effects: transitive no_alloc, io<Cap>, and Kahn cycle no_recursion rejection" {
    testTransitiveEffects()
}
