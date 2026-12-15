import AlBindgenSwift
import AlCheck
import AlDiagnostics
import AlDoc
import AlEmitC
import AlEmitLLVM
import AlEmitMetal
import AlIR
import AlLSP
import AlLex
import AlLink
import AlLint
import AlMutate
import AlPackage
import AlParse
import AlProcess
import AlVerify
import Testing

@Suite("Formally Proven Swift Compiler Contracts (All 17 Swift Compiler Targets)")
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
        #expect(AlCheckContracts.slicesAreDisjoint(aStart: 0, aEnd: 4, bStart: 4, bEnd: 8))
        #expect(AlCheckContracts.slicesAreDisjoint(aStart: 0, aEnd: 10, bStart: 5, bEnd: 5))
        #expect(!AlCheckContracts.slicesAreDisjoint(aStart: 0, aEnd: 5, bStart: 4, bEnd: 8))
        #expect(AlCheckContracts.actorFieldAccessAllowed(inEnclosingActor: true, callerActorID: 7, ownerActorID: 7))
        #expect(!AlCheckContracts.actorFieldAccessAllowed(inEnclosingActor: true, callerActorID: 7, ownerActorID: 8))
        #expect(AlCheckContracts.deferFrameRunsOnExit(frameScopeDepth: 2, targetScopeDepth: 1))
        #expect(!AlCheckContracts.deferFrameRunsOnExit(frameScopeDepth: 0, targetScopeDepth: 1))
        #expect(AlCheckContracts.canBranchOrIndexWithSecurityMask(0))
        #expect(AlCheckContracts.canBranchOrIndexWithSecurityMask(2))
        #expect(!AlCheckContracts.canBranchOrIndexWithSecurityMask(1))
        #expect(!AlCheckContracts.canBranchOrIndexWithSecurityMask(3))
    }

    @Test("AlEmitLLVMContracts: ABI alignment, struct layout, coercion, saturating bounds, slices & enum tags")
    func emitLLVMContracts() {
        #expect(AlEmitLLVMContracts.scalarByteStride(bitWidth: 1) == 1)
        #expect(AlEmitLLVMContracts.scalarByteStride(bitWidth: 16) == 2)
        #expect(AlEmitLLVMContracts.scalarByteStride(bitWidth: 32) == 4)
        #expect(AlEmitLLVMContracts.scalarByteStride(bitWidth: 64) == 8)
        #expect(AlEmitLLVMContracts.scalarByteStride(bitWidth: 128) == 16)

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
        #expect(AlEmitLLVMContracts.selectIntCoercionKind(srcBits: 64, dstBits: 128, srcSigned: false) == 1)
        #expect(AlEmitLLVMContracts.selectIntCoercionKind(srcBits: 128, dstBits: 64, srcSigned: true) == 3)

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

    @Test("AlLexContracts & AlVerifyContracts: 8-byte token packing & 64-bit tnum Galois soundness")
    func lexAndVerifyContracts() {
        let packed = AlLexContracts.packTokenWord(kind: 28, flags: 5, length: 12_345, offset: 99_999)
        #expect(AlLexContracts.unpackTokenKind(packed) == 28)
        #expect(AlLexContracts.unpackTokenFlags(packed) == 5)
        #expect(AlLexContracts.unpackTokenLength(packed) == 12_345)
        #expect(AlLexContracts.unpackTokenOffset(packed) == 99_999)
        #expect(AlLexContracts.adaptiveInitialTokenCapacity(byteCount: 0) == 64)
        #expect(AlLexContracts.adaptiveInitialTokenCapacity(byteCount: 1000) == 564)
        #expect(AlLexContracts.needsFullTokenCapacityRetry(count: 563, initialCap: 564, byteCount: 1000))
        #expect(!AlLexContracts.needsFullTokenCapacityRetry(count: 10, initialCap: 64, byteCount: 20))
        #expect(AlLexContracts.tokenBufferCapacity(byteCount: 0) == 16)
        #expect(AlLexContracts.literalExceeds20BitLength(spanAvailable: 0x10_0000, closesCleanly: false))
        #expect(!AlLexContracts.literalExceeds20BitLength(spanAvailable: 0x10_0000, closesCleanly: true))

        #expect(AlVerifyContracts.widthMask(8) == 0xFF)
        #expect(AlVerifyContracts.widthMask(64) == UInt64.max)
        #expect(AlVerifyContracts.tnumAddIsSound(vA: 0x10, mA: 0x0F, vB: 0x20, mB: 0x0F, x: 0x17, y: 0x29))
        #expect(AlVerifyContracts.tnumSubIsSound(vA: 0x40, mA: 0x0F, vB: 0x10, mB: 0x0F, x: 0x4A, y: 0x13))
        #expect(AlVerifyContracts.tnumBitAndIsSound(vA: 0x10, mA: 0x0F, vB: 0x10, mB: 0x03, x: 0x1F, y: 0x11))
        #expect(AlVerifyContracts.tnumBitOrIsSound(vA: 0x10, mA: 0x0F, vB: 0x20, mB: 0x03, x: 0x1A, y: 0x21))
        #expect(AlVerifyContracts.tnumJoinIsSound(vA: 0x10, mA: 0x01, vB: 0x12, mB: 0x04, x: 0x11, y: 0x16))
        #expect(AlVerifyContracts.tnumBitwiseContradiction(vA: 1, mA: 0, vB: 0, mB: 0, wMask: 0xFF))
        #expect(AlVerifyContracts.tnumLshrIsSound(v: 0x20, m: 0x0F, x: 0x2A, shift: 2))
        #expect(AlVerifyContracts.tnumShlIsSound(v: 0x04, m: 0x01, x: 0x05, shift: 3))
        #expect(AlVerifyContracts.tnumBitXorIsSound(vA: 0x10, mA: 0x03, vB: 0x20, mB: 0x0C, x: 0x12, y: 0x28))
        #expect(AlVerifyContracts.intervalIntersectionIsSound(loA: 4, hiA: 20, loB: 10, hiB: 30, z: 15))
        #expect(AlVerifyContracts.pentagonTransitivityIsSound(a: 2, b: 5, c: 5))
        #expect(!AlVerifyContracts.canAssumeNegatedLoopCondAfterExit(hasConstantLimit: true, exitedViaBreak: false))
        #expect(AlVerifyContracts.canAssumeNegatedLoopCondAfterExit(hasConstantLimit: false, exitedViaBreak: false))
        #expect(AlVerifyContracts.abstractBVWitnessImpliesConsistent(lo: 4, hi: 12, value: 8, mask: 3, x: 10))
        #expect(AlVerifyContracts.abstractBVIsQuicklyConsistent(lo: 4, hi: 12, value: 8, mask: 3))
        #expect(!AlVerifyContracts.abstractBVIsQuicklyConsistent(lo: 12, hi: 15, value: 8, mask: 3))
        #expect(AbstractBV(width: 64, lo: 12, hi: 15, value: 8, mask: 3).isEmpty)
        #expect(
            AlVerifyContracts.canAssumeCalleeEnsures(
                calleeIsProven: true,
                calleeIsAuditedNative: false,
                calleeIsDeferred: false
            )
        )
        #expect(
            !AlVerifyContracts.canAssumeCalleeEnsures(
                calleeIsProven: true,
                calleeIsAuditedNative: false,
                calleeIsDeferred: true
            )
        )
        #expect(AlVerifyContracts.proofIsNonVacuous(requiresSatisfiable: true, hasUnverifiedAssume: false))
        #expect(!AlVerifyContracts.proofIsNonVacuous(requiresSatisfiable: false, hasUnverifiedAssume: false))

        #expect(
            !AlEmitLLVMContracts.canUseBranchlessSelect(
                runtimeChecksEnabled: true,
                hasCheckedArith: true,
                hasSideEffectsOrTrap: false
            )
        )
        #expect(
            AlEmitLLVMContracts.canUseBranchlessSelect(
                runtimeChecksEnabled: false,
                hasCheckedArith: true,
                hasSideEffectsOrTrap: false
            )
        )
        #expect(AlEmitLLVMContracts.signedMulSignBitMatchesProduct(lhs: -3, rhs: 7))
        #expect(!AlEmitLLVMContracts.signedMulSignBitMatchesProduct(lhs: -3, rhs: -7))
        #expect(AlEmitLLVMContracts.uaddWrapDetectsOverflow(a: UInt64.max, b: 1))
        #expect(!AlEmitLLVMContracts.uaddWrapDetectsOverflow(a: 10, b: 20))
    }

    @Test("AlIR, AlEmitC, AlEmitMetal, AlDiagnostics & AlMutate contracts")
    func backendAndToolingContracts() {
        #expect(AlIRContracts.isConstantDivisible(value: 64, factor: 16))
        #expect(AlIRContracts.isSymbolicDivisible(lowerBound: 32, knownDivisor: 32, factor: 16))
        #expect(AlIRContracts.isValidRowAlignment(64))
        #expect(!AlIRContracts.isValidRowAlignment(12))

        #expect(AlEmitCContracts.c11U8AddSat(200, 100) == 255)
        #expect(AlEmitCContracts.c11U32AddSat(UInt32.max, 1) == UInt32.max)
        #expect(AlEmitCContracts.c11U32SubSat(3, 10) == 0)

        #expect(AlEmitMetalContracts.aneAlignPage(1) == 4096)
        #expect(AlEmitMetalContracts.aneHeaderOffset(index: 3) == 256)
        #expect(AlEmitMetalContracts.aneDataStartOffset(tensorCount: 4) == 4096)
        #expect(AlEmitMetalContracts.metalGridThreadgroups(totalWork: 1025, threadsPerGroupShift: 8) == 5)

        #expect(AlDiagnosticsContracts.intervalOverlap(a0: 10, a1: 20, b0: 15, b1: 30) == 5)
        #expect(AlDiagnosticsContracts.isRedundantCloneOverlap(overlapA: 10, overlapB: 10, length: 20))

        #expect(AlMutateContracts.countedMutantTotal(killed: 90, survived: 5, uncovered: 5) == 100)
        #expect(AlMutateContracts.truncatedMutantCount(planned: 50, limit: 20) == 30)
        #expect(AlMutateContracts.scoreDropWithinLimit(baselineBps: 9500, currentBps: 9400, maxDropBps: 100))
        #expect(!AlMutateContracts.scoreDropWithinLimit(baselineBps: 9500, currentBps: 9399, maxDropBps: 100))
        #expect(AlMutateContracts.strictMutationGatePassed(unanalyzed: 0, survived: 0, uncovered: 0, stale: 0))
        #expect(!AlMutateContracts.strictMutationGatePassed(unanalyzed: 0, survived: 1, uncovered: 0, stale: 0))
    }

    @Test("AlProcess, AlLint, AlLink, AlBindgenSwift, AlPackage, AlDoc & AlLSP contracts")
    func runtimeAndIDEContracts() {
        #expect(AlProcessContracts.clampTimeoutSeconds(0) == 1)
        #expect(AlProcessContracts.clampTimeoutSeconds(120) == 120)
        #expect(AlProcessContracts.clampTimeoutSeconds(99_999) == 3600)
        #expect(AlProcessContracts.remainingCaptureBytes(limitBytes: 1024, capturedBytes: 1200) == 0)
        #expect(AlProcessContracts.isProcessSuccess(status: 0, timedOut: false))
        #expect(!AlProcessContracts.isProcessSuccess(status: 0, timedOut: true))

        #expect(AlLintContracts.effectiveFunctionLineLimit(maxFunctionStatements: 45) == 80)
        #expect(AlLintContracts.filterViolationMask(63, enforceLowerCamelCase: false) == 31)
        #expect(AlLintContracts.filterViolationMask(63, enforceLowerCamelCase: true) == 63)

        #expect(AlLinkContracts.nextSeamGenerationSlot(0) == 1)
        #expect(AlLinkContracts.nextSeamGenerationSlot(1) == 0)
        #expect(!AlLinkContracts.canApplySeamPatch(isFrozen: true, schemaChanged: false, hasMigrateLens: true))
        #expect(!AlLinkContracts.canApplySeamPatch(isFrozen: false, schemaChanged: true, hasMigrateLens: false))
        #expect(AlLinkContracts.canApplySeamPatch(isFrozen: false, schemaChanged: true, hasMigrateLens: true))

        #expect(AlBindgenSwiftContracts.requiresZeroizeOnExit(isSecret: true, byteSize: 32))
        #expect(!AlBindgenSwiftContracts.requiresZeroizeOnExit(isSecret: false, byteSize: 32))
        #expect(AlBindgenSwiftContracts.isValidBridgedSpan(count: 0, hasNonNullPointer: false))
        #expect(!AlBindgenSwiftContracts.isValidBridgedSpan(count: 4, hasNonNullPointer: false))

        #expect(!AlPackageContracts.isSafeCacheKeyByte(UInt8(ascii: "/")))
        #expect(!AlPackageContracts.isSafeCacheKeyByte(UInt8(ascii: ".")))
        #expect(AlPackageContracts.isSafeCacheKeyByte(UInt8(ascii: "a")))
        #expect(AlPackageContracts.isValidCacheEnvelopeLength(72))
        #expect(!AlPackageContracts.isValidCacheEnvelopeLength(71))
        #expect(!AlPackageContracts.dependencyPolicyAllowed(modulePolicyRank: 1, minPolicyRank: 2))
        #expect(
            !AlPackageContracts.dependencyNativeAllowed(declaresNative: true, allowsUnsafe: false, allowsFFI: false)
        )
        #expect(AlPackageContracts.dependencyNativeAllowed(declaresNative: true, allowsUnsafe: false, allowsFFI: true))

        #expect(AlDocContracts.scopeStartIndex(lowerLine: 1, lineCount: 10) == 0)
        #expect(AlDocContracts.scopeEndIndex(upperLine: 99, lineCount: 10) == 9)

        #expect(AlLSPContracts.semanticDeltaLine(line: 5, prevLine: 2) == 3)
        #expect(AlLSPContracts.semanticDeltaColumn(deltaLine: 0, col: 12, prevCol: 4) == 8)
        #expect(AlLSPContracts.semanticDeltaColumn(deltaLine: 1, col: 12, prevCol: 4) == 12)
        #expect(AlLSPContracts.isValidSemanticTokenType(7))
        #expect(!AlLSPContracts.isValidSemanticTokenType(8))
    }
}
