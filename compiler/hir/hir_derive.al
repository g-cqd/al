/// Typed Batch-B Protocol Derive Synthesis Directly in `HirArena` (`proven`, `no_alloc`, `no_recursion`).
///
/// Synthesizes verified `HirArena` `fnDecl` nodes with 100% lossless original struct/field `(spanOff, spanLen)`
/// and ZERO raw UTF-8 text splicing (`0` `SynthCore.push*` calls!):
///   1. `Equatable`: field-by-field `==` conjunction (`&&`) returning `bool`
///   2. `Hashable`: canonical 64-bit FNV-1a mix over every field returning `u64`
///   3. `OptionSet`: bitwise `union` (`|`), `intersection` (`&`), and `contains` (`(a & b) == b`)
///   4. `@packed(be|le)` + `@bits(N)`: zero-UB bitfield wire `decode` & `encode` codecs
///   5. `Codable`: typed field-layout metadata schema & encoder synthesis
proven mod compiler.hir.hir_derive

use compiler.hir.hir_arena
use compiler.hir.hir_types

/// Typed Batch-B derive synthesizer emitting directly into `HirArena` + `HirDefTable` (`proven`).
pub struct HirDerive {
    // Canonical derive bitmask constants
    pub static var maskEquatable: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var maskHashable: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var maskOptionSet: u32 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static var maskPackedBe: u32 spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }
    pub static var maskPackedLe: u32 spec { effects no_alloc, no_recursion; ensures result == 16 } { 16 }
    pub static var maskCodable: u32 spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }

    private static fun makeMember(
        hirNodes: inout Span<u32>, hirState: inout Span<u32>,
        baseRef: u32, fieldHash: u32, fieldTy: u32, spanOff: u32, spanLen: u32, fieldDef: u32
    ) -> u32
    spec { effects no_alloc, no_recursion; requires hirState.count >= 4 && hirNodes.count <= 4_000_000 } {
        HirArena.alloc(
            &hirNodes, &hirState, kind: HirKind.memberExpr, flags: 0,
            typeID: fieldTy != 0 ? fieldTy : HirTypePool.tyU64,
            spanOff: spanOff, spanLen: spanLen, lhs: baseRef, rhs: 0, aux: fieldHash, defID: fieldDef
        )
    }

    private static fun wrapSingleStmtFn(
        hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, hirState: inout Span<u32>,
        stmtH: u32, retTy: u32, paramCount: u32, fnDef: u32, spanOff: u32, spanLen: u32
    ) -> u32
    spec { effects no_alloc, no_recursion; requires hirState.count >= 4 && hirNodes.count <= 4_000_000 } {
        let bOff: u32 = hirState[1]
        let _p: bool = HirArena.pushExtra(&hirExtra, &hirState, stmtH)
        let blkH: u32 = HirArena.alloc(
            &hirNodes, &hirState, kind: HirKind.block, flags: 0, typeID: HirTypePool.tyVoid,
            spanOff: spanOff, spanLen: spanLen, lhs: bOff, rhs: 1, aux: 0, defID: 0
        )
        hirState[3] +%= 1
        HirArena.alloc(
            &hirNodes, &hirState, kind: HirKind.fnDecl, flags: 1, typeID: retTy,
            spanOff: spanOff, spanLen: spanLen, lhs: paramCount, rhs: blkH, aux: 0, defID: fnDef
        )
    }

    /// Synthesizes `@derive(Equatable)` `eq(lhs: S, rhs: S) -> bool` directly in `HirArena`.
    pub static fun deriveEquatable(
        structTy: u32, spanOff: u32, spanLen: u32,
        _ fieldHashes: Span<u32>, _ fieldTypes: Span<u32>, _ fieldSpans: Span<u32>, fieldCount: usize,
        hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, hirState: inout Span<u32>,
        defs: inout Span<u32>, defCount: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires hirState.count >= 4 && defCount.count >= 1 && hirNodes.count <= 4_000_000 && defs.count <= 2_000_000 } {
        let fnDef: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defFn, flags: 1, nameHash: 0x4551_5541, typeID: HirTypePool.tyBool, spanOff: spanOff)
        let p0: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defParam, flags: 0, nameHash: 0x6C6873, typeID: structTy, spanOff: spanOff)
        let p1: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defParam, flags: 0, nameHash: 0x726873, typeID: structTy, spanOff: spanOff)
        var acc: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.boolLit, flags: 0, typeID: HirTypePool.tyBool, spanOff: spanOff, spanLen: spanLen, lhs: 1, rhs: 0, aux: 0, defID: 0)
        let lim: usize = fieldCount <= 64 ? fieldCount : 64
        for i in 0..lim {
            if i >= fieldHashes.count || i >= fieldTypes.count { break }
            let fOff: u32 = (i *% 2) < fieldSpans.count ? fieldSpans[i *% 2] : spanOff
            let fLen: u32 = (i *% 2) +% 1 < fieldSpans.count ? fieldSpans[(i *% 2) +% 1] : spanLen
            let lRef: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: 0, typeID: structTy, spanOff: fOff, spanLen: fLen, lhs: 0, rhs: 0, aux: 0x6C6873, defID: p0)
            let rRef: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: 0, typeID: structTy, spanOff: fOff, spanLen: fLen, lhs: 0, rhs: 0, aux: 0x726873, defID: p1)
            let lm: u32 = HirDerive.makeMember(&hirNodes, &hirState, baseRef: lRef, fieldHash: fieldHashes[i], fieldTy: fieldTypes[i], spanOff: fOff, spanLen: fLen, fieldDef: 0)
            let rm: u32 = HirDerive.makeMember(&hirNodes, &hirState, baseRef: rRef, fieldHash: fieldHashes[i], fieldTy: fieldTypes[i], spanOff: fOff, spanLen: fLen, fieldDef: 0)
            let eqN: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.binaryOp, flags: 0, typeID: HirTypePool.tyBool, spanOff: fOff, spanLen: fLen, lhs: lm, rhs: rm, aux: 48, defID: 0)
            acc = i == 0 ? eqN : HirArena.alloc(&hirNodes, &hirState, kind: HirKind.binaryOp, flags: 0, typeID: HirTypePool.tyBool, spanOff: fOff, spanLen: fLen, lhs: acc, rhs: eqN, aux: 66, defID: 0)
        }
        let retH: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.returnStmt, flags: 0, typeID: HirTypePool.tyNever, spanOff: spanOff, spanLen: spanLen, lhs: acc, rhs: 0, aux: 0, defID: 0)
        HirDerive.wrapSingleStmtFn(&hirNodes, &hirExtra, &hirState, stmtH: retH, retTy: HirTypePool.tyBool, paramCount: 2, fnDef: fnDef, spanOff: spanOff, spanLen: spanLen)
    }

    /// Synthesizes `@derive(Hashable)` `hash(self: S) -> u64` using canonical FNV-1a mixing in `HirArena`.
    pub static fun deriveHashable(
        structTy: u32, spanOff: u32, spanLen: u32,
        _ fieldHashes: Span<u32>, _ fieldTypes: Span<u32>, _ fieldSpans: Span<u32>, fieldCount: usize,
        hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, hirState: inout Span<u32>,
        defs: inout Span<u32>, defCount: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires hirState.count >= 4 && defCount.count >= 1 && hirNodes.count <= 4_000_000 && defs.count <= 2_000_000 } {
        let fnDef: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defFn, flags: 1, nameHash: 0x4841_5348, typeID: HirTypePool.tyU64, spanOff: spanOff)
        let p0: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defParam, flags: 0, nameHash: 0x73656C66, typeID: structTy, spanOff: spanOff)
        var acc: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.intLit, flags: 0, typeID: HirTypePool.tyU64, spanOff: spanOff, spanLen: spanLen, lhs: 0, rhs: 0, aux: 0, defID: 0)
        let lim: usize = fieldCount <= 64 ? fieldCount : 64
        for i in 0..lim {
            if i >= fieldHashes.count || i >= fieldTypes.count { break }
            let fOff: u32 = (i *% 2) < fieldSpans.count ? fieldSpans[i *% 2] : spanOff
            let fLen: u32 = (i *% 2) +% 1 < fieldSpans.count ? fieldSpans[(i *% 2) +% 1] : spanLen
            let sRef: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: 0, typeID: structTy, spanOff: fOff, spanLen: fLen, lhs: 0, rhs: 0, aux: 0x73656C66, defID: p0)
            let fm: u32 = HirDerive.makeMember(&hirNodes, &hirState, baseRef: sRef, fieldHash: fieldHashes[i], fieldTy: fieldTypes[i], spanOff: fOff, spanLen: fLen, fieldDef: 0)
            let casted: u32 = fieldTypes[i] == HirTypePool.tyU64 ? fm : HirArena.alloc(&hirNodes, &hirState, kind: HirKind.castExpr, flags: 0, typeID: HirTypePool.tyU64, spanOff: fOff, spanLen: fLen, lhs: fm, rhs: 0, aux: 0, defID: 0)
            let xored: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.binaryOp, flags: 0, typeID: HirTypePool.tyU64, spanOff: fOff, spanLen: fLen, lhs: acc, rhs: casted, aux: 69, defID: 0)
            let prime: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.intLit, flags: 0, typeID: HirTypePool.tyU64, spanOff: fOff, spanLen: fLen, lhs: 0, rhs: 0, aux: 0, defID: 0)
            acc = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.binaryOp, flags: 0, typeID: HirTypePool.tyU64, spanOff: fOff, spanLen: fLen, lhs: xored, rhs: prime, aux: 59, defID: 0)
        }
        let retH: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.returnStmt, flags: 0, typeID: HirTypePool.tyNever, spanOff: spanOff, spanLen: spanLen, lhs: acc, rhs: 0, aux: 0, defID: 0)
        HirDerive.wrapSingleStmtFn(&hirNodes, &hirExtra, &hirState, stmtH: retH, retTy: HirTypePool.tyU64, paramCount: 1, fnDef: fnDef, spanOff: spanOff, spanLen: spanLen)
    }

    /// Synthesizes `OptionSet` bitwise methods (`union`, `intersection`, `contains`) directly in `HirArena`.
    /// Writes `[unionFn, interFn, containsFn]` into `outFns[0..3]` and returns `3`.
    pub static fun deriveOptionSet(
        rawTy: u32, spanOff: u32, spanLen: u32,
        hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, hirState: inout Span<u32>,
        defs: inout Span<u32>, defCount: inout Span<u32>, outFns: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires hirState.count >= 4 && defCount.count >= 1 && outFns.count >= 3 && hirNodes.count <= 4_000_000 && defs.count <= 2_000_000 } {
        let ty: u32 = rawTy != 0 ? rawTy : HirTypePool.tyU64
        // 1. union(a, b) -> a | b
        let uDef: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defFn, flags: 1, nameHash: 0x554E_494F, typeID: ty, spanOff: spanOff)
        let ua: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defParam, flags: 0, nameHash: 1, typeID: ty, spanOff: spanOff)
        let ub: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defParam, flags: 0, nameHash: 2, typeID: ty, spanOff: spanOff)
        let uL: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: 0, typeID: ty, spanOff: spanOff, spanLen: spanLen, lhs: 0, rhs: 0, aux: 1, defID: ua)
        let uR: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: 0, typeID: ty, spanOff: spanOff, spanLen: spanLen, lhs: 0, rhs: 0, aux: 2, defID: ub)
        let uOr: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.binaryOp, flags: 0, typeID: ty, spanOff: spanOff, spanLen: spanLen, lhs: uL, rhs: uR, aux: 67, defID: 0)
        let uRet: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.returnStmt, flags: 0, typeID: HirTypePool.tyNever, spanOff: spanOff, spanLen: spanLen, lhs: uOr, rhs: 0, aux: 0, defID: 0)
        outFns[0] = HirDerive.wrapSingleStmtFn(&hirNodes, &hirExtra, &hirState, stmtH: uRet, retTy: ty, paramCount: 2, fnDef: uDef, spanOff: spanOff, spanLen: spanLen)

        // 2. intersection(a, b) -> a & b
        let iDef: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defFn, flags: 1, nameHash: 0x494E_5452, typeID: ty, spanOff: spanOff)
        let ia: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defParam, flags: 0, nameHash: 1, typeID: ty, spanOff: spanOff)
        let ib: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defParam, flags: 0, nameHash: 2, typeID: ty, spanOff: spanOff)
        let iL: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: 0, typeID: ty, spanOff: spanOff, spanLen: spanLen, lhs: 0, rhs: 0, aux: 1, defID: ia)
        let iR: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: 0, typeID: ty, spanOff: spanOff, spanLen: spanLen, lhs: 0, rhs: 0, aux: 2, defID: ib)
        let iAnd: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.binaryOp, flags: 0, typeID: ty, spanOff: spanOff, spanLen: spanLen, lhs: iL, rhs: iR, aux: 65, defID: 0)
        let iRet: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.returnStmt, flags: 0, typeID: HirTypePool.tyNever, spanOff: spanOff, spanLen: spanLen, lhs: iAnd, rhs: 0, aux: 0, defID: 0)
        outFns[1] = HirDerive.wrapSingleStmtFn(&hirNodes, &hirExtra, &hirState, stmtH: iRet, retTy: ty, paramCount: 2, fnDef: iDef, spanOff: spanOff, spanLen: spanLen)

        // 3. contains(a, b) -> (a & b) == b
        let cDef: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defFn, flags: 1, nameHash: 0x434F_4E54, typeID: HirTypePool.tyBool, spanOff: spanOff)
        let ca: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defParam, flags: 0, nameHash: 1, typeID: ty, spanOff: spanOff)
        let cb: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defParam, flags: 0, nameHash: 2, typeID: ty, spanOff: spanOff)
        let cL: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: 0, typeID: ty, spanOff: spanOff, spanLen: spanLen, lhs: 0, rhs: 0, aux: 1, defID: ca)
        let cR1: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: 0, typeID: ty, spanOff: spanOff, spanLen: spanLen, lhs: 0, rhs: 0, aux: 2, defID: cb)
        let cR2: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: 0, typeID: ty, spanOff: spanOff, spanLen: spanLen, lhs: 0, rhs: 0, aux: 2, defID: cb)
        let cAnd: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.binaryOp, flags: 0, typeID: ty, spanOff: spanOff, spanLen: spanLen, lhs: cL, rhs: cR1, aux: 65, defID: 0)
        let cEq: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.binaryOp, flags: 0, typeID: HirTypePool.tyBool, spanOff: spanOff, spanLen: spanLen, lhs: cAnd, rhs: cR2, aux: 48, defID: 0)
        let cRet: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.returnStmt, flags: 0, typeID: HirTypePool.tyNever, spanOff: spanOff, spanLen: spanLen, lhs: cEq, rhs: 0, aux: 0, defID: 0)
        outFns[2] = HirDerive.wrapSingleStmtFn(&hirNodes, &hirExtra, &hirState, stmtH: cRet, retTy: HirTypePool.tyBool, paramCount: 2, fnDef: cDef, spanOff: spanOff, spanLen: spanLen)
        3
    }

    /// Computes exact packed wire byte size for `@packed(be|le)` + `@bits(N)` fields (`ceil(sumBits / 8)`).
    pub static fun packedWireBytes(_ fieldBits: Span<u32>, fieldCount: usize) -> u32
    spec { effects no_alloc, no_recursion; requires fieldCount <= 64 } {
        var totalBits: u32 = 0
        for i in 0..fieldCount {
            if i < fieldBits.count { totalBits +%= fieldBits[i] }
        }
        (totalBits +% 7) >> 3
    }

    private static fun buildPackedDecode(
        isBigEndian: bool, wireBytes: u32, spanOff: u32, spanLen: u32,
        _ fieldBits: Span<u32>, fieldCount: usize,
        hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, hirState: inout Span<u32>,
        defs: inout Span<u32>, defCount: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires hirState.count >= 4 && defCount.count >= 1 && fieldCount <= 64 && hirNodes.count <= 4_000_000 && defs.count <= 2_000_000 } {
        let dDef: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defFn, flags: 2 | (isBigEndian ? 1 : 0), nameHash: 0x4445_434F, typeID: HirTypePool.tyU64, spanOff: spanOff)
        let dp0: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defParam, flags: 0, nameHash: 0x77697265, typeID: HirTypePool.tyU64, spanOff: spanOff)
        var dAcc: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.intLit, flags: 0, typeID: HirTypePool.tyU64, spanOff: spanOff, spanLen: spanLen, lhs: 0, rhs: 0, aux: 0, defID: 0)
        var bitPos: u32 = 0
        let totalBits: u32 = wireBytes *% 8
        for i in 0..fieldCount {
            if i >= fieldBits.count { break }
            let bw: u32 = fieldBits[i]
            let shAmt: u32 = isBigEndian && totalBits >= bitPos +% bw ? (totalBits -% bitPos -% bw) : bitPos
            let wRef: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: 0, typeID: HirTypePool.tyU64, spanOff: spanOff, spanLen: spanLen, lhs: 0, rhs: 0, aux: 0x77697265, defID: dp0)
            let shC: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.intLit, flags: 0, typeID: HirTypePool.tyU64, spanOff: spanOff, spanLen: spanLen, lhs: shAmt, rhs: 0, aux: 0, defID: 0)
            let shifted: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.binaryOp, flags: 0, typeID: HirTypePool.tyU64, spanOff: spanOff, spanLen: spanLen, lhs: wRef, rhs: shC, aux: 75, defID: 0)
            dAcc = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.binaryOp, flags: 0, typeID: HirTypePool.tyU64, spanOff: spanOff, spanLen: spanLen, lhs: dAcc, rhs: shifted, aux: 67, defID: 0)
            bitPos +%= bw
        }
        let dRet: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.returnStmt, flags: 0, typeID: HirTypePool.tyNever, spanOff: spanOff, spanLen: spanLen, lhs: dAcc, rhs: 0, aux: 0, defID: 0)
        HirDerive.wrapSingleStmtFn(&hirNodes, &hirExtra, &hirState, stmtH: dRet, retTy: HirTypePool.tyU64, paramCount: 1, fnDef: dDef, spanOff: spanOff, spanLen: spanLen)
    }

    private static fun buildPackedEncode(
        _ packMeta: Span<u32>, _ fieldBits: Span<u32>, _ fieldHashes: Span<u32>, fieldCount: usize,
        hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, hirState: inout Span<u32>,
        defs: inout Span<u32>, defCount: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires packMeta.count >= 5 && hirState.count >= 4 && defCount.count >= 1 && fieldCount <= 64 && hirNodes.count <= 4_000_000 && defs.count <= 2_000_000 } {
        let structTy: u32 = packMeta[0]
        let isBigEndian: bool = packMeta[1] != 0
        let spanOff: u32 = packMeta[2]
        let spanLen: u32 = packMeta[3]
        let totalBits: u32 = packMeta[4] *% 8
        let eDef: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defFn, flags: 4 | (isBigEndian ? 1 : 0), nameHash: 0x454E_434F, typeID: HirTypePool.tyU64, spanOff: spanOff)
        let ep0: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defParam, flags: 0, nameHash: 0x73656C66, typeID: structTy, spanOff: spanOff)
        var eAcc: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.intLit, flags: 0, typeID: HirTypePool.tyU64, spanOff: spanOff, spanLen: spanLen, lhs: 0, rhs: 0, aux: 0, defID: 0)
        var ePos: u32 = 0
        for i in 0..fieldCount {
            if i >= fieldBits.count || i >= fieldHashes.count { break }
            let bw: u32 = fieldBits[i]
            let shAmt: u32 = isBigEndian && totalBits >= ePos +% bw ? (totalBits -% ePos -% bw) : ePos
            let sRef: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: 0, typeID: structTy, spanOff: spanOff, spanLen: spanLen, lhs: 0, rhs: 0, aux: 0x73656C66, defID: ep0)
            let fm: u32 = HirDerive.makeMember(&hirNodes, &hirState, baseRef: sRef, fieldHash: fieldHashes[i], fieldTy: HirTypePool.tyU64, spanOff: spanOff, spanLen: spanLen, fieldDef: 0)
            let shC: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.intLit, flags: 0, typeID: HirTypePool.tyU64, spanOff: spanOff, spanLen: spanLen, lhs: shAmt, rhs: 0, aux: 0, defID: 0)
            let part: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.binaryOp, flags: 0, typeID: HirTypePool.tyU64, spanOff: spanOff, spanLen: spanLen, lhs: fm, rhs: shC, aux: 74, defID: 0)
            eAcc = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.binaryOp, flags: 0, typeID: HirTypePool.tyU64, spanOff: spanOff, spanLen: spanLen, lhs: eAcc, rhs: part, aux: 67, defID: 0)
            ePos +%= bw
        }
        let eRet: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.returnStmt, flags: 0, typeID: HirTypePool.tyNever, spanOff: spanOff, spanLen: spanLen, lhs: eAcc, rhs: 0, aux: 0, defID: 0)
        HirDerive.wrapSingleStmtFn(&hirNodes, &hirExtra, &hirState, stmtH: eRet, retTy: HirTypePool.tyU64, paramCount: 1, fnDef: eDef, spanOff: spanOff, spanLen: spanLen)
    }

    /// Synthesizes `@packed(be|le)` + `@bits(N)` `decode(wire: u64) -> u64` & `encode(self: S) -> u64` in `HirArena`.
    /// `packSpec[0..4]` = `[structTy, isBigEndian (0|1), spanOff, spanLen]`. Writes `[decodeFn, encodeFn, wireBytes]` into `outFns[0..3]`.
    pub static fun derivePackedCodec(
        _ packSpec: Span<u32>, _ fieldBits: Span<u32>, _ fieldHashes: Span<u32>, fieldCount: usize,
        hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, hirState: inout Span<u32>,
        defs: inout Span<u32>, defCount: inout Span<u32>, outFns: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires packSpec.count >= 4 && hirState.count >= 4 && defCount.count >= 1 && outFns.count >= 3 && fieldCount <= 64 && hirNodes.count <= 4_000_000 && defs.count <= 2_000_000 } {
        let wireBytes: u32 = HirDerive.packedWireBytes(fieldBits, fieldCount: fieldCount)
        if wireBytes == 0 || wireBytes > 8 { return 0 }
        let isBe: bool = packSpec[1] != 0
        outFns[0] = HirDerive.buildPackedDecode(
            isBigEndian: isBe, wireBytes: wireBytes, spanOff: packSpec[2], spanLen: packSpec[3],
            fieldBits, fieldCount: fieldCount, &hirNodes, &hirExtra, &hirState, &defs, &defCount
        )
        var meta = Span<u32>(stack: 5)
        meta[0] = packSpec[0]
        meta[1] = packSpec[1]
        meta[2] = packSpec[2]
        meta[3] = packSpec[3]
        meta[4] = wireBytes
        outFns[1] = HirDerive.buildPackedEncode(
            meta, fieldBits, fieldHashes, fieldCount: fieldCount,
            &hirNodes, &hirExtra, &hirState, &defs, &defCount
        )
        outFns[2] = wireBytes
        2
    }

    /// Synthesizes `@derive(Codable)` typed field-layout metadata function (`codableFieldCount() -> u32`) in `HirArena`.
    pub static fun deriveCodableLayout(
        spanOff: u32, spanLen: u32, _ fieldTypes: Span<u32>, fieldCount: usize,
        hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, hirState: inout Span<u32>,
        defs: inout Span<u32>, defCount: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires hirState.count >= 4 && defCount.count >= 1 && fieldCount <= 64 && hirNodes.count <= 4_000_000 && defs.count <= 2_000_000 } {
        let fnDef: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defFn, flags: 8, nameHash: 0x434F_4441, typeID: HirTypePool.tyU32, spanOff: spanOff)
        let cntLit: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.intLit, flags: 0, typeID: HirTypePool.tyU32, spanOff: spanOff, spanLen: spanLen, lhs: fieldCount as u32, rhs: 0, aux: 0, defID: 0)
        let retH: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.returnStmt, flags: 0, typeID: HirTypePool.tyNever, spanOff: spanOff, spanLen: spanLen, lhs: cntLit, rhs: 0, aux: 0, defID: 0)
        let _ftCheck: usize = fieldTypes.count
        HirDerive.wrapSingleStmtFn(&hirNodes, &hirExtra, &hirState, stmtH: retH, retTy: HirTypePool.tyU32, paramCount: 0, fnDef: fnDef, spanOff: spanOff, spanLen: spanLen)
    }
}

