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
AL_INTERNAL uint8_t asciiClass(uint8_t b);
AL_INTERNAL bool isIdentifierContinue(uint8_t b);
AL_INTERNAL bool isUpper(uint8_t b);
AL_INTERNAL uint8_t classifyKeywordLen2(al_span_u8 src, size_t start);
AL_INTERNAL uint8_t classifyKeywordLen3(al_span_u8 src, size_t start);
AL_INTERNAL uint8_t classifyKeywordLen4(al_span_u8 src, size_t start);
AL_INTERNAL uint8_t classifyKeywordLong(al_span_u8 src, size_t start, size_t length);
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
AL_INTERNAL size_t stepStringEscape(al_span_u8 src, size_t i, size_t hashes, al_span_u8 meta);
AL_INTERNAL size_t scanStringEnd(al_span_u8 src, size_t start, size_t prefixLength, size_t hashes, al_span_u8 meta);
AL_INTERNAL size_t scanCharEnd(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scanHexDigits(al_span_u8 src, size_t start);
AL_INTERNAL size_t scanBinaryDigits(al_span_u8 src, size_t start);
AL_INTERNAL size_t scanDecisionDigits(al_span_u8 src, size_t start);
AL_INTERNAL size_t scanRadixPrefix(al_span_u8 src, size_t start);
AL_INTERNAL size_t scanNumberEnd(al_span_u8 src, size_t start, al_span_u8 kindOutput);
AL_INTERNAL size_t multiCharOpcodeLength(uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, al_span_u8 kindOutput);
AL_INTERNAL size_t scanOpcodeEnd(al_span_u8 src, size_t start, al_span_u8 kindOutput);
AL_INTERNAL size_t scanHashOrRaw(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scanBacktickIdentifier(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scanKeypathEnd(al_span_u8 src, size_t start);
AL_INTERNAL size_t scanTagEnd(al_span_u8 src, size_t start);
AL_INTERNAL size_t scanKeypathOrTag(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scanLiteral(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scanIdentEnd(al_span_u8 src, size_t start);
AL_INTERNAL size_t scanIdentifierOrByteString(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scanDotGtOrOpcode(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t skipLineComment(al_span_u8 src, size_t start);
AL_INTERNAL size_t stepTrivia(al_span_u8 src, size_t i, al_span_u8 nl);
AL_INTERNAL size_t skipTrivia(al_span_u8 src, size_t start, al_span_u8 nl);
AL_INTERNAL size_t appendPackedToken(al_span_u64 out, size_t count, uint8_t kind, uint8_t flags, size_t offset, size_t length);
AL_INTERNAL size_t AlLexer__tokenize(al_span_u8 src, al_span_u64 out, al_span_u8 scratch);
AL_INTERNAL uint64_t scanSlowTokenPacked(al_span_u8 src, size_t start, uint8_t cls);
AL_INTERNAL uint64_t scanAnyTokenPacked(al_span_u8 src, size_t start, uint8_t b, uint8_t cls);
AL_INTERNAL uint64_t skipTriviaPacked(al_span_u8 src, size_t start, uint8_t cls);
AL_INTERNAL size_t emitUnclosedComment(al_span_u64 out, size_t count, bool sawNl, size_t start, size_t end, size_t total);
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
AL_INTERNAL bool FormatHelpers__isHorizSpace(uint8_t b);
AL_INTERNAL bool FormatHelpers__isWordByte(uint8_t b);
AL_INTERNAL size_t FormatHelpers__emitByte(al_span_u8 out, size_t pos, uint8_t b);
AL_INTERNAL size_t FormatHelpers__emitSpaces(al_span_u8 out, size_t pos, size_t count);
AL_INTERNAL size_t FormatHelpers__emitRange(al_span_u8 src, size_t lo, size_t hi, al_span_u8 out, size_t pos);
AL_INTERNAL size_t FormatHelpers__trimStart(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL size_t FormatHelpers__trimEnd(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL bool FormatHelpers__startsWithUse(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL int32_t FormatHelpers__compareRanges(al_span_u8 src, size_t aLo, size_t aHi, size_t bLo, size_t bHi);
AL_INTERNAL size_t FormatHelpers__scanQuotedLiteral(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL size_t FormatHelpers__scanTripleQuoteInline(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL size_t FormatHelpers__scanBlockCommentInline(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL size_t FormatHelpers__scanNonCodeAt(al_span_u8 src, size_t i, size_t hi);
AL_INTERNAL bool FormatHelpers__isTripleAt(al_span_u8 src, size_t i, size_t hi);
AL_INTERNAL bool FormatHelpers__isTwoBytesAt(al_span_u8 src, size_t i, size_t hi, uint8_t b0, uint8_t b1);
AL_INTERNAL size_t FormatHelpers__stepMultilineInBlock(al_span_u8 src, size_t i, size_t hi, al_span_usize st, size_t bcSlot);
AL_INTERNAL size_t FormatHelpers__stepMultilineNormal(al_span_u8 src, size_t i, size_t hi, al_span_usize st, size_t tqSlot, size_t bcSlot);
AL_INTERNAL void FormatHelpers__scanMultilineState(al_span_u8 src, size_t lo, size_t hi, al_span_usize st, size_t tqSlot, size_t bcSlot);
AL_INTERNAL bool FormatHelpers__lineHasSemicolon(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL size_t FormatHelpers__findLineComment(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL size_t FormatHelpers__countLeadingCloses(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL bool FormatHelpers__isContinuationStart(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL bool FormatHelpers__isRedundantVoidAt(al_span_u8 src, size_t i, size_t hi);
AL_INTERNAL size_t FormatHelpers__skipRedundantVoid(al_span_u8 src, size_t i, size_t hi);
AL_INTERNAL bool FormatHelpers__isWord4At(al_span_u8 src, size_t i, size_t hi, uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3);
AL_INTERNAL bool FormatHelpers__isWord5Where(al_span_u8 src, size_t i, size_t hi);
AL_INTERNAL bool FormatHelpers__isVoidReturnFollower(al_span_u8 src, size_t after, size_t hi);
AL_INTERNAL bool FormatHelpers__isScopeResetByte(uint8_t c);
AL_INTERNAL size_t FormatHelpers__stepVoidPrefixTopLevel(al_span_u8 src, size_t lo, size_t k, size_t limitIdx, al_span_usize st);
AL_INTERNAL size_t FormatHelpers__stepVoidPrefixScan(al_span_u8 src, size_t lo, size_t k, size_t limitIdx, al_span_usize st);
AL_INTERNAL bool FormatHelpers__isReturnVoidAt(al_span_u8 src, size_t lo, size_t i, size_t hi, size_t startParenDepth);
AL_INTERNAL bool FormatHelpers__shouldSpaceBrace(uint8_t prev, uint8_t next);
AL_INTERNAL bool FormatHelpers__shouldDropSpace(uint8_t nc);
AL_INTERNAL size_t FormatHelpers__emitSpacedSpace(al_span_u8 src, size_t i, size_t hi, uint8_t prev, al_span_u8 out, size_t pos);
AL_INTERNAL bool FormatHelpers__startsWithDocComment(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL bool FormatHelpers__startsWithPubDecl(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL bool FormatHelpers__equalsLit(al_span_u8 src, size_t lo, size_t hi, al_span_u8 pat);
AL_INTERNAL bool FormatHelpers__startsWithLitBytes(al_span_u8 src, size_t lo, size_t hi, al_span_u8 pat);
AL_INTERNAL bool FormatHelpers__isStandaloneModifierLine(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL bool FormatHelpers__isClosingDelim(uint8_t b);
AL_INTERNAL bool FormatHelpers__isTrailingCommaBeforeClose(al_span_u8 src, size_t i, size_t hi);
AL_INTERNAL bool FormatHelpers__lineHasTrailingComma(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL size_t FormatHelpers__emitCodeByte(al_span_u8 src, size_t i, size_t hi, uint8_t prev, bool stripComma, al_span_u8 out, size_t startPos);
AL_INTERNAL bool FormatHelpers__shouldStripVoid(al_span_u8 src, size_t lo, size_t i, size_t hi, bool enabled, size_t startParenDepth);
AL_INTERNAL size_t FormatHelpers__clampPos(size_t v);
AL_INTERNAL uint8_t FormatHelpers__nextPrevAfterCode(uint8_t c, size_t oldPos, size_t newPos);
AL_INTERNAL size_t FormatHelpers__emitSpacedCode(al_span_u8 src, size_t lo, size_t hi, al_span_u8 out, size_t startPos, uint32_t codeFlags);
AL_INTERNAL size_t FormatHelpers__clampOff(uint32_t raw, size_t cap);
AL_INTERNAL size_t FormatHelpers__clampEnd(uint32_t raw, size_t lo, size_t cap);
AL_INTERNAL void FormatHelpers__sortRangePairs(al_span_u8 src, al_span_u32 starts, al_span_u32 ends, size_t count);
AL_INTERNAL size_t FormatHelpers__emitSortedImports(al_span_u8 src, al_span_u32 starts, al_span_u32 ends, size_t count, al_span_u8 out, size_t startPos);
AL_INTERNAL uint32_t AlStyleDirectives__ruleBit(uint32_t code);
AL_INTERNAL bool AlStyleDirectives__startsWithLit(al_span_u8 src, size_t lo, size_t hi, al_span_u8 pat);
AL_INTERNAL bool AlStyleDirectives__wordEquals(al_span_u8 src, size_t lo, size_t hi, al_span_u8 pat);
AL_INTERNAL size_t AlStyleDirectives__scanRuleTokenEnd(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL uint32_t AlStyleDirectives__matchRuleBitLow(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL size_t AlStyleDirectives__findReasonSplit(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL bool AlStyleDirectives__hasNonEmptyReason(al_span_u8 src, size_t dashAt, size_t hi);
AL_INTERNAL uint32_t AlStyleDirectives__matchRuleBitExtra(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL uint32_t AlStyleDirectives__matchRuleBitHigh(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL void AlStyleDirectives__applyRuleBit(uint32_t bit, al_span_u32 acc);
AL_INTERNAL uint32_t AlStyleDirectives__parseRuleMask(al_span_u8 src, size_t lo, size_t hi);
AL_INTERNAL uint64_t AlStyleDirectives__packDirective(uint32_t action, uint32_t mask, bool hasReason);
AL_INTERNAL bool AlStyleDirectives__isSepOrEnd(al_span_u8 src, size_t idx, size_t hi);
AL_INTERNAL uint32_t AlStyleDirectives__matchScopeAt(al_span_u8 src, size_t lo, size_t hi, uint32_t verb);
AL_INTERNAL uint64_t AlStyleDirectives__parseScopeAndRules(al_span_u8 src, size_t lo, size_t hi, uint32_t verb, bool isTrailing);
AL_INTERNAL uint64_t AlStyleDirectives__parseComment(al_span_u8 src, size_t cmtAt, size_t hi, bool isTrailing);
AL_INTERNAL uint32_t AlStyleDirectives__stepLineDirectivesAt(uint64_t packed, al_span_usize st, size_t offset);
AL_INTERNAL uint32_t AlStyleDirectives__parseAndStep(al_span_u8 src, size_t cmtAt, size_t hi, bool isTrailing, al_span_usize st, size_t offset);
AL_INTERNAL size_t SelfHostLinter__maximumFileLines(void);
AL_INTERNAL size_t SelfHostLinter__maxFunctionLines(void);
AL_INTERNAL size_t SelfHostLinter__maximumParameters(void);
AL_INTERNAL size_t SelfHostLinter__maxComplexity(void);
AL_INTERNAL bool SelfHostLinter__isBranchToken(uint8_t kind);
AL_INTERNAL bool SelfHostLinter__isOpenDelimiter(uint8_t kind);
AL_INTERNAL bool SelfHostLinter__isCloseDelimiter(uint8_t kind);
AL_INTERNAL size_t SelfHostLinter__countLinesIn(al_span_u8 src, size_t start, size_t end);
AL_INTERNAL bool SelfHostLinter__isTrailingComma(al_span_u64 tokens, size_t i, size_t end);
AL_INTERNAL size_t SelfHostLinter__countParameters(al_span_u64 tokens, size_t lparenIndex);
AL_INTERNAL size_t SelfHostLinter__measureComplexity(al_span_u64 tokens, size_t start, size_t end);
AL_INTERNAL bool SelfHostLinter__hasRedundantTotal(al_span_u8 src, al_span_u64 tokens, size_t bracePosition);
AL_INTERNAL uint64_t SelfHostLinter__auditBodyWith(al_span_u8 src, al_span_u64 tokens, size_t bracePosition, size_t maximumFunctionLines, size_t maximumComplexity);
AL_INTERNAL size_t SelfHostLinter__skipSpecBlock(al_span_u8 src, al_span_u64 tokens, size_t pos);
AL_INTERNAL uint64_t SelfHostLinter__checkSpecRedundantTotal(al_span_u8 src, al_span_u64 tokens, size_t pos, bool checkTotal);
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
AL_INTERNAL void SelfHostGraph__tarjanPopScc(size_t rootU, al_span_u32 state, al_span_u32 tarjanStack, al_span_u8 onStack, al_span_u32 outCompId);
AL_INTERNAL void SelfHostGraph__tarjanPushNode(size_t nodeU, al_span_u32 rowPointer, al_span_u32 state, al_span_u32 work, al_span_u32 disc, al_span_u32 low, al_span_u32 tarjanStack, al_span_u8 onStack);
AL_INTERNAL bool SelfHostGraph__tarjanBoundsOk(size_t nodeCount2, al_span_u32 rowPointer, al_span_u32 work, al_span_u32 disc, al_span_u32 low, al_span_u32 tarjanStack, al_span_u8 onStack, al_span_u32 outCompId);
AL_INTERNAL void SelfHostGraph__tarjanFinishFrame(size_t nodeCount2, size_t u, size_t dTop, al_span_u32 state, al_span_u32 work, al_span_u32 disc, al_span_u32 low, al_span_u32 tarjanStack, al_span_u8 onStack, al_span_u32 outCompId);
AL_INTERNAL void SelfHostGraph__tarjanStepFrame(size_t nodeCount2, al_span_u32 rowPointer, al_span_u32 colIndex, al_span_u32 state, al_span_u32 work, al_span_u32 disc, al_span_u32 low, al_span_u32 tarjanStack, al_span_u8 onStack, al_span_u32 outCompId);
AL_INTERNAL size_t SelfHostGraph__tarjanScc(size_t nodeCount2, al_span_u32 rowPointer, al_span_u32 colIndex, al_span_u32 work, al_span_u32 disc, al_span_u32 low, al_span_u32 tarjanStack, al_span_u8 onStack, al_span_u32 outCompId);
AL_INTERNAL uint32_t SessionSafetyChecker__expandFrontier(size_t stateCount, al_span_u32 rowPtr, al_span_u32 colIdx, uint32_t curDepth, al_span_u32 dist);
AL_INTERNAL size_t SessionSafetyChecker__findForbiddenHit(size_t stateCount, al_span_u32 dist, al_span_u8 forbiddenMask, uint32_t curDepth);
AL_INTERNAL uint32_t SessionSafetyChecker__countReachable(size_t stateCount, al_span_u32 dist);
AL_INTERNAL uint32_t SessionSafetyChecker__checkSessionSafety(size_t stateCount, al_span_u32 rowPtr, al_span_u32 colIdx, al_span_u8 forbiddenMask, al_span_u32 dist, al_span_u32 outMeta);
AL_INTERNAL uint8_t SatSolver__evalLit(al_span_u8 assign, uint32_t lit);
AL_INTERNAL void SatSolver__assignLit(uint32_t lit, al_span_u8 assign, al_span_u32 trail, al_span_u32 state);
AL_INTERNAL void SatSolver__scanClause(al_span_u32 cnf, size_t cStart, size_t cnfLen, al_span_u8 assign, al_span_u32 res);
AL_INTERNAL uint32_t SatSolver__propagate(al_span_u32 cnf, size_t cnfLen, al_span_u8 assign, al_span_u32 trail, al_span_u32 state);
AL_INTERNAL size_t SatSolver__pickNextVar(al_span_u8 assign, size_t numVars);
AL_INTERNAL void SatSolver__unwindTrail(al_span_u8 assign, al_span_u32 trail, al_span_u32 state, size_t toMark);
AL_INTERNAL bool SatSolver__backtrack(al_span_u8 assign, al_span_u32 trail, al_span_u32 decStack, al_span_u32 markStack, al_span_u32 state);
AL_INTERNAL uint32_t SatSolver__stepSolveDecision(size_t numVars, al_span_u8 assign, al_span_u32 trail, al_span_u32 decStack, al_span_u32 markStack, al_span_u32 state);
AL_INTERNAL bool SatSolver__satBoundsOk(size_t numVars, al_span_u8 assign, al_span_u32 trail, al_span_u32 decStack, al_span_u32 markStack);
AL_INTERNAL uint32_t SatSolver__solve(al_span_u32 cnf, size_t cnfLen, size_t numVars, uint32_t maxSteps, al_span_u8 assign, al_span_u32 trail, al_span_u32 decStack, al_span_u32 markStack);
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
AL_INTERNAL uint32_t SelfHostSha256__rotr(uint32_t x, uint32_t n);
AL_INTERNAL uint32_t SelfHostSha256__loadBe32(al_span_u8 buf, size_t off);
AL_INTERNAL void SelfHostSha256__storeBe32(al_span_u8 out, size_t off, uint32_t v);
AL_INTERNAL void SelfHostSha256__fillKLow(al_span_u32 k);
AL_INTERNAL void SelfHostSha256__fillKHigh(al_span_u32 k);
AL_INTERNAL void SelfHostSha256__compressAt(al_span_u32 h, al_span_u8 buf, size_t base, al_span_u32 k, al_span_u32 w);
AL_INTERNAL void SelfHostSha256__initHash(al_span_u32 h);
AL_INTERNAL void SelfHostSha256__hashBytes(al_span_u8 msg, size_t totalLen, al_span_u8 outDigest);
AL_INTERNAL uint8_t SelfHostSha256__nibbleHex(uint8_t nib);
AL_INTERNAL void SelfHostSha256__hashHex(al_span_u8 msg, size_t totalLen, al_span_u8 outHex);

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

AL_INTERNAL uint8_t asciiClass(uint8_t b) {
    if (b >= 128) {
        return 64;
    }
    if (isIdentifierStart(b)) {
        return 0;
    }
    if (isDigit(b)) {
        return 1;
    }
    const uint8_t d = singleDelimiterKind(b);
    if (d != 0) {
        return d;
    }
    switch (b) {
        case 32:
            return 128;
        case 10:
            return 129;
        case 9:
        case 13:
            return 130;
        case 47:
            return 131;
        default:
            return 64;
    }
}

AL_INTERNAL bool isIdentifierContinue(uint8_t b) {
    return (isIdentifierStart(b) || isDigit(b));
}

AL_INTERNAL bool isUpper(uint8_t b) {
    return ((b >= 65) && (b <= 90));
}

AL_INTERNAL uint8_t classifyKeywordLen2(al_span_u8 src, size_t start) {
    const uint32_t w = (((uint32_t)(src.ptr[start])) | (((uint32_t)(src.ptr[(start + 1)])) << 8));
    switch (w) {
        case 26217:
            return 14;
        case 28265:
            return 20;
        case 29537:
            return 21;
        case 29545:
            return 22;
        default:
            return 25;
    }
}

AL_INTERNAL uint8_t classifyKeywordLen3(al_span_u8 src, size_t start) {
    const uint32_t w = ((((uint32_t)(src.ptr[start])) | (((uint32_t)(src.ptr[(start + 1)])) << 8)) | (((uint32_t)(src.ptr[(start + 2)])) << 16));
    switch (w) {
        case 6582125:
            return 1;
        case 6648693:
            return 2;
        case 6452592:
            return 3;
        case 7239014:
            return 4;
        case 7628140:
            return 11;
        case 7496054:
            return 12;
        case 7632237:
            return 13;
        case 7499622:
            return 16;
        default:
            return 25;
    }
}

AL_INTERNAL uint8_t classifyKeywordLen4(al_span_u8 src, size_t start) {
    const uint32_t w = (((((uint32_t)(src.ptr[start])) | (((uint32_t)(src.ptr[(start + 1)])) << 8)) | (((uint32_t)(src.ptr[(start + 2)])) << 16)) | (((uint32_t)(src.ptr[(start + 3)])) << 24));
    switch (w) {
        case 1701869940:
            return 5;
        case 1836412517:
            return 7;
        case 1702060387:
            return 8;
        case 1702063205:
            return 15;
        case 1752459639:
            return 19;
        case 1702195828:
            return 23;
        default:
            return 25;
    }
}

AL_INTERNAL uint8_t classifyKeywordLong(al_span_u8 src, size_t start, size_t length) {
    const uint64_t w5 = ((((((uint64_t)(src.ptr[start])) | (((uint64_t)(src.ptr[(start + 1)])) << 8)) | (((uint64_t)(src.ptr[(start + 2)])) << 16)) | (((uint64_t)(src.ptr[(start + 3)])) << 24)) | (((uint64_t)(src.ptr[(start + 4)])) << 32));
    if (length == 5) {
        if (w5 == 491327481188ULL) {
            return 18;
        }
        if (w5 == 435728179558ULL) {
            return 24;
        }
        return 25;
    }
    const uint64_t w6 = (w5 | (((uint64_t)(src.ptr[(start + 5)])) << 40));
    if (length == 6) {
        if (w6 == 127970521019507ULL) {
            return 6;
        }
        if (w6 == 114776364119923ULL) {
            return 9;
        }
        if (w6 == 121437875889522ULL) {
            return 17;
        }
        return 25;
    }
    const uint64_t w7 = (w6 | (((uint64_t)(src.ptr[(start + 6)])) << 48));
    if (w7 == 32770348699510116ULL) {
        return 10;
    } else {
        return 25;
    }
}

AL_INTERNAL uint8_t classifyKeywordSWAR(al_span_u8 src, size_t start, size_t length) {
    if ((length < 2) || (length > 7)) {
        return 25;
    }
    const uint8_t b0 = src.ptr[start];
    if ((b0 < 97) || (b0 > 119)) {
        return 25;
    }
    switch (length) {
        case 2:
            return classifyKeywordLen2(src, start);
        case 3:
            return classifyKeywordLen3(src, start);
        case 4:
            return classifyKeywordLen4(src, start);
        default:
            return classifyKeywordLong(src, start, length);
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
            depth = (depth + 1);
            i += 2;
        } else {
            if ((((i + 1) < n) && (src.ptr[i] == 42)) && (src.ptr[(i + 1)] == 47)) {
                depth = (depth - 1);
                i += 2;
            } else {
                i += 1;
            }
        }
    }
    if (depth > 0) {
        nl.ptr[1] = 1;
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
    {
        const size_t __al_end_h = (hashes);
        for (size_t h = (1), __al_done_h = 0; !__al_done_h && h <= __al_end_h; __al_done_h = (h == __al_end_h), h += !__al_done_h) {
            if (src.ptr[(pos + h)] != 35) {
                return false;
            }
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
            depth = (depth + 1);
        } else {
            if (src.ptr[i] == 41) {
                depth = (depth - 1);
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

AL_INTERNAL size_t stepStringEscape(al_span_u8 src, size_t i, size_t hashes, al_span_u8 meta) {
    const size_t n = src.count;
    if (matchesInterp(src, i, hashes)) {
        meta.ptr[1] = (meta.ptr[1] | 8);
        const size_t nextPos = ((i + 2) + hashes);
        return (((nextPos <= n)) ? (skipInterpParens(src, nextPos)) : (n));
    }
    if ((hashes == 0) && ((i + 1) < n)) {
        meta.ptr[1] = (meta.ptr[1] | 8);
        return (i + 2);
    }
    return (i + 1);
}

AL_INTERNAL size_t scanStringEnd(al_span_u8 src, size_t start, size_t prefixLength, size_t hashes, al_span_u8 meta) {
    const size_t n = src.count;
    const size_t q = ((start + prefixLength) + hashes);
    const bool isTriple = isTripleQuote(src, q);
    const size_t qCount = ((isTriple) ? (3) : (1));
    size_t i = (q + qCount);
    if (i > n) {
        return n;
    }
    while (i < n) {
        const uint8_t ch = src.ptr[i];
        if (ch == 92) {
            i = stepStringEscape(src, i, hashes, meta);
            continue;
        }
        if ((ch == 34) && matchesCloseDelimiter(src, i, qCount, hashes)) {
            const size_t closeEnd = ((i + qCount) + hashes);
            return (((closeEnd <= n)) ? (closeEnd) : (n));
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

AL_INTERNAL size_t scanRadixPrefix(al_span_u8 src, size_t start) {
    const size_t n = src.count;
    if ((src.ptr[start] != 48) || ((start + 2) > n)) {
        return 0;
    }
    const uint8_t next = src.ptr[(start + 1)];
    if ((next == 120) || (next == 88)) {
        return scanHexDigits(src, (start + 2));
    }
    if ((next == 98) || (next == 66)) {
        return scanBinaryDigits(src, (start + 2));
    }
    return 0;
}

AL_INTERNAL size_t scanNumberEnd(al_span_u8 src, size_t start, al_span_u8 kindOutput) {
    const size_t n = src.count;
    kindOutput.ptr[0] = 26;
    const size_t radixEnd = scanRadixPrefix(src, start);
    if (radixEnd != 0) {
        return radixEnd;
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
    if ((multi != 0) && ((start + multi) <= n)) {
        return (start + multi);
    }
    const uint8_t two = twoCharOpcode(b0, b1);
    if ((two != 0) && ((start + 2) <= n)) {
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

AL_INTERNAL size_t scanKeypathEnd(al_span_u8 src, size_t start) {
    const size_t n = src.count;
    size_t i = (start + 1);
    while ((i < n) && (isIdentifierContinue(src.ptr[i]) || (src.ptr[i] == 46))) {
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t scanTagEnd(al_span_u8 src, size_t start) {
    const size_t n = src.count;
    size_t i = (start + 1);
    while ((i < n) && isIdentifierContinue(src.ptr[i])) {
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t scanKeypathOrTag(al_span_u8 src, size_t start, al_span_u8 meta) {
    if ((start + 1) >= src.count) {
        return 0;
    }
    const uint8_t b = src.ptr[start];
    const uint8_t next = src.ptr[(start + 1)];
    if ((b == 92) && ((next == 46) || isUpper(next))) {
        meta.ptr[0] = 31;
        return scanKeypathEnd(src, start);
    }
    if ((b == 64) && isIdentifierStart(next)) {
        meta.ptr[0] = 32;
        return scanTagEnd(src, start);
    }
    if ((b == 36) && isIdentifierStart(next)) {
        meta.ptr[0] = 25;
        return scanTagEnd(src, start);
    }
    return 0;
}

AL_INTERNAL size_t scanLiteral(al_span_u8 src, size_t start, al_span_u8 meta) {
    const uint8_t b = src.ptr[start];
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
    return scanKeypathOrTag(src, start, meta);
}

AL_INTERNAL size_t scanIdentEnd(al_span_u8 src, size_t start) {
    const size_t n = src.count;
    size_t i = (start + 1);
    while ((i < n) && (asciiClass(src.ptr[i]) <= 1)) {
        i += 1;
    }
    return i;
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
    const size_t end = scanIdentEnd(src, start);
    meta.ptr[0] = classifyKeywordSWAR(src, start, (end - start));
    return end;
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

AL_INTERNAL size_t stepTrivia(al_span_u8 src, size_t i, al_span_u8 nl) {
    const size_t n = src.count;
    const uint8_t b = src.ptr[i];
    if (((b == 32) || (b == 9)) || (b == 13)) {
        return (i + 1);
    }
    if (b == 10) {
        nl.ptr[0] = 1;
        return (i + 1);
    }
    if ((b == 47) && ((i + 1) < n)) {
        if (src.ptr[(i + 1)] == 47) {
            return skipLineComment(src, i);
        }
        if (src.ptr[(i + 1)] == 42) {
            return skipBlockComment(src, i, nl);
        }
    }
    return i;
}

AL_INTERNAL size_t skipTrivia(al_span_u8 src, size_t start, al_span_u8 nl) {
    const size_t n = src.count;
    size_t i = start;
    while (i < n) {
        if (((i + 4) <= n) && (((((src.ptr[i] ^ 32) | (src.ptr[(i + 1)] ^ 32)) | (src.ptr[(i + 2)] ^ 32)) | (src.ptr[(i + 3)] ^ 32)) == 0)) {
            i = (i + 4);
            continue;
        }
        const size_t next = stepTrivia(src, i, nl);
        if (next == i) {
            return i;
        }
        i = next;
    }
    return i;
}

AL_INTERNAL size_t appendPackedToken(al_span_u64 out, size_t count, uint8_t kind, uint8_t flags, size_t offset, size_t length) {
    if (count < out.count) {
        out.ptr[count] = packToken(kind, flags, offset, length);
        return (count + 1);
    }
    return count;
}

AL_INTERNAL size_t AlLexer__tokenize(al_span_u8 src, al_span_u64 out, al_span_u8 scratch) {
    return al_lex_tokenize(src, out, scratch);
}

AL_INTERNAL uint64_t scanSlowTokenPacked(al_span_u8 src, size_t start, uint8_t cls) {
    uint8_t __al_stack_meta[2] = { 0 };
    al_span_u8 meta = { .ptr = __al_stack_meta, .count = 2u };
    size_t end = (start + 1);
    if (cls == 0) {
        end = scanIdentifierOrByteString(src, start, meta);
    } else {
        if (cls == 1) {
            end = scanNumberEnd(src, start, meta);
        } else {
            const size_t specialEnd = scanLiteral(src, start, meta);
            end = (((specialEnd != 0)) ? (specialEnd) : (scanDotGtOrOpcode(src, start, meta)));
        }
    }
    return (((((uint64_t)(meta.ptr[0])) << 56) | (((uint64_t)((meta.ptr[1] & 15))) << 52)) | (((uint64_t)(end)) & 4294967295ULL));
}

AL_INTERNAL uint64_t scanAnyTokenPacked(al_span_u8 src, size_t start, uint8_t b, uint8_t cls) {
    if ((cls == 0) && (b != 98)) {
        const size_t end = scanIdentEnd(src, start);
        const size_t len = (end - start);
        const uint8_t kind = ((((((len >= 2) && (len <= 7)) && (b >= 97)) && (b <= 119))) ? (classifyKeywordSWAR(src, start, len)) : (25));
        return ((((uint64_t)(kind)) << 56) | (((uint64_t)(end)) & 4294967295ULL));
    }
    if ((cls >= 33) && (cls <= 41)) {
        return ((((uint64_t)(cls)) << 56) | (((uint64_t)((start + 1))) & 4294967295ULL));
    }
    return scanSlowTokenPacked(src, start, cls);
}

AL_INTERNAL uint64_t skipTriviaPacked(al_span_u8 src, size_t start, uint8_t cls) {
    if (cls == 128) {
        const size_t s1 = (start + 1);
        if ((s1 >= src.count) || (asciiClass(src.ptr[s1]) < 128)) {
            return (((uint64_t)(s1)) & 4294967295ULL);
        }
    }
    uint8_t __al_stack_nl[2] = { 0 };
    al_span_u8 nl = { .ptr = __al_stack_nl, .count = 2u };
    const size_t nextI = skipTrivia(src, start, nl);
    const uint64_t nlBit = (((nl.ptr[0] != 0)) ? ((((uint64_t)(1)) << 56)) : (0));
    const uint64_t unclosedBit = (((nl.ptr[1] != 0)) ? ((((uint64_t)(1)) << 52)) : (0));
    return ((nlBit | unclosedBit) | (((uint64_t)(nextI)) & 4294967295ULL));
}

AL_INTERNAL size_t emitUnclosedComment(al_span_u64 out, size_t count, bool sawNl, size_t start, size_t end, size_t total) {
    const size_t c1 = appendPackedToken(out, count, 86, ((sawNl) ? (1) : (0)), start, (end - start));
    return appendPackedToken(out, c1, 0, 0, total, 0);
}

size_t al_lex_tokenize(al_span_u8 src, al_span_u64 out, al_span_u8 scratch) {
    const size_t n = src.count;
    const size_t _unusedScratch = scratch.count;
    (void)_unusedScratch;
    size_t i = 0;
    size_t count = 0;
    bool firstToken2 = true;
    while (i < n) {
        const size_t triviaStart = i;
        uint8_t b = src.ptr[i];
        uint8_t cls = asciiClass(b);
        bool sawNl = false;
        if (cls >= 128) {
            const uint64_t tr = skipTriviaPacked(src, i, cls);
            const size_t nextI = ((size_t)((tr & 4294967295ULL)));
            sawNl = (((tr >> 56) & 1) != 0);
            if (((tr >> 52) & 1) != 0) {
                return emitUnclosedComment(out, count, sawNl, triviaStart, nextI, n);
            }
            i = nextI;
            if (i >= n) {
                return appendPackedToken(out, count, 0, ((sawNl) ? (1) : (0)), n, 0);
            }
            b = src.ptr[i];
            cls = asciiClass(b);
        }
        const uint64_t tok = scanAnyTokenPacked(src, i, b, cls);
        const size_t end = ((size_t)((tok & 4294967295ULL)));
        const uint8_t flags = ((((sawNl) ? (1) : (0)) | (((firstToken2 || (i > triviaStart))) ? (0) : (2))) | ((uint8_t)(((tok >> 52) & 15))));
        count = appendPackedToken(out, count, ((uint8_t)(((tok >> 56) & 255))), flags, i, (end - i));
        i = end;
        firstToken2 = false;
    }
    return appendPackedToken(out, count, 0, 0, n, 0);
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
    const size_t base = ((size_t)(meta.ptr[4]));
    if ((base >= tokens.count) || (offset >= (tokens.count - base))) {
        return 0;
    }
    return tokens.ptr[(base + offset)];
}

AL_INTERNAL uint64_t advanceToken(al_span_u64 tokens, al_span_u64 meta) {
    const size_t idx = ((size_t)(meta.ptr[4]));
    const uint64_t tok = (((idx < tokens.count)) ? (tokens.ptr[idx]) : (0));
    if ((idx < tokens.count) && ((idx + 1) < tokens.count)) {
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
    for (size_t _step = 0; _step < tokens.count; ++_step) {
        if (tokenKind(currentToken(tokens, meta)) != 40) {
            break;
        }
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
    if ((off > src.count) || (expectedLength > (src.count - off))) {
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
    if ((off > src.count) || (9 > (src.count - off))) {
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
    if ((off > src.count) || (10 > (src.count - off))) {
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
            depth = (depth + 1);
        } else {
            if (k == closeK) {
                depth = (depth - 1);
            }
        }
        i += 1;
    }
    return i;
}

AL_INTERNAL uint64_t ModuleChecker__auditSpecEffects(al_span_u8 src, al_span_u64 tokens, size_t bracePosition, uint64_t policy, al_span_u8 divideFlag) {
    const size_t end = ModuleChecker__skipBalanced(tokens, bracePosition, 33, 34);
    if ((bracePosition + 1) > end) {
        return 0;
    }
    uint64_t errCode = 0;
    for (size_t s = (bracePosition + 1); s < end; ++s) {
        if ((policy == 3) && isWord(src, tokens.ptr[s], 111490396024437ULL, 6)) {
            errCode = 2;
        } else {
            if (isWord(src, tokens.ptr[s], 7760228, 3)) {
                divideFlag.ptr[3] = 1;
            }
        }
    }
    return errCode;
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
    if ((pos + 3) > n) {
        return 0;
    }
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
    const bool isLoopKw = ((k == 16) || isWord(src, tokens.ptr[i], 435610544247ULL, 5));
    if (((isLoopKw && (meta.ptr[0] >= 1)) && (state.ptr[3] == 0)) && (!(ModuleChecker__hasLoopLimit(src, tokens, i)))) {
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
            return 0;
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

AL_INTERNAL bool FormatHelpers__isHorizSpace(uint8_t b) {
    return ((b == 32) || (b == 9));
}

AL_INTERNAL bool FormatHelpers__isWordByte(uint8_t b) {
    return (((((b >= 65) && (b <= 90)) || ((b >= 97) && (b <= 122))) || ((b >= 48) && (b <= 57))) || (b == 95));
}

AL_INTERNAL size_t FormatHelpers__emitByte(al_span_u8 out, size_t pos, uint8_t b) {
    if (pos < out.count) {
        out.ptr[pos] = b;
    }
    return (pos + 1);
}

AL_INTERNAL size_t FormatHelpers__emitSpaces(al_span_u8 out, size_t pos, size_t count) {
    size_t p = pos;
    for (size_t _i = 0; _i < count; ++_i) {
        if (p < out.count) {
            out.ptr[p] = 32;
        }
        p = (p + 1);
    }
    return (pos + count);
}

AL_INTERNAL size_t FormatHelpers__emitRange(al_span_u8 src, size_t lo, size_t hi, al_span_u8 out, size_t pos) {
    size_t p = pos;
    for (size_t i = lo; i < hi; ++i) {
        if (p < out.count) {
            out.ptr[p] = src.ptr[i];
        }
        p = (p + 1);
    }
    return (pos + (hi - lo));
}

AL_INTERNAL size_t FormatHelpers__trimStart(al_span_u8 src, size_t lo, size_t hi) {
    size_t i = lo;
    while ((i < hi) && FormatHelpers__isHorizSpace(src.ptr[i])) {
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t FormatHelpers__trimEnd(al_span_u8 src, size_t lo, size_t hi) {
    size_t e = hi;
    while ((e > lo) && (((src.ptr[(e - 1)] == 32) || (src.ptr[(e - 1)] == 9)) || (src.ptr[(e - 1)] == 13))) {
        e -= 1;
    }
    return e;
}

AL_INTERNAL bool FormatHelpers__startsWithUse(al_span_u8 src, size_t lo, size_t hi) {
    return ((((((hi - lo) >= 5) && (src.ptr[lo] == 117)) && (src.ptr[(lo + 1)] == 115)) && (src.ptr[(lo + 2)] == 101)) && (src.ptr[(lo + 3)] == 32));
}

AL_INTERNAL int32_t FormatHelpers__compareRanges(al_span_u8 src, size_t aLo, size_t aHi, size_t bLo, size_t bHi) {
    const size_t lenA = (aHi - aLo);
    const size_t lenB = (bHi - bLo);
    const size_t lim = (((lenA < lenB)) ? (lenA) : (lenB));
    for (size_t i = 0; i < lim; ++i) {
        if (src.ptr[(aLo + i)] < src.ptr[(bLo + i)]) {
            return (-1);
        }
        if (src.ptr[(aLo + i)] > src.ptr[(bLo + i)]) {
            return 1;
        }
    }
    if (lenA < lenB) {
        return (-1);
    }
    if (lenA > lenB) {
        return 1;
    } else {
        return 0;
    }
}

AL_INTERNAL size_t FormatHelpers__scanQuotedLiteral(al_span_u8 src, size_t lo, size_t hi) {
    const uint8_t q = src.ptr[lo];
    size_t i = (lo + 1);
    bool esc = false;
    while (i < hi) {
        const uint8_t c = src.ptr[i];
        if (esc) {
            esc = false;
        } else {
            if (c == 92) {
                esc = true;
            } else {
                if (c == q) {
                    return (i + 1);
                }
            }
        }
        i += 1;
    }
    return hi;
}

AL_INTERNAL size_t FormatHelpers__scanTripleQuoteInline(al_span_u8 src, size_t lo, size_t hi) {
    size_t i = (lo + 3);
    while ((i + 2) < hi) {
        if (((src.ptr[i] == 34) && (src.ptr[(i + 1)] == 34)) && (src.ptr[(i + 2)] == 34)) {
            return (i + 3);
        }
        i += 1;
    }
    return hi;
}

AL_INTERNAL size_t FormatHelpers__scanBlockCommentInline(al_span_u8 src, size_t lo, size_t hi) {
    size_t depth = 1;
    size_t i = (lo + 2);
    while ((i + 1) < hi) {
        const uint8_t c0 = src.ptr[i];
        const uint8_t c1 = src.ptr[(i + 1)];
        if ((c0 == 47) && (c1 == 42)) {
            if (depth < 64) {
                depth += 1;
            }
            i += 2;
        } else {
            if ((c0 == 42) && (c1 == 47)) {
                if (depth <= 1) {
                    return (i + 2);
                }
                depth -= 1;
                i += 2;
            } else {
                i += 1;
            }
        }
    }
    return hi;
}

AL_INTERNAL size_t FormatHelpers__scanNonCodeAt(al_span_u8 src, size_t i, size_t hi) {
    const uint8_t c = src.ptr[i];
    if (c == 34) {
        if ((((hi - i) >= 3) && (src.ptr[(i + 1)] == 34)) && (src.ptr[(i + 2)] == 34)) {
            return FormatHelpers__scanTripleQuoteInline(src, i, hi);
        }
        return FormatHelpers__scanQuotedLiteral(src, i, hi);
    }
    if (c == 39) {
        return FormatHelpers__scanQuotedLiteral(src, i, hi);
    }
    if (((c == 47) && ((hi - i) >= 2)) && (src.ptr[(i + 1)] == 42)) {
        return FormatHelpers__scanBlockCommentInline(src, i, hi);
    }
    return i;
}

AL_INTERNAL bool FormatHelpers__isTripleAt(al_span_u8 src, size_t i, size_t hi) {
    return (((((hi - i) >= 3) && (src.ptr[i] == 34)) && (src.ptr[(i + 1)] == 34)) && (src.ptr[(i + 2)] == 34));
}

AL_INTERNAL bool FormatHelpers__isTwoBytesAt(al_span_u8 src, size_t i, size_t hi, uint8_t b0, uint8_t b1) {
    return ((((hi - i) >= 2) && (src.ptr[i] == b0)) && (src.ptr[(i + 1)] == b1));
}

AL_INTERNAL size_t FormatHelpers__stepMultilineInBlock(al_span_u8 src, size_t i, size_t hi, al_span_usize st, size_t bcSlot) {
    if (FormatHelpers__isTwoBytesAt(src, i, hi, 47, 42)) {
        if (st.ptr[bcSlot] < 64) {
            st.ptr[bcSlot] = (st.ptr[bcSlot] + 1);
        }
        return (i + 2);
    }
    if (FormatHelpers__isTwoBytesAt(src, i, hi, 42, 47)) {
        if (st.ptr[bcSlot] > 0) {
            st.ptr[bcSlot] = (st.ptr[bcSlot] - 1);
        }
        return (i + 2);
    }
    return (i + 1);
}

AL_INTERNAL size_t FormatHelpers__stepMultilineNormal(al_span_u8 src, size_t i, size_t hi, al_span_usize st, size_t tqSlot, size_t bcSlot) {
    if (FormatHelpers__isTwoBytesAt(src, i, hi, 47, 47)) {
        return hi;
    }
    if (FormatHelpers__isTripleAt(src, i, hi)) {
        st.ptr[tqSlot] = 1;
        return (i + 3);
    }
    if (FormatHelpers__isTwoBytesAt(src, i, hi, 47, 42)) {
        st.ptr[bcSlot] = 1;
        return (i + 2);
    }
    const uint8_t c = src.ptr[i];
    if ((c == 34) || (c == 39)) {
        return FormatHelpers__scanQuotedLiteral(src, i, hi);
    }
    return (i + 1);
}

AL_INTERNAL void FormatHelpers__scanMultilineState(al_span_u8 src, size_t lo, size_t hi, al_span_usize st, size_t tqSlot, size_t bcSlot) {
    size_t i = lo;
    while (i < hi) {
        if (st.ptr[tqSlot] != 0) {
            if (FormatHelpers__isTripleAt(src, i, hi)) {
                st.ptr[tqSlot] = 0;
                i += 3;
            } else {
                i += 1;
            }
        } else {
            if (st.ptr[bcSlot] != 0) {
                i = FormatHelpers__stepMultilineInBlock(src, i, hi, st, bcSlot);
            } else {
                i = FormatHelpers__stepMultilineNormal(src, i, hi, st, tqSlot, bcSlot);
            }
        }
    }
}

AL_INTERNAL bool FormatHelpers__lineHasSemicolon(al_span_u8 src, size_t lo, size_t hi) {
    size_t i = lo;
    while (i < hi) {
        const size_t nxt = FormatHelpers__scanNonCodeAt(src, i, hi);
        if (nxt > i) {
            i = nxt;
        } else {
            if (src.ptr[i] == 59) {
                return true;
            } else {
                i += 1;
            }
        }
    }
    return false;
}

AL_INTERNAL size_t FormatHelpers__findLineComment(al_span_u8 src, size_t lo, size_t hi) {
    size_t i = lo;
    while (i < hi) {
        const size_t nxt = FormatHelpers__scanNonCodeAt(src, i, hi);
        if (nxt > i) {
            i = nxt;
        } else {
            if (((src.ptr[i] == 47) && ((i + 1) < hi)) && (src.ptr[(i + 1)] == 47)) {
                return i;
            } else {
                i += 1;
            }
        }
    }
    return hi;
}

AL_INTERNAL size_t FormatHelpers__countLeadingCloses(al_span_u8 src, size_t lo, size_t hi) {
    size_t i = lo;
    while ((i < hi) && (((src.ptr[i] == 125) || (src.ptr[i] == 41)) || (src.ptr[i] == 93))) {
        i += 1;
    }
    return (i - lo);
}

AL_INTERNAL bool FormatHelpers__isContinuationStart(al_span_u8 src, size_t lo, size_t hi) {
    if ((hi - lo) < 2) {
        return false;
    }
    const uint8_t c0 = src.ptr[lo];
    const uint8_t c1 = src.ptr[(lo + 1)];
    if (((c0 == 38) && (c1 == 38)) || ((c0 == 124) && (c1 == 124))) {
        return true;
    }
    return (((c0 == 46) && (c1 != 46)) && FormatHelpers__isWordByte(c1));
}

AL_INTERNAL bool FormatHelpers__isRedundantVoidAt(al_span_u8 src, size_t i, size_t hi) {
    if ((((hi - i) < 7) || (src.ptr[i] != 45)) || (src.ptr[(i + 1)] != 62)) {
        return false;
    }
    const size_t s = FormatHelpers__trimStart(src, (i + 2), hi);
    if ((hi - s) < 4) {
        return false;
    }
    if ((((src.ptr[s] != 118) || (src.ptr[(s + 1)] != 111)) || (src.ptr[(s + 2)] != 105)) || (src.ptr[(s + 3)] != 100)) {
        return false;
    }
    return (((s + 4) == hi) || (!(FormatHelpers__isWordByte(src.ptr[(s + 4)]))));
}

AL_INTERNAL size_t FormatHelpers__skipRedundantVoid(al_span_u8 src, size_t i, size_t hi) {
    if ((!(FormatHelpers__isRedundantVoidAt(src, i, hi)))) {
        return (i + 1);
    }
    const size_t s = FormatHelpers__trimStart(src, (i + 2), hi);
    if ((s + 4) <= hi) {
        return (s + 4);
    } else {
        return hi;
    }
}

AL_INTERNAL bool FormatHelpers__isWord4At(al_span_u8 src, size_t i, size_t hi, uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3) {
    if ((((((hi - i) < 4) || (src.ptr[i] != b0)) || (src.ptr[(i + 1)] != b1)) || (src.ptr[(i + 2)] != b2)) || (src.ptr[(i + 3)] != b3)) {
        return false;
    }
    return (((i + 4) == hi) || (!(FormatHelpers__isWordByte(src.ptr[(i + 4)]))));
}

AL_INTERNAL bool FormatHelpers__isWord5Where(al_span_u8 src, size_t i, size_t hi) {
    if (((((((hi - i) < 5) || (src.ptr[i] != 119)) || (src.ptr[(i + 1)] != 104)) || (src.ptr[(i + 2)] != 101)) || (src.ptr[(i + 3)] != 114)) || (src.ptr[(i + 4)] != 101)) {
        return false;
    }
    return (((i + 5) == hi) || (!(FormatHelpers__isWordByte(src.ptr[(i + 5)]))));
}

AL_INTERNAL bool FormatHelpers__isVoidReturnFollower(al_span_u8 src, size_t after, size_t hi) {
    if ((after >= hi) || (src.ptr[after] == 123)) {
        return true;
    }
    return (FormatHelpers__isWord4At(src, after, hi, 115, 112, 101, 99) || FormatHelpers__isWord5Where(src, after, hi));
}

AL_INTERNAL bool FormatHelpers__isScopeResetByte(uint8_t c) {
    return (((c == 123) || (c == 125)) || (c == 59));
}

AL_INTERNAL size_t FormatHelpers__stepVoidPrefixTopLevel(al_span_u8 src, size_t lo, size_t k, size_t limitIdx, al_span_usize st) {
    const uint8_t c = src.ptr[k];
    if (((c == 60) && (k > lo)) && FormatHelpers__isWordByte(src.ptr[(k - 1)])) {
        if (st.ptr[1] < 16) {
            st.ptr[1] = (st.ptr[1] + 1);
        }
    } else {
        if ((c == 62) && (st.ptr[1] > 0)) {
            st.ptr[1] = (st.ptr[1] - 1);
        } else {
            if (FormatHelpers__isScopeResetByte(c)) {
                st.ptr[1] = 0;
                st.ptr[2] = 0;
            } else {
                if (((c == 58) && (st.ptr[1] == 0)) || (c == 61)) {
                    st.ptr[1] = 0;
                    st.ptr[2] = 1;
                } else {
                    if (FormatHelpers__isTwoBytesAt(src, k, limitIdx, 45, 62)) {
                        st.ptr[2] = 1;
                        return (k + 2);
                    }
                }
            }
        }
    }
    return (k + 1);
}

AL_INTERNAL size_t FormatHelpers__stepVoidPrefixScan(al_span_u8 src, size_t lo, size_t k, size_t limitIdx, al_span_usize st) {
    const size_t nxt = FormatHelpers__scanNonCodeAt(src, k, limitIdx);
    if (nxt > k) {
        return nxt;
    }
    const uint8_t c = src.ptr[k];
    if ((c == 40) || (c == 91)) {
        if (st.ptr[0] < 64) {
            st.ptr[0] = (st.ptr[0] + 1);
        }
        st.ptr[1] = 0;
        return (k + 1);
    }
    if ((c == 41) || (c == 93)) {
        if (st.ptr[0] > 0) {
            st.ptr[0] = (st.ptr[0] - 1);
        }
        return (k + 1);
    }
    if (st.ptr[0] != 0) {
        return (k + 1);
    } else {
        return FormatHelpers__stepVoidPrefixTopLevel(src, lo, k, limitIdx, st);
    }
}

AL_INTERNAL bool FormatHelpers__isReturnVoidAt(al_span_u8 src, size_t lo, size_t i, size_t hi, size_t startParenDepth) {
    if ((!(FormatHelpers__isRedundantVoidAt(src, i, hi)))) {
        return false;
    }
    const size_t endVoid = FormatHelpers__skipRedundantVoid(src, i, hi);
    const size_t after = FormatHelpers__trimStart(src, endVoid, hi);
    if ((!(FormatHelpers__isVoidReturnFollower(src, after, hi)))) {
        return false;
    }
    if (((startParenDepth == 0) && (lo < i)) && (src.ptr[lo] == 40)) {
        return false;
    }
    size_t __al_stack_st[3] = { 0 };
    al_span_usize st = { .ptr = __al_stack_st, .count = 3u };
    st.ptr[0] = (((startParenDepth <= 64)) ? (startParenDepth) : (64));
    st.ptr[1] = 0;
    st.ptr[2] = 0;
    size_t k = lo;
    while (k < i) {
        k = FormatHelpers__stepVoidPrefixScan(src, lo, k, i, st);
    }
    return ((st.ptr[0] == 0) && (st.ptr[2] == 0));
}

AL_INTERNAL bool FormatHelpers__shouldSpaceBrace(uint8_t prev, uint8_t next) {
    if (((((prev == 0) || (prev == 32)) || (prev == 40)) || (prev == 91)) || (prev == 123)) {
        return false;
    }
    return ((next != 125) || (prev != 123));
}

AL_INTERNAL bool FormatHelpers__shouldDropSpace(uint8_t nc) {
    return ((((nc == 44) || (nc == 41)) || (nc == 93)) || (nc == 59));
}

AL_INTERNAL size_t FormatHelpers__emitSpacedSpace(al_span_u8 src, size_t i, size_t hi, uint8_t prev, al_span_u8 out, size_t pos) {
    const size_t nxt = FormatHelpers__trimStart(src, i, hi);
    if (((((nxt >= hi) || (prev == 0)) || (prev == 40)) || (prev == 91)) || (prev == 32)) {
        return pos;
    }
    if (FormatHelpers__shouldDropSpace(src.ptr[nxt])) {
        return pos;
    } else {
        return FormatHelpers__emitByte(out, pos, 32);
    }
}

AL_INTERNAL bool FormatHelpers__startsWithDocComment(al_span_u8 src, size_t lo, size_t hi) {
    return (((((hi - lo) >= 3) && (src.ptr[lo] == 47)) && (src.ptr[(lo + 1)] == 47)) && (src.ptr[(lo + 2)] == 47));
}

AL_INTERNAL bool FormatHelpers__startsWithPubDecl(al_span_u8 src, size_t lo, size_t hi) {
    return ((((((hi - lo) >= 4) && (src.ptr[lo] == 112)) && (src.ptr[(lo + 1)] == 117)) && (src.ptr[(lo + 2)] == 98)) && (src.ptr[(lo + 3)] == 32));
}

AL_INTERNAL bool FormatHelpers__equalsLit(al_span_u8 src, size_t lo, size_t hi, al_span_u8 pat) {
    if ((hi - lo) != pat.count) {
        return false;
    }
    for (size_t i = 0; i < pat.count; ++i) {
        if (src.ptr[(lo + i)] != pat.ptr[i]) {
            return false;
        }
    }
    return true;
}

AL_INTERNAL bool FormatHelpers__startsWithLitBytes(al_span_u8 src, size_t lo, size_t hi, al_span_u8 pat) {
    if ((hi - lo) < pat.count) {
        return false;
    }
    for (size_t i = 0; i < pat.count; ++i) {
        if (src.ptr[(lo + i)] != pat.ptr[i]) {
            return false;
        }
    }
    return true;
}

AL_INTERNAL bool FormatHelpers__isStandaloneModifierLine(al_span_u8 src, size_t lo, size_t hi) {
    if (FormatHelpers__equalsLit(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"nonisolated", .count = 11u })) {
        return true;
    }
    if (FormatHelpers__equalsLit(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"concurrent", .count = 10u })) {
        return true;
    }
    if (FormatHelpers__equalsLit(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"serialized", .count = 10u })) {
        return true;
    }
    if (FormatHelpers__equalsLit(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"observable", .count = 10u })) {
        return true;
    }
    if ((hi > lo) && (src.ptr[(hi - 1)] == 41)) {
        if (FormatHelpers__startsWithLitBytes(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"target(", .count = 7u })) {
            return true;
        }
        if (FormatHelpers__startsWithLitBytes(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"isolated(", .count = 9u })) {
            return true;
        }
    }
    return false;
}

AL_INTERNAL bool FormatHelpers__isClosingDelim(uint8_t b) {
    return (((b == 41) || (b == 93)) || (b == 125));
}

AL_INTERNAL bool FormatHelpers__isTrailingCommaBeforeClose(al_span_u8 src, size_t i, size_t hi) {
    if (src.ptr[i] != 44) {
        return false;
    }
    const size_t nxt = FormatHelpers__trimStart(src, (i + 1), hi);
    return ((nxt < hi) && (((src.ptr[nxt] == 41) || (src.ptr[nxt] == 93)) || (src.ptr[nxt] == 125)));
}

AL_INTERNAL bool FormatHelpers__lineHasTrailingComma(al_span_u8 src, size_t lo, size_t hi) {
    size_t i = lo;
    while (i < hi) {
        const size_t nxt = FormatHelpers__scanNonCodeAt(src, i, hi);
        if (nxt > i) {
            i = nxt;
        } else {
            if (FormatHelpers__isTrailingCommaBeforeClose(src, i, hi)) {
                return true;
            } else {
                i += 1;
            }
        }
    }
    return false;
}

AL_INTERNAL size_t FormatHelpers__emitCodeByte(al_span_u8 src, size_t i, size_t hi, uint8_t prev, bool stripComma, al_span_u8 out, size_t startPos) {
    if (stripComma && FormatHelpers__isTrailingCommaBeforeClose(src, i, hi)) {
        return startPos;
    }
    const uint8_t c = src.ptr[i];
    size_t pos = startPos;
    const uint8_t nb = ((((i + 1) < hi)) ? (src.ptr[(i + 1)]) : (0));
    if ((c == 123) && FormatHelpers__shouldSpaceBrace(prev, nb)) {
        pos = FormatHelpers__emitByte(out, pos, 32);
    }
    pos = FormatHelpers__emitByte(out, pos, c);
    const bool addAfterComma = ((((((c == 44) && ((i + 1) < hi)) && (!(FormatHelpers__isHorizSpace(nb)))) && (nb != 41)) && (nb != 93)) && (nb != 125));
    if (addAfterComma) {
        pos = FormatHelpers__emitByte(out, pos, 32);
    }
    return pos;
}

AL_INTERNAL bool FormatHelpers__shouldStripVoid(al_span_u8 src, size_t lo, size_t i, size_t hi, bool enabled, size_t startParenDepth) {
    return (enabled && FormatHelpers__isReturnVoidAt(src, lo, i, hi, startParenDepth));
}

AL_INTERNAL size_t FormatHelpers__clampPos(size_t v) {
    if (v <= 900000000) {
        return v;
    } else {
        return 900000000;
    }
}

AL_INTERNAL uint8_t FormatHelpers__nextPrevAfterCode(uint8_t c, size_t oldPos, size_t newPos) {
    if ((c == 44) && (newPos == (oldPos + 2))) {
        return 32;
    } else {
        return c;
    }
}

AL_INTERNAL size_t FormatHelpers__emitSpacedCode(al_span_u8 src, size_t lo, size_t hi, al_span_u8 out, size_t startPos, uint32_t codeFlags) {
    const bool stripVoid = ((codeFlags & 1) != 0);
    const bool stripComma = ((codeFlags & 2) != 0);
    const size_t startParen = ((size_t)(((codeFlags >> 8) & 255)));
    size_t pos = startPos;
    size_t i = lo;
    uint8_t prev = 0;
    while (i < hi) {
        const size_t endSkip = FormatHelpers__scanNonCodeAt(src, i, hi);
        if (endSkip > i) {
            pos = FormatHelpers__clampPos(FormatHelpers__emitRange(src, i, endSkip, out, pos));
            prev = src.ptr[(endSkip - 1)];
            i = endSkip;
        } else {
            if (FormatHelpers__isHorizSpace(src.ptr[i])) {
                const size_t np = FormatHelpers__emitSpacedSpace(src, i, hi, prev, out, pos);
                if (np > pos) {
                    prev = 32;
                }
                pos = FormatHelpers__clampPos(np);
                i = FormatHelpers__trimStart(src, (i + 1), hi);
            } else {
                if (FormatHelpers__shouldStripVoid(src, lo, i, hi, stripVoid, startParen)) {
                    if ((pos > startPos) && (prev == 32)) {
                        pos -= 1;
                        prev = 41;
                    }
                    i = FormatHelpers__skipRedundantVoid(src, i, hi);
                } else {
                    const uint8_t c = src.ptr[i];
                    const size_t np = FormatHelpers__emitCodeByte(src, i, hi, prev, stripComma, out, pos);
                    prev = FormatHelpers__nextPrevAfterCode(c, pos, np);
                    pos = FormatHelpers__clampPos(np);
                    i += 1;
                }
            }
        }
    }
    return pos;
}

AL_INTERNAL size_t FormatHelpers__clampOff(uint32_t raw, size_t cap) {
    const size_t v = ((size_t)(raw));
    if (v <= cap) {
        return v;
    } else {
        return cap;
    }
}

AL_INTERNAL size_t FormatHelpers__clampEnd(uint32_t raw, size_t lo, size_t cap) {
    const size_t v = ((size_t)(raw));
    if ((v <= cap) && (v >= lo)) {
        return v;
    } else {
        return lo;
    }
}

AL_INTERNAL void FormatHelpers__sortRangePairs(al_span_u8 src, al_span_u32 starts, al_span_u32 ends, size_t count) {
    for (size_t i = 0; i < count; ++i) {
        for (size_t j = (i + 1); j < count; ++j) {
            const size_t aLo = FormatHelpers__clampOff(starts.ptr[i], src.count);
            const size_t aHi = FormatHelpers__clampEnd(ends.ptr[i], aLo, src.count);
            const size_t bLo = FormatHelpers__clampOff(starts.ptr[j], src.count);
            const size_t bHi = FormatHelpers__clampEnd(ends.ptr[j], bLo, src.count);
            if (FormatHelpers__compareRanges(src, aLo, aHi, bLo, bHi) > 0) {
                const uint32_t ts = starts.ptr[i];
                const uint32_t te = ends.ptr[i];
                starts.ptr[i] = starts.ptr[j];
                ends.ptr[i] = ends.ptr[j];
                starts.ptr[j] = ts;
                ends.ptr[j] = te;
            }
        }
    }
}

AL_INTERNAL size_t FormatHelpers__emitSortedImports(al_span_u8 src, al_span_u32 starts, al_span_u32 ends, size_t count, al_span_u8 out, size_t startPos) {
    FormatHelpers__sortRangePairs(src, starts, ends, count);
    size_t pos = startPos;
    size_t prevLo = 0;
    size_t prevHi = 0;
    bool hasPrev = false;
    for (size_t k = 0; k < count; ++k) {
        const size_t lo = FormatHelpers__clampOff(starts.ptr[k], src.count);
        const size_t hi = FormatHelpers__clampEnd(ends.ptr[k], lo, src.count);
        const size_t pLo = (((prevLo <= src.count)) ? (prevLo) : (src.count));
        const size_t pHi = ((((prevHi <= src.count) && (prevHi >= pLo))) ? (prevHi) : (pLo));
        const bool isDup = (hasPrev && (FormatHelpers__compareRanges(src, pLo, pHi, lo, hi) == 0));
        if ((!(isDup)) && (pos <= 500000000)) {
            pos = FormatHelpers__emitSpacedCode(src, lo, hi, out, pos, 0);
            if (pos <= 1000000000) {
                pos = FormatHelpers__emitByte(out, pos, 10);
            }
            prevLo = lo;
            prevHi = hi;
            hasPrev = true;
        }
    }
    return pos;
}

AL_INTERNAL uint32_t AlStyleDirectives__ruleBit(uint32_t code) {
    if (code == 17) {
        return 131072;
    }
    if (code < 16) {
        return (1 << code);
    } else {
        return 0;
    }
}

AL_INTERNAL bool AlStyleDirectives__startsWithLit(al_span_u8 src, size_t lo, size_t hi, al_span_u8 pat) {
    if ((hi - lo) < pat.count) {
        return false;
    }
    for (size_t i = 0; i < pat.count; ++i) {
        if (src.ptr[(lo + i)] != pat.ptr[i]) {
            return false;
        }
    }
    return true;
}

AL_INTERNAL bool AlStyleDirectives__wordEquals(al_span_u8 src, size_t lo, size_t hi, al_span_u8 pat) {
    if ((hi - lo) != pat.count) {
        return false;
    }
    for (size_t i = 0; i < pat.count; ++i) {
        if (src.ptr[(lo + i)] != pat.ptr[i]) {
            return false;
        }
    }
    return true;
}

AL_INTERNAL size_t AlStyleDirectives__scanRuleTokenEnd(al_span_u8 src, size_t lo, size_t hi) {
    size_t i = lo;
    while ((i < hi) && (FormatHelpers__isWordByte(src.ptr[i]) || (src.ptr[i] == 45))) {
        i += 1;
    }
    return i;
}

AL_INTERNAL uint32_t AlStyleDirectives__matchRuleBitLow(al_span_u8 src, size_t lo, size_t hi) {
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"all", .count = 3u })) {
        return 65535;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"format", .count = 6u })) {
        return 1;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"lint", .count = 4u })) {
        return 65534;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"line_length", .count = 11u })) {
        return 2;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"file_length", .count = 11u })) {
        return 4;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"function_body_length", .count = 20u }) || AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"function_length", .count = 15u })) {
        return 8;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"type_body_length", .count = 16u })) {
        return 16;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"cyclomatic_complexity", .count = 21u })) {
        return 32;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"nesting", .count = 7u })) {
        return 64;
    }
    return 0;
}

AL_INTERNAL size_t AlStyleDirectives__findReasonSplit(al_span_u8 src, size_t lo, size_t hi) {
    size_t i = lo;
    while ((i + 1) < hi) {
        if (((src.ptr[i] == 45) && (src.ptr[(i + 1)] == 45)) && ((i == lo) || FormatHelpers__isHorizSpace(src.ptr[(i - 1)]))) {
            return i;
        }
        i += 1;
    }
    return hi;
}

AL_INTERNAL bool AlStyleDirectives__hasNonEmptyReason(al_span_u8 src, size_t dashAt, size_t hi) {
    if ((dashAt + 2) >= hi) {
        return false;
    }
    const size_t s = FormatHelpers__trimStart(src, (dashAt + 2), hi);
    return (s < hi);
}

AL_INTERNAL uint32_t AlStyleDirectives__matchRuleBitExtra(al_span_u8 src, size_t lo, size_t hi) {
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"missing_doc_comment", .count = 19u })) {
        return 131072;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"parameter_count", .count = 15u }) || AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"max_parameters", .count = 14u })) {
        return 262144;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"redundant_total", .count = 15u })) {
        return 524288;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"naming_convention", .count = 17u })) {
        return 1048576;
    }
    return 0;
}

AL_INTERNAL uint32_t AlStyleDirectives__matchRuleBitHigh(al_span_u8 src, size_t lo, size_t hi) {
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"trailing_whitespace", .count = 19u })) {
        return 128;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"trailing_newline", .count = 16u })) {
        return 256;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"vertical_whitespace", .count = 19u })) {
        return 512;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"redundant_semicolon", .count = 19u })) {
        return 1024;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"redundant_void_return", .count = 21u })) {
        return 2048;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"unsorted_imports", .count = 16u })) {
        return 4096;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"indentation", .count = 11u })) {
        return 8192;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"trailing_comma", .count = 14u })) {
        return 16384;
    }
    if (AlStyleDirectives__wordEquals(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)"todo_comment", .count = 12u })) {
        return 32768;
    }
    return AlStyleDirectives__matchRuleBitExtra(src, lo, hi);
}

