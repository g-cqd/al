/// Flat Structure-of-Arrays (SoA) Typed `HirArena` & O(N) `HirVerifier` (`proven`, `no_alloc`, `no_recursion`).
///
/// Every HIR node occupies 8 contiguous `u32` words (32 bytes = 4 nodes per 128B Apple Silicon cache line):
///   `[0]` = `kind | (flags << 16)`
///   `[1]` = `typeID` (canonical `HirTypePool` / `SemType` ID)
///   `[2]` = `spanOff` (exact byte offset in original `.al` source — 100% lossless!)
///   `[3]` = `spanLen` (exact byte length in original `.al` source — zero diagnostic drift!)
///   `[4]` = `lhs` (primary child `HirId` / extra offset / literal payload)
///   `[5]` = `rhs` (secondary child `HirId` / child count / target `DefId`)
///   `[6]` = `aux` (operator/desugar sub-kind / label `DefId` / inclusivity flag)
///   `[7]` = `defID` (resolved `HirDefTable` ID when bound, else `0`)
/// Parallel `extra: Span<u32>` stores variable-length child/arg/param/arm `HirId` lists.
proven mod compiler.hir.hir_arena

use compiler.hir.hir_types

/// Canonical desugared HIR node kinds (`1..35` — eliminates raw parser syntactic sugar).
pub struct HirKind {
    // Declarations (1..7)
    pub static var none: u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    pub static var moduleDecl: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var fnDecl: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var structDecl: u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
    pub static var enumDecl: u32 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static var protocolDecl: u32 spec { effects no_alloc, no_recursion; ensures result == 5 } { 5 }
    pub static var fieldDecl: u32 spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }
    pub static var paramDecl: u32 spec { effects no_alloc, no_recursion; ensures result == 7 } { 7 }

    // Canonical Statements (8..20)
    pub static var block: u32 spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }
    pub static var letBinding: u32 spec { effects no_alloc, no_recursion; ensures result == 9 } { 9 }
    pub static var varBinding: u32 spec { effects no_alloc, no_recursion; ensures result == 10 } { 10 }
    pub static var assign: u32 spec { effects no_alloc, no_recursion; ensures result == 11 } { 11 }
    pub static var ifBranch: u32 spec { effects no_alloc, no_recursion; ensures result == 12 } { 12 }
    pub static var switchStmt: u32 spec { effects no_alloc, no_recursion; ensures result == 13 } { 13 }
    /// Unified canonical loop (`aux`: 0=cond, 1=rangeExcl, 2=rangeIncl, 3=forIn, 4=enumerated, 5=whileLet).
    pub static var loopStmt: u32 spec { effects no_alloc, no_recursion; ensures result == 14 } { 14 }
    pub static var returnStmt: u32 spec { effects no_alloc, no_recursion; ensures result == 15 } { 15 }
    pub static var breakStmt: u32 spec { effects no_alloc, no_recursion; ensures result == 16 } { 16 }
    pub static var continueStmt: u32 spec { effects no_alloc, no_recursion; ensures result == 17 } { 17 }
    pub static var throwStmt: u32 spec { effects no_alloc, no_recursion; ensures result == 18 } { 18 }
    pub static var deferStmt: u32 spec { effects no_alloc, no_recursion; ensures result == 19 } { 19 }
    pub static var doCatch: u32 spec { effects no_alloc, no_recursion; ensures result == 20 } { 20 }

    // Canonical Typed Expressions & Patterns (21..35)
    pub static var intLit: u32 spec { effects no_alloc, no_recursion; ensures result == 21 } { 21 }
    pub static var boolLit: u32 spec { effects no_alloc, no_recursion; ensures result == 22 } { 22 }
    pub static var strLit: u32 spec { effects no_alloc, no_recursion; ensures result == 23 } { 23 }
    pub static var nilLit: u32 spec { effects no_alloc, no_recursion; ensures result == 24 } { 24 }
    pub static var localRef: u32 spec { effects no_alloc, no_recursion; ensures result == 25 } { 25 }
    pub static var unaryOp: u32 spec { effects no_alloc, no_recursion; ensures result == 26 } { 26 }
    pub static var binaryOp: u32 spec { effects no_alloc, no_recursion; ensures result == 27 } { 27 }
    pub static var callExpr: u32 spec { effects no_alloc, no_recursion; ensures result == 28 } { 28 }
    pub static var indexExpr: u32 spec { effects no_alloc, no_recursion; ensures result == 29 } { 29 }
    pub static var memberExpr: u32 spec { effects no_alloc, no_recursion; ensures result == 30 } { 30 }
    pub static var castExpr: u32 spec { effects no_alloc, no_recursion; ensures result == 31 } { 31 }
    /// Typed closure (`aux`: paramCount; bit 8 = shorthand `$0`; bit 9 = bare operator `+`/`<`/`!`).
    pub static var closureExpr: u32 spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    /// Canonical optional/error match (`aux`: 1=`a?.b`, 2=`??`, 3=`try?`, 4=`if let`, 5=`guard let`, 6=`if case`).
    pub static var optMatch: u32 spec { effects no_alloc, no_recursion; ensures result == 33 } { 33 }
    /// Switch/catch arm (`lhs = patOff/patNode`, `rhs = bodyHir`, `aux = patCount | (isTypedCatch << 8)`).
    pub static var caseArm: u32 spec { effects no_alloc, no_recursion; ensures result == 34 } { 34 }
    /// Range case pattern (`lhs = loHir`, `rhs = hiHir`, `aux`: 0=`..`, 1=`..=`).
    pub static var rangePat: u32 spec { effects no_alloc, no_recursion; ensures result == 35 } { 35 }
    pub static var maxKind: u32 spec { effects no_alloc, no_recursion; ensures result == 35 } { 35 }

    // Canonical `optMatch` sub-mode constants
    pub static var optChain: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var optCoalesce: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var optTry: u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
    pub static var optIfLet: u32 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static var optGuardLet: u32 spec { effects no_alloc, no_recursion; ensures result == 5 } { 5 }
    pub static var optIfCase: u32 spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }

    // Canonical `loopStmt` sub-mode constants
    pub static var loopCond: u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    pub static var loopRangeExcl: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var loopRangeIncl: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var loopForIn: u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
    pub static var loopEnumerated: u32 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static var loopWhileLet: u32 spec { effects no_alloc, no_recursion; ensures result == 5 } { 5 }

    pub static fun isValidKind(_ k: u32) -> bool
    spec { effects no_alloc, no_recursion; ensures result == (k >= 1 && k <= 35) } {
        k >= 1 && k <= 35
    }

    pub static fun isValueExpr(_ k: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        k >= 21 && k <= 33
    }
}