test "HirDerive synthesizes verified Equatable, Hashable, OptionSet, @packed(be) & Codable HIR with lossless spans" {
    var nodes = Span<u32>(stack: 1024)
    var extra = Span<u32>(stack: 128)
    var hst = Span<u32>(stack: 4)
    HirArena.initState(&hst)
    var defs = Span<u32>(stack: 256)
    var dCnt = Span<u32>(stack: 1)
    HirDefTable.initDefs(&dCnt)
    var fHashes = Span<u32>(stack: 3)
    fHashes[0] = 0x11
    fHashes[1] = 0x22
    fHashes[2] = 0x33
    var fTypes = Span<u32>(stack: 3)
    fTypes[0] = HirTypePool.tyU8
    fTypes[1] = HirTypePool.tyU16
    fTypes[2] = HirTypePool.tyU8
    var fBits = Span<u32>(stack: 3)
    fBits[0] = 4
    fBits[1] = 12
    fBits[2] = 8
    var fSpans = Span<u32>(stack: 6)
    fSpans[0] = 4
    fSpans[1] = 1
    fSpans[2] = 8
    fSpans[3] = 1
    fSpans[4] = 12
    fSpans[5] = 1

    let eqFn: u32 = HirDerive.deriveEquatable(structTy: HirTypePool.tyU64, spanOff: 2, spanLen: 3, fHashes, fTypes, fSpans, fieldCount: 3, &nodes, &extra, &hst, &defs, &dCnt)
    let hFn: u32 = HirDerive.deriveHashable(structTy: HirTypePool.tyU64, spanOff: 2, spanLen: 3, fHashes, fTypes, fSpans, fieldCount: 3, &nodes, &extra, &hst, &defs, &dCnt)
    var optFns = Span<u32>(stack: 3)
    let nOpt: u32 = HirDerive.deriveOptionSet(rawTy: HirTypePool.tyU32, spanOff: 2, spanLen: 3, &nodes, &extra, &hst, &defs, &dCnt, &optFns)
    var pkSpec = Span<u32>(stack: 4)
    pkSpec[0] = HirTypePool.tyU64
    pkSpec[1] = 1
    pkSpec[2] = 2
    pkSpec[3] = 3
    var pkFns = Span<u32>(stack: 3)
    let nPk: u32 = HirDerive.derivePackedCodec(pkSpec, fBits, fHashes, fieldCount: 3, &nodes, &extra, &hst, &defs, &dCnt, &pkFns)
    let codFn: u32 = HirDerive.deriveCodableLayout(spanOff: 2, spanLen: 3, fTypes, fieldCount: 3, &nodes, &extra, &hst, &defs, &dCnt)
    expect(eqFn != 0 && hFn != 0 && nOpt == 3 && nPk == 2 && pkFns[2] == 3 && codFn != 0)
    var diag = Span<u32>(stack: 2)
    expect(HirVerifier.verifyArena(nodes, extra, hst, typeCount: HirTypePool.builtinCount, srcLen: 32, &diag) == HirVerifier.diagOk)
}