AL_INTERNAL void AlStyleDirectives__applyRuleBit(uint32_t bit, al_span_u32 acc) {
    if (bit == 65535) {
        acc.ptr[0] = 1;
        acc.ptr[1] = 1;
    } else {
        if (bit == 1) {
            acc.ptr[0] = 1;
        } else {
            if (bit == 65534) {
                acc.ptr[1] = 1;
            } else {
                acc.ptr[2] = (acc.ptr[2] | bit);
            }
        }
    }
}

AL_INTERNAL uint32_t AlStyleDirectives__parseRuleMask(al_span_u8 src, size_t lo, size_t hi) {
    const size_t stopAt = AlStyleDirectives__findReasonSplit(src, lo, hi);
    uint32_t __al_stack_acc[3] = { 0 };
    al_span_u32 acc = { .ptr = __al_stack_acc, .count = 3u };
    acc.ptr[0] = 0;
    acc.ptr[1] = 0;
    acc.ptr[2] = 0;
    bool sawToken = false;
    size_t i = lo;
    while (i < stopAt) {
        const uint8_t c = src.ptr[i];
        if (FormatHelpers__isHorizSpace(c) || (c == 44)) {
            i += 1;
        } else {
            const size_t endW = AlStyleDirectives__scanRuleTokenEnd(src, i, stopAt);
            if (endW <= i) {
                break;
            }
            sawToken = true;
            const uint32_t low = AlStyleDirectives__matchRuleBitLow(src, i, endW);
            const uint32_t bit = (((low != 0)) ? (low) : (AlStyleDirectives__matchRuleBitHigh(src, i, endW)));
            if (bit == 0) {
                return 0;
            }
            AlStyleDirectives__applyRuleBit(bit, acc);
            i = endW;
        }
    }
    if ((!(sawToken))) {
        return 2031615;
    }
    const uint32_t effLint = (((acc.ptr[2] != 0)) ? (acc.ptr[2]) : ((((acc.ptr[1] != 0)) ? (2031614) : (0))));
    return (acc.ptr[0] | effLint);
}

