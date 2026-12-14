import AlCheck
import AlEmitLLVM
import AlParse
import Testing

@Suite("Formally Proven Swift Compiler Contracts (AlParse, AlCheck, AlEmitLLVM)")
struct CompilerContractsTests {
    @Test("AlParseContracts: SourceSpan, LineColumn, binary search midpoint, cursor bounds & Pratt folding")
    func parseContracts() {
        #expect(AlParseContracts.normalizeSpanEnd(start: 10, end: 4) == 10)
        #expect(AlParseContracts.normalizeSpanEnd(start: 4, end: 10) == 10)
        #expect(AlParseContracts.spanByteLength(start: 4, end: 10) == 6)
        #expect(AlParseContracts.spanContains(start: 4, end: 10, offset: 4))
        #expect(!AlParseContracts.spanContains(start: 4, end: 10, offset: 10))
        #expect(!AlParseContracts.spanContains(start: 5, end: 5, offset: 5))
        #expect(AlParseContracts.inclusiveEndByte(start: 4, end: 10) == 9)
        #expect(AlParseContracts.inclusiveEndByte(start: 4, end: 4) == 4)

        #expect(AlParseContracts.clampSliceOffset(-5, byteCount: 16) == 0)
        #expect(AlParseContracts.clampSliceOffset(7, byteCount: 16) == 7)
        #expect(AlParseContracts.clampSliceOffset(99, byteCount: 16) == 16)

        #expect(AlParseContracts.upperMidpoint(lo: 0, hi: 1) == 1)
        #expect(AlParseContracts.upperMidpoint(lo: 10, hi: 20) == 15)
        #expect(AlParseContracts.resolvedLineNumber(lineIndex: 0) == 1)
        #expect(AlParseContracts.resolvedColumnNumber(lineStart: 10, byteOffset: 14) == 5)

        #expect(AlParseContracts.advanceCursor(0, tokenCount: 5) == 1)
        #expect(AlParseContracts.advanceCursor(4, tokenCount: 5) == 4)
        #expect(AlParseContracts.peekCursor(2, offset: 10, tokenCount: 5) == 4)
        #expect(AlParseContracts.decrementDepth(0) == 0)
        #expect(AlParseContracts.decrementDepth(3) == 2)
        #expect(AlParseContracts.stepBraceDepth(current: 64, isOpen: true, isClose: false, maxDepth: 64) == 65)
        #expect(AlParseContracts.stepBraceDepth(current: 0, isOpen: false, isClose: true, maxDepth: 64) == 0)

        #expect(AlParseContracts.shouldFoldBinaryOp(topPrec: 9, nextPrec: 9, minPrec: 1))
        #expect(!AlParseContracts.shouldFoldBinaryOp(topPrec: 6, nextPrec: 9, minPrec: 1))
        #expect(
            AlParseContracts.estimatedSyntaxMemoryBytes(sourceBytes: 100, tokenCount: 10, lineCount: 5, nodeCount: 2)
                == 252
        )
    }

    @Test("AlCheckContracts: IFC security lattice, widening, linear/heap ownership & static effect rules")
    func checkContracts() {
        let pub = AlCheckContracts.encodeSecurityMask(isSecret: false, isUntrusted: false)
        let sec = AlCheckContracts.encodeSecurityMask(isSecret: true, isUntrusted: false)
        let unt = AlCheckContracts.encodeSecurityMask(isSecret: false, isUntrusted: true)
        let both = AlCheckContracts.joinSecurityMask(sec, unt)
        #expect(both == 3)
        #expect(!AlCheckContracts.securityCanFlowTo(source: sec, target: pub))
        #expect(!AlCheckContracts.securityCanFlowTo(source: unt, target: pub))
        #expect(AlCheckContracts.securityCanFlowTo(source: pub, target: both))
        #expect(AlCheckContracts.endorseSecurityMask(both) == sec)

        let secretInt: AlType = .secret(.u64)
        let publicInt: AlType = .u64
        #expect(!secretInt.canFlowSecurity(to: publicInt))
        #expect(publicInt.canFlowSecurity(to: secretInt))

        #expect(AlCheckContracts.canWidenIntegerLosslessly(fromBits: 8, fromSigned: false, toBits: 16, toSigned: true))
        #expect(
            !AlCheckContracts.canWidenIntegerLosslessly(fromBits: 16, fromSigned: false, toBits: 16, toSigned: true)
        )
        #expect(!AlCheckContracts.canWidenIntegerLosslessly(fromBits: 8, fromSigned: true, toBits: 64, toSigned: false))

        #expect(AlCheckContracts.canConsumeLinear(currentlyLive: true, alreadyConsumed: false))
        #expect(!AlCheckContracts.canConsumeLinear(currentlyLive: true, alreadyConsumed: true))
        #expect(
            !AlCheckContracts.linearBranchJoinConsistent(
                leftFallsThrough: true,
                leftUnconsumed: true,
                rightFallsThrough: true,
                rightUnconsumed: false
            )
        )
        #expect(AlCheckContracts.heapStateAllowsUse(1))
        #expect(!AlCheckContracts.heapStateAllowsUse(3))
        #expect(AlCheckContracts.heapStateAllowsFree(1, inDeeperLoop: false))
        #expect(!AlCheckContracts.heapStateAllowsFree(1, inDeeperLoop: true))
        #expect(AlCheckContracts.heapStateLeaksOnExit(1))
        #expect(!AlCheckContracts.heapStateLeaksOnExit(2))
        #expect(!AlCheckContracts.canCaptureInConcurrentTask(isMutable: true, isSpan: false, isLinear: false))
        #expect(AlCheckContracts.observableFieldBit(fieldIndex: 63) == (UInt64(1) << 63))
        #expect(
            !AlCheckContracts.resourceEffectsSatisfied(
                declaresNoAlloc: true,
                allocates: true,
                declaresNoRecursion: false,
                inRecursionCycle: false
            )
        )
        #expect(
            !AlCheckContracts.unsafePolicySatisfied(
                isSealedModule: true,
                isUserProvenModule: false,
                declaresUnsafe: true,
                usesRawUnsafe: true
            )
        )
    }

    @Test("AlEmitLLVMContracts: ABI alignment, struct layout, coercion, saturating bounds, slices & enum tags")
    func emitLLVMContracts() {
        #expect(AlEmitLLVMContracts.scalarByteStride(bitWidth: 1) == 1)
        #expect(AlEmitLLVMContracts.scalarByteStride(bitWidth: 16) == 2)
        #expect(AlEmitLLVMContracts.scalarByteStride(bitWidth: 32) == 4)
        #expect(AlEmitLLVMContracts.scalarByteStride(bitWidth: 64) == 8)

        #expect(AlEmitLLVMContracts.alignUp(offset: 1, alignment: 8) == 8)
        #expect(AlEmitLLVMContracts.alignUp(offset: 16, alignment: 8) == 16)
        #expect(
            AlEmitLLVMContracts.nextStructFieldOffset(currentOffset: 1, fieldSize: 8, fieldAlign: 8, isPacked: false)
                == 16
        )
        #expect(
            AlEmitLLVMContracts.nextStructFieldOffset(currentOffset: 1, fieldSize: 8, fieldAlign: 8, isPacked: true)
                == 9
        )

        #expect(AlEmitLLVMContracts.selectIntCoercionKind(srcBits: 32, dstBits: 32, srcSigned: true) == 0)
        #expect(AlEmitLLVMContracts.selectIntCoercionKind(srcBits: 8, dstBits: 64, srcSigned: false) == 1)
        #expect(AlEmitLLVMContracts.selectIntCoercionKind(srcBits: 32, dstBits: 64, srcSigned: true) == 2)
        #expect(AlEmitLLVMContracts.selectIntCoercionKind(srcBits: 64, dstBits: 8, srcSigned: false) == 3)

        #expect(AlEmitLLVMContracts.signedMaxForBits(8) == 127)
        #expect(AlEmitLLVMContracts.signedMinForBits(8) == -128)
        #expect(AlEmitLLVMContracts.signedMaxForBits(32) == 2_147_483_647)
        #expect(AlEmitLLVMContracts.signedMinForBits(32) == -2_147_483_648)
        #expect(AlEmitLLVMContracts.scalarValueMask(bitWidth: 16) == 0xFFFF)

        #expect(AlEmitLLVMContracts.isValidSliceRange(start: 2, end: 5, baseLen: 6, inclusive: true))
        #expect(!AlEmitLLVMContracts.isValidSliceRange(start: 2, end: 6, baseLen: 6, inclusive: true))
        #expect(AlEmitLLVMContracts.sliceLength(start: 2, end: 5, baseLen: 6, inclusive: true) == 4)
        #expect(AlEmitLLVMContracts.sliceLength(start: 2, end: 6, baseLen: 6, inclusive: false) == 4)

        #expect(AlEmitLLVMContracts.isValidEnumTag(tag: 0, caseCount: 4))
        #expect(!AlEmitLLVMContracts.isValidEnumTag(tag: 4, caseCount: 4))
    }
}
