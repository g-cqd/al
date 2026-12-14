/// Pure-`al` end-to-end integration tests for SH-2: AST -> iterative `SemIR` lowering -> IFC/Ownership -> 4-Tier Verifier!
proven mod bootstrap.semir.lower_tests

use bootstrap.semir.types
use bootstrap.semir.inst
use bootstrap.semir.lower_expr
use bootstrap.semir.lower_ast
use bootstrap.semir.check_ifc
use bootstrap.semir.verify_pass

pub struct SemLowerTestHelpers {
    pub fun pushNode(mut ast: Span<u32>, mut count: Span<u32>, kind: u32, aux: u32, tok: u32, a: u32, b: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && count.count >= 1
    } {
        let id: u32 = count[0]
        if id >= 500_000 { return 0 }
        let base: usize = (id as usize) << 2
        if base + 3 >= ast.count { return 0 }
        ast[base] = (kind & 0xFFFF) | ((aux & 0xFFFF) << 16)
        ast[base + 1] = tok
        ast[base + 2] = a
        ast[base + 3] = b
        count[0] = id + 1
        id
    }
}

test "SH-2 iterative AST -> SemIR lowerer builds typed SSA, LIFO defer exit edges, and passes IFC + 4-tier verify" {
    // Construct a flat SoA AST representing:
    // {
    //   let a = 10
    //   let b = 20
    //   defer { /* block 77 */ }
    //   return a + b
    // }
    var ast: Span<u32> = StackBuf.alloc_u32(128)
    var astCnt: Span<u32> = StackBuf.alloc_u32(1)
    astCnt[0] = 1
    var extra: Span<u32> = StackBuf.alloc_u32(32)

    let c10: u32 = SemLowerTestHelpers.pushNode(mut ast, mut astCnt, kind: SemLowerKind.intLit(), aux: 0, tok: 10, a: 0, b: 0)
    let c20: u32 = SemLowerTestHelpers.pushNode(mut ast, mut astCnt, kind: SemLowerKind.intLit(), aux: 0, tok: 20, a: 0, b: 0)
    let letA: u32 = SemLowerTestHelpers.pushNode(mut ast, mut astCnt, kind: SemLowerKind.letStmt(), aux: 0, tok: 100, a: 0, b: c10)
    let letB: u32 = SemLowerTestHelpers.pushNode(mut ast, mut astCnt, kind: SemLowerKind.letStmt(), aux: 0, tok: 101, a: 0, b: c20)
    let defS: u32 = SemLowerTestHelpers.pushNode(mut ast, mut astCnt, kind: SemLowerKind.deferStmt(), aux: 0, tok: 0, a: 77, b: 0)
    let refA: u32 = SemLowerTestHelpers.pushNode(mut ast, mut astCnt, kind: SemLowerKind.ident(), aux: 0, tok: 100, a: 0, b: 0)
    let refB: u32 = SemLowerTestHelpers.pushNode(mut ast, mut astCnt, kind: SemLowerKind.ident(), aux: 0, tok: 101, a: 0, b: 0)
    let sumExpr: u32 = SemLowerTestHelpers.pushNode(mut ast, mut astCnt, kind: SemLowerKind.binary(), aux: 52, tok: 0, a: refA, b: refB)
    let retS: u32 = SemLowerTestHelpers.pushNode(mut ast, mut astCnt, kind: SemLowerKind.returnStmt(), aux: 0, tok: 0, a: sumExpr, b: 0)

    extra[0] = letA
    extra[1] = letB
    extra[2] = defS
    extra[3] = retS
    let blk: u32 = SemLowerTestHelpers.pushNode(mut ast, mut astCnt, kind: SemLowerKind.block(), aux: 4, tok: 0, a: 0, b: 4)

    var locals: Span<u32> = StackBuf.alloc_u32(64)
    var localCnt: Span<u32> = StackBuf.alloc_u32(1)
    var blocks: Span<u64> = StackBuf.alloc_u64(8)
    var words: Span<u64> = StackBuf.alloc_u64(128)
    var instCnt: Span<u32> = StackBuf.alloc_u32(1)

    let lastID: u32 = SemAstLower.lowerBlock(
        ast, extra, blockNode: blk, mut locals, mut localCnt, mut blocks, blockID: 0, mut words, mut instCnt
    )
    // Expect 5 SemIR instructions: [0]=const 10, [1]=const 20, [2]=addChecked(0,1), [3]=deferEdge(77), [4]=ret(2)
    let total: u32 = instCnt[0]
    let opAdd: u8 = SemInstBuf.unpackOp(SemInstBuf.readWord0(words, id: 2))
    let opDef: u8 = SemInstBuf.unpackOp(SemInstBuf.readWord0(words, id: 3))
    let defArg: u32 = SemInstBuf.unpackArg0(SemInstBuf.readWord1(words, id: 3))
    let opRet: u8 = SemInstBuf.unpackOp(SemInstBuf.readWord0(words, id: 4))

    var diagCodes: Span<u32> = StackBuf.alloc_u32(16)
    var diagInsts: Span<u32> = StackBuf.alloc_u32(16)
    let ifcErrs: usize = SemIfcCheck.checkBuffer(
        words, instCount: total as usize, fnRetQual: 0, mut diagCodes, mut diagInsts
    )
    var absBuf: Span<u64> = StackBuf.alloc_u64(128)
    var penLt: Span<u64> = StackBuf.alloc_u64(64)
    var penLe: Span<u64> = StackBuf.alloc_u64(64)
    let promoted: usize = SemVerifyPass.runPass(
        mut words, instCount: total as usize, mut absBuf, mut penLt, mut penLe
    )
    let addFlags: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: 2))
    let overflowProved: bool = (addFlags & SemOp.flagOverflowProven()) != 0

    total == 5 && lastID == 4 && opAdd == SemOp.opAddChecked() && opDef == SemOp.opDeferEdge()
        && defArg == 77 && opRet == SemOp.opRet() && ifcErrs == 0 && promoted >= 1 && overflowProved
}