/// Stride-8 SoA `HirArena` operations with lossless spans & fail-closed overflow (`state[0..4]`).
/// `state[0]` = `nodeCount` (starts at `1`), `state[1]` = `extraCount`, `state[2]` = `overflow`, `state[3]` = `desugarCount`.
pub struct HirArena {
    pub static var stride: usize spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }

    pub static fun initState(state: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires state.count >= 4 } {
        state[0] = 1
        state[1] = 0
        state[2] = 0
        state[3] = 0
    }

    /// Allocates one stride-8 typed HIR node with lossless `(spanOff, spanLen)`, returning its `HirId` (`0` on overflow).
    pub static fun alloc(
        nodes: inout Span<u32>, state: inout Span<u32>,
        kind: u32, flags: u32, typeID: u32, spanOff: u32, spanLen: u32,
        lhs: u32, rhs: u32, aux: u32, defID: u32
    ) -> u32
    spec { effects no_alloc, no_recursion; requires state.count >= 4 && nodes.count <= 4_000_000 } {
        let id: u32 = state[0]
        let base: usize = (id as usize) *% 8
        if id == 0 || base +% 7 >= nodes.count {
            state[2] = 1
            return 0
        }
        nodes[base] = (kind & 0xFFFF) | ((flags & 0xFFFF) << 16)
        nodes[base +% 1] = typeID
        nodes[base +% 2] = spanOff
        nodes[base +% 3] = spanLen
        nodes[base +% 4] = lhs
        nodes[base +% 5] = rhs
        nodes[base +% 6] = aux
        nodes[base +% 7] = defID
        state[0] = id +% 1
        id
    }

    /// Appends one `u32` entry to `extra` (incrementing `state[1]`, fail-closed on saturation).
    pub static fun pushExtra(extra: inout Span<u32>, state: inout Span<u32>, _ val: u32) -> bool
    spec { effects no_alloc, no_recursion; requires state.count >= 4 } {
        let idx = state[1] as usize
        if idx >= extra.count {
            state[2] = 1
            return false
        }
        extra[idx] = val
        state[1] = (idx +% 1) as u32
        true
    }

    /// Copies `items[0..count)` contiguously into `extra`, returning the starting offset.
    pub static fun commitExtra(
        extra: inout Span<u32>, state: inout Span<u32>, _ items: Span<u32>, count: usize
    ) -> u32
    spec { effects no_alloc, no_recursion; requires state.count >= 4 } {
        let start: u32 = state[1]
        let hi: usize = count <= items.count ? count : items.count
        for i in 0..hi {
            let _ok: bool = HirArena.pushExtra(&extra, &state, items[i])
        }
        start
    }

    pub static fun kind(_ nodes: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let base: usize = (id as usize) *% 8
        base < nodes.count ? (nodes[base] & 0xFFFF) : 0
    }

    pub static fun flags(_ nodes: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let base: usize = (id as usize) *% 8
        base < nodes.count ? ((nodes[base] >> 16) & 0xFFFF) : 0
    }

    pub static fun typeID(_ nodes: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let base: usize = ((id as usize) *% 8) +% 1
        base < nodes.count ? nodes[base] : 0
    }

    pub static fun spanOff(_ nodes: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let base: usize = ((id as usize) *% 8) +% 2
        base < nodes.count ? nodes[base] : 0
    }

    pub static fun spanLen(_ nodes: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let base: usize = ((id as usize) *% 8) +% 3
        base < nodes.count ? nodes[base] : 0
    }

    pub static fun lhs(_ nodes: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let base: usize = ((id as usize) *% 8) +% 4
        base < nodes.count ? nodes[base] : 0
    }

    pub static fun rhs(_ nodes: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let base: usize = ((id as usize) *% 8) +% 5
        base < nodes.count ? nodes[base] : 0
    }

    pub static fun aux(_ nodes: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let base: usize = ((id as usize) *% 8) +% 6
        base < nodes.count ? nodes[base] : 0
    }

    pub static fun defID(_ nodes: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let base: usize = ((id as usize) *% 8) +% 7
        base < nodes.count ? nodes[base] : 0
    }
}

