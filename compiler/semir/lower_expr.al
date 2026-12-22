/// Pure-`al` AST -> Canonical 16-Byte Typed SSA `SemIR` Expression Lowerer (`proven`, SH-2).
///
/// Iterative (ZERO recursion) post-order expression lowering over flat `Span<u32>` `AstArena` into
/// `SemInstBuf` (`bootstrap.semir.inst`), preserving exact 4-bit safety qualifier propagation.
proven mod compiler.semir.lower_expr

use compiler.semir.inst
use compiler.semir.types

/// Canonical AST node kind codes matching `bootstrap.ast.arena.AstKind` for zero-dependency proven lowering.
pub struct SemLowerKind {
    pub static fun block() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 10
    } { 10 }
    pub static fun letStmt() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 11
    } { 11 }
    pub static fun varStmt() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 12
    } { 12 }
    pub static fun assignStmt() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 13
    } { 13 }
    pub static fun returnStmt() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 19
    } { 19 }
    pub static fun exprStmt() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 22
    } { 22 }
    pub static fun deferStmt() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 23
    } { 23 }
    pub static fun throwStmt() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 24
    } { 24 }

    pub static fun intLit() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 30
    } { 30 }
    pub static fun boolLit() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 31
    } { 31 }
    pub static fun ident() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 34
    } { 34 }
    pub static fun binary() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 36
    } { 36 }
    pub static fun call() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 38
    } { 38 }
    pub static fun index() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 39
    } { 39 }
    pub static fun member() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 40
    } { 40 }
}

/// Formally proven AST readers, local symbol table, and iterative expression lowerer.
pub struct SemExprLower {
    pub static fun readKind(_ ast: Span<u32>, _ id: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000
    } {
        if id >= 500_000 {
            return 0
        }
        let base: usize = (id as usize) << 2
        base < ast.count ? (ast[base] & 0xFFFF) : 0
    }

    pub static fun readAux(_ ast: Span<u32>, _ id: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000
    } {
        if id >= 500_000 {
            return 0
        }
        let base: usize = (id as usize) << 2
        base < ast.count ? ((ast[base] >> 16) & 0xFFFF) : 0
    }

    pub static fun readTok(_ ast: Span<u32>, _ id: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000
    } {
        if id >= 500_000 {
            return 0
        }
        let idx: usize = ((id as usize) << 2) + 1
        idx < ast.count ? ast[idx] : 0
    }

    pub static fun readA(_ ast: Span<u32>, _ id: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000
    } {
        if id >= 500_000 {
            return 0
        }
        let idx: usize = ((id as usize) << 2) + 2
        idx < ast.count ? ast[idx] : 0
    }

    pub static fun readB(_ ast: Span<u32>, _ id: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000
    } {
        if id >= 500_000 {
            return 0
        }
        let idx: usize = ((id as usize) << 2) + 3
        idx < ast.count ? ast[idx] : 0
    }