AL_INTERNAL uint64_t AlStyleDirectives__packDirective(uint32_t action, uint32_t mask, bool hasReason) {
    const uint64_t rBit = ((hasReason) ? (1099511627776ULL) : (0));
    if (mask == 0) {
        return 0;
    } else {
        return (((((uint64_t)(action)) << 32) | rBit) | ((uint64_t)(mask)));
    }
}

AL_INTERNAL bool AlStyleDirectives__isSepOrEnd(al_span_u8 src, size_t idx, size_t hi) {
    return ((((idx >= hi) || FormatHelpers__isHorizSpace(src.ptr[idx])) || (src.ptr[idx] == 58)) || (src.ptr[idx] == 44));
}

AL_INTERNAL uint32_t AlStyleDirectives__matchScopeAt(al_span_u8 src, size_t lo, size_t hi, uint32_t verb) {
    if (((hi - lo) < 5) || (!(AlStyleDirectives__isSepOrEnd(src, (lo + 5), hi)))) {
        return 0;
    }
    if (AlStyleDirectives__startsWithLit(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)":this", .count = 5u })) {
        return (((verb == 3)) ? (6) : (4));
    }
    if (AlStyleDirectives__startsWithLit(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)":next", .count = 5u })) {
        return (((verb == 3)) ? (7) : (3));
    }
    if (AlStyleDirectives__startsWithLit(src, lo, hi, (al_span_u8){ .ptr = (uint8_t *)":file", .count = 5u })) {
        return (((verb == 3)) ? (2) : (5));
    }
    return 0;
}

