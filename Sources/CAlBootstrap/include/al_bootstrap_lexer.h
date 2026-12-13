/* GENERATED FROM PURE al SOURCES BY CEmitter.emitBundle — DO NOT EDIT BY HAND */
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct { uint8_t *ptr; size_t count; } al_span_u8;
typedef struct { uint32_t *ptr; size_t count; } al_span_u32;
typedef struct { uint64_t *ptr; size_t count; } al_span_u64;
#ifdef __cplusplus
extern "C" {
#endif

size_t al_lex_tokenize(al_span_u8 src, al_span_u64 out, al_span_u8 scratch);
uint64_t al_lint_module_with_limits(al_span_u8 src, al_span_u64 tokens, size_t maximumFileLines, size_t maximumFunctionLines, size_t maximumComplexity, bool checkTotal);
size_t al_graph_kahn_sort(size_t nodeCount2, al_span_u32 rowPointer, al_span_u32 colIndex, al_span_u32 indeg, al_span_u8 visited, al_span_u32 outputOrder);
uint32_t al_cfg_dominators(size_t blockCount, al_span_u32 predecessorOffsets, al_span_u32 predecessorColumns, al_span_u32 rpoOrder, al_span_u32 rpoPositions, al_span_u32 idom);
uint32_t al_cfg_liveness(size_t blockCount, al_span_u32 successorOffsets, al_span_u32 successorColumns, al_span_u64 useMasks, al_span_u64 definitionMasks, al_span_u64 liveIn, al_span_u64 liveOut);
uint64_t al_cfg_held_exits(size_t blockCount, al_span_u32 successorOffsets, al_span_u32 successorColumns, al_span_u64 generateMasks, al_span_u64 killMasks, al_span_u8 exitFlags, al_span_u64 heldIn, al_span_u64 heldOut);
size_t al_dead_leveled_reach(size_t n, al_span_u32 rowOffsets, al_span_u32 columnIndices, al_span_u8 rootFlags, al_span_u32 queue, al_span_u8 status);
size_t al_dead_group_roots(size_t n, al_span_u32 rowOffsets, al_span_u32 columnIndices, al_span_u8 status, uint8_t targetStatus, al_span_u32 inDegree, al_span_u32 queue, al_span_u32 groupRoots);
size_t al_clone_normalize_tokens(al_span_u8 src, al_span_u64 tokens, size_t count, uint8_t mode, al_span_u32 outputIdentifiers);
size_t al_clone_find_pairs(al_span_u32 ids, size_t n, size_t minimumTokens, al_span_u32 sa, al_span_u32 rank, al_span_u32 tmp, al_span_u32 lcp, al_span_u32 outputTriples);
uint64_t al_ir_pack_inst(uint8_t op, uint32_t dst, uint32_t lhs, uint32_t rhs, uint32_t imm20);
size_t al_ir_fold_stream(al_span_u64 insts, size_t count, al_span_u8 isConst, al_span_u32 constValue);
size_t al_ir_alloc_regs(al_span_u64 insts, size_t count, uint32_t physicalRegisters, al_span_u32 virtualRegisterToPhysical);
size_t al_lower_fn_to_ir(al_span_u8 src, al_span_u64 tokens, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 outputInstructions);
size_t al_lower_module_to_ir(al_span_u8 src, al_span_u64 tokens, al_span_u64 functionKeys, al_span_u64 symbolKeys, al_span_u32 symbolRegisters, al_span_u32 state, al_span_u64 out);
size_t al_ir_emit_arm64(al_span_u64 insts, size_t count, al_span_u32 registerMap, al_span_u8 out);
size_t al_wasm_encode_uleb(uint32_t value, al_span_u8 out);
size_t al_wasm_encode_sleb(int64_t value, al_span_u8 out);
size_t al_ir_emit_wasm(al_span_u64 insts, size_t count, al_span_u8 scratch, al_span_u8 out);
size_t al_ir_emit_llvm_module(al_span_u64 insts, size_t count, al_span_u8 out);
size_t al_ir_emit_llvm(al_span_u64 insts, size_t count, al_span_u8 out);
size_t al_ir_emit_c11(al_span_u64 insts, size_t count, al_span_u8 out);
size_t al_emit_macho_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t textLength, al_span_u64 functionDirectory, al_span_u8 out);
size_t al_emit_elf64_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t textLength, al_span_u64 functionDirectory, uint16_t machine, al_span_u8 out);

#ifdef __cplusplus
}
#endif
