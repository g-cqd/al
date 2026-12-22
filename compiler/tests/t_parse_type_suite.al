/// Dedicated `AstTypeParser` Pratt Operator Precedence Suite (`==>` < `||` < `&&` < `??` < cmp < bitwise < shifts < add < mul) (`proven`).
proven mod compiler.tests.t_parse_type_suite

use compiler.ast.parse_type

test "AstTypeParser.binaryPrec strictly orders ==> < || < && < ?? < cmp < bitwise < shifts < add < mul" {
    let pImp: u32 = AstTypeParser.binaryPrec(74)
    let pOr: u32 = AstTypeParser.binaryPrec(68)
    let pAnd: u32 = AstTypeParser.binaryPrec(66)
    let pCoal: u32 = AstTypeParser.binaryPrec(78)
    let pCmp: u32 = AstTypeParser.binaryPrec(48)
    let pBit: u32 = AstTypeParser.binaryPrec(67)
    let pShl: u32 = AstTypeParser.binaryPrec(90)
    let pAdd: u32 = AstTypeParser.binaryPrec(52)
    let pMul: u32 = AstTypeParser.binaryPrec(54)

    expect(pImp > 0 && pImp < pOr && pOr < pAnd && pAnd < pCoal && pCoal < pCmp)
    expect(pCmp < pBit && pBit < pShl && pShl < pAdd && pAdd < pMul)
    expect(AstTypeParser.binaryPrec(57) == pAdd && AstTypeParser.binaryPrec(59) == pMul)
    expect(AstTypeParser.binaryPrec(0) == 0 && AstTypeParser.binaryPrec(999) == 0)
}