AL_INTERNAL uint64_t AlStyleDirectives__parseScopeAndRules(al_span_u8 src, size_t lo, size_t hi, uint32_t verb, bool isTrailing) {
    uint32_t action = (((verb == 3)) ? (2) : (((isTrailing) ? (4) : ((((verb == 1)) ? (3) : (1))))));
    size_t rest = lo;
    if ((lo < hi) && (src.ptr[lo] == 58)) {
        const uint32_t scoped = AlStyleDirectives__matchScopeAt(src, lo, hi, verb);
        if (scoped == 0) {
            return 0;
        }
        action = scoped;
        rest = ((((lo + 5) <= hi)) ? ((lo + 5)) : (hi));
    }
    if ((rest < hi) && (!(FormatHelpers__isHorizSpace(src.ptr[rest])))) {
        return 0;
    }
    const size_t reasonAt = AlStyleDirectives__findReasonSplit(src, rest, hi);
    const bool hasReason = AlStyleDirectives__hasNonEmptyReason(src, reasonAt, hi);
    const uint32_t mask = AlStyleDirectives__parseRuleMask(src, rest, hi);
    return AlStyleDirectives__packDirective(action, mask, hasReason);
}

AL_INTERNAL uint64_t AlStyleDirectives__parseComment(al_span_u8 src, size_t cmtAt, size_t hi, bool isTrailing) {
    if ((((hi - cmtAt) < 9) || (src.ptr[cmtAt] != 47)) || (src.ptr[(cmtAt + 1)] != 47)) {
        return 0;
    }
    const size_t s = FormatHelpers__trimStart(src, (cmtAt + 2), hi);
    if ((!(AlStyleDirectives__startsWithLit(src, s, hi, (al_span_u8){ .ptr = (uint8_t *)"style:", .count = 6u })))) {
        return 0;
    }
    const size_t p = ((((s + 6) <= hi)) ? ((s + 6)) : (hi));
    if (AlStyleDirectives__startsWithLit(src, p, hi, (al_span_u8){ .ptr = (uint8_t *)"ignore", .count = 6u }) && AlStyleDirectives__isSepOrEnd(src, (p + 6), hi)) {
        return AlStyleDirectives__parseScopeAndRules(src, (p + 6), hi, 1, isTrailing);
    }
    if (AlStyleDirectives__startsWithLit(src, p, hi, (al_span_u8){ .ptr = (uint8_t *)"disable", .count = 7u }) && AlStyleDirectives__isSepOrEnd(src, (p + 7), hi)) {
        return AlStyleDirectives__parseScopeAndRules(src, (p + 7), hi, 2, isTrailing);
    }
    if (AlStyleDirectives__startsWithLit(src, p, hi, (al_span_u8){ .ptr = (uint8_t *)"enable", .count = 6u }) && AlStyleDirectives__isSepOrEnd(src, (p + 6), hi)) {
        return AlStyleDirectives__parseScopeAndRules(src, (p + 6), hi, 3, isTrailing);
    }
    return 0;
}