    /// Maps an AST binary operator token code to its canonical `SemOp` arithmetic opcode.
    /// Returns `0` (`opInvalid`) for unsupported operators — NEVER silently miscompiles `/`, `==`, `^`, etc. into `opAddWrap`!
    pub static fun mapBinaryOp(_ astOp: u32) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures astOp == 52 ==> result == 3
        ensures astOp == 53 ==> result == 5
        ensures astOp == 54 ==> result == 6
        ensures astOp == 57 ==> result == 4
        ensures (astOp != 52 && astOp != 53 && astOp != 54 && astOp != 57) ==> result == 0
    } {
        switch astOp {
            case 52 { SemOp.opAddChecked() }
            case 53 { SemOp.opSubChecked() }
            case 54 { SemOp.opMulChecked() }
            case 57 { SemOp.opAddWrap() }
            default { 0 }
        }
    }

    /// Looks up a local binding's SSA `ValueID` in `locals` (`stride 2: [tokKey, ssaValID]`).
    pub static fun lookupLocal(_ locals: Span<u32>, localCount: usize, key: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires locals.count <= 2_000_000 && localCount <= 256
    } {
        var found: u32 = 0xFFFF_FFFF
        for i in 0..localCount {
            let slot: usize = localCount - 1 - i
            let base: usize = slot << 1
            if base + 1 < locals.count && locals[base] == key && found == 0xFFFF_FFFF {
                found = locals[base + 1]
            }
        }
        found
    }

    /// Records a local binding `(key -> ssaValID)` in `locals` (updating `localCountOut[0]`).
    pub static fun bindLocal(locals: inout Span<u32>, localCountOut: inout Span<u32>, key: u32, ssaID: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires locals.count <= 2_000_000 && localCountOut.count >= 1
    } {
        let idx = localCountOut[0] as usize
        if idx >= 256 {
            return false
        }
        let base: usize = idx << 1
        if base + 1 >= locals.count {
            return false
        }
        locals[base] = key
        locals[base + 1] = ssaID
        localCountOut[0] = (idx + 1) as u32
        true
    }

    private static fun emitLeafNode(
        _ ast: Span<u32>,
        nodeID: u32,
        kind: u32,
        _ locals: Span<u32>,
        localCount: usize,
        words: inout Span<u64>,
        instCount: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && locals.count <= 2_000_000
        requires words.count <= 2_000_000 && instCount.count >= 1 && localCount <= 256
    } {
        if kind == SemLowerKind.intLit() {
            let tok: u32 = SemExprLower.readTok(ast, nodeID)
            return SemInstBuf.append(
                &words, &instCount, op: SemOp.opConst(), qualifiers: 0, flags: 0,
                typeID: SemType.typeU64(), arg0: tok, arg1: 0
            )
        }
        if kind == SemLowerKind.boolLit() {
            let bval: u32 = SemExprLower.readAux(ast, nodeID)
            return SemInstBuf.append(
                &words, &instCount, op: SemOp.opConst(), qualifiers: 0, flags: 0,
                typeID: SemType.typeBool(), arg0: bval, arg1: 0
            )
        }
        if kind == SemLowerKind.ident() {
            let key: u32 = SemExprLower.readTok(ast, nodeID)
            let found: u32 = SemExprLower.lookupLocal(locals, localCount: localCount, key: key)
            if found != 0xFFFF_FFFF {
                return found
            }
            return SemInstBuf.append(
                &words, &instCount, op: SemOp.opParam(), qualifiers: 0, flags: 0,
                typeID: SemType.typeU64(), arg0: key, arg1: 0
            )
        }
        0xFFFF_FFFF
    }

    private static fun emitCompositeNode(
        _ ast: Span<u32>,
        nodeID: u32,
        kind: u32,
        lhsVal: u32,
        rhsVal: u32,
        words: inout Span<u64>,
        instCount: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && words.count <= 2_000_000 && instCount.count >= 1
    } {
        let w0L: u64 = SemInstBuf.readWord0(words, id: lhsVal)
        let w0R: u64 = SemInstBuf.readWord0(words, id: rhsVal)
        let qL: u8 = SemInstBuf.unpackQualifiers(w0L)
        let qR: u8 = SemInstBuf.unpackQualifiers(w0R)
        let joinedQ: u8 = SemType.joinQualifiers(qL, qR)
        if kind == SemLowerKind.binary() {
            let op: u8 = SemExprLower.mapBinaryOp(SemExprLower.readAux(ast, nodeID))
            if op == 0 {
                return 0xFFFF_FFFF
            }
            return SemInstBuf.append(
                &words, &instCount, op: op, qualifiers: joinedQ, flags: 0,
                typeID: SemInstBuf.unpackTypeID(w0L), arg0: lhsVal, arg1: rhsVal
            )
        }
        if kind == SemLowerKind.index() {
            return SemInstBuf.append(
                &words, &instCount, op: SemOp.opLoadSpan(), qualifiers: joinedQ, flags: 0,
                typeID: SemType.typeU64(), arg0: lhsVal, arg1: rhsVal
            )
        }
        if kind == SemLowerKind.member() {
            return SemInstBuf.append(
                &words, &instCount, op: SemOp.opLoadField(), qualifiers: qL, flags: 0,
                typeID: SemType.typeU64(), arg0: lhsVal, arg1: SemExprLower.readTok(ast, nodeID)
            )
        }
        if kind == SemLowerKind.call() {
            // Propagate callee/argument qualifiers onto opCall so IFC never loses taint across calls.
            return SemInstBuf.append(
                &words, &instCount, op: SemOp.opCall(), qualifiers: joinedQ, flags: 0,
                typeID: SemType.typeU64(), arg0: lhsVal, arg1: SemExprLower.readAux(ast, nodeID)
            )
        }
        0xFFFF_FFFF
    }

    private static fun isBinaryKind(_ kind: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (kind == 36 || kind == 39)
    } {
        kind == 36 || kind == 39
    }

    private static fun isUnaryChildKind(_ kind: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (kind == 40 || kind == 38)
    } {
        kind == 40 || kind == 38
    }

    private static fun emitReducedNode(
        _ ast: Span<u32>,
        nid: u32,
        kind: u32,
        isBin: bool,
        isUn: bool,
        _ valStack: Span<u32>,
        vspBox: inout Span<u64>,
        _ locals: Span<u32>,
        localCount: usize,
        words: inout Span<u64>,
        instCount: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && locals.count <= 2_000_000
        requires words.count <= 2_000_000 && instCount.count >= 1
        requires valStack.count >= 64 && vspBox.count >= 1 && localCount <= 256
    } {
        let vsp = vspBox[0] as usize
        var lhsV: u32 = 0
        var rhsV: u32 = 0
        if isBin && vsp >= 2 && vsp <= 64 {
            rhsV = valStack[vsp - 1]
            lhsV = valStack[vsp - 2]
            vspBox[0] = (vsp - 2) as u64
        } else if isUn && vsp >= 1 && vsp <= 64 {
            lhsV = valStack[vsp - 1]
            vspBox[0] = (vsp - 1) as u64
        }
        if isBin || isUn {
            return SemExprLower.emitCompositeNode(ast, nodeID: nid, kind: kind, lhsVal: lhsV, rhsVal: rhsV, &words, &instCount)
        }
        SemExprLower.emitLeafNode(ast, nodeID: nid, kind: kind, locals, localCount: localCount, &words, &instCount)
    }

    private static fun pushChildFrame(
        nodeStack: inout Span<u32>,
        stateStack: inout Span<u32>,
        sp: usize,
        child: u32
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nodeStack.count >= 64 && stateStack.count >= 64 && sp <= 64
        ensures result <= 64
    } {
        if sp < 64 {
            nodeStack[sp] = child
            stateStack[sp] = 0
            return sp + 1
        }
        sp
    }

    private static fun stepLowerFrame(
        _ ast: Span<u32>,
        _ locals: Span<u32>,
        localCount: usize,
        nodeStack: inout Span<u32>,
        stateStack: inout Span<u32>,
        valStack: inout Span<u32>,
        spBox: inout Span<u64>,
        vspBox: inout Span<u64>,
        words: inout Span<u64>,
        instCount: inout Span<u32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && locals.count <= 2_000_000 && localCount <= 256
        requires nodeStack.count >= 64 && stateStack.count >= 64 && valStack.count >= 64
        requires spBox.count >= 1 && vspBox.count >= 1 && words.count <= 2_000_000 && instCount.count >= 1
    } {
        let sp = spBox[0] as usize
        if sp == 0 || sp > 64 {
            return false
        }
        let top: usize = sp - 1
        let nid: u32 = nodeStack[top]
        let st: u32 = stateStack[top]
        let kind: u32 = SemExprLower.readKind(ast, nid)
        let isBin: bool = SemExprLower.isBinaryKind(kind)
        let isUn: bool = SemExprLower.isUnaryChildKind(kind)
        if st == 0 && (isBin || isUn) {
            stateStack[top] = isBin ? 1 : 2
            let nextSp: usize = SemExprLower.pushChildFrame(&nodeStack, &stateStack, sp: sp, child: SemExprLower.readA(ast, nid))
            spBox[0] = nextSp as u64
            return nextSp > sp
        }
        if st == 1 && isBin {
            stateStack[top] = 2
            let nextSp: usize = SemExprLower.pushChildFrame(&nodeStack, &stateStack, sp: sp, child: SemExprLower.readB(ast, nid))
            spBox[0] = nextSp as u64
            return nextSp > sp
        }
        spBox[0] = top as u64
        let outID: u32 = SemExprLower.emitReducedNode(
            ast, nid: nid, kind: kind, isBin: isBin, isUn: isUn,
            valStack, &vspBox, locals, localCount: localCount, &words, &instCount
        )
        let curVsp = vspBox[0] as usize
        if outID == 0xFFFF_FFFF || curVsp >= 64 {
            return false
        }
        valStack[curVsp] = outID
        vspBox[0] = (curVsp + 1) as u64
        true
    }

    /// **Iterative (ZERO recursion)** post-order expression lowerer from `AstArena` -> `SemInstBuf`.
    pub static fun lowerIterative(
        _ ast: Span<u32>,
        rootNode: u32,
        _ locals: Span<u32>,
        localCount: usize,
        words: inout Span<u64>,
        instCount: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && locals.count <= 2_000_000
        requires words.count <= 2_000_000 && instCount.count >= 1 && localCount <= 256
    } {
        var nodeStack = Span<u32>(stack: 64)
        var stateStack = Span<u32>(stack: 64)
        var valStack = Span<u32>(stack: 64)
        var spBox = Span<u64>(stack: 1)
        var vspBox = Span<u64>(stack: 1)
        spBox[0] = 1
        vspBox[0] = 0
        nodeStack[0] = rootNode
        stateStack[0] = 0

        for spBox[0] > 0 limit 256 {
            if !SemExprLower.stepLowerFrame(
                ast, locals, localCount: localCount, &nodeStack, &stateStack,
                &valStack, &spBox, &vspBox, &words, &instCount
            ) { return 0xFFFF_FFFF }
        }
        if spBox[0] != 0 {
            return 0xFFFF_FFFF
        }
        vspBox[0] == 1 ? valStack[0] : 0xFFFF_FFFF
    }
}

test "SemLowerKind constants, op mapping & local binding/lookup work cleanly" {
    expect(SemLowerKind.block() != SemLowerKind.letStmt() && SemLowerKind.letStmt() != SemLowerKind.varStmt())
    expect(SemLowerKind.assignStmt() != SemLowerKind.returnStmt() && SemLowerKind.exprStmt() != SemLowerKind.deferStmt())
    expect(SemExprLower.mapBinaryOp(52) == 3 && SemExprLower.mapBinaryOp(53) == 5 && SemExprLower.mapBinaryOp(54) == 6 && SemExprLower.mapBinaryOp(57) == 4 && SemExprLower.mapBinaryOp(99) == 0)
    var locs = Span<u32>(stack: 16)
    var lc = Span<u32>(stack: 2)
    lc[0] = 0
    expect(SemExprLower.bindLocal(&locs, &lc, key: 7, ssaID: 99))
    expect(SemExprLower.lookupLocal(locs, localCount: lc[0] as usize, key: 7) == 99)
}
