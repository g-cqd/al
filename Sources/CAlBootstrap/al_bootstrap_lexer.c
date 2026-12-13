/* GENERATED FROM PURE al SOURCES BY CEmitter.emitBundle — DO NOT EDIT BY HAND */
#include "al_bootstrap_lexer.h"
#if defined(__GNUC__) || defined(__clang__)
#define AL_INTERNAL static inline __attribute__((unused))
#else
#define AL_INTERNAL static inline
#endif

AL_INTERNAL uint64_t packToken(uint8_t kind, uint8_t flags, size_t offset, size_t length);
AL_INTERNAL bool isIdentifierStart(uint8_t b);
AL_INTERNAL bool isDigit(uint8_t b);
AL_INTERNAL bool isHexDigit(uint8_t b);
AL_INTERNAL bool isIdentifierContinue(uint8_t b);
AL_INTERNAL bool isUpper(uint8_t b);
AL_INTERNAL uint8_t classifyKeywordSWAR(al_span_u8 src, size_t start, size_t length);
AL_INTERNAL uint8_t twoCharOpcode(uint8_t b0, uint8_t b1);
AL_INTERNAL uint8_t singleDelimiterKind(uint8_t b);
AL_INTERNAL uint8_t oneCharOpcode(uint8_t b);
AL_INTERNAL size_t countHashes(al_span_u8 src, size_t start);
AL_INTERNAL size_t skipBlockComment(al_span_u8 src, size_t start, al_span_u8 nl);
AL_INTERNAL bool matchesInterp(al_span_u8 src, size_t pos, size_t hashes);
AL_INTERNAL size_t skipInterpParens(al_span_u8 src, size_t start);
AL_INTERNAL bool matchesCloseDelimiter(al_span_u8 src, size_t pos, size_t qCount, size_t hashes);
AL_INTERNAL bool isTripleQuote(al_span_u8 src, size_t q);
AL_INTERNAL size_t scanStringEnd(al_span_u8 src, size_t start, size_t prefixLength, size_t hashes, al_span_u8 meta);
AL_INTERNAL size_t scanCharEnd(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scanHexDigits(al_span_u8 src, size_t start);
AL_INTERNAL size_t scanBinaryDigits(al_span_u8 src, size_t start);
AL_INTERNAL size_t scanDecisionDigits(al_span_u8 src, size_t start);
AL_INTERNAL size_t scanNumberEnd(al_span_u8 src, size_t start, al_span_u8 kindOutput);
AL_INTERNAL size_t multiCharOpcodeLength(uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, al_span_u8 kindOutput);
AL_INTERNAL size_t scanOpcodeEnd(al_span_u8 src, size_t start, al_span_u8 kindOutput);
AL_INTERNAL size_t scanHashOrRaw(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scanBacktickIdentifier(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scanKeypathOrTag(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scanSingleToken(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scanIdentifierOrByteString(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scanDotGtOrOpcode(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t skipLineComment(al_span_u8 src, size_t start);
AL_INTERNAL size_t skipTrivia(al_span_u8 src, size_t start, al_span_u8 nl);
AL_INTERNAL size_t AlLexer__tokenize(al_span_u8 src, al_span_u64 out, al_span_u8 scratch);
AL_INTERNAL uint8_t tokenKind(uint64_t tok);
AL_INTERNAL uint8_t tokenFlags(uint64_t tok);
AL_INTERNAL size_t tokenLength(uint64_t tok);
AL_INTERNAL size_t tokenOffset(uint64_t tok);
AL_INTERNAL bool tokenNewline(uint64_t tok);
AL_INTERNAL bool tokenAdjacent(uint64_t tok);
AL_INTERNAL uint64_t currentToken(al_span_u64 tokens, al_span_u64 meta);
AL_INTERNAL uint64_t peekToken(al_span_u64 tokens, al_span_u64 meta, size_t offset);
AL_INTERNAL uint64_t advanceToken(al_span_u64 tokens, al_span_u64 meta);
AL_INTERNAL void failHere(al_span_u64 meta);
AL_INTERNAL bool expectKind(al_span_u64 tokens, al_span_u64 meta, uint8_t expected);
AL_INTERNAL void skipSemis(al_span_u64 tokens, al_span_u64 meta);
AL_INTERNAL uint64_t packNode(uint8_t kind, uint8_t aux, size_t tokenIndex, size_t payload);
AL_INTERNAL void emitNode(al_span_u64 nodes, al_span_u64 meta, uint8_t kind, uint8_t aux, size_t tokenIndex, size_t payload);
AL_INTERNAL bool isWord(al_span_u8 src, uint64_t tok, uint64_t expected, size_t expectedLength);
AL_INTERNAL bool isWordInvariant(al_span_u8 src, uint64_t tok);
AL_INTERNAL bool ModuleChecker__isWordDeclassify(al_span_u8 src, uint64_t tok);
AL_INTERNAL bool ModuleChecker__isLinearTypeName(al_span_u8 src, uint64_t tok);
AL_INTERNAL bool ModuleChecker__isFreeContainerName(al_span_u8 src, uint64_t tok);
AL_INTERNAL size_t ModuleChecker__skipBalanced(al_span_u64 tokens, size_t start, uint8_t openK, uint8_t closeK);
AL_INTERNAL uint64_t ModuleChecker__auditSpecEffects(al_span_u8 src, al_span_u64 tokens, size_t bracePosition, uint64_t policy, al_span_u8 divideFlag);
AL_INTERNAL bool ModuleChecker__isDeclarationBoundary(uint8_t k);
AL_INTERNAL size_t ModuleChecker__findFunSpecOrBody(al_span_u8 src, al_span_u64 tokens, size_t start);
AL_INTERNAL uint64_t ModuleChecker__auditPublicFun(al_span_u8 src, al_span_u64 tokens, size_t pos, uint64_t policy, uint64_t isSeam, al_span_u8 divideFlag);
AL_INTERNAL bool ModuleChecker__hasLoopLimit(al_span_u8 src, al_span_u64 tokens, size_t pos);
AL_INTERNAL uint64_t ModuleChecker__checkTokenSafety(al_span_u8 src, al_span_u64 tokens, size_t i, bool inSpec);
AL_INTERNAL void ModuleChecker__enterSpecIfNeeded(al_span_u8 src, al_span_u64 tokens, size_t i, al_span_u8 state);
AL_INTERNAL uint64_t ModuleChecker__checkStep(al_span_u8 src, al_span_u64 tokens, size_t i, al_span_u64 meta, al_span_u8 state);
AL_INTERNAL uint64_t ModuleChecker__check(al_span_u8 src, al_span_u64 tokens, al_span_u64 meta, al_span_u8 state);
AL_INTERNAL uint64_t al_check_module(al_span_u8 src, al_span_u64 tokens, al_span_u64 meta, al_span_u8 state);
AL_INTERNAL size_t SelfHostLinter__maximumFileLines(void);
AL_INTERNAL size_t SelfHostLinter__maxFunctionLines(void);
AL_INTERNAL size_t SelfHostLinter__maximumParameters(void);
AL_INTERNAL size_t SelfHostLinter__maxComplexity(void);
AL_INTERNAL bool SelfHostLinter__isBranchToken(uint8_t kind);
AL_INTERNAL bool SelfHostLinter__isOpenDelimiter(uint8_t kind);
AL_INTERNAL bool SelfHostLinter__isCloseDelimiter(uint8_t kind);
AL_INTERNAL size_t SelfHostLinter__countLinesIn(al_span_u8 src, size_t start, size_t end);
AL_INTERNAL size_t SelfHostLinter__countParameters(al_span_u64 tokens, size_t lparenIndex);
AL_INTERNAL size_t SelfHostLinter__measureComplexity(al_span_u64 tokens, size_t start, size_t end);
AL_INTERNAL bool SelfHostLinter__hasRedundantTotal(al_span_u8 src, al_span_u64 tokens, size_t bracePosition);
AL_INTERNAL uint64_t SelfHostLinter__auditBodyWith(al_span_u8 src, al_span_u64 tokens, size_t bracePosition, size_t maximumFunctionLines, size_t maximumComplexity);
AL_INTERNAL uint64_t SelfHostLinter__auditFunctionWith(al_span_u8 src, al_span_u64 tokens, size_t funPosition, size_t maximumFunctionLines, size_t maximumComplexity, bool checkTotal);
AL_INTERNAL bool SelfHostLinter__startsWith3(al_span_u8 src, size_t off, size_t length, uint8_t b0, uint8_t b1, uint8_t b2);
AL_INTERNAL bool SelfHostLinter__isExemptPrefix(al_span_u8 src, size_t off, size_t length);
AL_INTERNAL bool SelfHostLinter__isSnakeCaseIdentifier(al_span_u8 src, uint64_t token);
AL_INTERNAL bool SelfHostLinter__hasSnakeCaseDecl(al_span_u8 src, al_span_u64 tokens, size_t index);
AL_INTERNAL uint64_t SelfHostLinter__lintModuleWith(al_span_u8 src, al_span_u64 tokens, size_t maximumFileLines, size_t maximumFunctionLines, size_t maximumComplexity, bool checkTotal);
AL_INTERNAL uint64_t SelfHostLinter__lintModule(al_span_u8 src, al_span_u64 tokens);
AL_INTERNAL uint64_t al_lint_module(al_span_u8 src, al_span_u64 tokens);
AL_INTERNAL bool SelfHostGraph__isDag(size_t visited, size_t nodeCount2);
AL_INTERNAL size_t SelfHostGraph__popZeroIndegree(al_span_u32 indeg, al_span_u8 visited, size_t nodeCount2);
AL_INTERNAL void SelfHostGraph__releaseDependents(size_t u, al_span_u32 rowPointer, al_span_u32 colIndex, size_t nodeCount2, al_span_u32 indeg);
AL_INTERNAL void SelfHostGraph__initializeIndegrees(size_t nodeCount2, al_span_u32 rowPointer, al_span_u32 colIndex, al_span_u32 indeg);
AL_INTERNAL size_t SelfHostGraph__kahnTopoSort(size_t nodeCount2, al_span_u32 rowPointer, al_span_u32 colIndex, al_span_u32 indeg, al_span_u8 visited, al_span_u32 outputOrder);
AL_INTERNAL uint32_t CfgAnalysis__undef(void);
AL_INTERNAL uint32_t CfgAnalysis__intersect(uint32_t firstInput, uint32_t secondInput, al_span_u32 idom, al_span_u32 rpoPositions, size_t n);
AL_INTERNAL uint32_t CfgAnalysis__joinPredecessorDominators(size_t b, size_t blockCount, al_span_u32 predecessorOffsets, al_span_u32 predecessorColumns, al_span_u32 idom, al_span_u32 rpoPositions);
AL_INTERNAL uint32_t CfgAnalysis__computeImmediateDominators(size_t blockCount, al_span_u32 predecessorOffsets, al_span_u32 predecessorColumns, al_span_u32 rpoOrder, al_span_u32 rpoPositions, al_span_u32 idom);
AL_INTERNAL uint32_t CfgAnalysis__computeLiveness(size_t blockCount, al_span_u32 successorOffsets, al_span_u32 successorColumns, al_span_u64 useMasks, al_span_u64 definitionMasks, al_span_u64 liveIn, al_span_u64 liveOut);
AL_INTERNAL bool CfgAnalysis__propagateHeldSuccessors(size_t b, size_t blockCount, uint64_t heldOutValue, al_span_u32 successorOffsets, al_span_u32 successorColumns, al_span_u64 heldIn);
AL_INTERNAL uint64_t CfgAnalysis__computeHeldExits(size_t blockCount, al_span_u32 successorOffsets, al_span_u32 successorColumns, al_span_u64 generateMasks, al_span_u64 killMasks, al_span_u8 exitFlags, al_span_u64 heldIn, al_span_u64 heldOut);
AL_INTERNAL uint32_t DeadCodeKernel__none(void);
AL_INTERNAL size_t DeadCodeKernel__expandBreadthFirst(size_t u, size_t n, al_span_u32 rowOffsets, al_span_u32 columnIndices, uint8_t level, size_t tailInput, al_span_u32 queue, al_span_u8 status);
AL_INTERNAL size_t DeadCodeKernel__breadthFirstMark(size_t n, al_span_u32 rowOffsets, al_span_u32 columnIndices, al_span_u8 rootFlags, uint8_t mask, uint8_t level, al_span_u32 queue, al_span_u8 status);
AL_INTERNAL size_t DeadCodeKernel__leveledReachability(size_t n, al_span_u32 rowOffsets, al_span_u32 columnIndices, al_span_u8 rootFlags, al_span_u32 queue, al_span_u8 status);
AL_INTERNAL void DeadCodeKernel__assignCluster(size_t n, size_t seed, al_span_u32 rowOffsets, al_span_u32 columnIndices, al_span_u8 status, uint8_t targetStatus, al_span_u32 queue, al_span_u32 groupRoots);
AL_INTERNAL void DeadCodeKernel__computeSubgraphInDegree(size_t n, al_span_u32 rowOffsets, al_span_u32 columnIndices, al_span_u8 status, uint8_t targetStatus, al_span_u32 inDegree);
AL_INTERNAL size_t DeadCodeKernel__deadGroupRoots(size_t n, al_span_u32 rowOffsets, al_span_u32 columnIndices, al_span_u8 status, uint8_t targetStatus, al_span_u32 inDegree, al_span_u32 queue, al_span_u32 groupRoots);
AL_INTERNAL uint32_t CloneKernel__sentinelBase(void);
AL_INTERNAL uint32_t CloneKernel__normalizedIdentifier(void);
AL_INTERNAL uint32_t CloneKernel__normalizedNumber(void);
AL_INTERNAL uint32_t CloneKernel__normalizedString(void);
AL_INTERNAL uint32_t CloneKernel__hashToken(al_span_u8 src, uint8_t kind, size_t off, size_t n);
AL_INTERNAL bool CloneKernel__isPreservedIdentifier(al_span_u8 src, size_t off, size_t n);
AL_INTERNAL size_t CloneKernel__normalizeTokens(al_span_u8 src, al_span_u64 tokens, size_t count, uint8_t mode, al_span_u32 outputIdentifiers);
AL_INTERNAL bool CloneKernel__suffixLess(size_t a, size_t b, size_t step, size_t n, al_span_u32 rank);
AL_INTERNAL bool CloneKernel__isValidMaximalPair(al_span_u32 ids, size_t n, size_t pa, size_t pb, size_t mlen);
AL_INTERNAL void CloneKernel__mergeRuns(size_t lo, size_t mid, size_t hi, size_t step, size_t n, al_span_u32 rank, al_span_u32 sa, al_span_u32 tmp);
AL_INTERNAL void CloneKernel__mergeSortSuffixArray(size_t n, size_t step, al_span_u32 rank, al_span_u32 sa, al_span_u32 tmp);
AL_INTERNAL uint32_t CloneKernel__rerankSuffixArray(size_t n, size_t step, al_span_u32 sa, al_span_u32 rank, al_span_u32 tmp);
AL_INTERNAL void CloneKernel__buildSuffixArray(al_span_u32 ids, size_t n, al_span_u32 sa, al_span_u32 rank, al_span_u32 tmp);
AL_INTERNAL size_t CloneKernel__extendLongestCommonPrefix(al_span_u32 ids, size_t n, size_t i, size_t j, size_t matchLengthInput);
AL_INTERNAL void CloneKernel__buildLongestCommonPrefix(al_span_u32 ids, al_span_u32 sa, size_t n, al_span_u32 inv, al_span_u32 lcp);
AL_INTERNAL bool CloneKernel__isRepetitiveTable(al_span_u32 ids, size_t start, size_t n);
AL_INTERNAL size_t CloneKernel__findClonePairs(al_span_u32 ids, size_t n, size_t minimumTokens, al_span_u32 sa, al_span_u32 rank, al_span_u32 tmp, al_span_u32 lcp, al_span_u32 outputTriples);
AL_INTERNAL uint64_t SsaIR__pack(uint8_t op, uint32_t dst, uint32_t lhs, uint32_t rhs, uint32_t imm20);
AL_INTERNAL uint8_t SsaIR__op(uint64_t inst);
AL_INTERNAL uint32_t SsaIR__dst(uint64_t inst);
AL_INTERNAL uint32_t SsaIR__lhs(uint64_t inst);
AL_INTERNAL uint32_t SsaIR__rhs(uint64_t inst);
AL_INTERNAL uint32_t SsaIR__imm20(uint64_t inst);
AL_INTERNAL uint32_t SsaIR__evalConstOpcode(uint8_t op, uint32_t a, uint32_t b);
AL_INTERNAL bool SsaIR__isConstRegister(size_t reg, al_span_u8 isConst, al_span_u32 constValue);
AL_INTERNAL uint64_t SsaIR__foldRightIdentity(uint64_t inst, uint8_t opcode, uint32_t d, uint32_t l, uint32_t rv);
AL_INTERNAL uint64_t SsaIR__foldSelect(uint64_t inst, uint32_t d, uint32_t l, uint32_t r, al_span_u8 isConst, al_span_u32 constValue);
AL_INTERNAL bool SsaIR__isBinaryFoldable(uint8_t opcode);
AL_INTERNAL uint64_t SsaIR__foldSingle(uint64_t inst, al_span_u8 isConst, al_span_u32 constValue);
AL_INTERNAL size_t SsaIR__foldStream(al_span_u64 insts, size_t count, al_span_u8 isConst, al_span_u32 constValue);
AL_INTERNAL size_t SsaIR__allocateLinearScan(al_span_u64 insts, size_t count, uint32_t physicalRegisters, al_span_u32 virtualRegisterToPhysical);
AL_INTERNAL uint8_t AstToSsaIR__tokenToSSAOpcode(uint8_t kind);
AL_INTERNAL uint64_t AstToSsaIR__hashToken(al_span_u8 src, uint64_t tok);
AL_INTERNAL uint32_t AstToSsaIR__parseDecision(al_span_u8 src, uint64_t tok);
AL_INTERNAL uint32_t AstToSsaIR__lookupSymbol(uint64_t key, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, size_t symbolN);
AL_INTERNAL size_t AstToSsaIR__findFirstBody(al_span_u8 src, al_span_u64 tokens);
AL_INTERNAL uint32_t AstToSsaIR__emitAtom(al_span_u8 src, uint64_t tok, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, size_t symbolN, al_span_u32 state, al_span_u64 outputInstructions);
AL_INTERNAL uint32_t AstToSsaIR__emitSelect(uint32_t conditionRegister, uint32_t thenRegister, uint32_t elseRegister, al_span_u32 state, al_span_u64 outputInstructions);
AL_INTERNAL uint32_t AstToSsaIR__lowerBinaryExpression(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t limitIndex, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, size_t symbolN, al_span_u32 state, al_span_u64 outputInstructions);
AL_INTERNAL uint32_t AstToSsaIR__lowerIfExpression(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t limitIndex, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, size_t symbolN, al_span_u32 state, al_span_u64 outputInstructions);
AL_INTERNAL uint32_t AstToSsaIR__lowerExpression(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t limitIndex, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, size_t symbolN, al_span_u32 state, al_span_u64 outputInstructions);
AL_INTERNAL size_t AstToSsaIR__skipToEquals(al_span_u64 tokens, size_t start, size_t end);
AL_INTERNAL size_t AstToSsaIR__lowerLetStatement(al_span_u8 src, al_span_u64 tokens, size_t i, size_t end, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 outputInstructions);
AL_INTERNAL size_t AstToSsaIR__lowerFirstFun(al_span_u8 src, al_span_u64 tokens, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 outputInstructions);
AL_INTERNAL uint32_t ModToSsaIR__packCallImmediate(uint32_t calleeIdentifier, uint32_t argc);
AL_INTERNAL uint32_t ModToSsaIR__lookupFunction(al_span_u64 functionKeys, size_t functionN, uint64_t key);
AL_INTERNAL uint32_t ModToSsaIR__lookupSymbol(al_span_u64 symbolKeys, al_span_u32 symbolRegisters, size_t symbolN, uint64_t key);
AL_INTERNAL void ModToSsaIR__pushInstruction(al_span_u64 out, al_span_u32 state, uint64_t word);
AL_INTERNAL uint32_t ModToSsaIR__parseDecision(al_span_u8 src, uint64_t tok);
AL_INTERNAL uint32_t ModToSsaIR__lowerAtom(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t lim, al_span_u64 functionKeys, size_t functionN, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out);
AL_INTERNAL uint32_t ModToSsaIR__lowerCall(al_span_u8 src, al_span_u64 tokens, size_t argumentStart, size_t lim, uint32_t calleeIdentifier, al_span_u64 functionKeys, size_t functionN, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out);
AL_INTERNAL uint32_t ModToSsaIR__lowerExpression(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t lim, al_span_u64 functionKeys, size_t functionN, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out);
AL_INTERNAL uint32_t ModToSsaIR__parseParameters(al_span_u8 src, al_span_u64 tokens, size_t lparen, size_t rparen, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out);
AL_INTERNAL size_t ModToSsaIR__findToken(al_span_u64 tokens, size_t start, size_t end, uint8_t kind);
AL_INTERNAL uint32_t ModToSsaIR__lowerLetInFunction(al_span_u8 src, al_span_u64 tokens, size_t i, size_t end, al_span_u64 functionKeys, size_t functionN, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out);
AL_INTERNAL uint32_t ModToSsaIR__lowerFunctionBody(al_span_u8 src, al_span_u64 tokens, size_t start, size_t end, al_span_u64 functionKeys, size_t functionN, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out);
AL_INTERNAL size_t ModToSsaIR__lowerOneFunction(al_span_u8 src, al_span_u64 tokens, size_t functionKeywordPosition, uint32_t functionIdentifier, al_span_u64 functionKeys, size_t functionN, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out);
AL_INTERNAL size_t ModToSsaIR__lowerModule(al_span_u8 src, al_span_u64 tokens, al_span_u64 functionKeys, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out);
AL_INTERNAL uint32_t SsaArm64Backend__encMovz64(uint32_t rd, uint32_t imm16);
AL_INTERNAL uint32_t SsaArm64Backend__encAdd64(uint32_t rd, uint32_t rn, uint32_t rm);
AL_INTERNAL uint32_t SsaArm64Backend__encSub64(uint32_t rd, uint32_t rn, uint32_t rm);
AL_INTERNAL uint32_t SsaArm64Backend__encMul64(uint32_t rd, uint32_t rn, uint32_t rm);
AL_INTERNAL uint32_t SsaArm64Backend__encLogic64(uint8_t op, uint32_t rd, uint32_t rn, uint32_t rm);
AL_INTERNAL uint32_t SsaArm64Backend__encMov64(uint32_t rd, uint32_t rm);
AL_INTERNAL size_t SsaArm64Backend__writeWord(al_span_u8 out, size_t pos, uint32_t inst);
AL_INTERNAL uint32_t SsaArm64Backend__physicalOf(uint32_t vreg, al_span_u32 registerMap);
AL_INTERNAL size_t SsaArm64Backend__emitOne(uint64_t w, al_span_u32 registerMap, al_span_u8 out, size_t pos);
AL_INTERNAL size_t SsaArm64Backend__emitARM64(al_span_u64 insts, size_t count, al_span_u32 registerMap, al_span_u8 out);
AL_INTERNAL size_t SelfHostWasm__headerSize(void);
AL_INTERNAL size_t SelfHostWasm__encodeUleb32(uint32_t value, al_span_u8 out);
AL_INTERNAL size_t SelfHostWasm__encodeSleb64(int64_t value, al_span_u8 out);
AL_INTERNAL size_t SelfHostWasm__pushByte(al_span_u8 out, size_t pos, uint8_t b);
AL_INTERNAL size_t SelfHostWasm__pushULEB(al_span_u8 out, size_t pos, uint32_t value);
AL_INTERNAL size_t SelfHostWasm__pushSLEB(al_span_u8 out, size_t pos, int64_t value);
AL_INTERNAL size_t SelfHostWasm__emitIRInstruction(uint64_t w, al_span_u8 body, size_t pos);
AL_INTERNAL size_t SelfHostWasm__emitIRBody(al_span_u64 insts, size_t count, al_span_u8 body);
AL_INTERNAL size_t SelfHostWasm__emitIRModule(al_span_u64 insts, size_t count, al_span_u8 scratch, al_span_u8 out);
AL_INTERNAL bool SelfHostLLVM__isBinaryOpcode(uint8_t op);
AL_INTERNAL bool SelfHostLLVM__isCmpOpcode(uint8_t op);
AL_INTERNAL size_t SelfHostLLVM__emitByte(al_span_u8 out, size_t pos, uint8_t b);
AL_INTERNAL size_t SelfHostLLVM__emitU32Decision(al_span_u8 out, size_t pos, uint32_t value);
AL_INTERNAL size_t SelfHostLLVM__emitRegister(al_span_u8 out, size_t pos, uint32_t r);
AL_INTERNAL size_t SelfHostLLVM__emitI64Sp(al_span_u8 out, size_t pos);
AL_INTERNAL size_t SelfHostLLVM__emitEqualsSp(al_span_u8 out, size_t pos);
AL_INTERNAL size_t SelfHostLLVM__emitOpcodeName(al_span_u8 out, size_t pos, uint8_t op);
AL_INTERNAL size_t SelfHostLLVM__emitHeader(al_span_u8 out);
AL_INTERNAL size_t SelfHostLLVM__emitASCII(al_span_u8 out, size_t pos, uint64_t word, size_t n);
AL_INTERNAL size_t SelfHostLLVM__emitCmpPred(al_span_u8 out, size_t pos, uint8_t op);
AL_INTERNAL size_t SelfHostLLVM__emitCmpInstruction(uint8_t op, uint32_t d, uint32_t l, uint32_t r, al_span_u8 out, size_t pos);
AL_INTERNAL size_t SelfHostLLVM__emitSelectInstruction(uint32_t d, uint32_t c, uint32_t l, uint32_t r, al_span_u8 out, size_t pos);
AL_INTERNAL size_t SelfHostLLVM__emitInstruction(uint64_t w, al_span_u8 out, size_t pos);
AL_INTERNAL size_t SelfHostLLVM__emitFunctionHeader(al_span_u8 out, size_t pos, uint32_t functionIdentifier, uint32_t argc);
AL_INTERNAL size_t SelfHostLLVM__emitParameterOrCall(uint64_t w, al_span_u8 out, size_t pos);
AL_INTERNAL size_t SelfHostLLVM__emitLLVMModule(al_span_u64 insts, size_t count, al_span_u8 out);
AL_INTERNAL size_t SelfHostLLVM__emitLLVMIR(al_span_u64 insts, size_t count, al_span_u8 out);
AL_INTERNAL size_t SelfHostC11__emitByte(al_span_u8 out, size_t pos, uint8_t b);
AL_INTERNAL size_t SelfHostC11__emitASCII(al_span_u8 out, size_t pos, uint64_t word, size_t n);
AL_INTERNAL size_t SelfHostC11__emitU32Decision(al_span_u8 out, size_t pos, uint32_t v);
AL_INTERNAL size_t SelfHostC11__emitVirtualRegister(al_span_u8 out, size_t pos, uint32_t id);
AL_INTERNAL size_t SelfHostC11__emitI64Declaration(al_span_u8 out, size_t pos, uint32_t d);
AL_INTERNAL size_t SelfHostC11__emitBinaryOpcode(al_span_u8 out, size_t pos, uint8_t op);
AL_INTERNAL size_t SelfHostC11__emitFunctionSignature(al_span_u8 out, size_t pos, uint32_t functionIdentifier, uint32_t argc);
AL_INTERNAL size_t SelfHostC11__emitCallInstruction(uint64_t w, al_span_u8 out, size_t pos);
AL_INTERNAL size_t SelfHostC11__emitBodyInstruction(uint64_t w, al_span_u8 out, size_t pos);
AL_INTERNAL size_t SelfHostC11__emitC11(al_span_u64 insts, size_t count, al_span_u8 out);
AL_INTERNAL size_t SelfHostMachO__headerSize(void);
AL_INTERNAL size_t SelfHostMachO__writeLe32(al_span_u8 out, size_t pos, uint32_t v);
AL_INTERNAL size_t SelfHostMachO__writeLe64(al_span_u8 out, size_t pos, uint64_t v);
AL_INTERNAL size_t SelfHostMachO__writeName16(al_span_u8 out, size_t pos, uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, uint8_t b4, uint8_t b5);
AL_INTERNAL size_t SelfHostMachO__countDirectoryEntries(al_span_u64 functionDirectory);
AL_INTERNAL size_t SelfHostMachO__measureStrtab(al_span_u64 tokens, al_span_u64 functionDirectory, size_t nsyms);
AL_INTERNAL size_t SelfHostMachO__emitHeaders(al_span_u8 out, size_t textLength, size_t reloff, size_t nreloc, size_t symoff, size_t nsyms, size_t stroff, size_t strsize);
AL_INTERNAL void SelfHostMachO__writeSymtabAndStrtab(al_span_u8 src, al_span_u64 tokens, al_span_u64 functionDirectory, size_t nsyms, size_t symoff, size_t stroff, size_t strsize, al_span_u8 out);
AL_INTERNAL size_t SelfHostMachO__emitObject(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t textLength, al_span_u64 functionDirectory, al_span_u8 out);
AL_INTERNAL size_t SelfHostMachO__emitObjectWithBranch26Relocation(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t textLength, al_span_u64 functionDirectory, uint32_t relocationAddress, al_span_u8 externalSymbol, al_span_u8 out);
AL_INTERNAL size_t al_emit_macho_object_reloc(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t textLength, al_span_u64 functionDirectory, uint32_t relocationAddress, al_span_u8 externalSymbol, al_span_u8 out);
AL_INTERNAL size_t SelfHostElf64__ehdrSize(void);
AL_INTERNAL size_t SelfHostElf64__shdrSize(void);
AL_INTERNAL size_t SelfHostElf64__symbolSize(void);
AL_INTERNAL size_t SelfHostElf64__align8(size_t n);
AL_INTERNAL size_t SelfHostElf64__writeLe16(al_span_u8 out, size_t pos, uint16_t v);
AL_INTERNAL size_t SelfHostElf64__writeLe32(al_span_u8 out, size_t pos, uint32_t v);
AL_INTERNAL size_t SelfHostElf64__writeLe64(al_span_u8 out, size_t pos, uint64_t v);
AL_INTERNAL size_t SelfHostElf64__countSymbols(al_span_u64 functionDirectory);
AL_INTERNAL size_t SelfHostElf64__measureStrtab(al_span_u64 tokens, al_span_u64 functionDirectory, size_t nsyms);
AL_INTERNAL void SelfHostElf64__writeEhdr(al_span_u8 out, uint16_t machine, size_t shoff);
AL_INTERNAL size_t SelfHostElf64__writeShdr(al_span_u8 out, size_t pos, uint32_t nameOffset, uint32_t shType, uint64_t flags, size_t offset);
AL_INTERNAL size_t SelfHostElf64__writeShdrTail(al_span_u8 out, size_t pos, size_t size, uint32_t link, uint32_t info, uint64_t entsize);
AL_INTERNAL void SelfHostElf64__writeShstrtab(al_span_u8 out, size_t pos);
AL_INTERNAL void SelfHostElf64__writeSymbolsAndStrings(al_span_u8 src, al_span_u64 tokens, al_span_u64 functionDirectory, size_t nsyms, size_t symoff, size_t stroff, al_span_u8 out);
AL_INTERNAL size_t SelfHostElf64__emitObject(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t textLength, al_span_u64 functionDirectory, uint16_t machine, al_span_u8 out);

AL_INTERNAL uint64_t packToken(uint8_t kind, uint8_t flags, size_t offset, size_t length) {
    const uint64_t clamped = (((length > 1048575)) ? (1048575) : (((uint64_t)(length))));
    const uint64_t k = (((uint64_t)(kind)) << 56);
    const uint64_t f = (((uint64_t)((flags & 15))) << 52);
    const uint64_t l = (clamped << 32);
    const uint64_t o = (((uint64_t)(offset)) & 4294967295ULL);
    return (((k | f) | l) | o);
}

AL_INTERNAL bool isIdentifierStart(uint8_t b) {
    return ((((b >= 65) && (b <= 90)) || ((b >= 97) && (b <= 122))) || (b == 95));
}

AL_INTERNAL bool isDigit(uint8_t b) {
    return ((b >= 48) && (b <= 57));
}

AL_INTERNAL bool isHexDigit(uint8_t b) {
    return ((isDigit(b) || ((b >= 65) && (b <= 70))) || ((b >= 97) && (b <= 102)));
}

AL_INTERNAL bool isIdentifierContinue(uint8_t b) {
    return (isIdentifierStart(b) || isDigit(b));
}

AL_INTERNAL bool isUpper(uint8_t b) {
    return ((b >= 65) && (b <= 90));
}

AL_INTERNAL uint8_t classifyKeywordSWAR(al_span_u8 src, size_t start, size_t length) {
    if ((length < 2) || (length > 7)) {
        return 25;
    }
    uint64_t packed = 0;
    for (size_t k = 0; k < length; ++k) {
        packed = (packed | (((uint64_t)(src.ptr[(start + k)])) << (((uint64_t)(k)) * 8)));
    }
    switch (packed) {
        case 6582125:
            return 1;
        case 6648693:
            return 2;
        case 6452592:
            return 3;
        case 7239014:
            return 4;
        case 1701869940:
            return 5;
        case 127970521019507ULL:
            return 6;
        case 1836412517:
            return 7;
        case 1702060387:
            return 8;
        case 114776364119923ULL:
            return 9;
        case 32770348699510116ULL:
            return 10;
        case 7628140:
            return 11;
        case 7496054:
            return 12;
        case 7632237:
            return 13;
        case 26217:
            return 14;
        case 1702063205:
            return 15;
        case 7499622:
            return 16;
        case 121437875889522ULL:
            return 17;
        case 491327481188ULL:
            return 18;
        case 1752459639:
            return 19;
        case 28265:
            return 20;
        case 29537:
            return 21;
        case 29545:
            return 22;
        case 1702195828:
            return 23;
        case 435728179558ULL:
            return 24;
        default:
            return 25;
    }
}

AL_INTERNAL uint8_t twoCharOpcode(uint8_t b0, uint8_t b1) {
    const uint16_t pair = ((((uint16_t)(b0)) << 8) | ((uint16_t)(b1)));
    switch (pair) {
        case 15677:
            return 48;
        case 8509:
            return 49;
        case 15421:
            return 50;
        case 11582:
            return 72;
        case 15678:
            return 73;
        case 9766:
            return 66;
        case 31868:
            return 68;
        case 16191:
            return 78;
        case 11045:
            return 57;
        case 11557:
            return 58;
        case 10789:
            return 59;
        case 11132:
            return 60;
        case 11644:
            return 61;
        case 10876:
            return 62;
        case 11050:
            return 63;
        case 24106:
            return 64;
        case 11069:
            return 79;
        case 11581:
            return 80;
        case 10813:
            return 81;
        case 31805:
            return 82;
        case 9789:
            return 83;
        case 24125:
            return 84;
        default:
            return 0;
    }
}

AL_INTERNAL uint8_t singleDelimiterKind(uint8_t b) {
    switch (b) {
        case 123:
            return 33;
        case 125:
            return 34;
        case 40:
            return 35;
        case 41:
            return 36;
        case 91:
            return 37;
        case 93:
            return 38;
        case 44:
            return 39;
        case 59:
            return 40;
        case 58:
            return 41;
        default:
            return 0;
    }
}

AL_INTERNAL uint8_t oneCharOpcode(uint8_t b) {
    switch (b) {
        case 60:
            return 45;
        case 61:
            return 47;
        case 43:
            return 52;
        case 45:
            return 53;
        case 42:
            return 54;
        case 47:
            return 55;
        case 37:
            return 56;
        case 38:
            return 65;
        case 124:
            return 67;
        case 94:
            return 69;
        case 126:
            return 70;
        case 33:
            return 71;
        case 63:
            return 44;
        default:
            return 86;
    }
}

AL_INTERNAL size_t countHashes(al_span_u8 src, size_t start) {
    const size_t n = src.count;
    size_t i = start;
    while ((i < n) && (src.ptr[i] == 35)) {
        i += 1;
    }
    return (i - start);
}

AL_INTERNAL size_t skipBlockComment(al_span_u8 src, size_t start, al_span_u8 nl) {
    const size_t n = src.count;
    size_t i = (start + 2);
    size_t depth = 1;
    while ((i < n) && (depth > 0)) {
        if (src.ptr[i] == 10) {
            nl.ptr[0] = 1;
        }
        if ((((i + 1) < n) && (src.ptr[i] == 47)) && (src.ptr[(i + 1)] == 42)) {
            depth += 1;
            i += 2;
        } else {
            if ((((i + 1) < n) && (src.ptr[i] == 42)) && (src.ptr[(i + 1)] == 47)) {
                depth -= 1;
                i += 2;
            } else {
                i += 1;
            }
        }
    }
    return i;
}

AL_INTERNAL bool matchesInterp(al_span_u8 src, size_t pos, size_t hashes) {
    const size_t needed = (2 + hashes);
    if (((pos + needed) > src.count) || (src.ptr[((pos + 1) + hashes)] != 40)) {
        return false;
    }
    if (hashes == 0) {
        return true;
    }
    for (size_t h = 1; h <= hashes; ++h) {
        if (src.ptr[(pos + h)] != 35) {
            return false;
        }
    }
    return true;
}

AL_INTERNAL size_t skipInterpParens(al_span_u8 src, size_t start) {
    const size_t n = src.count;
    size_t i = start;
    size_t depth = 1;
    while ((i < n) && (depth > 0)) {
        if (src.ptr[i] == 40) {
            depth += 1;
        } else {
            if (src.ptr[i] == 41) {
                depth -= 1;
            }
        }
        i += 1;
    }
    return i;
}

AL_INTERNAL bool matchesCloseDelimiter(al_span_u8 src, size_t pos, size_t qCount, size_t hashes) {
    if (((pos + qCount) + hashes) > src.count) {
        return false;
    }
    for (size_t q = 0; q < qCount; ++q) {
        if (src.ptr[(pos + q)] != 34) {
            return false;
        }
    }
    for (size_t h = 0; h < hashes; ++h) {
        if (src.ptr[((pos + qCount) + h)] != 35) {
            return false;
        }
    }
    return true;
}

AL_INTERNAL bool isTripleQuote(al_span_u8 src, size_t q) {
    return (((((q + 2) < src.count) && (src.ptr[q] == 34)) && (src.ptr[(q + 1)] == 34)) && (src.ptr[(q + 2)] == 34));
}

AL_INTERNAL size_t scanStringEnd(al_span_u8 src, size_t start, size_t prefixLength, size_t hashes, al_span_u8 meta) {
    const size_t n = src.count;
    const size_t q = ((start + prefixLength) + hashes);
    const bool isTriple = isTripleQuote(src, q);
    const size_t qCount = ((isTriple) ? (3) : (1));
    size_t i = (q + qCount);
    while (i < n) {
        const uint8_t ch = src.ptr[i];
        if (ch == 92) {
            if (matchesInterp(src, i, hashes)) {
                meta.ptr[1] = (meta.ptr[1] | 8);
                i = skipInterpParens(src, ((i + 2) + hashes));
                continue;
            }
            if ((hashes == 0) && ((i + 1) < n)) {
                meta.ptr[1] = (meta.ptr[1] | 8);
                i += 2;
                continue;
            }
        }
        if ((ch == 34) && matchesCloseDelimiter(src, i, qCount, hashes)) {
            return ((i + qCount) + hashes);
        }
        if ((!(isTriple)) && (ch == 10)) {
            return i;
        }
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t scanCharEnd(al_span_u8 src, size_t start, al_span_u8 meta) {
    const size_t n = src.count;
    size_t i = (start + 1);
    while (i < n) {
        if ((src.ptr[i] == 92) && ((i + 1) < n)) {
            meta.ptr[1] = (meta.ptr[1] | 8);
            i += 2;
        } else {
            if (src.ptr[i] == 39) {
                return (i + 1);
            } else {
                if (src.ptr[i] == 10) {
                    return i;
                } else {
                    i += 1;
                }
            }
        }
    }
    return i;
}

AL_INTERNAL size_t scanHexDigits(al_span_u8 src, size_t start) {
    const size_t n = src.count;
    size_t i = start;
    while ((i < n) && (isHexDigit(src.ptr[i]) || (src.ptr[i] == 95))) {
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t scanBinaryDigits(al_span_u8 src, size_t start) {
    const size_t n = src.count;
    size_t i = start;
    while ((i < n) && (((src.ptr[i] == 48) || (src.ptr[i] == 49)) || (src.ptr[i] == 95))) {
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t scanDecisionDigits(al_span_u8 src, size_t start) {
    const size_t n = src.count;
    size_t i = start;
    while ((i < n) && (isDigit(src.ptr[i]) || (src.ptr[i] == 95))) {
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t scanNumberEnd(al_span_u8 src, size_t start, al_span_u8 kindOutput) {
    const size_t n = src.count;
    const uint8_t b = src.ptr[start];
    const uint8_t next = ((((start + 1) < n)) ? (src.ptr[(start + 1)]) : (0));
    kindOutput.ptr[0] = 26;
    if ((b == 48) && ((next == 120) || (next == 88))) {
        return scanHexDigits(src, (start + 2));
    }
    if ((b == 48) && ((next == 98) || (next == 66))) {
        return scanBinaryDigits(src, (start + 2));
    }
    const size_t i = scanDecisionDigits(src, (start + 1));
    if ((((i + 1) < n) && (src.ptr[i] == 46)) && isDigit(src.ptr[(i + 1)])) {
        kindOutput.ptr[0] = 27;
        return scanDecisionDigits(src, (i + 2));
    }
    return i;
}

AL_INTERNAL size_t multiCharOpcodeLength(uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, al_span_u8 kindOutput) {
    const uint32_t pack4 = ((((((uint32_t)(b0)) << 24) | (((uint32_t)(b1)) << 16)) | (((uint32_t)(b2)) << 8)) | ((uint32_t)(b3)));
    if (pack4 == 1010646334) {
        kindOutput.ptr[0] = 75;
        return 4;
    }
    const uint32_t pack3 = (pack4 >> 8);
    switch (pack3) {
        case 4013374:
            kindOutput.ptr[0] = 74;
            return 3;
        case 3948606:
        case 3943230:
            kindOutput.ptr[0] = 85;
            return 3;
        default:
            return 0;
    }
}

AL_INTERNAL size_t scanOpcodeEnd(al_span_u8 src, size_t start, al_span_u8 kindOutput) {
    const size_t n = src.count;
    const uint8_t b0 = src.ptr[start];
    const uint8_t b1 = ((((start + 1) < n)) ? (src.ptr[(start + 1)]) : (0));
    const uint8_t b2 = ((((start + 2) < n)) ? (src.ptr[(start + 2)]) : (0));
    const uint8_t b3 = ((((start + 3) < n)) ? (src.ptr[(start + 3)]) : (0));
    const size_t multi = multiCharOpcodeLength(b0, b1, b2, b3, kindOutput);
    if (multi != 0) {
        return (start + multi);
    }
    const uint8_t two = twoCharOpcode(b0, b1);
    if (two != 0) {
        kindOutput.ptr[0] = two;
        return (start + 2);
    }
    kindOutput.ptr[0] = oneCharOpcode(b0);
    return (start + 1);
}

AL_INTERNAL size_t scanHashOrRaw(al_span_u8 src, size_t start, al_span_u8 meta) {
    const size_t hashes = countHashes(src, start);
    if (((start + hashes) < src.count) && (src.ptr[(start + hashes)] == 34)) {
        meta.ptr[0] = 29;
        meta.ptr[1] = 4;
        return scanStringEnd(src, start, 0, hashes, meta);
    }
    meta.ptr[0] = 43;
    return (start + 1);
}

AL_INTERNAL size_t scanBacktickIdentifier(al_span_u8 src, size_t start, al_span_u8 meta) {
    const size_t n = src.count;
    size_t i = (start + 1);
    while (((i < n) && (src.ptr[i] != 96)) && (src.ptr[i] != 10)) {
        i += 1;
    }
    if ((i >= n) || (src.ptr[i] != 96)) {
        meta.ptr[0] = 86;
        return i;
    }
    if (i == (start + 1)) {
        meta.ptr[0] = 86;
        return (i + 1);
    }
    meta.ptr[0] = 25;
    return (i + 1);
}

AL_INTERNAL size_t scanKeypathOrTag(al_span_u8 src, size_t start, al_span_u8 meta) {
    const size_t n = src.count;
    if ((start + 1) >= n) {
        return 0;
    }
    const uint8_t b = src.ptr[start];
    const uint8_t next = src.ptr[(start + 1)];
    if ((b == 92) && ((next == 46) || isUpper(next))) {
        size_t i = (start + 1);
        while ((i < n) && (isIdentifierContinue(src.ptr[i]) || (src.ptr[i] == 46))) {
            i += 1;
        }
        meta.ptr[0] = 31;
        return i;
    }
    if ((b == 64) && isIdentifierStart(next)) {
        size_t i = (start + 1);
        while ((i < n) && isIdentifierContinue(src.ptr[i])) {
            i += 1;
        }
        meta.ptr[0] = 32;
        return i;
    }
    return 0;
}

AL_INTERNAL size_t scanSingleToken(al_span_u8 src, size_t start, al_span_u8 meta) {
    const uint8_t b = src.ptr[start];
    meta.ptr[1] = 0;
    const uint8_t delim = singleDelimiterKind(b);
    if (delim != 0) {
        meta.ptr[0] = delim;
        return (start + 1);
    }
    if (b == 35) {
        return scanHashOrRaw(src, start, meta);
    }
    if (b == 34) {
        meta.ptr[0] = 29;
        return scanStringEnd(src, start, 0, 0, meta);
    }
    if (b == 39) {
        meta.ptr[0] = 28;
        return scanCharEnd(src, start, meta);
    }
    if (b == 96) {
        return scanBacktickIdentifier(src, start, meta);
    }
    const size_t kpEnd = scanKeypathOrTag(src, start, meta);
    if (kpEnd != 0) {
        return kpEnd;
    }
    if (isIdentifierStart(b)) {
        return scanIdentifierOrByteString(src, start, meta);
    }
    if (isDigit(b)) {
        return scanNumberEnd(src, start, meta);
    }
    return scanDotGtOrOpcode(src, start, meta);
}

AL_INTERNAL size_t scanIdentifierOrByteString(al_span_u8 src, size_t start, al_span_u8 meta) {
    const size_t n = src.count;
    if (((src.ptr[start] == 98) && ((start + 1) < n)) && ((src.ptr[(start + 1)] == 34) || (src.ptr[(start + 1)] == 35))) {
        const size_t hashes = countHashes(src, (start + 1));
        if ((((start + 1) + hashes) < n) && (src.ptr[((start + 1) + hashes)] == 34)) {
            meta.ptr[0] = 30;
            meta.ptr[1] = (((hashes > 0)) ? (4) : (0));
            return scanStringEnd(src, start, 1, hashes, meta);
        }
    }
    size_t i = (start + 1);
    while ((i < n) && isIdentifierContinue(src.ptr[i])) {
        i += 1;
    }
    meta.ptr[0] = classifyKeywordSWAR(src, start, (i - start));
    return i;
}

AL_INTERNAL size_t scanDotGtOrOpcode(al_span_u8 src, size_t start, al_span_u8 meta) {
    const size_t n = src.count;
    const uint8_t b = src.ptr[start];
    if (b == 46) {
        if (((start + 1) < n) && (src.ptr[(start + 1)] == 46)) {
            const bool isEquals = (((start + 2) < n) && (src.ptr[(start + 2)] == 61));
            meta.ptr[0] = ((isEquals) ? (77) : (76));
            return ((isEquals) ? ((start + 3)) : ((start + 2)));
        }
        meta.ptr[0] = 42;
        return (start + 1);
    }
    if (b == 62) {
        const bool isGe = (((start + 1) < n) && (src.ptr[(start + 1)] == 61));
        meta.ptr[0] = ((isGe) ? (51) : (46));
        return ((isGe) ? ((start + 2)) : ((start + 1)));
    }
    return scanOpcodeEnd(src, start, meta);
}

AL_INTERNAL size_t skipLineComment(al_span_u8 src, size_t start) {
    const size_t n = src.count;
    size_t i = (start + 2);
    while ((i < n) && (src.ptr[i] != 10)) {
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t skipTrivia(al_span_u8 src, size_t start, al_span_u8 nl) {
    const size_t n = src.count;
    size_t i = start;
    while (i < n) {
        const uint8_t b = src.ptr[i];
        if (((b == 32) || (b == 9)) || (b == 13)) {
            i += 1;
            continue;
        }
        if (b == 10) {
            nl.ptr[0] = 1;
            i += 1;
            continue;
        }
        if ((b == 47) && ((i + 1) < n)) {
            if (src.ptr[(i + 1)] == 47) {
                i = skipLineComment(src, i);
                continue;
            }
            if (src.ptr[(i + 1)] == 42) {
                i = skipBlockComment(src, i, nl);
                continue;
            }
        }
        break;
    }
    return i;
}

AL_INTERNAL size_t AlLexer__tokenize(al_span_u8 src, al_span_u64 out, al_span_u8 scratch) {
    return al_lex_tokenize(src, out, scratch);
}

size_t al_lex_tokenize(al_span_u8 src, al_span_u64 out, al_span_u8 scratch) {
    const size_t n = src.count;
    const size_t cap = out.count;
    size_t i = 0;
    size_t count = 0;
    bool firstToken2 = true;
    while (i < n) {
        scratch.ptr[0] = 0;
        const size_t nextI = skipTrivia(src, i, scratch);
        const bool sawGap = (firstToken2 || (nextI > i));
        const bool sawNl = (scratch.ptr[0] != 0);
        i = nextI;
        if (i >= n) {
            if (count < cap) {
                out.ptr[count] = packToken(0, ((sawNl) ? (1) : (0)), n, 0);
                count += 1;
            }
            return count;
        }
        const size_t start = i;
        i = scanSingleToken(src, start, scratch);
        const uint8_t flags = ((((sawNl) ? (1) : (0)) | ((sawGap) ? (0) : (2))) | scratch.ptr[1]);
        if (count < cap) {
            out.ptr[count] = packToken(scratch.ptr[0], flags, start, (i - start));
            count += 1;
        }
        firstToken2 = false;
    }
    if (count < cap) {
        out.ptr[count] = packToken(0, 0, n, 0);
        count += 1;
    }
    return count;
}

AL_INTERNAL uint8_t tokenKind(uint64_t tok) {
    return ((uint8_t)(((tok >> 56) & 255)));
}

AL_INTERNAL uint8_t tokenFlags(uint64_t tok) {
    return ((uint8_t)(((tok >> 52) & 15)));
}

AL_INTERNAL size_t tokenLength(uint64_t tok) {
    return ((size_t)(((tok >> 32) & 1048575)));
}

AL_INTERNAL size_t tokenOffset(uint64_t tok) {
    return ((size_t)((tok & 4294967295ULL)));
}

AL_INTERNAL bool tokenNewline(uint64_t tok) {
    return ((tokenFlags(tok) & 1) != 0);
}

AL_INTERNAL bool tokenAdjacent(uint64_t tok) {
    return ((tokenFlags(tok) & 2) != 0);
}

AL_INTERNAL uint64_t currentToken(al_span_u64 tokens, al_span_u64 meta) {
    const size_t idx = ((size_t)(meta.ptr[4]));
    if (idx < tokens.count) {
        return tokens.ptr[idx];
    } else {
        return 0;
    }
}

AL_INTERNAL uint64_t peekToken(al_span_u64 tokens, al_span_u64 meta, size_t offset) {
    const size_t idx = (((size_t)(meta.ptr[4])) + offset);
    if (idx < tokens.count) {
        return tokens.ptr[idx];
    } else {
        return 0;
    }
}

AL_INTERNAL uint64_t advanceToken(al_span_u64 tokens, al_span_u64 meta) {
    const size_t idx = ((size_t)(meta.ptr[4]));
    const uint64_t tok = (((idx < tokens.count)) ? (tokens.ptr[idx]) : (0));
    if ((idx + 1) < tokens.count) {
        meta.ptr[4] = ((uint64_t)((idx + 1)));
    }
    return tok;
}

AL_INTERNAL void failHere(al_span_u64 meta) {
    if (meta.ptr[3] == 0) {
        meta.ptr[3] = (meta.ptr[4] + 1);
    }
}

AL_INTERNAL bool expectKind(al_span_u64 tokens, al_span_u64 meta, uint8_t expected) {
    if (tokenKind(currentToken(tokens, meta)) == expected) {
        const uint64_t _ok = advanceToken(tokens, meta);
        (void)_ok;
        return true;
    }
    failHere(meta);
    return false;
}

AL_INTERNAL void skipSemis(al_span_u64 tokens, al_span_u64 meta) {
    while (tokenKind(currentToken(tokens, meta)) == 40) {
        const uint64_t _s = advanceToken(tokens, meta);
        (void)_s;
    }
}

AL_INTERNAL uint64_t packNode(uint8_t kind, uint8_t aux, size_t tokenIndex, size_t payload) {
    const uint64_t k = (((uint64_t)(kind)) << 56);
    const uint64_t a = (((uint64_t)(aux)) << 48);
    const uint64_t t = ((((uint64_t)(tokenIndex)) & 16777215) << 24);
    const uint64_t p = (((uint64_t)(payload)) & 16777215);
    return (((k | a) | t) | p);
}

AL_INTERNAL void emitNode(al_span_u64 nodes, al_span_u64 meta, uint8_t kind, uint8_t aux, size_t tokenIndex, size_t payload) {
    const size_t n = ((size_t)(meta.ptr[5]));
    if (n < nodes.count) {
        nodes.ptr[n] = packNode(kind, aux, tokenIndex, payload);
        meta.ptr[5] = ((uint64_t)((n + 1)));
    }
}

AL_INTERNAL bool isWord(al_span_u8 src, uint64_t tok, uint64_t expected, size_t expectedLength) {
    if ((tokenKind(tok) != 25) || (tokenLength(tok) != expectedLength)) {
        return false;
    }
    const size_t off = tokenOffset(tok);
    if ((off + expectedLength) > src.count) {
        return false;
    }
    uint64_t packed = 0;
    for (size_t k = 0; k < expectedLength; ++k) {
        packed = (packed | (((uint64_t)(src.ptr[(off + k)])) << (((uint64_t)(k)) * 8)));
    }
    return (packed == expected);
}

AL_INTERNAL bool isWordInvariant(al_span_u8 src, uint64_t tok) {
    if ((tokenKind(tok) != 25) || (tokenLength(tok) != 9)) {
        return false;
    }
    const size_t off = tokenOffset(tok);
    if ((off + 9) > src.count) {
        return false;
    }
    uint64_t p8 = 0;
    for (size_t k = 0; k < 8; ++k) {
        p8 = (p8 | (((uint64_t)(src.ptr[(off + k)])) << (((uint64_t)(k)) * 8)));
    }
    return ((p8 == 7953754356895346281ULL) && (src.ptr[(off + 8)] == 116));
}

AL_INTERNAL bool ModuleChecker__isWordDeclassify(al_span_u8 src, uint64_t tok) {
    if ((tokenKind(tok) != 25) || (tokenLength(tok) != 10)) {
        return false;
    }
    const size_t off = tokenOffset(tok);
    if ((off + 10) > src.count) {
        return false;
    }
    uint64_t p8 = 0;
    for (size_t k = 0; k < 8; ++k) {
        p8 = (p8 | (((uint64_t)(src.ptr[(off + k)])) << (((uint64_t)(k)) * 8)));
    }
    return (((p8 == 7598543858571634020ULL) && (src.ptr[(off + 8)] == 102)) && (src.ptr[(off + 9)] == 121));
}

AL_INTERNAL bool ModuleChecker__isLinearTypeName(al_span_u8 src, uint64_t tok) {
    return (isWord(src, tok, 418463969857ULL, 5) || isWord(src, tok, 127978942197587ULL, 6));
}

AL_INTERNAL bool ModuleChecker__isFreeContainerName(al_span_u8 src, uint64_t tok) {
    return (isWord(src, tok, 418463969857ULL, 5) || isWord(src, tok, 110386873460819ULL, 6));
}

AL_INTERNAL size_t ModuleChecker__skipBalanced(al_span_u64 tokens, size_t start, uint8_t openK, uint8_t closeK) {
    const size_t n = tokens.count;
    if ((start >= n) || (tokenKind(tokens.ptr[start]) != openK)) {
        return start;
    }
    size_t i = (start + 1);
    size_t depth = 1;
    while ((i < n) && (depth > 0)) {
        const uint8_t k = tokenKind(tokens.ptr[i]);
        if (k == openK) {
            depth += 1;
        } else {
            if (k == closeK) {
                depth -= 1;
            }
        }
        i += 1;
    }
    return i;
}

AL_INTERNAL uint64_t ModuleChecker__auditSpecEffects(al_span_u8 src, al_span_u64 tokens, size_t bracePosition, uint64_t policy, al_span_u8 divideFlag) {
    const size_t end = ModuleChecker__skipBalanced(tokens, bracePosition, 33, 34);
    for (size_t s = (bracePosition + 1); s < end; ++s) {
        if ((policy == 3) && isWord(src, tokens.ptr[s], 111490396024437ULL, 6)) {
            return 2;
        }
        if (isWord(src, tokens.ptr[s], 7760228, 3)) {
            divideFlag.ptr[3] = 1;
        }
    }
    return 0;
}

AL_INTERNAL bool ModuleChecker__isDeclarationBoundary(uint8_t k) {
    return ((k == 34) || ((k >= 3) && (k <= 7)));
}

AL_INTERNAL size_t ModuleChecker__findFunSpecOrBody(al_span_u8 src, al_span_u64 tokens, size_t start) {
    const size_t n = tokens.count;
    size_t j = start;
    if ((j < n) && (tokenKind(tokens.ptr[j]) == 45)) {
        j = ModuleChecker__skipBalanced(tokens, j, 45, 46);
    }
    if ((j < n) && (tokenKind(tokens.ptr[j]) == 35)) {
        j = ModuleChecker__skipBalanced(tokens, j, 35, 36);
    }
    while (((j < n) && (tokenKind(tokens.ptr[j]) != 33)) && (!(isWord(src, tokens.ptr[j], 1667592307, 4)))) {
        if (ModuleChecker__isDeclarationBoundary(tokenKind(tokens.ptr[j]))) {
            return n;
        }
        j += 1;
    }
    return j;
}

AL_INTERNAL uint64_t ModuleChecker__auditPublicFun(al_span_u8 src, al_span_u64 tokens, size_t pos, uint64_t policy, uint64_t isSeam, al_span_u8 divideFlag) {
    const size_t n = tokens.count;
    if (((isSeam != 0) && ((pos + 3) < n)) && (tokenKind(tokens.ptr[(pos + 3)]) == 45)) {
        return 3;
    }
    const size_t j = ModuleChecker__findFunSpecOrBody(src, tokens, (pos + 3));
    const bool hasSpec = ((j < n) && isWord(src, tokens.ptr[j], 1667592307, 4));
    if ((policy >= 2) && (!(hasSpec))) {
        return 1;
    }
    if ((hasSpec && ((j + 1) < n)) && (tokenKind(tokens.ptr[(j + 1)]) == 33)) {
        return ModuleChecker__auditSpecEffects(src, tokens, (j + 1), policy, divideFlag);
    }
    return 0;
}

AL_INTERNAL bool ModuleChecker__hasLoopLimit(al_span_u8 src, al_span_u64 tokens, size_t pos) {
    const size_t n = tokens.count;
    if ((((pos + 2) < n) && (tokenKind(tokens.ptr[(pos + 1)]) == 25)) && (tokenKind(tokens.ptr[(pos + 2)]) == 20)) {
        return true;
    }
    size_t j = (pos + 1);
    while ((j < n) && (tokenKind(tokens.ptr[j]) != 33)) {
        if (isWord(src, tokens.ptr[j], 499984984428ULL, 5)) {
            return true;
        }
        j += 1;
    }
    return false;
}

AL_INTERNAL uint64_t ModuleChecker__checkTokenSafety(al_span_u8 src, al_span_u64 tokens, size_t i, bool inSpec) {
    const size_t n = tokens.count;
    const uint64_t t = tokens.ptr[i];
    if ((ModuleChecker__isFreeContainerName(src, t) && ((i + 2) < n)) && (tokenKind(tokens.ptr[(i + 1)]) == 45)) {
        if (ModuleChecker__isLinearTypeName(src, tokens.ptr[(i + 2)])) {
            return 4;
        }
    }
    if (((!(inSpec)) && isWord(src, t, 32760384559932786ULL, 7)) && ((i + 2) < n)) {
        if ((tokenKind(tokens.ptr[(i + 1)]) == 42) && ModuleChecker__isWordDeclassify(src, tokens.ptr[(i + 2)])) {
            return 5;
        }
    }
    return 0;
}

AL_INTERNAL void ModuleChecker__enterSpecIfNeeded(al_span_u8 src, al_span_u64 tokens, size_t i, al_span_u8 state) {
    if ((isWord(src, tokens.ptr[i], 1667592307, 4) && ((i + 1) < tokens.count)) && (tokenKind(tokens.ptr[(i + 1)]) == 33)) {
        state.ptr[1] = 1;
        state.ptr[2] = (state.ptr[0] + 1);
    }
}

AL_INTERNAL uint64_t ModuleChecker__checkStep(al_span_u8 src, al_span_u64 tokens, size_t i, al_span_u64 meta, al_span_u8 state) {
    const uint8_t k = tokenKind(tokens.ptr[i]);
    const uint64_t err = ModuleChecker__checkTokenSafety(src, tokens, i, (state.ptr[1] != 0));
    if (err != 0) {
        return err;
    }
    if ((((state.ptr[0] == 0) && (k == 3)) && ((i + 1) < tokens.count)) && (tokenKind(tokens.ptr[(i + 1)]) == 4)) {
        const uint64_t functionError = ModuleChecker__auditPublicFun(src, tokens, i, meta.ptr[0], meta.ptr[1], state);
        if (functionError != 0) {
            return functionError;
        }
    }
    ModuleChecker__enterSpecIfNeeded(src, tokens, i, state);
    if ((((k == 16) && (meta.ptr[0] >= 1)) && (state.ptr[3] == 0)) && (!(ModuleChecker__hasLoopLimit(src, tokens, i)))) {
        return 6;
    }
    return 0;
}

AL_INTERNAL uint64_t ModuleChecker__check(al_span_u8 src, al_span_u64 tokens, al_span_u64 meta, al_span_u8 state) {
    const size_t n = tokens.count;
    state.ptr[0] = 0;
    state.ptr[1] = 0;
    state.ptr[2] = 0;
    state.ptr[3] = 0;
    for (size_t i = 0; i < n; ++i) {
        const uint8_t k = tokenKind(tokens.ptr[i]);
        if (k == 0) {
            break;
        }
        if (k == 33) {
            state.ptr[0] = (state.ptr[0] + 1);
            continue;
        }
        if (k == 34) {
            state.ptr[0] = (((state.ptr[0] > 0)) ? ((state.ptr[0] - 1)) : (0));
            if ((state.ptr[1] != 0) && (state.ptr[0] < state.ptr[2])) {
                state.ptr[1] = 0;
            }
            if (state.ptr[0] == 0) {
                state.ptr[3] = 0;
            }
            continue;
        }
        const uint64_t stepError = ModuleChecker__checkStep(src, tokens, i, meta, state);
        if (stepError != 0) {
            return stepError;
        }
    }
    return 0;
}

AL_INTERNAL uint64_t al_check_module(al_span_u8 src, al_span_u64 tokens, al_span_u64 meta, al_span_u8 state) {
    return ModuleChecker__check(src, tokens, meta, state);
}

AL_INTERNAL size_t SelfHostLinter__maximumFileLines(void) {
    return 350;
}

AL_INTERNAL size_t SelfHostLinter__maxFunctionLines(void) {
    return 80;
}

AL_INTERNAL size_t SelfHostLinter__maximumParameters(void) {
    return 12;
}

AL_INTERNAL size_t SelfHostLinter__maxComplexity(void) {
    return 12;
}

AL_INTERNAL bool SelfHostLinter__isBranchToken(uint8_t kind) {
    return (((((kind == 14) || (kind == 16)) || (kind == 44)) || (kind == 66)) || (kind == 68));
}

AL_INTERNAL bool SelfHostLinter__isOpenDelimiter(uint8_t kind) {
    return (((kind == 35) || (kind == 37)) || (kind == 45));
}

AL_INTERNAL bool SelfHostLinter__isCloseDelimiter(uint8_t kind) {
    return (((kind == 36) || (kind == 38)) || (kind == 46));
}

AL_INTERNAL size_t SelfHostLinter__countLinesIn(al_span_u8 src, size_t start, size_t end) {
    const size_t hi = (((end <= src.count)) ? (end) : (src.count));
    const size_t lo = (((start <= hi)) ? (start) : (hi));
    size_t lines = 1;
    for (size_t i = lo; i < hi; ++i) {
        if (src.ptr[i] == 10) {
            lines += 1;
        }
    }
    return lines;
}

AL_INTERNAL size_t SelfHostLinter__countParameters(al_span_u64 tokens, size_t lparenIndex) {
    const size_t n = tokens.count;
    if (((lparenIndex + 1) >= n) || (tokenKind(tokens.ptr[lparenIndex]) != 35)) {
        return 0;
    }
    if (tokenKind(tokens.ptr[(lparenIndex + 1)]) == 36) {
        return 0;
    }
    const size_t end = ModuleChecker__skipBalanced(tokens, lparenIndex, 35, 36);
    size_t depth = 0;
    size_t params = 1;
    for (size_t i = (lparenIndex + 1); i < end; ++i) {
        const uint8_t k = tokenKind(tokens.ptr[i]);
        if (SelfHostLinter__isOpenDelimiter(k)) {
            depth += 1;
        } else {
            if (SelfHostLinter__isCloseDelimiter(k) && (depth > 0)) {
                depth -= 1;
            } else {
                if ((((k == 39) && (depth == 0)) && ((i + 1) < end)) && (tokenKind(tokens.ptr[(i + 1)]) != 36)) {
                    params += 1;
                }
            }
        }
    }
    return params;
}

AL_INTERNAL size_t SelfHostLinter__measureComplexity(al_span_u64 tokens, size_t start, size_t end) {
    const size_t hi = (((end <= tokens.count)) ? (end) : (tokens.count));
    size_t score = 1;
    for (size_t i = start; i < hi; ++i) {
        if (SelfHostLinter__isBranchToken(tokenKind(tokens.ptr[i]))) {
            score += 1;
        }
    }
    return score;
}

AL_INTERNAL bool SelfHostLinter__hasRedundantTotal(al_span_u8 src, al_span_u64 tokens, size_t bracePosition) {
    const size_t end = ModuleChecker__skipBalanced(tokens, bracePosition, 33, 34);
    size_t i = (bracePosition + 1);
    while ((i + 1) < end) {
        const bool isEff = isWord(src, tokens.ptr[i], 32497592573519461ULL, 7);
        const bool isTot = isWord(src, tokens.ptr[(i + 1)], 465491488628ULL, 5);
        if (isEff && isTot) {
            return true;
        }
        i += 1;
    }
    return false;
}

AL_INTERNAL uint64_t SelfHostLinter__auditBodyWith(al_span_u8 src, al_span_u64 tokens, size_t bracePosition, size_t maximumFunctionLines, size_t maximumComplexity) {
    const size_t n = tokens.count;
    if ((bracePosition >= n) || (tokenKind(tokens.ptr[bracePosition]) != 33)) {
        return 0;
    }
    const size_t bodyEnd = ModuleChecker__skipBalanced(tokens, bracePosition, 33, 34);
    if ((bodyEnd <= bracePosition) || (bodyEnd > n)) {
        return 0;
    }
    uint64_t mask = 0;
    const size_t bStart = tokenOffset(tokens.ptr[bracePosition]);
    const size_t bEnd = tokenOffset(tokens.ptr[(bodyEnd - 1)]);
    if (SelfHostLinter__countLinesIn(src, bStart, bEnd) > maximumFunctionLines) {
        mask = (mask | 8);
    }
    if (SelfHostLinter__measureComplexity(tokens, bracePosition, bodyEnd) > maximumComplexity) {
        mask = (mask | 16);
    }
    return mask;
}

AL_INTERNAL uint64_t SelfHostLinter__auditFunctionWith(al_span_u8 src, al_span_u64 tokens, size_t funPosition, size_t maximumFunctionLines, size_t maximumComplexity, bool checkTotal) {
    const size_t n = tokens.count;
    uint64_t mask = 0;
    size_t j = (funPosition + 2);
    if ((j < n) && (tokenKind(tokens.ptr[j]) == 45)) {
        j = ModuleChecker__skipBalanced(tokens, j, 45, 46);
    }
    if ((j < n) && (tokenKind(tokens.ptr[j]) == 35)) {
        if (SelfHostLinter__countParameters(tokens, j) > SelfHostLinter__maximumParameters()) {
            mask = (mask | 4);
        }
        j = ModuleChecker__skipBalanced(tokens, j, 35, 36);
    }
    j = ModuleChecker__findFunSpecOrBody(src, tokens, j);
    if ((j < n) && isWord(src, tokens.ptr[j], 1667592307, 4)) {
        if (((j + 1) < n) && (tokenKind(tokens.ptr[(j + 1)]) == 33)) {
            if (checkTotal && SelfHostLinter__hasRedundantTotal(src, tokens, (j + 1))) {
                mask = (mask | 2);
            }
            j = ModuleChecker__skipBalanced(tokens, (j + 1), 33, 34);
        }
    }
    return (mask | SelfHostLinter__auditBodyWith(src, tokens, j, maximumFunctionLines, maximumComplexity));
}

AL_INTERNAL bool SelfHostLinter__startsWith3(al_span_u8 src, size_t off, size_t length, uint8_t b0, uint8_t b1, uint8_t b2) {
    return ((((length >= 3) && (src.ptr[off] == b0)) && (src.ptr[(off + 1)] == b1)) && (src.ptr[(off + 2)] == b2));
}

AL_INTERNAL bool SelfHostLinter__isExemptPrefix(al_span_u8 src, size_t off, size_t length) {
    if (src.ptr[off] == 95) {
        return true;
    }
    if (SelfHostLinter__startsWith3(src, off, length, 97, 108, 95)) {
        return true;
    }
    if (SelfHostLinter__startsWith3(src, off, length, 111, 112, 95)) {
        return true;
    }
    return (((length >= 4) && SelfHostLinter__startsWith3(src, off, length, 97, 108, 49)) && (src.ptr[(off + 3)] == 95));
}

AL_INTERNAL bool SelfHostLinter__isSnakeCaseIdentifier(al_span_u8 src, uint64_t token) {
    if (tokenKind(token) != 25) {
        return false;
    }
    const size_t off = tokenOffset(token);
    const size_t length = tokenLength(token);
    if ((length < 2) || ((off + length) > src.count)) {
        return false;
    }
    if (SelfHostLinter__isExemptPrefix(src, off, length)) {
        return false;
    }
    for (size_t index = 1; index < length; ++index) {
        if (src.ptr[(off + index)] == 95) {
            return true;
        }
    }
    return false;
}

AL_INTERNAL bool SelfHostLinter__hasSnakeCaseDecl(al_span_u8 src, al_span_u64 tokens, size_t index) {
    const uint8_t kind = tokenKind(tokens.ptr[index]);
    if ((((kind != 4) && (kind != 8)) && (kind != 11)) && (kind != 12)) {
        return false;
    }
    if ((index + 1) >= tokens.count) {
        return false;
    }
    if (((kind == 4) && (index > 0)) && isWord(src, tokens.ptr[(index - 1)], 111559249781102ULL, 6)) {
        return false;
    }
    return SelfHostLinter__isSnakeCaseIdentifier(src, tokens.ptr[(index + 1)]);
}

AL_INTERNAL uint64_t SelfHostLinter__lintModuleWith(al_span_u8 src, al_span_u64 tokens, size_t maximumFileLines, size_t maximumFunctionLines, size_t maximumComplexity, bool checkTotal) {
    uint64_t mask = 0;
    if (SelfHostLinter__countLinesIn(src, 0, src.count) > maximumFileLines) {
        mask = (mask | 1);
    }
    const size_t n = tokens.count;
    for (size_t i = 0; i < n; ++i) {
        if (SelfHostLinter__hasSnakeCaseDecl(src, tokens, i)) {
            mask = (mask | 32);
        }
        const bool isNative = ((i > 0) && isWord(src, tokens.ptr[(i - 1)], 111559249781102ULL, 6));
        if ((tokenKind(tokens.ptr[i]) == 4) && (!(isNative))) {
            mask = (mask | SelfHostLinter__auditFunctionWith(src, tokens, i, maximumFunctionLines, maximumComplexity, checkTotal));
        }
    }
    return mask;
}

AL_INTERNAL uint64_t SelfHostLinter__lintModule(al_span_u8 src, al_span_u64 tokens) {
    return SelfHostLinter__lintModuleWith(src, tokens, SelfHostLinter__maximumFileLines(), SelfHostLinter__maxFunctionLines(), SelfHostLinter__maxComplexity(), true);
}

AL_INTERNAL uint64_t al_lint_module(al_span_u8 src, al_span_u64 tokens) {
    return SelfHostLinter__lintModule(src, tokens);
}

uint64_t al_lint_module_with_limits(al_span_u8 src, al_span_u64 tokens, size_t maximumFileLines, size_t maximumFunctionLines, size_t maximumComplexity, bool checkTotal) {
    return SelfHostLinter__lintModuleWith(src, tokens, maximumFileLines, maximumFunctionLines, maximumComplexity, checkTotal);
}

AL_INTERNAL bool SelfHostGraph__isDag(size_t visited, size_t nodeCount2) {
    return (visited == nodeCount2);
}

AL_INTERNAL size_t SelfHostGraph__popZeroIndegree(al_span_u32 indeg, al_span_u8 visited, size_t nodeCount2) {
    for (size_t u = 0; u < nodeCount2; ++u) {
        if ((((u < indeg.count) && (u < visited.count)) && (visited.ptr[u] == 0)) && (indeg.ptr[u] == 0)) {
            return u;
        }
    }
    return nodeCount2;
}

AL_INTERNAL void SelfHostGraph__releaseDependents(size_t u, al_span_u32 rowPointer, al_span_u32 colIndex, size_t nodeCount2, al_span_u32 indeg) {
    if ((u + 1) >= rowPointer.count) {
        return;
    }
    const size_t start = ((size_t)(rowPointer.ptr[u]));
    const size_t end = ((size_t)(rowPointer.ptr[(u + 1)]));
    if ((start > end) || (end > colIndex.count)) {
        return;
    }
    for (size_t e = start; e < end; ++e) {
        const size_t v = ((size_t)(colIndex.ptr[e]));
        if (((v < nodeCount2) && (v < indeg.count)) && (indeg.ptr[v] > 0)) {
            indeg.ptr[v] = (indeg.ptr[v] - 1);
        }
    }
}

AL_INTERNAL void SelfHostGraph__initializeIndegrees(size_t nodeCount2, al_span_u32 rowPointer, al_span_u32 colIndex, al_span_u32 indeg) {
    for (size_t u = 0; u < nodeCount2; ++u) {
        if ((u + 1) >= rowPointer.count) {
            continue;
        }
        const size_t start = ((size_t)(rowPointer.ptr[u]));
        const size_t end = ((size_t)(rowPointer.ptr[(u + 1)]));
        if ((start > end) || (end > colIndex.count)) {
            continue;
        }
        for (size_t e = start; e < end; ++e) {
            const size_t v = ((size_t)(colIndex.ptr[e]));
            if (v < nodeCount2) {
                indeg.ptr[v] = (indeg.ptr[v] + 1);
            }
        }
    }
}

AL_INTERNAL size_t SelfHostGraph__kahnTopoSort(size_t nodeCount2, al_span_u32 rowPointer, al_span_u32 colIndex, al_span_u32 indeg, al_span_u8 visited, al_span_u32 outputOrder) {
    if (((nodeCount2 > indeg.count) || (nodeCount2 > visited.count)) || (nodeCount2 > outputOrder.count)) {
        return 0;
    }
    for (size_t i = 0; i < nodeCount2; ++i) {
        indeg.ptr[i] = 0;
        visited.ptr[i] = 0;
    }
    SelfHostGraph__initializeIndegrees(nodeCount2, rowPointer, colIndex, indeg);
    size_t written = 0;
    for (size_t _step = 0; _step < nodeCount2; ++_step) {
        const size_t nextU = SelfHostGraph__popZeroIndegree(indeg, visited, nodeCount2);
        if (nextU >= nodeCount2) {
            return written;
        }
        visited.ptr[nextU] = 1;
        outputOrder.ptr[written] = ((uint32_t)(nextU));
        written += 1;
        SelfHostGraph__releaseDependents(nextU, rowPointer, colIndex, nodeCount2, indeg);
    }
    return written;
}

size_t al_graph_kahn_sort(size_t nodeCount2, al_span_u32 rowPointer, al_span_u32 colIndex, al_span_u32 indeg, al_span_u8 visited, al_span_u32 outputOrder) {
    return SelfHostGraph__kahnTopoSort(nodeCount2, rowPointer, colIndex, indeg, visited, outputOrder);
}

AL_INTERNAL uint32_t CfgAnalysis__undef(void) {
    return 4294967295ULL;
}

AL_INTERNAL uint32_t CfgAnalysis__intersect(uint32_t firstInput, uint32_t secondInput, al_span_u32 idom, al_span_u32 rpoPositions, size_t n) {
    uint32_t f1 = firstInput;
    uint32_t f2 = secondInput;
    for (size_t _ = 0; _ < 4096; ++_) {
        if (((f1 == f2) || (((size_t)(f1)) >= n)) || (((size_t)(f2)) >= n)) {
            break;
        }
        const uint32_t p1 = rpoPositions.ptr[((size_t)(f1))];
        const uint32_t p2 = rpoPositions.ptr[((size_t)(f2))];
        if (p1 > p2) {
            const uint32_t nxt = idom.ptr[((size_t)(f1))];
            if ((nxt == f1) || (((size_t)(nxt)) >= n)) {
                break;
            }
            f1 = nxt;
        } else {
            if (p2 > p1) {
                const uint32_t nxt = idom.ptr[((size_t)(f2))];
                if ((nxt == f2) || (((size_t)(nxt)) >= n)) {
                    break;
                }
                f2 = nxt;
            } else {
                break;
            }
        }
    }
    return f1;
}

AL_INTERNAL uint32_t CfgAnalysis__joinPredecessorDominators(size_t b, size_t blockCount, al_span_u32 predecessorOffsets, al_span_u32 predecessorColumns, al_span_u32 idom, al_span_u32 rpoPositions) {
    const uint32_t nil = CfgAnalysis__undef();
    const size_t lo = ((size_t)(predecessorOffsets.ptr[b]));
    const size_t hi = ((size_t)(predecessorOffsets.ptr[(b + 1)]));
    if ((lo > hi) || (hi > predecessorColumns.count)) {
        return nil;
    }
    uint32_t newDominator = nil;
    for (size_t e = lo; e < hi; ++e) {
        const uint32_t p = predecessorColumns.ptr[e];
        if ((((size_t)(p)) < blockCount) && (idom.ptr[((size_t)(p))] != nil)) {
            newDominator = (((newDominator == nil)) ? (p) : (CfgAnalysis__intersect(p, newDominator, idom, rpoPositions, blockCount)));
        }
    }
    return newDominator;
}

AL_INTERNAL uint32_t CfgAnalysis__computeImmediateDominators(size_t blockCount, al_span_u32 predecessorOffsets, al_span_u32 predecessorColumns, al_span_u32 rpoOrder, al_span_u32 rpoPositions, al_span_u32 idom) {
    if (blockCount == 0) {
        return 0;
    }
    const uint32_t nil = CfgAnalysis__undef();
    for (size_t i = 0; i < blockCount; ++i) {
        idom.ptr[i] = nil;
    }
    const uint32_t entry = rpoOrder.ptr[0];
    if (((size_t)(entry)) < blockCount) {
        idom.ptr[((size_t)(entry))] = entry;
    }
    uint32_t iters = 0;
    for (size_t _ = 0; _ < 64; ++_) {
        bool changed = false;
        iters = (iters + 1);
        for (size_t ri = 1; ri < blockCount; ++ri) {
            const uint32_t b = rpoOrder.ptr[ri];
            if (((size_t)(b)) >= blockCount) {
                continue;
            }
            const uint32_t newDominator = CfgAnalysis__joinPredecessorDominators(((size_t)(b)), blockCount, predecessorOffsets, predecessorColumns, idom, rpoPositions);
            if ((newDominator != nil) && (idom.ptr[((size_t)(b))] != newDominator)) {
                idom.ptr[((size_t)(b))] = newDominator;
                changed = true;
            }
        }
        if ((!(changed))) {
            break;
        }
    }
    return iters;
}

AL_INTERNAL uint32_t CfgAnalysis__computeLiveness(size_t blockCount, al_span_u32 successorOffsets, al_span_u32 successorColumns, al_span_u64 useMasks, al_span_u64 definitionMasks, al_span_u64 liveIn, al_span_u64 liveOut) {
    for (size_t b = 0; b < blockCount; ++b) {
        liveIn.ptr[b] = useMasks.ptr[b];
        liveOut.ptr[b] = 0;
    }
    uint32_t iters = 0;
    for (size_t _ = 0; _ < 64; ++_) {
        bool changed = false;
        iters = (iters + 1);
        for (size_t k = 0; k < blockCount; ++k) {
            const size_t b = ((blockCount - 1) - k);
            const size_t lo = ((size_t)(successorOffsets.ptr[b]));
            const size_t hi = ((size_t)(successorOffsets.ptr[(b + 1)]));
            uint64_t outMask = 0;
            if ((lo <= hi) && (hi <= successorColumns.count)) {
                for (size_t e = lo; e < hi; ++e) {
                    const size_t s = ((size_t)(successorColumns.ptr[e]));
                    if (s < blockCount) {
                        outMask = (outMask | liveIn.ptr[s]);
                    }
                }
            }
            const uint64_t inMask = (useMasks.ptr[b] | (outMask & (definitionMasks.ptr[b] ^ -1)));
            if ((outMask != liveOut.ptr[b]) || (inMask != liveIn.ptr[b])) {
                liveOut.ptr[b] = outMask;
                liveIn.ptr[b] = inMask;
                changed = true;
            }
        }
        if ((!(changed))) {
            break;
        }
    }
    return iters;
}

AL_INTERNAL bool CfgAnalysis__propagateHeldSuccessors(size_t b, size_t blockCount, uint64_t heldOutValue, al_span_u32 successorOffsets, al_span_u32 successorColumns, al_span_u64 heldIn) {
    const size_t lo = ((size_t)(successorOffsets.ptr[b]));
    const size_t hi = ((size_t)(successorOffsets.ptr[(b + 1)]));
    if ((lo > hi) || (hi > successorColumns.count)) {
        return false;
    }
    bool changed = false;
    for (size_t e = lo; e < hi; ++e) {
        const size_t s = ((size_t)(successorColumns.ptr[e]));
        if (s < blockCount) {
            const uint64_t nextIn = (heldIn.ptr[s] | heldOutValue);
            if (nextIn != heldIn.ptr[s]) {
                heldIn.ptr[s] = nextIn;
                changed = true;
            }
        }
    }
    return changed;
}

AL_INTERNAL uint64_t CfgAnalysis__computeHeldExits(size_t blockCount, al_span_u32 successorOffsets, al_span_u32 successorColumns, al_span_u64 generateMasks, al_span_u64 killMasks, al_span_u8 exitFlags, al_span_u64 heldIn, al_span_u64 heldOut) {
    for (size_t b = 0; b < blockCount; ++b) {
        heldIn.ptr[b] = 0;
        heldOut.ptr[b] = generateMasks.ptr[b];
    }
    for (size_t _ = 0; _ < 64; ++_) {
        bool changed = false;
        for (size_t b = 0; b < blockCount; ++b) {
            const uint64_t heldOutValue = ((heldIn.ptr[b] & (killMasks.ptr[b] ^ -1)) | generateMasks.ptr[b]);
            if (heldOutValue != heldOut.ptr[b]) {
                heldOut.ptr[b] = heldOutValue;
                changed = true;
            }
            if (CfgAnalysis__propagateHeldSuccessors(b, blockCount, heldOutValue, successorOffsets, successorColumns, heldIn)) {
                changed = true;
            }
        }
        if ((!(changed))) {
            break;
        }
    }
    uint64_t leaked = 0;
    for (size_t b = 0; b < blockCount; ++b) {
        if (exitFlags.ptr[b] != 0) {
            leaked = (leaked | heldOut.ptr[b]);
        }
    }
    return leaked;
}

uint32_t al_cfg_dominators(size_t blockCount, al_span_u32 predecessorOffsets, al_span_u32 predecessorColumns, al_span_u32 rpoOrder, al_span_u32 rpoPositions, al_span_u32 idom) {
    return CfgAnalysis__computeImmediateDominators(blockCount, predecessorOffsets, predecessorColumns, rpoOrder, rpoPositions, idom);
}

uint32_t al_cfg_liveness(size_t blockCount, al_span_u32 successorOffsets, al_span_u32 successorColumns, al_span_u64 useMasks, al_span_u64 definitionMasks, al_span_u64 liveIn, al_span_u64 liveOut) {
    return CfgAnalysis__computeLiveness(blockCount, successorOffsets, successorColumns, useMasks, definitionMasks, liveIn, liveOut);
}

uint64_t al_cfg_held_exits(size_t blockCount, al_span_u32 successorOffsets, al_span_u32 successorColumns, al_span_u64 generateMasks, al_span_u64 killMasks, al_span_u8 exitFlags, al_span_u64 heldIn, al_span_u64 heldOut) {
    return CfgAnalysis__computeHeldExits(blockCount, successorOffsets, successorColumns, generateMasks, killMasks, exitFlags, heldIn, heldOut);
}

AL_INTERNAL uint32_t DeadCodeKernel__none(void) {
    return 4294967295ULL;
}

AL_INTERNAL size_t DeadCodeKernel__expandBreadthFirst(size_t u, size_t n, al_span_u32 rowOffsets, al_span_u32 columnIndices, uint8_t level, size_t tailInput, al_span_u32 queue, al_span_u8 status) {
    size_t tail = tailInput;
    const size_t lo = ((size_t)(rowOffsets.ptr[u]));
    const size_t hi = ((size_t)(rowOffsets.ptr[(u + 1)]));
    if ((lo > hi) || (hi > columnIndices.count)) {
        return tail;
    }
    for (size_t e = lo; e < hi; ++e) {
        const size_t v = ((size_t)(columnIndices.ptr[e]));
        if (((v < n) && (status.ptr[v] < level)) && (tail < n)) {
            status.ptr[v] = level;
            queue.ptr[tail] = ((uint32_t)(v));
            tail = (tail + 1);
        }
    }
    return tail;
}

AL_INTERNAL size_t DeadCodeKernel__breadthFirstMark(size_t n, al_span_u32 rowOffsets, al_span_u32 columnIndices, al_span_u8 rootFlags, uint8_t mask, uint8_t level, al_span_u32 queue, al_span_u8 status) {
    size_t tail = 0;
    for (size_t i = 0; i < n; ++i) {
        if ((((rootFlags.ptr[i] & mask) != 0) && (status.ptr[i] < level)) && (tail < n)) {
            status.ptr[i] = level;
            queue.ptr[tail] = ((uint32_t)(i));
            tail = (tail + 1);
        }
    }
    size_t head = 0;
    for (size_t _ = 0; _ < n; ++_) {
        if (head >= tail) {
            break;
        }
        const size_t u = ((size_t)(queue.ptr[head]));
        head = (head + 1);
        if (u < n) {
            tail = DeadCodeKernel__expandBreadthFirst(u, n, rowOffsets, columnIndices, level, tail, queue, status);
        }
    }
    return tail;
}

AL_INTERNAL size_t DeadCodeKernel__leveledReachability(size_t n, al_span_u32 rowOffsets, al_span_u32 columnIndices, al_span_u8 rootFlags, al_span_u32 queue, al_span_u8 status) {
    for (size_t i = 0; i < n; ++i) {
        status.ptr[i] = 0;
    }
    const size_t _p = DeadCodeKernel__breadthFirstMark(n, rowOffsets, columnIndices, rootFlags, 1, 2, queue, status);
    (void)_p;
    const size_t _t = DeadCodeKernel__breadthFirstMark(n, rowOffsets, columnIndices, rootFlags, 2, 1, queue, status);
    (void)_t;
    size_t deadCount = 0;
    for (size_t i = 0; i < n; ++i) {
        if (status.ptr[i] == 0) {
            deadCount = (deadCount + 1);
        }
    }
    return deadCount;
}

AL_INTERNAL void DeadCodeKernel__assignCluster(size_t n, size_t seed, al_span_u32 rowOffsets, al_span_u32 columnIndices, al_span_u8 status, uint8_t targetStatus, al_span_u32 queue, al_span_u32 groupRoots) {
    const uint32_t nil = DeadCodeKernel__none();
    groupRoots.ptr[seed] = ((uint32_t)(seed));
    queue.ptr[0] = ((uint32_t)(seed));
    size_t head = 0;
    size_t tail = 1;
    for (size_t _ = 0; _ < n; ++_) {
        if ((head >= tail) || (head >= n)) {
            break;
        }
        const size_t u = ((size_t)(queue.ptr[head]));
        head = (head + 1);
        if (u >= n) {
            continue;
        }
        const size_t lo = ((size_t)(rowOffsets.ptr[u]));
        const size_t hi = ((size_t)(rowOffsets.ptr[(u + 1)]));
        if ((lo > hi) || (hi > columnIndices.count)) {
            continue;
        }
        for (size_t e = lo; e < hi; ++e) {
            const size_t v = ((size_t)(columnIndices.ptr[e]));
            if ((((v < n) && (status.ptr[v] == targetStatus)) && (groupRoots.ptr[v] == nil)) && (tail < n)) {
                groupRoots.ptr[v] = ((uint32_t)(seed));
                queue.ptr[tail] = ((uint32_t)(v));
                tail = (tail + 1);
            }
        }
    }
}

AL_INTERNAL void DeadCodeKernel__computeSubgraphInDegree(size_t n, al_span_u32 rowOffsets, al_span_u32 columnIndices, al_span_u8 status, uint8_t targetStatus, al_span_u32 inDegree) {
    for (size_t i = 0; i < n; ++i) {
        inDegree.ptr[i] = 0;
    }
    for (size_t u = 0; u < n; ++u) {
        if (status.ptr[u] != targetStatus) {
            continue;
        }
        const size_t lo = ((size_t)(rowOffsets.ptr[u]));
        const size_t hi = ((size_t)(rowOffsets.ptr[(u + 1)]));
        if ((lo > hi) || (hi > columnIndices.count)) {
            continue;
        }
        for (size_t e = lo; e < hi; ++e) {
            const size_t v = ((size_t)(columnIndices.ptr[e]));
            if (((v < n) && (v != u)) && (status.ptr[v] == targetStatus)) {
                inDegree.ptr[v] = (inDegree.ptr[v] + 1);
            }
        }
    }
}

AL_INTERNAL size_t DeadCodeKernel__deadGroupRoots(size_t n, al_span_u32 rowOffsets, al_span_u32 columnIndices, al_span_u8 status, uint8_t targetStatus, al_span_u32 inDegree, al_span_u32 queue, al_span_u32 groupRoots) {
    const uint32_t nil = DeadCodeKernel__none();
    for (size_t i = 0; i < n; ++i) {
        groupRoots.ptr[i] = nil;
    }
    DeadCodeKernel__computeSubgraphInDegree(n, rowOffsets, columnIndices, status, targetStatus, inDegree);
    size_t roots = 0;
    for (size_t i = 0; i < n; ++i) {
        if ((((status.ptr[i] == targetStatus) && (inDegree.ptr[i] == 0)) && (groupRoots.ptr[i] == nil)) && (roots < n)) {
            DeadCodeKernel__assignCluster(n, i, rowOffsets, columnIndices, status, targetStatus, queue, groupRoots);
            roots = (roots + 1);
        }
    }
    for (size_t i = 0; i < n; ++i) {
        if (((status.ptr[i] == targetStatus) && (groupRoots.ptr[i] == nil)) && (roots < n)) {
            DeadCodeKernel__assignCluster(n, i, rowOffsets, columnIndices, status, targetStatus, queue, groupRoots);
            roots = (roots + 1);
        }
    }
    return roots;
}

size_t al_dead_leveled_reach(size_t n, al_span_u32 rowOffsets, al_span_u32 columnIndices, al_span_u8 rootFlags, al_span_u32 queue, al_span_u8 status) {
    return DeadCodeKernel__leveledReachability(n, rowOffsets, columnIndices, rootFlags, queue, status);
}

size_t al_dead_group_roots(size_t n, al_span_u32 rowOffsets, al_span_u32 columnIndices, al_span_u8 status, uint8_t targetStatus, al_span_u32 inDegree, al_span_u32 queue, al_span_u32 groupRoots) {
    return DeadCodeKernel__deadGroupRoots(n, rowOffsets, columnIndices, status, targetStatus, inDegree, queue, groupRoots);
}

AL_INTERNAL uint32_t CloneKernel__sentinelBase(void) {
    return 2147418112;
}

AL_INTERNAL uint32_t CloneKernel__normalizedIdentifier(void) {
    return 1879048193;
}

AL_INTERNAL uint32_t CloneKernel__normalizedNumber(void) {
    return 1879048194;
}

AL_INTERNAL uint32_t CloneKernel__normalizedString(void) {
    return 1879048195;
}

AL_INTERNAL uint32_t CloneKernel__hashToken(al_span_u8 src, uint8_t kind, size_t off, size_t n) {
    uint32_t h = (2166136261ULL ^ ((uint32_t)(kind)));
    h = (h * 16777619);
    if ((off <= src.count) && (n <= (src.count - off))) {
        const size_t cap = (((n <= 64)) ? (n) : (64));
        for (size_t i = 0; i < cap; ++i) {
            h = ((h ^ ((uint32_t)(src.ptr[(off + i)]))) * 16777619);
        }
    }
    return ((h & 1879048191) | 1);
}

AL_INTERNAL bool CloneKernel__isPreservedIdentifier(al_span_u8 src, size_t off, size_t n) {
    if ((((n < 2) || (n > 8)) || (off > src.count)) || (n > (src.count - off))) {
        return false;
    }
    uint64_t w = 0;
    for (size_t k = 0; k < n; ++k) {
        w = (w | (((uint64_t)(src.ptr[(off + k)])) << (((uint64_t)(k)) * 8)));
    }
    switch (w) {
        case 14453:
        case 3551605:
        case 3289973:
        case 3421813:
            return true;
        case 14441:
        case 3551593:
        case 3289961:
        case 3421801:
            return true;
        case 435845428085ULL:
        case 1819242338:
        case 1718379891:
        case 1851879507:
            return true;
        case 7382880193140061267ULL:
        case 28839375838209352ULL:
            return true;
        default:
            return false;
    }
}

AL_INTERNAL size_t CloneKernel__normalizeTokens(al_span_u8 src, al_span_u64 tokens, size_t count, uint8_t mode, al_span_u32 outputIdentifiers) {
    for (size_t i = 0; i < count; ++i) {
        const uint64_t tok = tokens.ptr[i];
        const uint8_t kind = ((uint8_t)(((tok >> 56) & 255)));
        const size_t tlen = ((size_t)(((tok >> 32) & 1048575)));
        const size_t toff = ((size_t)((tok & 4294967295ULL)));
        if (mode == 1) {
            if (kind == 25) {
                outputIdentifiers.ptr[i] = ((CloneKernel__isPreservedIdentifier(src, toff, tlen)) ? (CloneKernel__hashToken(src, kind, toff, tlen)) : (CloneKernel__normalizedIdentifier()));
            } else {
                if ((kind == 26) || (kind == 27)) {
                    outputIdentifiers.ptr[i] = CloneKernel__normalizedNumber();
                } else {
                    if ((kind == 28) || (kind == 29)) {
                        outputIdentifiers.ptr[i] = CloneKernel__normalizedString();
                    } else {
                        outputIdentifiers.ptr[i] = (((uint32_t)(kind)) + 1);
                    }
                }
            }
        } else {
            outputIdentifiers.ptr[i] = CloneKernel__hashToken(src, kind, toff, tlen);
        }
    }
    return count;
}

AL_INTERNAL bool CloneKernel__suffixLess(size_t a, size_t b, size_t step, size_t n, al_span_u32 rank) {
    const uint32_t ra = rank.ptr[a];
    const uint32_t rb = rank.ptr[b];
    if (ra != rb) {
        return (ra < rb);
    }
    const size_t a2 = (a + step);
    const size_t b2 = (b + step);
    const uint32_t ra2 = (((a2 < n)) ? (rank.ptr[a2]) : (0));
    const uint32_t rb2 = (((b2 < n)) ? (rank.ptr[b2]) : (0));
    if (ra2 != rb2) {
        return (ra2 < rb2);
    }
    return (a < b);
}

AL_INTERNAL bool CloneKernel__isValidMaximalPair(al_span_u32 ids, size_t n, size_t pa, size_t pb, size_t mlen) {
    if ((((pa > n) || (mlen > n)) || ((pa + mlen) > n)) || (pb < (pa + mlen))) {
        return false;
    }
    if ((((pa > 0) && (pb > 0)) && (pa < n)) && (pb < n)) {
        if ((ids.ptr[(pa - 1)] == ids.ptr[(pb - 1)]) && (ids.ptr[(pa - 1)] < CloneKernel__sentinelBase())) {
            return false;
        }
    }
    return (!(CloneKernel__isRepetitiveTable(ids, pa, mlen)));
}

AL_INTERNAL void CloneKernel__mergeRuns(size_t lo, size_t mid, size_t hi, size_t step, size_t n, al_span_u32 rank, al_span_u32 sa, al_span_u32 tmp) {
    size_t l = lo;
    size_t r = mid;
    for (size_t k = lo; k < hi; ++k) {
        bool takeLeft = false;
        if ((l < mid) && (r < hi)) {
            const size_t a = ((size_t)(sa.ptr[l]));
            const size_t b = ((size_t)(sa.ptr[r]));
            takeLeft = (((a < n) && (b < n)) && CloneKernel__suffixLess(a, b, step, n, rank));
        } else {
            if (l < mid) {
                takeLeft = true;
            }
        }
        if (takeLeft && (l < mid)) {
            tmp.ptr[k] = sa.ptr[l];
            l = (l + 1);
        } else {
            if (r < hi) {
                tmp.ptr[k] = sa.ptr[r];
                r = (r + 1);
            }
        }
    }
    for (size_t m = lo; m < hi; ++m) {
        sa.ptr[m] = tmp.ptr[m];
    }
}

AL_INTERNAL void CloneKernel__mergeSortSuffixArray(size_t n, size_t step, al_span_u32 rank, al_span_u32 sa, al_span_u32 tmp) {
    size_t width = 1;
    for (size_t _ = 0; _ < 17; ++_) {
        if (width >= n) {
            break;
        }
        size_t lo = 0;
        for (size_t _ = 0; _ < 65536; ++_) {
            if (lo >= n) {
                break;
            }
            const size_t mid = ((((lo + width) <= n)) ? ((lo + width)) : (n));
            const size_t hi = ((((mid + width) <= n)) ? ((mid + width)) : (n));
            CloneKernel__mergeRuns(lo, mid, hi, step, n, rank, sa, tmp);
            lo = hi;
        }
        width = (width * 2);
    }
}

AL_INTERNAL uint32_t CloneKernel__rerankSuffixArray(size_t n, size_t step, al_span_u32 sa, al_span_u32 rank, al_span_u32 tmp) {
    uint32_t classes = 1;
    const size_t s0 = ((size_t)(sa.ptr[0]));
    if (s0 < n) {
        tmp.ptr[s0] = 1;
    }
    for (size_t i = 1; i < n; ++i) {
        const size_t prev = ((size_t)(sa.ptr[(i - 1)]));
        const size_t cur = ((size_t)(sa.ptr[i]));
        if ((prev < n) && (cur < n)) {
            const size_t pa = (prev + step);
            const size_t ca = (cur + step);
            const uint32_t previousSecondRank = (((pa < n)) ? (rank.ptr[pa]) : (0));
            const uint32_t currentSecondRank = (((ca < n)) ? (rank.ptr[ca]) : (0));
            if ((rank.ptr[prev] != rank.ptr[cur]) || (previousSecondRank != currentSecondRank)) {
                classes = (classes + 1);
            }
            tmp.ptr[cur] = classes;
        }
    }
    for (size_t i = 0; i < n; ++i) {
        rank.ptr[i] = tmp.ptr[i];
    }
    return classes;
}

AL_INTERNAL void CloneKernel__buildSuffixArray(al_span_u32 ids, size_t n, al_span_u32 sa, al_span_u32 rank, al_span_u32 tmp) {
    if (n == 0) {
        return;
    }
    for (size_t i = 0; i < n; ++i) {
        sa.ptr[i] = ((uint32_t)(i));
        rank.ptr[i] = ids.ptr[i];
    }
    size_t step = 1;
    for (size_t _ = 0; _ < 17; ++_) {
        if (step >= n) {
            break;
        }
        CloneKernel__mergeSortSuffixArray(n, step, rank, sa, tmp);
        const uint32_t classes = CloneKernel__rerankSuffixArray(n, step, sa, rank, tmp);
        if (((size_t)(classes)) >= n) {
            break;
        }
        step = (step * 2);
    }
}

AL_INTERNAL size_t CloneKernel__extendLongestCommonPrefix(al_span_u32 ids, size_t n, size_t i, size_t j, size_t matchLengthInput) {
    size_t k = matchLengthInput;
    const uint32_t sent = CloneKernel__sentinelBase();
    for (size_t _ = 0; _ < 65536; ++_) {
        if (k >= n) {
            break;
        }
        const size_t pi = (i + k);
        const size_t pj = (j + k);
        if ((pi >= n) || (pj >= n)) {
            break;
        }
        const uint32_t a = ids.ptr[pi];
        if ((a >= sent) || (a != ids.ptr[pj])) {
            break;
        }
        k = (k + 1);
    }
    if (k <= n) {
        return k;
    } else {
        return n;
    }
}

AL_INTERNAL void CloneKernel__buildLongestCommonPrefix(al_span_u32 ids, al_span_u32 sa, size_t n, al_span_u32 inv, al_span_u32 lcp) {
    for (size_t i = 0; i < n; ++i) {
        lcp.ptr[i] = 0;
        const size_t p = ((size_t)(sa.ptr[i]));
        if (p < n) {
            inv.ptr[p] = ((uint32_t)(i));
        }
    }
    size_t k = 0;
    for (size_t i = 0; i < n; ++i) {
        const size_t r = ((size_t)(inv.ptr[i]));
        if ((r + 1) >= n) {
            k = 0;
            continue;
        }
        const size_t j = ((size_t)(sa.ptr[(r + 1)]));
        if (j >= n) {
            k = 0;
            continue;
        }
        const size_t clampedMatchLength = (((k <= n)) ? (k) : (n));
        k = CloneKernel__extendLongestCommonPrefix(ids, n, i, j, clampedMatchLength);
        lcp.ptr[r] = ((uint32_t)(k));
        if (k > 0) {
            k = (k - 1);
        }
    }
}

AL_INTERNAL bool CloneKernel__isRepetitiveTable(al_span_u32 ids, size_t start, size_t n) {
    if (n < 8) {
        return false;
    }
    size_t repeats = 0;
    for (size_t i = 4; i < n; ++i) {
        const uint32_t cur = ids.ptr[(start + i)];
        if ((((cur == ids.ptr[((start + i) - 1)]) || (cur == ids.ptr[((start + i) - 2)])) || (cur == ids.ptr[((start + i) - 3)])) || (cur == ids.ptr[((start + i) - 4)])) {
            repeats = (repeats + 1);
        }
    }
    return ((repeats * 100) >= ((n - 4) * 62));
}

AL_INTERNAL size_t CloneKernel__findClonePairs(al_span_u32 ids, size_t n, size_t minimumTokens, al_span_u32 sa, al_span_u32 rank, al_span_u32 tmp, al_span_u32 lcp, al_span_u32 outputTriples) {
    if (n < (minimumTokens * 2)) {
        return 0;
    }
    CloneKernel__buildSuffixArray(ids, n, sa, rank, tmp);
    CloneKernel__buildLongestCommonPrefix(ids, sa, n, rank, lcp);
    size_t outputPosition = 0;
    size_t outputCount = 0;
    for (size_t i = 0; i < n; ++i) {
        if (((outputPosition > 196608) || ((outputPosition + 3) > outputTriples.count)) || ((i + 1) >= n)) {
            break;
        }
        const size_t mlen = ((size_t)(lcp.ptr[i]));
        if (mlen < minimumTokens) {
            continue;
        }
        const size_t firstRawPosition = ((size_t)(sa.ptr[i]));
        const size_t secondRawPosition = ((size_t)(sa.ptr[(i + 1)]));
        const size_t pa = (((firstRawPosition <= secondRawPosition)) ? (firstRawPosition) : (secondRawPosition));
        const size_t pb = (((firstRawPosition <= secondRawPosition)) ? (secondRawPosition) : (firstRawPosition));
        if ((!(CloneKernel__isValidMaximalPair(ids, n, pa, pb, mlen)))) {
            continue;
        }
        outputTriples.ptr[outputPosition] = ((uint32_t)(pa));
        outputTriples.ptr[(outputPosition + 1)] = ((uint32_t)(pb));
        outputTriples.ptr[(outputPosition + 2)] = ((uint32_t)(mlen));
        outputPosition = (outputPosition + 3);
        outputCount = (outputCount + 1);
    }
    return outputCount;
}

size_t al_clone_normalize_tokens(al_span_u8 src, al_span_u64 tokens, size_t count, uint8_t mode, al_span_u32 outputIdentifiers) {
    return CloneKernel__normalizeTokens(src, tokens, count, mode, outputIdentifiers);
}

size_t al_clone_find_pairs(al_span_u32 ids, size_t n, size_t minimumTokens, al_span_u32 sa, al_span_u32 rank, al_span_u32 tmp, al_span_u32 lcp, al_span_u32 outputTriples) {
    return CloneKernel__findClonePairs(ids, n, minimumTokens, sa, rank, tmp, lcp, outputTriples);
}

AL_INTERNAL uint64_t SsaIR__pack(uint8_t op, uint32_t dst, uint32_t lhs, uint32_t rhs, uint32_t imm20) {
    const uint64_t hi = ((((uint64_t)(op)) << 56) | ((((uint64_t)(dst)) & 4095) << 44));
    const uint64_t mid = (((((uint64_t)(lhs)) & 4095) << 32) | ((((uint64_t)(rhs)) & 4095) << 20));
    return ((hi | mid) | (((uint64_t)(imm20)) & 1048575));
}

AL_INTERNAL uint8_t SsaIR__op(uint64_t inst) {
    return ((uint8_t)(((inst >> 56) & 255)));
}

AL_INTERNAL uint32_t SsaIR__dst(uint64_t inst) {
    return ((uint32_t)(((inst >> 44) & 4095)));
}

AL_INTERNAL uint32_t SsaIR__lhs(uint64_t inst) {
    return ((uint32_t)(((inst >> 32) & 4095)));
}

AL_INTERNAL uint32_t SsaIR__rhs(uint64_t inst) {
    return ((uint32_t)(((inst >> 20) & 4095)));
}

AL_INTERNAL uint32_t SsaIR__imm20(uint64_t inst) {
    return ((uint32_t)((inst & 1048575)));
}

AL_INTERNAL uint32_t SsaIR__evalConstOpcode(uint8_t op, uint32_t a, uint32_t b) {
    switch (op) {
        case 2:
            return ((a + b) & 1048575);
        case 3:
            return ((a - b) & 1048575);
        case 4:
            return ((a * b) & 1048575);
        case 5:
            return ((a ^ b) & 1048575);
        case 6:
            return ((a & b) & 1048575);
        case 7:
            return ((a | b) & 1048575);
        case 10:
            if (a == b) {
                return 1;
            } else {
                return 0;
            }
        case 11:
            if (a < b) {
                return 1;
            } else {
                return 0;
            }
        case 12:
            if (a > b) {
                return 1;
            } else {
                return 0;
            }
        case 14:
            if (a != b) {
                return 1;
            } else {
                return 0;
            }
        case 15:
            if (a <= b) {
                return 1;
            } else {
                return 0;
            }
        default:
            return 0;
    }
}

AL_INTERNAL bool SsaIR__isConstRegister(size_t reg, al_span_u8 isConst, al_span_u32 constValue) {
    return (((reg < isConst.count) && (reg < constValue.count)) && (isConst.ptr[reg] != 0));
}

AL_INTERNAL uint64_t SsaIR__foldRightIdentity(uint64_t inst, uint8_t opcode, uint32_t d, uint32_t l, uint32_t rv) {
    if (rv == 0) {
        if ((((opcode == 2) || (opcode == 3)) || (opcode == 5)) || (opcode == 7)) {
            return SsaIR__pack(8, d, l, 0, 0);
        }
        if ((opcode == 4) || (opcode == 6)) {
            return SsaIR__pack(1, d, 0, 0, 0);
        }
    }
    if ((opcode == 4) && (rv == 1)) {
        return SsaIR__pack(8, d, l, 0, 0);
    }
    return inst;
}

AL_INTERNAL uint64_t SsaIR__foldSelect(uint64_t inst, uint32_t d, uint32_t l, uint32_t r, al_span_u8 isConst, al_span_u32 constValue) {
    const size_t ci = ((size_t)(SsaIR__imm20(inst)));
    if ((!(SsaIR__isConstRegister(ci, isConst, constValue)))) {
        return inst;
    }
    const uint32_t chosen = (((constValue.ptr[ci] != 0)) ? (l) : (r));
    const size_t chosenI = ((size_t)(chosen));
    if (SsaIR__isConstRegister(chosenI, isConst, constValue)) {
        return SsaIR__pack(1, d, 0, 0, constValue.ptr[chosenI]);
    }
    return SsaIR__pack(8, d, chosen, 0, 0);
}

AL_INTERNAL bool SsaIR__isBinaryFoldable(uint8_t opcode) {
    return (((((opcode >= 2) && (opcode <= 7)) || ((opcode >= 10) && (opcode <= 12))) || (opcode == 14)) || (opcode == 15));
}

AL_INTERNAL uint64_t SsaIR__foldSingle(uint64_t inst, al_span_u8 isConst, al_span_u32 constValue) {
    const uint8_t opcode = SsaIR__op(inst);
    const uint32_t d = SsaIR__dst(inst);
    const uint32_t l = SsaIR__lhs(inst);
    const uint32_t r = SsaIR__rhs(inst);
    if (opcode == 13) {
        return SsaIR__foldSelect(inst, d, l, r, isConst, constValue);
    }
    if (opcode == 8) {
        const size_t li = ((size_t)(l));
        return ((SsaIR__isConstRegister(li, isConst, constValue)) ? (SsaIR__pack(1, d, 0, 0, constValue.ptr[li])) : (inst));
    }
    if ((!(SsaIR__isBinaryFoldable(opcode)))) {
        return inst;
    }
    if ((l == r) && ((opcode == 3) || (opcode == 5))) {
        return SsaIR__pack(1, d, 0, 0, 0);
    }
    const size_t li = ((size_t)(l));
    const size_t ri = ((size_t)(r));
    const bool lc = SsaIR__isConstRegister(li, isConst, constValue);
    const bool rc = SsaIR__isConstRegister(ri, isConst, constValue);
    if (lc && rc) {
        return SsaIR__pack(1, d, 0, 0, SsaIR__evalConstOpcode(opcode, constValue.ptr[li], constValue.ptr[ri]));
    }
    if (rc && (opcode <= 7)) {
        return SsaIR__foldRightIdentity(inst, opcode, d, l, constValue.ptr[ri]);
    }
    return inst;
}

AL_INTERNAL size_t SsaIR__foldStream(al_span_u64 insts, size_t count, al_span_u8 isConst, al_span_u32 constValue) {
    const size_t hi = (((count <= insts.count)) ? (count) : (insts.count));
    for (size_t i = 0; i < isConst.count; ++i) {
        isConst.ptr[i] = 0;
    }
    size_t simplified = 0;
    for (size_t i = 0; i < hi; ++i) {
        const uint64_t orig = insts.ptr[i];
        const uint64_t next = SsaIR__foldSingle(orig, isConst, constValue);
        if (next != orig) {
            insts.ptr[i] = next;
            simplified += 1;
        }
        const size_t d = ((size_t)(SsaIR__dst(next)));
        if (((SsaIR__op(next) == 1) && (d < isConst.count)) && (d < constValue.count)) {
            isConst.ptr[d] = 1;
            constValue.ptr[d] = SsaIR__imm20(next);
        }
    }
    return simplified;
}

AL_INTERNAL size_t SsaIR__allocateLinearScan(al_span_u64 insts, size_t count, uint32_t physicalRegisters, al_span_u32 virtualRegisterToPhysical) {
    const size_t hi = (((count <= insts.count)) ? (count) : (insts.count));
    const uint32_t pmax = (((physicalRegisters > 0)) ? (physicalRegisters) : (1));
    for (size_t i = 0; i < virtualRegisterToPhysical.count; ++i) {
        virtualRegisterToPhysical.ptr[i] = 65535;
    }
    size_t assigned = 0;
    uint32_t nextRegister = 0;
    for (size_t i = 0; i < hi; ++i) {
        const uint8_t opcode = SsaIR__op(insts.ptr[i]);
        if (((opcode >= 1) && (opcode <= 15)) && (opcode != 9)) {
            const size_t d = ((size_t)(SsaIR__dst(insts.ptr[i])));
            if ((d < virtualRegisterToPhysical.count) && (virtualRegisterToPhysical.ptr[d] == 65535)) {
                virtualRegisterToPhysical.ptr[d] = nextRegister;
                nextRegister = ((((nextRegister + 1) < pmax)) ? ((nextRegister + 1)) : (0));
                assigned += 1;
            }
        }
    }
    return assigned;
}

uint64_t al_ir_pack_inst(uint8_t op, uint32_t dst, uint32_t lhs, uint32_t rhs, uint32_t imm20) {
    if ((((dst >= 4096) || (lhs >= 4096)) || (rhs >= 4096)) || (imm20 >= 1048576)) {
        return 0;
    }
    return SsaIR__pack(op, dst, lhs, rhs, imm20);
}

size_t al_ir_fold_stream(al_span_u64 insts, size_t count, al_span_u8 isConst, al_span_u32 constValue) {
    return SsaIR__foldStream(insts, count, isConst, constValue);
}

size_t al_ir_alloc_regs(al_span_u64 insts, size_t count, uint32_t physicalRegisters, al_span_u32 virtualRegisterToPhysical) {
    return SsaIR__allocateLinearScan(insts, count, physicalRegisters, virtualRegisterToPhysical);
}

AL_INTERNAL uint8_t AstToSsaIR__tokenToSSAOpcode(uint8_t kind) {
    switch (kind) {
        case 52:
        case 57:
            return 2;
        case 53:
        case 58:
            return 3;
        case 54:
        case 59:
            return 4;
        case 69:
            return 5;
        case 65:
            return 6;
        case 67:
            return 7;
        case 48:
            return 10;
        case 45:
            return 11;
        case 46:
            return 12;
        case 49:
            return 14;
        case 50:
            return 15;
        default:
            return 0;
    }
}

AL_INTERNAL uint64_t AstToSsaIR__hashToken(al_span_u8 src, uint64_t tok) {
    const size_t off = tokenOffset(tok);
    const size_t len = tokenLength(tok);
    uint64_t h = -3750763034362895579;
    for (size_t i = 0; i < len; ++i) {
        if ((off + i) < src.count) {
            h = ((h ^ ((uint64_t)(src.ptr[(off + i)]))) * 1099511628211ULL);
        }
    }
    return h;
}

AL_INTERNAL uint32_t AstToSsaIR__parseDecision(al_span_u8 src, uint64_t tok) {
    const size_t off = tokenOffset(tok);
    const size_t len = tokenLength(tok);
    uint32_t acc = 0;
    for (size_t i = 0; i < len; ++i) {
        if ((off + i) < src.count) {
            const uint8_t b = src.ptr[(off + i)];
            if ((b >= 48) && (b <= 57)) {
                acc = ((acc * 10) + ((uint32_t)((b - 48))));
            }
        }
    }
    return (acc & 1048575);
}

AL_INTERNAL uint32_t AstToSsaIR__lookupSymbol(uint64_t key, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, size_t symbolN) {
    for (size_t i = 0; i < symbolN; ++i) {
        if (((i < symbolKeys.count) && (i < symbolRegisters.count)) && (symbolKeys.ptr[i] == key)) {
            return symbolRegisters.ptr[i];
        }
    }
    return 65535;
}

AL_INTERNAL size_t AstToSsaIR__findFirstBody(al_span_u8 src, al_span_u64 tokens) {
    const size_t n = tokens.count;
    for (size_t i = 0; i < n; ++i) {
        if (tokenKind(tokens.ptr[i]) == 4) {
            size_t j = (i + 2);
            if ((j < n) && (tokenKind(tokens.ptr[j]) == 35)) {
                j = ModuleChecker__skipBalanced(tokens, j, 35, 36);
            }
            j = ModuleChecker__findFunSpecOrBody(src, tokens, j);
            if (((j < n) && isWord(src, tokens.ptr[j], 1667592307, 4)) && ((j + 1) < n)) {
                j = ModuleChecker__skipBalanced(tokens, (j + 1), 33, 34);
            }
            if ((j < n) && (tokenKind(tokens.ptr[j]) == 33)) {
                return j;
            }
        }
    }
    return n;
}

AL_INTERNAL uint32_t AstToSsaIR__emitAtom(al_span_u8 src, uint64_t tok, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, size_t symbolN, al_span_u32 state, al_span_u64 outputInstructions) {
    const uint8_t k = tokenKind(tok);
    if (k == 25) {
        const uint32_t found = AstToSsaIR__lookupSymbol(AstToSsaIR__hashToken(src, tok), symbolKeys, symbolRegisters, symbolN);
        if (found != 65535) {
            return found;
        }
    }
    const uint32_t val = (((k == 26)) ? (AstToSsaIR__parseDecision(src, tok)) : ((((k == 23)) ? (1) : (0))));
    const uint32_t vreg = state.ptr[1];
    const size_t cnt = ((size_t)(state.ptr[0]));
    if ((cnt < outputInstructions.count) && (vreg < 4096)) {
        outputInstructions.ptr[cnt] = SsaIR__pack(1, vreg, 0, 0, val);
        state.ptr[0] = ((uint32_t)((cnt + 1)));
        state.ptr[1] = (vreg + 1);
    }
    return vreg;
}

AL_INTERNAL uint32_t AstToSsaIR__emitSelect(uint32_t conditionRegister, uint32_t thenRegister, uint32_t elseRegister, al_span_u32 state, al_span_u64 outputInstructions) {
    const uint32_t dst = state.ptr[1];
    const size_t cnt = ((size_t)(state.ptr[0]));
    if (((((cnt < outputInstructions.count) && (dst < 4096)) && (thenRegister < 4096)) && (elseRegister < 4096)) && (conditionRegister < 4096)) {
        outputInstructions.ptr[cnt] = SsaIR__pack(13, dst, thenRegister, elseRegister, conditionRegister);
        state.ptr[0] = ((uint32_t)((cnt + 1)));
        state.ptr[1] = (dst + 1);
        return dst;
    }
    return thenRegister;
}

AL_INTERNAL uint32_t AstToSsaIR__lowerBinaryExpression(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t limitIndex, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, size_t symbolN, al_span_u32 state, al_span_u64 outputInstructions) {
    if (pos >= limitIndex) {
        return 0;
    }
    uint32_t acc = AstToSsaIR__emitAtom(src, tokens.ptr[pos], symbolKeys, symbolRegisters, symbolN, state, outputInstructions);
    size_t cur = (pos + 1);
    while ((cur + 1) < limitIndex) {
        const uint8_t op = AstToSsaIR__tokenToSSAOpcode(tokenKind(tokens.ptr[cur]));
        if (op == 0) {
            state.ptr[2] = ((uint32_t)(cur));
            return acc;
        }
        const uint32_t rhs = AstToSsaIR__emitAtom(src, tokens.ptr[(cur + 1)], symbolKeys, symbolRegisters, symbolN, state, outputInstructions);
        const uint32_t dst = state.ptr[1];
        const size_t cnt = ((size_t)(state.ptr[0]));
        if ((((cnt < outputInstructions.count) && (dst < 4096)) && (acc < 4096)) && (rhs < 4096)) {
            outputInstructions.ptr[cnt] = SsaIR__pack(op, dst, acc, rhs, 0);
            state.ptr[0] = ((uint32_t)((cnt + 1)));
            state.ptr[1] = (dst + 1);
            acc = dst;
        }
        cur += 2;
    }
    state.ptr[2] = ((uint32_t)(cur));
    return acc;
}

AL_INTERNAL uint32_t AstToSsaIR__lowerIfExpression(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t limitIndex, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, size_t symbolN, al_span_u32 state, al_span_u64 outputInstructions) {
    const uint32_t conditionRegister = AstToSsaIR__lowerBinaryExpression(src, tokens, (pos + 1), limitIndex, symbolKeys, symbolRegisters, symbolN, state, outputInstructions);
    const size_t tOpen = ((size_t)(state.ptr[2]));
    if ((tOpen >= limitIndex) || (tokenKind(tokens.ptr[tOpen]) != 33)) {
        return conditionRegister;
    }
    const size_t tEnd = ModuleChecker__skipBalanced(tokens, tOpen, 33, 34);
    const size_t tLimit = (((tEnd > 0)) ? ((tEnd - 1)) : (0));
    const uint32_t thenRegister = AstToSsaIR__lowerBinaryExpression(src, tokens, (tOpen + 1), tLimit, symbolKeys, symbolRegisters, symbolN, state, outputInstructions);
    if ((((tEnd + 1) >= limitIndex) || (tokenKind(tokens.ptr[tEnd]) != 15)) || (tokenKind(tokens.ptr[(tEnd + 1)]) != 33)) {
        state.ptr[2] = ((uint32_t)(tEnd));
        return thenRegister;
    }
    const size_t eOpen = (tEnd + 1);
    const size_t eEnd = ModuleChecker__skipBalanced(tokens, eOpen, 33, 34);
    const size_t eLimit = (((eEnd > 0)) ? ((eEnd - 1)) : (0));
    const uint32_t elseRegister = AstToSsaIR__lowerBinaryExpression(src, tokens, (eOpen + 1), eLimit, symbolKeys, symbolRegisters, symbolN, state, outputInstructions);
    state.ptr[2] = ((uint32_t)(eEnd));
    return AstToSsaIR__emitSelect(conditionRegister, thenRegister, elseRegister, state, outputInstructions);
}

AL_INTERNAL uint32_t AstToSsaIR__lowerExpression(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t limitIndex, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, size_t symbolN, al_span_u32 state, al_span_u64 outputInstructions) {
    if (pos >= limitIndex) {
        return 0;
    }
    if (tokenKind(tokens.ptr[pos]) == 14) {
        return AstToSsaIR__lowerIfExpression(src, tokens, pos, limitIndex, symbolKeys, symbolRegisters, symbolN, state, outputInstructions);
    }
    const uint32_t conditionRegister = AstToSsaIR__lowerBinaryExpression(src, tokens, pos, limitIndex, symbolKeys, symbolRegisters, symbolN, state, outputInstructions);
    const size_t qpos = ((size_t)(state.ptr[2]));
    if (((qpos + 2) < limitIndex) && (tokenKind(tokens.ptr[qpos]) == 44)) {
        const uint32_t thenRegister = AstToSsaIR__lowerBinaryExpression(src, tokens, (qpos + 1), limitIndex, symbolKeys, symbolRegisters, symbolN, state, outputInstructions);
        const size_t cpos = ((size_t)(state.ptr[2]));
        if (((cpos + 1) < limitIndex) && (tokenKind(tokens.ptr[cpos]) == 41)) {
            const uint32_t elseRegister = AstToSsaIR__lowerBinaryExpression(src, tokens, (cpos + 1), limitIndex, symbolKeys, symbolRegisters, symbolN, state, outputInstructions);
            return AstToSsaIR__emitSelect(conditionRegister, thenRegister, elseRegister, state, outputInstructions);
        }
    }
    return conditionRegister;
}

AL_INTERNAL size_t AstToSsaIR__skipToEquals(al_span_u64 tokens, size_t start, size_t end) {
    size_t i = start;
    while (i < end) {
        if (tokenKind(tokens.ptr[i]) == 47) {
            return i;
        }
        i += 1;
    }
    return end;
}

AL_INTERNAL size_t AstToSsaIR__lowerLetStatement(al_span_u8 src, al_span_u64 tokens, size_t i, size_t end, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 outputInstructions) {
    if ((i + 2) >= end) {
        return end;
    }
    const uint64_t nameKey = AstToSsaIR__hashToken(src, tokens.ptr[(i + 1)]);
    const size_t equalsPosition = AstToSsaIR__skipToEquals(tokens, (i + 2), end);
    if ((equalsPosition + 1) >= end) {
        return end;
    }
    const size_t symbolN = ((size_t)(state.ptr[3]));
    const uint32_t reg = AstToSsaIR__lowerExpression(src, tokens, (equalsPosition + 1), end, symbolKeys, symbolRegisters, symbolN, state, outputInstructions);
    if ((symbolN < symbolKeys.count) && (symbolN < symbolRegisters.count)) {
        symbolKeys.ptr[symbolN] = nameKey;
        symbolRegisters.ptr[symbolN] = reg;
        state.ptr[3] = ((uint32_t)((symbolN + 1)));
    }
    return ((size_t)(state.ptr[2]));
}

AL_INTERNAL size_t AstToSsaIR__lowerFirstFun(al_span_u8 src, al_span_u64 tokens, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 outputInstructions) {
    if (state.count < 4) {
        return 0;
    }
    state.ptr[0] = 0;
    state.ptr[1] = 0;
    state.ptr[2] = 0;
    state.ptr[3] = 0;
    const size_t bstart = AstToSsaIR__findFirstBody(src, tokens);
    if (bstart >= tokens.count) {
        return 0;
    }
    const size_t bend = ModuleChecker__skipBalanced(tokens, bstart, 33, 34);
    const size_t lim = (((bend > 0)) ? ((bend - 1)) : (0));
    size_t i = (bstart + 1);
    uint32_t lastRegister = 0;
    while (i < lim) {
        const uint8_t k = tokenKind(tokens.ptr[i]);
        if (k == 40) {
            i += 1;
            continue;
        }
        if ((k == 11) || (k == 12)) {
            i = AstToSsaIR__lowerLetStatement(src, tokens, i, lim, symbolKeys, symbolRegisters, state, outputInstructions);
            continue;
        }
        const size_t expressionPosition = (((k == 17)) ? ((i + 1)) : (i));
        lastRegister = AstToSsaIR__lowerExpression(src, tokens, expressionPosition, lim, symbolKeys, symbolRegisters, ((size_t)(state.ptr[3])), state, outputInstructions);
        i = ((size_t)(state.ptr[2]));
        if (k == 17) {
            break;
        }
    }
    const size_t cnt = ((size_t)(state.ptr[0]));
    if ((cnt < outputInstructions.count) && (lastRegister < 4096)) {
        outputInstructions.ptr[cnt] = SsaIR__pack(9, 0, lastRegister, 0, 0);
        state.ptr[0] = ((uint32_t)((cnt + 1)));
    }
    return ((size_t)(state.ptr[0]));
}

size_t al_lower_fn_to_ir(al_span_u8 src, al_span_u64 tokens, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 outputInstructions) {
    return AstToSsaIR__lowerFirstFun(src, tokens, symbolKeys, symbolRegisters, state, outputInstructions);
}

AL_INTERNAL uint32_t ModToSsaIR__packCallImmediate(uint32_t calleeIdentifier, uint32_t argc) {
    return ((calleeIdentifier & 65535) | ((argc & 15) << 16));
}

AL_INTERNAL uint32_t ModToSsaIR__lookupFunction(al_span_u64 functionKeys, size_t functionN, uint64_t key) {
    const size_t hi = (((functionN <= functionKeys.count)) ? (functionN) : (functionKeys.count));
    for (size_t i = 0; i < hi; ++i) {
        if (functionKeys.ptr[i] == key) {
            return ((uint32_t)(i));
        }
    }
    return 65535;
}

AL_INTERNAL uint32_t ModToSsaIR__lookupSymbol(al_span_u64 symbolKeys, al_span_u32 symbolRegisters, size_t symbolN, uint64_t key) {
    const size_t hi = ((((symbolN <= symbolKeys.count) && (symbolN <= symbolRegisters.count))) ? (symbolN) : (0));
    uint32_t found = 65535;
    for (size_t i = 0; i < hi; ++i) {
        if (symbolKeys.ptr[i] == key) {
            found = symbolRegisters.ptr[i];
        }
    }
    return found;
}

AL_INTERNAL void ModToSsaIR__pushInstruction(al_span_u64 out, al_span_u32 state, uint64_t word) {
    const size_t cnt = ((size_t)(state.ptr[0]));
    if (cnt < out.count) {
        out.ptr[cnt] = word;
        state.ptr[0] = ((uint32_t)((cnt + 1)));
    }
}

AL_INTERNAL uint32_t ModToSsaIR__parseDecision(al_span_u8 src, uint64_t tok) {
    const size_t off = tokenOffset(tok);
    const size_t len = tokenLength(tok);
    uint32_t acc = 0;
    for (size_t i = 0; i < len; ++i) {
        if ((off + i) < src.count) {
            const uint8_t b = src.ptr[(off + i)];
            if ((b >= 48) && (b <= 57)) {
                acc = ((acc * 10) + ((uint32_t)((b - 48))));
            }
        }
    }
    return (acc & 1048575);
}

AL_INTERNAL uint32_t ModToSsaIR__lowerAtom(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t lim, al_span_u64 functionKeys, size_t functionN, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out) {
    if (pos >= lim) {
        state.ptr[2] = ((uint32_t)(pos));
        return 0;
    }
    const uint64_t tok = tokens.ptr[pos];
    const uint8_t k = tokenKind(tok);
    if (((k == 25) && ((pos + 2) < lim)) && (tokenKind(tokens.ptr[(pos + 1)]) == 35)) {
        const uint32_t cid = ModToSsaIR__lookupFunction(functionKeys, functionN, AstToSsaIR__hashToken(src, tok));
        if (cid < 65535) {
            return ModToSsaIR__lowerCall(src, tokens, (pos + 2), lim, cid, functionKeys, functionN, symbolKeys, symbolRegisters, state, out);
        }
    }
    if (k == 25) {
        const uint32_t sym = ModToSsaIR__lookupSymbol(symbolKeys, symbolRegisters, ((size_t)(state.ptr[3])), AstToSsaIR__hashToken(src, tok));
        state.ptr[2] = ((uint32_t)((pos + 1)));
        if (sym < 4096) {
            return sym;
        }
    }
    const uint32_t val = (((k == 26)) ? (ModToSsaIR__parseDecision(src, tok)) : ((((k == 23)) ? (1) : (0))));
    const uint32_t vreg = state.ptr[1];
    if (vreg < 4096) {
        ModToSsaIR__pushInstruction(out, state, SsaIR__pack(1, vreg, 0, 0, val));
        state.ptr[1] = (vreg + 1);
    }
    state.ptr[2] = ((uint32_t)((pos + 1)));
    return vreg;
}

AL_INTERNAL uint32_t ModToSsaIR__lowerCall(al_span_u8 src, al_span_u64 tokens, size_t argumentStart, size_t lim, uint32_t calleeIdentifier, al_span_u64 functionKeys, size_t functionN, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out) {
    size_t cur = argumentStart;
    uint32_t a0 = 0;
    uint32_t a1 = 0;
    uint32_t argc = 0;
    if ((cur < lim) && (tokenKind(tokens.ptr[cur]) != 36)) {
        a0 = ModToSsaIR__lowerExpression(src, tokens, cur, lim, functionKeys, functionN, symbolKeys, symbolRegisters, state, out);
        argc = 1;
        cur = ((size_t)(state.ptr[2]));
        if ((cur < lim) && (tokenKind(tokens.ptr[cur]) == 39)) {
            a1 = ModToSsaIR__lowerExpression(src, tokens, (cur + 1), lim, functionKeys, functionN, symbolKeys, symbolRegisters, state, out);
            argc = 2;
            cur = ((size_t)(state.ptr[2]));
        }
    }
    if ((cur < lim) && (tokenKind(tokens.ptr[cur]) == 36)) {
        cur += 1;
    }
    const uint32_t dst = state.ptr[1];
    if (((dst < 4096) && (a0 < 4096)) && (a1 < 4096)) {
        const uint32_t imm = ModToSsaIR__packCallImmediate(calleeIdentifier, argc);
        ModToSsaIR__pushInstruction(out, state, SsaIR__pack(18, dst, a0, a1, imm));
        state.ptr[1] = (dst + 1);
    }
    state.ptr[2] = ((uint32_t)(cur));
    return dst;
}

AL_INTERNAL uint32_t ModToSsaIR__lowerExpression(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t lim, al_span_u64 functionKeys, size_t functionN, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out) {
    uint32_t acc = ModToSsaIR__lowerAtom(src, tokens, pos, lim, functionKeys, functionN, symbolKeys, symbolRegisters, state, out);
    size_t cur = ((size_t)(state.ptr[2]));
    while ((cur + 1) < lim) {
        const uint8_t op = AstToSsaIR__tokenToSSAOpcode(tokenKind(tokens.ptr[cur]));
        if (op == 0) {
            state.ptr[2] = ((uint32_t)(cur));
            return acc;
        }
        const uint32_t rhs = ModToSsaIR__lowerAtom(src, tokens, (cur + 1), lim, functionKeys, functionN, symbolKeys, symbolRegisters, state, out);
        cur = ((size_t)(state.ptr[2]));
        const uint32_t dst = state.ptr[1];
        if (((dst < 4096) && (acc < 4096)) && (rhs < 4096)) {
            ModToSsaIR__pushInstruction(out, state, SsaIR__pack(op, dst, acc, rhs, 0));
            state.ptr[1] = (dst + 1);
            acc = dst;
        }
    }
    state.ptr[2] = ((uint32_t)(cur));
    return acc;
}

AL_INTERNAL uint32_t ModToSsaIR__parseParameters(al_span_u8 src, al_span_u64 tokens, size_t lparen, size_t rparen, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out) {
    uint32_t argc = 0;
    size_t i = (lparen + 1);
    while (i < rparen) {
        if (((tokenKind(tokens.ptr[i]) == 25) && ((i + 1) < rparen)) && (tokenKind(tokens.ptr[(i + 1)]) == 41)) {
            const uint32_t vreg = state.ptr[1];
            const size_t sn = ((size_t)(state.ptr[3]));
            if ((((vreg < 4096) && (argc < 4096)) && (sn < symbolKeys.count)) && (sn < symbolRegisters.count)) {
                ModToSsaIR__pushInstruction(out, state, SsaIR__pack(17, vreg, argc, 0, 0));
                symbolKeys.ptr[sn] = AstToSsaIR__hashToken(src, tokens.ptr[i]);
                symbolRegisters.ptr[sn] = vreg;
                state.ptr[1] = (vreg + 1);
                state.ptr[3] = ((uint32_t)((sn + 1)));
                argc += 1;
            }
        }
        i += 1;
    }
    return argc;
}

AL_INTERNAL size_t ModToSsaIR__findToken(al_span_u64 tokens, size_t start, size_t end, uint8_t kind) {
    size_t i = start;
    while (i < end) {
        if (tokenKind(tokens.ptr[i]) == kind) {
            return i;
        }
        i += 1;
    }
    return end;
}

AL_INTERNAL uint32_t ModToSsaIR__lowerLetInFunction(al_span_u8 src, al_span_u64 tokens, size_t i, size_t end, al_span_u64 functionKeys, size_t functionN, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out) {
    const size_t eqp = ModToSsaIR__findToken(tokens, (i + 2), end, 47);
    if ((eqp + 1) >= end) {
        state.ptr[2] = ((uint32_t)(end));
        return 0;
    }
    const uint64_t nk = AstToSsaIR__hashToken(src, tokens.ptr[(i + 1)]);
    const uint32_t r = ModToSsaIR__lowerExpression(src, tokens, (eqp + 1), end, functionKeys, functionN, symbolKeys, symbolRegisters, state, out);
    const size_t sn = ((size_t)(state.ptr[3]));
    if ((sn < symbolKeys.count) && (sn < symbolRegisters.count)) {
        symbolKeys.ptr[sn] = nk;
        symbolRegisters.ptr[sn] = r;
        state.ptr[3] = ((uint32_t)((sn + 1)));
    }
    return r;
}

AL_INTERNAL uint32_t ModToSsaIR__lowerFunctionBody(al_span_u8 src, al_span_u64 tokens, size_t start, size_t end, al_span_u64 functionKeys, size_t functionN, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out) {
    uint32_t lastRegister = 0;
    size_t i = start;
    while (i < end) {
        const uint8_t k = tokenKind(tokens.ptr[i]);
        if ((k == 11) || (k == 12)) {
            lastRegister = ModToSsaIR__lowerLetInFunction(src, tokens, i, end, functionKeys, functionN, symbolKeys, symbolRegisters, state, out);
            i = ((size_t)(state.ptr[2]));
        } else {
            if (((k == 13) || (k == 25)) || (k == 26)) {
                const size_t sp = (((k == 13)) ? ((i + 1)) : (i));
                lastRegister = ModToSsaIR__lowerExpression(src, tokens, sp, end, functionKeys, functionN, symbolKeys, symbolRegisters, state, out);
                i = ((size_t)(state.ptr[2]));
            } else {
                i += 1;
            }
        }
    }
    return lastRegister;
}

AL_INTERNAL size_t ModToSsaIR__lowerOneFunction(al_span_u8 src, al_span_u64 tokens, size_t functionKeywordPosition, uint32_t functionIdentifier, al_span_u64 functionKeys, size_t functionN, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out) {
    const size_t n = tokens.count;
    const size_t lp = ModToSsaIR__findToken(tokens, (functionKeywordPosition + 1), n, 35);
    if (lp >= n) {
        return n;
    }
    const size_t rpAfter = ModuleChecker__skipBalanced(tokens, lp, 35, 36);
    const size_t lb = ModToSsaIR__findToken(tokens, rpAfter, n, 33);
    if (lb >= n) {
        return n;
    }
    const size_t rbAfter = ModuleChecker__skipBalanced(tokens, lb, 33, 34);
    const size_t end = (((rbAfter > 0)) ? ((rbAfter - 1)) : (lb));
    const size_t rp = (((rpAfter > 0)) ? ((rpAfter - 1)) : (lp));
    const size_t beginIndex = ((size_t)(state.ptr[0]));
    state.ptr[1] = 0;
    state.ptr[3] = 0;
    ModToSsaIR__pushInstruction(out, state, SsaIR__pack(16, functionIdentifier, 0, 0, 0));
    const uint32_t argc = ModToSsaIR__parseParameters(src, tokens, lp, rp, symbolKeys, symbolRegisters, state, out);
    if (beginIndex < out.count) {
        out.ptr[beginIndex] = SsaIR__pack(16, functionIdentifier, argc, 0, 0);
    }
    const uint32_t lastRegister = ModToSsaIR__lowerFunctionBody(src, tokens, (lb + 1), end, functionKeys, functionN, symbolKeys, symbolRegisters, state, out);
    if (lastRegister < 4096) {
        ModToSsaIR__pushInstruction(out, state, SsaIR__pack(9, 0, lastRegister, 0, 0));
    }
    return rbAfter;
}

AL_INTERNAL size_t ModToSsaIR__lowerModule(al_span_u8 src, al_span_u64 tokens, al_span_u64 functionKeys, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out) {
    if (state.count < 4) {
        return 0;
    }
    state.ptr[0] = 0;
    state.ptr[1] = 0;
    state.ptr[2] = 0;
    state.ptr[3] = 0;
    size_t functionN = 0;
    for (size_t i = 0; i < tokens.count; ++i) {
        if (((tokenKind(tokens.ptr[i]) == 4) && ((i + 1) < tokens.count)) && (tokenKind(tokens.ptr[(i + 1)]) == 25)) {
            if (functionN < functionKeys.count) {
                functionKeys.ptr[functionN] = AstToSsaIR__hashToken(src, tokens.ptr[(i + 1)]);
                functionN += 1;
            }
        }
    }
    size_t cur = 0;
    uint32_t functionIdentifier = 0;
    while ((cur < tokens.count) && (((size_t)(functionIdentifier)) < functionN)) {
        if (tokenKind(tokens.ptr[cur]) == 4) {
            cur = ModToSsaIR__lowerOneFunction(src, tokens, cur, functionIdentifier, functionKeys, functionN, symbolKeys, symbolRegisters, state, out);
            functionIdentifier += 1;
        } else {
            cur += 1;
        }
    }
    return ((size_t)(state.ptr[0]));
}

size_t al_lower_module_to_ir(al_span_u8 src, al_span_u64 tokens, al_span_u64 functionKeys, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out) {
    return ModToSsaIR__lowerModule(src, tokens, functionKeys, symbolKeys, symbolRegisters, state, out);
}

AL_INTERNAL uint32_t SsaArm64Backend__encMovz64(uint32_t rd, uint32_t imm16) {
    return ((3531603968ULL | ((imm16 & 65535) << 5)) | (rd & 31));
}

AL_INTERNAL uint32_t SsaArm64Backend__encAdd64(uint32_t rd, uint32_t rn, uint32_t rm) {
    return (((2332033024ULL | ((rm & 31) << 16)) | ((rn & 31) << 5)) | (rd & 31));
}

AL_INTERNAL uint32_t SsaArm64Backend__encSub64(uint32_t rd, uint32_t rn, uint32_t rm) {
    return (((3405774848ULL | ((rm & 31) << 16)) | ((rn & 31) << 5)) | (rd & 31));
}

AL_INTERNAL uint32_t SsaArm64Backend__encMul64(uint32_t rd, uint32_t rn, uint32_t rm) {
    return (((2600500224ULL | ((rm & 31) << 16)) | ((rn & 31) << 5)) | (rd & 31));
}

AL_INTERNAL uint32_t SsaArm64Backend__encLogic64(uint8_t op, uint32_t rd, uint32_t rn, uint32_t rm) {
    const uint32_t base = (((op == 5)) ? (3388997632ULL) : ((((op == 6)) ? (2315255808ULL) : (2852126720ULL))));
    return (((base | ((rm & 31) << 16)) | ((rn & 31) << 5)) | (rd & 31));
}

AL_INTERNAL uint32_t SsaArm64Backend__encMov64(uint32_t rd, uint32_t rm) {
    return ((2852127712ULL | ((rm & 31) << 16)) | (rd & 31));
}

AL_INTERNAL size_t SsaArm64Backend__writeWord(al_span_u8 out, size_t pos, uint32_t inst) {
    if ((pos + 4) <= out.count) {
        out.ptr[pos] = ((uint8_t)((inst & 255)));
        out.ptr[(pos + 1)] = ((uint8_t)(((inst >> 8) & 255)));
        out.ptr[(pos + 2)] = ((uint8_t)(((inst >> 16) & 255)));
        out.ptr[(pos + 3)] = ((uint8_t)(((inst >> 24) & 255)));
    }
    return (pos + 4);
}

AL_INTERNAL uint32_t SsaArm64Backend__physicalOf(uint32_t vreg, al_span_u32 registerMap) {
    const size_t idx = ((size_t)(vreg));
    if ((idx < registerMap.count) && (registerMap.ptr[idx] < 16)) {
        return registerMap.ptr[idx];
    }
    return (vreg & 15);
}

AL_INTERNAL size_t SsaArm64Backend__emitOne(uint64_t w, al_span_u32 registerMap, al_span_u8 out, size_t pos) {
    const uint8_t op = SsaIR__op(w);
    const uint32_t rd = SsaArm64Backend__physicalOf(SsaIR__dst(w), registerMap);
    const uint32_t rn = SsaArm64Backend__physicalOf(SsaIR__lhs(w), registerMap);
    const uint32_t rm = SsaArm64Backend__physicalOf(SsaIR__rhs(w), registerMap);
    if (op == 1) {
        return SsaArm64Backend__writeWord(out, pos, SsaArm64Backend__encMovz64(rd, (SsaIR__imm20(w) & 65535)));
    }
    if (op == 2) {
        return SsaArm64Backend__writeWord(out, pos, SsaArm64Backend__encAdd64(rd, rn, rm));
    }
    if (op == 3) {
        return SsaArm64Backend__writeWord(out, pos, SsaArm64Backend__encSub64(rd, rn, rm));
    }
    if (op == 4) {
        return SsaArm64Backend__writeWord(out, pos, SsaArm64Backend__encMul64(rd, rn, rm));
    }
    if ((op >= 5) && (op <= 7)) {
        return SsaArm64Backend__writeWord(out, pos, SsaArm64Backend__encLogic64(op, rd, rn, rm));
    }
    if (op == 8) {
        return SsaArm64Backend__writeWord(out, pos, SsaArm64Backend__encMov64(rd, rn));
    }
    if (op == 9) {
        size_t p = pos;
        if (rn != 0) {
            p = SsaArm64Backend__writeWord(out, p, SsaArm64Backend__encMov64(0, rn));
        }
        return SsaArm64Backend__writeWord(out, p, 3596551104ULL);
    }
    return pos;
}

AL_INTERNAL size_t SsaArm64Backend__emitARM64(al_span_u64 insts, size_t count, al_span_u32 registerMap, al_span_u8 out) {
    const size_t hi = (((count <= insts.count)) ? (count) : (insts.count));
    size_t p = 0;
    for (size_t i = 0; i < hi; ++i) {
        p = SsaArm64Backend__emitOne(insts.ptr[i], registerMap, out, p);
    }
    return p;
}

size_t al_ir_emit_arm64(al_span_u64 insts, size_t count, al_span_u32 registerMap, al_span_u8 out) {
    return SsaArm64Backend__emitARM64(insts, count, registerMap, out);
}

AL_INTERNAL size_t SelfHostWasm__headerSize(void) {
    return 8;
}

AL_INTERNAL size_t SelfHostWasm__encodeUleb32(uint32_t value, al_span_u8 out) {
    uint32_t v = value;
    size_t n = 0;
    while (n < 5) {
        uint8_t b = ((uint8_t)((v & 127)));
        v = (v >> 7);
        if (v != 0) {
            b = (b | 128);
        }
        out.ptr[n] = b;
        n += 1;
        if (v == 0) {
            return n;
        }
    }
    if ((n >= 1) && (n <= 5)) {
        return n;
    } else {
        return 5;
    }
}

AL_INTERNAL size_t SelfHostWasm__encodeSleb64(int64_t value, al_span_u8 out) {
    int64_t v = value;
    size_t n = 0;
    while (n < 10) {
        const uint8_t bRaw = ((uint8_t)((v & 127)));
        v = (v >> 7);
        const bool signBit = ((bRaw & 64) != 0);
        const bool done = (((v == 0) && (!(signBit))) || ((v == (-1)) && signBit));
        out.ptr[n] = ((done) ? (bRaw) : ((bRaw | 128)));
        n += 1;
        if (done) {
            return n;
        }
    }
    if ((n >= 1) && (n <= 10)) {
        return n;
    } else {
        return 10;
    }
}

AL_INTERNAL size_t SelfHostWasm__pushByte(al_span_u8 out, size_t pos, uint8_t b) {
    if (pos < out.count) {
        out.ptr[pos] = b;
    }
    return (pos + 1);
}

AL_INTERNAL size_t SelfHostWasm__pushULEB(al_span_u8 out, size_t pos, uint32_t value) {
    uint32_t v = value;
    size_t p = pos;
    while (p < (pos + 5)) {
        uint8_t b = ((uint8_t)((v & 127)));
        v = (v >> 7);
        if (v != 0) {
            b = (b | 128);
        }
        if (p < out.count) {
            out.ptr[p] = b;
        }
        p += 1;
        if (v == 0) {
            return p;
        }
    }
    return p;
}

AL_INTERNAL size_t SelfHostWasm__pushSLEB(al_span_u8 out, size_t pos, int64_t value) {
    int64_t v = value;
    size_t p = pos;
    while (p < (pos + 10)) {
        const uint8_t bRaw = ((uint8_t)((v & 127)));
        v = (v >> 7);
        const bool signBit = ((bRaw & 64) != 0);
        const bool done = (((v == 0) && (!(signBit))) || ((v == (-1)) && signBit));
        if (p < out.count) {
            out.ptr[p] = ((done) ? (bRaw) : ((bRaw | 128)));
        }
        p += 1;
        if (done) {
            return p;
        }
    }
    return p;
}

AL_INTERNAL size_t SelfHostWasm__emitIRInstruction(uint64_t w, al_span_u8 body, size_t pos) {
    const uint8_t op = SsaIR__op(w);
    const uint32_t d = (SsaIR__dst(w) & 15);
    const uint32_t l = (SsaIR__lhs(w) & 15);
    const uint32_t r = (SsaIR__rhs(w) & 15);
    size_t p = pos;
    if (op == 1) {
        p = SelfHostWasm__pushByte(body, p, 65);
        p = SelfHostWasm__pushSLEB(body, p, ((int64_t)(SsaIR__imm20(w))));
        p = SelfHostWasm__pushByte(body, p, 33);
        return SelfHostWasm__pushULEB(body, p, d);
    }
    if ((op >= 2) && (op <= 7)) {
        p = SelfHostWasm__pushByte(body, p, 32);
        p = SelfHostWasm__pushULEB(body, p, l);
        p = SelfHostWasm__pushByte(body, p, 32);
        p = SelfHostWasm__pushULEB(body, p, r);
        const uint8_t wop = (((op == 2)) ? (106) : ((((op == 3)) ? (107) : ((((op == 4)) ? (108) : ((((op == 5)) ? (115) : ((((op == 6)) ? (113) : (114))))))))));
        p = SelfHostWasm__pushByte(body, p, wop);
        p = SelfHostWasm__pushByte(body, p, 33);
        return SelfHostWasm__pushULEB(body, p, d);
    }
    if (op == 8) {
        p = SelfHostWasm__pushByte(body, p, 32);
        p = SelfHostWasm__pushULEB(body, p, l);
        p = SelfHostWasm__pushByte(body, p, 33);
        return SelfHostWasm__pushULEB(body, p, d);
    }
    if (op == 9) {
        p = SelfHostWasm__pushByte(body, p, 32);
        return SelfHostWasm__pushULEB(body, p, l);
    }
    return p;
}

AL_INTERNAL size_t SelfHostWasm__emitIRBody(al_span_u64 insts, size_t count, al_span_u8 body) {
    size_t p = 0;
    p = SelfHostWasm__pushByte(body, p, 1);
    p = SelfHostWasm__pushByte(body, p, 16);
    p = SelfHostWasm__pushByte(body, p, 127);
    const size_t hi = (((count <= insts.count)) ? (count) : (insts.count));
    for (size_t i = 0; i < hi; ++i) {
        p = SelfHostWasm__emitIRInstruction(insts.ptr[i], body, p);
    }
    return SelfHostWasm__pushByte(body, p, 11);
}

AL_INTERNAL size_t SelfHostWasm__emitIRModule(al_span_u64 insts, size_t count, al_span_u8 scratch, al_span_u8 out) {
    if (out.count < 64) {
        return 0;
    }
    out.ptr[0] = 0;
    out.ptr[1] = 97;
    out.ptr[2] = 115;
    out.ptr[3] = 109;
    out.ptr[4] = 1;
    out.ptr[5] = 0;
    out.ptr[6] = 0;
    out.ptr[7] = 0;
    size_t p = 8;
    out.ptr[p] = 1;
    out.ptr[(p + 1)] = 5;
    out.ptr[(p + 2)] = 1;
    out.ptr[(p + 3)] = 96;
    out.ptr[(p + 4)] = 0;
    out.ptr[(p + 5)] = 1;
    out.ptr[(p + 6)] = 127;
    p += 7;
    out.ptr[p] = 3;
    out.ptr[(p + 1)] = 2;
    out.ptr[(p + 2)] = 1;
    out.ptr[(p + 3)] = 0;
    p += 4;
    out.ptr[p] = 7;
    out.ptr[(p + 1)] = 8;
    out.ptr[(p + 2)] = 1;
    out.ptr[(p + 3)] = 4;
    out.ptr[(p + 4)] = 109;
    out.ptr[(p + 5)] = 97;
    out.ptr[(p + 6)] = 105;
    out.ptr[(p + 7)] = 110;
    out.ptr[(p + 8)] = 0;
    out.ptr[(p + 9)] = 0;
    p += 10;
    const size_t blen = SelfHostWasm__emitIRBody(insts, count, scratch);
    const size_t bodyHeaderLength = (((blen < 128)) ? (1) : ((((blen < 16384)) ? (2) : (3))));
    const uint32_t sectionSize = ((uint32_t)(((1 + bodyHeaderLength) + blen)));
    p = SelfHostWasm__pushByte(out, p, 10);
    p = SelfHostWasm__pushULEB(out, p, sectionSize);
    p = SelfHostWasm__pushByte(out, p, 1);
    p = SelfHostWasm__pushULEB(out, p, ((uint32_t)(blen)));
    for (size_t i = 0; i < blen; ++i) {
        p = SelfHostWasm__pushByte(out, p, scratch.ptr[i]);
    }
    return p;
}

size_t al_wasm_encode_uleb(uint32_t value, al_span_u8 out) {
    if (out.count < 5) {
        return 0;
    }
    return SelfHostWasm__encodeUleb32(value, out);
}

size_t al_wasm_encode_sleb(int64_t value, al_span_u8 out) {
    if (out.count < 10) {
        return 0;
    }
    return SelfHostWasm__encodeSleb64(value, out);
}

size_t al_ir_emit_wasm(al_span_u64 insts, size_t count, al_span_u8 scratch, al_span_u8 out) {
    return SelfHostWasm__emitIRModule(insts, count, scratch, out);
}

AL_INTERNAL bool SelfHostLLVM__isBinaryOpcode(uint8_t op) {
    return ((op >= 2) && (op <= 7));
}

AL_INTERNAL bool SelfHostLLVM__isCmpOpcode(uint8_t op) {
    return ((((op >= 10) && (op <= 12)) || (op == 14)) || (op == 15));
}

AL_INTERNAL size_t SelfHostLLVM__emitByte(al_span_u8 out, size_t pos, uint8_t b) {
    if (pos < out.count) {
        out.ptr[pos] = b;
    }
    return (pos + 1);
}

AL_INTERNAL size_t SelfHostLLVM__emitU32Decision(al_span_u8 out, size_t pos, uint32_t value) {
    if (value == 0) {
        return SelfHostLLVM__emitByte(out, pos, 48);
    }
    size_t p = pos;
    uint32_t div = 1000000000;
    bool started = false;
    while (div > 0) {
        const uint32_t digit = ((value / div) % 10);
        if ((digit != 0) || started) {
            p = SelfHostLLVM__emitByte(out, p, ((uint8_t)((48 + digit))));
            started = true;
        }
        div = (div / 10);
    }
    return p;
}

AL_INTERNAL size_t SelfHostLLVM__emitRegister(al_span_u8 out, size_t pos, uint32_t r) {
    size_t p = SelfHostLLVM__emitByte(out, pos, 37);
    p = SelfHostLLVM__emitByte(out, p, 118);
    return SelfHostLLVM__emitU32Decision(out, p, r);
}

AL_INTERNAL size_t SelfHostLLVM__emitI64Sp(al_span_u8 out, size_t pos) {
    size_t p = SelfHostLLVM__emitByte(out, pos, 105);
    p = SelfHostLLVM__emitByte(out, p, 54);
    p = SelfHostLLVM__emitByte(out, p, 52);
    return SelfHostLLVM__emitByte(out, p, 32);
}

AL_INTERNAL size_t SelfHostLLVM__emitEqualsSp(al_span_u8 out, size_t pos) {
    size_t p = SelfHostLLVM__emitByte(out, pos, 32);
    p = SelfHostLLVM__emitByte(out, p, 61);
    return SelfHostLLVM__emitByte(out, p, 32);
}

AL_INTERNAL size_t SelfHostLLVM__emitOpcodeName(al_span_u8 out, size_t pos, uint8_t op) {
    size_t p = pos;
    if (op == 2) {
        p = SelfHostLLVM__emitByte(out, p, 97);
        p = SelfHostLLVM__emitByte(out, p, 100);
        p = SelfHostLLVM__emitByte(out, p, 100);
        return SelfHostLLVM__emitByte(out, p, 32);
    }
    if (op == 3) {
        p = SelfHostLLVM__emitByte(out, p, 115);
        p = SelfHostLLVM__emitByte(out, p, 117);
        p = SelfHostLLVM__emitByte(out, p, 98);
        return SelfHostLLVM__emitByte(out, p, 32);
    }
    if (op == 4) {
        p = SelfHostLLVM__emitByte(out, p, 109);
        p = SelfHostLLVM__emitByte(out, p, 117);
        p = SelfHostLLVM__emitByte(out, p, 108);
        return SelfHostLLVM__emitByte(out, p, 32);
    }
    if (op == 5) {
        p = SelfHostLLVM__emitByte(out, p, 120);
        p = SelfHostLLVM__emitByte(out, p, 111);
        p = SelfHostLLVM__emitByte(out, p, 114);
        return SelfHostLLVM__emitByte(out, p, 32);
    }
    if (op == 6) {
        p = SelfHostLLVM__emitByte(out, p, 97);
        p = SelfHostLLVM__emitByte(out, p, 110);
        p = SelfHostLLVM__emitByte(out, p, 100);
        return SelfHostLLVM__emitByte(out, p, 32);
    }
    p = SelfHostLLVM__emitByte(out, p, 111);
    p = SelfHostLLVM__emitByte(out, p, 114);
    return SelfHostLLVM__emitByte(out, p, 32);
}

AL_INTERNAL size_t SelfHostLLVM__emitHeader(al_span_u8 out) {
    size_t p = 0;
    p = SelfHostLLVM__emitByte(out, p, 100);
    p = SelfHostLLVM__emitByte(out, p, 101);
    p = SelfHostLLVM__emitByte(out, p, 102);
    p = SelfHostLLVM__emitByte(out, p, 105);
    p = SelfHostLLVM__emitByte(out, p, 110);
    p = SelfHostLLVM__emitByte(out, p, 101);
    p = SelfHostLLVM__emitByte(out, p, 32);
    p = SelfHostLLVM__emitI64Sp(out, p);
    p = SelfHostLLVM__emitByte(out, p, 64);
    p = SelfHostLLVM__emitByte(out, p, 97);
    p = SelfHostLLVM__emitByte(out, p, 108);
    p = SelfHostLLVM__emitByte(out, p, 95);
    p = SelfHostLLVM__emitByte(out, p, 105);
    p = SelfHostLLVM__emitByte(out, p, 114);
    p = SelfHostLLVM__emitByte(out, p, 95);
    p = SelfHostLLVM__emitByte(out, p, 101);
    p = SelfHostLLVM__emitByte(out, p, 110);
    p = SelfHostLLVM__emitByte(out, p, 116);
    p = SelfHostLLVM__emitByte(out, p, 114);
    p = SelfHostLLVM__emitByte(out, p, 121);
    p = SelfHostLLVM__emitByte(out, p, 40);
    p = SelfHostLLVM__emitByte(out, p, 41);
    p = SelfHostLLVM__emitByte(out, p, 32);
    p = SelfHostLLVM__emitByte(out, p, 123);
    p = SelfHostLLVM__emitByte(out, p, 10);
    p = SelfHostLLVM__emitByte(out, p, 101);
    p = SelfHostLLVM__emitByte(out, p, 110);
    p = SelfHostLLVM__emitByte(out, p, 116);
    p = SelfHostLLVM__emitByte(out, p, 114);
    p = SelfHostLLVM__emitByte(out, p, 121);
    p = SelfHostLLVM__emitByte(out, p, 58);
    return SelfHostLLVM__emitByte(out, p, 10);
}

AL_INTERNAL size_t SelfHostLLVM__emitASCII(al_span_u8 out, size_t pos, uint64_t word, size_t n) {
    size_t p = pos;
    for (size_t i = 0; i < n; ++i) {
        p = SelfHostLLVM__emitByte(out, p, ((uint8_t)(((word >> ((uint64_t)((i * 8)))) & 255))));
    }
    return p;
}

AL_INTERNAL size_t SelfHostLLVM__emitCmpPred(al_span_u8 out, size_t pos, uint8_t op) {
    if (op == 10) {
        return SelfHostLLVM__emitASCII(out, pos, 2126181, 3);
    }
    if (op == 11) {
        return SelfHostLLVM__emitASCII(out, pos, 544500851, 4);
    }
    if (op == 12) {
        return SelfHostLLVM__emitASCII(out, pos, 544499571, 4);
    }
    if (op == 14) {
        return SelfHostLLVM__emitASCII(out, pos, 2123118, 3);
    }
    return SelfHostLLVM__emitASCII(out, pos, 543517811, 4);
}

AL_INTERNAL size_t SelfHostLLVM__emitCmpInstruction(uint8_t op, uint32_t d, uint32_t l, uint32_t r, al_span_u8 out, size_t pos) {
    size_t p = SelfHostLLVM__emitASCII(out, pos, 25381, 2);
    p = SelfHostLLVM__emitU32Decision(out, p, d);
    p = SelfHostLLVM__emitASCII(out, p, 2337488480338197792ULL, 8);
    p = SelfHostLLVM__emitCmpPred(out, p, op);
    p = SelfHostLLVM__emitI64Sp(out, p);
    p = SelfHostLLVM__emitRegister(out, p, l);
    p = SelfHostLLVM__emitASCII(out, p, 8236, 2);
    p = SelfHostLLVM__emitRegister(out, p, r);
    p = SelfHostLLVM__emitASCII(out, p, 2105354, 3);
    p = SelfHostLLVM__emitRegister(out, p, d);
    p = SelfHostLLVM__emitASCII(out, p, 2338626483748093216ULL, 8);
    p = SelfHostLLVM__emitASCII(out, p, 425824629097ULL, 5);
    p = SelfHostLLVM__emitU32Decision(out, p, d);
    return SelfHostLLVM__emitASCII(out, p, 735272464311874592ULL, 8);
}

AL_INTERNAL size_t SelfHostLLVM__emitSelectInstruction(uint32_t d, uint32_t c, uint32_t l, uint32_t r, al_span_u8 out, size_t pos) {
    size_t p = SelfHostLLVM__emitASCII(out, pos, 25381, 2);
    p = SelfHostLLVM__emitU32Decision(out, p, d);
    p = SelfHostLLVM__emitASCII(out, p, 2337488480338197792ULL, 8);
    p = SelfHostLLVM__emitASCII(out, p, 9064607551350126ULL, 7);
    p = SelfHostLLVM__emitRegister(out, p, c);
    p = SelfHostLLVM__emitASCII(out, p, 35321981968428ULL, 6);
    p = SelfHostLLVM__emitRegister(out, p, d);
    p = SelfHostLLVM__emitASCII(out, p, 7162249965381631264ULL, 8);
    p = SelfHostLLVM__emitASCII(out, p, 27906842892509300ULL, 7);
    p = SelfHostLLVM__emitU32Decision(out, p, d);
    p = SelfHostLLVM__emitASCII(out, p, 35408623247404ULL, 6);
    p = SelfHostLLVM__emitRegister(out, p, l);
    p = SelfHostLLVM__emitASCII(out, p, 35408623247404ULL, 6);
    p = SelfHostLLVM__emitRegister(out, p, r);
    return SelfHostLLVM__emitByte(out, p, 10);
}

AL_INTERNAL size_t SelfHostLLVM__emitInstruction(uint64_t w, al_span_u8 out, size_t pos) {
    const uint8_t op = SsaIR__op(w);
    const uint32_t d = SsaIR__dst(w);
    const uint32_t l = SsaIR__lhs(w);
    const uint32_t r = SsaIR__rhs(w);
    size_t p = SelfHostLLVM__emitByte(out, pos, 32);
    p = SelfHostLLVM__emitByte(out, p, 32);
    if (op == 1) {
        p = SelfHostLLVM__emitRegister(out, p, d);
        p = SelfHostLLVM__emitEqualsSp(out, p);
        p = SelfHostLLVM__emitOpcodeName(out, p, 2);
        p = SelfHostLLVM__emitI64Sp(out, p);
        p = SelfHostLLVM__emitByte(out, p, 48);
        p = SelfHostLLVM__emitByte(out, p, 44);
        p = SelfHostLLVM__emitByte(out, p, 32);
        p = SelfHostLLVM__emitU32Decision(out, p, SsaIR__imm20(w));
        return SelfHostLLVM__emitByte(out, p, 10);
    }
    if (SelfHostLLVM__isBinaryOpcode(op)) {
        p = SelfHostLLVM__emitRegister(out, p, d);
        p = SelfHostLLVM__emitEqualsSp(out, p);
        p = SelfHostLLVM__emitOpcodeName(out, p, op);
        p = SelfHostLLVM__emitI64Sp(out, p);
        p = SelfHostLLVM__emitRegister(out, p, l);
        p = SelfHostLLVM__emitByte(out, p, 44);
        p = SelfHostLLVM__emitByte(out, p, 32);
        p = SelfHostLLVM__emitRegister(out, p, r);
        return SelfHostLLVM__emitByte(out, p, 10);
    }
    if (op == 8) {
        p = SelfHostLLVM__emitRegister(out, p, d);
        p = SelfHostLLVM__emitEqualsSp(out, p);
        p = SelfHostLLVM__emitOpcodeName(out, p, 2);
        p = SelfHostLLVM__emitI64Sp(out, p);
        p = SelfHostLLVM__emitRegister(out, p, l);
        p = SelfHostLLVM__emitByte(out, p, 44);
        p = SelfHostLLVM__emitByte(out, p, 32);
        p = SelfHostLLVM__emitByte(out, p, 48);
        return SelfHostLLVM__emitByte(out, p, 10);
    }
    if (SelfHostLLVM__isCmpOpcode(op)) {
        return SelfHostLLVM__emitCmpInstruction(op, d, l, r, out, p);
    }
    if (op == 13) {
        return SelfHostLLVM__emitSelectInstruction(d, SsaIR__imm20(w), l, r, out, p);
    }
    if (op == 9) {
        p = SelfHostLLVM__emitByte(out, p, 114);
        p = SelfHostLLVM__emitByte(out, p, 101);
        p = SelfHostLLVM__emitByte(out, p, 116);
        p = SelfHostLLVM__emitByte(out, p, 32);
        p = SelfHostLLVM__emitI64Sp(out, p);
        p = SelfHostLLVM__emitRegister(out, p, l);
        return SelfHostLLVM__emitByte(out, p, 10);
    }
    return pos;
}

AL_INTERNAL size_t SelfHostLLVM__emitFunctionHeader(al_span_u8 out, size_t pos, uint32_t functionIdentifier, uint32_t argc) {
    size_t p = SelfHostLLVM__emitASCII(out, pos, 9118724143867236ULL, 7);
    p = SelfHostLLVM__emitI64Sp(out, p);
    p = SelfHostLLVM__emitASCII(out, p, 26861508754170176ULL, 7);
    p = SelfHostLLVM__emitU32Decision(out, p, functionIdentifier);
    p = SelfHostLLVM__emitByte(out, p, 40);
    for (size_t k = 0; k < ((size_t)(argc)); ++k) {
        if (k > 0) {
            p = SelfHostLLVM__emitASCII(out, p, 8236, 2);
        }
        p = SelfHostLLVM__emitI64Sp(out, p);
        p = SelfHostLLVM__emitASCII(out, p, 28709, 2);
        p = SelfHostLLVM__emitU32Decision(out, p, ((uint32_t)(k)));
    }
    p = SelfHostLLVM__emitASCII(out, p, 175841321, 4);
    return SelfHostLLVM__emitASCII(out, p, 2879043052793445ULL, 7);
}

AL_INTERNAL size_t SelfHostLLVM__emitParameterOrCall(uint64_t w, al_span_u8 out, size_t pos) {
    const uint8_t op = SsaIR__op(w);
    const uint32_t d = SsaIR__dst(w);
    const uint32_t l = SsaIR__lhs(w);
    if (op == 17) {
        size_t p = SelfHostLLVM__emitRegister(out, pos, d);
        p = SelfHostLLVM__emitEqualsSp(out, p);
        p = SelfHostLLVM__emitOpcodeName(out, p, 2);
        p = SelfHostLLVM__emitI64Sp(out, p);
        p = SelfHostLLVM__emitASCII(out, p, 28709, 2);
        p = SelfHostLLVM__emitU32Decision(out, p, l);
        return SelfHostLLVM__emitASCII(out, p, 170926124, 4);
    }
    const uint32_t imm = SsaIR__imm20(w);
    const uint32_t cid = (imm & 65535);
    const uint32_t argc = ((imm >> 16) & 15);
    size_t p = SelfHostLLVM__emitRegister(out, pos, d);
    p = SelfHostLLVM__emitEqualsSp(out, p);
    p = SelfHostLLVM__emitASCII(out, p, 139257995619ULL, 5);
    p = SelfHostLLVM__emitI64Sp(out, p);
    p = SelfHostLLVM__emitASCII(out, p, 26861508754170176ULL, 7);
    p = SelfHostLLVM__emitU32Decision(out, p, cid);
    p = SelfHostLLVM__emitByte(out, p, 40);
    if (argc >= 1) {
        p = SelfHostLLVM__emitI64Sp(out, p);
        p = SelfHostLLVM__emitRegister(out, p, l);
    }
    if (argc >= 2) {
        p = SelfHostLLVM__emitASCII(out, p, 8236, 2);
        p = SelfHostLLVM__emitI64Sp(out, p);
        p = SelfHostLLVM__emitRegister(out, p, SsaIR__rhs(w));
    }
    return SelfHostLLVM__emitASCII(out, p, 2601, 2);
}

AL_INTERNAL size_t SelfHostLLVM__emitLLVMModule(al_span_u64 insts, size_t count, al_span_u8 out) {
    if (out.count < 64) {
        return 0;
    }
    const size_t hi = (((count <= insts.count)) ? (count) : (insts.count));
    size_t p = 0;
    bool inFunction = false;
    for (size_t i = 0; i < hi; ++i) {
        const uint64_t w = insts.ptr[i];
        const uint8_t op = SsaIR__op(w);
        if (op == 16) {
            if (inFunction) {
                p = SelfHostLLVM__emitASCII(out, p, 2685, 2);
            }
            p = SelfHostLLVM__emitFunctionHeader(out, p, SsaIR__dst(w), SsaIR__lhs(w));
            inFunction = true;
        } else {
            if ((op == 17) || (op == 18)) {
                p = SelfHostLLVM__emitASCII(out, p, 8224, 2);
                p = SelfHostLLVM__emitParameterOrCall(w, out, p);
            } else {
                p = SelfHostLLVM__emitInstruction(w, out, p);
            }
        }
    }
    if (inFunction) {
        p = SelfHostLLVM__emitASCII(out, p, 2685, 2);
    }
    return p;
}

AL_INTERNAL size_t SelfHostLLVM__emitLLVMIR(al_span_u64 insts, size_t count, al_span_u8 out) {
    if (out.count < 64) {
        return 0;
    }
    size_t p = SelfHostLLVM__emitHeader(out);
    const size_t hi = (((count <= insts.count)) ? (count) : (insts.count));
    for (size_t i = 0; i < hi; ++i) {
        p = SelfHostLLVM__emitInstruction(insts.ptr[i], out, p);
    }
    p = SelfHostLLVM__emitByte(out, p, 125);
    return SelfHostLLVM__emitByte(out, p, 10);
}

size_t al_ir_emit_llvm_module(al_span_u64 insts, size_t count, al_span_u8 out) {
    return SelfHostLLVM__emitLLVMModule(insts, count, out);
}

size_t al_ir_emit_llvm(al_span_u64 insts, size_t count, al_span_u8 out) {
    return SelfHostLLVM__emitLLVMIR(insts, count, out);
}

AL_INTERNAL size_t SelfHostC11__emitByte(al_span_u8 out, size_t pos, uint8_t b) {
    if (pos < out.count) {
        out.ptr[pos] = b;
        return (pos + 1);
    }
    return pos;
}

AL_INTERNAL size_t SelfHostC11__emitASCII(al_span_u8 out, size_t pos, uint64_t word, size_t n) {
    size_t p = pos;
    for (size_t i = 0; i < n; ++i) {
        p = SelfHostC11__emitByte(out, p, ((uint8_t)(((word >> ((uint64_t)((i * 8)))) & 255))));
    }
    return p;
}

AL_INTERNAL size_t SelfHostC11__emitU32Decision(al_span_u8 out, size_t pos, uint32_t v) {
    if (v == 0) {
        return SelfHostC11__emitByte(out, pos, 48);
    }
    size_t p = pos;
    bool started = false;
    uint32_t div = 1000000;
    while (div > 0) {
        const uint32_t d = ((v / div) % 10);
        if ((d > 0) || started) {
            p = SelfHostC11__emitByte(out, p, ((uint8_t)((48 + d))));
            started = true;
        }
        div = (div / 10);
    }
    return p;
}

AL_INTERNAL size_t SelfHostC11__emitVirtualRegister(al_span_u8 out, size_t pos, uint32_t id) {
    const size_t p = SelfHostC11__emitByte(out, pos, 118);
    return SelfHostC11__emitU32Decision(out, p, id);
}

AL_INTERNAL size_t SelfHostC11__emitI64Declaration(al_span_u8 out, size_t pos, uint32_t d) {
    size_t p = SelfHostC11__emitASCII(out, pos, 14696572485443616ULL, 7);
    p = SelfHostC11__emitASCII(out, p, 2126943, 3);
    p = SelfHostC11__emitVirtualRegister(out, p, d);
    return SelfHostC11__emitASCII(out, p, 2112800, 3);
}

AL_INTERNAL size_t SelfHostC11__emitBinaryOpcode(al_span_u8 out, size_t pos, uint8_t op) {
    switch (op) {
        case 2:
            return SelfHostC11__emitASCII(out, pos, 2108192, 3);
        case 3:
            return SelfHostC11__emitASCII(out, pos, 2108704, 3);
        case 4:
            return SelfHostC11__emitASCII(out, pos, 2107936, 3);
        case 5:
            return SelfHostC11__emitASCII(out, pos, 2121248, 3);
        case 6:
            return SelfHostC11__emitASCII(out, pos, 2106912, 3);
        case 7:
            return SelfHostC11__emitASCII(out, pos, 2128928, 3);
        case 10:
            return SelfHostC11__emitASCII(out, pos, 540884256, 4);
        case 11:
            return SelfHostC11__emitASCII(out, pos, 2112544, 3);
        case 12:
            return SelfHostC11__emitASCII(out, pos, 2113056, 3);
        case 14:
            return SelfHostC11__emitASCII(out, pos, 540877088, 4);
        default:
            return SelfHostC11__emitASCII(out, pos, 540884000, 4);
    }
}

AL_INTERNAL size_t SelfHostC11__emitFunctionSignature(al_span_u8 out, size_t pos, uint32_t functionIdentifier, uint32_t argc) {
    size_t p = SelfHostC11__emitASCII(out, pos, 32755775154974313ULL, 7);
    p = SelfHostC11__emitASCII(out, p, 26861508754170144ULL, 7);
    p = SelfHostC11__emitU32Decision(out, p, functionIdentifier);
    p = SelfHostC11__emitByte(out, p, 40);
    if (argc == 0) {
        p = SelfHostC11__emitASCII(out, p, 1684631414, 4);
    } else {
        for (size_t k = 0; k < ((size_t)(argc)); ++k) {
            if (k > 0) {
                p = SelfHostC11__emitASCII(out, p, 8236, 2);
            }
            p = SelfHostC11__emitASCII(out, p, 32755775154974313ULL, 7);
            p = SelfHostC11__emitASCII(out, p, 28704, 2);
            p = SelfHostC11__emitU32Decision(out, p, ((uint32_t)(k)));
        }
    }
    return SelfHostC11__emitByte(out, p, 41);
}

AL_INTERNAL size_t SelfHostC11__emitCallInstruction(uint64_t w, al_span_u8 out, size_t pos) {
    const uint32_t d = SsaIR__dst(w);
    const uint32_t a0 = SsaIR__lhs(w);
    const uint32_t a1 = SsaIR__rhs(w);
    const uint32_t imm = SsaIR__imm20(w);
    const uint32_t cid = (imm & 65535);
    const uint32_t argc = ((imm >> 16) & 15);
    size_t p = SelfHostC11__emitI64Declaration(out, pos, d);
    p = SelfHostC11__emitASCII(out, p, 104927768570977ULL, 6);
    p = SelfHostC11__emitU32Decision(out, p, cid);
    p = SelfHostC11__emitByte(out, p, 40);
    if (argc >= 1) {
        p = SelfHostC11__emitVirtualRegister(out, p, a0);
    }
    if (argc >= 2) {
        p = SelfHostC11__emitASCII(out, p, 8236, 2);
        p = SelfHostC11__emitVirtualRegister(out, p, a1);
    }
    return SelfHostC11__emitASCII(out, p, 670505, 3);
}

AL_INTERNAL size_t SelfHostC11__emitBodyInstruction(uint64_t w, al_span_u8 out, size_t pos) {
    const uint8_t op = SsaIR__op(w);
    const uint32_t d = SsaIR__dst(w);
    const uint32_t l = SsaIR__lhs(w);
    const uint32_t r = SsaIR__rhs(w);
    if (op == 1) {
        size_t p = SelfHostC11__emitI64Declaration(out, pos, d);
        p = SelfHostC11__emitU32Decision(out, p, SsaIR__imm20(w));
        return SelfHostC11__emitASCII(out, p, 2619, 2);
    }
    if (op == 17) {
        size_t p = SelfHostC11__emitI64Declaration(out, pos, d);
        p = SelfHostC11__emitByte(out, p, 112);
        p = SelfHostC11__emitU32Decision(out, p, l);
        return SelfHostC11__emitASCII(out, p, 2619, 2);
    }
    if (op == 18) {
        return SelfHostC11__emitCallInstruction(w, out, pos);
    }
    if (op == 8) {
        size_t p = SelfHostC11__emitI64Declaration(out, pos, d);
        p = SelfHostC11__emitVirtualRegister(out, p, l);
        return SelfHostC11__emitASCII(out, p, 2619, 2);
    }
    if (op == 13) {
        size_t p = SelfHostC11__emitI64Declaration(out, pos, d);
        p = SelfHostC11__emitVirtualRegister(out, p, SsaIR__imm20(w));
        p = SelfHostC11__emitASCII(out, p, 2113312, 3);
        p = SelfHostC11__emitVirtualRegister(out, p, l);
        p = SelfHostC11__emitASCII(out, p, 2112032, 3);
        p = SelfHostC11__emitVirtualRegister(out, p, r);
        return SelfHostC11__emitASCII(out, p, 2619, 2);
    }
    if (op == 9) {
        size_t p = SelfHostC11__emitASCII(out, pos, 32217290123649056ULL, 7);
        p = SelfHostC11__emitASCII(out, p, 8302, 2);
        p = SelfHostC11__emitVirtualRegister(out, p, l);
        return SelfHostC11__emitASCII(out, p, 2619, 2);
    }
    size_t p = SelfHostC11__emitI64Declaration(out, pos, d);
    p = SelfHostC11__emitVirtualRegister(out, p, l);
    p = SelfHostC11__emitBinaryOpcode(out, p, op);
    p = SelfHostC11__emitVirtualRegister(out, p, r);
    return SelfHostC11__emitASCII(out, p, 2619, 2);
}

AL_INTERNAL size_t SelfHostC11__emitC11(al_span_u64 insts, size_t count, al_span_u8 out) {
    if (out.count < 64) {
        return 0;
    }
    const size_t hi = (((count <= insts.count)) ? (count) : (insts.count));
    size_t p = SelfHostC11__emitASCII(out, 0, 28276606056163619ULL, 7);
    p = SelfHostC11__emitASCII(out, p, 110451312304229ULL, 6);
    p = SelfHostC11__emitASCII(out, p, 2883366944009833ULL, 7);
    for (size_t i = 0; i < hi; ++i) {
        if (SsaIR__op(insts.ptr[i]) == 16) {
            p = SelfHostC11__emitFunctionSignature(out, p, SsaIR__dst(insts.ptr[i]), SsaIR__lhs(insts.ptr[i]));
            p = SelfHostC11__emitASCII(out, p, 2619, 2);
        }
    }
    bool inFunction = false;
    for (size_t i = 0; i < hi; ++i) {
        const uint64_t w = insts.ptr[i];
        if (SsaIR__op(w) == 16) {
            if (inFunction) {
                p = SelfHostC11__emitASCII(out, p, 2685, 2);
            }
            p = SelfHostC11__emitFunctionSignature(out, p, SsaIR__dst(w), SsaIR__lhs(w));
            p = SelfHostC11__emitASCII(out, p, 686880, 3);
            inFunction = true;
        } else {
            p = SelfHostC11__emitBodyInstruction(w, out, p);
        }
    }
    if (inFunction) {
        p = SelfHostC11__emitASCII(out, p, 2685, 2);
    }
    return p;
}

size_t al_ir_emit_c11(al_span_u64 insts, size_t count, al_span_u8 out) {
    return SelfHostC11__emitC11(insts, count, out);
}

AL_INTERNAL size_t SelfHostMachO__headerSize(void) {
    return 208;
}

AL_INTERNAL size_t SelfHostMachO__writeLe32(al_span_u8 out, size_t pos, uint32_t v) {
    if ((pos + 4) <= out.count) {
        out.ptr[pos] = ((uint8_t)((v & 255)));
        out.ptr[(pos + 1)] = ((uint8_t)(((v >> 8) & 255)));
        out.ptr[(pos + 2)] = ((uint8_t)(((v >> 16) & 255)));
        out.ptr[(pos + 3)] = ((uint8_t)(((v >> 24) & 255)));
    }
    return (pos + 4);
}

AL_INTERNAL size_t SelfHostMachO__writeLe64(al_span_u8 out, size_t pos, uint64_t v) {
    const size_t mid = SelfHostMachO__writeLe32(out, pos, ((uint32_t)((v & 4294967295ULL))));
    return SelfHostMachO__writeLe32(out, mid, ((uint32_t)(((v >> 32) & 4294967295ULL))));
}

AL_INTERNAL size_t SelfHostMachO__writeName16(al_span_u8 out, size_t pos, uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, uint8_t b4, uint8_t b5) {
    for (size_t i = 0; i < 16; ++i) {
        if ((pos + i) < out.count) {
            out.ptr[(pos + i)] = 0;
        }
    }
    if ((pos + 6) <= out.count) {
        out.ptr[pos] = b0;
        out.ptr[(pos + 1)] = b1;
        out.ptr[(pos + 2)] = b2;
        out.ptr[(pos + 3)] = b3;
        out.ptr[(pos + 4)] = b4;
        out.ptr[(pos + 5)] = b5;
    }
    return (pos + 16);
}

AL_INTERNAL size_t SelfHostMachO__countDirectoryEntries(al_span_u64 functionDirectory) {
    size_t n = 0;
    for (size_t i = 0; i < functionDirectory.count; ++i) {
        if (functionDirectory.ptr[i] == 0) {
            return n;
        }
        n += 1;
    }
    return n;
}

AL_INTERNAL size_t SelfHostMachO__measureStrtab(al_span_u64 tokens, al_span_u64 functionDirectory, size_t nsyms) {
    size_t sz = 1;
    for (size_t i = 0; i < nsyms; ++i) {
        const size_t tidx = ((size_t)(((functionDirectory.ptr[i] >> 32) & 4294967295ULL)));
        const size_t nlen = (((tidx < tokens.count)) ? (tokenLength(tokens.ptr[tidx])) : (0));
        sz += ((1 + nlen) + 1);
    }
    return ((sz + 3) & (~(3)));
}

AL_INTERNAL size_t SelfHostMachO__emitHeaders(al_span_u8 out, size_t textLength, size_t reloff, size_t nreloc, size_t symoff, size_t nsyms, size_t stroff, size_t strsize) {
    size_t p = 0;
    p = SelfHostMachO__writeLe32(out, p, 4277009103ULL);
    p = SelfHostMachO__writeLe32(out, p, 16777228);
    p = SelfHostMachO__writeLe32(out, p, 0);
    p = SelfHostMachO__writeLe32(out, p, 1);
    p = SelfHostMachO__writeLe32(out, p, 2);
    p = SelfHostMachO__writeLe32(out, p, 176);
    p = SelfHostMachO__writeLe32(out, p, 8192);
    p = SelfHostMachO__writeLe32(out, p, 0);
    p = SelfHostMachO__writeLe32(out, p, 25);
    p = SelfHostMachO__writeLe32(out, p, 152);
    p = SelfHostMachO__writeName16(out, p, 0, 0, 0, 0, 0, 0);
    p = SelfHostMachO__writeLe64(out, p, 0);
    p = SelfHostMachO__writeLe64(out, p, ((uint64_t)(textLength)));
    p = SelfHostMachO__writeLe64(out, p, 208);
    p = SelfHostMachO__writeLe64(out, p, ((uint64_t)(textLength)));
    p = SelfHostMachO__writeLe32(out, p, 7);
    p = SelfHostMachO__writeLe32(out, p, 5);
    p = SelfHostMachO__writeLe32(out, p, 1);
    p = SelfHostMachO__writeLe32(out, p, 0);
    p = SelfHostMachO__writeName16(out, p, 95, 95, 116, 101, 120, 116);
    p = SelfHostMachO__writeName16(out, p, 95, 95, 84, 69, 88, 84);
    p = SelfHostMachO__writeLe64(out, p, 0);
    p = SelfHostMachO__writeLe64(out, p, ((uint64_t)(textLength)));
    p = SelfHostMachO__writeLe32(out, p, 208);
    p = SelfHostMachO__writeLe32(out, p, 2);
    p = SelfHostMachO__writeLe32(out, p, ((uint32_t)(reloff)));
    p = SelfHostMachO__writeLe32(out, p, ((uint32_t)(nreloc)));
    p = SelfHostMachO__writeLe32(out, p, 2147484672ULL);
    p = SelfHostMachO__writeLe32(out, p, 0);
    p = SelfHostMachO__writeLe32(out, p, 0);
    p = SelfHostMachO__writeLe32(out, p, 0);
    p = SelfHostMachO__writeLe32(out, p, 2);
    p = SelfHostMachO__writeLe32(out, p, 24);
    p = SelfHostMachO__writeLe32(out, p, ((uint32_t)(symoff)));
    p = SelfHostMachO__writeLe32(out, p, ((uint32_t)(nsyms)));
    p = SelfHostMachO__writeLe32(out, p, ((uint32_t)(stroff)));
    return SelfHostMachO__writeLe32(out, p, ((uint32_t)(strsize)));
}

AL_INTERNAL void SelfHostMachO__writeSymtabAndStrtab(al_span_u8 src, al_span_u64 tokens, al_span_u64 functionDirectory, size_t nsyms, size_t symoff, size_t stroff, size_t strsize, al_span_u8 out) {
    for (size_t i = 0; i < strsize; ++i) {
        if ((stroff + i) < out.count) {
            out.ptr[(stroff + i)] = 0;
        }
    }
    size_t stringCurrent = 1;
    for (size_t i = 0; i < nsyms; ++i) {
        const uint64_t entry = functionDirectory.ptr[i];
        const size_t tidx = ((size_t)(((entry >> 32) & 4294967295ULL)));
        const uint64_t functionOffset = ((entry >> 16) & 65535);
        const size_t nlistPosition = (symoff + (i * 16));
        const size_t _a = SelfHostMachO__writeLe32(out, nlistPosition, ((uint32_t)(stringCurrent)));
        (void)_a;
        const size_t _b = SelfHostMachO__writeLe32(out, (nlistPosition + 4), 271);
        (void)_b;
        const size_t _c = SelfHostMachO__writeLe64(out, (nlistPosition + 8), functionOffset);
        (void)_c;
        if ((stroff + stringCurrent) < out.count) {
            out.ptr[(stroff + stringCurrent)] = 95;
        }
        stringCurrent += 1;
        if (tidx < tokens.count) {
            const size_t noff = tokenOffset(tokens.ptr[tidx]);
            const size_t nlen = tokenLength(tokens.ptr[tidx]);
            for (size_t k = 0; k < nlen; ++k) {
                if (((noff + k) < src.count) && (((stroff + stringCurrent) + k) < out.count)) {
                    out.ptr[((stroff + stringCurrent) + k)] = src.ptr[(noff + k)];
                }
            }
            stringCurrent += nlen;
        }
        if ((stroff + stringCurrent) < out.count) {
            out.ptr[(stroff + stringCurrent)] = 0;
        }
        stringCurrent += 1;
    }
}

AL_INTERNAL size_t SelfHostMachO__emitObject(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t textLength, al_span_u64 functionDirectory, al_span_u8 out) {
    const size_t nsyms = SelfHostMachO__countDirectoryEntries(functionDirectory);
    const size_t alignedText = ((textLength + 3) & (~(3)));
    const size_t symoff = (SelfHostMachO__headerSize() + alignedText);
    const size_t stroff = (symoff + (nsyms * 16));
    const size_t strsize = SelfHostMachO__measureStrtab(tokens, functionDirectory, nsyms);
    const size_t total = (stroff + strsize);
    if (total > out.count) {
        return 0;
    }
    const size_t p = SelfHostMachO__emitHeaders(out, textLength, 0, 0, symoff, nsyms, stroff, strsize);
    for (size_t i = 0; i < alignedText; ++i) {
        out.ptr[(p + i)] = ((((i < textLength) && (i < code.count))) ? (code.ptr[i]) : (0));
    }
    SelfHostMachO__writeSymtabAndStrtab(src, tokens, functionDirectory, nsyms, symoff, stroff, strsize, out);
    return total;
}

AL_INTERNAL size_t SelfHostMachO__emitObjectWithBranch26Relocation(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t textLength, al_span_u64 functionDirectory, uint32_t relocationAddress, al_span_u8 externalSymbol, al_span_u8 out) {
    const size_t localSymbols = SelfHostMachO__countDirectoryEntries(functionDirectory);
    const size_t nsyms = (localSymbols + 1);
    const size_t alignedText = ((textLength + 3) & (~(3)));
    const size_t reloff = (SelfHostMachO__headerSize() + alignedText);
    const size_t symoff = (reloff + 8);
    const size_t stroff = (symoff + (nsyms * 16));
    const size_t baseString = SelfHostMachO__measureStrtab(tokens, functionDirectory, localSymbols);
    const size_t strsize = ((((baseString + externalSymbol.count) + 2) + 3) & (~(3)));
    const size_t total = (stroff + strsize);
    if (total > out.count) {
        return 0;
    }
    const size_t p = SelfHostMachO__emitHeaders(out, textLength, reloff, 1, symoff, nsyms, stroff, strsize);
    for (size_t i = 0; i < alignedText; ++i) {
        out.ptr[(p + i)] = ((((i < textLength) && (i < code.count))) ? (code.ptr[i]) : (0));
    }
    const size_t _r1 = SelfHostMachO__writeLe32(out, reloff, relocationAddress);
    (void)_r1;
    const uint32_t rInfo = (((uint32_t)(localSymbols)) | 754974720);
    const size_t _r2 = SelfHostMachO__writeLe32(out, (reloff + 4), rInfo);
    (void)_r2;
    SelfHostMachO__writeSymtabAndStrtab(src, tokens, functionDirectory, localSymbols, symoff, stroff, strsize, out);
    const size_t externalStringOffset = baseString;
    const size_t externalNlist = (symoff + (localSymbols * 16));
    const size_t _e1 = SelfHostMachO__writeLe32(out, externalNlist, ((uint32_t)(externalStringOffset)));
    (void)_e1;
    const size_t _e2 = SelfHostMachO__writeLe32(out, (externalNlist + 4), 1);
    (void)_e2;
    const size_t _e3 = SelfHostMachO__writeLe64(out, (externalNlist + 8), 0);
    (void)_e3;
    for (size_t k = 0; k < externalSymbol.count; ++k) {
        if (((stroff + externalStringOffset) + k) < out.count) {
            out.ptr[((stroff + externalStringOffset) + k)] = externalSymbol.ptr[k];
        }
    }
    return total;
}

size_t al_emit_macho_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t textLength, al_span_u64 functionDirectory, al_span_u8 out) {
    return SelfHostMachO__emitObject(src, tokens, code, textLength, functionDirectory, out);
}

AL_INTERNAL size_t al_emit_macho_object_reloc(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t textLength, al_span_u64 functionDirectory, uint32_t relocationAddress, al_span_u8 externalSymbol, al_span_u8 out) {
    return SelfHostMachO__emitObjectWithBranch26Relocation(src, tokens, code, textLength, functionDirectory, relocationAddress, externalSymbol, out);
}

AL_INTERNAL size_t SelfHostElf64__ehdrSize(void) {
    return 64;
}

AL_INTERNAL size_t SelfHostElf64__shdrSize(void) {
    return 64;
}

AL_INTERNAL size_t SelfHostElf64__symbolSize(void) {
    return 24;
}

AL_INTERNAL size_t SelfHostElf64__align8(size_t n) {
    return ((n + 7) & (~(7)));
}

AL_INTERNAL size_t SelfHostElf64__writeLe16(al_span_u8 out, size_t pos, uint16_t v) {
    if ((pos + 2) <= out.count) {
        out.ptr[pos] = ((uint8_t)((v & 255)));
        out.ptr[(pos + 1)] = ((uint8_t)(((v >> 8) & 255)));
    }
    return (pos + 2);
}

AL_INTERNAL size_t SelfHostElf64__writeLe32(al_span_u8 out, size_t pos, uint32_t v) {
    if ((pos + 4) <= out.count) {
        out.ptr[pos] = ((uint8_t)((v & 255)));
        out.ptr[(pos + 1)] = ((uint8_t)(((v >> 8) & 255)));
        out.ptr[(pos + 2)] = ((uint8_t)(((v >> 16) & 255)));
        out.ptr[(pos + 3)] = ((uint8_t)(((v >> 24) & 255)));
    }
    return (pos + 4);
}

AL_INTERNAL size_t SelfHostElf64__writeLe64(al_span_u8 out, size_t pos, uint64_t v) {
    const size_t mid = SelfHostElf64__writeLe32(out, pos, ((uint32_t)((v & 4294967295ULL))));
    return SelfHostElf64__writeLe32(out, mid, ((uint32_t)(((v >> 32) & 4294967295ULL))));
}

AL_INTERNAL size_t SelfHostElf64__countSymbols(al_span_u64 functionDirectory) {
    size_t n = 0;
    for (size_t i = 0; i < functionDirectory.count; ++i) {
        if (functionDirectory.ptr[i] == 0) {
            return n;
        }
        n += 1;
    }
    return n;
}

AL_INTERNAL size_t SelfHostElf64__measureStrtab(al_span_u64 tokens, al_span_u64 functionDirectory, size_t nsyms) {
    size_t sz = 1;
    for (size_t i = 0; i < nsyms; ++i) {
        const size_t tidx = ((size_t)(((functionDirectory.ptr[i] >> 32) & 4294967295ULL)));
        const size_t nlen = (((tidx < tokens.count)) ? (tokenLength(tokens.ptr[tidx])) : (0));
        sz += (nlen + 1);
    }
    return SelfHostElf64__align8(sz);
}

AL_INTERNAL void SelfHostElf64__writeEhdr(al_span_u8 out, uint16_t machine, size_t shoff) {
    for (size_t i = 0; i < 64; ++i) {
        if (i < out.count) {
            out.ptr[i] = 0;
        }
    }
    if (out.count < 64) {
        return;
    }
    out.ptr[0] = 127;
    out.ptr[1] = 69;
    out.ptr[2] = 76;
    out.ptr[3] = 70;
    out.ptr[4] = 2;
    out.ptr[5] = 1;
    out.ptr[6] = 1;
    size_t p = 16;
    p = SelfHostElf64__writeLe16(out, p, 1);
    p = SelfHostElf64__writeLe16(out, p, machine);
    p = SelfHostElf64__writeLe32(out, p, 1);
    p = SelfHostElf64__writeLe64(out, p, 0);
    p = SelfHostElf64__writeLe64(out, p, 0);
    p = SelfHostElf64__writeLe64(out, p, ((uint64_t)(shoff)));
    p = SelfHostElf64__writeLe32(out, p, 0);
    p = SelfHostElf64__writeLe16(out, p, 64);
    p = SelfHostElf64__writeLe16(out, p, 0);
    p = SelfHostElf64__writeLe16(out, p, 0);
    p = SelfHostElf64__writeLe16(out, p, 64);
    p = SelfHostElf64__writeLe16(out, p, 5);
    const size_t _end = SelfHostElf64__writeLe16(out, p, 4);
    (void)_end;
}

AL_INTERNAL size_t SelfHostElf64__writeShdr(al_span_u8 out, size_t pos, uint32_t nameOffset, uint32_t shType, uint64_t flags, size_t offset) {
    size_t p = pos;
    p = SelfHostElf64__writeLe32(out, p, nameOffset);
    p = SelfHostElf64__writeLe32(out, p, shType);
    p = SelfHostElf64__writeLe64(out, p, flags);
    p = SelfHostElf64__writeLe64(out, p, 0);
    return SelfHostElf64__writeLe64(out, p, ((uint64_t)(offset)));
}

AL_INTERNAL size_t SelfHostElf64__writeShdrTail(al_span_u8 out, size_t pos, size_t size, uint32_t link, uint32_t info, uint64_t entsize) {
    size_t p = pos;
    p = SelfHostElf64__writeLe64(out, p, ((uint64_t)(size)));
    p = SelfHostElf64__writeLe32(out, p, link);
    p = SelfHostElf64__writeLe32(out, p, info);
    p = SelfHostElf64__writeLe64(out, p, 8);
    return SelfHostElf64__writeLe64(out, p, entsize);
}

AL_INTERNAL void SelfHostElf64__writeShstrtab(al_span_u8 out, size_t pos) {
    for (size_t i = 0; i < 40; ++i) {
        if ((pos + i) < out.count) {
            out.ptr[(pos + i)] = 0;
        }
    }
    if ((pos + 33) > out.count) {
        return;
    }
    out.ptr[(pos + 1)] = 46;
    out.ptr[(pos + 2)] = 116;
    out.ptr[(pos + 3)] = 101;
    out.ptr[(pos + 4)] = 120;
    out.ptr[(pos + 5)] = 116;
    out.ptr[(pos + 7)] = 46;
    out.ptr[(pos + 8)] = 115;
    out.ptr[(pos + 9)] = 121;
    out.ptr[(pos + 10)] = 109;
    out.ptr[(pos + 11)] = 116;
    out.ptr[(pos + 12)] = 97;
    out.ptr[(pos + 13)] = 98;
    out.ptr[(pos + 15)] = 46;
    out.ptr[(pos + 16)] = 115;
    out.ptr[(pos + 17)] = 116;
    out.ptr[(pos + 18)] = 114;
    out.ptr[(pos + 19)] = 116;
    out.ptr[(pos + 20)] = 97;
    out.ptr[(pos + 21)] = 98;
    out.ptr[(pos + 23)] = 46;
    out.ptr[(pos + 24)] = 115;
    out.ptr[(pos + 25)] = 104;
    out.ptr[(pos + 26)] = 115;
    out.ptr[(pos + 27)] = 116;
    out.ptr[(pos + 28)] = 114;
    out.ptr[(pos + 29)] = 116;
    out.ptr[(pos + 30)] = 97;
    out.ptr[(pos + 31)] = 98;
}

AL_INTERNAL void SelfHostElf64__writeSymbolsAndStrings(al_span_u8 src, al_span_u64 tokens, al_span_u64 functionDirectory, size_t nsyms, size_t symoff, size_t stroff, al_span_u8 out) {
    for (size_t i = 0; i < 24; ++i) {
        if ((symoff + i) < out.count) {
            out.ptr[(symoff + i)] = 0;
        }
    }
    if (stroff < out.count) {
        out.ptr[stroff] = 0;
    }
    size_t stringCurrent = 1;
    for (size_t i = 0; i < nsyms; ++i) {
        const uint64_t entry = functionDirectory.ptr[i];
        const uint64_t codeOffset = ((entry >> 16) & 65535);
        const size_t tidx = ((size_t)(((entry >> 32) & 4294967295ULL)));
        const size_t sp = (symoff + ((i + 1) * 24));
        const size_t _s1 = SelfHostElf64__writeLe32(out, sp, ((uint32_t)(stringCurrent)));
        (void)_s1;
        if ((sp + 4) < out.count) {
            out.ptr[(sp + 4)] = 18;
        }
        if ((sp + 5) < out.count) {
            out.ptr[(sp + 5)] = 0;
        }
        const size_t _s2 = SelfHostElf64__writeLe16(out, (sp + 6), 1);
        (void)_s2;
        const size_t _s3 = SelfHostElf64__writeLe64(out, (sp + 8), codeOffset);
        (void)_s3;
        const size_t _s4 = SelfHostElf64__writeLe64(out, (sp + 16), 0);
        (void)_s4;
        if (tidx < tokens.count) {
            const size_t noff = tokenOffset(tokens.ptr[tidx]);
            const size_t nlen = tokenLength(tokens.ptr[tidx]);
            for (size_t k = 0; k < nlen; ++k) {
                if (((noff + k) < src.count) && (((stroff + stringCurrent) + k) < out.count)) {
                    out.ptr[((stroff + stringCurrent) + k)] = src.ptr[(noff + k)];
                }
            }
            stringCurrent += nlen;
        }
        if ((stroff + stringCurrent) < out.count) {
            out.ptr[(stroff + stringCurrent)] = 0;
        }
        stringCurrent += 1;
    }
}

AL_INTERNAL size_t SelfHostElf64__emitObject(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t textLength, al_span_u64 functionDirectory, uint16_t machine, al_span_u8 out) {
    if (textLength > 1000000000) {
        return 0;
    }
    const size_t nsyms = SelfHostElf64__countSymbols(functionDirectory);
    const size_t textOffset = 64;
    const size_t alignedText = SelfHostElf64__align8(textLength);
    const size_t symoff = (textOffset + alignedText);
    const size_t symbolBytes = ((nsyms + 1) * 24);
    const size_t stroff = (symoff + symbolBytes);
    const size_t stringBytes = SelfHostElf64__measureStrtab(tokens, functionDirectory, nsyms);
    const size_t shstroff = (stroff + stringBytes);
    const size_t shoff = (shstroff + 40);
    const size_t total = (shoff + (5 * 64));
    if (total > out.count) {
        return 0;
    }
    SelfHostElf64__writeEhdr(out, machine, shoff);
    for (size_t i = 0; i < alignedText; ++i) {
        out.ptr[(textOffset + i)] = ((((i < textLength) && (i < code.count))) ? (code.ptr[i]) : (0));
    }
    SelfHostElf64__writeSymbolsAndStrings(src, tokens, functionDirectory, nsyms, symoff, stroff, out);
    SelfHostElf64__writeShstrtab(out, shstroff);
    for (size_t i = 0; i < 64; ++i) {
        out.ptr[(shoff + i)] = 0;
    }
    const size_t s1 = SelfHostElf64__writeShdr(out, (shoff + 64), 1, 1, 6, textOffset);
    const size_t _t1 = SelfHostElf64__writeShdrTail(out, s1, textLength, 0, 0, 0);
    (void)_t1;
    const size_t s2 = SelfHostElf64__writeShdr(out, (shoff + 128), 7, 2, 0, symoff);
    const size_t _t2 = SelfHostElf64__writeShdrTail(out, s2, symbolBytes, 3, 1, 24);
    (void)_t2;
    const size_t s3 = SelfHostElf64__writeShdr(out, (shoff + 192), 15, 3, 0, stroff);
    const size_t _t3 = SelfHostElf64__writeShdrTail(out, s3, stringBytes, 0, 0, 0);
    (void)_t3;
    const size_t s4 = SelfHostElf64__writeShdr(out, (shoff + 256), 23, 3, 0, shstroff);
    const size_t _t4 = SelfHostElf64__writeShdrTail(out, s4, 33, 0, 0, 0);
    (void)_t4;
    return total;
}

size_t al_emit_elf64_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t textLength, al_span_u64 functionDirectory, uint16_t machine, al_span_u8 out) {
    return SelfHostElf64__emitObject(src, tokens, code, textLength, functionDirectory, machine, out);
}