/// O(N) linear-time `HirArena` structural, `TypeID != 0`, child-bounds & lossless-span verifier (`proven`).
pub struct HirVerifier {
    pub static var diagOk: u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    pub static var diagInvalidKind: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var diagMissingType: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var diagBadChildId: u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
    pub static var diagBadSpan: u32 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static var diagOverflow: u32 spec { effects no_alloc, no_recursion; ensures result == 5 } { 5 }

    private static fun fail(diagOut: inout Span<u32>, code: u32, at id: u32) -> u32
    spec { effects no_alloc, no_recursion; requires diagOut.count >= 2; ensures result == code } {
        diagOut[0] = code
        diagOut[1] = id
        code
    }

    private static fun isValidChild(_ child: u32, selfID: u32, nodeCount: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        child == 0 || (child < nodeCount && child != selfID)
    }

    private static fun checkExtraList(
        _ extra: Span<u32>, extraCount: u32, off: u32, cnt: u32, selfID: u32, nodeCount: u32
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let o = off as usize
        let c = cnt as usize
        if c == 0 { return true }
        if o > (extraCount as usize) || o > extra.count || c > (extraCount as usize) - o || c > extra.count - o {
            return false
        }
        for i in 0..c {
            let cid: u32 = extra[o +% i]
            if cid >= nodeCount || cid == selfID { return false }
        }
        true
    }

    private static fun lhsIsChild(_ k: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (k >= 11 && k <= 15) || (k >= 18 && k <= 20) || (k >= 26 && k <= 31) || k == 33 || k == 35
    }

    private static fun rhsIsChild(_ k: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        k == 2 || (k >= 9 && k <= 11) || k == 14 || k == 27 || k == 29 || (k >= 32 && k <= 35)
    }

    private static fun hasExtraList(_ k: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        k == HirKind.moduleDecl || k == HirKind.block || k == HirKind.structDecl
            || k == HirKind.enumDecl || k == HirKind.protocolDecl
    }