AL_INTERNAL uint32_t AlStyleDirectives__stepLineDirectivesAt(uint64_t packed, al_span_usize st, size_t offset) {
    const uint32_t prevNextDis = ((uint32_t)((st.ptr[(offset + 1)] & 262143)));
    const uint32_t prevNextEn = ((uint32_t)(((st.ptr[(offset + 1)] >> 24) & 262143)));
    st.ptr[(offset + 1)] = 0;
    uint32_t active = ((uint32_t)((st.ptr[offset] & 262143)));
    const uint32_t action = ((uint32_t)(((packed >> 32) & 255)));
    const uint32_t mask = ((uint32_t)((packed & 262143)));
    uint32_t thisDis = 0;
    uint32_t thisEn = 0;
    if ((action == 1) || (action == 5)) {
        active = (active | mask);
    } else {
        if (action == 2) {
            active = (active & (262143 ^ mask));
        } else {
            if (action == 3) {
                st.ptr[(offset + 1)] = ((size_t)(mask));
            } else {
                if (action == 4) {
                    thisDis = mask;
                } else {
                    if (action == 6) {
                        thisEn = mask;
                    } else {
                        if (action == 7) {
                            st.ptr[(offset + 1)] = (((size_t)(mask)) << 24);
                        }
                    }
                }
            }
        }
    }
    st.ptr[offset] = ((size_t)(active));
    const uint32_t combined = ((active | prevNextDis) | thisDis);
    return (combined & (262143 ^ (prevNextEn | thisEn)));
}

