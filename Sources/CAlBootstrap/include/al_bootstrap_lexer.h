/* GENERATED FROM PURE al SOURCES BY CEmitter.emitBundle — DO NOT EDIT BY HAND */
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct { uint8_t *ptr; size_t count; } al_span_u8;
typedef struct { uint32_t *ptr; size_t count; } al_span_u32;
typedef struct { uint64_t *ptr; size_t count; } al_span_u64;
typedef struct { size_t *ptr; size_t count; } al_span_usize;
#ifdef __cplusplus
extern "C" {
#endif

size_t al_lex_tokenize(al_span_u8 src, al_span_u64 out, al_span_u8 scratch);
uint64_t al_style_parse_comment(al_span_u8 src, size_t cmtAt, size_t hi, bool isTrailing);
uint64_t al_lint_module_with_limits(al_span_u8 src, al_span_u64 tokens, size_t maximumFileLines, size_t maximumFunctionLines, size_t maximumComplexity, bool checkTotal);
size_t al_graph_tarjan_scc(size_t nodeCount2, al_span_u32 rowPointer, al_span_u32 colIndex, al_span_u32 work, al_span_u32 disc, al_span_u32 low, al_span_u32 tarjanStack, al_span_u8 onStack, al_span_u32 outCompId);
size_t al_graph_kahn_sort(size_t nodeCount2, al_span_u32 rowPointer, al_span_u32 colIndex, al_span_u32 indeg, al_span_u8 visited, al_span_u32 outputOrder);
uint32_t al_session_verify_safety(size_t stateCount, al_span_u32 rowPtr, al_span_u32 colIdx, al_span_u8 forbiddenMask, al_span_u32 dist, al_span_u32 outMeta);
uint32_t al_sat_solve(al_span_u32 cnf, size_t cnfLen, size_t numVars, uint32_t maxSteps, al_span_u8 assign, al_span_u32 trail, al_span_u32 decStack, al_span_u32 markStack);
uint32_t al_cfg_dominators(size_t blockCount, al_span_u32 predecessorOffsets, al_span_u32 predecessorColumns, al_span_u32 rpoOrder, al_span_u32 rpoPositions, al_span_u32 idom);
uint32_t al_cfg_liveness(size_t blockCount, al_span_u32 successorOffsets, al_span_u32 successorColumns, al_span_u64 useMasks, al_span_u64 definitionMasks, al_span_u64 liveIn, al_span_u64 liveOut);
uint64_t al_cfg_held_exits(size_t blockCount, al_span_u32 successorOffsets, al_span_u32 successorColumns, al_span_u64 generateMasks, al_span_u64 killMasks, al_span_u8 exitFlags, al_span_u64 heldIn, al_span_u64 heldOut);
size_t al_dead_leveled_reach(size_t n, al_span_u32 rowOffsets, al_span_u32 columnIndices, al_span_u8 rootFlags, al_span_u32 queue, al_span_u8 status);
size_t al_dead_group_roots(size_t n, al_span_u32 rowOffsets, al_span_u32 columnIndices, al_span_u8 status, uint8_t targetStatus, al_span_u32 inDegree, al_span_u32 queue, al_span_u32 groupRoots);
size_t al_clone_normalize_tokens(al_span_u8 src, al_span_u64 tokens, size_t count, uint8_t mode, al_span_u32 outputIdentifiers);
size_t al_clone_find_pairs(al_span_u32 ids, size_t n, size_t minimumTokens, al_span_u32 sa, al_span_u32 rank, al_span_u32 tmp, al_span_u32 lcp, al_span_u32 outputTriples);
void al_sha256_bytes(al_span_u8 msg, size_t totalLen, al_span_u8 outDigest);
void al_sha256_hex(al_span_u8 msg, size_t totalLen, al_span_u8 outHex);
uint32_t al_smt_check_certified(al_span_u8 src, size_t srcLen, uint32_t maxConflicts, uint32_t certifyRup, al_span_u64 outModelVals, al_span_u32 outSymMeta, al_span_u32 outStats);
uint32_t al_weak_memory_explore(al_span_u32 events, size_t numEvents, size_t numLocs, size_t numRegs, al_span_u32 outOutcomes, al_span_u32 outStats);

#ifdef __cplusplus
}
#endif