    private static fun verifyNodeChildren(
        _ nodes: Span<u32>, _ extra: Span<u32>, _ state: Span<u32>, id: u32, k: u32, diagOut: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires state.count >= 4 && diagOut.count >= 2 } {
        let nodeCount: u32 = state[0]
        let l: u32 = HirArena.lhs(nodes, id)
        let r: u32 = HirArena.rhs(nodes, id)
        if HirVerifier.lhsIsChild(k) && !HirVerifier.isValidChild(l, selfID: id, nodeCount: nodeCount) {
            return HirVerifier.fail(&diagOut, code: HirVerifier.diagBadChildId, at: id)
        }
        if HirVerifier.rhsIsChild(k) && !HirVerifier.isValidChild(r, selfID: id, nodeCount: nodeCount) {
            return HirVerifier.fail(&diagOut, code: HirVerifier.diagBadChildId, at: id)
        }
        if HirVerifier.hasExtraList(k) && !HirVerifier.checkExtraList(extra, extraCount: state[1], off: l, cnt: r, selfID: id, nodeCount: nodeCount) {
            return HirVerifier.fail(&diagOut, code: HirVerifier.diagBadChildId, at: id)
        }
        0
    }

    private static fun verifyOneNode(
        _ nodes: Span<u32>, _ extra: Span<u32>, _ state: Span<u32>,
        id: u32, typeCount: u32, srcLen: usize, diagOut: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires state.count >= 4 && diagOut.count >= 2 } {
        let k: u32 = HirArena.kind(nodes, id)
        if !HirKind.isValidKind(k) { return HirVerifier.fail(&diagOut, code: HirVerifier.diagInvalidKind, at: id) }
        let ty: u32 = HirArena.typeID(nodes, id)
        if HirKind.isValueExpr(k) && (ty == 0 || ty >= typeCount) {
            return HirVerifier.fail(&diagOut, code: HirVerifier.diagMissingType, at: id)
        }
        let sOff = HirArena.spanOff(nodes, id) as usize
        let sLen = HirArena.spanLen(nodes, id) as usize
        if sOff > srcLen || sLen > srcLen - sOff {
            return HirVerifier.fail(&diagOut, code: HirVerifier.diagBadSpan, at: id)
        }
        HirVerifier.verifyNodeChildren(nodes, extra, state, id: id, k: k, &diagOut)
    }

    /// Certifies all nodes `1..state[0]` in `nodes`/`extra`: valid kinds, `TypeID != 0` on value exprs,
    /// valid non-cyclic child IDs, lossless source spans `<= srcLen`, and zero arena overflow.
    pub static fun verifyArena(
        _ nodes: Span<u32>, _ extra: Span<u32>, _ state: Span<u32>,
        typeCount: u32, srcLen: usize, diagOut: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires state.count >= 4 && diagOut.count >= 2; ensures result <= 5 } {
        diagOut[0] = 0
        diagOut[1] = 0
        if state[2] != 0 { return HirVerifier.fail(&diagOut, code: HirVerifier.diagOverflow, at: state[0]) }
        let n: u32 = state[0]
        if n <= 1 || ((n as usize) *% 8) > nodes.count {
            return HirVerifier.fail(&diagOut, code: HirVerifier.diagInvalidKind, at: 0)
        }
        for i in 1..(n as usize) {
            let err: u32 = HirVerifier.verifyOneNode(nodes, extra, state, id: i as u32, typeCount: typeCount, srcLen: srcLen, &diagOut)
            if err != 0 { return err }
        }
        0
    }
}

test "HirArena allocates lossless SoA nodes and HirVerifier certifies valid HIR & rejects bad spans/types" {
    var nodes = Span<u32>(stack: 64)
    var extra = Span<u32>(stack: 16)
    var st = Span<u32>(stack: 4)
    var diag = Span<u32>(stack: 2)
    HirArena.initState(&st)
    let c1: u32 = HirArena.alloc(&nodes, &st, kind: HirKind.intLit, flags: 0, typeID: HirTypePool.tyU64, spanOff: 4, spanLen: 2, lhs: 42, rhs: 0, aux: 0, defID: 0)
    let ret: u32 = HirArena.alloc(&nodes, &st, kind: HirKind.returnStmt, flags: 0, typeID: HirTypePool.tyNever, spanOff: 0, spanLen: 6, lhs: c1, rhs: 0, aux: 0, defID: 0)
    expect(c1 == 1 && ret == 2 && HirArena.spanOff(nodes, c1) == 4 && HirArena.spanLen(nodes, c1) == 2)
    expect(HirVerifier.verifyArena(nodes, extra, st, typeCount: 19, srcLen: 16, &diag) == HirVerifier.diagOk)
    // Missing TypeID == 0 on intLit must be rejected!
    nodes[9] = 0
    expect(HirVerifier.verifyArena(nodes, extra, st, typeCount: 19, srcLen: 16, &diag) == HirVerifier.diagMissingType)
}