AL_INTERNAL uint32_t AlStyleDirectives__parseAndStep(al_span_u8 src, size_t cmtAt, size_t hi, bool isTrailing, al_span_usize st, size_t offset) {
    const uint64_t packed = (((cmtAt < hi)) ? (AlStyleDirectives__parseComment(src, cmtAt, hi, isTrailing)) : (0));
    const uint32_t action = ((uint32_t)(((packed >> 32) & 255)));
    const bool hasReason = (((packed >> 40) & 1) != 0);
    const uint32_t missingReason = (((((((action == 1) || (action == 3)) || (action == 4)) || (action == 5)) && (!(hasReason)))) ? (65536) : (0));
    return ((AlStyleDirectives__stepLineDirectivesAt(packed, st, offset) & 196607) | missingReason);
}

uint64_t al_style_parse_comment(al_span_u8 src, size_t cmtAt, size_t hi, bool isTrailing) {
    return AlStyleDirectives__parseComment(src, cmtAt, hi, isTrailing);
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
            lines = (lines + 1);
        }
    }
    return lines;
}

AL_INTERNAL bool SelfHostLinter__isTrailingComma(al_span_u64 tokens, size_t i, size_t end) {
    return (((i + 1) < end) && (tokenKind(tokens.ptr[(i + 1)]) != 36));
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
    if ((lparenIndex + 1) > end) {
        return 0;
    }
    size_t depth = 0;
    size_t params = 1;
    for (size_t i = (lparenIndex + 1); i < end; ++i) {
        const uint8_t k = tokenKind(tokens.ptr[i]);
        if (SelfHostLinter__isOpenDelimiter(k)) {
            depth = (depth + 1);
        } else {
            if (SelfHostLinter__isCloseDelimiter(k) && (depth > 0)) {
                depth = (depth - 1);
            } else {
                if (((k == 39) && (depth == 0)) && SelfHostLinter__isTrailingComma(tokens, i, end)) {
                    params = (params + 1);
                }
            }
        }
    }
    return params;
}

AL_INTERNAL size_t SelfHostLinter__measureComplexity(al_span_u64 tokens, size_t start, size_t end) {
    const size_t hi = (((end <= tokens.count)) ? (end) : (tokens.count));
    const size_t lo = (((start <= hi)) ? (start) : (hi));
    size_t score = 1;
    for (size_t i = lo; i < hi; ++i) {
        if (SelfHostLinter__isBranchToken(tokenKind(tokens.ptr[i]))) {
            score = (score + 1);
        }
    }
    return score;
}

