/* GENERATED FROM PURE al SOURCES BY CEmitter.emitBundle — DO NOT EDIT BY HAND */
#include "al_bootstrap_lexer.h"
#include <stdlib.h>
#if defined(__GNUC__) || defined(__clang__)
#define AL_INTERNAL static inline __attribute__((unused))
#else
#define AL_INTERNAL static inline
#endif

AL_INTERNAL al_span_u8 al_heap_alloc_u8(size_t n) { return (al_span_u8){ .ptr = (uint8_t *)calloc(n ? n : 1u, 1u), .count = n }; }
AL_INTERNAL al_span_u32 al_heap_alloc_u32(size_t n) { return (al_span_u32){ .ptr = (uint32_t *)calloc(n ? n : 1u, sizeof(uint32_t)), .count = n }; }
AL_INTERNAL al_span_u64 al_heap_alloc_u64(size_t n) { return (al_span_u64){ .ptr = (uint64_t *)calloc(n ? n : 1u, sizeof(uint64_t)), .count = n }; }
AL_INTERNAL al_span_usize al_heap_alloc_usize(size_t n) { return (al_span_usize){ .ptr = (size_t *)calloc(n ? n : 1u, sizeof(size_t)), .count = n }; }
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
AL_INTERNAL uint32_t CdclHeap__luby(uint32_t idx);
AL_INTERNAL uint8_t CdclHeap__litVal(al_span_u8 vBytes, uint32_t lit);
AL_INTERNAL void CdclHeap__addWatch(uint32_t lit, uint32_t taggedCid, uint32_t blocker, al_span_u32 wHead, al_span_u32 wArena, al_span_u32 st);
AL_INTERNAL void CdclHeap__heapSiftUp(size_t idx0, al_span_u32 vData);
AL_INTERNAL size_t CdclHeap__heapBestChild(size_t i, size_t hLen, al_span_u32 vData);
AL_INTERNAL void CdclHeap__heapSiftDown(size_t idx0, size_t hLen, al_span_u32 vData);
AL_INTERNAL void CdclHeap__heapInsert(uint32_t v, al_span_u32 vData, al_span_u32 st);
AL_INTERNAL void CdclHeap__bumpVar(uint32_t v, al_span_u32 vData, al_span_u32 st);
AL_INTERNAL bool CdclHeap__enqueue(uint32_t lit, uint32_t reasonCid, al_span_u8 vBytes, al_span_u32 vData, al_span_u32 st);
AL_INTERNAL uint32_t CdclHeap__pickDecisionVar(al_span_u8 vBytes, al_span_u32 vData, al_span_u32 st);
AL_INTERNAL void CdclHeap__appendRup(al_span_u32 clause, size_t cLen, al_span_u32 outRup, al_span_u32 st);
AL_INTERNAL void CdclBcp__reattachWatches(uint32_t curW0, size_t flIdx, al_span_u32 wHead, al_span_u32 wArena);
AL_INTERNAL bool CdclBcp__findReplacementWatch(size_t base, size_t len, uint32_t falseLit, uint32_t curW, al_span_u32 cLits, al_span_u8 vBytes, al_span_u32 wHead, al_span_u32 wArena);
AL_INTERNAL uint32_t CdclBcp__inspectClauseWatch(uint32_t curW, size_t flIdx, uint32_t falseLit, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 wHead, al_span_u32 wArena, al_span_u8 vBytes, al_span_u32 vData, al_span_u32 st);
AL_INTERNAL uint32_t CdclBcp__propagate(al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 wHead, al_span_u32 wArena, al_span_u8 vBytes, al_span_u32 vData, al_span_u32 st);
AL_INTERNAL void CdclBcp__backtrackTo(uint32_t targetLevel, al_span_u8 vBytes, al_span_u32 vData, al_span_u32 st);
AL_INTERNAL bool CdclAnalyze__isRedundantLit(uint32_t reasonCid, uint32_t skipVar, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 vData, uint32_t epoch);
AL_INTERNAL size_t CdclAnalyze__minimizeLearnt(size_t lCount0, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 vData, uint32_t epoch, al_span_u32 learnt);
AL_INTERNAL uint32_t CdclAnalyze__computeLbd(al_span_u32 learnt, size_t lCount, al_span_u32 vData, al_span_u32 lbdMark, al_span_u32 st);
AL_INTERNAL uint32_t CdclAnalyze__placeSecondWatch(size_t lCount, al_span_u32 vData, al_span_u32 learnt);
AL_INTERNAL void CdclAnalyze__scanResolveClause(uint32_t cid, uint32_t skipVar, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 vData, al_span_u32 learnt, al_span_u32 st);
AL_INTERNAL uint64_t CdclAnalyze__analyze1UIP(uint32_t conflictCid, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 vData, al_span_u32 learnt, al_span_u32 st);
AL_INTERNAL uint32_t CdclAnalyze__addLearntClause(al_span_u32 learnt, size_t lCount, uint32_t lbd, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 wHead, al_span_u32 wArena, al_span_u32 st);
AL_INTERNAL uint32_t CdclAnalyze__reduceClausePass(size_t origClauses, size_t totalC, al_span_u32 cMeta);
AL_INTERNAL uint64_t CdclAnalyze__compactLearntClauses(size_t origClauses, size_t totalC, al_span_u32 cLits, al_span_u32 cMeta);
AL_INTERNAL void CdclAnalyze__reduceDatabase(size_t origClauses, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 wHead, al_span_u32 wArena, al_span_u32 st);
AL_INTERNAL size_t RupChecker__litVar(uint32_t lit);
AL_INTERNAL uint8_t RupChecker__litVal(al_span_u8 vals, uint32_t lit);
AL_INTERNAL uint32_t RupChecker__assignLit(al_span_u8 vals, al_span_u32 trail, al_span_usize st, uint32_t lit);
AL_INTERNAL void RupChecker__unwindTrail(al_span_u8 vals, al_span_u32 trail, al_span_usize st, size_t mark);
AL_INTERNAL bool RupChecker__validateClauseLits(al_span_u32 buf, size_t from, size_t to, size_t numVars);
AL_INTERNAL uint32_t RupChecker__evalIndexedClause(al_span_u32 db, size_t start, size_t end, al_span_u8 vals, al_span_u32 trail, al_span_usize st);
AL_INTERNAL bool RupChecker__watchSkipsClause(al_span_u32 db, al_span_u32 meta, al_span_u8 vals, size_t ci);
AL_INTERNAL uint32_t RupChecker__propagateIndexed(al_span_u32 db, al_span_u32 meta, al_span_u8 vals, al_span_u32 trail, al_span_usize st);
AL_INTERNAL bool RupChecker__appendIndexedClause(al_span_u32 src, size_t from, size_t to, al_span_u32 db, al_span_u32 meta, al_span_usize st);
AL_INTERNAL size_t RupChecker__scanClauseEnd(al_span_u32 buf, size_t from, size_t limit);
AL_INTERNAL bool RupChecker__loadOriginalCnf(al_span_u32 cnf, size_t cnfLen, al_span_u32 db, al_span_u32 meta, al_span_usize st);
AL_INTERNAL uint32_t RupChecker__checkRupStep(al_span_u32 db, al_span_u32 meta, al_span_u32 rup, size_t start, size_t end, al_span_u8 vals, al_span_u32 trail, al_span_usize st);
AL_INTERNAL bool RupChecker__runProofLoop(al_span_u32 rup, size_t rupLen, al_span_u32 db, al_span_u32 meta, al_span_u8 vals, al_span_u32 trail, al_span_usize st);
AL_INTERNAL bool RupChecker__verifyUnsat(al_span_u32 cnf, size_t cnfLen, al_span_u32 rup, size_t rupLen, size_t numVars);
AL_INTERNAL uint32_t CdclEngine__luby(uint32_t idx);
AL_INTERNAL uint32_t CdclEngine__loadCnf(al_span_u32 cnf, size_t cnfLen, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 wHead, al_span_u32 wArena, al_span_u8 vBytes, al_span_u32 vData, al_span_u32 st);
AL_INTERNAL uint32_t CdclEngine__applyLearntClause(size_t origClauses, size_t lCount, uint32_t lbd, al_span_u32 learnt, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 wHead, al_span_u32 wArena, al_span_u8 vBytes, al_span_u32 vData, al_span_u32 outRup, al_span_u32 st);
AL_INTERNAL uint32_t CdclEngine__decideNext(al_span_u8 vBytes, al_span_u32 vData, al_span_u32 st);
AL_INTERNAL uint32_t CdclEngine__runSearchLoop(size_t origClauses, uint32_t maxConflicts, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 wHead, al_span_u32 wArena, al_span_u8 vBytes, al_span_u32 vData, al_span_u32 learnt, al_span_u32 lbdMark, al_span_u32 outRup, al_span_u32 st);
AL_INTERNAL size_t CdclEngine__clampArenaSize(size_t need);
AL_INTERNAL uint32_t CdclEngine__solveWithRup(al_span_u32 cnf, size_t cnfLen, size_t numVars, uint32_t maxConflicts, al_span_u8 outValues, al_span_u32 outRup, al_span_usize outRupLen);
AL_INTERNAL uint32_t CdclEngine__solve(al_span_u32 cnf, size_t cnfLen, size_t numVars, uint32_t maxConflicts, al_span_u8 outValues);
AL_INTERNAL bool SmtLexer__sliceEq(al_span_u8 src, size_t off, size_t len, al_span_u8 bytes);
AL_INTERNAL bool SmtLexer__isSpace(uint8_t b);
AL_INTERNAL bool SmtLexer__isAtomChar(uint8_t b);
AL_INTERNAL void SmtLexer__skipWs(al_span_u8 src, size_t srcLen, al_span_usize p);
AL_INTERNAL size_t SmtLexer__scanQuotedAtom(al_span_u8 src, size_t srcLen, size_t pos);
AL_INTERNAL size_t SmtLexer__scanPlainAtom(al_span_u8 src, size_t srcLen, size_t pos);
AL_INTERNAL uint32_t SmtLexer__nextTok(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_usize tok);
AL_INTERNAL uint32_t SmtLexer__peekKind(al_span_u8 src, size_t srcLen, al_span_usize p);
AL_INTERNAL bool SmtLexer__skipSexpr(al_span_u8 src, size_t srcLen, al_span_usize p);
AL_INTERNAL uint64_t SmtLexer__parseDecU64(al_span_u8 src, size_t off, size_t len);
AL_INTERNAL uint64_t SmtLexer__hexNibble(uint8_t b);
AL_INTERNAL uint64_t SmtLexer__parseHexU64(al_span_u8 src, size_t off, size_t len);
AL_INTERNAL uint64_t SmtLexer__parseBinU64(al_span_u8 src, size_t off, size_t len);
AL_INTERNAL uint32_t SmtLexer__parseSort(al_span_u8 src, size_t srcLen, al_span_usize p);
AL_INTERNAL uint32_t SmtLexer__opCodeBool(al_span_u8 src, size_t off, size_t len);
AL_INTERNAL uint32_t SmtLexer__opCodeBvBit(al_span_u8 src, size_t off, size_t len);
AL_INTERNAL uint32_t SmtLexer__opCodeBvArith(al_span_u8 src, size_t off, size_t len);
AL_INTERNAL uint32_t SmtLexer__opCodeBvCmp(al_span_u8 src, size_t off, size_t len);
AL_INTERNAL uint32_t SmtLexer__opCodeArr(al_span_u8 src, size_t off, size_t len);
AL_INTERNAL uint32_t SmtLexer__matchOpCode(al_span_u8 src, size_t off, size_t len);
AL_INTERNAL void SmtLexer__parseDecU128(al_span_u8 src, size_t off, size_t len, al_span_u64 outHiLo);
AL_INTERNAL bool SmtLexer__skipCommandRest(al_span_u8 src, size_t srcLen, al_span_usize p);
AL_INTERNAL bool SmtDag__isCommutativeKind(uint32_t k);
AL_INTERNAL uint32_t SmtDag__findExistingNode(al_span_u32 nodes, size_t count, uint32_t kind, uint32_t sort, uint32_t a, uint32_t b, uint32_t c, uint32_t d);
AL_INTERNAL uint32_t SmtDag__canonicalizeOrder(al_span_u32 nodes, al_span_u32 st, uint32_t kind, uint32_t a, uint32_t b);
AL_INTERNAL uint32_t SmtDag__addNode(al_span_u32 nodes, al_span_u32 st, uint32_t kind, uint32_t sort, uint32_t a, uint32_t b, uint32_t c, uint32_t d);
AL_INTERNAL uint32_t SmtDag__addBvConst64(al_span_u32 nodes, al_span_u32 st, uint32_t width, uint64_t val);
AL_INTERNAL uint32_t SmtDag__addSymbol(al_span_u32 syms, al_span_u32 st, size_t off, size_t len, uint32_t sort, uint32_t flags);
AL_INTERNAL uint32_t SmtDag__lookupSymbol(al_span_u8 src, al_span_u32 syms, size_t symCount, size_t off, size_t len);
AL_INTERNAL uint32_t SmtDag__nodeSort(al_span_u32 nodes, uint32_t id);
AL_INTERNAL uint32_t SmtDag__resultSortOf(uint32_t op, al_span_u32 nodes, uint32_t a, uint32_t b);
AL_INTERNAL uint32_t SmtDag__parseBitLiteral(al_span_u8 src, size_t off, size_t len, al_span_u32 nodes, al_span_u32 st);
AL_INTERNAL uint32_t SmtDag__parseAtomExpr(al_span_u8 src, size_t off, size_t len, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 st);
AL_INTERNAL uint32_t SmtDag__parseBvIndexedConst(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_u32 nodes, al_span_u32 st);
AL_INTERNAL uint32_t SmtDag__foldNaryOp(uint32_t op, al_span_u32 argIds, size_t argc, al_span_u32 nodes, al_span_u32 st);
AL_INTERNAL bool SmtDag__parseDeclareCmd(al_span_u8 src, size_t srcLen, bool isFun, al_span_usize p, al_span_u32 syms, al_span_u32 st);
AL_INTERNAL uint32_t SmtParser__parseAsConst(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 st, uint32_t depth);
AL_INTERNAL uint32_t SmtParser__parseIndexedOp(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 st, uint32_t depth);
AL_INTERNAL uint32_t SmtParser__parseLetExpr(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 st, uint32_t depth);
AL_INTERNAL uint32_t SmtParser__parseUfCall(al_span_u8 src, size_t hOff, size_t hLen, al_span_u32 argIds, size_t argc, al_span_u32 syms, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 st);
AL_INTERNAL size_t SmtParser__parseCallArgs(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 argIds, al_span_u32 st, uint32_t depth);
AL_INTERNAL uint32_t SmtParser__parseCallList(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 st, uint32_t depth);
AL_INTERNAL uint32_t SmtParser__parseExpr(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 st, uint32_t depth);
AL_INTERNAL bool SmtParser__parseCommand(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 asserts, al_span_u32 st);
AL_INTERNAL bool SmtParser__parseScript(al_span_u8 src, size_t srcLen, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 asserts, al_span_u32 st);
AL_INTERNAL uint32_t SmtGates__litTrue(void);
AL_INTERNAL uint32_t SmtGates__litFalse(void);
AL_INTERNAL uint32_t SmtGates__freshVar(al_span_u32 bs);
AL_INTERNAL size_t SmtGates__allocBits(size_t width, al_span_u32 bs);
AL_INTERNAL void SmtGates__addClause1(uint32_t a, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL void SmtGates__addClause2(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL void SmtGates__addClause3(uint32_t a, uint32_t b, uint32_t c, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL void SmtGates__addClause4(uint32_t a, uint32_t b, uint32_t c, uint32_t d, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtGates__gateAnd(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtGates__gateOr(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtGates__gateXor(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtGates__gateEq(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtGates__gateIte(uint32_t c, uint32_t t, uint32_t e, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtGates__bvEq(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtGates__bvIte(al_span_u32 bitPool, uint32_t cond, size_t tOff, size_t eOff, size_t w, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtGates__bvAddWithCarry(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, uint32_t carryIn, al_span_u32 carryOut, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtGates__fullAdderSum(uint32_t a, uint32_t b, uint32_t c, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtGates__fullAdderCarry(uint32_t a, uint32_t b, uint32_t c, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtGates__bvSub(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 carryOut, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtGates__bvNeg(al_span_u32 bitPool, size_t aOff, size_t w, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtGates__bvUlt(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtBlastDiv__bvSlt(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtBlastDiv__fullAdderBit(uint32_t a, uint32_t b, uint32_t carry, al_span_u32 outCout, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtBlastDiv__bvUdivRem(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, bool wantRem, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtBlastDiv__bvSdivRem(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, bool wantRem, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtBlast__litTrue(void);
AL_INTERNAL uint32_t SmtBlast__litFalse(void);
AL_INTERNAL uint32_t SmtBlast__freshVar(al_span_u32 bs);
AL_INTERNAL size_t SmtBlast__allocBits(size_t width, al_span_u32 bs);
AL_INTERNAL void SmtBlast__addClause1(uint32_t a, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL void SmtBlast__addClause2(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL void SmtBlast__addClause3(uint32_t a, uint32_t b, uint32_t c, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL void SmtBlast__addClause4(uint32_t a, uint32_t b, uint32_t c, uint32_t d, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtBlast__gateAnd(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtBlast__gateOr(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtBlast__gateXor(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtBlast__gateEq(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtBlast__gateIte(uint32_t c, uint32_t t, uint32_t e, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtBlast__bvEq(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtBlast__bvIte(al_span_u32 bitPool, uint32_t cond, size_t tOff, size_t eOff, size_t w, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtBlast__bvAddWithCarry(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, uint32_t cin, al_span_u32 carryOut, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtBlast__bvSub(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 carryOut, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtBlast__bvNeg(al_span_u32 bitPool, size_t aOff, size_t w, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtBlast__bvUlt(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtBlast__bvSlt(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtBlast__bvUdivRem(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, bool wantRem, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtBlast__bvSdivRem(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, bool wantRem, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtBlast__countNonZeroBits(al_span_u32 bitPool, size_t off, size_t w);
AL_INTERNAL size_t SmtBlast__bvMul(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL void SmtBlast__barrelShiftStep(al_span_u32 cur, size_t w, size_t step, uint32_t sb, uint32_t dir, uint32_t fillBit, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtBlast__bvShift(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, uint32_t dir, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL uint32_t SmtBlastOps__nodeKind(al_span_u32 nodes, uint32_t id);
AL_INTERNAL uint32_t SmtBlastOps__nodeSort(al_span_u32 nodes, uint32_t id);
AL_INTERNAL uint32_t SmtBlastOps__nodeA(al_span_u32 nodes, uint32_t id);
AL_INTERNAL uint32_t SmtBlastOps__nodeB(al_span_u32 nodes, uint32_t id);
AL_INTERNAL uint32_t SmtBlastOps__nodeC(al_span_u32 nodes, uint32_t id);
AL_INTERNAL uint32_t SmtBlastOps__nodeD(al_span_u32 nodes, uint32_t id);
AL_INTERNAL size_t SmtBlastOps__ensureSymBits(uint32_t sid, uint32_t sort, al_span_u32 work, al_span_u32 bitPool, al_span_u32 bs);
AL_INTERNAL size_t SmtBlastOps__blastConst(al_span_u32 nodes, uint32_t id, al_span_u32 bitPool, al_span_u32 bs);
AL_INTERNAL size_t SmtBlastOps__blastBoolOp(uint32_t kind, al_span_usize ops, uint32_t aSort, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtBlastOps__blastBvBitwise(uint32_t kind, size_t aOff, size_t bOff, size_t w, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtBlastOps__blastBvCmp(uint32_t kind, size_t aOff, size_t bOff, size_t w, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtBlastOps__blastBvArith(uint32_t kind, size_t aOff, size_t bOff, size_t w, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL size_t SmtBlastOps__blastBvStruct(uint32_t kind, al_span_u32 nodes, uint32_t id, size_t aOff, size_t bOff, al_span_u32 bitPool, al_span_u32 bs);
AL_INTERNAL bool SmtBlastOps__bitsAreDistinctConst(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w);
AL_INTERNAL void SmtBlastOps__emitArrayAckermann(al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL void SmtBlastOps__emitUfAckermann(al_span_u32 nodes, al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL bool SmtBlastOps__evalBitValue(al_span_u8 satVals, uint32_t lit);
AL_INTERNAL void SmtBlastOps__extractModel(al_span_u32 syms, size_t symCount, al_span_u32 work, size_t symBitsBase, al_span_u32 bitPool, al_span_u8 satVals, al_span_u64 outModelVals);
AL_INTERNAL size_t SmtBlastDag__recordBaseArrayRead(uint32_t arrSymId, size_t idxOff, size_t idxW, size_t elemW, al_span_u32 work, al_span_u32 bitPool, al_span_u32 bs);
AL_INTERNAL size_t SmtBlastDag__blastSelect(al_span_u32 nodes, uint32_t arrNode, size_t idxOff, al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs, uint32_t depth);
AL_INTERNAL size_t SmtBlastDag__blastUfNode(al_span_u32 nodes, uint32_t id, al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs, uint32_t depth);
AL_INTERNAL bool SmtBlastDag__isBitwiseKind(uint32_t k);
AL_INTERNAL size_t SmtBlastDag__blastCompound(al_span_u32 nodes, uint32_t id, al_span_usize ops, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL bool SmtBlastDag__hasSecondOperand(uint32_t kind);
AL_INTERNAL size_t SmtBlastDag__blastOperatorNode(al_span_u32 nodes, uint32_t id, uint32_t kind, al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs, uint32_t depth);
AL_INTERNAL size_t SmtBlastDag__blastNode(al_span_u32 nodes, uint32_t id, al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs, uint32_t depth);
AL_INTERNAL uint32_t SmtSolver__solveBlastedCnf(al_span_u32 cnf, al_span_u32 syms, size_t symCount, al_span_u32 work, al_span_u32 bitPool, al_span_u32 bs, uint32_t maxConflicts, bool certifyRup, al_span_u64 outModelVals, al_span_u32 outStats);
AL_INTERNAL bool SmtSolver__tryRegisterAlias(al_span_u32 nodes, uint32_t id, al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs);
AL_INTERNAL bool SmtSolver__assertNegatedRoot(al_span_u32 nodes, uint32_t inner, al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs, uint32_t depth);
AL_INTERNAL void SmtSolver__assertRoot(al_span_u32 nodes, uint32_t id, al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs, uint32_t depth);
AL_INTERNAL uint32_t SmtSolver__blastAndSolve(al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 syms, al_span_u32 asserts, al_span_u32 pSt, uint32_t maxConflicts, bool certifyRup, al_span_u64 outModelVals, al_span_u32 outStats);
AL_INTERNAL void SmtSolver__copySymMeta(al_span_u32 syms, size_t symCount, al_span_u32 outSymMeta);
AL_INTERNAL uint32_t SmtSolver__checkScriptWithMeta(al_span_u8 src, size_t srcLen, uint32_t maxConflicts, bool certifyRup, al_span_u64 outModelVals, al_span_u32 outSymMeta, al_span_u32 outStats);
AL_INTERNAL uint32_t SmtSolver__checkScript(al_span_u8 src, size_t srcLen, uint32_t maxConflicts, bool certifyRup, al_span_u64 outModelVals, al_span_u32 outStats);
AL_INTERNAL bool WeakMemoryAxioms__hasAcquire(uint32_t ord);
AL_INTERNAL bool WeakMemoryAxioms__hasRelease(uint32_t ord);
AL_INTERNAL bool WeakMemoryAxioms__isRead(uint32_t kind);
AL_INTERNAL bool WeakMemoryAxioms__isWrite(uint32_t kind);
AL_INTERNAL bool WeakMemoryAxioms__isScEvent(al_span_u32 ev, size_t idx);
AL_INTERNAL bool WeakMemoryAxioms__closureAcyclic(al_span_u8 mat, size_t n);
AL_INTERNAL bool WeakMemoryAxioms__hasAdjacentFence(al_span_u32 ev, size_t n, size_t idx, bool before, bool wantRelease);
AL_INTERNAL void WeakMemoryAxioms__addPoEdges(al_span_u32 ev, size_t n, al_span_u8 poRf, al_span_u8 hb);
AL_INTERNAL bool WeakMemoryAxioms__buildPoRfAndHb(al_span_u32 ev, size_t n, al_span_u32 rf, al_span_u8 poRf, al_span_u8 hb);
AL_INTERNAL bool WeakMemoryAxioms__checkCoWW(al_span_u32 ev, size_t n, al_span_u32 coRank, al_span_u8 hb, al_span_u8 coMat);
AL_INTERNAL bool WeakMemoryAxioms__checkCoRR(al_span_u32 ev, size_t n, size_t r, uint32_t loc, uint32_t rwRank, al_span_u32 rf, al_span_u32 coRank, al_span_u8 hb);
AL_INTERNAL bool WeakMemoryAxioms__checkReadCoherence(al_span_u32 ev, size_t n, size_t r, al_span_u32 rf, al_span_u32 coRank, al_span_u8 hb, al_span_u8 frMat);
AL_INTERNAL bool WeakMemoryAxioms__checkCoherenceAndFr(al_span_u32 ev, size_t n, al_span_u32 rf, al_span_u32 coRank, al_span_u8 hb, al_span_u8 coMat, al_span_u8 frMat);
AL_INTERNAL bool WeakMemoryAxioms__hasScFenceBetween(al_span_u32 ev, size_t a, size_t b);
AL_INTERNAL void WeakMemoryAxioms__liftFencePair(al_span_u8 hb, al_span_u8 coMat, al_span_u8 frMat, size_t n, size_t f1, size_t f2, al_span_u8 scMat);
AL_INTERNAL void WeakMemoryAxioms__addDirectScEdges(al_span_u32 ev, size_t n, al_span_u8 hb, al_span_u8 coMat, al_span_u8 frMat, al_span_u8 scMat);
AL_INTERNAL bool WeakMemoryAxioms__checkSeqCstAcyclic(al_span_u32 ev, size_t n, al_span_u8 hb, al_span_u8 coMat, al_span_u8 frMat, al_span_u8 scMat);
AL_INTERNAL bool WeakMemoryAxioms__nextPermutation(al_span_u32 arr, size_t len);
AL_INTERNAL uint32_t WeakMemoryChecker__ordRelaxed(void);
AL_INTERNAL uint32_t WeakMemoryChecker__ordAcquire(void);
AL_INTERNAL uint32_t WeakMemoryChecker__ordRelease(void);
AL_INTERNAL uint32_t WeakMemoryChecker__ordSeqCst(void);
AL_INTERNAL uint32_t WeakMemoryChecker__ordArmLdapr(void);
AL_INTERNAL void WeakMemoryChecker__extractOutcomeRow(al_span_u32 ev, size_t n, al_span_u32 rf, size_t numRegs, al_span_u32 cur);
AL_INTERNAL void WeakMemoryChecker__recordOutcome(al_span_u32 ev, size_t n, al_span_u32 rf, size_t numRegs, al_span_u32 outOutcomes, al_span_u32 outStats);
AL_INTERNAL bool WeakMemoryChecker__advanceCoOdometer(size_t numLocs, al_span_usize locCnt, al_span_u32 perms);
AL_INTERNAL void WeakMemoryChecker__collectWritesPerLoc(al_span_u32 ev, size_t n, size_t numLocs, al_span_u32 locWrites, al_span_usize locCnt, al_span_u32 perms, al_span_u32 coRank);
AL_INTERNAL void WeakMemoryChecker__enumerateCoForRf(al_span_u32 ev, size_t n, size_t numLocs, al_span_u32 rf, size_t numRegs, al_span_u32 outOutcomes, al_span_u32 outStats);
AL_INTERNAL void WeakMemoryChecker__buildEventTable(al_span_u32 events, size_t numEvents, size_t numLocs, al_span_u32 ev);
AL_INTERNAL size_t WeakMemoryChecker__collectReadsAndCands(al_span_u32 ev, size_t n, size_t numLocs, al_span_u32 reads, al_span_u32 cands, al_span_usize candCnt);
AL_INTERNAL bool WeakMemoryChecker__advanceRfChoice(al_span_u32 ev, al_span_u32 reads, size_t readCnt, al_span_usize candCnt, al_span_usize rfChoice);
AL_INTERNAL bool WeakMemoryChecker__isValidInput(al_span_u32 events, size_t numEvents, size_t numLocs, size_t numRegs, al_span_u32 outStats);
AL_INTERNAL uint32_t WeakMemoryChecker__explore(al_span_u32 events, size_t numEvents, size_t numLocs, size_t numRegs, al_span_u32 outOutcomes, al_span_u32 outStats);
AL_INTERNAL bool WeakMemoryChecker__hasOutcome2(al_span_u32 outcomes, size_t count, uint32_t v0, uint32_t v1);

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
        {
            return 128;
        }
        case 10:
        {
            return 129;
        }
        case 9:
        case 13:
        {
            return 130;
        }
        case 47:
        {
            return 131;
        }
        default:
        {
            return 64;
        }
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
        {
            return 14;
        }
        case 28265:
        {
            return 20;
        }
        case 29537:
        {
            return 21;
        }
        case 29545:
        {
            return 22;
        }
        default:
        {
            return 25;
        }
    }
}

AL_INTERNAL uint8_t classifyKeywordLen3(al_span_u8 src, size_t start) {
    const uint32_t w = ((((uint32_t)(src.ptr[start])) | (((uint32_t)(src.ptr[(start + 1)])) << 8)) | (((uint32_t)(src.ptr[(start + 2)])) << 16));
    switch (w) {
        case 6582125:
        {
            return 1;
        }
        case 6648693:
        {
            return 2;
        }
        case 6452592:
        {
            return 3;
        }
        case 7239014:
        {
            return 4;
        }
        case 7628140:
        {
            return 11;
        }
        case 7496054:
        {
            return 12;
        }
        case 7632237:
        {
            return 13;
        }
        case 7499622:
        {
            return 16;
        }
        default:
        {
            return 25;
        }
    }
}

AL_INTERNAL uint8_t classifyKeywordLen4(al_span_u8 src, size_t start) {
    const uint32_t w = (((((uint32_t)(src.ptr[start])) | (((uint32_t)(src.ptr[(start + 1)])) << 8)) | (((uint32_t)(src.ptr[(start + 2)])) << 16)) | (((uint32_t)(src.ptr[(start + 3)])) << 24));
    switch (w) {
        case 1701869940:
        {
            return 5;
        }
        case 1836412517:
        {
            return 7;
        }
        case 1702060387:
        {
            return 8;
        }
        case 1702063205:
        {
            return 15;
        }
        case 1752459639:
        {
            return 19;
        }
        case 1702195828:
        {
            return 23;
        }
        default:
        {
            return 25;
        }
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
        {
            return classifyKeywordLen2(src, start);
        }
        case 3:
        {
            return classifyKeywordLen3(src, start);
        }
        case 4:
        {
            return classifyKeywordLen4(src, start);
        }
        default:
        {
            return classifyKeywordLong(src, start, length);
        }
    }
}

AL_INTERNAL uint8_t twoCharOpcode(uint8_t b0, uint8_t b1) {
    const uint16_t pair = ((((uint16_t)(b0)) << 8) | ((uint16_t)(b1)));
    switch (pair) {
        case 15677:
        {
            return 48;
        }
        case 8509:
        {
            return 49;
        }
        case 15421:
        {
            return 50;
        }
        case 11582:
        {
            return 72;
        }
        case 15678:
        {
            return 73;
        }
        case 9766:
        {
            return 66;
        }
        case 31868:
        {
            return 68;
        }
        case 16191:
        {
            return 78;
        }
        case 11045:
        {
            return 57;
        }
        case 11557:
        {
            return 58;
        }
        case 10789:
        {
            return 59;
        }
        case 11132:
        {
            return 60;
        }
        case 11644:
        {
            return 61;
        }
        case 10876:
        {
            return 62;
        }
        case 11050:
        {
            return 63;
        }
        case 24106:
        {
            return 64;
        }
        case 11069:
        {
            return 79;
        }
        case 11581:
        {
            return 80;
        }
        case 10813:
        {
            return 81;
        }
        case 31805:
        {
            return 82;
        }
        case 9789:
        {
            return 83;
        }
        case 24125:
        {
            return 84;
        }
        default:
        {
            return 0;
        }
    }
}

AL_INTERNAL uint8_t singleDelimiterKind(uint8_t b) {
    switch (b) {
        case 123:
        {
            return 33;
        }
        case 125:
        {
            return 34;
        }
        case 40:
        {
            return 35;
        }
        case 41:
        {
            return 36;
        }
        case 91:
        {
            return 37;
        }
        case 93:
        {
            return 38;
        }
        case 44:
        {
            return 39;
        }
        case 59:
        {
            return 40;
        }
        case 58:
        {
            return 41;
        }
        default:
        {
            return 0;
        }
    }
}

AL_INTERNAL uint8_t oneCharOpcode(uint8_t b) {
    switch (b) {
        case 60:
        {
            return 45;
        }
        case 61:
        {
            return 47;
        }
        case 43:
        {
            return 52;
        }
        case 45:
        {
            return 53;
        }
        case 42:
        {
            return 54;
        }
        case 47:
        {
            return 55;
        }
        case 37:
        {
            return 56;
        }
        case 38:
        {
            return 65;
        }
        case 124:
        {
            return 67;
        }
        case 94:
        {
            return 69;
        }
        case 126:
        {
            return 70;
        }
        case 33:
        {
            return 71;
        }
        case 63:
        {
            return 44;
        }
        default:
        {
            return 86;
        }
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
        {
            kindOutput.ptr[0] = 74;
            return 3;
        }
        case 3948606:
        case 3943230:
        {
            kindOutput.ptr[0] = 85;
            return 3;
        }
        default:
        {
            return 0;
        }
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
        {
            return true;
        }
        case 14441:
        case 3551593:
        case 3289961:
        case 3421801:
        {
            return true;
        }
        case 435845428085:
        case 1819242338:
        case 1718379891:
        case 1851879507:
        {
            return true;
        }
        case 7382880193140061267:
        case 28839375838209352:
        {
            return true;
        }
        default:
        {
            return false;
        }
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

AL_INTERNAL uint32_t CdclHeap__luby(uint32_t idx) {
    uint32_t k = 1;
    uint32_t size = 1;
    uint32_t i = (((idx == 0)) ? (1) : (idx));
    for (size_t _step = 0; _step < 32; ++_step) {
        if (size >= i) {
            break;
        }
        k = (k + 1);
        size = ((size << 1) + 1);
    }
    for (size_t _step = 0; _step < 32; ++_step) {
        if (size == i) {
            const uint32_t sh = ((((k > 1) && (k <= 31))) ? ((k - 1)) : (0));
            return (1 << sh);
        }
        const uint32_t half = ((size - 1) >> 1);
        if (i > half) {
            i = (i - half);
        }
        size = half;
        if (k <= 1) {
            break;
        }
        k = (k - 1);
    }
    return 1;
}

AL_INTERNAL uint8_t CdclHeap__litVal(al_span_u8 vBytes, uint32_t lit) {
    const size_t off = (((size_t)((lit >> 1))) << 1);
    if (off >= vBytes.count) {
        return 0;
    }
    const uint8_t a = vBytes.ptr[off];
    if (a == 0) {
        return 0;
    }
    if ((lit & 1) == 0) {
        return a;
    } else {
        if (a == 1) {
            return 2;
        } else {
            return 1;
        }
    }
}

AL_INTERNAL void CdclHeap__addWatch(uint32_t lit, uint32_t taggedCid, uint32_t blocker, al_span_u32 wHead, al_span_u32 wArena, al_span_u32 st) {
    const size_t wi = ((size_t)(st.ptr[4]));
    const size_t wOff = (wi << 2);
    const size_t li = ((size_t)(lit));
    if (((wOff + 3) >= wArena.count) || (li >= wHead.count)) {
        return;
    }
    wArena.ptr[wOff] = wHead.ptr[li];
    wArena.ptr[(wOff | 1)] = taggedCid;
    wArena.ptr[(wOff | 2)] = blocker;
    wHead.ptr[li] = ((uint32_t)((wi + 1)));
    st.ptr[4] = ((uint32_t)((wi + 1)));
}

AL_INTERNAL void CdclHeap__heapSiftUp(size_t idx0, al_span_u32 vData) {
    size_t i = idx0;
    if (((i << 3) | 5) >= vData.count) {
        return;
    }
    const uint32_t v = vData.ptr[((i << 3) | 5)];
    const size_t vOff = (((size_t)(v)) << 3);
    const uint32_t av = ((((vOff | 3) < vData.count)) ? (vData.ptr[(vOff | 3)]) : (0));
    for (size_t _step = 0; _step < 32; ++_step) {
        if (i == 0) {
            break;
        }
        const size_t p = ((i - 1) >> 1);
        const uint32_t pv = vData.ptr[((p << 3) | 5)];
        const size_t pOff = (((size_t)(pv)) << 3);
        const uint32_t ap = ((((pOff | 3) < vData.count)) ? (vData.ptr[(pOff | 3)]) : (0));
        if (ap >= av) {
            break;
        }
        vData.ptr[((i << 3) | 5)] = pv;
        if ((pOff | 4) < vData.count) {
            vData.ptr[(pOff | 4)] = ((uint32_t)((i + 1)));
        }
        i = p;
    }
    vData.ptr[((i << 3) | 5)] = v;
    if ((vOff | 4) < vData.count) {
        vData.ptr[(vOff | 4)] = ((uint32_t)((i + 1)));
    }
}

AL_INTERNAL size_t CdclHeap__heapBestChild(size_t i, size_t hLen, al_span_u32 vData) {
    const size_t l = ((i << 1) + 1);
    const size_t r = (l + 1);
    if ((r >= hLen) || (((r << 3) | 5) >= vData.count)) {
        return l;
    }
    const size_t vl = (((size_t)(vData.ptr[((l << 3) | 5)])) << 3);
    const size_t vr = (((size_t)(vData.ptr[((r << 3) | 5)])) << 3);
    const uint32_t al = ((((vl | 3) < vData.count)) ? (vData.ptr[(vl | 3)]) : (0));
    const uint32_t ar = ((((vr | 3) < vData.count)) ? (vData.ptr[(vr | 3)]) : (0));
    if (ar > al) {
        return r;
    } else {
        return l;
    }
}

AL_INTERNAL void CdclHeap__heapSiftDown(size_t idx0, size_t hLen, al_span_u32 vData) {
    size_t i = idx0;
    if ((i >= hLen) || (((i << 3) | 5) >= vData.count)) {
        return;
    }
    const uint32_t v = vData.ptr[((i << 3) | 5)];
    const size_t vOff = (((size_t)(v)) << 3);
    const uint32_t av = ((((vOff | 3) < vData.count)) ? (vData.ptr[(vOff | 3)]) : (0));
    for (size_t _step = 0; _step < 32; ++_step) {
        const size_t l = ((i << 1) + 1);
        if ((l >= hLen) || (((l << 3) | 5) >= vData.count)) {
            break;
        }
        const size_t best = CdclHeap__heapBestChild(i, hLen, vData);
        const uint32_t bv = vData.ptr[((best << 3) | 5)];
        const size_t bOff = (((size_t)(bv)) << 3);
        const uint32_t ab = ((((bOff | 3) < vData.count)) ? (vData.ptr[(bOff | 3)]) : (0));
        if (av >= ab) {
            break;
        }
        vData.ptr[((i << 3) | 5)] = bv;
        if ((bOff | 4) < vData.count) {
            vData.ptr[(bOff | 4)] = ((uint32_t)((i + 1)));
        }
        i = best;
    }
    vData.ptr[((i << 3) | 5)] = v;
    if ((vOff | 4) < vData.count) {
        vData.ptr[(vOff | 4)] = ((uint32_t)((i + 1)));
    }
}

AL_INTERNAL void CdclHeap__heapInsert(uint32_t v, al_span_u32 vData, al_span_u32 st) {
    const size_t vOff = (((size_t)(v)) << 3);
    if (((vOff | 4) >= vData.count) || (vData.ptr[(vOff | 4)] != 0)) {
        return;
    }
    const size_t sz = ((size_t)(st.ptr[5]));
    if (((sz << 3) | 5) >= vData.count) {
        return;
    }
    vData.ptr[((sz << 3) | 5)] = v;
    vData.ptr[(vOff | 4)] = ((uint32_t)((sz + 1)));
    st.ptr[5] = ((uint32_t)((sz + 1)));
    CdclHeap__heapSiftUp(sz, vData);
}

AL_INTERNAL void CdclHeap__bumpVar(uint32_t v, al_span_u32 vData, al_span_u32 st) {
    const size_t vOff = (((size_t)(v)) << 3);
    if ((vOff | 4) >= vData.count) {
        return;
    }
    const uint32_t inc = st.ptr[6];
    const uint32_t nv = (vData.ptr[(vOff | 3)] + inc);
    vData.ptr[(vOff | 3)] = nv;
    if (nv >= 1073741824) {
        const size_t numVars = ((size_t)(st.ptr[11]));
        for (size_t i = 1; i < (numVars + 1); ++i) {
            const size_t off = ((i << 3) | 3);
            if (off < vData.count) {
                vData.ptr[off] = (vData.ptr[off] >> 12);
            }
        }
        st.ptr[6] = ((((inc >> 12) == 0)) ? (1) : ((inc >> 12)));
    }
    const uint32_t hp = vData.ptr[(vOff | 4)];
    if (hp != 0) {
        CdclHeap__heapSiftUp(((size_t)((hp - 1))), vData);
    }
}

AL_INTERNAL bool CdclHeap__enqueue(uint32_t lit, uint32_t reasonCid, al_span_u8 vBytes, al_span_u32 vData, al_span_u32 st) {
    const size_t v = ((size_t)((lit >> 1)));
    const size_t bOff = (v << 1);
    if ((v == 0) || ((bOff | 1) >= vBytes.count)) {
        return false;
    }
    const uint8_t want = ((((lit & 1) == 0)) ? (1) : (2));
    const uint8_t cur = vBytes.ptr[bOff];
    if (cur != 0) {
        return (cur == want);
    }
    vBytes.ptr[bOff] = want;
    vBytes.ptr[(bOff | 1)] = want;
    const size_t vOff = (v << 3);
    if ((vOff | 1) < vData.count) {
        vData.ptr[vOff] = st.ptr[2];
        vData.ptr[(vOff | 1)] = reasonCid;
    }
    const size_t tLen = ((size_t)(st.ptr[0]));
    if (((tLen << 3) | 6) < vData.count) {
        vData.ptr[((tLen << 3) | 6)] = lit;
        st.ptr[0] = ((uint32_t)((tLen + 1)));
    }
    return true;
}

AL_INTERNAL uint32_t CdclHeap__pickDecisionVar(al_span_u8 vBytes, al_span_u32 vData, al_span_u32 st) {
    for (size_t _pop = 0; _pop < 262144; ++_pop) {
        const size_t sz = ((size_t)(st.ptr[5]));
        if (sz == 0) {
            return 0;
        }
        const uint32_t top = vData.ptr[5];
        const size_t newSz = (sz - 1);
        st.ptr[5] = ((uint32_t)(newSz));
        const size_t tOff = (((size_t)(top)) << 3);
        if ((tOff | 4) < vData.count) {
            vData.ptr[(tOff | 4)] = 0;
        }
        if (newSz > 0) {
            const uint32_t last = vData.ptr[((newSz << 3) | 5)];
            vData.ptr[5] = last;
            const size_t lOff = (((size_t)(last)) << 3);
            if ((lOff | 4) < vData.count) {
                vData.ptr[(lOff | 4)] = 1;
            }
            CdclHeap__heapSiftDown(0, newSz, vData);
        }
        const size_t bOff = (((size_t)(top)) << 1);
        if ((bOff < vBytes.count) && (vBytes.ptr[bOff] == 0)) {
            return top;
        }
    }
    return 0;
}

AL_INTERNAL void CdclHeap__appendRup(al_span_u32 clause, size_t cLen, al_span_u32 outRup, al_span_u32 st) {
    const size_t p = ((size_t)(st.ptr[13]));
    if ((outRup.count == 0) || (((p + cLen) + 1) > outRup.count)) {
        return;
    }
    for (size_t i = 0; i < cLen; ++i) {
        outRup.ptr[(p + i)] = clause.ptr[i];
    }
    outRup.ptr[(p + cLen)] = 0;
    st.ptr[13] = ((uint32_t)(((p + cLen) + 1)));
}

AL_INTERNAL void CdclBcp__reattachWatches(uint32_t curW0, size_t flIdx, al_span_u32 wHead, al_span_u32 wArena) {
    uint32_t curW = curW0;
    for (size_t _rem = 0; _rem < 262144; ++_rem) {
        if (curW == 0) {
            break;
        }
        const size_t wOff = (((size_t)((curW - 1))) << 2);
        if (wOff >= wArena.count) {
            break;
        }
        const uint32_t nxt = wArena.ptr[wOff];
        wArena.ptr[wOff] = wHead.ptr[flIdx];
        wHead.ptr[flIdx] = curW;
        curW = nxt;
    }
}

AL_INTERNAL bool CdclBcp__findReplacementWatch(size_t base, size_t len, uint32_t falseLit, uint32_t curW, al_span_u32 cLits, al_span_u8 vBytes, al_span_u32 wHead, al_span_u32 wArena) {
    const uint32_t first = cLits.ptr[base];
    const size_t wOff = (((size_t)((curW - 1))) << 2);
    for (size_t k = 2; k < len; ++k) {
        const uint32_t cand = cLits.ptr[(base + k)];
        if (CdclHeap__litVal(vBytes, cand) != 2) {
            cLits.ptr[(base + 1)] = cand;
            cLits.ptr[(base + k)] = falseLit;
            const size_t ci2 = ((size_t)(cand));
            if ((ci2 < wHead.count) && ((wOff | 2) < wArena.count)) {
                wArena.ptr[(wOff | 2)] = first;
                wArena.ptr[wOff] = wHead.ptr[ci2];
                wHead.ptr[ci2] = curW;
            }
            return true;
        }
    }
    return false;
}

AL_INTERNAL uint32_t CdclBcp__inspectClauseWatch(uint32_t curW, size_t flIdx, uint32_t falseLit, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 wHead, al_span_u32 wArena, al_span_u8 vBytes, al_span_u32 vData, al_span_u32 st) {
    const size_t wOff = (((size_t)((curW - 1))) << 2);
    const uint32_t tagged = wArena.ptr[(wOff | 1)];
    const uint32_t blocker = wArena.ptr[(wOff | 2)];
    const uint32_t cid = (tagged >> 1);
    const uint8_t bv = CdclHeap__litVal(vBytes, blocker);
    if (bv == 1) {
        wArena.ptr[wOff] = wHead.ptr[flIdx];
        wHead.ptr[flIdx] = curW;
        return 4294967295ULL;
    }
    if ((tagged & 1) != 0) {
        wArena.ptr[wOff] = wHead.ptr[flIdx];
        wHead.ptr[flIdx] = curW;
        if (bv == 2) {
            return cid;
        }
        const bool _ok = CdclHeap__enqueue(blocker, (cid + 1), vBytes, vData, st);
        (void)_ok;
        return 4294967295ULL;
    }
    const size_t cOff = (((size_t)(cid)) << 2);
    if ((cOff | 1) >= cMeta.count) {
        return 4294967295ULL;
    }
    const size_t base = ((size_t)(cMeta.ptr[cOff]));
    const size_t len = ((size_t)(cMeta.ptr[(cOff | 1)]));
    if ((len < 2) || ((base + len) > cLits.count)) {
        return 4294967295ULL;
    }
    if (cLits.ptr[base] == falseLit) {
        cLits.ptr[base] = cLits.ptr[(base + 1)];
        cLits.ptr[(base + 1)] = falseLit;
    }
    const uint32_t first = cLits.ptr[base];
    if (CdclHeap__litVal(vBytes, first) == 1) {
        wArena.ptr[(wOff | 2)] = first;
        wArena.ptr[wOff] = wHead.ptr[flIdx];
        wHead.ptr[flIdx] = curW;
        return 4294967295ULL;
    }
    if (CdclBcp__findReplacementWatch(base, len, falseLit, curW, cLits, vBytes, wHead, wArena)) {
        return 4294967295ULL;
    }
    wArena.ptr[(wOff | 2)] = first;
    wArena.ptr[wOff] = wHead.ptr[flIdx];
    wHead.ptr[flIdx] = curW;
    if (CdclHeap__litVal(vBytes, first) == 2) {
        return cid;
    }
    const bool _ok2 = CdclHeap__enqueue(first, (cid + 1), vBytes, vData, st);
    (void)_ok2;
    return 4294967295ULL;
}

AL_INTERNAL uint32_t CdclBcp__propagate(al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 wHead, al_span_u32 wArena, al_span_u8 vBytes, al_span_u32 vData, al_span_u32 st) {
    for (size_t _p = 0; _p < 262144; ++_p) {
        const size_t head = ((size_t)(st.ptr[1]));
        if ((head >= ((size_t)(st.ptr[0]))) || (((head << 3) | 6) >= vData.count)) {
            return 4294967295ULL;
        }
        const uint32_t p = vData.ptr[((head << 3) | 6)];
        st.ptr[1] = ((uint32_t)((head + 1)));
        const uint32_t falseLit = (p ^ 1);
        const size_t flIdx = ((size_t)(falseLit));
        if (flIdx >= wHead.count) {
            continue;
        }
        uint32_t curW = wHead.ptr[flIdx];
        wHead.ptr[flIdx] = 0;
        for (size_t _w = 0; _w < 262144; ++_w) {
            if (curW == 0) {
                break;
            }
            const size_t wOff = (((size_t)((curW - 1))) << 2);
            if ((wOff | 2) >= wArena.count) {
                break;
            }
            const uint32_t nextW = wArena.ptr[wOff];
            const uint32_t confl = CdclBcp__inspectClauseWatch(curW, flIdx, falseLit, cLits, cMeta, wHead, wArena, vBytes, vData, st);
            curW = nextW;
            if (confl != 4294967295ULL) {
                CdclBcp__reattachWatches(curW, flIdx, wHead, wArena);
                st.ptr[1] = st.ptr[0];
                return confl;
            }
        }
    }
    return 4294967295ULL;
}

AL_INTERNAL void CdclBcp__backtrackTo(uint32_t targetLevel, al_span_u8 vBytes, al_span_u32 vData, al_span_u32 st) {
    if (st.ptr[2] <= targetLevel) {
        return;
    }
    const size_t limOff = ((((size_t)(targetLevel)) << 3) | 7);
    const size_t targetTrail = (((limOff < vData.count)) ? (((size_t)(vData.ptr[limOff]))) : (0));
    size_t tLen = ((size_t)(st.ptr[0]));
    for (size_t _u = 0; _u < 262144; ++_u) {
        if ((tLen <= targetTrail) || (tLen == 0)) {
            break;
        }
        tLen -= 1;
        if (((tLen << 3) | 6) < vData.count) {
            const uint32_t v = (vData.ptr[((tLen << 3) | 6)] >> 1);
            const size_t bOff = (((size_t)(v)) << 1);
            if (bOff < vBytes.count) {
                vBytes.ptr[bOff] = 0;
            }
            const size_t rOff = ((((size_t)(v)) << 3) | 1);
            if (rOff < vData.count) {
                vData.ptr[rOff] = 0;
            }
            CdclHeap__heapInsert(v, vData, st);
        }
    }
    st.ptr[0] = ((uint32_t)(tLen));
    st.ptr[1] = ((uint32_t)(tLen));
    st.ptr[2] = targetLevel;
}

AL_INTERNAL bool CdclAnalyze__isRedundantLit(uint32_t reasonCid, uint32_t skipVar, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 vData, uint32_t epoch) {
    const size_t cOff = (((size_t)(reasonCid)) << 2);
    if ((cOff | 1) >= cMeta.count) {
        return false;
    }
    const size_t base = ((size_t)(cMeta.ptr[cOff]));
    const size_t len = ((size_t)(cMeta.ptr[(cOff | 1)]));
    for (size_t k = 0; k < len; ++k) {
        if ((base + k) >= cLits.count) {
            break;
        }
        const uint32_t v = (cLits.ptr[(base + k)] >> 1);
        if (v == skipVar) {
            continue;
        }
        const size_t vOff = (((size_t)(v)) << 3);
        if ((((vOff | 2) < vData.count) && (vData.ptr[vOff] > 0)) && (vData.ptr[(vOff | 2)] != epoch)) {
            return false;
        }
    }
    return true;
}

AL_INTERNAL size_t CdclAnalyze__minimizeLearnt(size_t lCount0, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 vData, uint32_t epoch, al_span_u32 learnt) {
    if (lCount0 <= 2) {
        return lCount0;
    }
    size_t writeIdx = 1;
    for (size_t i = 1; i < lCount0; ++i) {
        const uint32_t lit = learnt.ptr[i];
        const uint32_t v = (lit >> 1);
        const size_t rOff = ((((size_t)(v)) << 3) | 1);
        const uint32_t r = (((rOff < vData.count)) ? (vData.ptr[rOff]) : (0));
        if ((r != 0) && CdclAnalyze__isRedundantLit((r - 1), v, cLits, cMeta, vData, epoch)) {
            continue;
        }
        learnt.ptr[writeIdx] = lit;
        writeIdx = (writeIdx + 1);
    }
    return writeIdx;
}

AL_INTERNAL uint32_t CdclAnalyze__computeLbd(al_span_u32 learnt, size_t lCount, al_span_u32 vData, al_span_u32 lbdMark, al_span_u32 st) {
    const uint32_t markEpoch = (st.ptr[9] + 1);
    st.ptr[9] = markEpoch;
    uint32_t lbd = 0;
    for (size_t i = 0; i < lCount; ++i) {
        const size_t vOff = (((size_t)((learnt.ptr[i] >> 1))) << 3);
        const size_t lv = (((vOff < vData.count)) ? (((size_t)(vData.ptr[vOff]))) : (0));
        if ((lv < lbdMark.count) && (lbdMark.ptr[lv] != markEpoch)) {
            lbdMark.ptr[lv] = markEpoch;
            lbd = (lbd + 1);
        }
    }
    return lbd;
}

AL_INTERNAL uint32_t CdclAnalyze__placeSecondWatch(size_t lCount, al_span_u32 vData, al_span_u32 learnt) {
    if (lCount < 2) {
        return 0;
    }
    size_t bestIdx = 1;
    const size_t v1Off = (((size_t)((learnt.ptr[1] >> 1))) << 3);
    uint32_t btLevel = (((v1Off < vData.count)) ? (vData.ptr[v1Off]) : (0));
    for (size_t i = 2; i < lCount; ++i) {
        const size_t viOff = (((size_t)((learnt.ptr[i] >> 1))) << 3);
        const uint32_t lv = (((viOff < vData.count)) ? (vData.ptr[viOff]) : (0));
        if (lv > btLevel) {
            btLevel = lv;
            bestIdx = i;
        }
    }
    if (bestIdx != 1) {
        const uint32_t tmp = learnt.ptr[1];
        learnt.ptr[1] = learnt.ptr[bestIdx];
        learnt.ptr[bestIdx] = tmp;
    }
    return btLevel;
}

AL_INTERNAL void CdclAnalyze__scanResolveClause(uint32_t cid, uint32_t skipVar, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 vData, al_span_u32 learnt, al_span_u32 st) {
    const size_t cOff = (((size_t)(cid)) << 2);
    if ((cOff | 1) >= cMeta.count) {
        return;
    }
    const size_t base = ((size_t)(cMeta.ptr[cOff]));
    const size_t len = ((size_t)(cMeta.ptr[(cOff | 1)]));
    const uint32_t epoch = st.ptr[7];
    const uint32_t curLvl = st.ptr[2];
    for (size_t k = 0; k < len; ++k) {
        if ((base + k) >= cLits.count) {
            break;
        }
        const uint32_t q = cLits.ptr[(base + k)];
        const uint32_t qv = (q >> 1);
        const size_t qOff = (((size_t)(qv)) << 3);
        if ((qv == skipVar) || ((qOff | 2) >= vData.count)) {
            continue;
        }
        const uint32_t ql = vData.ptr[qOff];
        if ((vData.ptr[(qOff | 2)] != epoch) && (ql > 0)) {
            vData.ptr[(qOff | 2)] = epoch;
            CdclHeap__bumpVar(qv, vData, st);
            if (ql >= curLvl) {
                st.ptr[14] = (st.ptr[14] + 1);
            } else {
                if (((size_t)(st.ptr[15])) < learnt.count) {
                    learnt.ptr[((size_t)(st.ptr[15]))] = q;
                    st.ptr[15] = (st.ptr[15] + 1);
                }
            }
        }
    }
}

AL_INTERNAL uint64_t CdclAnalyze__analyze1UIP(uint32_t conflictCid, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 vData, al_span_u32 learnt, al_span_u32 st) {
    const uint32_t epoch = (st.ptr[7] + 1);
    st.ptr[7] = epoch;
    st.ptr[14] = 0;
    st.ptr[15] = 1;
    uint32_t cid = conflictCid;
    uint32_t skipVar = 0;
    size_t tIdx = ((size_t)(st.ptr[0]));
    for (size_t _res = 0; _res < 262144; ++_res) {
        CdclAnalyze__scanResolveClause(cid, skipVar, cLits, cMeta, vData, learnt, st);
        uint32_t nextLit = 0;
        for (size_t _tw = 0; _tw < 262144; ++_tw) {
            if (tIdx == 0) {
                break;
            }
            tIdx -= 1;
            if (((tIdx << 3) | 6) < vData.count) {
                const uint32_t tl = vData.ptr[((tIdx << 3) | 6)];
                const size_t tOff = (((size_t)((tl >> 1))) << 3);
                if (((tOff | 2) < vData.count) && (vData.ptr[(tOff | 2)] == epoch)) {
                    nextLit = tl;
                    break;
                }
            }
        }
        const size_t nOff = (((size_t)((nextLit >> 1))) << 3);
        if ((nOff | 2) < vData.count) {
            vData.ptr[(nOff | 2)] = 0;
        }
        skipVar = (nextLit >> 1);
        if (st.ptr[14] <= 1) {
            learnt.ptr[0] = (nextLit ^ 1);
            break;
        }
        st.ptr[14] = (st.ptr[14] - 1);
        const uint32_t r = ((((nOff | 1) < vData.count)) ? (vData.ptr[(nOff | 1)]) : (0));
        if (r == 0) {
            learnt.ptr[0] = (nextLit ^ 1);
            break;
        }
        cid = (r - 1);
    }
    const size_t lCount = CdclAnalyze__minimizeLearnt(((size_t)(st.ptr[15])), cLits, cMeta, vData, epoch, learnt);
    const uint32_t btLevel = CdclAnalyze__placeSecondWatch(lCount, vData, learnt);
    const uint32_t oldInc = st.ptr[6];
    st.ptr[6] = ((oldInc + (oldInc >> 4)) + 1);
    return ((((uint64_t)(btLevel)) << 32) | ((uint64_t)(lCount)));
}

AL_INTERNAL uint32_t CdclAnalyze__addLearntClause(al_span_u32 learnt, size_t lCount, uint32_t lbd, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 wHead, al_span_u32 wArena, al_span_u32 st) {
    const size_t cid = ((size_t)(st.ptr[3]));
    const size_t cOff = (cid << 2);
    const size_t litPos = ((size_t)(st.ptr[8]));
    if (((cOff | 2) >= cMeta.count) || ((litPos + lCount) > cLits.count)) {
        return 4294967295ULL;
    }
    cMeta.ptr[cOff] = ((uint32_t)(litPos));
    cMeta.ptr[(cOff | 1)] = ((uint32_t)(lCount));
    cMeta.ptr[(cOff | 2)] = lbd;
    for (size_t i = 0; i < lCount; ++i) {
        cLits.ptr[(litPos + i)] = learnt.ptr[i];
    }
    st.ptr[3] = ((uint32_t)((cid + 1)));
    st.ptr[8] = ((uint32_t)((litPos + lCount)));
    if (lCount >= 2) {
        const uint32_t tagged = ((((uint32_t)(cid)) << 1) | (((lCount == 2)) ? (1) : (0)));
        CdclHeap__addWatch(learnt.ptr[0], tagged, learnt.ptr[1], wHead, wArena, st);
        CdclHeap__addWatch(learnt.ptr[1], tagged, learnt.ptr[0], wHead, wArena, st);
    }
    return ((uint32_t)(cid));
}

AL_INTERNAL uint32_t CdclAnalyze__reduceClausePass(size_t origClauses, size_t totalC, al_span_u32 cMeta) {
    uint32_t kept = 0;
    for (size_t cid = origClauses; cid < totalC; ++cid) {
        const size_t cOff = (cid << 2);
        if ((cOff | 2) >= cMeta.count) {
            break;
        }
        const uint32_t len = cMeta.ptr[(cOff | 1)];
        const uint32_t lbd = cMeta.ptr[(cOff | 2)];
        if (((len <= 2) || (lbd <= 2)) || ((lbd <= 4) && ((cid & 1) == 0))) {
            kept = (kept + 1);
        } else {
            cMeta.ptr[(cOff | 1)] = 0;
        }
    }
    return kept;
}

AL_INTERNAL uint64_t CdclAnalyze__compactLearntClauses(size_t origClauses, size_t totalC, al_span_u32 cLits, al_span_u32 cMeta) {
    size_t writeCid = origClauses;
    size_t writeLit = (((origClauses > 0)) ? ((((size_t)(cMeta.ptr[((origClauses - 1) << 2)])) + ((size_t)(cMeta.ptr[(((origClauses - 1) << 2) | 1)])))) : (0));
    for (size_t cid = origClauses; cid < totalC; ++cid) {
        const size_t cOff = (cid << 2);
        if ((cOff | 2) >= cMeta.count) {
            break;
        }
        const size_t len = ((size_t)(cMeta.ptr[(cOff | 1)]));
        if (len < 2) {
            continue;
        }
        const size_t base = ((size_t)(cMeta.ptr[cOff]));
        const uint32_t lbd = cMeta.ptr[(cOff | 2)];
        if (((base != writeLit) && ((base + len) <= cLits.count)) && ((writeLit + len) <= cLits.count)) {
            for (size_t k = 0; k < len; ++k) {
                cLits.ptr[(writeLit + k)] = cLits.ptr[(base + k)];
            }
        }
        const size_t wOff = (writeCid << 2);
        cMeta.ptr[wOff] = ((uint32_t)(writeLit));
        cMeta.ptr[(wOff | 1)] = ((uint32_t)(len));
        cMeta.ptr[(wOff | 2)] = lbd;
        writeLit = (writeLit + len);
        writeCid = (writeCid + 1);
    }
    return ((((uint64_t)(writeCid)) << 32) | ((uint64_t)(writeLit)));
}

AL_INTERNAL void CdclAnalyze__reduceDatabase(size_t origClauses, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 wHead, al_span_u32 wArena, al_span_u32 st) {
    const size_t totalC = ((size_t)(st.ptr[3]));
    const uint32_t _kept = CdclAnalyze__reduceClausePass(origClauses, totalC, cMeta);
    (void)_kept;
    const uint64_t packed = CdclAnalyze__compactLearntClauses(origClauses, totalC, cLits, cMeta);
    const size_t writeCid = ((size_t)((packed >> 32)));
    st.ptr[3] = ((uint32_t)(writeCid));
    st.ptr[8] = ((uint32_t)((packed & 4294967295ULL)));
    const size_t litSlots = ((size_t)(st.ptr[12]));
    for (size_t li = 0; li < litSlots; ++li) {
        if (li < wHead.count) {
            wHead.ptr[li] = 0;
        }
    }
    st.ptr[4] = 0;
    for (size_t cid = 0; cid < writeCid; ++cid) {
        const size_t cOff = (cid << 2);
        if ((cOff | 1) >= cMeta.count) {
            break;
        }
        const size_t len = ((size_t)(cMeta.ptr[(cOff | 1)]));
        const size_t base = ((size_t)(cMeta.ptr[cOff]));
        if ((len < 2) || ((base + 1) >= cLits.count)) {
            continue;
        }
        const uint32_t tagged = ((((uint32_t)(cid)) << 1) | (((len == 2)) ? (1) : (0)));
        CdclHeap__addWatch(cLits.ptr[base], tagged, cLits.ptr[(base + 1)], wHead, wArena, st);
        CdclHeap__addWatch(cLits.ptr[(base + 1)], tagged, cLits.ptr[base], wHead, wArena, st);
    }
    st.ptr[10] = ((uint32_t)((writeCid - origClauses)));
}

AL_INTERNAL size_t RupChecker__litVar(uint32_t lit) {
    return ((size_t)((lit >> 1)));
}

AL_INTERNAL uint8_t RupChecker__litVal(al_span_u8 vals, uint32_t lit) {
    const size_t v = RupChecker__litVar(lit);
    if ((v == 0) || (v >= vals.count)) {
        return 0;
    }
    const uint8_t s = vals.ptr[v];
    if (s == 0) {
        return 0;
    }
    const bool neg = ((lit & 1) != 0);
    if (neg) {
        if (s == 2) {
            return 1;
        } else {
            return 2;
        }
    } else {
        return s;
    }
}

AL_INTERNAL uint32_t RupChecker__assignLit(al_span_u8 vals, al_span_u32 trail, al_span_usize st, uint32_t lit) {
    const size_t numVars = st.ptr[2];
    const size_t v = RupChecker__litVar(lit);
    if ((((lit < 2) || (v == 0)) || (v > numVars)) || (v >= vals.count)) {
        return 3;
    }
    const uint8_t want = ((((lit & 1) == 0)) ? (1) : (2));
    const uint8_t cur = vals.ptr[v];
    if (cur == 0) {
        vals.ptr[v] = want;
        const size_t tl = st.ptr[3];
        if (tl < trail.count) {
            trail.ptr[tl] = ((uint32_t)(v));
            st.ptr[3] = (tl + 1);
        }
        return 1;
    }
    if (cur == want) {
        return 0;
    } else {
        return 2;
    }
}

AL_INTERNAL void RupChecker__unwindTrail(al_span_u8 vals, al_span_u32 trail, al_span_usize st, size_t mark) {
    size_t tl = st.ptr[3];
    for (size_t _u = 0; _u < 65536; ++_u) {
        if (tl <= mark) {
            break;
        }
        tl = (tl - 1);
        if (tl < trail.count) {
            const size_t v = ((size_t)(trail.ptr[tl]));
            if (v < vals.count) {
                vals.ptr[v] = 0;
            }
        }
    }
    st.ptr[3] = mark;
}

AL_INTERNAL bool RupChecker__validateClauseLits(al_span_u32 buf, size_t from, size_t to, size_t numVars) {
    if ((to > buf.count) || (from > to)) {
        return false;
    }
    for (size_t k = from; k < to; ++k) {
        const uint32_t lit = buf.ptr[k];
        const size_t v = RupChecker__litVar(lit);
        if (((lit < 2) || (v == 0)) || (v > numVars)) {
            return false;
        }
    }
    return true;
}

AL_INTERNAL uint32_t RupChecker__evalIndexedClause(al_span_u32 db, size_t start, size_t end, al_span_u8 vals, al_span_u32 trail, al_span_usize st) {
    uint32_t unassigned = 0;
    uint32_t unitLit = 0;
    for (size_t p = start; p < end; ++p) {
        if (p >= db.count) {
            return 3;
        }
        const uint32_t lit = db.ptr[p];
        const uint8_t lv = RupChecker__litVal(vals, lit);
        if (lv == 1) {
            return 0;
        }
        if (lv == 0) {
            unassigned = (unassigned + 1);
            if (unassigned >= 2) {
                return 0;
            }
            unitLit = lit;
        }
    }
    if (unassigned == 0) {
        return 2;
    } else {
        return RupChecker__assignLit(vals, trail, st, unitLit);
    }
}

AL_INTERNAL bool RupChecker__watchSkipsClause(al_span_u32 db, al_span_u32 meta, al_span_u8 vals, size_t ci) {
    const size_t base = (ci * 4);
    const size_t s = ((size_t)(meta.ptr[base]));
    const size_t e = ((size_t)(meta.ptr[(base + 1)]));
    const size_t p0 = ((size_t)(meta.ptr[(base + 2)]));
    const uint8_t v0 = (((p0 < db.count)) ? (RupChecker__litVal(vals, db.ptr[p0])) : (2));
    if (v0 == 1) {
        return true;
    }
    if ((e - s) >= 2) {
        const size_t p1 = ((size_t)(meta.ptr[(base + 3)]));
        const uint8_t v1 = (((p1 < db.count)) ? (RupChecker__litVal(vals, db.ptr[p1])) : (2));
        return ((v1 == 1) || (((v0 == 0) && (v1 == 0)) && (p0 != p1)));
    }
    return false;
}

AL_INTERNAL uint32_t RupChecker__propagateIndexed(al_span_u32 db, al_span_u32 meta, al_span_u8 vals, al_span_u32 trail, al_span_usize st) {
    const size_t numClauses = st.ptr[1];
    for (size_t _fix = 0; _fix < 4096; ++_fix) {
        bool changed = false;
        for (size_t ci = 0; ci < numClauses; ++ci) {
            const size_t base = (ci * 4);
            const size_t s = ((size_t)(meta.ptr[base]));
            const size_t e = ((size_t)(meta.ptr[(base + 1)]));
            if (s >= e) {
                return 2;
            }
            if (RupChecker__watchSkipsClause(db, meta, vals, ci)) {
                continue;
            }
            const uint32_t r = RupChecker__evalIndexedClause(db, s, e, vals, trail, st);
            if ((r == 2) || (r == 3)) {
                return r;
            }
            if (r == 1) {
                changed = true;
            }
        }
        if ((!(changed))) {
            return 0;
        }
    }
    return 0;
}

AL_INTERNAL bool RupChecker__appendIndexedClause(al_span_u32 src, size_t from, size_t to, al_span_u32 db, al_span_u32 meta, al_span_usize st) {
    const size_t len = (to - from);
    const size_t dPos = st.ptr[0];
    const size_t ci = st.ptr[1];
    const size_t base = (ci * 4);
    if (((base + 4) > meta.count) || (((dPos + len) + 1) > db.count)) {
        return false;
    }
    for (size_t k = from; k < to; ++k) {
        db.ptr[(dPos + (k - from))] = src.ptr[k];
    }
    db.ptr[(dPos + len)] = 0;
    meta.ptr[base] = ((uint32_t)(dPos));
    meta.ptr[(base + 1)] = ((uint32_t)((dPos + len)));
    meta.ptr[(base + 2)] = ((uint32_t)(dPos));
    meta.ptr[(base + 3)] = ((uint32_t)((((len >= 2)) ? ((dPos + 1)) : (dPos))));
    st.ptr[0] = ((dPos + len) + 1);
    st.ptr[1] = (ci + 1);
    return true;
}

AL_INTERNAL size_t RupChecker__scanClauseEnd(al_span_u32 buf, size_t from, size_t limit) {
    size_t pos = from;
    for (size_t _l = 0; _l < 4096; ++_l) {
        if ((pos >= limit) || (pos >= buf.count)) {
            return 4294967295ULL;
        }
        const uint32_t lit = buf.ptr[pos];
        pos = (pos + 1);
        if (lit == 0) {
            return pos;
        }
    }
    return 4294967295ULL;
}

AL_INTERNAL bool RupChecker__loadOriginalCnf(al_span_u32 cnf, size_t cnfLen, al_span_u32 db, al_span_u32 meta, al_span_usize st) {
    if (cnfLen > cnf.count) {
        return false;
    }
    const size_t numVars = st.ptr[2];
    size_t pos = 0;
    for (size_t _cl = 0; _cl < 524288; ++_cl) {
        if (pos >= cnfLen) {
            return true;
        }
        const size_t nextP = RupChecker__scanClauseEnd(cnf, pos, cnfLen);
        if (nextP == 4294967295ULL) {
            return false;
        }
        const size_t end = (nextP - 1);
        if ((!(RupChecker__validateClauseLits(cnf, pos, end, numVars)))) {
            return false;
        }
        if ((!(RupChecker__appendIndexedClause(cnf, pos, end, db, meta, st)))) {
            return false;
        }
        pos = nextP;
    }
    return (pos >= cnfLen);
}

AL_INTERNAL uint32_t RupChecker__checkRupStep(al_span_u32 db, al_span_u32 meta, al_span_u32 rup, size_t start, size_t end, al_span_u8 vals, al_span_u32 trail, al_span_usize st) {
    if ((!(RupChecker__validateClauseLits(rup, start, end, st.ptr[2])))) {
        return 0;
    }
    const size_t mark = st.ptr[3];
    bool tautology = false;
    for (size_t k = start; k < end; ++k) {
        const uint32_t ar = RupChecker__assignLit(vals, trail, st, (rup.ptr[k] ^ 1));
        if (ar == 3) {
            RupChecker__unwindTrail(vals, trail, st, mark);
            return 0;
        }
        if (ar == 2) {
            tautology = true;
        }
    }
    if (tautology) {
        RupChecker__unwindTrail(vals, trail, st, mark);
        return 2;
    }
    const uint32_t pr = RupChecker__propagateIndexed(db, meta, vals, trail, st);
    RupChecker__unwindTrail(vals, trail, st, mark);
    if (pr == 2) {
        return 1;
    } else {
        return 0;
    }
}

AL_INTERNAL bool RupChecker__runProofLoop(al_span_u32 rup, size_t rupLen, al_span_u32 db, al_span_u32 meta, al_span_u8 vals, al_span_u32 trail, al_span_usize st) {
    size_t pos = 0;
    for (size_t _step = 0; _step < 524288; ++_step) {
        if (pos >= rupLen) {
            return false;
        }
        const size_t nextP = RupChecker__scanClauseEnd(rup, pos, rupLen);
        if (nextP == 4294967295ULL) {
            return false;
        }
        const size_t end = (nextP - 1);
        const uint32_t ok = RupChecker__checkRupStep(db, meta, rup, pos, end, vals, trail, st);
        if (ok == 0) {
            return false;
        }
        if (end == pos) {
            return true;
        }
        if ((ok == 1) && (!(RupChecker__appendIndexedClause(rup, pos, end, db, meta, st)))) {
            return false;
        }
        pos = nextP;
    }
    return false;
}

AL_INTERNAL bool RupChecker__verifyUnsat(al_span_u32 cnf, size_t cnfLen, al_span_u32 rup, size_t rupLen, size_t numVars) {
    if ((((numVars == 0) || (numVars > 262140)) || (rupLen > rup.count)) || (cnfLen > cnf.count)) {
        return false;
    }
    const size_t totalWords = ((cnfLen + rupLen) + 32);
    const size_t maxClauses = ((totalWords / 2) + 64);
    al_span_u32 db = al_heap_alloc_u32((size_t)(totalWords));
    al_span_u32 meta = al_heap_alloc_u32((size_t)((maxClauses * 4)));
    al_span_u8 vals = al_heap_alloc_u8((size_t)((numVars + 2)));
    al_span_u32 trail = al_heap_alloc_u32((size_t)((numVars + 2)));
    size_t __al_stack_st[4] = { 0 };
    al_span_usize st = { .ptr = __al_stack_st, .count = 4u };
    st.ptr[0] = 0;
    st.ptr[1] = 0;
    st.ptr[2] = numVars;
    st.ptr[3] = 0;
    if ((!(RupChecker__loadOriginalCnf(cnf, cnfLen, db, meta, st)))) {
        { const bool __al_ret = false;
            free((db).ptr);
            free((meta).ptr);
            free((vals).ptr);
            free((trail).ptr);
            return __al_ret; }
    }
    { const bool __al_ret = RupChecker__runProofLoop(rup, rupLen, db, meta, vals, trail, st);
        free((db).ptr);
        free((meta).ptr);
        free((vals).ptr);
        free((trail).ptr);
        return __al_ret; }
}

AL_INTERNAL uint32_t CdclEngine__luby(uint32_t idx) {
    return CdclHeap__luby(idx);
}

AL_INTERNAL uint32_t CdclEngine__loadCnf(al_span_u32 cnf, size_t cnfLen, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 wHead, al_span_u32 wArena, al_span_u8 vBytes, al_span_u32 vData, al_span_u32 st) {
    size_t pos = 0;
    for (size_t _cl = 0; _cl < 1048576; ++_cl) {
        if (pos >= cnfLen) {
            break;
        }
        size_t len = 0;
        const size_t startPos = ((size_t)(st.ptr[8]));
        for (size_t _l = 0; _l < 4096; ++_l) {
            if (pos >= cnfLen) {
                break;
            }
            const uint32_t lit = cnf.ptr[pos];
            pos = (pos + 1);
            if (lit == 0) {
                break;
            }
            if ((startPos + len) < cLits.count) {
                cLits.ptr[(startPos + len)] = lit;
                len = (len + 1);
            }
        }
        if (len == 0) {
            return 0;
        }
        if (len == 1) {
            if ((!(CdclHeap__enqueue(cLits.ptr[startPos], 0, vBytes, vData, st)))) {
                return 0;
            }
        } else {
            const size_t cid = ((size_t)(st.ptr[3]));
            const size_t cOff = (cid << 2);
            if ((cOff | 1) >= cMeta.count) {
                return 2;
            }
            cMeta.ptr[cOff] = ((uint32_t)(startPos));
            cMeta.ptr[(cOff | 1)] = ((uint32_t)(len));
            st.ptr[3] = ((uint32_t)((cid + 1)));
            st.ptr[8] = ((uint32_t)((startPos + len)));
            const uint32_t tagged = ((((uint32_t)(cid)) << 1) | (((len == 2)) ? (1) : (0)));
            CdclHeap__addWatch(cLits.ptr[startPos], tagged, cLits.ptr[(startPos + 1)], wHead, wArena, st);
            CdclHeap__addWatch(cLits.ptr[(startPos + 1)], tagged, cLits.ptr[startPos], wHead, wArena, st);
        }
    }
    return 1;
}

AL_INTERNAL uint32_t CdclEngine__applyLearntClause(size_t origClauses, size_t lCount, uint32_t lbd, al_span_u32 learnt, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 wHead, al_span_u32 wArena, al_span_u8 vBytes, al_span_u32 vData, al_span_u32 outRup, al_span_u32 st) {
    if (lCount == 1) {
        if ((!(CdclHeap__enqueue(learnt.ptr[0], 0, vBytes, vData, st)))) {
            CdclHeap__appendRup(learnt, 0, outRup, st);
            return 0;
        }
        return 3;
    }
    const uint32_t newCid = CdclAnalyze__addLearntClause(learnt, lCount, lbd, cLits, cMeta, wHead, wArena, st);
    if (newCid == 4294967295ULL) {
        CdclBcp__backtrackTo(0, vBytes, vData, st);
        CdclAnalyze__reduceDatabase(origClauses, cLits, cMeta, wHead, wArena, st);
        const uint32_t retryCid = CdclAnalyze__addLearntClause(learnt, lCount, lbd, cLits, cMeta, wHead, wArena, st);
        if (retryCid == 4294967295ULL) {
            return 2;
        }
        st.ptr[10] = (st.ptr[10] + 1);
        return 3;
    }
    st.ptr[10] = (st.ptr[10] + 1);
    const bool _ok = CdclHeap__enqueue(learnt.ptr[0], (newCid + 1), vBytes, vData, st);
    (void)_ok;
    return 3;
}

AL_INTERNAL uint32_t CdclEngine__decideNext(al_span_u8 vBytes, al_span_u32 vData, al_span_u32 st) {
    const uint32_t nextV = CdclHeap__pickDecisionVar(vBytes, vData, st);
    if (nextV == 0) {
        return 1;
    }
    const size_t curLvl = ((size_t)(st.ptr[2]));
    if (((curLvl << 3) | 7) >= vData.count) {
        return 2;
    }
    vData.ptr[((curLvl << 3) | 7)] = st.ptr[0];
    st.ptr[2] = ((uint32_t)((curLvl + 1)));
    const uint32_t negBit = (((vBytes.ptr[((((size_t)(nextV)) << 1) | 1)] == 1)) ? (0) : (1));
    const bool _ok = CdclHeap__enqueue(((nextV << 1) | negBit), 0, vBytes, vData, st);
    (void)_ok;
    return 3;
}

AL_INTERNAL uint32_t CdclEngine__runSearchLoop(size_t origClauses, uint32_t maxConflicts, al_span_u32 cLits, al_span_u32 cMeta, al_span_u32 wHead, al_span_u32 wArena, al_span_u8 vBytes, al_span_u32 vData, al_span_u32 learnt, al_span_u32 lbdMark, al_span_u32 outRup, al_span_u32 st) {
    uint32_t conflicts = 0;
    uint32_t restartCount = 1;
    uint32_t nextRestart = (CdclHeap__luby(1) * 100);
    uint32_t learntLimit = 1500;
    const size_t loopCap = ((((size_t)(maxConflicts)) * 16) + 4096);
    for (size_t _iter = 0; _iter < loopCap; ++_iter) {
        const uint32_t confl = CdclBcp__propagate(cLits, cMeta, wHead, wArena, vBytes, vData, st);
        if (confl == 4294967295ULL) {
            const uint32_t d = CdclEngine__decideNext(vBytes, vData, st);
            if (d != 3) {
                return d;
            }
            continue;
        }
        if (st.ptr[2] == 0) {
            CdclHeap__appendRup(learnt, 0, outRup, st);
            return 0;
        }
        conflicts = (conflicts + 1);
        if (conflicts >= maxConflicts) {
            return 2;
        }
        const uint64_t packed = CdclAnalyze__analyze1UIP(confl, cLits, cMeta, vData, learnt, st);
        const uint32_t btLevel = ((uint32_t)((packed >> 32)));
        const size_t lCount = ((size_t)((packed & 4294967295ULL)));
        const uint32_t lbd = CdclAnalyze__computeLbd(learnt, lCount, vData, lbdMark, st);
        CdclHeap__appendRup(learnt, lCount, outRup, st);
        CdclBcp__backtrackTo(btLevel, vBytes, vData, st);
        const uint32_t applied = CdclEngine__applyLearntClause(origClauses, lCount, lbd, learnt, cLits, cMeta, wHead, wArena, vBytes, vData, outRup, st);
        if (applied != 3) {
            return applied;
        }
        if (conflicts >= nextRestart) {
            restartCount = (restartCount + 1);
            nextRestart = (conflicts + (CdclHeap__luby(restartCount) * 100));
            CdclBcp__backtrackTo(0, vBytes, vData, st);
            if (st.ptr[10] >= learntLimit) {
                CdclAnalyze__reduceDatabase(origClauses, cLits, cMeta, wHead, wArena, st);
                learntLimit = ((learntLimit + (learntLimit >> 2)) + 250);
            }
        }
    }
    return 2;
}

AL_INTERNAL size_t CdclEngine__clampArenaSize(size_t need) {
    if (need < 4096) {
        return 4096;
    } else {
        if (need > 4194304) {
            return 4194304;
        } else {
            return need;
        }
    }
}

AL_INTERNAL uint32_t CdclEngine__solveWithRup(al_span_u32 cnf, size_t cnfLen, size_t numVars, uint32_t maxConflicts, al_span_u8 outValues, al_span_u32 outRup, al_span_usize outRupLen) {
    if (((numVars == 0) || (numVars > 262140)) || ((numVars + 1) > outValues.count)) {
        return 2;
    }
    const size_t litSlots = ((numVars + 2) * 2);
    const size_t litsCap = CdclEngine__clampArenaSize(((cnfLen * 8) + 8192));
    const size_t metaCap = litsCap;
    const size_t watchCap = (litsCap * 2);
    al_span_u32 cLits = al_heap_alloc_u32((size_t)(litsCap));
    al_span_u32 cMeta = al_heap_alloc_u32((size_t)(metaCap));
    al_span_u32 wHead = al_heap_alloc_u32((size_t)(litSlots));
    al_span_u32 wArena = al_heap_alloc_u32((size_t)(watchCap));
    al_span_u8 vBytes = al_heap_alloc_u8((size_t)(((numVars + 2) << 1)));
    al_span_u32 vData = al_heap_alloc_u32((size_t)(((numVars + 2) << 3)));
    al_span_u32 learnt = al_heap_alloc_u32((size_t)((numVars + 2)));
    al_span_u32 lbdMark = al_heap_alloc_u32((size_t)((numVars + 2)));
    uint32_t __al_stack_st[16] = { 0 };
    al_span_u32 st = { .ptr = __al_stack_st, .count = 16u };
    st.ptr[0] = 0;
    st.ptr[1] = 0;
    st.ptr[2] = 0;
    st.ptr[3] = 0;
    st.ptr[4] = 0;
    st.ptr[5] = 0;
    st.ptr[6] = 16;
    st.ptr[7] = 1;
    st.ptr[8] = 0;
    st.ptr[9] = 1;
    st.ptr[10] = 0;
    st.ptr[11] = ((uint32_t)(numVars));
    st.ptr[12] = ((uint32_t)(litSlots));
    st.ptr[13] = 0;
    st.ptr[14] = 0;
    st.ptr[15] = 0;
    for (size_t i = 0; i < (numVars + 1); ++i) {
        vBytes.ptr[(i << 1)] = 0;
        vBytes.ptr[((i << 1) | 1)] = 2;
        vData.ptr[((i << 3) | 3)] = 16;
    }
    for (size_t v = 1; v < (numVars + 1); ++v) {
        CdclHeap__heapInsert(((uint32_t)(v)), vData, st);
    }
    const uint32_t loaded = CdclEngine__loadCnf(cnf, cnfLen, cLits, cMeta, wHead, wArena, vBytes, vData, st);
    if (loaded != 1) {
        if (loaded == 0) {
            CdclHeap__appendRup(learnt, 0, outRup, st);
        }
        if (outRupLen.count > 0) {
            outRupLen.ptr[0] = ((size_t)(st.ptr[13]));
        }
        { const uint32_t __al_ret = loaded;
            free((cLits).ptr);
            free((cMeta).ptr);
            free((wHead).ptr);
            free((wArena).ptr);
            free((vBytes).ptr);
            free((vData).ptr);
            free((learnt).ptr);
            free((lbdMark).ptr);
            return __al_ret; }
    }
    const uint32_t res = CdclEngine__runSearchLoop(((size_t)(st.ptr[3])), maxConflicts, cLits, cMeta, wHead, wArena, vBytes, vData, learnt, lbdMark, outRup, st);
    if (res == 1) {
        for (size_t v = 1; v < (numVars + 1); ++v) {
            outValues.ptr[v] = vBytes.ptr[(v << 1)];
        }
    }
    if (outRupLen.count > 0) {
        outRupLen.ptr[0] = ((size_t)(st.ptr[13]));
    }
    { const uint32_t __al_ret = res;
        free((cLits).ptr);
        free((cMeta).ptr);
        free((wHead).ptr);
        free((wArena).ptr);
        free((vBytes).ptr);
        free((vData).ptr);
        free((learnt).ptr);
        free((lbdMark).ptr);
        return __al_ret; }
}

AL_INTERNAL uint32_t CdclEngine__solve(al_span_u32 cnf, size_t cnfLen, size_t numVars, uint32_t maxConflicts, al_span_u8 outValues) {
    uint32_t __al_stack_noRup[2] = { 0 };
    al_span_u32 noRup = { .ptr = __al_stack_noRup, .count = 2u };
    size_t __al_stack_noLen[2] = { 0 };
    al_span_usize noLen = { .ptr = __al_stack_noLen, .count = 2u };
    return CdclEngine__solveWithRup(cnf, cnfLen, numVars, maxConflicts, outValues, noRup, noLen);
}

AL_INTERNAL bool SmtLexer__sliceEq(al_span_u8 src, size_t off, size_t len, al_span_u8 bytes) {
    if ((len != bytes.count) || ((off + len) > src.count)) {
        return false;
    }
    for (size_t i = 0; i < len; ++i) {
        if (src.ptr[(off + i)] != bytes.ptr[i]) {
            return false;
        }
    }
    return true;
}

AL_INTERNAL bool SmtLexer__isSpace(uint8_t b) {
    return ((((b == 32) || (b == 9)) || (b == 10)) || (b == 13));
}

AL_INTERNAL bool SmtLexer__isAtomChar(uint8_t b) {
    return ((((!(SmtLexer__isSpace(b))) && (b != 40)) && (b != 41)) && (b != 59));
}

AL_INTERNAL void SmtLexer__skipWs(al_span_u8 src, size_t srcLen, al_span_usize p) {
    size_t pos = p.ptr[0];
    for (size_t _w = 0; _w < 1048576; ++_w) {
        if ((pos >= srcLen) || (pos >= src.count)) {
            break;
        }
        const uint8_t b = src.ptr[pos];
        if (SmtLexer__isSpace(b)) {
            pos = (pos + 1);
        } else {
            if (b == 59) {
                for (size_t _c = 0; _c < 65536; ++_c) {
                    if ((pos >= srcLen) || (pos >= src.count)) {
                        break;
                    }
                    const uint8_t cb = src.ptr[pos];
                    pos = (pos + 1);
                    if (cb == 10) {
                        break;
                    }
                }
            } else {
                break;
            }
        }
    }
    p.ptr[0] = pos;
}

AL_INTERNAL size_t SmtLexer__scanQuotedAtom(al_span_u8 src, size_t srcLen, size_t pos) {
    size_t cur = (pos + 1);
    for (size_t _q = 0; _q < 4096; ++_q) {
        if ((cur >= srcLen) || (cur >= src.count)) {
            break;
        }
        if (src.ptr[cur] == 124) {
            return (cur + 1);
        }
        cur = (cur + 1);
    }
    return cur;
}

AL_INTERNAL size_t SmtLexer__scanPlainAtom(al_span_u8 src, size_t srcLen, size_t pos) {
    size_t cur = pos;
    for (size_t _a = 0; _a < 4096; ++_a) {
        if (((cur >= srcLen) || (cur >= src.count)) || (!(SmtLexer__isAtomChar(src.ptr[cur])))) {
            break;
        }
        cur = (cur + 1);
    }
    return cur;
}

AL_INTERNAL uint32_t SmtLexer__nextTok(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_usize tok) {
    SmtLexer__skipWs(src, srcLen, p);
    const size_t pos = p.ptr[0];
    if ((pos >= srcLen) || (pos >= src.count)) {
        tok.ptr[0] = pos;
        tok.ptr[1] = 0;
        return 0;
    }
    const uint8_t b = src.ptr[pos];
    if ((b == 40) || (b == 41)) {
        tok.ptr[0] = pos;
        tok.ptr[1] = 1;
        p.ptr[0] = (pos + 1);
        return (((b == 40)) ? (1) : (2));
    }
    const size_t end = (((b == 124)) ? (SmtLexer__scanQuotedAtom(src, srcLen, pos)) : (SmtLexer__scanPlainAtom(src, srcLen, pos)));
    tok.ptr[0] = pos;
    tok.ptr[1] = (end - pos);
    p.ptr[0] = end;
    return 3;
}

AL_INTERNAL uint32_t SmtLexer__peekKind(al_span_u8 src, size_t srcLen, al_span_usize p) {
    size_t __al_stack_tmpP[1] = { 0 };
    al_span_usize tmpP = { .ptr = __al_stack_tmpP, .count = 1u };
    tmpP.ptr[0] = p.ptr[0];
    size_t __al_stack_tmpT[2] = { 0 };
    al_span_usize tmpT = { .ptr = __al_stack_tmpT, .count = 2u };
    tmpT.ptr[0] = 0;
    tmpT.ptr[1] = 0;
    return SmtLexer__nextTok(src, srcLen, tmpP, tmpT);
}

AL_INTERNAL bool SmtLexer__skipSexpr(al_span_u8 src, size_t srcLen, al_span_usize p) {
    size_t __al_stack_tok[2] = { 0 };
    al_span_usize tok = { .ptr = __al_stack_tok, .count = 2u };
    tok.ptr[0] = 0;
    tok.ptr[1] = 0;
    const uint32_t k = SmtLexer__nextTok(src, srcLen, p, tok);
    if ((k == 0) || (k == 2)) {
        return false;
    }
    if (k == 3) {
        return true;
    }
    uint32_t depth = 1;
    for (size_t _s = 0; _s < 1048576; ++_s) {
        const uint32_t nk = SmtLexer__nextTok(src, srcLen, p, tok);
        if (nk == 0) {
            return false;
        }
        if (nk == 1) {
            depth = (depth + 1);
        } else {
            if (nk == 2) {
                depth = (depth - 1);
                if (depth == 0) {
                    return true;
                }
            }
        }
    }
    return false;
}

AL_INTERNAL uint64_t SmtLexer__parseDecU64(al_span_u8 src, size_t off, size_t len) {
    uint64_t v = 0;
    for (size_t i = 0; i < len; ++i) {
        if ((off + i) >= src.count) {
            break;
        }
        const uint8_t b = src.ptr[(off + i)];
        if ((b >= 48) && (b <= 57)) {
            v = ((v * 10) + ((uint64_t)((b - 48))));
        }
    }
    return v;
}

AL_INTERNAL uint64_t SmtLexer__hexNibble(uint8_t b) {
    if ((b >= 48) && (b <= 57)) {
        return ((uint64_t)((b - 48)));
    }
    if ((b >= 97) && (b <= 102)) {
        return ((uint64_t)((b - 87)));
    }
    if ((b >= 65) && (b <= 70)) {
        return ((uint64_t)((b - 55)));
    }
    return 0;
}

AL_INTERNAL uint64_t SmtLexer__parseHexU64(al_span_u8 src, size_t off, size_t len) {
    uint64_t v = 0;
    for (size_t i = 0; i < len; ++i) {
        if ((off + i) >= src.count) {
            break;
        }
        v = ((v << 4) | SmtLexer__hexNibble(src.ptr[(off + i)]));
    }
    return v;
}

AL_INTERNAL uint64_t SmtLexer__parseBinU64(al_span_u8 src, size_t off, size_t len) {
    uint64_t v = 0;
    for (size_t i = 0; i < len; ++i) {
        if ((off + i) >= src.count) {
            break;
        }
        v = ((v << 1) | (((src.ptr[(off + i)] == 49)) ? (1) : (0)));
    }
    return v;
}

AL_INTERNAL uint32_t SmtLexer__parseSort(al_span_u8 src, size_t srcLen, al_span_usize p) {
    size_t __al_stack_tok[2] = { 0 };
    al_span_usize tok = { .ptr = __al_stack_tok, .count = 2u };
    tok.ptr[0] = 0;
    tok.ptr[1] = 0;
    const uint32_t k = SmtLexer__nextTok(src, srcLen, p, tok);
    if (k == 3) {
        if (SmtLexer__sliceEq(src, tok.ptr[0], tok.ptr[1], (al_span_u8){ .ptr = (uint8_t *)"Bool", .count = 4u })) {
            return 0;
        }
        return 4294967295ULL;
    }
    if (k != 1) {
        return 4294967295ULL;
    }
    const uint32_t hk = SmtLexer__nextTok(src, srcLen, p, tok);
    if (hk != 3) {
        return 4294967295ULL;
    }
    if (SmtLexer__sliceEq(src, tok.ptr[0], tok.ptr[1], (al_span_u8){ .ptr = (uint8_t *)"_", .count = 1u })) {
        const uint32_t _bv = SmtLexer__nextTok(src, srcLen, p, tok);
        (void)_bv;
        const uint32_t _wk = SmtLexer__nextTok(src, srcLen, p, tok);
        (void)_wk;
        const uint32_t w = ((uint32_t)(SmtLexer__parseDecU64(src, tok.ptr[0], tok.ptr[1])));
        const uint32_t _rp = SmtLexer__nextTok(src, srcLen, p, tok);
        (void)_rp;
        return w;
    }
    if (SmtLexer__sliceEq(src, tok.ptr[0], tok.ptr[1], (al_span_u8){ .ptr = (uint8_t *)"Array", .count = 5u })) {
        const uint32_t idxSort = SmtLexer__parseSort(src, srcLen, p);
        const uint32_t elemSort = SmtLexer__parseSort(src, srcLen, p);
        const uint32_t _rp = SmtLexer__nextTok(src, srcLen, p, tok);
        (void)_rp;
        if ((idxSort == 4294967295ULL) || (elemSort == 4294967295ULL)) {
            return 4294967295ULL;
        }
        return ((65536 | ((idxSort & 255) << 8)) | (elemSort & 255));
    }
    return 4294967295ULL;
}

AL_INTERNAL uint32_t SmtLexer__opCodeBool(al_span_u8 src, size_t off, size_t len) {
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"not", .count = 3u })) {
        return 4;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"and", .count = 3u })) {
        return 5;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"or", .count = 2u })) {
        return 6;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"xor", .count = 3u })) {
        return 7;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"=>", .count = 2u })) {
        return 8;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"=", .count = 1u })) {
        return 9;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"distinct", .count = 8u })) {
        return 10;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"ite", .count = 3u })) {
        return 11;
    }
    return 0;
}

AL_INTERNAL uint32_t SmtLexer__opCodeBvBit(al_span_u8 src, size_t off, size_t len) {
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvnot", .count = 5u })) {
        return 12;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvneg", .count = 5u })) {
        return 13;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvand", .count = 5u })) {
        return 14;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvor", .count = 4u })) {
        return 15;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvxor", .count = 5u })) {
        return 16;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvshl", .count = 5u })) {
        return 24;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvlshr", .count = 6u })) {
        return 25;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvashr", .count = 6u })) {
        return 26;
    }
    return 0;
}

AL_INTERNAL uint32_t SmtLexer__opCodeBvArith(al_span_u8 src, size_t off, size_t len) {
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvadd", .count = 5u })) {
        return 17;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvsub", .count = 5u })) {
        return 18;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvmul", .count = 5u })) {
        return 19;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvudiv", .count = 6u })) {
        return 20;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvurem", .count = 6u })) {
        return 21;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvsdiv", .count = 6u })) {
        return 22;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvsrem", .count = 6u })) {
        return 23;
    }
    return 0;
}

AL_INTERNAL uint32_t SmtLexer__opCodeBvCmp(al_span_u8 src, size_t off, size_t len) {
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvult", .count = 5u })) {
        return 27;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvule", .count = 5u })) {
        return 28;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvugt", .count = 5u })) {
        return 29;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvuge", .count = 5u })) {
        return 30;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvslt", .count = 5u })) {
        return 31;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvsle", .count = 5u })) {
        return 32;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvsgt", .count = 5u })) {
        return 33;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"bvsge", .count = 5u })) {
        return 34;
    }
    return 0;
}

AL_INTERNAL uint32_t SmtLexer__opCodeArr(al_span_u8 src, size_t off, size_t len) {
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"concat", .count = 6u })) {
        return 35;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"select", .count = 6u })) {
        return 39;
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"store", .count = 5u })) {
        return 40;
    }
    return 0;
}

AL_INTERNAL uint32_t SmtLexer__matchOpCode(al_span_u8 src, size_t off, size_t len) {
    const uint32_t a = SmtLexer__opCodeBool(src, off, len);
    if (a != 0) {
        return a;
    }
    const uint32_t b = SmtLexer__opCodeBvBit(src, off, len);
    if (b != 0) {
        return b;
    }
    const uint32_t c = SmtLexer__opCodeBvArith(src, off, len);
    if (c != 0) {
        return c;
    }
    const uint32_t d = SmtLexer__opCodeBvCmp(src, off, len);
    if (d != 0) {
        return d;
    } else {
        return SmtLexer__opCodeArr(src, off, len);
    }
}

AL_INTERNAL void SmtLexer__parseDecU128(al_span_u8 src, size_t off, size_t len, al_span_u64 outHiLo) {
    uint64_t lo = 0;
    uint64_t hi = 0;
    for (size_t i = 0; i < len; ++i) {
        if ((off + i) >= src.count) {
            break;
        }
        const uint8_t b = src.ptr[(off + i)];
        if ((b >= 48) && (b <= 57)) {
            const uint64_t lo2 = (lo << 1);
            const uint64_t c2 = (lo >> 63);
            const uint64_t lo8 = (lo << 3);
            const uint64_t c8 = (lo >> 61);
            const uint64_t sumLo = (lo8 + lo2);
            const uint64_t cSum = (((sumLo < lo8)) ? (1) : (0));
            const uint64_t d = ((uint64_t)((b - 48)));
            const uint64_t newLo = (sumLo + d);
            const uint64_t cD = (((newLo < sumLo)) ? (1) : (0));
            hi = (((((hi * 10) + c8) + c2) + cSum) + cD);
            lo = newLo;
        }
    }
    outHiLo.ptr[0] = hi;
    outHiLo.ptr[1] = lo;
}

AL_INTERNAL bool SmtLexer__skipCommandRest(al_span_u8 src, size_t srcLen, al_span_usize p) {
    size_t __al_stack_tok[2] = { 0 };
    al_span_usize tok = { .ptr = __al_stack_tok, .count = 2u };
    tok.ptr[0] = 0;
    tok.ptr[1] = 0;
    for (size_t _sk = 0; _sk < 256; ++_sk) {
        const uint32_t pk = SmtLexer__peekKind(src, srcLen, p);
        if (pk == 2) {
            const uint32_t _rp = SmtLexer__nextTok(src, srcLen, p, tok);
            (void)_rp;
            return true;
        }
        if ((pk == 0) || (!(SmtLexer__skipSexpr(src, srcLen, p)))) {
            return false;
        }
    }
    return false;
}

AL_INTERNAL bool SmtDag__isCommutativeKind(uint32_t k) {
    return ((((((((((k == 5) || (k == 6)) || (k == 7)) || (k == 9)) || (k == 10)) || (k == 14)) || (k == 15)) || (k == 16)) || (k == 17)) || (k == 19));
}

AL_INTERNAL uint32_t SmtDag__findExistingNode(al_span_u32 nodes, size_t count, uint32_t kind, uint32_t sort, uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    const size_t scanStart = (((count > 1024)) ? ((count - 1024)) : (0));
    for (size_t i = scanStart; i < count; ++i) {
        const size_t base = (i * 6);
        if ((((((nodes.ptr[base] == kind) && (nodes.ptr[(base + 1)] == sort)) && (nodes.ptr[(base + 2)] == a)) && (nodes.ptr[(base + 3)] == b)) && (nodes.ptr[(base + 4)] == c)) && (nodes.ptr[(base + 5)] == d)) {
            return ((uint32_t)(i));
        }
    }
    return 4294967295ULL;
}

AL_INTERNAL uint32_t SmtDag__canonicalizeOrder(al_span_u32 nodes, al_span_u32 st, uint32_t kind, uint32_t a, uint32_t b) {
    if ((kind == 28) || (kind == 32)) {
        const uint32_t inner = SmtDag__addNode(nodes, st, (kind - 1), 0, b, a, 0, 0);
        return SmtDag__addNode(nodes, st, 4, 0, inner, 0, 0, 0);
    }
    if ((kind == 29) || (kind == 33)) {
        return SmtDag__addNode(nodes, st, (kind - 2), 0, b, a, 0, 0);
    }
    const uint32_t inner = SmtDag__addNode(nodes, st, (kind - 3), 0, a, b, 0, 0);
    return SmtDag__addNode(nodes, st, 4, 0, inner, 0, 0, 0);
}

AL_INTERNAL uint32_t SmtDag__addNode(al_span_u32 nodes, al_span_u32 st, uint32_t kind, uint32_t sort, uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    if ((((((kind == 28) || (kind == 29)) || (kind == 30)) || (kind == 32)) || (kind == 33)) || (kind == 34)) {
        return SmtDag__canonicalizeOrder(nodes, st, kind, a, b);
    }
    uint32_t na = a;
    uint32_t nb = b;
    if (SmtDag__isCommutativeKind(kind) && (na > nb)) {
        na = b;
        nb = a;
    }
    const size_t id = ((size_t)(st.ptr[0]));
    const uint32_t existing = SmtDag__findExistingNode(nodes, id, kind, sort, na, nb, c, d);
    if (existing != 4294967295ULL) {
        return existing;
    }
    const size_t base = (id * 6);
    if ((base + 6) > nodes.count) {
        st.ptr[4] = 1;
        return 4294967295ULL;
    }
    nodes.ptr[base] = kind;
    nodes.ptr[(base + 1)] = sort;
    nodes.ptr[(base + 2)] = na;
    nodes.ptr[(base + 3)] = nb;
    nodes.ptr[(base + 4)] = c;
    nodes.ptr[(base + 5)] = d;
    st.ptr[0] = ((uint32_t)((id + 1)));
    return ((uint32_t)(id));
}

AL_INTERNAL uint32_t SmtDag__addBvConst64(al_span_u32 nodes, al_span_u32 st, uint32_t width, uint64_t val) {
    const uint32_t lo = ((uint32_t)((val & 4294967295ULL)));
    const uint32_t hi = ((uint32_t)(((val >> 32) & 4294967295ULL)));
    return SmtDag__addNode(nodes, st, 2, width, lo, hi, 0, 0);
}

AL_INTERNAL uint32_t SmtDag__addSymbol(al_span_u32 syms, al_span_u32 st, size_t off, size_t len, uint32_t sort, uint32_t flags) {
    const size_t id = ((size_t)(st.ptr[1]));
    const size_t base = (id * 4);
    if ((base + 4) > syms.count) {
        st.ptr[4] = 1;
        return 4294967295ULL;
    }
    syms.ptr[base] = ((uint32_t)(off));
    syms.ptr[(base + 1)] = ((uint32_t)(len));
    syms.ptr[(base + 2)] = sort;
    syms.ptr[(base + 3)] = flags;
    st.ptr[1] = ((uint32_t)((id + 1)));
    return ((uint32_t)(id));
}

AL_INTERNAL uint32_t SmtDag__lookupSymbol(al_span_u8 src, al_span_u32 syms, size_t symCount, size_t off, size_t len) {
    size_t i = symCount;
    for (size_t _s = 0; _s < 8192; ++_s) {
        if (i == 0) {
            break;
        }
        i = (i - 1);
        const size_t base = (i * 4);
        if (((base + 4) <= syms.count) && (((size_t)(syms.ptr[(base + 1)])) == len)) {
            const size_t sOff = ((size_t)(syms.ptr[base]));
            bool same = true;
            for (size_t k = 0; k < len; ++k) {
                if ((((sOff + k) >= src.count) || ((off + k) >= src.count)) || (src.ptr[(sOff + k)] != src.ptr[(off + k)])) {
                    same = false;
                    break;
                }
            }
            if (same) {
                return ((uint32_t)(i));
            }
        }
    }
    return 4294967295ULL;
}

AL_INTERNAL uint32_t SmtDag__nodeSort(al_span_u32 nodes, uint32_t id) {
    const size_t idx = ((((size_t)(id)) * 6) + 1);
    if (idx < nodes.count) {
        return nodes.ptr[idx];
    } else {
        return 0;
    }
}

AL_INTERNAL uint32_t SmtDag__resultSortOf(uint32_t op, al_span_u32 nodes, uint32_t a, uint32_t b) {
    if ((op <= 10) || ((op >= 27) && (op <= 34))) {
        return 0;
    }
    if (op == 11) {
        return SmtDag__nodeSort(nodes, b);
    }
    if (op == 35) {
        return (SmtDag__nodeSort(nodes, a) + SmtDag__nodeSort(nodes, b));
    }
    if (op == 39) {
        return (SmtDag__nodeSort(nodes, a) & 255);
    }
    return SmtDag__nodeSort(nodes, a);
}

AL_INTERNAL uint32_t SmtDag__parseBitLiteral(al_span_u8 src, size_t off, size_t len, al_span_u32 nodes, al_span_u32 st) {
    if ((len >= 2) && (src.ptr[off] == 35)) {
        if (src.ptr[(off + 1)] == 98) {
            const size_t bits = (len - 2);
            if (bits <= 64) {
                const uint64_t v = SmtLexer__parseBinU64(src, (off + 2), bits);
                return SmtDag__addBvConst64(nodes, st, ((uint32_t)(bits)), v);
            }
            const size_t hiBits = (bits - 64);
            const uint32_t hiN = SmtDag__addBvConst64(nodes, st, ((uint32_t)(hiBits)), SmtLexer__parseBinU64(src, (off + 2), hiBits));
            const uint32_t loN = SmtDag__addBvConst64(nodes, st, 64, SmtLexer__parseBinU64(src, ((off + 2) + hiBits), 64));
            return SmtDag__addNode(nodes, st, 35, ((uint32_t)(bits)), hiN, loN, 0, 0);
        }
        if (src.ptr[(off + 1)] == 120) {
            const size_t nibs = (len - 2);
            const size_t bits = (nibs * 4);
            if (bits <= 64) {
                const uint64_t v = SmtLexer__parseHexU64(src, (off + 2), nibs);
                return SmtDag__addBvConst64(nodes, st, ((uint32_t)(bits)), v);
            }
            const size_t hiNibs = (nibs - 16);
            const uint32_t hiN = SmtDag__addBvConst64(nodes, st, ((uint32_t)((hiNibs * 4))), SmtLexer__parseHexU64(src, (off + 2), hiNibs));
            const uint32_t loN = SmtDag__addBvConst64(nodes, st, 64, SmtLexer__parseHexU64(src, ((off + 2) + hiNibs), 16));
            return SmtDag__addNode(nodes, st, 35, ((uint32_t)(bits)), hiN, loN, 0, 0);
        }
    }
    return 4294967295ULL;
}

AL_INTERNAL uint32_t SmtDag__parseAtomExpr(al_span_u8 src, size_t off, size_t len, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 st) {
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"true", .count = 4u })) {
        return SmtDag__addNode(nodes, st, 1, 0, 1, 0, 0, 0);
    }
    if (SmtLexer__sliceEq(src, off, len, (al_span_u8){ .ptr = (uint8_t *)"false", .count = 5u })) {
        return SmtDag__addNode(nodes, st, 1, 0, 0, 0, 0, 0);
    }
    const uint32_t litNode = SmtDag__parseBitLiteral(src, off, len, nodes, st);
    if (litNode != 4294967295ULL) {
        return litNode;
    }
    const uint32_t sid = SmtDag__lookupSymbol(src, syms, ((size_t)(st.ptr[1])), off, len);
    if (sid == 4294967295ULL) {
        st.ptr[4] = 1;
        return 4294967295ULL;
    }
    const size_t base = (((size_t)(sid)) * 4);
    if (syms.ptr[(base + 3)] == 1) {
        return symVal.ptr[((size_t)(sid))];
    }
    return SmtDag__addNode(nodes, st, 3, syms.ptr[(base + 2)], sid, 0, 0, 0);
}

AL_INTERNAL uint32_t SmtDag__parseBvIndexedConst(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_u32 nodes, al_span_u32 st) {
    size_t __al_stack_tok[2] = { 0 };
    al_span_usize tok = { .ptr = __al_stack_tok, .count = 2u };
    tok.ptr[0] = 0;
    tok.ptr[1] = 0;
    const uint32_t _bvk = SmtLexer__nextTok(src, srcLen, p, tok);
    (void)_bvk;
    const size_t bvOff = tok.ptr[0];
    const size_t bvLen = tok.ptr[1];
    const uint32_t _wk = SmtLexer__nextTok(src, srcLen, p, tok);
    (void)_wk;
    const uint32_t w = ((uint32_t)(SmtLexer__parseDecU64(src, tok.ptr[0], tok.ptr[1])));
    const uint32_t _rp = SmtLexer__nextTok(src, srcLen, p, tok);
    (void)_rp;
    if (((bvLen < 3) || (src.ptr[bvOff] != 98)) || (src.ptr[(bvOff + 1)] != 118)) {
        st.ptr[4] = 1;
        return 4294967295ULL;
    }
    if (w <= 64) {
        const uint64_t val = SmtLexer__parseDecU64(src, (bvOff + 2), (bvLen - 2));
        return SmtDag__addBvConst64(nodes, st, w, val);
    }
    uint64_t __al_stack_hl[2] = { 0 };
    al_span_u64 hl = { .ptr = __al_stack_hl, .count = 2u };
    hl.ptr[0] = 0;
    hl.ptr[1] = 0;
    SmtLexer__parseDecU128(src, (bvOff + 2), (bvLen - 2), hl);
    const uint32_t loN = SmtDag__addBvConst64(nodes, st, 64, hl.ptr[1]);
    if (w <= 128) {
        const uint32_t hiN = SmtDag__addBvConst64(nodes, st, (w - 64), hl.ptr[0]);
        return SmtDag__addNode(nodes, st, 35, w, hiN, loN, 0, 0);
    }
    const uint32_t midN = SmtDag__addBvConst64(nodes, st, 64, hl.ptr[0]);
    const uint32_t lo128 = SmtDag__addNode(nodes, st, 35, 128, midN, loN, 0, 0);
    const uint32_t topN = SmtDag__addBvConst64(nodes, st, (w - 128), 0);
    return SmtDag__addNode(nodes, st, 35, w, topN, lo128, 0, 0);
}

AL_INTERNAL uint32_t SmtDag__foldNaryOp(uint32_t op, al_span_u32 argIds, size_t argc, al_span_u32 nodes, al_span_u32 st) {
    if (argc == 0) {
        return SmtDag__addNode(nodes, st, 1, 0, (((op == 5)) ? (1) : (0)), 0, 0, 0);
    }
    if (argc == 1) {
        if (((op != 4) && (op != 12)) && (op != 13)) {
            return argIds.ptr[0];
        }
        const uint32_t s = SmtDag__resultSortOf(op, nodes, argIds.ptr[0], 0);
        return SmtDag__addNode(nodes, st, op, s, argIds.ptr[0], 0, 0, 0);
    }
    if ((op == 11) || (op == 40)) {
        const uint32_t s = SmtDag__resultSortOf(op, nodes, argIds.ptr[0], argIds.ptr[1]);
        return SmtDag__addNode(nodes, st, op, s, argIds.ptr[0], argIds.ptr[1], (((argc >= 3)) ? (argIds.ptr[2]) : (0)), 0);
    }
    uint32_t acc = argIds.ptr[0];
    for (size_t i = 1; i < argc; ++i) {
        const uint32_t s = SmtDag__resultSortOf(op, nodes, acc, argIds.ptr[i]);
        acc = SmtDag__addNode(nodes, st, op, s, acc, argIds.ptr[i], 0, 0);
        if (acc == 4294967295ULL) {
            return 4294967295ULL;
        }
    }
    return acc;
}

AL_INTERNAL bool SmtDag__parseDeclareCmd(al_span_u8 src, size_t srcLen, bool isFun, al_span_usize p, al_span_u32 syms, al_span_u32 st) {
    size_t __al_stack_tok[2] = { 0 };
    al_span_usize tok = { .ptr = __al_stack_tok, .count = 2u };
    tok.ptr[0] = 0;
    tok.ptr[1] = 0;
    const uint32_t _nk = SmtLexer__nextTok(src, srcLen, p, tok);
    (void)_nk;
    const size_t nOff = tok.ptr[0];
    const size_t nLen = tok.ptr[1];
    if (isFun && (!(SmtLexer__skipSexpr(src, srcLen, p)))) {
        return false;
    }
    const uint32_t sort = SmtLexer__parseSort(src, srcLen, p);
    const uint32_t _rp = SmtLexer__nextTok(src, srcLen, p, tok);
    (void)_rp;
    if (sort == 4294967295ULL) {
        return false;
    }
    const uint32_t _s = SmtDag__addSymbol(syms, st, nOff, nLen, sort, ((isFun) ? (2) : (0)));
    (void)_s;
    return (st.ptr[4] == 0);
}

AL_INTERNAL uint32_t SmtParser__parseAsConst(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 st, uint32_t depth) {
    size_t __al_stack_tok[2] = { 0 };
    al_span_usize tok = { .ptr = __al_stack_tok, .count = 2u };
    tok.ptr[0] = 0;
    tok.ptr[1] = 0;
    const uint32_t _ck = SmtLexer__nextTok(src, srcLen, p, tok);
    (void)_ck;
    if ((!(SmtLexer__sliceEq(src, tok.ptr[0], tok.ptr[1], (al_span_u8){ .ptr = (uint8_t *)"const", .count = 5u })))) {
        st.ptr[4] = 1;
        return 4294967295ULL;
    }
    const uint32_t arrSort = SmtLexer__parseSort(src, srcLen, p);
    const uint32_t _rp1 = SmtLexer__nextTok(src, srcLen, p, tok);
    (void)_rp1;
    const uint32_t defVal = SmtParser__parseExpr(src, srcLen, p, syms, symVal, nodes, argsPool, st, (depth + 1));
    const uint32_t _rp2 = SmtLexer__nextTok(src, srcLen, p, tok);
    (void)_rp2;
    if ((arrSort == 4294967295ULL) || (defVal == 4294967295ULL)) {
        st.ptr[4] = 1;
        return 4294967295ULL;
    }
    return SmtDag__addNode(nodes, st, 42, arrSort, defVal, 0, 0, 0);
}

AL_INTERNAL uint32_t SmtParser__parseIndexedOp(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 st, uint32_t depth) {
    size_t __al_stack_tok[2] = { 0 };
    al_span_usize tok = { .ptr = __al_stack_tok, .count = 2u };
    tok.ptr[0] = 0;
    tok.ptr[1] = 0;
    const uint32_t _u = SmtLexer__nextTok(src, srcLen, p, tok);
    (void)_u;
    if (SmtLexer__sliceEq(src, tok.ptr[0], tok.ptr[1], (al_span_u8){ .ptr = (uint8_t *)"as", .count = 2u })) {
        return SmtParser__parseAsConst(src, srcLen, p, syms, symVal, nodes, argsPool, st, depth);
    }
    if ((!(SmtLexer__sliceEq(src, tok.ptr[0], tok.ptr[1], (al_span_u8){ .ptr = (uint8_t *)"_", .count = 1u })))) {
        st.ptr[4] = 1;
        return 4294967295ULL;
    }
    const uint32_t _ok = SmtLexer__nextTok(src, srcLen, p, tok);
    (void)_ok;
    const size_t opOff = tok.ptr[0];
    const size_t opLen = tok.ptr[1];
    const uint32_t _n1k = SmtLexer__nextTok(src, srcLen, p, tok);
    (void)_n1k;
    const uint32_t n1 = ((uint32_t)(SmtLexer__parseDecU64(src, tok.ptr[0], tok.ptr[1])));
    uint32_t n2 = 0;
    if (SmtLexer__sliceEq(src, opOff, opLen, (al_span_u8){ .ptr = (uint8_t *)"extract", .count = 7u })) {
        const uint32_t _n2k = SmtLexer__nextTok(src, srcLen, p, tok);
        (void)_n2k;
        n2 = ((uint32_t)(SmtLexer__parseDecU64(src, tok.ptr[0], tok.ptr[1])));
    }
    const uint32_t _rp1 = SmtLexer__nextTok(src, srcLen, p, tok);
    (void)_rp1;
    const uint32_t arg = SmtParser__parseExpr(src, srcLen, p, syms, symVal, nodes, argsPool, st, (depth + 1));
    const uint32_t _rp2 = SmtLexer__nextTok(src, srcLen, p, tok);
    (void)_rp2;
    if (arg == 4294967295ULL) {
        return 4294967295ULL;
    }
    const uint32_t argW = nodes.ptr[((((size_t)(arg)) * 6) + 1)];
    if (SmtLexer__sliceEq(src, opOff, opLen, (al_span_u8){ .ptr = (uint8_t *)"extract", .count = 7u })) {
        const uint32_t outW = (((n1 >= n2)) ? (((n1 - n2) + 1)) : (1));
        return SmtDag__addNode(nodes, st, 36, outW, arg, 0, n1, n2);
    }
    if (SmtLexer__sliceEq(src, opOff, opLen, (al_span_u8){ .ptr = (uint8_t *)"zero_extend", .count = 11u })) {
        return SmtDag__addNode(nodes, st, 37, (argW + n1), arg, 0, n1, 0);
    }
    if (SmtLexer__sliceEq(src, opOff, opLen, (al_span_u8){ .ptr = (uint8_t *)"sign_extend", .count = 11u })) {
        return SmtDag__addNode(nodes, st, 38, (argW + n1), arg, 0, n1, 0);
    }
    st.ptr[4] = 1;
    return 4294967295ULL;
}

AL_INTERNAL uint32_t SmtParser__parseLetExpr(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 st, uint32_t depth) {
    size_t __al_stack_tok[2] = { 0 };
    al_span_usize tok = { .ptr = __al_stack_tok, .count = 2u };
    tok.ptr[0] = 0;
    tok.ptr[1] = 0;
    const uint32_t savedSyms = st.ptr[1];
    const uint32_t _lp = SmtLexer__nextTok(src, srcLen, p, tok);
    (void)_lp;
    for (size_t _b = 0; _b < 256; ++_b) {
        const uint32_t pk = SmtLexer__peekKind(src, srcLen, p);
        if ((pk == 2) || (pk == 0)) {
            const uint32_t _rp = SmtLexer__nextTok(src, srcLen, p, tok);
            (void)_rp;
            break;
        }
        const uint32_t _blp = SmtLexer__nextTok(src, srcLen, p, tok);
        (void)_blp;
        const uint32_t _nk = SmtLexer__nextTok(src, srcLen, p, tok);
        (void)_nk;
        const size_t nOff = tok.ptr[0];
        const size_t nLen = tok.ptr[1];
        const uint32_t valNode = SmtParser__parseExpr(src, srcLen, p, syms, symVal, nodes, argsPool, st, (depth + 1));
        const uint32_t _brp = SmtLexer__nextTok(src, srcLen, p, tok);
        (void)_brp;
        if (valNode == 4294967295ULL) {
            return 4294967295ULL;
        }
        const uint32_t vSort = nodes.ptr[((((size_t)(valNode)) * 6) + 1)];
        const uint32_t sid = SmtDag__addSymbol(syms, st, nOff, nLen, vSort, 1);
        if ((sid != 4294967295ULL) && (((size_t)(sid)) < symVal.count)) {
            symVal.ptr[((size_t)(sid))] = valNode;
        }
    }
    const uint32_t body = SmtParser__parseExpr(src, srcLen, p, syms, symVal, nodes, argsPool, st, (depth + 1));
    const uint32_t _rp = SmtLexer__nextTok(src, srcLen, p, tok);
    (void)_rp;
    st.ptr[1] = savedSyms;
    return body;
}

AL_INTERNAL uint32_t SmtParser__parseUfCall(al_span_u8 src, size_t hOff, size_t hLen, al_span_u32 argIds, size_t argc, al_span_u32 syms, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 st) {
    const uint32_t sid = SmtDag__lookupSymbol(src, syms, ((size_t)(st.ptr[1])), hOff, hLen);
    const size_t argStart = ((size_t)(st.ptr[3]));
    if ((sid == 4294967295ULL) || ((argStart + argc) > argsPool.count)) {
        st.ptr[4] = 1;
        return 4294967295ULL;
    }
    for (size_t i = 0; i < argc; ++i) {
        argsPool.ptr[(argStart + i)] = argIds.ptr[i];
    }
    st.ptr[3] = ((uint32_t)((argStart + argc)));
    const uint32_t retSort = syms.ptr[((((size_t)(sid)) * 4) + 2)];
    return SmtDag__addNode(nodes, st, 41, retSort, sid, ((uint32_t)(argStart)), ((uint32_t)(argc)), 0);
}

AL_INTERNAL size_t SmtParser__parseCallArgs(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 argIds, al_span_u32 st, uint32_t depth) {
    size_t __al_stack_tok[2] = { 0 };
    al_span_usize tok = { .ptr = __al_stack_tok, .count = 2u };
    tok.ptr[0] = 0;
    tok.ptr[1] = 0;
    size_t argc = 0;
    for (size_t _a = 0; _a < 64; ++_a) {
        const uint32_t npk = SmtLexer__peekKind(src, srcLen, p);
        if ((npk == 2) || (npk == 0)) {
            const uint32_t _rp = SmtLexer__nextTok(src, srcLen, p, tok);
            (void)_rp;
            break;
        }
        const uint32_t ch = SmtParser__parseExpr(src, srcLen, p, syms, symVal, nodes, argsPool, st, (depth + 1));
        if (ch == 4294967295ULL) {
            return 4294967295ULL;
        }
        if (argc < argIds.count) {
            argIds.ptr[argc] = ch;
            argc = (argc + 1);
        }
    }
    return argc;
}

AL_INTERNAL uint32_t SmtParser__parseCallList(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 st, uint32_t depth) {
    size_t __al_stack_tok[2] = { 0 };
    al_span_usize tok = { .ptr = __al_stack_tok, .count = 2u };
    tok.ptr[0] = 0;
    tok.ptr[1] = 0;
    if (SmtLexer__peekKind(src, srcLen, p) == 1) {
        const uint32_t _lp2 = SmtLexer__nextTok(src, srcLen, p, tok);
        (void)_lp2;
        return SmtParser__parseIndexedOp(src, srcLen, p, syms, symVal, nodes, argsPool, st, depth);
    }
    if (SmtLexer__nextTok(src, srcLen, p, tok) != 3) {
        st.ptr[4] = 1;
        return 4294967295ULL;
    }
    const size_t hOff = tok.ptr[0];
    const size_t hLen = tok.ptr[1];
    if (SmtLexer__sliceEq(src, hOff, hLen, (al_span_u8){ .ptr = (uint8_t *)"_", .count = 1u })) {
        return SmtDag__parseBvIndexedConst(src, srcLen, p, nodes, st);
    }
    if (SmtLexer__sliceEq(src, hOff, hLen, (al_span_u8){ .ptr = (uint8_t *)"let", .count = 3u })) {
        return SmtParser__parseLetExpr(src, srcLen, p, syms, symVal, nodes, argsPool, st, depth);
    }
    uint32_t __al_stack_argIds[64] = { 0 };
    al_span_u32 argIds = { .ptr = __al_stack_argIds, .count = 64u };
    const size_t argc = SmtParser__parseCallArgs(src, srcLen, p, syms, symVal, nodes, argsPool, argIds, st, depth);
    if (argc == 4294967295ULL) {
        return 4294967295ULL;
    }
    const uint32_t op = SmtLexer__matchOpCode(src, hOff, hLen);
    if (op != 0) {
        return SmtDag__foldNaryOp(op, argIds, argc, nodes, st);
    } else {
        return SmtParser__parseUfCall(src, hOff, hLen, argIds, argc, syms, nodes, argsPool, st);
    }
}

AL_INTERNAL uint32_t SmtParser__parseExpr(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 st, uint32_t depth) {
    if ((depth > 256) || (st.ptr[4] != 0)) {
        st.ptr[4] = 1;
        return 4294967295ULL;
    }
    size_t __al_stack_tok[2] = { 0 };
    al_span_usize tok = { .ptr = __al_stack_tok, .count = 2u };
    tok.ptr[0] = 0;
    tok.ptr[1] = 0;
    const uint32_t k = SmtLexer__nextTok(src, srcLen, p, tok);
    if (k == 3) {
        return SmtDag__parseAtomExpr(src, tok.ptr[0], tok.ptr[1], syms, symVal, nodes, st);
    }
    if (k == 1) {
        return SmtParser__parseCallList(src, srcLen, p, syms, symVal, nodes, argsPool, st, depth);
    }
    st.ptr[4] = 1;
    return 4294967295ULL;
}

AL_INTERNAL bool SmtParser__parseCommand(al_span_u8 src, size_t srcLen, al_span_usize p, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 asserts, al_span_u32 st) {
    size_t __al_stack_tok[2] = { 0 };
    al_span_usize tok = { .ptr = __al_stack_tok, .count = 2u };
    tok.ptr[0] = 0;
    tok.ptr[1] = 0;
    if (SmtLexer__nextTok(src, srcLen, p, tok) != 3) {
        return false;
    }
    const size_t hOff = tok.ptr[0];
    const size_t hLen = tok.ptr[1];
    if (SmtLexer__sliceEq(src, hOff, hLen, (al_span_u8){ .ptr = (uint8_t *)"declare-const", .count = 13u })) {
        return SmtDag__parseDeclareCmd(src, srcLen, false, p, syms, st);
    }
    if (SmtLexer__sliceEq(src, hOff, hLen, (al_span_u8){ .ptr = (uint8_t *)"declare-fun", .count = 11u })) {
        return SmtDag__parseDeclareCmd(src, srcLen, true, p, syms, st);
    }
    if (SmtLexer__sliceEq(src, hOff, hLen, (al_span_u8){ .ptr = (uint8_t *)"assert", .count = 6u })) {
        const uint32_t root = SmtParser__parseExpr(src, srcLen, p, syms, symVal, nodes, argsPool, st, 0);
        const uint32_t _rp = SmtLexer__nextTok(src, srcLen, p, tok);
        (void)_rp;
        const size_t ac = ((size_t)(st.ptr[2]));
        if ((root == 4294967295ULL) || (ac >= asserts.count)) {
            return false;
        }
        asserts.ptr[ac] = root;
        st.ptr[2] = ((uint32_t)((ac + 1)));
        return (st.ptr[4] == 0);
    }
    return SmtLexer__skipCommandRest(src, srcLen, p);
}

AL_INTERNAL bool SmtParser__parseScript(al_span_u8 src, size_t srcLen, al_span_u32 syms, al_span_u32 symVal, al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 asserts, al_span_u32 st) {
    size_t __al_stack_p[1] = { 0 };
    al_span_usize p = { .ptr = __al_stack_p, .count = 1u };
    p.ptr[0] = 0;
    size_t __al_stack_tok[2] = { 0 };
    al_span_usize tok = { .ptr = __al_stack_tok, .count = 2u };
    tok.ptr[0] = 0;
    tok.ptr[1] = 0;
    for (size_t _cmd = 0; _cmd < 8192; ++_cmd) {
        const uint32_t k = SmtLexer__nextTok(src, srcLen, p, tok);
        if (k == 0) {
            return (st.ptr[4] == 0);
        }
        if (k != 1) {
            st.ptr[4] = 1;
            return false;
        }
        if ((!(SmtParser__parseCommand(src, srcLen, p, syms, symVal, nodes, argsPool, asserts, st)))) {
            st.ptr[4] = 1;
            return false;
        }
    }
    return (st.ptr[4] == 0);
}

AL_INTERNAL uint32_t SmtGates__litTrue(void) {
    return 2;
}

AL_INTERNAL uint32_t SmtGates__litFalse(void) {
    return 3;
}

AL_INTERNAL uint32_t SmtGates__freshVar(al_span_u32 bs) {
    const uint32_t v = (bs.ptr[0] + 1);
    if (v >= 262140) {
        bs.ptr[3] = 1;
        return 1;
    }
    bs.ptr[0] = v;
    return (v << 1);
}

AL_INTERNAL size_t SmtGates__allocBits(size_t width, al_span_u32 bs) {
    const size_t off = ((size_t)(bs.ptr[2]));
    bs.ptr[2] = ((uint32_t)((off + width)));
    return off;
}

AL_INTERNAL void SmtGates__addClause1(uint32_t a, al_span_u32 cnf, al_span_u32 bs) {
    const size_t p = ((size_t)(bs.ptr[1]));
    if ((p + 2) > cnf.count) {
        bs.ptr[3] = 1;
        return;
    }
    cnf.ptr[p] = a;
    cnf.ptr[(p + 1)] = 0;
    bs.ptr[1] = ((uint32_t)((p + 2)));
}

AL_INTERNAL void SmtGates__addClause2(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs) {
    const size_t p = ((size_t)(bs.ptr[1]));
    if ((p + 3) > cnf.count) {
        bs.ptr[3] = 1;
        return;
    }
    cnf.ptr[p] = a;
    cnf.ptr[(p + 1)] = b;
    cnf.ptr[(p + 2)] = 0;
    bs.ptr[1] = ((uint32_t)((p + 3)));
}

AL_INTERNAL void SmtGates__addClause3(uint32_t a, uint32_t b, uint32_t c, al_span_u32 cnf, al_span_u32 bs) {
    const size_t p = ((size_t)(bs.ptr[1]));
    if ((p + 4) > cnf.count) {
        bs.ptr[3] = 1;
        return;
    }
    cnf.ptr[p] = a;
    cnf.ptr[(p + 1)] = b;
    cnf.ptr[(p + 2)] = c;
    cnf.ptr[(p + 3)] = 0;
    bs.ptr[1] = ((uint32_t)((p + 4)));
}

AL_INTERNAL void SmtGates__addClause4(uint32_t a, uint32_t b, uint32_t c, uint32_t d, al_span_u32 cnf, al_span_u32 bs) {
    const size_t p = ((size_t)(bs.ptr[1]));
    if ((p + 5) > cnf.count) {
        bs.ptr[3] = 1;
        return;
    }
    cnf.ptr[p] = a;
    cnf.ptr[(p + 1)] = b;
    cnf.ptr[(p + 2)] = c;
    cnf.ptr[(p + 3)] = d;
    cnf.ptr[(p + 4)] = 0;
    bs.ptr[1] = ((uint32_t)((p + 5)));
}

AL_INTERNAL uint32_t SmtGates__gateAnd(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs) {
    if (((a == 3) || (b == 3)) || (a == (b ^ 1))) {
        return 3;
    }
    if (a == 2) {
        return b;
    }
    if ((b == 2) || (a == b)) {
        return a;
    }
    const uint32_t z = SmtGates__freshVar(bs);
    SmtGates__addClause2((z ^ 1), a, cnf, bs);
    SmtGates__addClause2((z ^ 1), b, cnf, bs);
    SmtGates__addClause3(z, (a ^ 1), (b ^ 1), cnf, bs);
    return z;
}

AL_INTERNAL uint32_t SmtGates__gateOr(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs) {
    return (SmtGates__gateAnd((a ^ 1), (b ^ 1), cnf, bs) ^ 1);
}

AL_INTERNAL uint32_t SmtGates__gateXor(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs) {
    if (a == 3) {
        return b;
    }
    if (b == 3) {
        return a;
    }
    if (a == 2) {
        return (b ^ 1);
    }
    if (b == 2) {
        return (a ^ 1);
    }
    if (a == b) {
        return 3;
    }
    if (a == (b ^ 1)) {
        return 2;
    }
    const uint32_t z = SmtGates__freshVar(bs);
    SmtGates__addClause3((z ^ 1), (a ^ 1), (b ^ 1), cnf, bs);
    SmtGates__addClause3((z ^ 1), a, b, cnf, bs);
    SmtGates__addClause3(z, (a ^ 1), b, cnf, bs);
    SmtGates__addClause3(z, a, (b ^ 1), cnf, bs);
    return z;
}

AL_INTERNAL uint32_t SmtGates__gateEq(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs) {
    return (SmtGates__gateXor(a, b, cnf, bs) ^ 1);
}

AL_INTERNAL uint32_t SmtGates__gateIte(uint32_t c, uint32_t t, uint32_t e, al_span_u32 cnf, al_span_u32 bs) {
    if ((c == 2) || (t == e)) {
        return t;
    }
    if (c == 3) {
        return e;
    }
    if ((t == 2) && (e == 3)) {
        return c;
    }
    if ((t == 3) && (e == 2)) {
        return (c ^ 1);
    }
    const uint32_t z = SmtGates__freshVar(bs);
    SmtGates__addClause3((c ^ 1), (t ^ 1), z, cnf, bs);
    SmtGates__addClause3((c ^ 1), t, (z ^ 1), cnf, bs);
    SmtGates__addClause3(c, (e ^ 1), z, cnf, bs);
    SmtGates__addClause3(c, e, (z ^ 1), cnf, bs);
    return z;
}

AL_INTERNAL uint32_t SmtGates__bvEq(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 cnf, al_span_u32 bs) {
    if (aOff == bOff) {
        return 2;
    }
    uint32_t acc = 2;
    for (size_t i = 0; i < w; ++i) {
        const uint32_t eq = SmtGates__gateEq(bitPool.ptr[(aOff + i)], bitPool.ptr[(bOff + i)], cnf, bs);
        acc = SmtGates__gateAnd(acc, eq, cnf, bs);
    }
    return acc;
}

AL_INTERNAL size_t SmtGates__bvIte(al_span_u32 bitPool, uint32_t cond, size_t tOff, size_t eOff, size_t w, al_span_u32 cnf, al_span_u32 bs) {
    if (cond == 2) {
        return tOff;
    }
    if (cond == 3) {
        return eOff;
    }
    const size_t out = SmtGates__allocBits(w, bs);
    if ((out + w) > bitPool.count) {
        bs.ptr[3] = 1;
        return 0;
    }
    for (size_t i = 0; i < w; ++i) {
        bitPool.ptr[(out + i)] = SmtGates__gateIte(cond, bitPool.ptr[(tOff + i)], bitPool.ptr[(eOff + i)], cnf, bs);
    }
    return out;
}

AL_INTERNAL size_t SmtGates__bvAddWithCarry(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, uint32_t carryIn, al_span_u32 carryOut, al_span_u32 cnf, al_span_u32 bs) {
    const size_t out = SmtGates__allocBits(w, bs);
    if ((out + w) > bitPool.count) {
        bs.ptr[3] = 1;
        return 0;
    }
    uint32_t carry = carryIn;
    for (size_t i = 0; i < w; ++i) {
        const uint32_t a = bitPool.ptr[(aOff + i)];
        const uint32_t b = bitPool.ptr[(bOff + i)];
        if (carry == 3) {
            bitPool.ptr[(out + i)] = SmtGates__gateXor(a, b, cnf, bs);
            carry = SmtGates__gateAnd(a, b, cnf, bs);
        } else {
            if (carry == 2) {
                bitPool.ptr[(out + i)] = (SmtGates__gateXor(a, b, cnf, bs) ^ 1);
                carry = SmtGates__gateOr(a, b, cnf, bs);
            } else {
                if (a == 3) {
                    bitPool.ptr[(out + i)] = SmtGates__gateXor(b, carry, cnf, bs);
                    carry = SmtGates__gateAnd(b, carry, cnf, bs);
                } else {
                    if (b == 3) {
                        bitPool.ptr[(out + i)] = SmtGates__gateXor(a, carry, cnf, bs);
                        carry = SmtGates__gateAnd(a, carry, cnf, bs);
                    } else {
                        bitPool.ptr[(out + i)] = SmtGates__fullAdderSum(a, b, carry, cnf, bs);
                        carry = SmtGates__fullAdderCarry(a, b, carry, cnf, bs);
                    }
                }
            }
        }
    }
    carryOut.ptr[0] = carry;
    return out;
}

AL_INTERNAL uint32_t SmtGates__fullAdderSum(uint32_t a, uint32_t b, uint32_t c, al_span_u32 cnf, al_span_u32 bs) {
    const uint32_t s = SmtGates__freshVar(bs);
    SmtGates__addClause4((a ^ 1), (b ^ 1), (c ^ 1), s, cnf, bs);
    SmtGates__addClause4((a ^ 1), b, c, s, cnf, bs);
    SmtGates__addClause4(a, (b ^ 1), c, s, cnf, bs);
    SmtGates__addClause4(a, b, (c ^ 1), s, cnf, bs);
    SmtGates__addClause4(a, b, c, (s ^ 1), cnf, bs);
    SmtGates__addClause4((a ^ 1), (b ^ 1), c, (s ^ 1), cnf, bs);
    SmtGates__addClause4((a ^ 1), b, (c ^ 1), (s ^ 1), cnf, bs);
    SmtGates__addClause4(a, (b ^ 1), (c ^ 1), (s ^ 1), cnf, bs);
    return s;
}

AL_INTERNAL uint32_t SmtGates__fullAdderCarry(uint32_t a, uint32_t b, uint32_t c, al_span_u32 cnf, al_span_u32 bs) {
    const uint32_t m = SmtGates__freshVar(bs);
    SmtGates__addClause3((a ^ 1), (b ^ 1), m, cnf, bs);
    SmtGates__addClause3((a ^ 1), (c ^ 1), m, cnf, bs);
    SmtGates__addClause3((b ^ 1), (c ^ 1), m, cnf, bs);
    SmtGates__addClause3(a, b, (m ^ 1), cnf, bs);
    SmtGates__addClause3(a, c, (m ^ 1), cnf, bs);
    SmtGates__addClause3(b, c, (m ^ 1), cnf, bs);
    return m;
}

AL_INTERNAL size_t SmtGates__bvSub(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 carryOut, al_span_u32 cnf, al_span_u32 bs) {
    const size_t out = SmtGates__allocBits(w, bs);
    if ((out + w) > bitPool.count) {
        bs.ptr[3] = 1;
        return 0;
    }
    uint32_t carry = 2;
    for (size_t i = 0; i < w; ++i) {
        const uint32_t a = bitPool.ptr[(aOff + i)];
        const uint32_t bn = (bitPool.ptr[(bOff + i)] ^ 1);
        if (carry == 2) {
            bitPool.ptr[(out + i)] = (SmtGates__gateXor(a, bn, cnf, bs) ^ 1);
            carry = SmtGates__gateOr(a, bn, cnf, bs);
        } else {
            if (carry == 3) {
                bitPool.ptr[(out + i)] = SmtGates__gateXor(a, bn, cnf, bs);
                carry = SmtGates__gateAnd(a, bn, cnf, bs);
            } else {
                bitPool.ptr[(out + i)] = SmtGates__fullAdderSum(a, bn, carry, cnf, bs);
                carry = SmtGates__fullAdderCarry(a, bn, carry, cnf, bs);
            }
        }
    }
    carryOut.ptr[0] = carry;
    return out;
}

AL_INTERNAL size_t SmtGates__bvNeg(al_span_u32 bitPool, size_t aOff, size_t w, al_span_u32 cnf, al_span_u32 bs) {
    const size_t out = SmtGates__allocBits(w, bs);
    if ((out + w) > bitPool.count) {
        bs.ptr[3] = 1;
        return 0;
    }
    uint32_t carry = 2;
    for (size_t i = 0; i < w; ++i) {
        const uint32_t an = (bitPool.ptr[(aOff + i)] ^ 1);
        bitPool.ptr[(out + i)] = SmtGates__gateXor(an, carry, cnf, bs);
        carry = SmtGates__gateAnd(an, carry, cnf, bs);
    }
    return out;
}

AL_INTERNAL uint32_t SmtGates__bvUlt(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 cnf, al_span_u32 bs) {
    if (aOff == bOff) {
        return 3;
    }
    uint32_t lt = 3;
    for (size_t i = 0; i < w; ++i) {
        const uint32_t an = (bitPool.ptr[(aOff + i)] ^ 1);
        const uint32_t b = bitPool.ptr[(bOff + i)];
        if (lt == 3) {
            lt = SmtGates__gateAnd(an, b, cnf, bs);
        } else {
            if (lt == 2) {
                lt = SmtGates__gateOr(an, b, cnf, bs);
            } else {
                if (an == 3) {
                    lt = SmtGates__gateAnd(b, lt, cnf, bs);
                } else {
                    if (an == 2) {
                        lt = SmtGates__gateOr(b, lt, cnf, bs);
                    } else {
                        if (b == 3) {
                            lt = SmtGates__gateAnd(an, lt, cnf, bs);
                        } else {
                            if (b == 2) {
                                lt = SmtGates__gateOr(an, lt, cnf, bs);
                            } else {
                                if (an == b) {
                                    lt = an;
                                } else {
                                    if (an == (b ^ 1)) {
                                    } else {
                                        lt = SmtGates__fullAdderCarry(an, b, lt, cnf, bs);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    return lt;
}

AL_INTERNAL uint32_t SmtBlastDiv__bvSlt(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 cnf, al_span_u32 bs) {
    if (w == 0) {
        return 3;
    }
    uint32_t lt = 3;
    for (size_t i = 0; i < w; ++i) {
        const bool isMsb = ((i + 1) == w);
        const uint32_t ai = ((isMsb) ? ((bitPool.ptr[(aOff + i)] ^ 1)) : (bitPool.ptr[(aOff + i)]));
        const uint32_t bi = ((isMsb) ? ((bitPool.ptr[(bOff + i)] ^ 1)) : (bitPool.ptr[(bOff + i)]));
        if (ai == bi) {
            continue;
        }
        if ((ai == 2) && (bi == 3)) {
            lt = 3;
        } else {
            if ((ai == 3) && (bi == 2)) {
                lt = 2;
            } else {
                if (lt == 3) {
                    lt = SmtGates__gateAnd((ai ^ 1), bi, cnf, bs);
                } else {
                    if (lt == 2) {
                        lt = SmtGates__gateOr((ai ^ 1), bi, cnf, bs);
                    } else {
                        const uint32_t z = SmtGates__freshVar(bs);
                        SmtGates__addClause3((z ^ 1), (ai ^ 1), bi, cnf, bs);
                        SmtGates__addClause3((z ^ 1), (ai ^ 1), lt, cnf, bs);
                        SmtGates__addClause3((z ^ 1), bi, lt, cnf, bs);
                        SmtGates__addClause3(z, ai, (bi ^ 1), cnf, bs);
                        SmtGates__addClause3(z, ai, (lt ^ 1), cnf, bs);
                        SmtGates__addClause3(z, (bi ^ 1), (lt ^ 1), cnf, bs);
                        lt = z;
                    }
                }
            }
        }
    }
    return lt;
}

AL_INTERNAL uint32_t SmtBlastDiv__fullAdderBit(uint32_t a, uint32_t b, uint32_t carry, al_span_u32 outCout, al_span_u32 cnf, al_span_u32 bs) {
    if (carry == 2) {
        outCout.ptr[0] = SmtGates__gateOr(a, b, cnf, bs);
        return (SmtGates__gateXor(a, b, cnf, bs) ^ 1);
    }
    if (carry == 3) {
        outCout.ptr[0] = SmtGates__gateAnd(a, b, cnf, bs);
        return SmtGates__gateXor(a, b, cnf, bs);
    }
    if (a == 3) {
        outCout.ptr[0] = SmtGates__gateAnd(b, carry, cnf, bs);
        return SmtGates__gateXor(b, carry, cnf, bs);
    }
    if (b == 3) {
        outCout.ptr[0] = SmtGates__gateAnd(a, carry, cnf, bs);
        return SmtGates__gateXor(a, carry, cnf, bs);
    }
    outCout.ptr[0] = SmtGates__fullAdderCarry(a, b, carry, cnf, bs);
    return SmtGates__fullAdderSum(a, b, carry, cnf, bs);
}

AL_INTERNAL size_t SmtBlastDiv__bvUdivRem(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, bool wantRem, al_span_u32 cnf, al_span_u32 bs) {
    if (w > 260) {
        bs.ptr[3] = 1;
        return 0;
    }
    uint32_t __al_stack_rem[264] = { 0 };
    al_span_u32 rem = { .ptr = __al_stack_rem, .count = 264u };
    uint32_t __al_stack_quot[264] = { 0 };
    al_span_u32 quot = { .ptr = __al_stack_quot, .count = 264u };
    uint32_t __al_stack_diff[264] = { 0 };
    al_span_u32 diff = { .ptr = __al_stack_diff, .count = 264u };
    uint32_t __al_stack_cout[1] = { 0 };
    al_span_u32 cout = { .ptr = __al_stack_cout, .count = 1u };
    cout.ptr[0] = 0;
    for (size_t i = 0; i < w; ++i) {
        rem.ptr[i] = 3;
        quot.ptr[i] = 3;
    }
    for (size_t step = 0; step < w; ++step) {
        const size_t bitIdx = ((w - 1) - step);
        for (size_t j = 0; j < (w - 1); ++j) {
            const size_t k = ((w - 1) - j);
            rem.ptr[k] = rem.ptr[(k - 1)];
        }
        rem.ptr[0] = bitPool.ptr[(aOff + bitIdx)];
        uint32_t carry = 2;
        for (size_t j = 0; j < w; ++j) {
            const uint32_t nb = (bitPool.ptr[(bOff + j)] ^ 1);
            diff.ptr[j] = SmtBlastDiv__fullAdderBit(rem.ptr[j], nb, carry, cout, cnf, bs);
            carry = cout.ptr[0];
        }
        quot.ptr[bitIdx] = carry;
        for (size_t j = 0; j < w; ++j) {
            rem.ptr[j] = SmtGates__gateIte(carry, diff.ptr[j], rem.ptr[j], cnf, bs);
        }
    }
    const size_t outOff = SmtGates__allocBits(w, bs);
    if ((outOff + w) > bitPool.count) {
        bs.ptr[3] = 1;
        return 0;
    }
    for (size_t i = 0; i < w; ++i) {
        bitPool.ptr[(outOff + i)] = ((wantRem) ? (rem.ptr[i]) : (quot.ptr[i]));
    }
    return outOff;
}

AL_INTERNAL size_t SmtBlastDiv__bvSdivRem(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, bool wantRem, al_span_u32 cnf, al_span_u32 bs) {
    if ((w == 0) || (w > 260)) {
        bs.ptr[3] = 1;
        return 0;
    }
    const uint32_t aNeg = bitPool.ptr[((aOff + w) - 1)];
    const uint32_t bNeg = bitPool.ptr[((bOff + w) - 1)];
    const size_t negA = SmtGates__bvNeg(bitPool, aOff, w, cnf, bs);
    const size_t negB = SmtGates__bvNeg(bitPool, bOff, w, cnf, bs);
    const size_t absA = SmtGates__bvIte(bitPool, aNeg, negA, aOff, w, cnf, bs);
    const size_t absB = SmtGates__bvIte(bitPool, bNeg, negB, bOff, w, cnf, bs);
    const size_t uRes = SmtBlastDiv__bvUdivRem(bitPool, absA, absB, w, wantRem, cnf, bs);
    const size_t negRes = SmtGates__bvNeg(bitPool, uRes, w, cnf, bs);
    if (wantRem) {
        return SmtGates__bvIte(bitPool, aNeg, negRes, uRes, w, cnf, bs);
    }
    uint32_t bNz = 3;
    for (size_t i = 0; i < w; ++i) {
        bNz = SmtGates__gateOr(bNz, bitPool.ptr[(bOff + i)], cnf, bs);
    }
    const uint32_t wantNeg = SmtGates__gateAnd(bNz, SmtGates__gateXor(aNeg, bNeg, cnf, bs), cnf, bs);
    return SmtGates__bvIte(bitPool, wantNeg, negRes, uRes, w, cnf, bs);
}

AL_INTERNAL uint32_t SmtBlast__litTrue(void) {
    return SmtGates__litTrue();
}

AL_INTERNAL uint32_t SmtBlast__litFalse(void) {
    return SmtGates__litFalse();
}

AL_INTERNAL uint32_t SmtBlast__freshVar(al_span_u32 bs) {
    return SmtGates__freshVar(bs);
}

AL_INTERNAL size_t SmtBlast__allocBits(size_t width, al_span_u32 bs) {
    return SmtGates__allocBits(width, bs);
}

AL_INTERNAL void SmtBlast__addClause1(uint32_t a, al_span_u32 cnf, al_span_u32 bs) {
    SmtGates__addClause1(a, cnf, bs);
}

AL_INTERNAL void SmtBlast__addClause2(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs) {
    SmtGates__addClause2(a, b, cnf, bs);
}

AL_INTERNAL void SmtBlast__addClause3(uint32_t a, uint32_t b, uint32_t c, al_span_u32 cnf, al_span_u32 bs) {
    SmtGates__addClause3(a, b, c, cnf, bs);
}

AL_INTERNAL void SmtBlast__addClause4(uint32_t a, uint32_t b, uint32_t c, uint32_t d, al_span_u32 cnf, al_span_u32 bs) {
    SmtGates__addClause4(a, b, c, d, cnf, bs);
}

AL_INTERNAL uint32_t SmtBlast__gateAnd(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs) {
    return SmtGates__gateAnd(a, b, cnf, bs);
}

AL_INTERNAL uint32_t SmtBlast__gateOr(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs) {
    return SmtGates__gateOr(a, b, cnf, bs);
}

AL_INTERNAL uint32_t SmtBlast__gateXor(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs) {
    return SmtGates__gateXor(a, b, cnf, bs);
}

AL_INTERNAL uint32_t SmtBlast__gateEq(uint32_t a, uint32_t b, al_span_u32 cnf, al_span_u32 bs) {
    return SmtGates__gateEq(a, b, cnf, bs);
}

AL_INTERNAL uint32_t SmtBlast__gateIte(uint32_t c, uint32_t t, uint32_t e, al_span_u32 cnf, al_span_u32 bs) {
    return SmtGates__gateIte(c, t, e, cnf, bs);
}

AL_INTERNAL uint32_t SmtBlast__bvEq(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 cnf, al_span_u32 bs) {
    return SmtGates__bvEq(bitPool, aOff, bOff, w, cnf, bs);
}

AL_INTERNAL size_t SmtBlast__bvIte(al_span_u32 bitPool, uint32_t cond, size_t tOff, size_t eOff, size_t w, al_span_u32 cnf, al_span_u32 bs) {
    return SmtGates__bvIte(bitPool, cond, tOff, eOff, w, cnf, bs);
}

AL_INTERNAL size_t SmtBlast__bvAddWithCarry(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, uint32_t cin, al_span_u32 carryOut, al_span_u32 cnf, al_span_u32 bs) {
    return SmtGates__bvAddWithCarry(bitPool, aOff, bOff, w, cin, carryOut, cnf, bs);
}

AL_INTERNAL size_t SmtBlast__bvSub(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 carryOut, al_span_u32 cnf, al_span_u32 bs) {
    return SmtGates__bvSub(bitPool, aOff, bOff, w, carryOut, cnf, bs);
}

AL_INTERNAL size_t SmtBlast__bvNeg(al_span_u32 bitPool, size_t aOff, size_t w, al_span_u32 cnf, al_span_u32 bs) {
    return SmtGates__bvNeg(bitPool, aOff, w, cnf, bs);
}

AL_INTERNAL uint32_t SmtBlast__bvUlt(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 cnf, al_span_u32 bs) {
    return SmtGates__bvUlt(bitPool, aOff, bOff, w, cnf, bs);
}

AL_INTERNAL uint32_t SmtBlast__bvSlt(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 cnf, al_span_u32 bs) {
    return SmtBlastDiv__bvSlt(bitPool, aOff, bOff, w, cnf, bs);
}

AL_INTERNAL size_t SmtBlast__bvUdivRem(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, bool wantRem, al_span_u32 cnf, al_span_u32 bs) {
    return SmtBlastDiv__bvUdivRem(bitPool, aOff, bOff, w, wantRem, cnf, bs);
}

AL_INTERNAL size_t SmtBlast__bvSdivRem(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, bool wantRem, al_span_u32 cnf, al_span_u32 bs) {
    return SmtBlastDiv__bvSdivRem(bitPool, aOff, bOff, w, wantRem, cnf, bs);
}

AL_INTERNAL size_t SmtBlast__countNonZeroBits(al_span_u32 bitPool, size_t off, size_t w) {
    size_t c = 0;
    for (size_t i = 0; i < w; ++i) {
        if (bitPool.ptr[(off + i)] != 3) {
            c = (c + 1);
        }
    }
    return c;
}

AL_INTERNAL size_t SmtBlast__bvMul(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, al_span_u32 cnf, al_span_u32 bs) {
    if (w > 260) {
        bs.ptr[3] = 1;
        return 0;
    }
    const size_t aNz = SmtBlast__countNonZeroBits(bitPool, aOff, w);
    const size_t bNz = SmtBlast__countNonZeroBits(bitPool, bOff, w);
    const size_t lhsOff = (((aNz < bNz)) ? (bOff) : (aOff));
    const size_t rhsOff = (((aNz < bNz)) ? (aOff) : (bOff));
    uint32_t __al_stack_acc[264] = { 0 };
    al_span_u32 acc = { .ptr = __al_stack_acc, .count = 264u };
    for (size_t i = 0; i < w; ++i) {
        acc.ptr[i] = 3;
    }
    for (size_t i = 0; i < w; ++i) {
        const uint32_t bi = bitPool.ptr[(rhsOff + i)];
        if (bi == 3) {
            continue;
        }
        uint32_t carry = 3;
        for (size_t j = 0; j < (w - i); ++j) {
            const size_t k = (i + j);
            const uint32_t pp = SmtGates__gateAnd(bitPool.ptr[(lhsOff + j)], bi, cnf, bs);
            if ((pp == 3) && (carry == 3)) {
                continue;
            }
            const uint32_t cur = acc.ptr[k];
            const uint32_t ax = SmtGates__gateXor(cur, pp, cnf, bs);
            acc.ptr[k] = SmtGates__gateXor(ax, carry, cnf, bs);
            const uint32_t ab = SmtGates__gateAnd(cur, pp, cnf, bs);
            const uint32_t ac = SmtGates__gateAnd(ax, carry, cnf, bs);
            carry = SmtGates__gateOr(ab, ac, cnf, bs);
        }
    }
    const size_t out = SmtGates__allocBits(w, bs);
    if ((out + w) > bitPool.count) {
        bs.ptr[3] = 1;
        return 0;
    }
    for (size_t i = 0; i < w; ++i) {
        bitPool.ptr[(out + i)] = acc.ptr[i];
    }
    return out;
}

AL_INTERNAL void SmtBlast__barrelShiftStep(al_span_u32 cur, size_t w, size_t step, uint32_t sb, uint32_t dir, uint32_t fillBit, al_span_u32 cnf, al_span_u32 bs) {
    if (w > 260) {
        bs.ptr[3] = 1;
        return;
    }
    uint32_t __al_stack_nxt[264] = { 0 };
    al_span_u32 nxt = { .ptr = __al_stack_nxt, .count = 264u };
    for (size_t i = 0; i < w; ++i) {
        const uint32_t srcLit = (((dir == 0)) ? ((((i >= step)) ? (cur.ptr[(i - step)]) : (3))) : (((((i + step) < w)) ? (cur.ptr[(i + step)]) : (fillBit))));
        nxt.ptr[i] = SmtGates__gateIte(sb, srcLit, cur.ptr[i], cnf, bs);
    }
    for (size_t i = 0; i < w; ++i) {
        cur.ptr[i] = nxt.ptr[i];
    }
}

AL_INTERNAL size_t SmtBlast__bvShift(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w, uint32_t dir, al_span_u32 cnf, al_span_u32 bs) {
    if (w > 260) {
        bs.ptr[3] = 1;
        return 0;
    }
    uint32_t __al_stack_cur[264] = { 0 };
    al_span_u32 cur = { .ptr = __al_stack_cur, .count = 264u };
    for (size_t i = 0; i < w; ++i) {
        cur.ptr[i] = bitPool.ptr[(aOff + i)];
    }
    const uint32_t fillBit = (((dir == 2)) ? (bitPool.ptr[((aOff + w) - 1)]) : (3));
    size_t step = 1;
    size_t logIdx = 0;
    for (size_t _k = 0; _k < 9; ++_k) {
        if ((step >= w) || (logIdx >= w)) {
            break;
        }
        const uint32_t sb = bitPool.ptr[(bOff + logIdx)];
        if (sb != 3) {
            SmtBlast__barrelShiftStep(cur, w, step, sb, dir, fillBit, cnf, bs);
        }
        step = (step << 1);
        logIdx = (logIdx + 1);
    }
    uint32_t over = 3;
    for (size_t k = logIdx; k < w; ++k) {
        over = SmtGates__gateOr(over, bitPool.ptr[(bOff + k)], cnf, bs);
    }
    const size_t out = SmtGates__allocBits(w, bs);
    if ((out + w) > bitPool.count) {
        bs.ptr[3] = 1;
        return 0;
    }
    for (size_t i = 0; i < w; ++i) {
        bitPool.ptr[(out + i)] = SmtGates__gateIte(over, fillBit, cur.ptr[i], cnf, bs);
    }
    return out;
}

AL_INTERNAL uint32_t SmtBlastOps__nodeKind(al_span_u32 nodes, uint32_t id) {
    return nodes.ptr[(((size_t)(id)) * 6)];
}

AL_INTERNAL uint32_t SmtBlastOps__nodeSort(al_span_u32 nodes, uint32_t id) {
    return nodes.ptr[((((size_t)(id)) * 6) + 1)];
}

AL_INTERNAL uint32_t SmtBlastOps__nodeA(al_span_u32 nodes, uint32_t id) {
    return nodes.ptr[((((size_t)(id)) * 6) + 2)];
}

AL_INTERNAL uint32_t SmtBlastOps__nodeB(al_span_u32 nodes, uint32_t id) {
    return nodes.ptr[((((size_t)(id)) * 6) + 3)];
}

AL_INTERNAL uint32_t SmtBlastOps__nodeC(al_span_u32 nodes, uint32_t id) {
    return nodes.ptr[((((size_t)(id)) * 6) + 4)];
}

AL_INTERNAL uint32_t SmtBlastOps__nodeD(al_span_u32 nodes, uint32_t id) {
    return nodes.ptr[((((size_t)(id)) * 6) + 5)];
}

AL_INTERNAL size_t SmtBlastOps__ensureSymBits(uint32_t sid, uint32_t sort, al_span_u32 work, al_span_u32 bitPool, al_span_u32 bs) {
    const size_t slot = (((size_t)(bs.ptr[7])) + ((size_t)(sid)));
    if ((slot < work.count) && (work.ptr[slot] != 4294967295ULL)) {
        return ((size_t)(work.ptr[slot]));
    }
    const size_t w = (((sort == 0)) ? (1) : (((size_t)(sort))));
    const size_t off = SmtBlast__allocBits(w, bs);
    if ((off + w) > bitPool.count) {
        bs.ptr[3] = 1;
        return 0;
    }
    for (size_t i = 0; i < w; ++i) {
        bitPool.ptr[(off + i)] = SmtBlast__freshVar(bs);
    }
    if (slot < work.count) {
        work.ptr[slot] = ((uint32_t)(off));
    }
    return off;
}

AL_INTERNAL size_t SmtBlastOps__blastConst(al_span_u32 nodes, uint32_t id, al_span_u32 bitPool, al_span_u32 bs) {
    const uint32_t k = SmtBlastOps__nodeKind(nodes, id);
    const uint32_t sort = SmtBlastOps__nodeSort(nodes, id);
    if (k == 1) {
        const size_t off = SmtBlast__allocBits(1, bs);
        if (off < bitPool.count) {
            bitPool.ptr[off] = (((SmtBlastOps__nodeA(nodes, id) != 0)) ? (2) : (3));
        }
        return off;
    }
    const size_t w = ((size_t)(sort));
    const size_t off = SmtBlast__allocBits(w, bs);
    if ((off + w) > bitPool.count) {
        bs.ptr[3] = 1;
        return 0;
    }
    const uint32_t lo = SmtBlastOps__nodeA(nodes, id);
    const uint32_t hi = SmtBlastOps__nodeB(nodes, id);
    for (size_t i = 0; i < w; ++i) {
        const uint32_t bit = (((i < 32)) ? (((lo >> ((uint32_t)(i))) & 1)) : ((((i < 64)) ? (((hi >> ((uint32_t)((i - 32)))) & 1)) : (0))));
        bitPool.ptr[(off + i)] = (((bit != 0)) ? (2) : (3));
    }
    return off;
}

AL_INTERNAL size_t SmtBlastOps__blastBoolOp(uint32_t kind, al_span_usize ops, uint32_t aSort, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs) {
    const uint32_t aLit = bitPool.ptr[ops.ptr[0]];
    const uint32_t bLit = bitPool.ptr[ops.ptr[1]];
    const size_t w = (((aSort == 0)) ? (1) : (((size_t)(aSort))));
    uint32_t resLit = 3;
    switch (kind) {
        case 4:
        {
            resLit = (aLit ^ 1);
            break;
        }
        case 5:
        {
            resLit = SmtBlast__gateAnd(aLit, bLit, cnf, bs);
            break;
        }
        case 6:
        {
            resLit = SmtBlast__gateOr(aLit, bLit, cnf, bs);
            break;
        }
        case 7:
        {
            resLit = SmtBlast__gateXor(aLit, bLit, cnf, bs);
            break;
        }
        case 8:
        {
            resLit = SmtBlast__gateOr((aLit ^ 1), bLit, cnf, bs);
            break;
        }
        case 9:
        {
            resLit = SmtBlast__bvEq(bitPool, ops.ptr[0], ops.ptr[1], w, cnf, bs);
            break;
        }
        case 10:
        {
            resLit = (SmtBlast__bvEq(bitPool, ops.ptr[0], ops.ptr[1], w, cnf, bs) ^ 1);
            break;
        }
        default:
        {
            resLit = SmtBlast__gateIte(aLit, bLit, bitPool.ptr[ops.ptr[2]], cnf, bs);
            break;
        }
    }
    const size_t out = SmtBlast__allocBits(1, bs);
    if (out < bitPool.count) {
        bitPool.ptr[out] = resLit;
    }
    return out;
}

AL_INTERNAL size_t SmtBlastOps__blastBvBitwise(uint32_t kind, size_t aOff, size_t bOff, size_t w, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs) {
    const size_t out = SmtBlast__allocBits(w, bs);
    if ((out + w) > bitPool.count) {
        bs.ptr[3] = 1;
        return 0;
    }
    for (size_t i = 0; i < w; ++i) {
        const uint32_t a = bitPool.ptr[(aOff + i)];
        if (kind == 12) {
            bitPool.ptr[(out + i)] = (a ^ 1);
        } else {
            if (kind == 14) {
                bitPool.ptr[(out + i)] = SmtBlast__gateAnd(a, bitPool.ptr[(bOff + i)], cnf, bs);
            } else {
                if (kind == 15) {
                    bitPool.ptr[(out + i)] = SmtBlast__gateOr(a, bitPool.ptr[(bOff + i)], cnf, bs);
                } else {
                    bitPool.ptr[(out + i)] = SmtBlast__gateXor(a, bitPool.ptr[(bOff + i)], cnf, bs);
                }
            }
        }
    }
    return out;
}

AL_INTERNAL size_t SmtBlastOps__blastBvCmp(uint32_t kind, size_t aOff, size_t bOff, size_t w, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs) {
    uint32_t r = 3;
    switch (kind) {
        case 27:
        {
            r = SmtBlast__bvUlt(bitPool, aOff, bOff, w, cnf, bs);
            break;
        }
        case 28:
        {
            r = (SmtBlast__bvUlt(bitPool, bOff, aOff, w, cnf, bs) ^ 1);
            break;
        }
        case 29:
        {
            r = SmtBlast__bvUlt(bitPool, bOff, aOff, w, cnf, bs);
            break;
        }
        case 30:
        {
            r = (SmtBlast__bvUlt(bitPool, aOff, bOff, w, cnf, bs) ^ 1);
            break;
        }
        case 31:
        {
            r = SmtBlast__bvSlt(bitPool, aOff, bOff, w, cnf, bs);
            break;
        }
        case 32:
        {
            r = (SmtBlast__bvSlt(bitPool, bOff, aOff, w, cnf, bs) ^ 1);
            break;
        }
        case 33:
        {
            r = SmtBlast__bvSlt(bitPool, bOff, aOff, w, cnf, bs);
            break;
        }
        default:
        {
            r = (SmtBlast__bvSlt(bitPool, aOff, bOff, w, cnf, bs) ^ 1);
            break;
        }
    }
    const size_t out = SmtBlast__allocBits(1, bs);
    if (out < bitPool.count) {
        bitPool.ptr[out] = r;
    }
    return out;
}

AL_INTERNAL size_t SmtBlastOps__blastBvArith(uint32_t kind, size_t aOff, size_t bOff, size_t w, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs) {
    uint32_t __al_stack_cout[1] = { 0 };
    al_span_u32 cout = { .ptr = __al_stack_cout, .count = 1u };
    cout.ptr[0] = 0;
    switch (kind) {
        case 13:
        {
            return SmtBlast__bvNeg(bitPool, aOff, w, cnf, bs);
        }
        case 17:
        {
            return SmtBlast__bvAddWithCarry(bitPool, aOff, bOff, w, 3, cout, cnf, bs);
        }
        case 18:
        {
            return SmtBlast__bvSub(bitPool, aOff, bOff, w, cout, cnf, bs);
        }
        case 19:
        {
            return SmtBlast__bvMul(bitPool, aOff, bOff, w, cnf, bs);
        }
        case 20:
        {
            return SmtBlast__bvUdivRem(bitPool, aOff, bOff, w, false, cnf, bs);
        }
        case 21:
        {
            return SmtBlast__bvUdivRem(bitPool, aOff, bOff, w, true, cnf, bs);
        }
        case 22:
        {
            return SmtBlast__bvSdivRem(bitPool, aOff, bOff, w, false, cnf, bs);
        }
        case 23:
        {
            return SmtBlast__bvSdivRem(bitPool, aOff, bOff, w, true, cnf, bs);
        }
        default:
        {
            return SmtBlast__bvShift(bitPool, aOff, bOff, w, (kind - 24), cnf, bs);
        }
    }
}

AL_INTERNAL size_t SmtBlastOps__blastBvStruct(uint32_t kind, al_span_u32 nodes, uint32_t id, size_t aOff, size_t bOff, al_span_u32 bitPool, al_span_u32 bs) {
    const size_t outW = ((size_t)(SmtBlastOps__nodeSort(nodes, id)));
    const size_t out = SmtBlast__allocBits(outW, bs);
    if ((out + outW) > bitPool.count) {
        bs.ptr[3] = 1;
        return 0;
    }
    if (kind == 35) {
        const size_t wb = ((size_t)(SmtBlastOps__nodeSort(nodes, SmtBlastOps__nodeB(nodes, id))));
        const size_t wa = ((size_t)(SmtBlastOps__nodeSort(nodes, SmtBlastOps__nodeA(nodes, id))));
        for (size_t i = 0; i < wb; ++i) {
            bitPool.ptr[(out + i)] = bitPool.ptr[(bOff + i)];
        }
        for (size_t i = 0; i < wa; ++i) {
            bitPool.ptr[((out + wb) + i)] = bitPool.ptr[(aOff + i)];
        }
        return out;
    }
    if (kind == 36) {
        const size_t lo = ((size_t)(SmtBlastOps__nodeD(nodes, id)));
        for (size_t i = 0; i < outW; ++i) {
            bitPool.ptr[(out + i)] = bitPool.ptr[((aOff + lo) + i)];
        }
        return out;
    }
    const size_t aw = ((size_t)(SmtBlastOps__nodeSort(nodes, SmtBlastOps__nodeA(nodes, id))));
    const uint32_t fill = ((((kind == 38) && (aw > 0))) ? (bitPool.ptr[((aOff + aw) - 1)]) : (3));
    for (size_t i = 0; i < outW; ++i) {
        bitPool.ptr[(out + i)] = (((i < aw)) ? (bitPool.ptr[(aOff + i)]) : (fill));
    }
    return out;
}

AL_INTERNAL bool SmtBlastOps__bitsAreDistinctConst(al_span_u32 bitPool, size_t aOff, size_t bOff, size_t w) {
    for (size_t i = 0; i < w; ++i) {
        const uint32_t a = bitPool.ptr[(aOff + i)];
        const uint32_t b = bitPool.ptr[(bOff + i)];
        if (((a == 2) && (b == 3)) || ((a == 3) && (b == 2))) {
            return true;
        }
    }
    return false;
}

AL_INTERNAL void SmtBlastOps__emitArrayAckermann(al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs) {
    const size_t rc = ((size_t)(bs.ptr[4]));
    const size_t rBase = ((size_t)(bs.ptr[8]));
    for (size_t i = 0; i < rc; ++i) {
        for (size_t j = (i + 1); j < rc; ++j) {
            const size_t bi = (rBase + (i * 5));
            const size_t bj = (rBase + (j * 5));
            if ((work.ptr[bi] == work.ptr[bj]) && (work.ptr[(bi + 2)] == work.ptr[(bj + 2)])) {
                const size_t aOff = ((size_t)(work.ptr[(bi + 1)]));
                const size_t bOff = ((size_t)(work.ptr[(bj + 1)]));
                const size_t idxW = ((size_t)(work.ptr[(bi + 2)]));
                if (SmtBlastOps__bitsAreDistinctConst(bitPool, aOff, bOff, idxW)) {
                    continue;
                }
                const uint32_t idxEq = SmtBlast__bvEq(bitPool, aOff, bOff, idxW, cnf, bs);
                const uint32_t valEq = SmtBlast__bvEq(bitPool, ((size_t)(work.ptr[(bi + 3)])), ((size_t)(work.ptr[(bj + 3)])), ((size_t)(work.ptr[(bi + 4)])), cnf, bs);
                SmtBlast__addClause2((idxEq ^ 1), valEq, cnf, bs);
            }
        }
    }
}

AL_INTERNAL void SmtBlastOps__emitUfAckermann(al_span_u32 nodes, al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs) {
    const size_t uc = ((size_t)(bs.ptr[5]));
    const size_t uBase = ((size_t)(bs.ptr[9]));
    const size_t mBase = ((size_t)(bs.ptr[6]));
    const size_t aBase = ((size_t)(bs.ptr[10]));
    for (size_t i = 0; i < uc; ++i) {
        for (size_t j = (i + 1); j < uc; ++j) {
            const size_t bi = (uBase + (i * 4));
            const size_t bj = (uBase + (j * 4));
            const uint32_t ni = work.ptr[bi];
            const uint32_t nj = work.ptr[bj];
            const size_t argc = ((size_t)(SmtBlastOps__nodeC(nodes, ni)));
            if ((work.ptr[(bi + 3)] == work.ptr[(bj + 3)]) && (argc == ((size_t)(SmtBlastOps__nodeC(nodes, nj))))) {
                uint32_t allEq = 2;
                const size_t si = (aBase + ((size_t)(SmtBlastOps__nodeB(nodes, ni))));
                const size_t sj = (aBase + ((size_t)(SmtBlastOps__nodeB(nodes, nj))));
                for (size_t k = 0; k < argc; ++k) {
                    const uint32_t ai = work.ptr[(si + k)];
                    const uint32_t aj = work.ptr[(sj + k)];
                    const uint32_t aw = SmtBlastOps__nodeSort(nodes, ai);
                    const uint32_t eq = SmtBlast__bvEq(bitPool, ((size_t)(work.ptr[(mBase + ((size_t)(ai)))])), ((size_t)(work.ptr[(mBase + ((size_t)(aj)))])), (((aw == 0)) ? (1) : (((size_t)(aw)))), cnf, bs);
                    allEq = SmtBlast__gateAnd(allEq, eq, cnf, bs);
                }
                const uint32_t valEq = SmtBlast__bvEq(bitPool, ((size_t)(work.ptr[(bi + 1)])), ((size_t)(work.ptr[(bj + 1)])), ((size_t)(work.ptr[(bi + 2)])), cnf, bs);
                SmtBlast__addClause2((allEq ^ 1), valEq, cnf, bs);
            }
        }
    }
}

AL_INTERNAL bool SmtBlastOps__evalBitValue(al_span_u8 satVals, uint32_t lit) {
    const size_t v = ((size_t)((lit >> 1)));
    return ((v < satVals.count) && (satVals.ptr[v] == ((((lit & 1) == 0)) ? (1) : (2))));
}

AL_INTERNAL void SmtBlastOps__extractModel(al_span_u32 syms, size_t symCount, al_span_u32 work, size_t symBitsBase, al_span_u32 bitPool, al_span_u8 satVals, al_span_u64 outModelVals) {
    for (size_t sid = 0; sid < symCount; ++sid) {
        if (sid >= outModelVals.count) {
            break;
        }
        const uint32_t off = work.ptr[(symBitsBase + sid)];
        const uint32_t sort = syms.ptr[((sid * 4) + 2)];
        if ((off == 4294967295ULL) || (sort >= 65536)) {
            outModelVals.ptr[sid] = 0;
            continue;
        }
        const size_t w = (((sort == 0)) ? (1) : ((((sort > 64)) ? (64) : (((size_t)(sort))))));
        uint64_t val = 0;
        for (size_t i = 0; i < w; ++i) {
            if (SmtBlastOps__evalBitValue(satVals, bitPool.ptr[(((size_t)(off)) + i)])) {
                val = (val | (1 << ((uint64_t)(i))));
            }
        }
        outModelVals.ptr[sid] = val;
    }
}

AL_INTERNAL size_t SmtBlastDag__recordBaseArrayRead(uint32_t arrSymId, size_t idxOff, size_t idxW, size_t elemW, al_span_u32 work, al_span_u32 bitPool, al_span_u32 bs) {
    const size_t resOff = SmtBlast__allocBits(elemW, bs);
    if ((resOff + elemW) > bitPool.count) {
        bs.ptr[3] = 1;
        return 0;
    }
    for (size_t i = 0; i < elemW; ++i) {
        bitPool.ptr[(resOff + i)] = SmtBlast__freshVar(bs);
    }
    const size_t rIdx = ((size_t)(bs.ptr[4]));
    const size_t base = (((size_t)(bs.ptr[8])) + (rIdx * 5));
    if ((base + 5) <= work.count) {
        work.ptr[base] = arrSymId;
        work.ptr[(base + 1)] = ((uint32_t)(idxOff));
        work.ptr[(base + 2)] = ((uint32_t)(idxW));
        work.ptr[(base + 3)] = ((uint32_t)(resOff));
        work.ptr[(base + 4)] = ((uint32_t)(elemW));
        bs.ptr[4] = ((uint32_t)((rIdx + 1)));
    }
    return resOff;
}

AL_INTERNAL size_t SmtBlastDag__blastSelect(al_span_u32 nodes, uint32_t arrNode, size_t idxOff, al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs, uint32_t depth) {
    if ((depth > 128) || (bs.ptr[3] != 0)) {
        bs.ptr[3] = 1;
        return 0;
    }
    const uint32_t ak = SmtBlastOps__nodeKind(nodes, arrNode);
    if (ak == 3) {
        const size_t aliasSlot = (((size_t)(bs.ptr[7])) + ((size_t)(SmtBlastOps__nodeA(nodes, arrNode))));
        if ((aliasSlot < work.count) && (work.ptr[aliasSlot] != 4294967295ULL)) {
            return SmtBlastDag__blastSelect(nodes, work.ptr[aliasSlot], idxOff, work, bitPool, cnf, bs, (depth + 1));
        }
    }
    if (ak == 42) {
        return SmtBlastDag__blastNode(nodes, SmtBlastOps__nodeA(nodes, arrNode), work, bitPool, cnf, bs, (depth + 1));
    }
    const uint32_t arrSort = SmtBlastOps__nodeSort(nodes, arrNode);
    const size_t idxW = ((size_t)(((arrSort >> 8) & 255)));
    const size_t elemW = ((size_t)((arrSort & 255)));
    if (ak == 40) {
        const size_t wIdxOff = SmtBlastDag__blastNode(nodes, SmtBlastOps__nodeB(nodes, arrNode), work, bitPool, cnf, bs, (depth + 1));
        const size_t wValOff = SmtBlastDag__blastNode(nodes, SmtBlastOps__nodeC(nodes, arrNode), work, bitPool, cnf, bs, (depth + 1));
        const uint32_t sameIdx = SmtBlast__bvEq(bitPool, wIdxOff, idxOff, idxW, cnf, bs);
        if (sameIdx == 2) {
            return wValOff;
        }
        const size_t prevOff = SmtBlastDag__blastSelect(nodes, SmtBlastOps__nodeA(nodes, arrNode), idxOff, work, bitPool, cnf, bs, (depth + 1));
        return SmtBlast__bvIte(bitPool, sameIdx, wValOff, prevOff, elemW, cnf, bs);
    }
    if (ak == 11) {
        const size_t cOff = SmtBlastDag__blastNode(nodes, SmtBlastOps__nodeA(nodes, arrNode), work, bitPool, cnf, bs, (depth + 1));
        const size_t tOff = SmtBlastDag__blastSelect(nodes, SmtBlastOps__nodeB(nodes, arrNode), idxOff, work, bitPool, cnf, bs, (depth + 1));
        const size_t eOff = SmtBlastDag__blastSelect(nodes, SmtBlastOps__nodeC(nodes, arrNode), idxOff, work, bitPool, cnf, bs, (depth + 1));
        return SmtBlast__bvIte(bitPool, bitPool.ptr[cOff], tOff, eOff, elemW, cnf, bs);
    }
    return SmtBlastDag__recordBaseArrayRead(SmtBlastOps__nodeA(nodes, arrNode), idxOff, idxW, elemW, work, bitPool, bs);
}

AL_INTERNAL size_t SmtBlastDag__blastUfNode(al_span_u32 nodes, uint32_t id, al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs, uint32_t depth) {
    const size_t argBase = (((size_t)(bs.ptr[10])) + ((size_t)(SmtBlastOps__nodeB(nodes, id))));
    const size_t argc = ((size_t)(SmtBlastOps__nodeC(nodes, id)));
    for (size_t i = 0; i < argc; ++i) {
        const uint32_t argNode = work.ptr[(argBase + i)];
        const size_t _a = SmtBlastDag__blastNode(nodes, argNode, work, bitPool, cnf, bs, (depth + 1));
        (void)_a;
    }
    const uint32_t retSort = SmtBlastOps__nodeSort(nodes, id);
    const size_t w = (((retSort == 0)) ? (1) : (((size_t)(retSort))));
    const size_t resOff = SmtBlast__allocBits(w, bs);
    if ((resOff + w) > bitPool.count) {
        bs.ptr[3] = 1;
        return 0;
    }
    for (size_t i = 0; i < w; ++i) {
        bitPool.ptr[(resOff + i)] = SmtBlast__freshVar(bs);
    }
    const size_t uIdx = ((size_t)(bs.ptr[5]));
    const size_t base = (((size_t)(bs.ptr[9])) + (uIdx * 4));
    if ((base + 4) <= work.count) {
        work.ptr[base] = id;
        work.ptr[(base + 1)] = ((uint32_t)(resOff));
        work.ptr[(base + 2)] = ((uint32_t)(w));
        work.ptr[(base + 3)] = SmtBlastOps__nodeA(nodes, id);
        bs.ptr[5] = ((uint32_t)((uIdx + 1)));
    }
    return resOff;
}

AL_INTERNAL bool SmtBlastDag__isBitwiseKind(uint32_t k) {
    return ((((k == 12) || (k == 14)) || (k == 15)) || (k == 16));
}

AL_INTERNAL size_t SmtBlastDag__blastCompound(al_span_u32 nodes, uint32_t id, al_span_usize ops, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs) {
    const uint32_t kind = SmtBlastOps__nodeKind(nodes, id);
    const uint32_t sort = SmtBlastOps__nodeSort(nodes, id);
    if (((kind == 11) && (sort > 0)) && (sort < 65536)) {
        return SmtBlast__bvIte(bitPool, bitPool.ptr[ops.ptr[0]], ops.ptr[1], ops.ptr[2], ((size_t)(sort)), cnf, bs);
    }
    if (kind <= 11) {
        const uint32_t aSort = SmtBlastOps__nodeSort(nodes, SmtBlastOps__nodeA(nodes, id));
        return SmtBlastOps__blastBoolOp(kind, ops, aSort, bitPool, cnf, bs);
    }
    if (SmtBlastDag__isBitwiseKind(kind)) {
        return SmtBlastOps__blastBvBitwise(kind, ops.ptr[0], ops.ptr[1], ((size_t)(sort)), bitPool, cnf, bs);
    }
    if (kind <= 26) {
        return SmtBlastOps__blastBvArith(kind, ops.ptr[0], ops.ptr[1], ((size_t)(sort)), bitPool, cnf, bs);
    }
    if (kind <= 34) {
        const size_t aw = ((size_t)(SmtBlastOps__nodeSort(nodes, SmtBlastOps__nodeA(nodes, id))));
        return SmtBlastOps__blastBvCmp(kind, ops.ptr[0], ops.ptr[1], aw, bitPool, cnf, bs);
    }
    return SmtBlastOps__blastBvStruct(kind, nodes, id, ops.ptr[0], ops.ptr[1], bitPool, bs);
}

AL_INTERNAL bool SmtBlastDag__hasSecondOperand(uint32_t kind) {
    return ((((((kind != 4) && (kind != 12)) && (kind != 13)) && (kind != 36)) && (kind != 37)) && (kind != 38));
}

AL_INTERNAL size_t SmtBlastDag__blastOperatorNode(al_span_u32 nodes, uint32_t id, uint32_t kind, al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs, uint32_t depth) {
    size_t __al_stack_ops[3] = { 0 };
    al_span_usize ops = { .ptr = __al_stack_ops, .count = 3u };
    ops.ptr[0] = 0;
    ops.ptr[1] = 0;
    ops.ptr[2] = 0;
    ops.ptr[0] = SmtBlastDag__blastNode(nodes, SmtBlastOps__nodeA(nodes, id), work, bitPool, cnf, bs, (depth + 1));
    if (SmtBlastDag__hasSecondOperand(kind)) {
        ops.ptr[1] = SmtBlastDag__blastNode(nodes, SmtBlastOps__nodeB(nodes, id), work, bitPool, cnf, bs, (depth + 1));
    }
    if (kind == 11) {
        ops.ptr[2] = SmtBlastDag__blastNode(nodes, SmtBlastOps__nodeC(nodes, id), work, bitPool, cnf, bs, (depth + 1));
    }
    return SmtBlastDag__blastCompound(nodes, id, ops, bitPool, cnf, bs);
}

AL_INTERNAL size_t SmtBlastDag__blastNode(al_span_u32 nodes, uint32_t id, al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs, uint32_t depth) {
    const size_t memoSlot = (((size_t)(bs.ptr[6])) + ((size_t)(id)));
    if (((bs.ptr[3] != 0) || (depth > 256)) || (memoSlot >= work.count)) {
        bs.ptr[3] = 1;
        return 0;
    }
    if (work.ptr[memoSlot] != 4294967295ULL) {
        return ((size_t)(work.ptr[memoSlot]));
    }
    const uint32_t kind = SmtBlastOps__nodeKind(nodes, id);
    size_t resOff = 0;
    if ((kind == 1) || (kind == 2)) {
        resOff = SmtBlastOps__blastConst(nodes, id, bitPool, bs);
    } else {
        if (kind == 3) {
            resOff = SmtBlastOps__ensureSymBits(SmtBlastOps__nodeA(nodes, id), SmtBlastOps__nodeSort(nodes, id), work, bitPool, bs);
        } else {
            if (kind == 39) {
                const size_t idxOff = SmtBlastDag__blastNode(nodes, SmtBlastOps__nodeB(nodes, id), work, bitPool, cnf, bs, (depth + 1));
                resOff = SmtBlastDag__blastSelect(nodes, SmtBlastOps__nodeA(nodes, id), idxOff, work, bitPool, cnf, bs, (depth + 1));
            } else {
                if (kind == 41) {
                    resOff = SmtBlastDag__blastUfNode(nodes, id, work, bitPool, cnf, bs, depth);
                } else {
                    resOff = SmtBlastDag__blastOperatorNode(nodes, id, kind, work, bitPool, cnf, bs, depth);
                }
            }
        }
    }
    work.ptr[memoSlot] = ((uint32_t)(resOff));
    return resOff;
}

AL_INTERNAL uint32_t SmtSolver__solveBlastedCnf(al_span_u32 cnf, al_span_u32 syms, size_t symCount, al_span_u32 work, al_span_u32 bitPool, al_span_u32 bs, uint32_t maxConflicts, bool certifyRup, al_span_u64 outModelVals, al_span_u32 outStats) {
    const size_t numVars = ((size_t)(bs.ptr[0]));
    const size_t cnfLen = ((size_t)(bs.ptr[1]));
    al_span_u8 satVals = al_heap_alloc_u8((size_t)((numVars + 4)));
    al_span_u32 rupBuf = al_heap_alloc_u32((size_t)(((certifyRup) ? (524288) : (16))));
    size_t __al_stack_rupLen[1] = { 0 };
    al_span_usize rupLen = { .ptr = __al_stack_rupLen, .count = 1u };
    rupLen.ptr[0] = 0;
    const uint32_t r = CdclEngine__solveWithRup(cnf, cnfLen, numVars, maxConflicts, satVals, rupBuf, rupLen);
    if (outStats.count >= 4) {
        outStats.ptr[0] = ((uint32_t)(numVars));
        outStats.ptr[1] = ((uint32_t)(rupLen.ptr[0]));
        outStats.ptr[2] = ((uint32_t)(symCount));
        outStats.ptr[3] = ((uint32_t)(cnfLen));
    } else {
        if (outStats.count >= 2) {
            outStats.ptr[0] = ((uint32_t)(numVars));
            outStats.ptr[1] = ((uint32_t)(rupLen.ptr[0]));
        }
    }
    if (r == 1) {
        SmtBlastOps__extractModel(syms, symCount, work, ((size_t)(bs.ptr[7])), bitPool, satVals, outModelVals);
        { const uint32_t __al_ret = 1;
            free((satVals).ptr);
            free((rupBuf).ptr);
            return __al_ret; }
    }
    if ((r == 0) && certifyRup) {
        { const uint32_t __al_ret = ((RupChecker__verifyUnsat(cnf, cnfLen, rupBuf, rupLen.ptr[0], numVars)) ? (0) : (3));
            free((satVals).ptr);
            free((rupBuf).ptr);
            return __al_ret; }
    }
    { const uint32_t __al_ret = r;
        free((satVals).ptr);
        free((rupBuf).ptr);
        return __al_ret; }
}

AL_INTERNAL bool SmtSolver__tryRegisterAlias(al_span_u32 nodes, uint32_t id, al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs) {
    if (SmtBlastOps__nodeKind(nodes, id) != 9) {
        return false;
    }
    const uint32_t lhs = SmtBlastOps__nodeA(nodes, id);
    const uint32_t rhs = SmtBlastOps__nodeB(nodes, id);
    uint32_t varNode = 4294967295ULL;
    uint32_t valNode = 4294967295ULL;
    if (SmtBlastOps__nodeKind(nodes, lhs) == 3) {
        varNode = lhs;
        valNode = rhs;
    } else {
        if (SmtBlastOps__nodeKind(nodes, rhs) == 3) {
            varNode = rhs;
            valNode = lhs;
        } else {
            return false;
        }
    }
    const size_t sid = ((size_t)(SmtBlastOps__nodeA(nodes, varNode)));
    const size_t slot = (((size_t)(bs.ptr[7])) + sid);
    if ((slot >= work.count) || (work.ptr[slot] != 4294967295ULL)) {
        return false;
    }
    const uint32_t aSort = SmtBlastOps__nodeSort(nodes, varNode);
    if (aSort >= 65536) {
        work.ptr[slot] = valNode;
        return true;
    }
    const size_t rhsOff = SmtBlastDag__blastNode(nodes, valNode, work, bitPool, cnf, bs, 0);
    if ((bs.ptr[3] == 0) && (work.ptr[slot] == 4294967295ULL)) {
        work.ptr[slot] = ((uint32_t)(rhsOff));
        return true;
    }
    return false;
}

AL_INTERNAL bool SmtSolver__assertNegatedRoot(al_span_u32 nodes, uint32_t inner, al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs, uint32_t depth) {
    const uint32_t ik = SmtBlastOps__nodeKind(nodes, inner);
    if (ik == 8) {
        SmtSolver__assertRoot(nodes, SmtBlastOps__nodeA(nodes, inner), work, bitPool, cnf, bs, (depth + 1));
        const size_t bOff = SmtBlastDag__blastNode(nodes, SmtBlastOps__nodeB(nodes, inner), work, bitPool, cnf, bs, 0);
        if (bs.ptr[3] == 0) {
            SmtBlast__addClause1((bitPool.ptr[bOff] ^ 1), cnf, bs);
        }
        return true;
    }
    if (ik == 6) {
        const size_t aOff = SmtBlastDag__blastNode(nodes, SmtBlastOps__nodeA(nodes, inner), work, bitPool, cnf, bs, 0);
        const size_t bOff = SmtBlastDag__blastNode(nodes, SmtBlastOps__nodeB(nodes, inner), work, bitPool, cnf, bs, 0);
        if (bs.ptr[3] == 0) {
            SmtBlast__addClause1((bitPool.ptr[aOff] ^ 1), cnf, bs);
            SmtBlast__addClause1((bitPool.ptr[bOff] ^ 1), cnf, bs);
        }
        return true;
    }
    return false;
}

AL_INTERNAL void SmtSolver__assertRoot(al_span_u32 nodes, uint32_t id, al_span_u32 work, al_span_u32 bitPool, al_span_u32 cnf, al_span_u32 bs, uint32_t depth) {
    if ((bs.ptr[3] != 0) || (depth > 64)) {
        return;
    }
    const uint32_t kind = SmtBlastOps__nodeKind(nodes, id);
    if (kind == 5) {
        SmtSolver__assertRoot(nodes, SmtBlastOps__nodeA(nodes, id), work, bitPool, cnf, bs, (depth + 1));
        SmtSolver__assertRoot(nodes, SmtBlastOps__nodeB(nodes, id), work, bitPool, cnf, bs, (depth + 1));
        return;
    }
    if ((kind == 4) && SmtSolver__assertNegatedRoot(nodes, SmtBlastOps__nodeA(nodes, id), work, bitPool, cnf, bs, depth)) {
        return;
    }
    if (SmtSolver__tryRegisterAlias(nodes, id, work, bitPool, cnf, bs)) {
        return;
    }
    const size_t rootOff = SmtBlastDag__blastNode(nodes, id, work, bitPool, cnf, bs, 0);
    if (bs.ptr[3] == 0) {
        SmtBlast__addClause1(bitPool.ptr[rootOff], cnf, bs);
    }
}

AL_INTERNAL uint32_t SmtSolver__blastAndSolve(al_span_u32 nodes, al_span_u32 argsPool, al_span_u32 syms, al_span_u32 asserts, al_span_u32 pSt, uint32_t maxConflicts, bool certifyRup, al_span_u64 outModelVals, al_span_u32 outStats) {
    const size_t nodeCount = ((size_t)(pSt.ptr[0]));
    const size_t symCount = ((size_t)(pSt.ptr[1]));
    const size_t assertCount = ((size_t)(pSt.ptr[2]));
    const size_t argsCount = ((size_t)(pSt.ptr[3]));
    const size_t memoBase = 0;
    const size_t symBitsBase = (nodeCount + 4);
    const size_t arrBase = ((symBitsBase + symCount) + 4);
    const size_t ufBase = (arrBase + 2048);
    const size_t argsBase = (ufBase + 2048);
    al_span_u32 work = al_heap_alloc_u32((size_t)(((argsBase + argsCount) + 16)));
    al_span_u32 bitPool = al_heap_alloc_u32((size_t)(524288));
    al_span_u32 cnf = al_heap_alloc_u32((size_t)(2097152));
    for (size_t i = 0; i < arrBase; ++i) {
        work.ptr[i] = 4294967295ULL;
    }
    for (size_t i = 0; i < argsCount; ++i) {
        work.ptr[(argsBase + i)] = argsPool.ptr[i];
    }
    uint32_t __al_stack_bs[11] = { 0 };
    al_span_u32 bs = { .ptr = __al_stack_bs, .count = 11u };
    bs.ptr[0] = 1;
    bs.ptr[1] = 0;
    bs.ptr[2] = 0;
    bs.ptr[3] = 0;
    bs.ptr[4] = 0;
    bs.ptr[5] = 0;
    bs.ptr[6] = ((uint32_t)(memoBase));
    bs.ptr[7] = ((uint32_t)(symBitsBase));
    bs.ptr[8] = ((uint32_t)(arrBase));
    bs.ptr[9] = ((uint32_t)(ufBase));
    bs.ptr[10] = ((uint32_t)(argsBase));
    SmtBlast__addClause1(2, cnf, bs);
    for (size_t i = 0; i < assertCount; ++i) {
        SmtSolver__assertRoot(nodes, asserts.ptr[i], work, bitPool, cnf, bs, 0);
        if (bs.ptr[3] != 0) {
            { const uint32_t __al_ret = 2;
                free((work).ptr);
                free((bitPool).ptr);
                free((cnf).ptr);
                return __al_ret; }
        }
    }
    SmtBlastOps__emitArrayAckermann(work, bitPool, cnf, bs);
    SmtBlastOps__emitUfAckermann(nodes, work, bitPool, cnf, bs);
    if (bs.ptr[3] != 0) {
        { const uint32_t __al_ret = 2;
            free((work).ptr);
            free((bitPool).ptr);
            free((cnf).ptr);
            return __al_ret; }
    }
    { const uint32_t __al_ret = SmtSolver__solveBlastedCnf(cnf, syms, symCount, work, bitPool, bs, maxConflicts, certifyRup, outModelVals, outStats);
        free((work).ptr);
        free((bitPool).ptr);
        free((cnf).ptr);
        return __al_ret; }
}

AL_INTERNAL void SmtSolver__copySymMeta(al_span_u32 syms, size_t symCount, al_span_u32 outSymMeta) {
    for (size_t i = 0; i < symCount; ++i) {
        const size_t sBase = (i * 4);
        const size_t dBase = (i * 3);
        if (((dBase + 3) > outSymMeta.count) || ((sBase + 3) >= syms.count)) {
            break;
        }
        outSymMeta.ptr[dBase] = syms.ptr[sBase];
        outSymMeta.ptr[(dBase + 1)] = syms.ptr[(sBase + 1)];
        outSymMeta.ptr[(dBase + 2)] = syms.ptr[(sBase + 2)];
    }
}

AL_INTERNAL uint32_t SmtSolver__checkScriptWithMeta(al_span_u8 src, size_t srcLen, uint32_t maxConflicts, bool certifyRup, al_span_u64 outModelVals, al_span_u32 outSymMeta, al_span_u32 outStats) {
    al_span_u32 syms = al_heap_alloc_u32((size_t)(4096));
    al_span_u32 symVal = al_heap_alloc_u32((size_t)(1024));
    al_span_u32 nodes = al_heap_alloc_u32((size_t)(65536));
    al_span_u32 argsPool = al_heap_alloc_u32((size_t)(8192));
    al_span_u32 asserts = al_heap_alloc_u32((size_t)(2048));
    uint32_t __al_stack_pSt[5] = { 0 };
    al_span_u32 pSt = { .ptr = __al_stack_pSt, .count = 5u };
    pSt.ptr[0] = 0;
    pSt.ptr[1] = 0;
    pSt.ptr[2] = 0;
    pSt.ptr[3] = 0;
    pSt.ptr[4] = 0;
    if ((!(SmtParser__parseScript(src, srcLen, syms, symVal, nodes, argsPool, asserts, pSt)))) {
        { const uint32_t __al_ret = 2;
            free((syms).ptr);
            free((symVal).ptr);
            free((nodes).ptr);
            free((argsPool).ptr);
            free((asserts).ptr);
            return __al_ret; }
    }
    SmtSolver__copySymMeta(syms, ((size_t)(pSt.ptr[1])), outSymMeta);
    { const uint32_t __al_ret = SmtSolver__blastAndSolve(nodes, argsPool, syms, asserts, pSt, maxConflicts, certifyRup, outModelVals, outStats);
        free((syms).ptr);
        free((symVal).ptr);
        free((nodes).ptr);
        free((argsPool).ptr);
        free((asserts).ptr);
        return __al_ret; }
}

AL_INTERNAL uint32_t SmtSolver__checkScript(al_span_u8 src, size_t srcLen, uint32_t maxConflicts, bool certifyRup, al_span_u64 outModelVals, al_span_u32 outStats) {
    uint32_t __al_stack_dummyMeta[4] = { 0 };
    al_span_u32 dummyMeta = { .ptr = __al_stack_dummyMeta, .count = 4u };
    return SmtSolver__checkScriptWithMeta(src, srcLen, maxConflicts, certifyRup, outModelVals, dummyMeta, outStats);
}

uint32_t al_smt_check_certified(al_span_u8 src, size_t srcLen, uint32_t maxConflicts, uint32_t certifyRup, al_span_u64 outModelVals, al_span_u32 outSymMeta, al_span_u32 outStats) {
    return SmtSolver__checkScriptWithMeta(src, srcLen, maxConflicts, (certifyRup != 0), outModelVals, outSymMeta, outStats);
}

AL_INTERNAL bool WeakMemoryAxioms__hasAcquire(uint32_t ord) {
    return ((((ord == 1) || (ord == 3)) || (ord == 4)) || (ord == 5));
}

AL_INTERNAL bool WeakMemoryAxioms__hasRelease(uint32_t ord) {
    return (((ord == 2) || (ord == 3)) || (ord == 4));
}

AL_INTERNAL bool WeakMemoryAxioms__isRead(uint32_t kind) {
    return ((kind == 0) || (kind == 3));
}

AL_INTERNAL bool WeakMemoryAxioms__isWrite(uint32_t kind) {
    return ((kind == 1) || (kind == 3));
}

AL_INTERNAL bool WeakMemoryAxioms__isScEvent(al_span_u32 ev, size_t idx) {
    return (ev.ptr[((idx * 6) + 3)] == 4);
}

AL_INTERNAL bool WeakMemoryAxioms__closureAcyclic(al_span_u8 mat, size_t n) {
    for (size_t k = 0; k < n; ++k) {
        const size_t kRow = (k * n);
        for (size_t i = 0; i < n; ++i) {
            if (mat.ptr[((i * n) + k)] == 0) {
                continue;
            }
            const size_t iRow = (i * n);
            for (size_t j = 0; j < n; ++j) {
                if (mat.ptr[(kRow + j)] != 0) {
                    mat.ptr[(iRow + j)] = 1;
                }
            }
        }
    }
    for (size_t i = 0; i < n; ++i) {
        if (mat.ptr[((i * n) + i)] != 0) {
            return false;
        }
    }
    return true;
}

AL_INTERNAL bool WeakMemoryAxioms__hasAdjacentFence(al_span_u32 ev, size_t n, size_t idx, bool before, bool wantRelease) {
    const uint32_t tid = ev.ptr[(idx * 6)];
    if (tid == 4294967295ULL) {
        return false;
    }
    for (size_t j = 0; j < n; ++j) {
        if ((ev.ptr[(j * 6)] != tid) || (ev.ptr[((j * 6) + 1)] != 2)) {
            continue;
        }
        const uint32_t ord = ev.ptr[((j * 6) + 3)];
        const bool okOrd = ((wantRelease) ? (WeakMemoryAxioms__hasRelease(ord)) : (WeakMemoryAxioms__hasAcquire(ord)));
        if (okOrd && ((before && (j < idx)) || ((!(before)) && (j > idx)))) {
            return true;
        }
    }
    return false;
}

AL_INTERNAL void WeakMemoryAxioms__addPoEdges(al_span_u32 ev, size_t n, al_span_u8 poRf, al_span_u8 hb) {
    const size_t nn = (n * n);
    for (size_t k = 0; k < nn; ++k) {
        poRf.ptr[k] = 0;
        hb.ptr[k] = 0;
    }
    for (size_t i = 0; i < n; ++i) {
        const uint32_t ti = ev.ptr[(i * 6)];
        for (size_t j = 0; j < n; ++j) {
            const uint32_t tj = ev.ptr[(j * 6)];
            if (((ti == 4294967295ULL) && (tj != 4294967295ULL)) || (((ti != 4294967295ULL) && (ti == tj)) && (i < j))) {
                poRf.ptr[((i * n) + j)] = 1;
                hb.ptr[((i * n) + j)] = 1;
            }
        }
    }
}

AL_INTERNAL bool WeakMemoryAxioms__buildPoRfAndHb(al_span_u32 ev, size_t n, al_span_u32 rf, al_span_u8 poRf, al_span_u8 hb) {
    WeakMemoryAxioms__addPoEdges(ev, n, poRf, hb);
    for (size_t r = 0; r < n; ++r) {
        if ((!(WeakMemoryAxioms__isRead(ev.ptr[((r * 6) + 1)])))) {
            continue;
        }
        const size_t w = ((size_t)(rf.ptr[r]));
        if (w >= n) {
            return false;
        }
        poRf.ptr[((w * n) + r)] = 1;
        const bool wRel = (WeakMemoryAxioms__hasRelease(ev.ptr[((w * 6) + 3)]) || WeakMemoryAxioms__hasAdjacentFence(ev, n, w, true, true));
        const bool rAcq = (WeakMemoryAxioms__hasAcquire(ev.ptr[((r * 6) + 3)]) || WeakMemoryAxioms__hasAdjacentFence(ev, n, r, false, false));
        if (wRel && rAcq) {
            hb.ptr[((w * n) + r)] = 1;
        }
    }
    return (WeakMemoryAxioms__closureAcyclic(poRf, n) && WeakMemoryAxioms__closureAcyclic(hb, n));
}

AL_INTERNAL bool WeakMemoryAxioms__checkCoWW(al_span_u32 ev, size_t n, al_span_u32 coRank, al_span_u8 hb, al_span_u8 coMat) {
    for (size_t w1 = 0; w1 < n; ++w1) {
        if ((!(WeakMemoryAxioms__isWrite(ev.ptr[((w1 * 6) + 1)])))) {
            continue;
        }
        const uint32_t loc = ev.ptr[((w1 * 6) + 2)];
        const uint32_t r1 = coRank.ptr[w1];
        for (size_t w2 = 0; w2 < n; ++w2) {
            if (((w1 == w2) || (!(WeakMemoryAxioms__isWrite(ev.ptr[((w2 * 6) + 1)])))) || (ev.ptr[((w2 * 6) + 2)] != loc)) {
                continue;
            }
            if (r1 < coRank.ptr[w2]) {
                coMat.ptr[((w1 * n) + w2)] = 1;
                if (hb.ptr[((w2 * n) + w1)] != 0) {
                    return false;
                }
            }
        }
    }
    return true;
}

AL_INTERNAL bool WeakMemoryAxioms__checkCoRR(al_span_u32 ev, size_t n, size_t r, uint32_t loc, uint32_t rwRank, al_span_u32 rf, al_span_u32 coRank, al_span_u8 hb) {
    for (size_t r2 = 0; r2 < n; ++r2) {
        if ((((r2 != r) && WeakMemoryAxioms__isRead(ev.ptr[((r2 * 6) + 1)])) && (ev.ptr[((r2 * 6) + 2)] == loc)) && (hb.ptr[((r * n) + r2)] != 0)) {
            if (coRank.ptr[((size_t)(rf.ptr[r2]))] < rwRank) {
                return false;
            }
        }
    }
    return true;
}

AL_INTERNAL bool WeakMemoryAxioms__checkReadCoherence(al_span_u32 ev, size_t n, size_t r, al_span_u32 rf, al_span_u32 coRank, al_span_u8 hb, al_span_u8 frMat) {
    const uint32_t loc = ev.ptr[((r * 6) + 2)];
    const uint32_t rwRank = coRank.ptr[((size_t)(rf.ptr[r]))];
    if ((ev.ptr[((r * 6) + 1)] == 3) && (coRank.ptr[r] != (rwRank + 1))) {
        return false;
    }
    for (size_t w2 = 0; w2 < n; ++w2) {
        if ((!(WeakMemoryAxioms__isWrite(ev.ptr[((w2 * 6) + 1)]))) || (ev.ptr[((w2 * 6) + 2)] != loc)) {
            continue;
        }
        const uint32_t w2Rank = coRank.ptr[w2];
        if (((hb.ptr[((w2 * n) + r)] != 0) && (w2Rank > rwRank)) || ((hb.ptr[((r * n) + w2)] != 0) && (w2Rank <= rwRank))) {
            return false;
        }
        if (w2Rank > rwRank) {
            frMat.ptr[((r * n) + w2)] = 1;
        }
    }
    return WeakMemoryAxioms__checkCoRR(ev, n, r, loc, rwRank, rf, coRank, hb);
}

AL_INTERNAL bool WeakMemoryAxioms__checkCoherenceAndFr(al_span_u32 ev, size_t n, al_span_u32 rf, al_span_u32 coRank, al_span_u8 hb, al_span_u8 coMat, al_span_u8 frMat) {
    const size_t nn = (n * n);
    for (size_t k = 0; k < nn; ++k) {
        coMat.ptr[k] = 0;
        frMat.ptr[k] = 0;
    }
    if ((!(WeakMemoryAxioms__checkCoWW(ev, n, coRank, hb, coMat)))) {
        return false;
    }
    for (size_t r = 0; r < n; ++r) {
        if (WeakMemoryAxioms__isRead(ev.ptr[((r * 6) + 1)]) && (!(WeakMemoryAxioms__checkReadCoherence(ev, n, r, rf, coRank, hb, frMat)))) {
            return false;
        }
    }
    return true;
}

AL_INTERNAL bool WeakMemoryAxioms__hasScFenceBetween(al_span_u32 ev, size_t a, size_t b) {
    const uint32_t ta = ev.ptr[(a * 6)];
    if (((ta == 4294967295ULL) || (ta != ev.ptr[(b * 6)])) || (a >= b)) {
        return false;
    }
    for (size_t f = (a + 1); f < b; ++f) {
        if (((ev.ptr[(f * 6)] == ta) && (ev.ptr[((f * 6) + 1)] == 2)) && (ev.ptr[((f * 6) + 3)] == 4)) {
            return true;
        }
    }
    return false;
}

AL_INTERNAL void WeakMemoryAxioms__liftFencePair(al_span_u8 hb, al_span_u8 coMat, al_span_u8 frMat, size_t n, size_t f1, size_t f2, al_span_u8 scMat) {
    for (size_t a = 0; a < n; ++a) {
        if (hb.ptr[((a * n) + f1)] == 0) {
            continue;
        }
        for (size_t b = 0; b < n; ++b) {
            if ((hb.ptr[((f2 * n) + b)] != 0) && ((coMat.ptr[((a * n) + b)] != 0) || (frMat.ptr[((a * n) + b)] != 0))) {
                scMat.ptr[((f1 * n) + f2)] = 1;
            }
        }
    }
}

AL_INTERNAL void WeakMemoryAxioms__addDirectScEdges(al_span_u32 ev, size_t n, al_span_u8 hb, al_span_u8 coMat, al_span_u8 frMat, al_span_u8 scMat) {
    const size_t nn = (n * n);
    for (size_t k = 0; k < nn; ++k) {
        scMat.ptr[k] = 0;
    }
    for (size_t i = 0; i < n; ++i) {
        const bool scI = WeakMemoryAxioms__isScEvent(ev, i);
        for (size_t j = 0; j < n; ++j) {
            if (i == j) {
                continue;
            }
            const bool directSc = ((scI && WeakMemoryAxioms__isScEvent(ev, j)) && (((hb.ptr[((i * n) + j)] != 0) || (coMat.ptr[((i * n) + j)] != 0)) || (frMat.ptr[((i * n) + j)] != 0)));
            if (directSc || WeakMemoryAxioms__hasScFenceBetween(ev, i, j)) {
                scMat.ptr[((i * n) + j)] = 1;
            }
        }
    }
}

AL_INTERNAL bool WeakMemoryAxioms__checkSeqCstAcyclic(al_span_u32 ev, size_t n, al_span_u8 hb, al_span_u8 coMat, al_span_u8 frMat, al_span_u8 scMat) {
    WeakMemoryAxioms__addDirectScEdges(ev, n, hb, coMat, frMat, scMat);
    for (size_t f1 = 0; f1 < n; ++f1) {
        if ((ev.ptr[((f1 * 6) + 1)] != 2) || (ev.ptr[((f1 * 6) + 3)] != 4)) {
            continue;
        }
        for (size_t f2 = 0; f2 < n; ++f2) {
            if ((f1 != f2) && WeakMemoryAxioms__isScEvent(ev, f2)) {
                WeakMemoryAxioms__liftFencePair(hb, coMat, frMat, n, f1, f2, scMat);
            }
        }
    }
    return WeakMemoryAxioms__closureAcyclic(scMat, n);
}

AL_INTERNAL bool WeakMemoryAxioms__nextPermutation(al_span_u32 arr, size_t len) {
    if (len <= 1) {
        return false;
    }
    size_t i = (len - 2);
    bool found = false;
    for (size_t _s = 0; _s < 16; ++_s) {
        if (arr.ptr[i] < arr.ptr[(i + 1)]) {
            found = true;
            break;
        }
        if (i == 0) {
            break;
        }
        i = (i - 1);
    }
    if ((!(found))) {
        return false;
    }
    size_t j = (len - 1);
    for (size_t _s2 = 0; _s2 < 16; ++_s2) {
        if (arr.ptr[j] > arr.ptr[i]) {
            break;
        }
        j = (j - 1);
    }
    const uint32_t tmp = arr.ptr[i];
    arr.ptr[i] = arr.ptr[j];
    arr.ptr[j] = tmp;
    size_t lo = (i + 1);
    size_t hi = (len - 1);
    for (size_t _s3 = 0; _s3 < 16; ++_s3) {
        if (lo >= hi) {
            break;
        }
        const uint32_t t2 = arr.ptr[lo];
        arr.ptr[lo] = arr.ptr[hi];
        arr.ptr[hi] = t2;
        lo = (lo + 1);
        hi = (hi - 1);
    }
    return true;
}

AL_INTERNAL uint32_t WeakMemoryChecker__ordRelaxed(void) {
    return 0;
}

AL_INTERNAL uint32_t WeakMemoryChecker__ordAcquire(void) {
    return 1;
}

AL_INTERNAL uint32_t WeakMemoryChecker__ordRelease(void) {
    return 2;
}

AL_INTERNAL uint32_t WeakMemoryChecker__ordSeqCst(void) {
    return 4;
}

AL_INTERNAL uint32_t WeakMemoryChecker__ordArmLdapr(void) {
    return 5;
}

AL_INTERNAL void WeakMemoryChecker__extractOutcomeRow(al_span_u32 ev, size_t n, al_span_u32 rf, size_t numRegs, al_span_u32 cur) {
    for (size_t r = 0; r < numRegs; ++r) {
        cur.ptr[r] = 0;
    }
    for (size_t i = 0; i < n; ++i) {
        if (WeakMemoryAxioms__isRead(ev.ptr[((i * 6) + 1)])) {
            const size_t reg = ((size_t)(ev.ptr[((i * 6) + 5)]));
            const size_t w = ((size_t)(rf.ptr[i]));
            if ((reg < numRegs) && (w < n)) {
                cur.ptr[reg] = ev.ptr[((w * 6) + 4)];
            }
        }
    }
}

AL_INTERNAL void WeakMemoryChecker__recordOutcome(al_span_u32 ev, size_t n, al_span_u32 rf, size_t numRegs, al_span_u32 outOutcomes, al_span_u32 outStats) {
    if ((numRegs == 0) || (numRegs > 16)) {
        return;
    }
    uint32_t __al_stack_cur[16] = { 0 };
    al_span_u32 cur = { .ptr = __al_stack_cur, .count = 16u };
    WeakMemoryChecker__extractOutcomeRow(ev, n, rf, numRegs, cur);
    const size_t uniq = ((size_t)(outStats.ptr[1]));
    for (size_t u = 0; u < uniq; ++u) {
        const size_t base = (u * numRegs);
        bool same = true;
        for (size_t r = 0; r < numRegs; ++r) {
            if (((base + r) >= outOutcomes.count) || (outOutcomes.ptr[(base + r)] != cur.ptr[r])) {
                same = false;
                break;
            }
        }
        if (same) {
            return;
        }
    }
    const size_t dst = (uniq * numRegs);
    if ((dst + numRegs) <= outOutcomes.count) {
        for (size_t r = 0; r < numRegs; ++r) {
            outOutcomes.ptr[(dst + r)] = cur.ptr[r];
        }
        outStats.ptr[1] = ((uint32_t)((uniq + 1)));
    }
}

AL_INTERNAL bool WeakMemoryChecker__advanceCoOdometer(size_t numLocs, al_span_usize locCnt, al_span_u32 perms) {
    uint32_t __al_stack_slice[8] = { 0 };
    al_span_u32 slice = { .ptr = __al_stack_slice, .count = 8u };
    for (size_t loc = 0; loc < numLocs; ++loc) {
        const size_t cnt = locCnt.ptr[loc];
        for (size_t k = 0; k < cnt; ++k) {
            slice.ptr[k] = perms.ptr[((loc * 8) + k)];
        }
        if (WeakMemoryAxioms__nextPermutation(slice, cnt)) {
            for (size_t k = 0; k < cnt; ++k) {
                perms.ptr[((loc * 8) + k)] = slice.ptr[k];
            }
            return true;
        }
        for (size_t k = 0; k < cnt; ++k) {
            perms.ptr[((loc * 8) + k)] = ((uint32_t)(k));
        }
    }
    return false;
}

AL_INTERNAL void WeakMemoryChecker__collectWritesPerLoc(al_span_u32 ev, size_t n, size_t numLocs, al_span_u32 locWrites, al_span_usize locCnt, al_span_u32 perms, al_span_u32 coRank) {
    for (size_t loc = 0; loc < numLocs; ++loc) {
        locCnt.ptr[loc] = 0;
        coRank.ptr[loc] = 0;
    }
    for (size_t i = numLocs; i < n; ++i) {
        if (WeakMemoryAxioms__isWrite(ev.ptr[((i * 6) + 1)])) {
            const size_t loc = ((size_t)(ev.ptr[((i * 6) + 2)]));
            if ((loc < numLocs) && (locCnt.ptr[loc] < 8)) {
                const size_t c = locCnt.ptr[loc];
                locWrites.ptr[((loc * 8) + c)] = ((uint32_t)(i));
                perms.ptr[((loc * 8) + c)] = ((uint32_t)(c));
                locCnt.ptr[loc] = (c + 1);
            }
        }
    }
}

AL_INTERNAL void WeakMemoryChecker__enumerateCoForRf(al_span_u32 ev, size_t n, size_t numLocs, al_span_u32 rf, size_t numRegs, al_span_u32 outOutcomes, al_span_u32 outStats) {
    uint8_t __al_stack_poRf[1024] = { 0 };
    al_span_u8 poRf = { .ptr = __al_stack_poRf, .count = 1024u };
    uint8_t __al_stack_hb[1024] = { 0 };
    al_span_u8 hb = { .ptr = __al_stack_hb, .count = 1024u };
    uint8_t __al_stack_coMat[1024] = { 0 };
    al_span_u8 coMat = { .ptr = __al_stack_coMat, .count = 1024u };
    uint8_t __al_stack_frMat[1024] = { 0 };
    al_span_u8 frMat = { .ptr = __al_stack_frMat, .count = 1024u };
    uint8_t __al_stack_scMat[1024] = { 0 };
    al_span_u8 scMat = { .ptr = __al_stack_scMat, .count = 1024u };
    if ((!(WeakMemoryAxioms__buildPoRfAndHb(ev, n, rf, poRf, hb)))) {
        return;
    }
    uint32_t __al_stack_locWrites[64] = { 0 };
    al_span_u32 locWrites = { .ptr = __al_stack_locWrites, .count = 64u };
    size_t __al_stack_locCnt[8] = { 0 };
    al_span_usize locCnt = { .ptr = __al_stack_locCnt, .count = 8u };
    uint32_t __al_stack_perms[64] = { 0 };
    al_span_u32 perms = { .ptr = __al_stack_perms, .count = 64u };
    uint32_t __al_stack_coRank[64] = { 0 };
    al_span_u32 coRank = { .ptr = __al_stack_coRank, .count = 64u };
    WeakMemoryChecker__collectWritesPerLoc(ev, n, numLocs, locWrites, locCnt, perms, coRank);
    for (size_t _step = 0; _step < 4096; ++_step) {
        for (size_t loc = 0; loc < numLocs; ++loc) {
            for (size_t pos = 0; pos < locCnt.ptr[loc]; ++pos) {
                const size_t wIdx = ((size_t)(locWrites.ptr[((loc * 8) + ((size_t)(perms.ptr[((loc * 8) + pos)])))]));
                coRank.ptr[wIdx] = ((uint32_t)((pos + 1)));
            }
        }
        if (WeakMemoryAxioms__checkCoherenceAndFr(ev, n, rf, coRank, hb, coMat, frMat) && WeakMemoryAxioms__checkSeqCstAcyclic(ev, n, hb, coMat, frMat, scMat)) {
            outStats.ptr[0] = (outStats.ptr[0] + 1);
            WeakMemoryChecker__recordOutcome(ev, n, rf, numRegs, outOutcomes, outStats);
        }
        if ((!(WeakMemoryChecker__advanceCoOdometer(numLocs, locCnt, perms)))) {
            break;
        }
    }
}

AL_INTERNAL void WeakMemoryChecker__buildEventTable(al_span_u32 events, size_t numEvents, size_t numLocs, al_span_u32 ev) {
    for (size_t loc = 0; loc < numLocs; ++loc) {
        const size_t o = (loc * 6);
        ev.ptr[o] = 4294967295ULL;
        ev.ptr[(o + 1)] = 1;
        ev.ptr[(o + 2)] = ((uint32_t)(loc));
        ev.ptr[(o + 3)] = 0;
        ev.ptr[(o + 4)] = 0;
        ev.ptr[(o + 5)] = 0;
    }
    for (size_t i = 0; i < numEvents; ++i) {
        const size_t dst = ((numLocs + i) * 6);
        const size_t src = (i * 6);
        for (size_t f = 0; f < 6; ++f) {
            ev.ptr[(dst + f)] = events.ptr[(src + f)];
        }
    }
}

AL_INTERNAL size_t WeakMemoryChecker__collectReadsAndCands(al_span_u32 ev, size_t n, size_t numLocs, al_span_u32 reads, al_span_u32 cands, al_span_usize candCnt) {
    for (size_t loc = 0; loc < numLocs; ++loc) {
        candCnt.ptr[loc] = 0;
    }
    size_t readCnt = 0;
    for (size_t i = 0; i < n; ++i) {
        if (WeakMemoryAxioms__isWrite(ev.ptr[((i * 6) + 1)])) {
            const size_t loc = ((size_t)(ev.ptr[((i * 6) + 2)]));
            if ((loc < numLocs) && (candCnt.ptr[loc] < 16)) {
                cands.ptr[((loc * 16) + candCnt.ptr[loc])] = ((uint32_t)(i));
                candCnt.ptr[loc] = (candCnt.ptr[loc] + 1);
            }
        }
        if (WeakMemoryAxioms__isRead(ev.ptr[((i * 6) + 1)]) && (readCnt < 32)) {
            reads.ptr[readCnt] = ((uint32_t)(i));
            readCnt = (readCnt + 1);
        }
    }
    return readCnt;
}

AL_INTERNAL bool WeakMemoryChecker__advanceRfChoice(al_span_u32 ev, al_span_u32 reads, size_t readCnt, al_span_usize candCnt, al_span_usize rfChoice) {
    for (size_t k = 0; k < readCnt; ++k) {
        const size_t loc = ((size_t)(ev.ptr[((((size_t)(reads.ptr[k])) * 6) + 2)]));
        if ((rfChoice.ptr[k] + 1) < candCnt.ptr[loc]) {
            rfChoice.ptr[k] = (rfChoice.ptr[k] + 1);
            return true;
        }
        rfChoice.ptr[k] = 0;
    }
    return false;
}

AL_INTERNAL bool WeakMemoryChecker__isValidInput(al_span_u32 events, size_t numEvents, size_t numLocs, size_t numRegs, al_span_u32 outStats) {
    return ((((((outStats.count >= 2) && (numLocs > 0)) && (numLocs <= 8)) && (numRegs <= 16)) && (numEvents <= 24)) && ((numEvents * 6) <= events.count));
}

AL_INTERNAL uint32_t WeakMemoryChecker__explore(al_span_u32 events, size_t numEvents, size_t numLocs, size_t numRegs, al_span_u32 outOutcomes, al_span_u32 outStats) {
    if ((!(WeakMemoryChecker__isValidInput(events, numEvents, numLocs, numRegs, outStats)))) {
        return 1;
    }
    outStats.ptr[0] = 0;
    outStats.ptr[1] = 0;
    const size_t n = (numLocs + numEvents);
    uint32_t __al_stack_ev[256] = { 0 };
    al_span_u32 ev = { .ptr = __al_stack_ev, .count = 256u };
    WeakMemoryChecker__buildEventTable(events, numEvents, numLocs, ev);
    uint32_t __al_stack_reads[32] = { 0 };
    al_span_u32 reads = { .ptr = __al_stack_reads, .count = 32u };
    uint32_t __al_stack_cands[128] = { 0 };
    al_span_u32 cands = { .ptr = __al_stack_cands, .count = 128u };
    size_t __al_stack_candCnt[8] = { 0 };
    al_span_usize candCnt = { .ptr = __al_stack_candCnt, .count = 8u };
    const size_t readCnt = WeakMemoryChecker__collectReadsAndCands(ev, n, numLocs, reads, cands, candCnt);
    uint32_t __al_stack_rf[64] = { 0 };
    al_span_u32 rf = { .ptr = __al_stack_rf, .count = 64u };
    size_t __al_stack_rfChoice[32] = { 0 };
    al_span_usize rfChoice = { .ptr = __al_stack_rfChoice, .count = 32u };
    for (size_t r = 0; r < readCnt; ++r) {
        rfChoice.ptr[r] = 0;
    }
    for (size_t _rfStep = 0; _rfStep < 65536; ++_rfStep) {
        bool selfRf = false;
        for (size_t k = 0; k < readCnt; ++k) {
            const size_t rIdx = ((size_t)(reads.ptr[k]));
            const size_t loc = ((size_t)(ev.ptr[((rIdx * 6) + 2)]));
            const uint32_t wIdx = cands.ptr[((loc * 16) + rfChoice.ptr[k])];
            selfRf = (selfRf || (((size_t)(wIdx)) == rIdx));
            rf.ptr[rIdx] = wIdx;
        }
        if ((!(selfRf))) {
            WeakMemoryChecker__enumerateCoForRf(ev, n, numLocs, rf, numRegs, outOutcomes, outStats);
        }
        if ((!(WeakMemoryChecker__advanceRfChoice(ev, reads, readCnt, candCnt, rfChoice)))) {
            break;
        }
    }
    return 0;
}

AL_INTERNAL bool WeakMemoryChecker__hasOutcome2(al_span_u32 outcomes, size_t count, uint32_t v0, uint32_t v1) {
    for (size_t i = 0; i < count; ++i) {
        if (((((i * 2) + 1) < outcomes.count) && (outcomes.ptr[(i * 2)] == v0)) && (outcomes.ptr[((i * 2) + 1)] == v1)) {
            return true;
        }
    }
    return false;
}

uint32_t al_weak_memory_explore(al_span_u32 events, size_t numEvents, size_t numLocs, size_t numRegs, al_span_u32 outOutcomes, al_span_u32 outStats) {
    return WeakMemoryChecker__explore(events, numEvents, numLocs, numRegs, outOutcomes, outStats);
}