AL_INTERNAL bool SelfHostLinter__hasRedundantTotal(al_span_u8 src, al_span_u64 tokens, size_t bracePosition) {
    const size_t end = ModuleChecker__skipBalanced(tokens, bracePosition, 33, 34);
    size_t i = (bracePosition + 1);
    if (i >= end) {
        return false;
    }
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

AL_INTERNAL size_t SelfHostLinter__skipSpecBlock(al_span_u8 src, al_span_u64 tokens, size_t pos) {
    const size_t n = tokens.count;
    if ((((pos + 1) < n) && isWord(src, tokens.ptr[pos], 1667592307, 4)) && (tokenKind(tokens.ptr[(pos + 1)]) == 33)) {
        return ModuleChecker__skipBalanced(tokens, (pos + 1), 33, 34);
    }
    return pos;
}

AL_INTERNAL uint64_t SelfHostLinter__checkSpecRedundantTotal(al_span_u8 src, al_span_u64 tokens, size_t pos, bool checkTotal) {
    const size_t n = tokens.count;
    if (((checkTotal && ((pos + 1) < n)) && isWord(src, tokens.ptr[pos], 1667592307, 4)) && (tokenKind(tokens.ptr[(pos + 1)]) == 33)) {
        return ((SelfHostLinter__hasRedundantTotal(src, tokens, (pos + 1))) ? (2) : (0));
    }
    return 0;
}

AL_INTERNAL uint64_t SelfHostLinter__auditFunctionWith(al_span_u8 src, al_span_u64 tokens, size_t funPosition, size_t maximumFunctionLines, size_t maximumComplexity, bool checkTotal) {
    const size_t n = tokens.count;
    uint64_t mask = 0;
    if ((funPosition + 2) > n) {
        return 0;
    }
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
    mask = (mask | SelfHostLinter__checkSpecRedundantTotal(src, tokens, j, checkTotal));
    const size_t bodyPos = SelfHostLinter__skipSpecBlock(src, tokens, j);
    return (mask | SelfHostLinter__auditBodyWith(src, tokens, bodyPos, maximumFunctionLines, maximumComplexity));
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
    if (((length < 2) || (off > src.count)) || (length > (src.count - off))) {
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
    for (size_t step = 0; step < nodeCount2; ++step) {
        const size_t nextU = SelfHostGraph__popZeroIndegree(indeg, visited, nodeCount2);
        if (nextU >= nodeCount2) {
            return written;
        }
        visited.ptr[nextU] = 1;
        if ((written < outputOrder.count) && (written < nodeCount2)) {
            outputOrder.ptr[written] = ((uint32_t)(nextU));
            written += 1;
        }
        SelfHostGraph__releaseDependents(nextU, rowPointer, colIndex, nodeCount2, indeg);
    }
    return written;
}

AL_INTERNAL void SelfHostGraph__tarjanPopScc(size_t rootU, al_span_u32 state, al_span_u32 tarjanStack, al_span_u8 onStack, al_span_u32 outCompId) {
    const uint32_t cid = state.ptr[3];
    state.ptr[3] = (cid + 1);
    size_t tTop = ((size_t)(state.ptr[2]));
    if (tTop > tarjanStack.count) {
        tTop = tarjanStack.count;
    }
    const size_t maxPops = tTop;
    for (size_t _step = 0; _step < maxPops; ++_step) {
        if (tTop == 0) {
            break;
        }
        tTop -= 1;
        if (tTop >= tarjanStack.count) {
            break;
        }
        const size_t w = ((size_t)(tarjanStack.ptr[tTop]));
        if (w < onStack.count) {
            onStack.ptr[w] = 0;
        }
        if (w < outCompId.count) {
            outCompId.ptr[w] = cid;
        }
        if (w == rootU) {
            break;
        }
    }
    state.ptr[2] = ((uint32_t)(tTop));
}

AL_INTERNAL void SelfHostGraph__tarjanPushNode(size_t nodeU, al_span_u32 rowPointer, al_span_u32 state, al_span_u32 work, al_span_u32 disc, al_span_u32 low, al_span_u32 tarjanStack, al_span_u8 onStack) {
    const uint32_t d = state.ptr[0];
    state.ptr[0] = (d + 1);
    disc.ptr[nodeU] = d;
    low.ptr[nodeU] = d;
    const size_t tTop = ((size_t)(state.ptr[2]));
    if (tTop < tarjanStack.count) {
        tarjanStack.ptr[tTop] = ((uint32_t)(nodeU));
        state.ptr[2] = ((uint32_t)((tTop + 1)));
        onStack.ptr[nodeU] = 1;
    }
    const size_t dTop = ((size_t)(state.ptr[1]));
    if ((dTop + 1) < work.count) {
        work.ptr[dTop] = ((uint32_t)(nodeU));
        work.ptr[(dTop + 1)] = rowPointer.ptr[nodeU];
        state.ptr[1] = ((uint32_t)((dTop + 2)));
    }
}

AL_INTERNAL bool SelfHostGraph__tarjanBoundsOk(size_t nodeCount2, al_span_u32 rowPointer, al_span_u32 work, al_span_u32 disc, al_span_u32 low, al_span_u32 tarjanStack, al_span_u8 onStack, al_span_u32 outCompId) {
    if (((nodeCount2 == 0) || (nodeCount2 >= rowPointer.count)) || (work.count < (nodeCount2 * 2))) {
        return false;
    }
    if ((nodeCount2 > disc.count) || (nodeCount2 > low.count)) {
        return false;
    }
    return (((nodeCount2 <= tarjanStack.count) && (nodeCount2 <= onStack.count)) && (nodeCount2 <= outCompId.count));
}

AL_INTERNAL void SelfHostGraph__tarjanFinishFrame(size_t nodeCount2, size_t u, size_t dTop, al_span_u32 state, al_span_u32 work, al_span_u32 disc, al_span_u32 low, al_span_u32 tarjanStack, al_span_u8 onStack, al_span_u32 outCompId) {
    state.ptr[1] = ((uint32_t)((dTop - 2)));
    if (dTop >= 4) {
        const size_t parentU = ((size_t)(work.ptr[(dTop - 4)]));
        if ((parentU < nodeCount2) && (low.ptr[u] < low.ptr[parentU])) {
            low.ptr[parentU] = low.ptr[u];
        }
    }
    if (low.ptr[u] == disc.ptr[u]) {
        SelfHostGraph__tarjanPopScc(u, state, tarjanStack, onStack, outCompId);
    }
}

AL_INTERNAL void SelfHostGraph__tarjanStepFrame(size_t nodeCount2, al_span_u32 rowPointer, al_span_u32 colIndex, al_span_u32 state, al_span_u32 work, al_span_u32 disc, al_span_u32 low, al_span_u32 tarjanStack, al_span_u8 onStack, al_span_u32 outCompId) {
    const size_t dTop = ((size_t)(state.ptr[1]));
    if ((dTop < 2) || (dTop > work.count)) {
        state.ptr[1] = 0;
        return;
    }
    const size_t u = ((size_t)(work.ptr[(dTop - 2)]));
    const size_t eIdx = ((size_t)(work.ptr[(dTop - 1)]));
    if (u >= nodeCount2) {
        state.ptr[1] = ((uint32_t)((dTop - 2)));
        return;
    }
    const size_t endE = ((size_t)(rowPointer.ptr[(u + 1)]));
    if ((eIdx < endE) && (eIdx < colIndex.count)) {
        work.ptr[(dTop - 1)] = ((uint32_t)((eIdx + 1)));
        const size_t v = ((size_t)(colIndex.ptr[eIdx]));
        if (v < nodeCount2) {
            if (disc.ptr[v] == 0) {
                SelfHostGraph__tarjanPushNode(v, rowPointer, state, work, disc, low, tarjanStack, onStack);
            } else {
                if ((onStack.ptr[v] != 0) && (disc.ptr[v] < low.ptr[u])) {
                    low.ptr[u] = disc.ptr[v];
                }
            }
        }
        return;
    }
    SelfHostGraph__tarjanFinishFrame(nodeCount2, u, dTop, state, work, disc, low, tarjanStack, onStack, outCompId);
}

AL_INTERNAL size_t SelfHostGraph__tarjanScc(size_t nodeCount2, al_span_u32 rowPointer, al_span_u32 colIndex, al_span_u32 work, al_span_u32 disc, al_span_u32 low, al_span_u32 tarjanStack, al_span_u8 onStack, al_span_u32 outCompId) {
    if ((!(SelfHostGraph__tarjanBoundsOk(nodeCount2, rowPointer, work, disc, low, tarjanStack, onStack, outCompId)))) {
        return 0;
    }
    for (size_t i = 0; i < nodeCount2; ++i) {
        disc.ptr[i] = 0;
        low.ptr[i] = 0;
        onStack.ptr[i] = 0;
        outCompId.ptr[i] = 0;
    }
    uint32_t __al_stack_state[4] = { 0 };
    al_span_u32 state = { .ptr = __al_stack_state, .count = 4u };
    state.ptr[0] = 1;
    state.ptr[1] = 0;
    state.ptr[2] = 0;
    state.ptr[3] = 0;
    const size_t stepBudget = (((nodeCount2 * 4) + (colIndex.count * 2)) + 4);
    for (size_t start = 0; start < nodeCount2; ++start) {
        if (disc.ptr[start] != 0) {
            continue;
        }
        SelfHostGraph__tarjanPushNode(start, rowPointer, state, work, disc, low, tarjanStack, onStack);
        for (size_t _step = 0; _step < stepBudget; ++_step) {
            if (state.ptr[1] == 0) {
                break;
            }
            SelfHostGraph__tarjanStepFrame(nodeCount2, rowPointer, colIndex, state, work, disc, low, tarjanStack, onStack, outCompId);
        }
    }
    return ((size_t)(state.ptr[3]));
}

size_t al_graph_tarjan_scc(size_t nodeCount2, al_span_u32 rowPointer, al_span_u32 colIndex, al_span_u32 work, al_span_u32 disc, al_span_u32 low, al_span_u32 tarjanStack, al_span_u8 onStack, al_span_u32 outCompId) {
    return SelfHostGraph__tarjanScc(nodeCount2, rowPointer, colIndex, work, disc, low, tarjanStack, onStack, outCompId);
}

size_t al_graph_kahn_sort(size_t nodeCount2, al_span_u32 rowPointer, al_span_u32 colIndex, al_span_u32 indeg, al_span_u8 visited, al_span_u32 outputOrder) {
    return SelfHostGraph__kahnTopoSort(nodeCount2, rowPointer, colIndex, indeg, visited, outputOrder);
}

AL_INTERNAL uint32_t SessionSafetyChecker__expandFrontier(size_t stateCount, al_span_u32 rowPtr, al_span_u32 colIdx, uint32_t curDepth, al_span_u32 dist) {
    uint32_t added = 0;
    for (size_t u = 0; u < stateCount; ++u) {
        if (dist.ptr[u] != curDepth) {
            continue;
        }
        const size_t start = ((size_t)(rowPtr.ptr[u]));
        const size_t end = ((size_t)(rowPtr.ptr[(u + 1)]));
        if ((start > end) || (end > colIdx.count)) {
            continue;
        }
        for (size_t e = start; e < end; ++e) {
            const size_t v = ((size_t)(colIdx.ptr[e]));
            if ((v < stateCount) && (dist.ptr[v] == 0)) {
                dist.ptr[v] = (curDepth + 1);
                added = (added + 1);
            }
        }
    }
    return added;
}

AL_INTERNAL size_t SessionSafetyChecker__findForbiddenHit(size_t stateCount, al_span_u32 dist, al_span_u8 forbiddenMask, uint32_t curDepth) {
    for (size_t s = 0; s < stateCount; ++s) {
        if ((dist.ptr[s] == curDepth) && (forbiddenMask.ptr[s] != 0)) {
            return s;
        }
    }
    return stateCount;
}

AL_INTERNAL uint32_t SessionSafetyChecker__countReachable(size_t stateCount, al_span_u32 dist) {
    uint32_t cnt = 0;
    for (size_t s = 0; s < stateCount; ++s) {
        if (dist.ptr[s] != 0) {
            cnt = (cnt + 1);
        }
    }
    return cnt;
}

AL_INTERNAL uint32_t SessionSafetyChecker__checkSessionSafety(size_t stateCount, al_span_u32 rowPtr, al_span_u32 colIdx, al_span_u8 forbiddenMask, al_span_u32 dist, al_span_u32 outMeta) {
    outMeta.ptr[0] = 0;
    outMeta.ptr[1] = 0;
    if ((((stateCount == 0) || (stateCount >= rowPtr.count)) || (stateCount > forbiddenMask.count)) || (stateCount > dist.count)) {
        return 0;
    }
    for (size_t i = 0; i < stateCount; ++i) {
        dist.ptr[i] = 0;
    }
    dist.ptr[0] = 1;
    if (forbiddenMask.ptr[0] != 0) {
        outMeta.ptr[0] = 0;
        outMeta.ptr[1] = 1;
        return 1;
    }
    uint32_t maxDepth = 0;
    for (size_t step = 0; step < stateCount; ++step) {
        const uint32_t curD = (((uint32_t)(step)) + 1);
        const uint32_t added = SessionSafetyChecker__expandFrontier(stateCount, rowPtr, colIdx, curD, dist);
        if (added == 0) {
            break;
        }
        maxDepth = curD;
        const size_t hit = SessionSafetyChecker__findForbiddenHit(stateCount, dist, forbiddenMask, (curD + 1));
        if (hit < stateCount) {
            outMeta.ptr[0] = ((uint32_t)(hit));
            outMeta.ptr[1] = curD;
            return (curD + 1);
        }
    }
    outMeta.ptr[0] = maxDepth;
    outMeta.ptr[1] = SessionSafetyChecker__countReachable(stateCount, dist);
    return 0;
}

uint32_t al_session_verify_safety(size_t stateCount, al_span_u32 rowPtr, al_span_u32 colIdx, al_span_u8 forbiddenMask, al_span_u32 dist, al_span_u32 outMeta) {
    return SessionSafetyChecker__checkSessionSafety(stateCount, rowPtr, colIdx, forbiddenMask, dist, outMeta);
}

AL_INTERNAL uint8_t SatSolver__evalLit(al_span_u8 assign, uint32_t lit) {
    const size_t v = ((size_t)((lit >> 1)));
    if ((v == 0) || (v >= assign.count)) {
        return 0;
    }
    const uint8_t a = assign.ptr[v];
    if (a == 0) {
        return 0;
    }
    if ((lit & 1) == 0) {
        return (((a == 1)) ? (1) : (2));
    }
    if (a == 2) {
        return 1;
    } else {
        return 2;
    }
}

AL_INTERNAL void SatSolver__assignLit(uint32_t lit, al_span_u8 assign, al_span_u32 trail, al_span_u32 state) {
    const size_t v = ((size_t)((lit >> 1)));
    const uint8_t val = ((((lit & 1) == 0)) ? (1) : (2));
    if ((v > 0) && (v < assign.count)) {
        assign.ptr[v] = val;
    }
    const size_t tLen = ((size_t)(state.ptr[0]));
    if (tLen < trail.count) {
        trail.ptr[tLen] = ((uint32_t)(v));
        state.ptr[0] = ((uint32_t)((tLen + 1)));
    }
}

AL_INTERNAL void SatSolver__scanClause(al_span_u32 cnf, size_t cStart, size_t cnfLen, al_span_u8 assign, al_span_u32 res) {
    bool sat = false;
    uint32_t unassignedCount = 0;
    uint32_t unitLit = 0;
    size_t i = cStart;
    while (i < cnfLen) {
        const uint32_t lit = cnf.ptr[i];
        i += 1;
        if (lit == 0) {
            break;
        }
        const uint8_t ev = SatSolver__evalLit(assign, lit);
        if (ev == 1) {
            sat = true;
        } else {
            if (ev == 0) {
                unassignedCount = (unassignedCount + 1);
                unitLit = lit;
            }
        }
    }
    res.ptr[0] = ((uint32_t)(i));
    if (sat) {
        res.ptr[1] = 0;
    } else {
        if (unassignedCount == 0) {
            res.ptr[1] = 1;
        } else {
            if (unassignedCount == 1) {
                res.ptr[1] = unitLit;
            } else {
                res.ptr[1] = 0;
            }
        }
    }
}

AL_INTERNAL uint32_t SatSolver__propagate(al_span_u32 cnf, size_t cnfLen, al_span_u8 assign, al_span_u32 trail, al_span_u32 state) {
    uint32_t __al_stack_cRes[2] = { 0 };
    al_span_u32 cRes = { .ptr = __al_stack_cRes, .count = 2u };
    cRes.ptr[0] = 0;
    cRes.ptr[1] = 0;
    const size_t maxRounds = (((assign.count <= 4096)) ? ((assign.count + 1)) : (4097));
    for (size_t _round = 0; _round < maxRounds; ++_round) {
        bool changed = false;
        size_t pos = 0;
        for (size_t _clause = 0; _clause < cnfLen; ++_clause) {
            if (pos >= cnfLen) {
                break;
            }
            if (state.ptr[3] == 0) {
                return 2;
            }
            state.ptr[3] = (state.ptr[3] - 1);
            SatSolver__scanClause(cnf, pos, cnfLen, assign, cRes);
            const size_t nextPos = ((size_t)(cRes.ptr[0]));
            if ((nextPos <= pos) || (nextPos > cnfLen)) {
                break;
            }
            pos = nextPos;
            if (cRes.ptr[1] == 1) {
                return 1;
            }
            if (cRes.ptr[1] >= 2) {
                SatSolver__assignLit(cRes.ptr[1], assign, trail, state);
                changed = true;
            }
        }
        if ((!(changed))) {
            return 0;
        }
    }
    return 0;
}

AL_INTERNAL size_t SatSolver__pickNextVar(al_span_u8 assign, size_t numVars) {
    for (size_t v = 1; v < (numVars + 1); ++v) {
        if ((v < assign.count) && (assign.ptr[v] == 0)) {
            return v;
        }
    }
    return 0;
}

AL_INTERNAL void SatSolver__unwindTrail(al_span_u8 assign, al_span_u32 trail, al_span_u32 state, size_t toMark) {
    size_t tLen = ((size_t)(state.ptr[0]));
    if (tLen > trail.count) {
        tLen = trail.count;
    }
    const size_t maxSteps = tLen;
    for (size_t _step = 0; _step < maxSteps; ++_step) {
        if ((tLen <= toMark) || (tLen == 0)) {
            break;
        }
        tLen -= 1;
        if (tLen >= trail.count) {
            break;
        }
        const size_t v = ((size_t)(trail.ptr[tLen]));
        if (v < assign.count) {
            assign.ptr[v] = 0;
        }
    }
    state.ptr[0] = ((uint32_t)(tLen));
}

AL_INTERNAL bool SatSolver__backtrack(al_span_u8 assign, al_span_u32 trail, al_span_u32 decStack, al_span_u32 markStack, al_span_u32 state) {
    size_t depth = ((size_t)(state.ptr[1]));
    if (depth > decStack.count) {
        depth = decStack.count;
    }
    const size_t maxPops = depth;
    for (size_t _step = 0; _step < maxPops; ++_step) {
        if (depth == 0) {
            break;
        }
        depth -= 1;
        if (depth >= decStack.count) {
            break;
        }
        const size_t mark = (((depth < markStack.count)) ? (((size_t)(markStack.ptr[depth]))) : (0));
        SatSolver__unwindTrail(assign, trail, state, mark);
        const uint32_t prevLit = decStack.ptr[depth];
        if ((prevLit & 1) == 0) {
            const uint32_t flipped = (prevLit | 1);
            decStack.ptr[depth] = flipped;
            state.ptr[1] = ((uint32_t)((depth + 1)));
            SatSolver__assignLit(flipped, assign, trail, state);
            return true;
        }
    }
    state.ptr[1] = 0;
    return false;
}

AL_INTERNAL uint32_t SatSolver__stepSolveDecision(size_t numVars, al_span_u8 assign, al_span_u32 trail, al_span_u32 decStack, al_span_u32 markStack, al_span_u32 state) {
    const size_t nextV = SatSolver__pickNextVar(assign, numVars);
    if (nextV == 0) {
        return 1;
    }
    const size_t depth = ((size_t)(state.ptr[1]));
    if ((depth >= decStack.count) || (depth >= markStack.count)) {
        return 2;
    }
    markStack.ptr[depth] = state.ptr[0];
    const uint32_t lit = (((uint32_t)(nextV)) << 1);
    decStack.ptr[depth] = lit;
    state.ptr[1] = ((uint32_t)((depth + 1)));
    SatSolver__assignLit(lit, assign, trail, state);
    return 0;
}

AL_INTERNAL bool SatSolver__satBoundsOk(size_t numVars, al_span_u8 assign, al_span_u32 trail, al_span_u32 decStack, al_span_u32 markStack) {
    return (((((numVars + 1) <= assign.count) && (numVars <= trail.count)) && (numVars <= decStack.count)) && (numVars <= markStack.count));
}

AL_INTERNAL uint32_t SatSolver__solve(al_span_u32 cnf, size_t cnfLen, size_t numVars, uint32_t maxSteps, al_span_u8 assign, al_span_u32 trail, al_span_u32 decStack, al_span_u32 markStack) {
    if ((!(SatSolver__satBoundsOk(numVars, assign, trail, decStack, markStack)))) {
        return 2;
    }
    for (size_t i = 0; i < (numVars + 1); ++i) {
        assign.ptr[i] = 0;
    }
    uint32_t __al_stack_state[4] = { 0 };
    al_span_u32 state = { .ptr = __al_stack_state, .count = 4u };
    state.ptr[0] = 0;
    state.ptr[1] = 0;
    state.ptr[2] = 0;
    state.ptr[3] = maxSteps;
    const size_t outerLimit = ((size_t)(maxSteps));
    for (size_t _iter = 0; _iter < outerLimit; ++_iter) {
        const uint32_t prop = SatSolver__propagate(cnf, cnfLen, assign, trail, state);
        if (prop == 2) {
            return 2;
        }
        if (prop == 1) {
            if ((!(SatSolver__backtrack(assign, trail, decStack, markStack, state)))) {
                return 0;
            }
            continue;
        }
        const uint32_t decRes = SatSolver__stepSolveDecision(numVars, assign, trail, decStack, markStack, state);
        if (decRes != 0) {
            return decRes;
        }
    }
    return 2;
}

uint32_t al_sat_solve(al_span_u32 cnf, size_t cnfLen, size_t numVars, uint32_t maxSteps, al_span_u8 assign, al_span_u32 trail, al_span_u32 decStack, al_span_u32 markStack) {
    return SatSolver__solve(cnf, cnfLen, numVars, maxSteps, assign, trail, decStack, markStack);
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
            const uint64_t inMask = (useMasks.ptr[b] | (outMask & (definitionMasks.ptr[b] ^ 18446744073709551615ULL)));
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
            const uint64_t heldOutValue = ((heldIn.ptr[b] & (killMasks.ptr[b] ^ 18446744073709551615ULL)) | generateMasks.ptr[b]);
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
        case 435845428085:
        case 1819242338:
        case 1718379891:
        case 1851879507:
            return true;
        case 7382880193140061267:
        case 28839375838209352:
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

AL_INTERNAL uint32_t SelfHostSha256__rotr(uint32_t x, uint32_t n) {
    return ((x >> n) | (x << (32 - n)));
}

AL_INTERNAL uint32_t SelfHostSha256__loadBe32(al_span_u8 buf, size_t off) {
    const uint32_t b0 = (((uint32_t)(buf.ptr[off])) << 24);
    const uint32_t b1 = (((uint32_t)(buf.ptr[(off + 1)])) << 16);
    const uint32_t b2 = (((uint32_t)(buf.ptr[(off + 2)])) << 8);
    const uint32_t b3 = ((uint32_t)(buf.ptr[(off + 3)]));
    return (((b0 | b1) | b2) | b3);
}

AL_INTERNAL void SelfHostSha256__storeBe32(al_span_u8 out, size_t off, uint32_t v) {
    out.ptr[off] = ((uint8_t)(((v >> 24) & 255)));
    out.ptr[(off + 1)] = ((uint8_t)(((v >> 16) & 255)));
    out.ptr[(off + 2)] = ((uint8_t)(((v >> 8) & 255)));
    out.ptr[(off + 3)] = ((uint8_t)((v & 255)));
}

AL_INTERNAL void SelfHostSha256__fillKLow(al_span_u32 k) {
    k.ptr[0] = 1116352408;
    k.ptr[1] = 1899447441;
    k.ptr[2] = 3049323471ULL;
    k.ptr[3] = 3921009573ULL;
    k.ptr[4] = 961987163;
    k.ptr[5] = 1508970993;
    k.ptr[6] = 2453635748ULL;
    k.ptr[7] = 2870763221ULL;
    k.ptr[8] = 3624381080ULL;
    k.ptr[9] = 310598401;
    k.ptr[10] = 607225278;
    k.ptr[11] = 1426881987;
    k.ptr[12] = 1925078388;
    k.ptr[13] = 2162078206ULL;
    k.ptr[14] = 2614888103ULL;
    k.ptr[15] = 3248222580ULL;
    k.ptr[16] = 3835390401ULL;
    k.ptr[17] = 4022224774ULL;
    k.ptr[18] = 264347078;
    k.ptr[19] = 604807628;
    k.ptr[20] = 770255983;
    k.ptr[21] = 1249150122;
    k.ptr[22] = 1555081692;
    k.ptr[23] = 1996064986;
    k.ptr[24] = 2554220882ULL;
    k.ptr[25] = 2821834349ULL;
    k.ptr[26] = 2952996808ULL;
    k.ptr[27] = 3210313671ULL;
    k.ptr[28] = 3336571891ULL;
    k.ptr[29] = 3584528711ULL;
    k.ptr[30] = 113926993;
    k.ptr[31] = 338241895;
}

AL_INTERNAL void SelfHostSha256__fillKHigh(al_span_u32 k) {
    k.ptr[32] = 666307205;
    k.ptr[33] = 773529912;
    k.ptr[34] = 1294757372;
    k.ptr[35] = 1396182291;
    k.ptr[36] = 1695183700;
    k.ptr[37] = 1986661051;
    k.ptr[38] = 2177026350ULL;
    k.ptr[39] = 2456956037ULL;
    k.ptr[40] = 2730485921ULL;
    k.ptr[41] = 2820302411ULL;
    k.ptr[42] = 3259730800ULL;
    k.ptr[43] = 3345764771ULL;
    k.ptr[44] = 3516065817ULL;
    k.ptr[45] = 3600352804ULL;
    k.ptr[46] = 4094571909ULL;
    k.ptr[47] = 275423344;
    k.ptr[48] = 430227734;
    k.ptr[49] = 506948616;
    k.ptr[50] = 659060556;
    k.ptr[51] = 883997877;
    k.ptr[52] = 958139571;
    k.ptr[53] = 1322822218;
    k.ptr[54] = 1537002063;
    k.ptr[55] = 1747873779;
    k.ptr[56] = 1955562222;
    k.ptr[57] = 2024104815;
    k.ptr[58] = 2227730452ULL;
    k.ptr[59] = 2361852424ULL;
    k.ptr[60] = 2428436474ULL;
    k.ptr[61] = 2756734187ULL;
    k.ptr[62] = 3204031479ULL;
    k.ptr[63] = 3329325298ULL;
}

AL_INTERNAL void SelfHostSha256__compressAt(al_span_u32 h, al_span_u8 buf, size_t base, al_span_u32 k, al_span_u32 w) {
    for (size_t i = 0; i < 16; ++i) {
        w.ptr[i] = SelfHostSha256__loadBe32(buf, (base + (i * 4)));
    }
    for (size_t i = 16; i < 64; ++i) {
        const uint32_t w15 = w.ptr[(i - 15)];
        const uint32_t w2 = w.ptr[(i - 2)];
        const uint32_t s0 = ((SelfHostSha256__rotr(w15, 7) ^ SelfHostSha256__rotr(w15, 18)) ^ (w15 >> 3));
        const uint32_t s1 = ((SelfHostSha256__rotr(w2, 17) ^ SelfHostSha256__rotr(w2, 19)) ^ (w2 >> 10));
        w.ptr[i] = (((w.ptr[(i - 16)] + s0) + w.ptr[(i - 7)]) + s1);
    }
    uint32_t a = h.ptr[0];
    uint32_t b = h.ptr[1];
    uint32_t c = h.ptr[2];
    uint32_t d = h.ptr[3];
    uint32_t e = h.ptr[4];
    uint32_t f = h.ptr[5];
    uint32_t g = h.ptr[6];
    uint32_t hh = h.ptr[7];
    for (size_t i = 0; i < 64; ++i) {
        const uint32_t sig1 = ((SelfHostSha256__rotr(e, 6) ^ SelfHostSha256__rotr(e, 11)) ^ SelfHostSha256__rotr(e, 25));
        const uint32_t ch = ((e & f) ^ ((~(e)) & g));
        const uint32_t temp1 = ((((hh + sig1) + ch) + k.ptr[i]) + w.ptr[i]);
        const uint32_t sig0 = ((SelfHostSha256__rotr(a, 2) ^ SelfHostSha256__rotr(a, 13)) ^ SelfHostSha256__rotr(a, 22));
        const uint32_t maj = (((a & b) ^ (a & c)) ^ (b & c));
        const uint32_t temp2 = (sig0 + maj);
        hh = g;
        g = f;
        f = e;
        e = (d + temp1);
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2);
    }
    h.ptr[0] = (h.ptr[0] + a);
    h.ptr[1] = (h.ptr[1] + b);
    h.ptr[2] = (h.ptr[2] + c);
    h.ptr[3] = (h.ptr[3] + d);
    h.ptr[4] = (h.ptr[4] + e);
    h.ptr[5] = (h.ptr[5] + f);
    h.ptr[6] = (h.ptr[6] + g);
    h.ptr[7] = (h.ptr[7] + hh);
}

AL_INTERNAL void SelfHostSha256__initHash(al_span_u32 h) {
    h.ptr[0] = 1779033703;
    h.ptr[1] = 3144134277ULL;
    h.ptr[2] = 1013904242;
    h.ptr[3] = 2773480762ULL;
    h.ptr[4] = 1359893119;
    h.ptr[5] = 2600822924ULL;
    h.ptr[6] = 528734635;
    h.ptr[7] = 1541459225;
}

AL_INTERNAL void SelfHostSha256__hashBytes(al_span_u8 msg, size_t totalLen, al_span_u8 outDigest) {
    uint32_t __al_stack_h[8] = { 0 };
    al_span_u32 h = { .ptr = __al_stack_h, .count = 8u };
    uint32_t __al_stack_k[64] = { 0 };
    al_span_u32 k = { .ptr = __al_stack_k, .count = 64u };
    uint32_t __al_stack_w[64] = { 0 };
    al_span_u32 w = { .ptr = __al_stack_w, .count = 64u };
    uint8_t __al_stack_blk[64] = { 0 };
    al_span_u8 blk = { .ptr = __al_stack_blk, .count = 64u };
    SelfHostSha256__initHash(h);
    SelfHostSha256__fillKLow(k);
    SelfHostSha256__fillKHigh(k);
    size_t off = 0;
    while ((off + 64) <= totalLen) {
        SelfHostSha256__compressAt(h, msg, off, k, w);
        off += 64;
    }
    for (size_t i = 0; i < 64; ++i) {
        blk.ptr[i] = 0;
    }
    const size_t rem = (totalLen - off);
    if (rem < 64) {
        for (size_t i = 0; i < rem; ++i) {
            blk.ptr[i] = msg.ptr[(off + i)];
        }
        blk.ptr[rem] = 128;
        if (rem >= 56) {
            SelfHostSha256__compressAt(h, blk, 0, k, w);
            for (size_t i = 0; i < 64; ++i) {
                blk.ptr[i] = 0;
            }
        }
        const uint64_t bitLen = (((uint64_t)(totalLen)) * 8);
        SelfHostSha256__storeBe32(blk, 56, ((uint32_t)(((bitLen >> 32) & 4294967295ULL))));
        SelfHostSha256__storeBe32(blk, 60, ((uint32_t)((bitLen & 4294967295ULL))));
        SelfHostSha256__compressAt(h, blk, 0, k, w);
    }
    for (size_t i = 0; i < 8; ++i) {
        SelfHostSha256__storeBe32(outDigest, (i * 4), h.ptr[i]);
    }
}

AL_INTERNAL uint8_t SelfHostSha256__nibbleHex(uint8_t nib) {
    const uint8_t lo = (nib & 15);
    if (lo < 10) {
        return (48 + lo);
    } else {
        return (87 + lo);
    }
}

AL_INTERNAL void SelfHostSha256__hashHex(al_span_u8 msg, size_t totalLen, al_span_u8 outHex) {
    uint8_t __al_stack_dig[32] = { 0 };
    al_span_u8 dig = { .ptr = __al_stack_dig, .count = 32u };
    SelfHostSha256__hashBytes(msg, totalLen, dig);
    for (size_t i = 0; i < 32; ++i) {
        const uint8_t b = dig.ptr[i];
        outHex.ptr[(i * 2)] = SelfHostSha256__nibbleHex((b >> 4));
        outHex.ptr[((i * 2) + 1)] = SelfHostSha256__nibbleHex(b);
    }
}

void al_sha256_bytes(al_span_u8 msg, size_t totalLen, al_span_u8 outDigest) {
    SelfHostSha256__hashBytes(msg, totalLen, outDigest);
}

void al_sha256_hex(al_span_u8 msg, size_t totalLen, al_span_u8 outHex) {
    SelfHostSha256__hashHex(msg, totalLen, outHex);
}

