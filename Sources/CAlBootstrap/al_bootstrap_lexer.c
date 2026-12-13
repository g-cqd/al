/* GENERATED FROM PURE al SOURCES BY CEmitter.emitBundle — DO NOT EDIT BY HAND */
#include "al_bootstrap_lexer.h"
#if defined(__GNUC__) || defined(__clang__)
#define AL_INTERNAL static inline __attribute__((unused))
#else
#define AL_INTERNAL static inline
#endif

AL_INTERNAL uint64_t pack_token(uint8_t kind, uint8_t flags, size_t offset, size_t length);
AL_INTERNAL bool is_ident_start(uint8_t b);
AL_INTERNAL bool is_digit(uint8_t b);
AL_INTERNAL bool is_hex_digit(uint8_t b);
AL_INTERNAL bool is_ident_continue(uint8_t b);
AL_INTERNAL bool is_upper(uint8_t b);
AL_INTERNAL uint8_t classify_keyword_swar(al_span_u8 src, size_t start, size_t length);
AL_INTERNAL uint8_t two_char_op(uint8_t b0, uint8_t b1);
AL_INTERNAL uint8_t single_delim_kind(uint8_t b);
AL_INTERNAL uint8_t one_char_op(uint8_t b);
AL_INTERNAL size_t count_hashes(al_span_u8 src, size_t start);
AL_INTERNAL size_t skip_block_comment(al_span_u8 src, size_t start, al_span_u8 nl);
AL_INTERNAL bool matches_interp(al_span_u8 src, size_t pos, size_t hashes);
AL_INTERNAL size_t skip_interp_parens(al_span_u8 src, size_t start);
AL_INTERNAL bool matches_close_delim(al_span_u8 src, size_t pos, size_t q_count, size_t hashes);
AL_INTERNAL bool is_triple_quote(al_span_u8 src, size_t q);
AL_INTERNAL size_t scan_string_end(al_span_u8 src, size_t start, size_t prefix_len, size_t hashes, al_span_u8 meta);
AL_INTERNAL size_t scan_char_end(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scan_hex_digits(al_span_u8 src, size_t start);
AL_INTERNAL size_t scan_bin_digits(al_span_u8 src, size_t start);
AL_INTERNAL size_t scan_dec_digits(al_span_u8 src, size_t start);
AL_INTERNAL size_t scan_number_end(al_span_u8 src, size_t start, al_span_u8 kind_out);
AL_INTERNAL size_t multi_char_op_len(uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, al_span_u8 kind_out);
AL_INTERNAL size_t scan_op_end(al_span_u8 src, size_t start, al_span_u8 kind_out);
AL_INTERNAL size_t scan_hash_or_raw(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scan_backtick_ident(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scan_keypath_or_tag(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scan_single_token(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scan_ident_or_byte_str(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scan_dot_gt_or_op(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t skip_line_comment(al_span_u8 src, size_t start);
AL_INTERNAL size_t skip_trivia(al_span_u8 src, size_t start, al_span_u8 nl);
AL_INTERNAL size_t AlLexer__tokenize(al_span_u8 src, al_span_u64 out, al_span_u8 scratch);
AL_INTERNAL uint8_t tok_kind(uint64_t tok);
AL_INTERNAL uint8_t tok_flags(uint64_t tok);
AL_INTERNAL size_t tok_len(uint64_t tok);
AL_INTERNAL size_t tok_off(uint64_t tok);
AL_INTERNAL bool tok_newline(uint64_t tok);
AL_INTERNAL bool tok_adjacent(uint64_t tok);
AL_INTERNAL uint64_t cur_tok(al_span_u64 tokens, al_span_u64 meta);
AL_INTERNAL uint64_t peek_tok(al_span_u64 tokens, al_span_u64 meta, size_t offset);
AL_INTERNAL uint64_t advance_tok(al_span_u64 tokens, al_span_u64 meta);
AL_INTERNAL void fail_here(al_span_u64 meta);
AL_INTERNAL bool expect_kind(al_span_u64 tokens, al_span_u64 meta, uint8_t expected);
AL_INTERNAL void skip_semis(al_span_u64 tokens, al_span_u64 meta);
AL_INTERNAL uint64_t pack_node(uint8_t kind, uint8_t aux, size_t tok_idx, size_t payload);
AL_INTERNAL void emit_node(al_span_u64 nodes, al_span_u64 meta, uint8_t kind, uint8_t aux, size_t tok_idx, size_t payload);
AL_INTERNAL bool is_word(al_span_u8 src, uint64_t tok, uint64_t expected, size_t expected_len);
AL_INTERNAL bool is_word_invariant(al_span_u8 src, uint64_t tok);
AL_INTERNAL bool ModuleChecker__is_word_declassify(al_span_u8 src, uint64_t tok);
AL_INTERNAL bool ModuleChecker__is_linear_type_name(al_span_u8 src, uint64_t tok);
AL_INTERNAL bool ModuleChecker__is_free_container_name(al_span_u8 src, uint64_t tok);
AL_INTERNAL size_t ModuleChecker__skip_balanced(al_span_u64 tokens, size_t start, uint8_t open_k, uint8_t close_k);
AL_INTERNAL uint64_t ModuleChecker__audit_spec_effects(al_span_u8 src, al_span_u64 tokens, size_t brace_pos, uint64_t policy, al_span_u8 div_flag);
AL_INTERNAL bool ModuleChecker__is_decl_boundary(uint8_t k);
AL_INTERNAL size_t ModuleChecker__find_fun_spec_or_body(al_span_u8 src, al_span_u64 tokens, size_t start);
AL_INTERNAL uint64_t ModuleChecker__audit_pub_fun(al_span_u8 src, al_span_u64 tokens, size_t pos, uint64_t policy, uint64_t is_seam, al_span_u8 div_flag);
AL_INTERNAL bool ModuleChecker__has_loop_limit(al_span_u8 src, al_span_u64 tokens, size_t pos);
AL_INTERNAL uint64_t ModuleChecker__check_token_safety(al_span_u8 src, al_span_u64 tokens, size_t i, bool in_spec);
AL_INTERNAL void ModuleChecker__enter_spec_if_needed(al_span_u8 src, al_span_u64 tokens, size_t i, al_span_u8 state);
AL_INTERNAL uint64_t ModuleChecker__check_step(al_span_u8 src, al_span_u64 tokens, size_t i, al_span_u64 meta, al_span_u8 state);
AL_INTERNAL uint64_t ModuleChecker__check(al_span_u8 src, al_span_u64 tokens, al_span_u64 meta, al_span_u8 state);
AL_INTERNAL uint64_t al_check_module(al_span_u8 src, al_span_u64 tokens, al_span_u64 meta, al_span_u8 state);
AL_INTERNAL size_t SelfHostLinter__max_file_lines(void);
AL_INTERNAL size_t SelfHostLinter__max_function_lines(void);
AL_INTERNAL size_t SelfHostLinter__max_parameters(void);
AL_INTERNAL size_t SelfHostLinter__max_complexity(void);
AL_INTERNAL bool SelfHostLinter__is_branch_token(uint8_t kind);
AL_INTERNAL bool SelfHostLinter__is_open_delim(uint8_t kind);
AL_INTERNAL bool SelfHostLinter__is_close_delim(uint8_t kind);
AL_INTERNAL size_t SelfHostLinter__count_lines_in(al_span_u8 src, size_t start, size_t end);
AL_INTERNAL size_t SelfHostLinter__count_params(al_span_u64 tokens, size_t lparen_idx);
AL_INTERNAL size_t SelfHostLinter__measure_complexity(al_span_u64 tokens, size_t start, size_t end);
AL_INTERNAL bool SelfHostLinter__has_redundant_total(al_span_u8 src, al_span_u64 tokens, size_t brace_pos);
AL_INTERNAL uint64_t SelfHostLinter__audit_body_with(al_span_u8 src, al_span_u64 tokens, size_t brace_pos, size_t max_fn_lines, size_t max_comp);
AL_INTERNAL uint64_t SelfHostLinter__audit_function_with(al_span_u8 src, al_span_u64 tokens, size_t fun_pos, size_t max_fn_lines, size_t max_comp, bool check_total);
AL_INTERNAL bool SelfHostLinter__isSnakeCaseIdentifier(al_span_u8 src, uint64_t token);
AL_INTERNAL bool SelfHostLinter__hasSnakeCaseDecl(al_span_u8 src, al_span_u64 tokens, size_t index);
AL_INTERNAL uint64_t SelfHostLinter__lint_module_with(al_span_u8 src, al_span_u64 tokens, size_t max_file_lines, size_t max_fn_lines, size_t max_comp, bool check_total);
AL_INTERNAL uint64_t SelfHostLinter__lint_module(al_span_u8 src, al_span_u64 tokens);
AL_INTERNAL uint64_t al_lint_module(al_span_u8 src, al_span_u64 tokens);
AL_INTERNAL bool SelfHostGraph__is_dag(size_t visited, size_t node_count);
AL_INTERNAL size_t SelfHostGraph__pop_zero_indegree(al_span_u32 indeg, al_span_u8 visited, size_t node_count);
AL_INTERNAL void SelfHostGraph__release_dependents(size_t u, al_span_u32 row_ptr, al_span_u32 col_idx, size_t node_count, al_span_u32 indeg);
AL_INTERNAL void SelfHostGraph__init_indegrees(size_t node_count, al_span_u32 row_ptr, al_span_u32 col_idx, al_span_u32 indeg);
AL_INTERNAL size_t SelfHostGraph__kahn_topo_sort(size_t node_count, al_span_u32 row_ptr, al_span_u32 col_idx, al_span_u32 indeg, al_span_u8 visited, al_span_u32 out_order);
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
AL_INTERNAL uint32_t SsaIR__eval_const_op(uint8_t op, uint32_t a, uint32_t b);
AL_INTERNAL bool SsaIR__is_const_reg(size_t reg, al_span_u8 is_const, al_span_u32 const_val);
AL_INTERNAL uint64_t SsaIR__fold_rhs_identity(uint64_t inst, uint8_t opcode, uint32_t d, uint32_t l, uint32_t rv);
AL_INTERNAL uint64_t SsaIR__fold_select(uint64_t inst, uint32_t d, uint32_t l, uint32_t r, al_span_u8 is_const, al_span_u32 const_val);
AL_INTERNAL bool SsaIR__is_binary_foldable(uint8_t opcode);
AL_INTERNAL uint64_t SsaIR__fold_single(uint64_t inst, al_span_u8 is_const, al_span_u32 const_val);
AL_INTERNAL size_t SsaIR__fold_stream(al_span_u64 insts, size_t count, al_span_u8 is_const, al_span_u32 const_val);
AL_INTERNAL size_t SsaIR__alloc_linear_scan(al_span_u64 insts, size_t count, uint32_t phys_regs, al_span_u32 vreg_to_phys);
AL_INTERNAL uint8_t AstToSsaIR__token_to_ssa_op(uint8_t kind);
AL_INTERNAL uint64_t AstToSsaIR__hash_tok(al_span_u8 src, uint64_t tok);
AL_INTERNAL uint32_t AstToSsaIR__parse_dec(al_span_u8 src, uint64_t tok);
AL_INTERNAL uint32_t AstToSsaIR__lookup_sym(uint64_t key, al_span_u64 sym_keys, al_span_u32 sym_regs, size_t sym_n);
AL_INTERNAL size_t AstToSsaIR__find_first_body(al_span_u8 src, al_span_u64 tokens);
AL_INTERNAL uint32_t AstToSsaIR__emit_atom(al_span_u8 src, uint64_t tok, al_span_u64 sym_keys, al_span_u32 sym_regs, size_t sym_n, al_span_u32 state, al_span_u64 out_insts);
AL_INTERNAL uint32_t AstToSsaIR__emit_select(uint32_t cond_reg, uint32_t then_reg, uint32_t else_reg, al_span_u32 state, al_span_u64 out_insts);
AL_INTERNAL uint32_t AstToSsaIR__lower_bin_expr(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t limit_idx, al_span_u64 sym_keys, al_span_u32 sym_regs, size_t sym_n, al_span_u32 state, al_span_u64 out_insts);
AL_INTERNAL uint32_t AstToSsaIR__lower_if_expr(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t limit_idx, al_span_u64 sym_keys, al_span_u32 sym_regs, size_t sym_n, al_span_u32 state, al_span_u64 out_insts);
AL_INTERNAL uint32_t AstToSsaIR__lower_expr(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t limit_idx, al_span_u64 sym_keys, al_span_u32 sym_regs, size_t sym_n, al_span_u32 state, al_span_u64 out_insts);
AL_INTERNAL size_t AstToSsaIR__skip_to_eq(al_span_u64 tokens, size_t start, size_t end);
AL_INTERNAL size_t AstToSsaIR__lower_let_stmt(al_span_u8 src, al_span_u64 tokens, size_t i, size_t end, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out_insts);
AL_INTERNAL size_t AstToSsaIR__lower_first_fun(al_span_u8 src, al_span_u64 tokens, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out_insts);
AL_INTERNAL uint32_t ModToSsaIR__pack_call_imm(uint32_t callee_id, uint32_t argc);
AL_INTERNAL uint32_t ModToSsaIR__lookup_fn(al_span_u64 fn_keys, size_t fn_n, uint64_t key);
AL_INTERNAL uint32_t ModToSsaIR__lookup_sym(al_span_u64 sym_keys, al_span_u32 sym_regs, size_t sym_n, uint64_t key);
AL_INTERNAL void ModToSsaIR__push_inst(al_span_u64 out, al_span_u32 state, uint64_t word);
AL_INTERNAL uint32_t ModToSsaIR__parse_dec(al_span_u8 src, uint64_t tok);
AL_INTERNAL uint32_t ModToSsaIR__lower_atom(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t lim, al_span_u64 fn_keys, size_t fn_n, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out);
AL_INTERNAL uint32_t ModToSsaIR__lower_call(al_span_u8 src, al_span_u64 tokens, size_t arg_start, size_t lim, uint32_t callee_id, al_span_u64 fn_keys, size_t fn_n, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out);
AL_INTERNAL uint32_t ModToSsaIR__lower_expr(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t lim, al_span_u64 fn_keys, size_t fn_n, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out);
AL_INTERNAL uint32_t ModToSsaIR__parse_params(al_span_u8 src, al_span_u64 tokens, size_t lparen, size_t rparen, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out);
AL_INTERNAL size_t ModToSsaIR__find_tok(al_span_u64 tokens, size_t start, size_t end, uint8_t kind);
AL_INTERNAL uint32_t ModToSsaIR__lower_let_in_fn(al_span_u8 src, al_span_u64 tokens, size_t i, size_t end, al_span_u64 fn_keys, size_t fn_n, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out);
AL_INTERNAL uint32_t ModToSsaIR__lower_fn_body(al_span_u8 src, al_span_u64 tokens, size_t start, size_t end, al_span_u64 fn_keys, size_t fn_n, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out);
AL_INTERNAL size_t ModToSsaIR__lower_one_fn(al_span_u8 src, al_span_u64 tokens, size_t fn_kw_pos, uint32_t fn_id, al_span_u64 fn_keys, size_t fn_n, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out);
AL_INTERNAL size_t ModToSsaIR__lower_module(al_span_u8 src, al_span_u64 tokens, al_span_u64 fn_keys, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out);
AL_INTERNAL uint32_t SsaArm64Backend__enc_movz64(uint32_t rd, uint32_t imm16);
AL_INTERNAL uint32_t SsaArm64Backend__enc_add64(uint32_t rd, uint32_t rn, uint32_t rm);
AL_INTERNAL uint32_t SsaArm64Backend__enc_sub64(uint32_t rd, uint32_t rn, uint32_t rm);
AL_INTERNAL uint32_t SsaArm64Backend__enc_mul64(uint32_t rd, uint32_t rn, uint32_t rm);
AL_INTERNAL uint32_t SsaArm64Backend__enc_logic64(uint8_t op, uint32_t rd, uint32_t rn, uint32_t rm);
AL_INTERNAL uint32_t SsaArm64Backend__enc_mov64(uint32_t rd, uint32_t rm);
AL_INTERNAL size_t SsaArm64Backend__write_word(al_span_u8 out, size_t pos, uint32_t inst);
AL_INTERNAL uint32_t SsaArm64Backend__phys_of(uint32_t vreg, al_span_u32 reg_map);
AL_INTERNAL size_t SsaArm64Backend__emit_one(uint64_t w, al_span_u32 reg_map, al_span_u8 out, size_t pos);
AL_INTERNAL size_t SsaArm64Backend__emit_arm64(al_span_u64 insts, size_t count, al_span_u32 reg_map, al_span_u8 out);
AL_INTERNAL size_t SelfHostWasm__header_size(void);
AL_INTERNAL size_t SelfHostWasm__encode_uleb32(uint32_t value, al_span_u8 out);
AL_INTERNAL size_t SelfHostWasm__encode_sleb64(int64_t value, al_span_u8 out);
AL_INTERNAL size_t SelfHostWasm__pushByte(al_span_u8 out, size_t pos, uint8_t b);
AL_INTERNAL size_t SelfHostWasm__push_uleb(al_span_u8 out, size_t pos, uint32_t value);
AL_INTERNAL size_t SelfHostWasm__push_sleb(al_span_u8 out, size_t pos, int64_t value);
AL_INTERNAL size_t SelfHostWasm__emit_ir_inst(uint64_t w, al_span_u8 body, size_t pos);
AL_INTERNAL size_t SelfHostWasm__emit_ir_body(al_span_u64 insts, size_t count, al_span_u8 body);
AL_INTERNAL size_t SelfHostWasm__emit_ir_module(al_span_u64 insts, size_t count, al_span_u8 scratch, al_span_u8 out);
AL_INTERNAL bool SelfHostLLVM__is_binary_op(uint8_t op);
AL_INTERNAL bool SelfHostLLVM__is_cmp_op(uint8_t op);
AL_INTERNAL size_t SelfHostLLVM__emit_byte(al_span_u8 out, size_t pos, uint8_t b);
AL_INTERNAL size_t SelfHostLLVM__emit_u32_dec(al_span_u8 out, size_t pos, uint32_t value);
AL_INTERNAL size_t SelfHostLLVM__emit_reg(al_span_u8 out, size_t pos, uint32_t r);
AL_INTERNAL size_t SelfHostLLVM__emit_i64_sp(al_span_u8 out, size_t pos);
AL_INTERNAL size_t SelfHostLLVM__emit_eq_sp(al_span_u8 out, size_t pos);
AL_INTERNAL size_t SelfHostLLVM__emit_op_name(al_span_u8 out, size_t pos, uint8_t op);
AL_INTERNAL size_t SelfHostLLVM__emit_header(al_span_u8 out);
AL_INTERNAL size_t SelfHostLLVM__emit_ascii(al_span_u8 out, size_t pos, uint64_t word, size_t n);
AL_INTERNAL size_t SelfHostLLVM__emit_cmp_pred(al_span_u8 out, size_t pos, uint8_t op);
AL_INTERNAL size_t SelfHostLLVM__emit_cmp_inst(uint8_t op, uint32_t d, uint32_t l, uint32_t r, al_span_u8 out, size_t pos);
AL_INTERNAL size_t SelfHostLLVM__emit_select_inst(uint32_t d, uint32_t c, uint32_t l, uint32_t r, al_span_u8 out, size_t pos);
AL_INTERNAL size_t SelfHostLLVM__emit_inst(uint64_t w, al_span_u8 out, size_t pos);
AL_INTERNAL size_t SelfHostLLVM__emit_fn_header(al_span_u8 out, size_t pos, uint32_t fn_id, uint32_t argc);
AL_INTERNAL size_t SelfHostLLVM__emit_param_or_call(uint64_t w, al_span_u8 out, size_t pos);
AL_INTERNAL size_t SelfHostLLVM__emit_llvm_module(al_span_u64 insts, size_t count, al_span_u8 out);
AL_INTERNAL size_t SelfHostLLVM__emit_llvm_ir(al_span_u64 insts, size_t count, al_span_u8 out);
AL_INTERNAL size_t SelfHostC11__emit_byte(al_span_u8 out, size_t pos, uint8_t b);
AL_INTERNAL size_t SelfHostC11__emit_ascii(al_span_u8 out, size_t pos, uint64_t word, size_t n);
AL_INTERNAL size_t SelfHostC11__emit_u32_dec(al_span_u8 out, size_t pos, uint32_t v);
AL_INTERNAL size_t SelfHostC11__emit_vreg(al_span_u8 out, size_t pos, uint32_t id);
AL_INTERNAL size_t SelfHostC11__emit_i64_decl(al_span_u8 out, size_t pos, uint32_t d);
AL_INTERNAL size_t SelfHostC11__emit_bin_op(al_span_u8 out, size_t pos, uint8_t op);
AL_INTERNAL size_t SelfHostC11__emit_fn_sig(al_span_u8 out, size_t pos, uint32_t fn_id, uint32_t argc);
AL_INTERNAL size_t SelfHostC11__emit_call_inst(uint64_t w, al_span_u8 out, size_t pos);
AL_INTERNAL size_t SelfHostC11__emit_body_inst(uint64_t w, al_span_u8 out, size_t pos);
AL_INTERNAL size_t SelfHostC11__emit_c11(al_span_u64 insts, size_t count, al_span_u8 out);
AL_INTERNAL size_t SelfHostMachO__header_size(void);
AL_INTERNAL size_t SelfHostMachO__write_le32(al_span_u8 out, size_t pos, uint32_t v);
AL_INTERNAL size_t SelfHostMachO__write_le64(al_span_u8 out, size_t pos, uint64_t v);
AL_INTERNAL size_t SelfHostMachO__write_name16(al_span_u8 out, size_t pos, uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, uint8_t b4, uint8_t b5);
AL_INTERNAL size_t SelfHostMachO__count_dir_entries(al_span_u64 fn_dir);
AL_INTERNAL size_t SelfHostMachO__measure_strtab(al_span_u64 tokens, al_span_u64 fn_dir, size_t nsyms);
AL_INTERNAL size_t SelfHostMachO__emit_headers(al_span_u8 out, size_t text_len, size_t reloff, size_t nreloc, size_t symoff, size_t nsyms, size_t stroff, size_t strsize);
AL_INTERNAL void SelfHostMachO__write_symtab_and_strtab(al_span_u8 src, al_span_u64 tokens, al_span_u64 fn_dir, size_t nsyms, size_t symoff, size_t stroff, size_t strsize, al_span_u8 out);
AL_INTERNAL size_t SelfHostMachO__emit_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, al_span_u8 out);
AL_INTERNAL size_t SelfHostMachO__emit_object_with_branch26_reloc(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, uint32_t reloc_addr, al_span_u8 ext_sym, al_span_u8 out);
AL_INTERNAL size_t al_emit_macho_object_reloc(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, uint32_t reloc_addr, al_span_u8 ext_sym, al_span_u8 out);
AL_INTERNAL size_t SelfHostElf64__ehdr_size(void);
AL_INTERNAL size_t SelfHostElf64__shdr_size(void);
AL_INTERNAL size_t SelfHostElf64__sym_size(void);
AL_INTERNAL size_t SelfHostElf64__align8(size_t n);
AL_INTERNAL size_t SelfHostElf64__write_le16(al_span_u8 out, size_t pos, uint16_t v);
AL_INTERNAL size_t SelfHostElf64__write_le32(al_span_u8 out, size_t pos, uint32_t v);
AL_INTERNAL size_t SelfHostElf64__write_le64(al_span_u8 out, size_t pos, uint64_t v);
AL_INTERNAL size_t SelfHostElf64__count_syms(al_span_u64 fn_dir);
AL_INTERNAL size_t SelfHostElf64__measure_strtab(al_span_u64 tokens, al_span_u64 fn_dir, size_t nsyms);
AL_INTERNAL void SelfHostElf64__write_ehdr(al_span_u8 out, uint16_t machine, size_t shoff);
AL_INTERNAL size_t SelfHostElf64__write_shdr(al_span_u8 out, size_t pos, uint32_t name_off, uint32_t sh_type, uint64_t flags, size_t offset);
AL_INTERNAL size_t SelfHostElf64__write_shdr_tail(al_span_u8 out, size_t pos, size_t size, uint32_t link, uint32_t info, uint64_t entsize);
AL_INTERNAL void SelfHostElf64__write_shstrtab(al_span_u8 out, size_t pos);
AL_INTERNAL void SelfHostElf64__write_syms_and_strings(al_span_u8 src, al_span_u64 tokens, al_span_u64 fn_dir, size_t nsyms, size_t symoff, size_t stroff, al_span_u8 out);
AL_INTERNAL size_t SelfHostElf64__emit_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, uint16_t machine, al_span_u8 out);

AL_INTERNAL uint64_t pack_token(uint8_t kind, uint8_t flags, size_t offset, size_t length) {
    const uint64_t clamped = (((length > 1048575)) ? (1048575) : (((uint64_t)(length))));
    const uint64_t k = (((uint64_t)(kind)) << 56);
    const uint64_t f = (((uint64_t)((flags & 15))) << 52);
    const uint64_t l = (clamped << 32);
    const uint64_t o = (((uint64_t)(offset)) & 4294967295ULL);
    return (((k | f) | l) | o);
}

AL_INTERNAL bool is_ident_start(uint8_t b) {
    return ((((b >= 65) && (b <= 90)) || ((b >= 97) && (b <= 122))) || (b == 95));
}

AL_INTERNAL bool is_digit(uint8_t b) {
    return ((b >= 48) && (b <= 57));
}

AL_INTERNAL bool is_hex_digit(uint8_t b) {
    return ((is_digit(b) || ((b >= 65) && (b <= 70))) || ((b >= 97) && (b <= 102)));
}

AL_INTERNAL bool is_ident_continue(uint8_t b) {
    return (is_ident_start(b) || is_digit(b));
}

AL_INTERNAL bool is_upper(uint8_t b) {
    return ((b >= 65) && (b <= 90));
}

AL_INTERNAL uint8_t classify_keyword_swar(al_span_u8 src, size_t start, size_t length) {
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

AL_INTERNAL uint8_t two_char_op(uint8_t b0, uint8_t b1) {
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

AL_INTERNAL uint8_t single_delim_kind(uint8_t b) {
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

AL_INTERNAL uint8_t one_char_op(uint8_t b) {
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

AL_INTERNAL size_t count_hashes(al_span_u8 src, size_t start) {
    const size_t n = src.count;
    size_t i = start;
    while ((i < n) && (src.ptr[i] == 35)) {
        i += 1;
    }
    return (i - start);
}

AL_INTERNAL size_t skip_block_comment(al_span_u8 src, size_t start, al_span_u8 nl) {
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

AL_INTERNAL bool matches_interp(al_span_u8 src, size_t pos, size_t hashes) {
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

AL_INTERNAL size_t skip_interp_parens(al_span_u8 src, size_t start) {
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

AL_INTERNAL bool matches_close_delim(al_span_u8 src, size_t pos, size_t q_count, size_t hashes) {
    if (((pos + q_count) + hashes) > src.count) {
        return false;
    }
    for (size_t q = 0; q < q_count; ++q) {
        if (src.ptr[(pos + q)] != 34) {
            return false;
        }
    }
    for (size_t h = 0; h < hashes; ++h) {
        if (src.ptr[((pos + q_count) + h)] != 35) {
            return false;
        }
    }
    return true;
}

AL_INTERNAL bool is_triple_quote(al_span_u8 src, size_t q) {
    return (((((q + 2) < src.count) && (src.ptr[q] == 34)) && (src.ptr[(q + 1)] == 34)) && (src.ptr[(q + 2)] == 34));
}

AL_INTERNAL size_t scan_string_end(al_span_u8 src, size_t start, size_t prefix_len, size_t hashes, al_span_u8 meta) {
    const size_t n = src.count;
    const size_t q = ((start + prefix_len) + hashes);
    const bool is_triple = is_triple_quote(src, q);
    const size_t q_count = ((is_triple) ? (3) : (1));
    size_t i = (q + q_count);
    while (i < n) {
        const uint8_t ch = src.ptr[i];
        if (ch == 92) {
            if (matches_interp(src, i, hashes)) {
                meta.ptr[1] = (meta.ptr[1] | 8);
                i = skip_interp_parens(src, ((i + 2) + hashes));
                continue;
            }
            if ((hashes == 0) && ((i + 1) < n)) {
                meta.ptr[1] = (meta.ptr[1] | 8);
                i += 2;
                continue;
            }
        }
        if ((ch == 34) && matches_close_delim(src, i, q_count, hashes)) {
            return ((i + q_count) + hashes);
        }
        if ((!(is_triple)) && (ch == 10)) {
            return i;
        }
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t scan_char_end(al_span_u8 src, size_t start, al_span_u8 meta) {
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

AL_INTERNAL size_t scan_hex_digits(al_span_u8 src, size_t start) {
    const size_t n = src.count;
    size_t i = start;
    while ((i < n) && (is_hex_digit(src.ptr[i]) || (src.ptr[i] == 95))) {
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t scan_bin_digits(al_span_u8 src, size_t start) {
    const size_t n = src.count;
    size_t i = start;
    while ((i < n) && (((src.ptr[i] == 48) || (src.ptr[i] == 49)) || (src.ptr[i] == 95))) {
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t scan_dec_digits(al_span_u8 src, size_t start) {
    const size_t n = src.count;
    size_t i = start;
    while ((i < n) && (is_digit(src.ptr[i]) || (src.ptr[i] == 95))) {
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t scan_number_end(al_span_u8 src, size_t start, al_span_u8 kind_out) {
    const size_t n = src.count;
    const uint8_t b = src.ptr[start];
    const uint8_t next = ((((start + 1) < n)) ? (src.ptr[(start + 1)]) : (0));
    kind_out.ptr[0] = 26;
    if ((b == 48) && ((next == 120) || (next == 88))) {
        return scan_hex_digits(src, (start + 2));
    }
    if ((b == 48) && ((next == 98) || (next == 66))) {
        return scan_bin_digits(src, (start + 2));
    }
    const size_t i = scan_dec_digits(src, (start + 1));
    if ((((i + 1) < n) && (src.ptr[i] == 46)) && is_digit(src.ptr[(i + 1)])) {
        kind_out.ptr[0] = 27;
        return scan_dec_digits(src, (i + 2));
    }
    return i;
}

AL_INTERNAL size_t multi_char_op_len(uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, al_span_u8 kind_out) {
    const uint32_t pack4 = ((((((uint32_t)(b0)) << 24) | (((uint32_t)(b1)) << 16)) | (((uint32_t)(b2)) << 8)) | ((uint32_t)(b3)));
    if (pack4 == 1010646334) {
        kind_out.ptr[0] = 75;
        return 4;
    }
    const uint32_t pack3 = (pack4 >> 8);
    switch (pack3) {
        case 4013374:
            kind_out.ptr[0] = 74;
            return 3;
        case 3948606:
        case 3943230:
            kind_out.ptr[0] = 85;
            return 3;
        default:
            return 0;
    }
}

AL_INTERNAL size_t scan_op_end(al_span_u8 src, size_t start, al_span_u8 kind_out) {
    const size_t n = src.count;
    const uint8_t b0 = src.ptr[start];
    const uint8_t b1 = ((((start + 1) < n)) ? (src.ptr[(start + 1)]) : (0));
    const uint8_t b2 = ((((start + 2) < n)) ? (src.ptr[(start + 2)]) : (0));
    const uint8_t b3 = ((((start + 3) < n)) ? (src.ptr[(start + 3)]) : (0));
    const size_t multi = multi_char_op_len(b0, b1, b2, b3, kind_out);
    if (multi != 0) {
        return (start + multi);
    }
    const uint8_t two = two_char_op(b0, b1);
    if (two != 0) {
        kind_out.ptr[0] = two;
        return (start + 2);
    }
    kind_out.ptr[0] = one_char_op(b0);
    return (start + 1);
}

AL_INTERNAL size_t scan_hash_or_raw(al_span_u8 src, size_t start, al_span_u8 meta) {
    const size_t hashes = count_hashes(src, start);
    if (((start + hashes) < src.count) && (src.ptr[(start + hashes)] == 34)) {
        meta.ptr[0] = 29;
        meta.ptr[1] = 4;
        return scan_string_end(src, start, 0, hashes, meta);
    }
    meta.ptr[0] = 43;
    return (start + 1);
}

AL_INTERNAL size_t scan_backtick_ident(al_span_u8 src, size_t start, al_span_u8 meta) {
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

AL_INTERNAL size_t scan_keypath_or_tag(al_span_u8 src, size_t start, al_span_u8 meta) {
    const size_t n = src.count;
    if ((start + 1) >= n) {
        return 0;
    }
    const uint8_t b = src.ptr[start];
    const uint8_t next = src.ptr[(start + 1)];
    if ((b == 92) && ((next == 46) || is_upper(next))) {
        size_t i = (start + 1);
        while ((i < n) && (is_ident_continue(src.ptr[i]) || (src.ptr[i] == 46))) {
            i += 1;
        }
        meta.ptr[0] = 31;
        return i;
    }
    if ((b == 64) && is_ident_start(next)) {
        size_t i = (start + 1);
        while ((i < n) && is_ident_continue(src.ptr[i])) {
            i += 1;
        }
        meta.ptr[0] = 32;
        return i;
    }
    return 0;
}

AL_INTERNAL size_t scan_single_token(al_span_u8 src, size_t start, al_span_u8 meta) {
    const uint8_t b = src.ptr[start];
    meta.ptr[1] = 0;
    const uint8_t delim = single_delim_kind(b);
    if (delim != 0) {
        meta.ptr[0] = delim;
        return (start + 1);
    }
    if (b == 35) {
        return scan_hash_or_raw(src, start, meta);
    }
    if (b == 34) {
        meta.ptr[0] = 29;
        return scan_string_end(src, start, 0, 0, meta);
    }
    if (b == 39) {
        meta.ptr[0] = 28;
        return scan_char_end(src, start, meta);
    }
    if (b == 96) {
        return scan_backtick_ident(src, start, meta);
    }
    const size_t kp_end = scan_keypath_or_tag(src, start, meta);
    if (kp_end != 0) {
        return kp_end;
    }
    if (is_ident_start(b)) {
        return scan_ident_or_byte_str(src, start, meta);
    }
    if (is_digit(b)) {
        return scan_number_end(src, start, meta);
    }
    return scan_dot_gt_or_op(src, start, meta);
}

AL_INTERNAL size_t scan_ident_or_byte_str(al_span_u8 src, size_t start, al_span_u8 meta) {
    const size_t n = src.count;
    if (((src.ptr[start] == 98) && ((start + 1) < n)) && ((src.ptr[(start + 1)] == 34) || (src.ptr[(start + 1)] == 35))) {
        const size_t hashes = count_hashes(src, (start + 1));
        if ((((start + 1) + hashes) < n) && (src.ptr[((start + 1) + hashes)] == 34)) {
            meta.ptr[0] = 30;
            meta.ptr[1] = (((hashes > 0)) ? (4) : (0));
            return scan_string_end(src, start, 1, hashes, meta);
        }
    }
    size_t i = (start + 1);
    while ((i < n) && is_ident_continue(src.ptr[i])) {
        i += 1;
    }
    meta.ptr[0] = classify_keyword_swar(src, start, (i - start));
    return i;
}

AL_INTERNAL size_t scan_dot_gt_or_op(al_span_u8 src, size_t start, al_span_u8 meta) {
    const size_t n = src.count;
    const uint8_t b = src.ptr[start];
    if (b == 46) {
        if (((start + 1) < n) && (src.ptr[(start + 1)] == 46)) {
            const bool is_eq = (((start + 2) < n) && (src.ptr[(start + 2)] == 61));
            meta.ptr[0] = ((is_eq) ? (77) : (76));
            return ((is_eq) ? ((start + 3)) : ((start + 2)));
        }
        meta.ptr[0] = 42;
        return (start + 1);
    }
    if (b == 62) {
        const bool is_ge = (((start + 1) < n) && (src.ptr[(start + 1)] == 61));
        meta.ptr[0] = ((is_ge) ? (51) : (46));
        return ((is_ge) ? ((start + 2)) : ((start + 1)));
    }
    return scan_op_end(src, start, meta);
}

AL_INTERNAL size_t skip_line_comment(al_span_u8 src, size_t start) {
    const size_t n = src.count;
    size_t i = (start + 2);
    while ((i < n) && (src.ptr[i] != 10)) {
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t skip_trivia(al_span_u8 src, size_t start, al_span_u8 nl) {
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
                i = skip_line_comment(src, i);
                continue;
            }
            if (src.ptr[(i + 1)] == 42) {
                i = skip_block_comment(src, i, nl);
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
    bool first_token = true;
    while (i < n) {
        scratch.ptr[0] = 0;
        const size_t next_i = skip_trivia(src, i, scratch);
        const bool saw_gap = (first_token || (next_i > i));
        const bool saw_nl = (scratch.ptr[0] != 0);
        i = next_i;
        if (i >= n) {
            if (count < cap) {
                out.ptr[count] = pack_token(0, ((saw_nl) ? (1) : (0)), n, 0);
                count += 1;
            }
            return count;
        }
        const size_t start = i;
        i = scan_single_token(src, start, scratch);
        const uint8_t flags = ((((saw_nl) ? (1) : (0)) | ((saw_gap) ? (0) : (2))) | scratch.ptr[1]);
        if (count < cap) {
            out.ptr[count] = pack_token(scratch.ptr[0], flags, start, (i - start));
            count += 1;
        }
        first_token = false;
    }
    if (count < cap) {
        out.ptr[count] = pack_token(0, 0, n, 0);
        count += 1;
    }
    return count;
}

AL_INTERNAL uint8_t tok_kind(uint64_t tok) {
    return ((uint8_t)(((tok >> 56) & 255)));
}

AL_INTERNAL uint8_t tok_flags(uint64_t tok) {
    return ((uint8_t)(((tok >> 52) & 15)));
}

AL_INTERNAL size_t tok_len(uint64_t tok) {
    return ((size_t)(((tok >> 32) & 1048575)));
}

AL_INTERNAL size_t tok_off(uint64_t tok) {
    return ((size_t)((tok & 4294967295ULL)));
}

AL_INTERNAL bool tok_newline(uint64_t tok) {
    return ((tok_flags(tok) & 1) != 0);
}

AL_INTERNAL bool tok_adjacent(uint64_t tok) {
    return ((tok_flags(tok) & 2) != 0);
}

AL_INTERNAL uint64_t cur_tok(al_span_u64 tokens, al_span_u64 meta) {
    const size_t idx = ((size_t)(meta.ptr[4]));
    if (idx < tokens.count) {
        return tokens.ptr[idx];
    } else {
        return 0;
    }
}

AL_INTERNAL uint64_t peek_tok(al_span_u64 tokens, al_span_u64 meta, size_t offset) {
    const size_t idx = (((size_t)(meta.ptr[4])) + offset);
    if (idx < tokens.count) {
        return tokens.ptr[idx];
    } else {
        return 0;
    }
}

AL_INTERNAL uint64_t advance_tok(al_span_u64 tokens, al_span_u64 meta) {
    const size_t idx = ((size_t)(meta.ptr[4]));
    const uint64_t tok = (((idx < tokens.count)) ? (tokens.ptr[idx]) : (0));
    if ((idx + 1) < tokens.count) {
        meta.ptr[4] = ((uint64_t)((idx + 1)));
    }
    return tok;
}

AL_INTERNAL void fail_here(al_span_u64 meta) {
    if (meta.ptr[3] == 0) {
        meta.ptr[3] = (meta.ptr[4] + 1);
    }
}

AL_INTERNAL bool expect_kind(al_span_u64 tokens, al_span_u64 meta, uint8_t expected) {
    if (tok_kind(cur_tok(tokens, meta)) == expected) {
        const uint64_t _ok = advance_tok(tokens, meta);
        (void)_ok;
        return true;
    }
    fail_here(meta);
    return false;
}

AL_INTERNAL void skip_semis(al_span_u64 tokens, al_span_u64 meta) {
    while (tok_kind(cur_tok(tokens, meta)) == 40) {
        const uint64_t _s = advance_tok(tokens, meta);
        (void)_s;
    }
}

AL_INTERNAL uint64_t pack_node(uint8_t kind, uint8_t aux, size_t tok_idx, size_t payload) {
    const uint64_t k = (((uint64_t)(kind)) << 56);
    const uint64_t a = (((uint64_t)(aux)) << 48);
    const uint64_t t = ((((uint64_t)(tok_idx)) & 16777215) << 24);
    const uint64_t p = (((uint64_t)(payload)) & 16777215);
    return (((k | a) | t) | p);
}

AL_INTERNAL void emit_node(al_span_u64 nodes, al_span_u64 meta, uint8_t kind, uint8_t aux, size_t tok_idx, size_t payload) {
    const size_t n = ((size_t)(meta.ptr[5]));
    if (n < nodes.count) {
        nodes.ptr[n] = pack_node(kind, aux, tok_idx, payload);
        meta.ptr[5] = ((uint64_t)((n + 1)));
    }
}

AL_INTERNAL bool is_word(al_span_u8 src, uint64_t tok, uint64_t expected, size_t expected_len) {
    if ((tok_kind(tok) != 25) || (tok_len(tok) != expected_len)) {
        return false;
    }
    const size_t off = tok_off(tok);
    if ((off + expected_len) > src.count) {
        return false;
    }
    uint64_t packed = 0;
    for (size_t k = 0; k < expected_len; ++k) {
        packed = (packed | (((uint64_t)(src.ptr[(off + k)])) << (((uint64_t)(k)) * 8)));
    }
    return (packed == expected);
}

AL_INTERNAL bool is_word_invariant(al_span_u8 src, uint64_t tok) {
    if ((tok_kind(tok) != 25) || (tok_len(tok) != 9)) {
        return false;
    }
    const size_t off = tok_off(tok);
    if ((off + 9) > src.count) {
        return false;
    }
    uint64_t p8 = 0;
    for (size_t k = 0; k < 8; ++k) {
        p8 = (p8 | (((uint64_t)(src.ptr[(off + k)])) << (((uint64_t)(k)) * 8)));
    }
    return ((p8 == 7953754356895346281ULL) && (src.ptr[(off + 8)] == 116));
}

AL_INTERNAL bool ModuleChecker__is_word_declassify(al_span_u8 src, uint64_t tok) {
    if ((tok_kind(tok) != 25) || (tok_len(tok) != 10)) {
        return false;
    }
    const size_t off = tok_off(tok);
    if ((off + 10) > src.count) {
        return false;
    }
    uint64_t p8 = 0;
    for (size_t k = 0; k < 8; ++k) {
        p8 = (p8 | (((uint64_t)(src.ptr[(off + k)])) << (((uint64_t)(k)) * 8)));
    }
    return (((p8 == 7598543858571634020ULL) && (src.ptr[(off + 8)] == 102)) && (src.ptr[(off + 9)] == 121));
}

AL_INTERNAL bool ModuleChecker__is_linear_type_name(al_span_u8 src, uint64_t tok) {
    return (is_word(src, tok, 418463969857ULL, 5) || is_word(src, tok, 127978942197587ULL, 6));
}

AL_INTERNAL bool ModuleChecker__is_free_container_name(al_span_u8 src, uint64_t tok) {
    return (is_word(src, tok, 418463969857ULL, 5) || is_word(src, tok, 110386873460819ULL, 6));
}

AL_INTERNAL size_t ModuleChecker__skip_balanced(al_span_u64 tokens, size_t start, uint8_t open_k, uint8_t close_k) {
    const size_t n = tokens.count;
    if ((start >= n) || (tok_kind(tokens.ptr[start]) != open_k)) {
        return start;
    }
    size_t i = (start + 1);
    size_t depth = 1;
    while ((i < n) && (depth > 0)) {
        const uint8_t k = tok_kind(tokens.ptr[i]);
        if (k == open_k) {
            depth += 1;
        } else {
            if (k == close_k) {
                depth -= 1;
            }
        }
        i += 1;
    }
    return i;
}

AL_INTERNAL uint64_t ModuleChecker__audit_spec_effects(al_span_u8 src, al_span_u64 tokens, size_t brace_pos, uint64_t policy, al_span_u8 div_flag) {
    const size_t end = ModuleChecker__skip_balanced(tokens, brace_pos, 33, 34);
    for (size_t s = (brace_pos + 1); s < end; ++s) {
        if ((policy == 3) && is_word(src, tokens.ptr[s], 111490396024437ULL, 6)) {
            return 2;
        }
        if (is_word(src, tokens.ptr[s], 7760228, 3)) {
            div_flag.ptr[3] = 1;
        }
    }
    return 0;
}

AL_INTERNAL bool ModuleChecker__is_decl_boundary(uint8_t k) {
    return ((k == 34) || ((k >= 3) && (k <= 7)));
}

AL_INTERNAL size_t ModuleChecker__find_fun_spec_or_body(al_span_u8 src, al_span_u64 tokens, size_t start) {
    const size_t n = tokens.count;
    size_t j = start;
    if ((j < n) && (tok_kind(tokens.ptr[j]) == 45)) {
        j = ModuleChecker__skip_balanced(tokens, j, 45, 46);
    }
    if ((j < n) && (tok_kind(tokens.ptr[j]) == 35)) {
        j = ModuleChecker__skip_balanced(tokens, j, 35, 36);
    }
    while (((j < n) && (tok_kind(tokens.ptr[j]) != 33)) && (!(is_word(src, tokens.ptr[j], 1667592307, 4)))) {
        if (ModuleChecker__is_decl_boundary(tok_kind(tokens.ptr[j]))) {
            return n;
        }
        j += 1;
    }
    return j;
}

AL_INTERNAL uint64_t ModuleChecker__audit_pub_fun(al_span_u8 src, al_span_u64 tokens, size_t pos, uint64_t policy, uint64_t is_seam, al_span_u8 div_flag) {
    const size_t n = tokens.count;
    if (((is_seam != 0) && ((pos + 3) < n)) && (tok_kind(tokens.ptr[(pos + 3)]) == 45)) {
        return 3;
    }
    const size_t j = ModuleChecker__find_fun_spec_or_body(src, tokens, (pos + 3));
    const bool has_spec = ((j < n) && is_word(src, tokens.ptr[j], 1667592307, 4));
    if ((policy >= 2) && (!(has_spec))) {
        return 1;
    }
    if ((has_spec && ((j + 1) < n)) && (tok_kind(tokens.ptr[(j + 1)]) == 33)) {
        return ModuleChecker__audit_spec_effects(src, tokens, (j + 1), policy, div_flag);
    }
    return 0;
}

AL_INTERNAL bool ModuleChecker__has_loop_limit(al_span_u8 src, al_span_u64 tokens, size_t pos) {
    const size_t n = tokens.count;
    if ((((pos + 2) < n) && (tok_kind(tokens.ptr[(pos + 1)]) == 25)) && (tok_kind(tokens.ptr[(pos + 2)]) == 20)) {
        return true;
    }
    size_t j = (pos + 1);
    while ((j < n) && (tok_kind(tokens.ptr[j]) != 33)) {
        if (is_word(src, tokens.ptr[j], 499984984428ULL, 5)) {
            return true;
        }
        j += 1;
    }
    return false;
}

AL_INTERNAL uint64_t ModuleChecker__check_token_safety(al_span_u8 src, al_span_u64 tokens, size_t i, bool in_spec) {
    const size_t n = tokens.count;
    const uint64_t t = tokens.ptr[i];
    if ((ModuleChecker__is_free_container_name(src, t) && ((i + 2) < n)) && (tok_kind(tokens.ptr[(i + 1)]) == 45)) {
        if (ModuleChecker__is_linear_type_name(src, tokens.ptr[(i + 2)])) {
            return 4;
        }
    }
    if (((!(in_spec)) && is_word(src, t, 32760384559932786ULL, 7)) && ((i + 2) < n)) {
        if ((tok_kind(tokens.ptr[(i + 1)]) == 42) && ModuleChecker__is_word_declassify(src, tokens.ptr[(i + 2)])) {
            return 5;
        }
    }
    return 0;
}

AL_INTERNAL void ModuleChecker__enter_spec_if_needed(al_span_u8 src, al_span_u64 tokens, size_t i, al_span_u8 state) {
    if ((is_word(src, tokens.ptr[i], 1667592307, 4) && ((i + 1) < tokens.count)) && (tok_kind(tokens.ptr[(i + 1)]) == 33)) {
        state.ptr[1] = 1;
        state.ptr[2] = (state.ptr[0] + 1);
    }
}

AL_INTERNAL uint64_t ModuleChecker__check_step(al_span_u8 src, al_span_u64 tokens, size_t i, al_span_u64 meta, al_span_u8 state) {
    const uint8_t k = tok_kind(tokens.ptr[i]);
    const uint64_t err = ModuleChecker__check_token_safety(src, tokens, i, (state.ptr[1] != 0));
    if (err != 0) {
        return err;
    }
    if ((((state.ptr[0] == 0) && (k == 3)) && ((i + 1) < tokens.count)) && (tok_kind(tokens.ptr[(i + 1)]) == 4)) {
        const uint64_t fn_err = ModuleChecker__audit_pub_fun(src, tokens, i, meta.ptr[0], meta.ptr[1], state);
        if (fn_err != 0) {
            return fn_err;
        }
    }
    ModuleChecker__enter_spec_if_needed(src, tokens, i, state);
    if ((((k == 16) && (meta.ptr[0] >= 1)) && (state.ptr[3] == 0)) && (!(ModuleChecker__has_loop_limit(src, tokens, i)))) {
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
        const uint8_t k = tok_kind(tokens.ptr[i]);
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
        const uint64_t step_err = ModuleChecker__check_step(src, tokens, i, meta, state);
        if (step_err != 0) {
            return step_err;
        }
    }
    return 0;
}

AL_INTERNAL uint64_t al_check_module(al_span_u8 src, al_span_u64 tokens, al_span_u64 meta, al_span_u8 state) {
    return ModuleChecker__check(src, tokens, meta, state);
}

AL_INTERNAL size_t SelfHostLinter__max_file_lines(void) {
    return 350;
}

AL_INTERNAL size_t SelfHostLinter__max_function_lines(void) {
    return 80;
}

AL_INTERNAL size_t SelfHostLinter__max_parameters(void) {
    return 12;
}

AL_INTERNAL size_t SelfHostLinter__max_complexity(void) {
    return 12;
}

AL_INTERNAL bool SelfHostLinter__is_branch_token(uint8_t kind) {
    return (((((kind == 14) || (kind == 16)) || (kind == 44)) || (kind == 66)) || (kind == 68));
}

AL_INTERNAL bool SelfHostLinter__is_open_delim(uint8_t kind) {
    return (((kind == 35) || (kind == 37)) || (kind == 45));
}

AL_INTERNAL bool SelfHostLinter__is_close_delim(uint8_t kind) {
    return (((kind == 36) || (kind == 38)) || (kind == 46));
}

AL_INTERNAL size_t SelfHostLinter__count_lines_in(al_span_u8 src, size_t start, size_t end) {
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

AL_INTERNAL size_t SelfHostLinter__count_params(al_span_u64 tokens, size_t lparen_idx) {
    const size_t n = tokens.count;
    if (((lparen_idx + 1) >= n) || (tok_kind(tokens.ptr[lparen_idx]) != 35)) {
        return 0;
    }
    if (tok_kind(tokens.ptr[(lparen_idx + 1)]) == 36) {
        return 0;
    }
    const size_t end = ModuleChecker__skip_balanced(tokens, lparen_idx, 35, 36);
    size_t depth = 0;
    size_t params = 1;
    for (size_t i = (lparen_idx + 1); i < end; ++i) {
        const uint8_t k = tok_kind(tokens.ptr[i]);
        if (SelfHostLinter__is_open_delim(k)) {
            depth += 1;
        } else {
            if (SelfHostLinter__is_close_delim(k) && (depth > 0)) {
                depth -= 1;
            } else {
                if ((((k == 39) && (depth == 0)) && ((i + 1) < end)) && (tok_kind(tokens.ptr[(i + 1)]) != 36)) {
                    params += 1;
                }
            }
        }
    }
    return params;
}

AL_INTERNAL size_t SelfHostLinter__measure_complexity(al_span_u64 tokens, size_t start, size_t end) {
    const size_t hi = (((end <= tokens.count)) ? (end) : (tokens.count));
    size_t score = 1;
    for (size_t i = start; i < hi; ++i) {
        if (SelfHostLinter__is_branch_token(tok_kind(tokens.ptr[i]))) {
            score += 1;
        }
    }
    return score;
}

AL_INTERNAL bool SelfHostLinter__has_redundant_total(al_span_u8 src, al_span_u64 tokens, size_t brace_pos) {
    const size_t end = ModuleChecker__skip_balanced(tokens, brace_pos, 33, 34);
    size_t i = (brace_pos + 1);
    while ((i + 1) < end) {
        const bool is_eff = is_word(src, tokens.ptr[i], 32497592573519461ULL, 7);
        const bool is_tot = is_word(src, tokens.ptr[(i + 1)], 465491488628ULL, 5);
        if (is_eff && is_tot) {
            return true;
        }
        i += 1;
    }
    return false;
}

AL_INTERNAL uint64_t SelfHostLinter__audit_body_with(al_span_u8 src, al_span_u64 tokens, size_t brace_pos, size_t max_fn_lines, size_t max_comp) {
    const size_t n = tokens.count;
    if ((brace_pos >= n) || (tok_kind(tokens.ptr[brace_pos]) != 33)) {
        return 0;
    }
    const size_t body_end = ModuleChecker__skip_balanced(tokens, brace_pos, 33, 34);
    if ((body_end <= brace_pos) || (body_end > n)) {
        return 0;
    }
    uint64_t mask = 0;
    const size_t b_start = tok_off(tokens.ptr[brace_pos]);
    const size_t b_end = tok_off(tokens.ptr[(body_end - 1)]);
    if (SelfHostLinter__count_lines_in(src, b_start, b_end) > max_fn_lines) {
        mask = (mask | 8);
    }
    if (SelfHostLinter__measure_complexity(tokens, brace_pos, body_end) > max_comp) {
        mask = (mask | 16);
    }
    return mask;
}

AL_INTERNAL uint64_t SelfHostLinter__audit_function_with(al_span_u8 src, al_span_u64 tokens, size_t fun_pos, size_t max_fn_lines, size_t max_comp, bool check_total) {
    const size_t n = tokens.count;
    uint64_t mask = 0;
    size_t j = (fun_pos + 2);
    if ((j < n) && (tok_kind(tokens.ptr[j]) == 45)) {
        j = ModuleChecker__skip_balanced(tokens, j, 45, 46);
    }
    if ((j < n) && (tok_kind(tokens.ptr[j]) == 35)) {
        if (SelfHostLinter__count_params(tokens, j) > SelfHostLinter__max_parameters()) {
            mask = (mask | 4);
        }
        j = ModuleChecker__skip_balanced(tokens, j, 35, 36);
    }
    j = ModuleChecker__find_fun_spec_or_body(src, tokens, j);
    if ((j < n) && is_word(src, tokens.ptr[j], 1667592307, 4)) {
        if (((j + 1) < n) && (tok_kind(tokens.ptr[(j + 1)]) == 33)) {
            if (check_total && SelfHostLinter__has_redundant_total(src, tokens, (j + 1))) {
                mask = (mask | 2);
            }
            j = ModuleChecker__skip_balanced(tokens, (j + 1), 33, 34);
        }
    }
    return (mask | SelfHostLinter__audit_body_with(src, tokens, j, max_fn_lines, max_comp));
}

AL_INTERNAL bool SelfHostLinter__isSnakeCaseIdentifier(al_span_u8 src, uint64_t token) {
    if (tok_kind(token) != 25) {
        return false;
    }
    const size_t off = tok_off(token);
    const size_t length = tok_len(token);
    if ((length < 2) || ((off + length) > src.count)) {
        return false;
    }
    if (src.ptr[off] == 95) {
        return false;
    }
    if ((((length >= 3) && (src.ptr[off] == 97)) && (src.ptr[(off + 1)] == 108)) && (src.ptr[(off + 2)] == 95)) {
        return false;
    }
    if ((((length >= 3) && (src.ptr[off] == 111)) && (src.ptr[(off + 1)] == 112)) && (src.ptr[(off + 2)] == 95)) {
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
    const uint8_t kind = tok_kind(tokens.ptr[index]);
    if ((((kind != 4) && (kind != 8)) && (kind != 11)) && (kind != 12)) {
        return false;
    }
    if ((index + 1) >= tokens.count) {
        return false;
    }
    if (((kind == 4) && (index > 0)) && is_word(src, tokens.ptr[(index - 1)], 111559249781102ULL, 6)) {
        return false;
    }
    return SelfHostLinter__isSnakeCaseIdentifier(src, tokens.ptr[(index + 1)]);
}

AL_INTERNAL uint64_t SelfHostLinter__lint_module_with(al_span_u8 src, al_span_u64 tokens, size_t max_file_lines, size_t max_fn_lines, size_t max_comp, bool check_total) {
    uint64_t mask = 0;
    if (SelfHostLinter__count_lines_in(src, 0, src.count) > max_file_lines) {
        mask = (mask | 1);
    }
    const size_t n = tokens.count;
    for (size_t i = 0; i < n; ++i) {
        if (SelfHostLinter__hasSnakeCaseDecl(src, tokens, i)) {
            mask = (mask | 32);
        }
        const bool is_native = ((i > 0) && is_word(src, tokens.ptr[(i - 1)], 111559249781102ULL, 6));
        if ((tok_kind(tokens.ptr[i]) == 4) && (!(is_native))) {
            mask = (mask | SelfHostLinter__audit_function_with(src, tokens, i, max_fn_lines, max_comp, check_total));
        }
    }
    return mask;
}

AL_INTERNAL uint64_t SelfHostLinter__lint_module(al_span_u8 src, al_span_u64 tokens) {
    return SelfHostLinter__lint_module_with(src, tokens, SelfHostLinter__max_file_lines(), SelfHostLinter__max_function_lines(), SelfHostLinter__max_complexity(), true);
}

AL_INTERNAL uint64_t al_lint_module(al_span_u8 src, al_span_u64 tokens) {
    return SelfHostLinter__lint_module(src, tokens);
}

uint64_t al_lint_module_with_limits(al_span_u8 src, al_span_u64 tokens, size_t max_file_lines, size_t max_fn_lines, size_t max_comp, bool check_total) {
    return SelfHostLinter__lint_module_with(src, tokens, max_file_lines, max_fn_lines, max_comp, check_total);
}

AL_INTERNAL bool SelfHostGraph__is_dag(size_t visited, size_t node_count) {
    return (visited == node_count);
}

AL_INTERNAL size_t SelfHostGraph__pop_zero_indegree(al_span_u32 indeg, al_span_u8 visited, size_t node_count) {
    for (size_t u = 0; u < node_count; ++u) {
        if ((((u < indeg.count) && (u < visited.count)) && (visited.ptr[u] == 0)) && (indeg.ptr[u] == 0)) {
            return u;
        }
    }
    return node_count;
}

AL_INTERNAL void SelfHostGraph__release_dependents(size_t u, al_span_u32 row_ptr, al_span_u32 col_idx, size_t node_count, al_span_u32 indeg) {
    if ((u + 1) >= row_ptr.count) {
        return;
    }
    const size_t start = ((size_t)(row_ptr.ptr[u]));
    const size_t end = ((size_t)(row_ptr.ptr[(u + 1)]));
    if ((start > end) || (end > col_idx.count)) {
        return;
    }
    for (size_t e = start; e < end; ++e) {
        const size_t v = ((size_t)(col_idx.ptr[e]));
        if (((v < node_count) && (v < indeg.count)) && (indeg.ptr[v] > 0)) {
            indeg.ptr[v] = (indeg.ptr[v] - 1);
        }
    }
}

AL_INTERNAL void SelfHostGraph__init_indegrees(size_t node_count, al_span_u32 row_ptr, al_span_u32 col_idx, al_span_u32 indeg) {
    for (size_t u = 0; u < node_count; ++u) {
        if ((u + 1) >= row_ptr.count) {
            continue;
        }
        const size_t start = ((size_t)(row_ptr.ptr[u]));
        const size_t end = ((size_t)(row_ptr.ptr[(u + 1)]));
        if ((start > end) || (end > col_idx.count)) {
            continue;
        }
        for (size_t e = start; e < end; ++e) {
            const size_t v = ((size_t)(col_idx.ptr[e]));
            if (v < node_count) {
                indeg.ptr[v] = (indeg.ptr[v] + 1);
            }
        }
    }
}

AL_INTERNAL size_t SelfHostGraph__kahn_topo_sort(size_t node_count, al_span_u32 row_ptr, al_span_u32 col_idx, al_span_u32 indeg, al_span_u8 visited, al_span_u32 out_order) {
    if (((node_count > indeg.count) || (node_count > visited.count)) || (node_count > out_order.count)) {
        return 0;
    }
    for (size_t i = 0; i < node_count; ++i) {
        indeg.ptr[i] = 0;
        visited.ptr[i] = 0;
    }
    SelfHostGraph__init_indegrees(node_count, row_ptr, col_idx, indeg);
    size_t written = 0;
    for (size_t _step = 0; _step < node_count; ++_step) {
        const size_t next_u = SelfHostGraph__pop_zero_indegree(indeg, visited, node_count);
        if (next_u >= node_count) {
            return written;
        }
        visited.ptr[next_u] = 1;
        out_order.ptr[written] = ((uint32_t)(next_u));
        written += 1;
        SelfHostGraph__release_dependents(next_u, row_ptr, col_idx, node_count, indeg);
    }
    return written;
}

size_t al_graph_kahn_sort(size_t node_count, al_span_u32 row_ptr, al_span_u32 col_idx, al_span_u32 indeg, al_span_u8 visited, al_span_u32 out_order) {
    return SelfHostGraph__kahn_topo_sort(node_count, row_ptr, col_idx, indeg, visited, out_order);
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

AL_INTERNAL uint32_t SsaIR__eval_const_op(uint8_t op, uint32_t a, uint32_t b) {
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

AL_INTERNAL bool SsaIR__is_const_reg(size_t reg, al_span_u8 is_const, al_span_u32 const_val) {
    return (((reg < is_const.count) && (reg < const_val.count)) && (is_const.ptr[reg] != 0));
}

AL_INTERNAL uint64_t SsaIR__fold_rhs_identity(uint64_t inst, uint8_t opcode, uint32_t d, uint32_t l, uint32_t rv) {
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

AL_INTERNAL uint64_t SsaIR__fold_select(uint64_t inst, uint32_t d, uint32_t l, uint32_t r, al_span_u8 is_const, al_span_u32 const_val) {
    const size_t ci = ((size_t)(SsaIR__imm20(inst)));
    if ((!(SsaIR__is_const_reg(ci, is_const, const_val)))) {
        return inst;
    }
    const uint32_t chosen = (((const_val.ptr[ci] != 0)) ? (l) : (r));
    const size_t chosen_i = ((size_t)(chosen));
    if (SsaIR__is_const_reg(chosen_i, is_const, const_val)) {
        return SsaIR__pack(1, d, 0, 0, const_val.ptr[chosen_i]);
    }
    return SsaIR__pack(8, d, chosen, 0, 0);
}

AL_INTERNAL bool SsaIR__is_binary_foldable(uint8_t opcode) {
    return (((((opcode >= 2) && (opcode <= 7)) || ((opcode >= 10) && (opcode <= 12))) || (opcode == 14)) || (opcode == 15));
}

AL_INTERNAL uint64_t SsaIR__fold_single(uint64_t inst, al_span_u8 is_const, al_span_u32 const_val) {
    const uint8_t opcode = SsaIR__op(inst);
    const uint32_t d = SsaIR__dst(inst);
    const uint32_t l = SsaIR__lhs(inst);
    const uint32_t r = SsaIR__rhs(inst);
    if (opcode == 13) {
        return SsaIR__fold_select(inst, d, l, r, is_const, const_val);
    }
    if (opcode == 8) {
        const size_t li = ((size_t)(l));
        return ((SsaIR__is_const_reg(li, is_const, const_val)) ? (SsaIR__pack(1, d, 0, 0, const_val.ptr[li])) : (inst));
    }
    if ((!(SsaIR__is_binary_foldable(opcode)))) {
        return inst;
    }
    if ((l == r) && ((opcode == 3) || (opcode == 5))) {
        return SsaIR__pack(1, d, 0, 0, 0);
    }
    const size_t li = ((size_t)(l));
    const size_t ri = ((size_t)(r));
    const bool lc = SsaIR__is_const_reg(li, is_const, const_val);
    const bool rc = SsaIR__is_const_reg(ri, is_const, const_val);
    if (lc && rc) {
        return SsaIR__pack(1, d, 0, 0, SsaIR__eval_const_op(opcode, const_val.ptr[li], const_val.ptr[ri]));
    }
    if (rc && (opcode <= 7)) {
        return SsaIR__fold_rhs_identity(inst, opcode, d, l, const_val.ptr[ri]);
    }
    return inst;
}

AL_INTERNAL size_t SsaIR__fold_stream(al_span_u64 insts, size_t count, al_span_u8 is_const, al_span_u32 const_val) {
    const size_t hi = (((count <= insts.count)) ? (count) : (insts.count));
    for (size_t i = 0; i < is_const.count; ++i) {
        is_const.ptr[i] = 0;
    }
    size_t simplified = 0;
    for (size_t i = 0; i < hi; ++i) {
        const uint64_t orig = insts.ptr[i];
        const uint64_t next = SsaIR__fold_single(orig, is_const, const_val);
        if (next != orig) {
            insts.ptr[i] = next;
            simplified += 1;
        }
        const size_t d = ((size_t)(SsaIR__dst(next)));
        if (((SsaIR__op(next) == 1) && (d < is_const.count)) && (d < const_val.count)) {
            is_const.ptr[d] = 1;
            const_val.ptr[d] = SsaIR__imm20(next);
        }
    }
    return simplified;
}

AL_INTERNAL size_t SsaIR__alloc_linear_scan(al_span_u64 insts, size_t count, uint32_t phys_regs, al_span_u32 vreg_to_phys) {
    const size_t hi = (((count <= insts.count)) ? (count) : (insts.count));
    const uint32_t pmax = (((phys_regs > 0)) ? (phys_regs) : (1));
    for (size_t i = 0; i < vreg_to_phys.count; ++i) {
        vreg_to_phys.ptr[i] = 65535;
    }
    size_t assigned = 0;
    uint32_t next_reg = 0;
    for (size_t i = 0; i < hi; ++i) {
        const uint8_t opcode = SsaIR__op(insts.ptr[i]);
        if (((opcode >= 1) && (opcode <= 15)) && (opcode != 9)) {
            const size_t d = ((size_t)(SsaIR__dst(insts.ptr[i])));
            if ((d < vreg_to_phys.count) && (vreg_to_phys.ptr[d] == 65535)) {
                vreg_to_phys.ptr[d] = next_reg;
                next_reg = ((((next_reg + 1) < pmax)) ? ((next_reg + 1)) : (0));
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

size_t al_ir_fold_stream(al_span_u64 insts, size_t count, al_span_u8 is_const, al_span_u32 const_val) {
    return SsaIR__fold_stream(insts, count, is_const, const_val);
}

size_t al_ir_alloc_regs(al_span_u64 insts, size_t count, uint32_t phys_regs, al_span_u32 vreg_to_phys) {
    return SsaIR__alloc_linear_scan(insts, count, phys_regs, vreg_to_phys);
}

AL_INTERNAL uint8_t AstToSsaIR__token_to_ssa_op(uint8_t kind) {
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

AL_INTERNAL uint64_t AstToSsaIR__hash_tok(al_span_u8 src, uint64_t tok) {
    const size_t off = tok_off(tok);
    const size_t len = tok_len(tok);
    uint64_t h = -3750763034362895579;
    for (size_t i = 0; i < len; ++i) {
        if ((off + i) < src.count) {
            h = ((h ^ ((uint64_t)(src.ptr[(off + i)]))) * 1099511628211ULL);
        }
    }
    return h;
}

AL_INTERNAL uint32_t AstToSsaIR__parse_dec(al_span_u8 src, uint64_t tok) {
    const size_t off = tok_off(tok);
    const size_t len = tok_len(tok);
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

AL_INTERNAL uint32_t AstToSsaIR__lookup_sym(uint64_t key, al_span_u64 sym_keys, al_span_u32 sym_regs, size_t sym_n) {
    for (size_t i = 0; i < sym_n; ++i) {
        if (((i < sym_keys.count) && (i < sym_regs.count)) && (sym_keys.ptr[i] == key)) {
            return sym_regs.ptr[i];
        }
    }
    return 65535;
}

AL_INTERNAL size_t AstToSsaIR__find_first_body(al_span_u8 src, al_span_u64 tokens) {
    const size_t n = tokens.count;
    for (size_t i = 0; i < n; ++i) {
        if (tok_kind(tokens.ptr[i]) == 4) {
            size_t j = (i + 2);
            if ((j < n) && (tok_kind(tokens.ptr[j]) == 35)) {
                j = ModuleChecker__skip_balanced(tokens, j, 35, 36);
            }
            j = ModuleChecker__find_fun_spec_or_body(src, tokens, j);
            if (((j < n) && is_word(src, tokens.ptr[j], 1667592307, 4)) && ((j + 1) < n)) {
                j = ModuleChecker__skip_balanced(tokens, (j + 1), 33, 34);
            }
            if ((j < n) && (tok_kind(tokens.ptr[j]) == 33)) {
                return j;
            }
        }
    }
    return n;
}

AL_INTERNAL uint32_t AstToSsaIR__emit_atom(al_span_u8 src, uint64_t tok, al_span_u64 sym_keys, al_span_u32 sym_regs, size_t sym_n, al_span_u32 state, al_span_u64 out_insts) {
    const uint8_t k = tok_kind(tok);
    if (k == 25) {
        const uint32_t found = AstToSsaIR__lookup_sym(AstToSsaIR__hash_tok(src, tok), sym_keys, sym_regs, sym_n);
        if (found != 65535) {
            return found;
        }
    }
    const uint32_t val = (((k == 26)) ? (AstToSsaIR__parse_dec(src, tok)) : ((((k == 23)) ? (1) : (0))));
    const uint32_t vreg = state.ptr[1];
    const size_t cnt = ((size_t)(state.ptr[0]));
    if ((cnt < out_insts.count) && (vreg < 4096)) {
        out_insts.ptr[cnt] = SsaIR__pack(1, vreg, 0, 0, val);
        state.ptr[0] = ((uint32_t)((cnt + 1)));
        state.ptr[1] = (vreg + 1);
    }
    return vreg;
}

AL_INTERNAL uint32_t AstToSsaIR__emit_select(uint32_t cond_reg, uint32_t then_reg, uint32_t else_reg, al_span_u32 state, al_span_u64 out_insts) {
    const uint32_t dst = state.ptr[1];
    const size_t cnt = ((size_t)(state.ptr[0]));
    if (((((cnt < out_insts.count) && (dst < 4096)) && (then_reg < 4096)) && (else_reg < 4096)) && (cond_reg < 4096)) {
        out_insts.ptr[cnt] = SsaIR__pack(13, dst, then_reg, else_reg, cond_reg);
        state.ptr[0] = ((uint32_t)((cnt + 1)));
        state.ptr[1] = (dst + 1);
        return dst;
    }
    return then_reg;
}

AL_INTERNAL uint32_t AstToSsaIR__lower_bin_expr(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t limit_idx, al_span_u64 sym_keys, al_span_u32 sym_regs, size_t sym_n, al_span_u32 state, al_span_u64 out_insts) {
    if (pos >= limit_idx) {
        return 0;
    }
    uint32_t acc = AstToSsaIR__emit_atom(src, tokens.ptr[pos], sym_keys, sym_regs, sym_n, state, out_insts);
    size_t cur = (pos + 1);
    while ((cur + 1) < limit_idx) {
        const uint8_t op = AstToSsaIR__token_to_ssa_op(tok_kind(tokens.ptr[cur]));
        if (op == 0) {
            state.ptr[2] = ((uint32_t)(cur));
            return acc;
        }
        const uint32_t rhs = AstToSsaIR__emit_atom(src, tokens.ptr[(cur + 1)], sym_keys, sym_regs, sym_n, state, out_insts);
        const uint32_t dst = state.ptr[1];
        const size_t cnt = ((size_t)(state.ptr[0]));
        if ((((cnt < out_insts.count) && (dst < 4096)) && (acc < 4096)) && (rhs < 4096)) {
            out_insts.ptr[cnt] = SsaIR__pack(op, dst, acc, rhs, 0);
            state.ptr[0] = ((uint32_t)((cnt + 1)));
            state.ptr[1] = (dst + 1);
            acc = dst;
        }
        cur += 2;
    }
    state.ptr[2] = ((uint32_t)(cur));
    return acc;
}

AL_INTERNAL uint32_t AstToSsaIR__lower_if_expr(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t limit_idx, al_span_u64 sym_keys, al_span_u32 sym_regs, size_t sym_n, al_span_u32 state, al_span_u64 out_insts) {
    const uint32_t cond_reg = AstToSsaIR__lower_bin_expr(src, tokens, (pos + 1), limit_idx, sym_keys, sym_regs, sym_n, state, out_insts);
    const size_t t_open = ((size_t)(state.ptr[2]));
    if ((t_open >= limit_idx) || (tok_kind(tokens.ptr[t_open]) != 33)) {
        return cond_reg;
    }
    const size_t t_end = ModuleChecker__skip_balanced(tokens, t_open, 33, 34);
    const size_t t_lim = (((t_end > 0)) ? ((t_end - 1)) : (0));
    const uint32_t then_reg = AstToSsaIR__lower_bin_expr(src, tokens, (t_open + 1), t_lim, sym_keys, sym_regs, sym_n, state, out_insts);
    if ((((t_end + 1) >= limit_idx) || (tok_kind(tokens.ptr[t_end]) != 15)) || (tok_kind(tokens.ptr[(t_end + 1)]) != 33)) {
        state.ptr[2] = ((uint32_t)(t_end));
        return then_reg;
    }
    const size_t e_open = (t_end + 1);
    const size_t e_end = ModuleChecker__skip_balanced(tokens, e_open, 33, 34);
    const size_t e_lim = (((e_end > 0)) ? ((e_end - 1)) : (0));
    const uint32_t else_reg = AstToSsaIR__lower_bin_expr(src, tokens, (e_open + 1), e_lim, sym_keys, sym_regs, sym_n, state, out_insts);
    state.ptr[2] = ((uint32_t)(e_end));
    return AstToSsaIR__emit_select(cond_reg, then_reg, else_reg, state, out_insts);
}

AL_INTERNAL uint32_t AstToSsaIR__lower_expr(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t limit_idx, al_span_u64 sym_keys, al_span_u32 sym_regs, size_t sym_n, al_span_u32 state, al_span_u64 out_insts) {
    if (pos >= limit_idx) {
        return 0;
    }
    if (tok_kind(tokens.ptr[pos]) == 14) {
        return AstToSsaIR__lower_if_expr(src, tokens, pos, limit_idx, sym_keys, sym_regs, sym_n, state, out_insts);
    }
    const uint32_t cond_reg = AstToSsaIR__lower_bin_expr(src, tokens, pos, limit_idx, sym_keys, sym_regs, sym_n, state, out_insts);
    const size_t qpos = ((size_t)(state.ptr[2]));
    if (((qpos + 2) < limit_idx) && (tok_kind(tokens.ptr[qpos]) == 44)) {
        const uint32_t then_reg = AstToSsaIR__lower_bin_expr(src, tokens, (qpos + 1), limit_idx, sym_keys, sym_regs, sym_n, state, out_insts);
        const size_t cpos = ((size_t)(state.ptr[2]));
        if (((cpos + 1) < limit_idx) && (tok_kind(tokens.ptr[cpos]) == 41)) {
            const uint32_t else_reg = AstToSsaIR__lower_bin_expr(src, tokens, (cpos + 1), limit_idx, sym_keys, sym_regs, sym_n, state, out_insts);
            return AstToSsaIR__emit_select(cond_reg, then_reg, else_reg, state, out_insts);
        }
    }
    return cond_reg;
}

AL_INTERNAL size_t AstToSsaIR__skip_to_eq(al_span_u64 tokens, size_t start, size_t end) {
    size_t i = start;
    while (i < end) {
        if (tok_kind(tokens.ptr[i]) == 47) {
            return i;
        }
        i += 1;
    }
    return end;
}

AL_INTERNAL size_t AstToSsaIR__lower_let_stmt(al_span_u8 src, al_span_u64 tokens, size_t i, size_t end, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out_insts) {
    if ((i + 2) >= end) {
        return end;
    }
    const uint64_t name_key = AstToSsaIR__hash_tok(src, tokens.ptr[(i + 1)]);
    const size_t eq_pos = AstToSsaIR__skip_to_eq(tokens, (i + 2), end);
    if ((eq_pos + 1) >= end) {
        return end;
    }
    const size_t sym_n = ((size_t)(state.ptr[3]));
    const uint32_t reg = AstToSsaIR__lower_expr(src, tokens, (eq_pos + 1), end, sym_keys, sym_regs, sym_n, state, out_insts);
    if ((sym_n < sym_keys.count) && (sym_n < sym_regs.count)) {
        sym_keys.ptr[sym_n] = name_key;
        sym_regs.ptr[sym_n] = reg;
        state.ptr[3] = ((uint32_t)((sym_n + 1)));
    }
    return ((size_t)(state.ptr[2]));
}

AL_INTERNAL size_t AstToSsaIR__lower_first_fun(al_span_u8 src, al_span_u64 tokens, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out_insts) {
    if (state.count < 4) {
        return 0;
    }
    state.ptr[0] = 0;
    state.ptr[1] = 0;
    state.ptr[2] = 0;
    state.ptr[3] = 0;
    const size_t bstart = AstToSsaIR__find_first_body(src, tokens);
    if (bstart >= tokens.count) {
        return 0;
    }
    const size_t bend = ModuleChecker__skip_balanced(tokens, bstart, 33, 34);
    const size_t lim = (((bend > 0)) ? ((bend - 1)) : (0));
    size_t i = (bstart + 1);
    uint32_t last_reg = 0;
    while (i < lim) {
        const uint8_t k = tok_kind(tokens.ptr[i]);
        if (k == 40) {
            i += 1;
            continue;
        }
        if ((k == 11) || (k == 12)) {
            i = AstToSsaIR__lower_let_stmt(src, tokens, i, lim, sym_keys, sym_regs, state, out_insts);
            continue;
        }
        const size_t expr_pos = (((k == 17)) ? ((i + 1)) : (i));
        last_reg = AstToSsaIR__lower_expr(src, tokens, expr_pos, lim, sym_keys, sym_regs, ((size_t)(state.ptr[3])), state, out_insts);
        i = ((size_t)(state.ptr[2]));
        if (k == 17) {
            break;
        }
    }
    const size_t cnt = ((size_t)(state.ptr[0]));
    if ((cnt < out_insts.count) && (last_reg < 4096)) {
        out_insts.ptr[cnt] = SsaIR__pack(9, 0, last_reg, 0, 0);
        state.ptr[0] = ((uint32_t)((cnt + 1)));
    }
    return ((size_t)(state.ptr[0]));
}

size_t al_lower_fn_to_ir(al_span_u8 src, al_span_u64 tokens, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out_insts) {
    return AstToSsaIR__lower_first_fun(src, tokens, sym_keys, sym_regs, state, out_insts);
}

AL_INTERNAL uint32_t ModToSsaIR__pack_call_imm(uint32_t callee_id, uint32_t argc) {
    return ((callee_id & 65535) | ((argc & 15) << 16));
}

AL_INTERNAL uint32_t ModToSsaIR__lookup_fn(al_span_u64 fn_keys, size_t fn_n, uint64_t key) {
    const size_t hi = (((fn_n <= fn_keys.count)) ? (fn_n) : (fn_keys.count));
    for (size_t i = 0; i < hi; ++i) {
        if (fn_keys.ptr[i] == key) {
            return ((uint32_t)(i));
        }
    }
    return 65535;
}

AL_INTERNAL uint32_t ModToSsaIR__lookup_sym(al_span_u64 sym_keys, al_span_u32 sym_regs, size_t sym_n, uint64_t key) {
    const size_t hi = ((((sym_n <= sym_keys.count) && (sym_n <= sym_regs.count))) ? (sym_n) : (0));
    uint32_t found = 65535;
    for (size_t i = 0; i < hi; ++i) {
        if (sym_keys.ptr[i] == key) {
            found = sym_regs.ptr[i];
        }
    }
    return found;
}

AL_INTERNAL void ModToSsaIR__push_inst(al_span_u64 out, al_span_u32 state, uint64_t word) {
    const size_t cnt = ((size_t)(state.ptr[0]));
    if (cnt < out.count) {
        out.ptr[cnt] = word;
        state.ptr[0] = ((uint32_t)((cnt + 1)));
    }
}

AL_INTERNAL uint32_t ModToSsaIR__parse_dec(al_span_u8 src, uint64_t tok) {
    const size_t off = tok_off(tok);
    const size_t len = tok_len(tok);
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

AL_INTERNAL uint32_t ModToSsaIR__lower_atom(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t lim, al_span_u64 fn_keys, size_t fn_n, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out) {
    if (pos >= lim) {
        state.ptr[2] = ((uint32_t)(pos));
        return 0;
    }
    const uint64_t tok = tokens.ptr[pos];
    const uint8_t k = tok_kind(tok);
    if (((k == 25) && ((pos + 2) < lim)) && (tok_kind(tokens.ptr[(pos + 1)]) == 35)) {
        const uint32_t cid = ModToSsaIR__lookup_fn(fn_keys, fn_n, AstToSsaIR__hash_tok(src, tok));
        if (cid < 65535) {
            return ModToSsaIR__lower_call(src, tokens, (pos + 2), lim, cid, fn_keys, fn_n, sym_keys, sym_regs, state, out);
        }
    }
    if (k == 25) {
        const uint32_t sym = ModToSsaIR__lookup_sym(sym_keys, sym_regs, ((size_t)(state.ptr[3])), AstToSsaIR__hash_tok(src, tok));
        state.ptr[2] = ((uint32_t)((pos + 1)));
        if (sym < 4096) {
            return sym;
        }
    }
    const uint32_t val = (((k == 26)) ? (ModToSsaIR__parse_dec(src, tok)) : ((((k == 23)) ? (1) : (0))));
    const uint32_t vreg = state.ptr[1];
    if (vreg < 4096) {
        ModToSsaIR__push_inst(out, state, SsaIR__pack(1, vreg, 0, 0, val));
        state.ptr[1] = (vreg + 1);
    }
    state.ptr[2] = ((uint32_t)((pos + 1)));
    return vreg;
}

AL_INTERNAL uint32_t ModToSsaIR__lower_call(al_span_u8 src, al_span_u64 tokens, size_t arg_start, size_t lim, uint32_t callee_id, al_span_u64 fn_keys, size_t fn_n, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out) {
    size_t cur = arg_start;
    uint32_t a0 = 0;
    uint32_t a1 = 0;
    uint32_t argc = 0;
    if ((cur < lim) && (tok_kind(tokens.ptr[cur]) != 36)) {
        a0 = ModToSsaIR__lower_expr(src, tokens, cur, lim, fn_keys, fn_n, sym_keys, sym_regs, state, out);
        argc = 1;
        cur = ((size_t)(state.ptr[2]));
        if ((cur < lim) && (tok_kind(tokens.ptr[cur]) == 39)) {
            a1 = ModToSsaIR__lower_expr(src, tokens, (cur + 1), lim, fn_keys, fn_n, sym_keys, sym_regs, state, out);
            argc = 2;
            cur = ((size_t)(state.ptr[2]));
        }
    }
    if ((cur < lim) && (tok_kind(tokens.ptr[cur]) == 36)) {
        cur += 1;
    }
    const uint32_t dst = state.ptr[1];
    if (((dst < 4096) && (a0 < 4096)) && (a1 < 4096)) {
        const uint32_t imm = ModToSsaIR__pack_call_imm(callee_id, argc);
        ModToSsaIR__push_inst(out, state, SsaIR__pack(18, dst, a0, a1, imm));
        state.ptr[1] = (dst + 1);
    }
    state.ptr[2] = ((uint32_t)(cur));
    return dst;
}

AL_INTERNAL uint32_t ModToSsaIR__lower_expr(al_span_u8 src, al_span_u64 tokens, size_t pos, size_t lim, al_span_u64 fn_keys, size_t fn_n, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out) {
    uint32_t acc = ModToSsaIR__lower_atom(src, tokens, pos, lim, fn_keys, fn_n, sym_keys, sym_regs, state, out);
    size_t cur = ((size_t)(state.ptr[2]));
    while ((cur + 1) < lim) {
        const uint8_t op = AstToSsaIR__token_to_ssa_op(tok_kind(tokens.ptr[cur]));
        if (op == 0) {
            state.ptr[2] = ((uint32_t)(cur));
            return acc;
        }
        const uint32_t rhs = ModToSsaIR__lower_atom(src, tokens, (cur + 1), lim, fn_keys, fn_n, sym_keys, sym_regs, state, out);
        cur = ((size_t)(state.ptr[2]));
        const uint32_t dst = state.ptr[1];
        if (((dst < 4096) && (acc < 4096)) && (rhs < 4096)) {
            ModToSsaIR__push_inst(out, state, SsaIR__pack(op, dst, acc, rhs, 0));
            state.ptr[1] = (dst + 1);
            acc = dst;
        }
    }
    state.ptr[2] = ((uint32_t)(cur));
    return acc;
}

AL_INTERNAL uint32_t ModToSsaIR__parse_params(al_span_u8 src, al_span_u64 tokens, size_t lparen, size_t rparen, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out) {
    uint32_t argc = 0;
    size_t i = (lparen + 1);
    while (i < rparen) {
        if (((tok_kind(tokens.ptr[i]) == 25) && ((i + 1) < rparen)) && (tok_kind(tokens.ptr[(i + 1)]) == 41)) {
            const uint32_t vreg = state.ptr[1];
            const size_t sn = ((size_t)(state.ptr[3]));
            if ((((vreg < 4096) && (argc < 4096)) && (sn < sym_keys.count)) && (sn < sym_regs.count)) {
                ModToSsaIR__push_inst(out, state, SsaIR__pack(17, vreg, argc, 0, 0));
                sym_keys.ptr[sn] = AstToSsaIR__hash_tok(src, tokens.ptr[i]);
                sym_regs.ptr[sn] = vreg;
                state.ptr[1] = (vreg + 1);
                state.ptr[3] = ((uint32_t)((sn + 1)));
                argc += 1;
            }
        }
        i += 1;
    }
    return argc;
}

AL_INTERNAL size_t ModToSsaIR__find_tok(al_span_u64 tokens, size_t start, size_t end, uint8_t kind) {
    size_t i = start;
    while (i < end) {
        if (tok_kind(tokens.ptr[i]) == kind) {
            return i;
        }
        i += 1;
    }
    return end;
}

AL_INTERNAL uint32_t ModToSsaIR__lower_let_in_fn(al_span_u8 src, al_span_u64 tokens, size_t i, size_t end, al_span_u64 fn_keys, size_t fn_n, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out) {
    const size_t eqp = ModToSsaIR__find_tok(tokens, (i + 2), end, 47);
    if ((eqp + 1) >= end) {
        state.ptr[2] = ((uint32_t)(end));
        return 0;
    }
    const uint64_t nk = AstToSsaIR__hash_tok(src, tokens.ptr[(i + 1)]);
    const uint32_t r = ModToSsaIR__lower_expr(src, tokens, (eqp + 1), end, fn_keys, fn_n, sym_keys, sym_regs, state, out);
    const size_t sn = ((size_t)(state.ptr[3]));
    if ((sn < sym_keys.count) && (sn < sym_regs.count)) {
        sym_keys.ptr[sn] = nk;
        sym_regs.ptr[sn] = r;
        state.ptr[3] = ((uint32_t)((sn + 1)));
    }
    return r;
}

AL_INTERNAL uint32_t ModToSsaIR__lower_fn_body(al_span_u8 src, al_span_u64 tokens, size_t start, size_t end, al_span_u64 fn_keys, size_t fn_n, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out) {
    uint32_t last_reg = 0;
    size_t i = start;
    while (i < end) {
        const uint8_t k = tok_kind(tokens.ptr[i]);
        if ((k == 11) || (k == 12)) {
            last_reg = ModToSsaIR__lower_let_in_fn(src, tokens, i, end, fn_keys, fn_n, sym_keys, sym_regs, state, out);
            i = ((size_t)(state.ptr[2]));
        } else {
            if (((k == 13) || (k == 25)) || (k == 26)) {
                const size_t sp = (((k == 13)) ? ((i + 1)) : (i));
                last_reg = ModToSsaIR__lower_expr(src, tokens, sp, end, fn_keys, fn_n, sym_keys, sym_regs, state, out);
                i = ((size_t)(state.ptr[2]));
            } else {
                i += 1;
            }
        }
    }
    return last_reg;
}

AL_INTERNAL size_t ModToSsaIR__lower_one_fn(al_span_u8 src, al_span_u64 tokens, size_t fn_kw_pos, uint32_t fn_id, al_span_u64 fn_keys, size_t fn_n, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out) {
    const size_t n = tokens.count;
    const size_t lp = ModToSsaIR__find_tok(tokens, (fn_kw_pos + 1), n, 35);
    if (lp >= n) {
        return n;
    }
    const size_t rp_after = ModuleChecker__skip_balanced(tokens, lp, 35, 36);
    const size_t lb = ModToSsaIR__find_tok(tokens, rp_after, n, 33);
    if (lb >= n) {
        return n;
    }
    const size_t rb_after = ModuleChecker__skip_balanced(tokens, lb, 33, 34);
    const size_t end = (((rb_after > 0)) ? ((rb_after - 1)) : (lb));
    const size_t rp = (((rp_after > 0)) ? ((rp_after - 1)) : (lp));
    const size_t begin_idx = ((size_t)(state.ptr[0]));
    state.ptr[1] = 0;
    state.ptr[3] = 0;
    ModToSsaIR__push_inst(out, state, SsaIR__pack(16, fn_id, 0, 0, 0));
    const uint32_t argc = ModToSsaIR__parse_params(src, tokens, lp, rp, sym_keys, sym_regs, state, out);
    if (begin_idx < out.count) {
        out.ptr[begin_idx] = SsaIR__pack(16, fn_id, argc, 0, 0);
    }
    const uint32_t last_reg = ModToSsaIR__lower_fn_body(src, tokens, (lb + 1), end, fn_keys, fn_n, sym_keys, sym_regs, state, out);
    if (last_reg < 4096) {
        ModToSsaIR__push_inst(out, state, SsaIR__pack(9, 0, last_reg, 0, 0));
    }
    return rb_after;
}

AL_INTERNAL size_t ModToSsaIR__lower_module(al_span_u8 src, al_span_u64 tokens, al_span_u64 fn_keys, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out) {
    if (state.count < 4) {
        return 0;
    }
    state.ptr[0] = 0;
    state.ptr[1] = 0;
    state.ptr[2] = 0;
    state.ptr[3] = 0;
    size_t fn_n = 0;
    for (size_t i = 0; i < tokens.count; ++i) {
        if (((tok_kind(tokens.ptr[i]) == 4) && ((i + 1) < tokens.count)) && (tok_kind(tokens.ptr[(i + 1)]) == 25)) {
            if (fn_n < fn_keys.count) {
                fn_keys.ptr[fn_n] = AstToSsaIR__hash_tok(src, tokens.ptr[(i + 1)]);
                fn_n += 1;
            }
        }
    }
    size_t cur = 0;
    uint32_t fn_id = 0;
    while ((cur < tokens.count) && (((size_t)(fn_id)) < fn_n)) {
        if (tok_kind(tokens.ptr[cur]) == 4) {
            cur = ModToSsaIR__lower_one_fn(src, tokens, cur, fn_id, fn_keys, fn_n, sym_keys, sym_regs, state, out);
            fn_id += 1;
        } else {
            cur += 1;
        }
    }
    return ((size_t)(state.ptr[0]));
}

size_t al_lower_module_to_ir(al_span_u8 src, al_span_u64 tokens, al_span_u64 fn_keys, al_span_u64 sym_keys, al_span_u32 sym_regs, al_span_u32 state, al_span_u64 out) {
    return ModToSsaIR__lower_module(src, tokens, fn_keys, sym_keys, sym_regs, state, out);
}

AL_INTERNAL uint32_t SsaArm64Backend__enc_movz64(uint32_t rd, uint32_t imm16) {
    return ((3531603968ULL | ((imm16 & 65535) << 5)) | (rd & 31));
}

AL_INTERNAL uint32_t SsaArm64Backend__enc_add64(uint32_t rd, uint32_t rn, uint32_t rm) {
    return (((2332033024ULL | ((rm & 31) << 16)) | ((rn & 31) << 5)) | (rd & 31));
}

AL_INTERNAL uint32_t SsaArm64Backend__enc_sub64(uint32_t rd, uint32_t rn, uint32_t rm) {
    return (((3405774848ULL | ((rm & 31) << 16)) | ((rn & 31) << 5)) | (rd & 31));
}

AL_INTERNAL uint32_t SsaArm64Backend__enc_mul64(uint32_t rd, uint32_t rn, uint32_t rm) {
    return (((2600500224ULL | ((rm & 31) << 16)) | ((rn & 31) << 5)) | (rd & 31));
}

AL_INTERNAL uint32_t SsaArm64Backend__enc_logic64(uint8_t op, uint32_t rd, uint32_t rn, uint32_t rm) {
    const uint32_t base = (((op == 5)) ? (3388997632ULL) : ((((op == 6)) ? (2315255808ULL) : (2852126720ULL))));
    return (((base | ((rm & 31) << 16)) | ((rn & 31) << 5)) | (rd & 31));
}

AL_INTERNAL uint32_t SsaArm64Backend__enc_mov64(uint32_t rd, uint32_t rm) {
    return ((2852127712ULL | ((rm & 31) << 16)) | (rd & 31));
}

AL_INTERNAL size_t SsaArm64Backend__write_word(al_span_u8 out, size_t pos, uint32_t inst) {
    if ((pos + 4) <= out.count) {
        out.ptr[pos] = ((uint8_t)((inst & 255)));
        out.ptr[(pos + 1)] = ((uint8_t)(((inst >> 8) & 255)));
        out.ptr[(pos + 2)] = ((uint8_t)(((inst >> 16) & 255)));
        out.ptr[(pos + 3)] = ((uint8_t)(((inst >> 24) & 255)));
    }
    return (pos + 4);
}

AL_INTERNAL uint32_t SsaArm64Backend__phys_of(uint32_t vreg, al_span_u32 reg_map) {
    const size_t idx = ((size_t)(vreg));
    if ((idx < reg_map.count) && (reg_map.ptr[idx] < 16)) {
        return reg_map.ptr[idx];
    }
    return (vreg & 15);
}

AL_INTERNAL size_t SsaArm64Backend__emit_one(uint64_t w, al_span_u32 reg_map, al_span_u8 out, size_t pos) {
    const uint8_t op = SsaIR__op(w);
    const uint32_t rd = SsaArm64Backend__phys_of(SsaIR__dst(w), reg_map);
    const uint32_t rn = SsaArm64Backend__phys_of(SsaIR__lhs(w), reg_map);
    const uint32_t rm = SsaArm64Backend__phys_of(SsaIR__rhs(w), reg_map);
    if (op == 1) {
        return SsaArm64Backend__write_word(out, pos, SsaArm64Backend__enc_movz64(rd, (SsaIR__imm20(w) & 65535)));
    }
    if (op == 2) {
        return SsaArm64Backend__write_word(out, pos, SsaArm64Backend__enc_add64(rd, rn, rm));
    }
    if (op == 3) {
        return SsaArm64Backend__write_word(out, pos, SsaArm64Backend__enc_sub64(rd, rn, rm));
    }
    if (op == 4) {
        return SsaArm64Backend__write_word(out, pos, SsaArm64Backend__enc_mul64(rd, rn, rm));
    }
    if ((op >= 5) && (op <= 7)) {
        return SsaArm64Backend__write_word(out, pos, SsaArm64Backend__enc_logic64(op, rd, rn, rm));
    }
    if (op == 8) {
        return SsaArm64Backend__write_word(out, pos, SsaArm64Backend__enc_mov64(rd, rn));
    }
    if (op == 9) {
        size_t p = pos;
        if (rn != 0) {
            p = SsaArm64Backend__write_word(out, p, SsaArm64Backend__enc_mov64(0, rn));
        }
        return SsaArm64Backend__write_word(out, p, 3596551104ULL);
    }
    return pos;
}

AL_INTERNAL size_t SsaArm64Backend__emit_arm64(al_span_u64 insts, size_t count, al_span_u32 reg_map, al_span_u8 out) {
    const size_t hi = (((count <= insts.count)) ? (count) : (insts.count));
    size_t p = 0;
    for (size_t i = 0; i < hi; ++i) {
        p = SsaArm64Backend__emit_one(insts.ptr[i], reg_map, out, p);
    }
    return p;
}

size_t al_ir_emit_arm64(al_span_u64 insts, size_t count, al_span_u32 reg_map, al_span_u8 out) {
    return SsaArm64Backend__emit_arm64(insts, count, reg_map, out);
}

AL_INTERNAL size_t SelfHostWasm__header_size(void) {
    return 8;
}

AL_INTERNAL size_t SelfHostWasm__encode_uleb32(uint32_t value, al_span_u8 out) {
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

AL_INTERNAL size_t SelfHostWasm__encode_sleb64(int64_t value, al_span_u8 out) {
    int64_t v = value;
    size_t n = 0;
    while (n < 10) {
        const uint8_t b_raw = ((uint8_t)((v & 127)));
        v = (v >> 7);
        const bool sign_bit = ((b_raw & 64) != 0);
        const bool done = (((v == 0) && (!(sign_bit))) || ((v == (-1)) && sign_bit));
        out.ptr[n] = ((done) ? (b_raw) : ((b_raw | 128)));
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

AL_INTERNAL size_t SelfHostWasm__push_uleb(al_span_u8 out, size_t pos, uint32_t value) {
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

AL_INTERNAL size_t SelfHostWasm__push_sleb(al_span_u8 out, size_t pos, int64_t value) {
    int64_t v = value;
    size_t p = pos;
    while (p < (pos + 10)) {
        const uint8_t b_raw = ((uint8_t)((v & 127)));
        v = (v >> 7);
        const bool sign_bit = ((b_raw & 64) != 0);
        const bool done = (((v == 0) && (!(sign_bit))) || ((v == (-1)) && sign_bit));
        if (p < out.count) {
            out.ptr[p] = ((done) ? (b_raw) : ((b_raw | 128)));
        }
        p += 1;
        if (done) {
            return p;
        }
    }
    return p;
}

AL_INTERNAL size_t SelfHostWasm__emit_ir_inst(uint64_t w, al_span_u8 body, size_t pos) {
    const uint8_t op = SsaIR__op(w);
    const uint32_t d = (SsaIR__dst(w) & 15);
    const uint32_t l = (SsaIR__lhs(w) & 15);
    const uint32_t r = (SsaIR__rhs(w) & 15);
    size_t p = pos;
    if (op == 1) {
        p = SelfHostWasm__pushByte(body, p, 65);
        p = SelfHostWasm__push_sleb(body, p, ((int64_t)(SsaIR__imm20(w))));
        p = SelfHostWasm__pushByte(body, p, 33);
        return SelfHostWasm__push_uleb(body, p, d);
    }
    if ((op >= 2) && (op <= 7)) {
        p = SelfHostWasm__pushByte(body, p, 32);
        p = SelfHostWasm__push_uleb(body, p, l);
        p = SelfHostWasm__pushByte(body, p, 32);
        p = SelfHostWasm__push_uleb(body, p, r);
        const uint8_t wop = (((op == 2)) ? (106) : ((((op == 3)) ? (107) : ((((op == 4)) ? (108) : ((((op == 5)) ? (115) : ((((op == 6)) ? (113) : (114))))))))));
        p = SelfHostWasm__pushByte(body, p, wop);
        p = SelfHostWasm__pushByte(body, p, 33);
        return SelfHostWasm__push_uleb(body, p, d);
    }
    if (op == 8) {
        p = SelfHostWasm__pushByte(body, p, 32);
        p = SelfHostWasm__push_uleb(body, p, l);
        p = SelfHostWasm__pushByte(body, p, 33);
        return SelfHostWasm__push_uleb(body, p, d);
    }
    if (op == 9) {
        p = SelfHostWasm__pushByte(body, p, 32);
        return SelfHostWasm__push_uleb(body, p, l);
    }
    return p;
}

AL_INTERNAL size_t SelfHostWasm__emit_ir_body(al_span_u64 insts, size_t count, al_span_u8 body) {
    size_t p = 0;
    p = SelfHostWasm__pushByte(body, p, 1);
    p = SelfHostWasm__pushByte(body, p, 16);
    p = SelfHostWasm__pushByte(body, p, 127);
    const size_t hi = (((count <= insts.count)) ? (count) : (insts.count));
    for (size_t i = 0; i < hi; ++i) {
        p = SelfHostWasm__emit_ir_inst(insts.ptr[i], body, p);
    }
    return SelfHostWasm__pushByte(body, p, 11);
}

AL_INTERNAL size_t SelfHostWasm__emit_ir_module(al_span_u64 insts, size_t count, al_span_u8 scratch, al_span_u8 out) {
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
    const size_t blen = SelfHostWasm__emit_ir_body(insts, count, scratch);
    const size_t body_hdr_len = (((blen < 128)) ? (1) : ((((blen < 16384)) ? (2) : (3))));
    const uint32_t sec_size = ((uint32_t)(((1 + body_hdr_len) + blen)));
    p = SelfHostWasm__pushByte(out, p, 10);
    p = SelfHostWasm__push_uleb(out, p, sec_size);
    p = SelfHostWasm__pushByte(out, p, 1);
    p = SelfHostWasm__push_uleb(out, p, ((uint32_t)(blen)));
    for (size_t i = 0; i < blen; ++i) {
        p = SelfHostWasm__pushByte(out, p, scratch.ptr[i]);
    }
    return p;
}

size_t al_wasm_encode_uleb(uint32_t value, al_span_u8 out) {
    if (out.count < 5) {
        return 0;
    }
    return SelfHostWasm__encode_uleb32(value, out);
}

size_t al_wasm_encode_sleb(int64_t value, al_span_u8 out) {
    if (out.count < 10) {
        return 0;
    }
    return SelfHostWasm__encode_sleb64(value, out);
}

size_t al_ir_emit_wasm(al_span_u64 insts, size_t count, al_span_u8 scratch, al_span_u8 out) {
    return SelfHostWasm__emit_ir_module(insts, count, scratch, out);
}

AL_INTERNAL bool SelfHostLLVM__is_binary_op(uint8_t op) {
    return ((op >= 2) && (op <= 7));
}

AL_INTERNAL bool SelfHostLLVM__is_cmp_op(uint8_t op) {
    return ((((op >= 10) && (op <= 12)) || (op == 14)) || (op == 15));
}

AL_INTERNAL size_t SelfHostLLVM__emit_byte(al_span_u8 out, size_t pos, uint8_t b) {
    if (pos < out.count) {
        out.ptr[pos] = b;
    }
    return (pos + 1);
}

AL_INTERNAL size_t SelfHostLLVM__emit_u32_dec(al_span_u8 out, size_t pos, uint32_t value) {
    if (value == 0) {
        return SelfHostLLVM__emit_byte(out, pos, 48);
    }
    size_t p = pos;
    uint32_t div = 1000000000;
    bool started = false;
    while (div > 0) {
        const uint32_t digit = ((value / div) % 10);
        if ((digit != 0) || started) {
            p = SelfHostLLVM__emit_byte(out, p, ((uint8_t)((48 + digit))));
            started = true;
        }
        div = (div / 10);
    }
    return p;
}

AL_INTERNAL size_t SelfHostLLVM__emit_reg(al_span_u8 out, size_t pos, uint32_t r) {
    size_t p = SelfHostLLVM__emit_byte(out, pos, 37);
    p = SelfHostLLVM__emit_byte(out, p, 118);
    return SelfHostLLVM__emit_u32_dec(out, p, r);
}

AL_INTERNAL size_t SelfHostLLVM__emit_i64_sp(al_span_u8 out, size_t pos) {
    size_t p = SelfHostLLVM__emit_byte(out, pos, 105);
    p = SelfHostLLVM__emit_byte(out, p, 54);
    p = SelfHostLLVM__emit_byte(out, p, 52);
    return SelfHostLLVM__emit_byte(out, p, 32);
}

AL_INTERNAL size_t SelfHostLLVM__emit_eq_sp(al_span_u8 out, size_t pos) {
    size_t p = SelfHostLLVM__emit_byte(out, pos, 32);
    p = SelfHostLLVM__emit_byte(out, p, 61);
    return SelfHostLLVM__emit_byte(out, p, 32);
}

AL_INTERNAL size_t SelfHostLLVM__emit_op_name(al_span_u8 out, size_t pos, uint8_t op) {
    size_t p = pos;
    if (op == 2) {
        p = SelfHostLLVM__emit_byte(out, p, 97);
        p = SelfHostLLVM__emit_byte(out, p, 100);
        p = SelfHostLLVM__emit_byte(out, p, 100);
        return SelfHostLLVM__emit_byte(out, p, 32);
    }
    if (op == 3) {
        p = SelfHostLLVM__emit_byte(out, p, 115);
        p = SelfHostLLVM__emit_byte(out, p, 117);
        p = SelfHostLLVM__emit_byte(out, p, 98);
        return SelfHostLLVM__emit_byte(out, p, 32);
    }
    if (op == 4) {
        p = SelfHostLLVM__emit_byte(out, p, 109);
        p = SelfHostLLVM__emit_byte(out, p, 117);
        p = SelfHostLLVM__emit_byte(out, p, 108);
        return SelfHostLLVM__emit_byte(out, p, 32);
    }
    if (op == 5) {
        p = SelfHostLLVM__emit_byte(out, p, 120);
        p = SelfHostLLVM__emit_byte(out, p, 111);
        p = SelfHostLLVM__emit_byte(out, p, 114);
        return SelfHostLLVM__emit_byte(out, p, 32);
    }
    if (op == 6) {
        p = SelfHostLLVM__emit_byte(out, p, 97);
        p = SelfHostLLVM__emit_byte(out, p, 110);
        p = SelfHostLLVM__emit_byte(out, p, 100);
        return SelfHostLLVM__emit_byte(out, p, 32);
    }
    p = SelfHostLLVM__emit_byte(out, p, 111);
    p = SelfHostLLVM__emit_byte(out, p, 114);
    return SelfHostLLVM__emit_byte(out, p, 32);
}

AL_INTERNAL size_t SelfHostLLVM__emit_header(al_span_u8 out) {
    size_t p = 0;
    p = SelfHostLLVM__emit_byte(out, p, 100);
    p = SelfHostLLVM__emit_byte(out, p, 101);
    p = SelfHostLLVM__emit_byte(out, p, 102);
    p = SelfHostLLVM__emit_byte(out, p, 105);
    p = SelfHostLLVM__emit_byte(out, p, 110);
    p = SelfHostLLVM__emit_byte(out, p, 101);
    p = SelfHostLLVM__emit_byte(out, p, 32);
    p = SelfHostLLVM__emit_i64_sp(out, p);
    p = SelfHostLLVM__emit_byte(out, p, 64);
    p = SelfHostLLVM__emit_byte(out, p, 97);
    p = SelfHostLLVM__emit_byte(out, p, 108);
    p = SelfHostLLVM__emit_byte(out, p, 95);
    p = SelfHostLLVM__emit_byte(out, p, 105);
    p = SelfHostLLVM__emit_byte(out, p, 114);
    p = SelfHostLLVM__emit_byte(out, p, 95);
    p = SelfHostLLVM__emit_byte(out, p, 101);
    p = SelfHostLLVM__emit_byte(out, p, 110);
    p = SelfHostLLVM__emit_byte(out, p, 116);
    p = SelfHostLLVM__emit_byte(out, p, 114);
    p = SelfHostLLVM__emit_byte(out, p, 121);
    p = SelfHostLLVM__emit_byte(out, p, 40);
    p = SelfHostLLVM__emit_byte(out, p, 41);
    p = SelfHostLLVM__emit_byte(out, p, 32);
    p = SelfHostLLVM__emit_byte(out, p, 123);
    p = SelfHostLLVM__emit_byte(out, p, 10);
    p = SelfHostLLVM__emit_byte(out, p, 101);
    p = SelfHostLLVM__emit_byte(out, p, 110);
    p = SelfHostLLVM__emit_byte(out, p, 116);
    p = SelfHostLLVM__emit_byte(out, p, 114);
    p = SelfHostLLVM__emit_byte(out, p, 121);
    p = SelfHostLLVM__emit_byte(out, p, 58);
    return SelfHostLLVM__emit_byte(out, p, 10);
}

AL_INTERNAL size_t SelfHostLLVM__emit_ascii(al_span_u8 out, size_t pos, uint64_t word, size_t n) {
    size_t p = pos;
    for (size_t i = 0; i < n; ++i) {
        p = SelfHostLLVM__emit_byte(out, p, ((uint8_t)(((word >> ((uint64_t)((i * 8)))) & 255))));
    }
    return p;
}

AL_INTERNAL size_t SelfHostLLVM__emit_cmp_pred(al_span_u8 out, size_t pos, uint8_t op) {
    if (op == 10) {
        return SelfHostLLVM__emit_ascii(out, pos, 2126181, 3);
    }
    if (op == 11) {
        return SelfHostLLVM__emit_ascii(out, pos, 544500851, 4);
    }
    if (op == 12) {
        return SelfHostLLVM__emit_ascii(out, pos, 544499571, 4);
    }
    if (op == 14) {
        return SelfHostLLVM__emit_ascii(out, pos, 2123118, 3);
    }
    return SelfHostLLVM__emit_ascii(out, pos, 543517811, 4);
}

AL_INTERNAL size_t SelfHostLLVM__emit_cmp_inst(uint8_t op, uint32_t d, uint32_t l, uint32_t r, al_span_u8 out, size_t pos) {
    size_t p = SelfHostLLVM__emit_ascii(out, pos, 25381, 2);
    p = SelfHostLLVM__emit_u32_dec(out, p, d);
    p = SelfHostLLVM__emit_ascii(out, p, 2337488480338197792ULL, 8);
    p = SelfHostLLVM__emit_cmp_pred(out, p, op);
    p = SelfHostLLVM__emit_i64_sp(out, p);
    p = SelfHostLLVM__emit_reg(out, p, l);
    p = SelfHostLLVM__emit_ascii(out, p, 8236, 2);
    p = SelfHostLLVM__emit_reg(out, p, r);
    p = SelfHostLLVM__emit_ascii(out, p, 2105354, 3);
    p = SelfHostLLVM__emit_reg(out, p, d);
    p = SelfHostLLVM__emit_ascii(out, p, 2338626483748093216ULL, 8);
    p = SelfHostLLVM__emit_ascii(out, p, 425824629097ULL, 5);
    p = SelfHostLLVM__emit_u32_dec(out, p, d);
    return SelfHostLLVM__emit_ascii(out, p, 735272464311874592ULL, 8);
}

AL_INTERNAL size_t SelfHostLLVM__emit_select_inst(uint32_t d, uint32_t c, uint32_t l, uint32_t r, al_span_u8 out, size_t pos) {
    size_t p = SelfHostLLVM__emit_ascii(out, pos, 25381, 2);
    p = SelfHostLLVM__emit_u32_dec(out, p, d);
    p = SelfHostLLVM__emit_ascii(out, p, 2337488480338197792ULL, 8);
    p = SelfHostLLVM__emit_ascii(out, p, 9064607551350126ULL, 7);
    p = SelfHostLLVM__emit_reg(out, p, c);
    p = SelfHostLLVM__emit_ascii(out, p, 35321981968428ULL, 6);
    p = SelfHostLLVM__emit_reg(out, p, d);
    p = SelfHostLLVM__emit_ascii(out, p, 7162249965381631264ULL, 8);
    p = SelfHostLLVM__emit_ascii(out, p, 27906842892509300ULL, 7);
    p = SelfHostLLVM__emit_u32_dec(out, p, d);
    p = SelfHostLLVM__emit_ascii(out, p, 35408623247404ULL, 6);
    p = SelfHostLLVM__emit_reg(out, p, l);
    p = SelfHostLLVM__emit_ascii(out, p, 35408623247404ULL, 6);
    p = SelfHostLLVM__emit_reg(out, p, r);
    return SelfHostLLVM__emit_byte(out, p, 10);
}

AL_INTERNAL size_t SelfHostLLVM__emit_inst(uint64_t w, al_span_u8 out, size_t pos) {
    const uint8_t op = SsaIR__op(w);
    const uint32_t d = SsaIR__dst(w);
    const uint32_t l = SsaIR__lhs(w);
    const uint32_t r = SsaIR__rhs(w);
    size_t p = SelfHostLLVM__emit_byte(out, pos, 32);
    p = SelfHostLLVM__emit_byte(out, p, 32);
    if (op == 1) {
        p = SelfHostLLVM__emit_reg(out, p, d);
        p = SelfHostLLVM__emit_eq_sp(out, p);
        p = SelfHostLLVM__emit_op_name(out, p, 2);
        p = SelfHostLLVM__emit_i64_sp(out, p);
        p = SelfHostLLVM__emit_byte(out, p, 48);
        p = SelfHostLLVM__emit_byte(out, p, 44);
        p = SelfHostLLVM__emit_byte(out, p, 32);
        p = SelfHostLLVM__emit_u32_dec(out, p, SsaIR__imm20(w));
        return SelfHostLLVM__emit_byte(out, p, 10);
    }
    if (SelfHostLLVM__is_binary_op(op)) {
        p = SelfHostLLVM__emit_reg(out, p, d);
        p = SelfHostLLVM__emit_eq_sp(out, p);
        p = SelfHostLLVM__emit_op_name(out, p, op);
        p = SelfHostLLVM__emit_i64_sp(out, p);
        p = SelfHostLLVM__emit_reg(out, p, l);
        p = SelfHostLLVM__emit_byte(out, p, 44);
        p = SelfHostLLVM__emit_byte(out, p, 32);
        p = SelfHostLLVM__emit_reg(out, p, r);
        return SelfHostLLVM__emit_byte(out, p, 10);
    }
    if (op == 8) {
        p = SelfHostLLVM__emit_reg(out, p, d);
        p = SelfHostLLVM__emit_eq_sp(out, p);
        p = SelfHostLLVM__emit_op_name(out, p, 2);
        p = SelfHostLLVM__emit_i64_sp(out, p);
        p = SelfHostLLVM__emit_reg(out, p, l);
        p = SelfHostLLVM__emit_byte(out, p, 44);
        p = SelfHostLLVM__emit_byte(out, p, 32);
        p = SelfHostLLVM__emit_byte(out, p, 48);
        return SelfHostLLVM__emit_byte(out, p, 10);
    }
    if (SelfHostLLVM__is_cmp_op(op)) {
        return SelfHostLLVM__emit_cmp_inst(op, d, l, r, out, p);
    }
    if (op == 13) {
        return SelfHostLLVM__emit_select_inst(d, SsaIR__imm20(w), l, r, out, p);
    }
    if (op == 9) {
        p = SelfHostLLVM__emit_byte(out, p, 114);
        p = SelfHostLLVM__emit_byte(out, p, 101);
        p = SelfHostLLVM__emit_byte(out, p, 116);
        p = SelfHostLLVM__emit_byte(out, p, 32);
        p = SelfHostLLVM__emit_i64_sp(out, p);
        p = SelfHostLLVM__emit_reg(out, p, l);
        return SelfHostLLVM__emit_byte(out, p, 10);
    }
    return pos;
}

AL_INTERNAL size_t SelfHostLLVM__emit_fn_header(al_span_u8 out, size_t pos, uint32_t fn_id, uint32_t argc) {
    size_t p = SelfHostLLVM__emit_ascii(out, pos, 9118724143867236ULL, 7);
    p = SelfHostLLVM__emit_i64_sp(out, p);
    p = SelfHostLLVM__emit_ascii(out, p, 26861508754170176ULL, 7);
    p = SelfHostLLVM__emit_u32_dec(out, p, fn_id);
    p = SelfHostLLVM__emit_byte(out, p, 40);
    for (size_t k = 0; k < ((size_t)(argc)); ++k) {
        if (k > 0) {
            p = SelfHostLLVM__emit_ascii(out, p, 8236, 2);
        }
        p = SelfHostLLVM__emit_i64_sp(out, p);
        p = SelfHostLLVM__emit_ascii(out, p, 28709, 2);
        p = SelfHostLLVM__emit_u32_dec(out, p, ((uint32_t)(k)));
    }
    p = SelfHostLLVM__emit_ascii(out, p, 175841321, 4);
    return SelfHostLLVM__emit_ascii(out, p, 2879043052793445ULL, 7);
}

AL_INTERNAL size_t SelfHostLLVM__emit_param_or_call(uint64_t w, al_span_u8 out, size_t pos) {
    const uint8_t op = SsaIR__op(w);
    const uint32_t d = SsaIR__dst(w);
    const uint32_t l = SsaIR__lhs(w);
    if (op == 17) {
        size_t p = SelfHostLLVM__emit_reg(out, pos, d);
        p = SelfHostLLVM__emit_eq_sp(out, p);
        p = SelfHostLLVM__emit_op_name(out, p, 2);
        p = SelfHostLLVM__emit_i64_sp(out, p);
        p = SelfHostLLVM__emit_ascii(out, p, 28709, 2);
        p = SelfHostLLVM__emit_u32_dec(out, p, l);
        return SelfHostLLVM__emit_ascii(out, p, 170926124, 4);
    }
    const uint32_t imm = SsaIR__imm20(w);
    const uint32_t cid = (imm & 65535);
    const uint32_t argc = ((imm >> 16) & 15);
    size_t p = SelfHostLLVM__emit_reg(out, pos, d);
    p = SelfHostLLVM__emit_eq_sp(out, p);
    p = SelfHostLLVM__emit_ascii(out, p, 139257995619ULL, 5);
    p = SelfHostLLVM__emit_i64_sp(out, p);
    p = SelfHostLLVM__emit_ascii(out, p, 26861508754170176ULL, 7);
    p = SelfHostLLVM__emit_u32_dec(out, p, cid);
    p = SelfHostLLVM__emit_byte(out, p, 40);
    if (argc >= 1) {
        p = SelfHostLLVM__emit_i64_sp(out, p);
        p = SelfHostLLVM__emit_reg(out, p, l);
    }
    if (argc >= 2) {
        p = SelfHostLLVM__emit_ascii(out, p, 8236, 2);
        p = SelfHostLLVM__emit_i64_sp(out, p);
        p = SelfHostLLVM__emit_reg(out, p, SsaIR__rhs(w));
    }
    return SelfHostLLVM__emit_ascii(out, p, 2601, 2);
}

AL_INTERNAL size_t SelfHostLLVM__emit_llvm_module(al_span_u64 insts, size_t count, al_span_u8 out) {
    if (out.count < 64) {
        return 0;
    }
    const size_t hi = (((count <= insts.count)) ? (count) : (insts.count));
    size_t p = 0;
    bool in_fn = false;
    for (size_t i = 0; i < hi; ++i) {
        const uint64_t w = insts.ptr[i];
        const uint8_t op = SsaIR__op(w);
        if (op == 16) {
            if (in_fn) {
                p = SelfHostLLVM__emit_ascii(out, p, 2685, 2);
            }
            p = SelfHostLLVM__emit_fn_header(out, p, SsaIR__dst(w), SsaIR__lhs(w));
            in_fn = true;
        } else {
            if ((op == 17) || (op == 18)) {
                p = SelfHostLLVM__emit_ascii(out, p, 8224, 2);
                p = SelfHostLLVM__emit_param_or_call(w, out, p);
            } else {
                p = SelfHostLLVM__emit_inst(w, out, p);
            }
        }
    }
    if (in_fn) {
        p = SelfHostLLVM__emit_ascii(out, p, 2685, 2);
    }
    return p;
}

AL_INTERNAL size_t SelfHostLLVM__emit_llvm_ir(al_span_u64 insts, size_t count, al_span_u8 out) {
    if (out.count < 64) {
        return 0;
    }
    size_t p = SelfHostLLVM__emit_header(out);
    const size_t hi = (((count <= insts.count)) ? (count) : (insts.count));
    for (size_t i = 0; i < hi; ++i) {
        p = SelfHostLLVM__emit_inst(insts.ptr[i], out, p);
    }
    p = SelfHostLLVM__emit_byte(out, p, 125);
    return SelfHostLLVM__emit_byte(out, p, 10);
}

size_t al_ir_emit_llvm_module(al_span_u64 insts, size_t count, al_span_u8 out) {
    return SelfHostLLVM__emit_llvm_module(insts, count, out);
}

size_t al_ir_emit_llvm(al_span_u64 insts, size_t count, al_span_u8 out) {
    return SelfHostLLVM__emit_llvm_ir(insts, count, out);
}

AL_INTERNAL size_t SelfHostC11__emit_byte(al_span_u8 out, size_t pos, uint8_t b) {
    if (pos < out.count) {
        out.ptr[pos] = b;
        return (pos + 1);
    }
    return pos;
}

AL_INTERNAL size_t SelfHostC11__emit_ascii(al_span_u8 out, size_t pos, uint64_t word, size_t n) {
    size_t p = pos;
    for (size_t i = 0; i < n; ++i) {
        p = SelfHostC11__emit_byte(out, p, ((uint8_t)(((word >> ((uint64_t)((i * 8)))) & 255))));
    }
    return p;
}

AL_INTERNAL size_t SelfHostC11__emit_u32_dec(al_span_u8 out, size_t pos, uint32_t v) {
    if (v == 0) {
        return SelfHostC11__emit_byte(out, pos, 48);
    }
    size_t p = pos;
    bool started = false;
    uint32_t div = 1000000;
    while (div > 0) {
        const uint32_t d = ((v / div) % 10);
        if ((d > 0) || started) {
            p = SelfHostC11__emit_byte(out, p, ((uint8_t)((48 + d))));
            started = true;
        }
        div = (div / 10);
    }
    return p;
}

AL_INTERNAL size_t SelfHostC11__emit_vreg(al_span_u8 out, size_t pos, uint32_t id) {
    const size_t p = SelfHostC11__emit_byte(out, pos, 118);
    return SelfHostC11__emit_u32_dec(out, p, id);
}

AL_INTERNAL size_t SelfHostC11__emit_i64_decl(al_span_u8 out, size_t pos, uint32_t d) {
    size_t p = SelfHostC11__emit_ascii(out, pos, 14696572485443616ULL, 7);
    p = SelfHostC11__emit_ascii(out, p, 2126943, 3);
    p = SelfHostC11__emit_vreg(out, p, d);
    return SelfHostC11__emit_ascii(out, p, 2112800, 3);
}

AL_INTERNAL size_t SelfHostC11__emit_bin_op(al_span_u8 out, size_t pos, uint8_t op) {
    switch (op) {
        case 2:
            return SelfHostC11__emit_ascii(out, pos, 2108192, 3);
        case 3:
            return SelfHostC11__emit_ascii(out, pos, 2108704, 3);
        case 4:
            return SelfHostC11__emit_ascii(out, pos, 2107936, 3);
        case 5:
            return SelfHostC11__emit_ascii(out, pos, 2121248, 3);
        case 6:
            return SelfHostC11__emit_ascii(out, pos, 2106912, 3);
        case 7:
            return SelfHostC11__emit_ascii(out, pos, 2128928, 3);
        case 10:
            return SelfHostC11__emit_ascii(out, pos, 540884256, 4);
        case 11:
            return SelfHostC11__emit_ascii(out, pos, 2112544, 3);
        case 12:
            return SelfHostC11__emit_ascii(out, pos, 2113056, 3);
        case 14:
            return SelfHostC11__emit_ascii(out, pos, 540877088, 4);
        default:
            return SelfHostC11__emit_ascii(out, pos, 540884000, 4);
    }
}

AL_INTERNAL size_t SelfHostC11__emit_fn_sig(al_span_u8 out, size_t pos, uint32_t fn_id, uint32_t argc) {
    size_t p = SelfHostC11__emit_ascii(out, pos, 32755775154974313ULL, 7);
    p = SelfHostC11__emit_ascii(out, p, 26861508754170144ULL, 7);
    p = SelfHostC11__emit_u32_dec(out, p, fn_id);
    p = SelfHostC11__emit_byte(out, p, 40);
    if (argc == 0) {
        p = SelfHostC11__emit_ascii(out, p, 1684631414, 4);
    } else {
        for (size_t k = 0; k < ((size_t)(argc)); ++k) {
            if (k > 0) {
                p = SelfHostC11__emit_ascii(out, p, 8236, 2);
            }
            p = SelfHostC11__emit_ascii(out, p, 32755775154974313ULL, 7);
            p = SelfHostC11__emit_ascii(out, p, 28704, 2);
            p = SelfHostC11__emit_u32_dec(out, p, ((uint32_t)(k)));
        }
    }
    return SelfHostC11__emit_byte(out, p, 41);
}

AL_INTERNAL size_t SelfHostC11__emit_call_inst(uint64_t w, al_span_u8 out, size_t pos) {
    const uint32_t d = SsaIR__dst(w);
    const uint32_t a0 = SsaIR__lhs(w);
    const uint32_t a1 = SsaIR__rhs(w);
    const uint32_t imm = SsaIR__imm20(w);
    const uint32_t cid = (imm & 65535);
    const uint32_t argc = ((imm >> 16) & 15);
    size_t p = SelfHostC11__emit_i64_decl(out, pos, d);
    p = SelfHostC11__emit_ascii(out, p, 104927768570977ULL, 6);
    p = SelfHostC11__emit_u32_dec(out, p, cid);
    p = SelfHostC11__emit_byte(out, p, 40);
    if (argc >= 1) {
        p = SelfHostC11__emit_vreg(out, p, a0);
    }
    if (argc >= 2) {
        p = SelfHostC11__emit_ascii(out, p, 8236, 2);
        p = SelfHostC11__emit_vreg(out, p, a1);
    }
    return SelfHostC11__emit_ascii(out, p, 670505, 3);
}

AL_INTERNAL size_t SelfHostC11__emit_body_inst(uint64_t w, al_span_u8 out, size_t pos) {
    const uint8_t op = SsaIR__op(w);
    const uint32_t d = SsaIR__dst(w);
    const uint32_t l = SsaIR__lhs(w);
    const uint32_t r = SsaIR__rhs(w);
    if (op == 1) {
        size_t p = SelfHostC11__emit_i64_decl(out, pos, d);
        p = SelfHostC11__emit_u32_dec(out, p, SsaIR__imm20(w));
        return SelfHostC11__emit_ascii(out, p, 2619, 2);
    }
    if (op == 17) {
        size_t p = SelfHostC11__emit_i64_decl(out, pos, d);
        p = SelfHostC11__emit_byte(out, p, 112);
        p = SelfHostC11__emit_u32_dec(out, p, l);
        return SelfHostC11__emit_ascii(out, p, 2619, 2);
    }
    if (op == 18) {
        return SelfHostC11__emit_call_inst(w, out, pos);
    }
    if (op == 8) {
        size_t p = SelfHostC11__emit_i64_decl(out, pos, d);
        p = SelfHostC11__emit_vreg(out, p, l);
        return SelfHostC11__emit_ascii(out, p, 2619, 2);
    }
    if (op == 13) {
        size_t p = SelfHostC11__emit_i64_decl(out, pos, d);
        p = SelfHostC11__emit_vreg(out, p, SsaIR__imm20(w));
        p = SelfHostC11__emit_ascii(out, p, 2113312, 3);
        p = SelfHostC11__emit_vreg(out, p, l);
        p = SelfHostC11__emit_ascii(out, p, 2112032, 3);
        p = SelfHostC11__emit_vreg(out, p, r);
        return SelfHostC11__emit_ascii(out, p, 2619, 2);
    }
    if (op == 9) {
        size_t p = SelfHostC11__emit_ascii(out, pos, 32217290123649056ULL, 7);
        p = SelfHostC11__emit_ascii(out, p, 8302, 2);
        p = SelfHostC11__emit_vreg(out, p, l);
        return SelfHostC11__emit_ascii(out, p, 2619, 2);
    }
    size_t p = SelfHostC11__emit_i64_decl(out, pos, d);
    p = SelfHostC11__emit_vreg(out, p, l);
    p = SelfHostC11__emit_bin_op(out, p, op);
    p = SelfHostC11__emit_vreg(out, p, r);
    return SelfHostC11__emit_ascii(out, p, 2619, 2);
}

AL_INTERNAL size_t SelfHostC11__emit_c11(al_span_u64 insts, size_t count, al_span_u8 out) {
    if (out.count < 64) {
        return 0;
    }
    const size_t hi = (((count <= insts.count)) ? (count) : (insts.count));
    size_t p = SelfHostC11__emit_ascii(out, 0, 28276606056163619ULL, 7);
    p = SelfHostC11__emit_ascii(out, p, 110451312304229ULL, 6);
    p = SelfHostC11__emit_ascii(out, p, 2883366944009833ULL, 7);
    for (size_t i = 0; i < hi; ++i) {
        if (SsaIR__op(insts.ptr[i]) == 16) {
            p = SelfHostC11__emit_fn_sig(out, p, SsaIR__dst(insts.ptr[i]), SsaIR__lhs(insts.ptr[i]));
            p = SelfHostC11__emit_ascii(out, p, 2619, 2);
        }
    }
    bool in_fn = false;
    for (size_t i = 0; i < hi; ++i) {
        const uint64_t w = insts.ptr[i];
        if (SsaIR__op(w) == 16) {
            if (in_fn) {
                p = SelfHostC11__emit_ascii(out, p, 2685, 2);
            }
            p = SelfHostC11__emit_fn_sig(out, p, SsaIR__dst(w), SsaIR__lhs(w));
            p = SelfHostC11__emit_ascii(out, p, 686880, 3);
            in_fn = true;
        } else {
            p = SelfHostC11__emit_body_inst(w, out, p);
        }
    }
    if (in_fn) {
        p = SelfHostC11__emit_ascii(out, p, 2685, 2);
    }
    return p;
}

size_t al_ir_emit_c11(al_span_u64 insts, size_t count, al_span_u8 out) {
    return SelfHostC11__emit_c11(insts, count, out);
}

AL_INTERNAL size_t SelfHostMachO__header_size(void) {
    return 208;
}

AL_INTERNAL size_t SelfHostMachO__write_le32(al_span_u8 out, size_t pos, uint32_t v) {
    if ((pos + 4) <= out.count) {
        out.ptr[pos] = ((uint8_t)((v & 255)));
        out.ptr[(pos + 1)] = ((uint8_t)(((v >> 8) & 255)));
        out.ptr[(pos + 2)] = ((uint8_t)(((v >> 16) & 255)));
        out.ptr[(pos + 3)] = ((uint8_t)(((v >> 24) & 255)));
    }
    return (pos + 4);
}

AL_INTERNAL size_t SelfHostMachO__write_le64(al_span_u8 out, size_t pos, uint64_t v) {
    const size_t mid = SelfHostMachO__write_le32(out, pos, ((uint32_t)((v & 4294967295ULL))));
    return SelfHostMachO__write_le32(out, mid, ((uint32_t)(((v >> 32) & 4294967295ULL))));
}

AL_INTERNAL size_t SelfHostMachO__write_name16(al_span_u8 out, size_t pos, uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, uint8_t b4, uint8_t b5) {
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

AL_INTERNAL size_t SelfHostMachO__count_dir_entries(al_span_u64 fn_dir) {
    size_t n = 0;
    for (size_t i = 0; i < fn_dir.count; ++i) {
        if (fn_dir.ptr[i] == 0) {
            return n;
        }
        n += 1;
    }
    return n;
}

AL_INTERNAL size_t SelfHostMachO__measure_strtab(al_span_u64 tokens, al_span_u64 fn_dir, size_t nsyms) {
    size_t sz = 1;
    for (size_t i = 0; i < nsyms; ++i) {
        const size_t tidx = ((size_t)(((fn_dir.ptr[i] >> 32) & 4294967295ULL)));
        const size_t nlen = (((tidx < tokens.count)) ? (tok_len(tokens.ptr[tidx])) : (0));
        sz += ((1 + nlen) + 1);
    }
    return ((sz + 3) & (~(3)));
}

AL_INTERNAL size_t SelfHostMachO__emit_headers(al_span_u8 out, size_t text_len, size_t reloff, size_t nreloc, size_t symoff, size_t nsyms, size_t stroff, size_t strsize) {
    size_t p = 0;
    p = SelfHostMachO__write_le32(out, p, 4277009103ULL);
    p = SelfHostMachO__write_le32(out, p, 16777228);
    p = SelfHostMachO__write_le32(out, p, 0);
    p = SelfHostMachO__write_le32(out, p, 1);
    p = SelfHostMachO__write_le32(out, p, 2);
    p = SelfHostMachO__write_le32(out, p, 176);
    p = SelfHostMachO__write_le32(out, p, 8192);
    p = SelfHostMachO__write_le32(out, p, 0);
    p = SelfHostMachO__write_le32(out, p, 25);
    p = SelfHostMachO__write_le32(out, p, 152);
    p = SelfHostMachO__write_name16(out, p, 0, 0, 0, 0, 0, 0);
    p = SelfHostMachO__write_le64(out, p, 0);
    p = SelfHostMachO__write_le64(out, p, ((uint64_t)(text_len)));
    p = SelfHostMachO__write_le64(out, p, 208);
    p = SelfHostMachO__write_le64(out, p, ((uint64_t)(text_len)));
    p = SelfHostMachO__write_le32(out, p, 7);
    p = SelfHostMachO__write_le32(out, p, 5);
    p = SelfHostMachO__write_le32(out, p, 1);
    p = SelfHostMachO__write_le32(out, p, 0);
    p = SelfHostMachO__write_name16(out, p, 95, 95, 116, 101, 120, 116);
    p = SelfHostMachO__write_name16(out, p, 95, 95, 84, 69, 88, 84);
    p = SelfHostMachO__write_le64(out, p, 0);
    p = SelfHostMachO__write_le64(out, p, ((uint64_t)(text_len)));
    p = SelfHostMachO__write_le32(out, p, 208);
    p = SelfHostMachO__write_le32(out, p, 2);
    p = SelfHostMachO__write_le32(out, p, ((uint32_t)(reloff)));
    p = SelfHostMachO__write_le32(out, p, ((uint32_t)(nreloc)));
    p = SelfHostMachO__write_le32(out, p, 2147484672ULL);
    p = SelfHostMachO__write_le32(out, p, 0);
    p = SelfHostMachO__write_le32(out, p, 0);
    p = SelfHostMachO__write_le32(out, p, 0);
    p = SelfHostMachO__write_le32(out, p, 2);
    p = SelfHostMachO__write_le32(out, p, 24);
    p = SelfHostMachO__write_le32(out, p, ((uint32_t)(symoff)));
    p = SelfHostMachO__write_le32(out, p, ((uint32_t)(nsyms)));
    p = SelfHostMachO__write_le32(out, p, ((uint32_t)(stroff)));
    return SelfHostMachO__write_le32(out, p, ((uint32_t)(strsize)));
}

AL_INTERNAL void SelfHostMachO__write_symtab_and_strtab(al_span_u8 src, al_span_u64 tokens, al_span_u64 fn_dir, size_t nsyms, size_t symoff, size_t stroff, size_t strsize, al_span_u8 out) {
    for (size_t i = 0; i < strsize; ++i) {
        if ((stroff + i) < out.count) {
            out.ptr[(stroff + i)] = 0;
        }
    }
    size_t str_cur = 1;
    for (size_t i = 0; i < nsyms; ++i) {
        const uint64_t entry = fn_dir.ptr[i];
        const size_t tidx = ((size_t)(((entry >> 32) & 4294967295ULL)));
        const uint64_t fn_off = ((entry >> 16) & 65535);
        const size_t nlist_pos = (symoff + (i * 16));
        const size_t _a = SelfHostMachO__write_le32(out, nlist_pos, ((uint32_t)(str_cur)));
        (void)_a;
        const size_t _b = SelfHostMachO__write_le32(out, (nlist_pos + 4), 271);
        (void)_b;
        const size_t _c = SelfHostMachO__write_le64(out, (nlist_pos + 8), fn_off);
        (void)_c;
        if ((stroff + str_cur) < out.count) {
            out.ptr[(stroff + str_cur)] = 95;
        }
        str_cur += 1;
        if (tidx < tokens.count) {
            const size_t noff = tok_off(tokens.ptr[tidx]);
            const size_t nlen = tok_len(tokens.ptr[tidx]);
            for (size_t k = 0; k < nlen; ++k) {
                if (((noff + k) < src.count) && (((stroff + str_cur) + k) < out.count)) {
                    out.ptr[((stroff + str_cur) + k)] = src.ptr[(noff + k)];
                }
            }
            str_cur += nlen;
        }
        if ((stroff + str_cur) < out.count) {
            out.ptr[(stroff + str_cur)] = 0;
        }
        str_cur += 1;
    }
}

AL_INTERNAL size_t SelfHostMachO__emit_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, al_span_u8 out) {
    const size_t nsyms = SelfHostMachO__count_dir_entries(fn_dir);
    const size_t aligned_text = ((text_len + 3) & (~(3)));
    const size_t symoff = (SelfHostMachO__header_size() + aligned_text);
    const size_t stroff = (symoff + (nsyms * 16));
    const size_t strsize = SelfHostMachO__measure_strtab(tokens, fn_dir, nsyms);
    const size_t total = (stroff + strsize);
    if (total > out.count) {
        return 0;
    }
    const size_t p = SelfHostMachO__emit_headers(out, text_len, 0, 0, symoff, nsyms, stroff, strsize);
    for (size_t i = 0; i < aligned_text; ++i) {
        out.ptr[(p + i)] = ((((i < text_len) && (i < code.count))) ? (code.ptr[i]) : (0));
    }
    SelfHostMachO__write_symtab_and_strtab(src, tokens, fn_dir, nsyms, symoff, stroff, strsize, out);
    return total;
}

AL_INTERNAL size_t SelfHostMachO__emit_object_with_branch26_reloc(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, uint32_t reloc_addr, al_span_u8 ext_sym, al_span_u8 out) {
    const size_t local_syms = SelfHostMachO__count_dir_entries(fn_dir);
    const size_t nsyms = (local_syms + 1);
    const size_t aligned_text = ((text_len + 3) & (~(3)));
    const size_t reloff = (SelfHostMachO__header_size() + aligned_text);
    const size_t symoff = (reloff + 8);
    const size_t stroff = (symoff + (nsyms * 16));
    const size_t base_str = SelfHostMachO__measure_strtab(tokens, fn_dir, local_syms);
    const size_t strsize = ((((base_str + ext_sym.count) + 2) + 3) & (~(3)));
    const size_t total = (stroff + strsize);
    if (total > out.count) {
        return 0;
    }
    const size_t p = SelfHostMachO__emit_headers(out, text_len, reloff, 1, symoff, nsyms, stroff, strsize);
    for (size_t i = 0; i < aligned_text; ++i) {
        out.ptr[(p + i)] = ((((i < text_len) && (i < code.count))) ? (code.ptr[i]) : (0));
    }
    const size_t _r1 = SelfHostMachO__write_le32(out, reloff, reloc_addr);
    (void)_r1;
    const uint32_t r_info = (((uint32_t)(local_syms)) | 754974720);
    const size_t _r2 = SelfHostMachO__write_le32(out, (reloff + 4), r_info);
    (void)_r2;
    SelfHostMachO__write_symtab_and_strtab(src, tokens, fn_dir, local_syms, symoff, stroff, strsize, out);
    const size_t ext_str_off = base_str;
    const size_t ext_nlist = (symoff + (local_syms * 16));
    const size_t _e1 = SelfHostMachO__write_le32(out, ext_nlist, ((uint32_t)(ext_str_off)));
    (void)_e1;
    const size_t _e2 = SelfHostMachO__write_le32(out, (ext_nlist + 4), 1);
    (void)_e2;
    const size_t _e3 = SelfHostMachO__write_le64(out, (ext_nlist + 8), 0);
    (void)_e3;
    for (size_t k = 0; k < ext_sym.count; ++k) {
        if (((stroff + ext_str_off) + k) < out.count) {
            out.ptr[((stroff + ext_str_off) + k)] = ext_sym.ptr[k];
        }
    }
    return total;
}

size_t al_emit_macho_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, al_span_u8 out) {
    return SelfHostMachO__emit_object(src, tokens, code, text_len, fn_dir, out);
}

AL_INTERNAL size_t al_emit_macho_object_reloc(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, uint32_t reloc_addr, al_span_u8 ext_sym, al_span_u8 out) {
    return SelfHostMachO__emit_object_with_branch26_reloc(src, tokens, code, text_len, fn_dir, reloc_addr, ext_sym, out);
}

AL_INTERNAL size_t SelfHostElf64__ehdr_size(void) {
    return 64;
}

AL_INTERNAL size_t SelfHostElf64__shdr_size(void) {
    return 64;
}

AL_INTERNAL size_t SelfHostElf64__sym_size(void) {
    return 24;
}

AL_INTERNAL size_t SelfHostElf64__align8(size_t n) {
    return ((n + 7) & (~(7)));
}

AL_INTERNAL size_t SelfHostElf64__write_le16(al_span_u8 out, size_t pos, uint16_t v) {
    if ((pos + 2) <= out.count) {
        out.ptr[pos] = ((uint8_t)((v & 255)));
        out.ptr[(pos + 1)] = ((uint8_t)(((v >> 8) & 255)));
    }
    return (pos + 2);
}

AL_INTERNAL size_t SelfHostElf64__write_le32(al_span_u8 out, size_t pos, uint32_t v) {
    if ((pos + 4) <= out.count) {
        out.ptr[pos] = ((uint8_t)((v & 255)));
        out.ptr[(pos + 1)] = ((uint8_t)(((v >> 8) & 255)));
        out.ptr[(pos + 2)] = ((uint8_t)(((v >> 16) & 255)));
        out.ptr[(pos + 3)] = ((uint8_t)(((v >> 24) & 255)));
    }
    return (pos + 4);
}

AL_INTERNAL size_t SelfHostElf64__write_le64(al_span_u8 out, size_t pos, uint64_t v) {
    const size_t mid = SelfHostElf64__write_le32(out, pos, ((uint32_t)((v & 4294967295ULL))));
    return SelfHostElf64__write_le32(out, mid, ((uint32_t)(((v >> 32) & 4294967295ULL))));
}

AL_INTERNAL size_t SelfHostElf64__count_syms(al_span_u64 fn_dir) {
    size_t n = 0;
    for (size_t i = 0; i < fn_dir.count; ++i) {
        if (fn_dir.ptr[i] == 0) {
            return n;
        }
        n += 1;
    }
    return n;
}

AL_INTERNAL size_t SelfHostElf64__measure_strtab(al_span_u64 tokens, al_span_u64 fn_dir, size_t nsyms) {
    size_t sz = 1;
    for (size_t i = 0; i < nsyms; ++i) {
        const size_t tidx = ((size_t)(((fn_dir.ptr[i] >> 32) & 4294967295ULL)));
        const size_t nlen = (((tidx < tokens.count)) ? (tok_len(tokens.ptr[tidx])) : (0));
        sz += (nlen + 1);
    }
    return SelfHostElf64__align8(sz);
}

AL_INTERNAL void SelfHostElf64__write_ehdr(al_span_u8 out, uint16_t machine, size_t shoff) {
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
    p = SelfHostElf64__write_le16(out, p, 1);
    p = SelfHostElf64__write_le16(out, p, machine);
    p = SelfHostElf64__write_le32(out, p, 1);
    p = SelfHostElf64__write_le64(out, p, 0);
    p = SelfHostElf64__write_le64(out, p, 0);
    p = SelfHostElf64__write_le64(out, p, ((uint64_t)(shoff)));
    p = SelfHostElf64__write_le32(out, p, 0);
    p = SelfHostElf64__write_le16(out, p, 64);
    p = SelfHostElf64__write_le16(out, p, 0);
    p = SelfHostElf64__write_le16(out, p, 0);
    p = SelfHostElf64__write_le16(out, p, 64);
    p = SelfHostElf64__write_le16(out, p, 5);
    const size_t _end = SelfHostElf64__write_le16(out, p, 4);
    (void)_end;
}

AL_INTERNAL size_t SelfHostElf64__write_shdr(al_span_u8 out, size_t pos, uint32_t name_off, uint32_t sh_type, uint64_t flags, size_t offset) {
    size_t p = pos;
    p = SelfHostElf64__write_le32(out, p, name_off);
    p = SelfHostElf64__write_le32(out, p, sh_type);
    p = SelfHostElf64__write_le64(out, p, flags);
    p = SelfHostElf64__write_le64(out, p, 0);
    return SelfHostElf64__write_le64(out, p, ((uint64_t)(offset)));
}

AL_INTERNAL size_t SelfHostElf64__write_shdr_tail(al_span_u8 out, size_t pos, size_t size, uint32_t link, uint32_t info, uint64_t entsize) {
    size_t p = pos;
    p = SelfHostElf64__write_le64(out, p, ((uint64_t)(size)));
    p = SelfHostElf64__write_le32(out, p, link);
    p = SelfHostElf64__write_le32(out, p, info);
    p = SelfHostElf64__write_le64(out, p, 8);
    return SelfHostElf64__write_le64(out, p, entsize);
}

AL_INTERNAL void SelfHostElf64__write_shstrtab(al_span_u8 out, size_t pos) {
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

AL_INTERNAL void SelfHostElf64__write_syms_and_strings(al_span_u8 src, al_span_u64 tokens, al_span_u64 fn_dir, size_t nsyms, size_t symoff, size_t stroff, al_span_u8 out) {
    for (size_t i = 0; i < 24; ++i) {
        if ((symoff + i) < out.count) {
            out.ptr[(symoff + i)] = 0;
        }
    }
    if (stroff < out.count) {
        out.ptr[stroff] = 0;
    }
    size_t str_cur = 1;
    for (size_t i = 0; i < nsyms; ++i) {
        const uint64_t entry = fn_dir.ptr[i];
        const uint64_t code_off = ((entry >> 16) & 65535);
        const size_t tidx = ((size_t)(((entry >> 32) & 4294967295ULL)));
        const size_t sp = (symoff + ((i + 1) * 24));
        const size_t _s1 = SelfHostElf64__write_le32(out, sp, ((uint32_t)(str_cur)));
        (void)_s1;
        if ((sp + 4) < out.count) {
            out.ptr[(sp + 4)] = 18;
        }
        if ((sp + 5) < out.count) {
            out.ptr[(sp + 5)] = 0;
        }
        const size_t _s2 = SelfHostElf64__write_le16(out, (sp + 6), 1);
        (void)_s2;
        const size_t _s3 = SelfHostElf64__write_le64(out, (sp + 8), code_off);
        (void)_s3;
        const size_t _s4 = SelfHostElf64__write_le64(out, (sp + 16), 0);
        (void)_s4;
        if (tidx < tokens.count) {
            const size_t noff = tok_off(tokens.ptr[tidx]);
            const size_t nlen = tok_len(tokens.ptr[tidx]);
            for (size_t k = 0; k < nlen; ++k) {
                if (((noff + k) < src.count) && (((stroff + str_cur) + k) < out.count)) {
                    out.ptr[((stroff + str_cur) + k)] = src.ptr[(noff + k)];
                }
            }
            str_cur += nlen;
        }
        if ((stroff + str_cur) < out.count) {
            out.ptr[(stroff + str_cur)] = 0;
        }
        str_cur += 1;
    }
}

AL_INTERNAL size_t SelfHostElf64__emit_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, uint16_t machine, al_span_u8 out) {
    if (text_len > 1000000000) {
        return 0;
    }
    const size_t nsyms = SelfHostElf64__count_syms(fn_dir);
    const size_t text_off = 64;
    const size_t aligned_text = SelfHostElf64__align8(text_len);
    const size_t symoff = (text_off + aligned_text);
    const size_t sym_bytes = ((nsyms + 1) * 24);
    const size_t stroff = (symoff + sym_bytes);
    const size_t str_bytes = SelfHostElf64__measure_strtab(tokens, fn_dir, nsyms);
    const size_t shstroff = (stroff + str_bytes);
    const size_t shoff = (shstroff + 40);
    const size_t total = (shoff + (5 * 64));
    if (total > out.count) {
        return 0;
    }
    SelfHostElf64__write_ehdr(out, machine, shoff);
    for (size_t i = 0; i < aligned_text; ++i) {
        out.ptr[(text_off + i)] = ((((i < text_len) && (i < code.count))) ? (code.ptr[i]) : (0));
    }
    SelfHostElf64__write_syms_and_strings(src, tokens, fn_dir, nsyms, symoff, stroff, out);
    SelfHostElf64__write_shstrtab(out, shstroff);
    for (size_t i = 0; i < 64; ++i) {
        out.ptr[(shoff + i)] = 0;
    }
    const size_t s1 = SelfHostElf64__write_shdr(out, (shoff + 64), 1, 1, 6, text_off);
    const size_t _t1 = SelfHostElf64__write_shdr_tail(out, s1, text_len, 0, 0, 0);
    (void)_t1;
    const size_t s2 = SelfHostElf64__write_shdr(out, (shoff + 128), 7, 2, 0, symoff);
    const size_t _t2 = SelfHostElf64__write_shdr_tail(out, s2, sym_bytes, 3, 1, 24);
    (void)_t2;
    const size_t s3 = SelfHostElf64__write_shdr(out, (shoff + 192), 15, 3, 0, stroff);
    const size_t _t3 = SelfHostElf64__write_shdr_tail(out, s3, str_bytes, 0, 0, 0);
    (void)_t3;
    const size_t s4 = SelfHostElf64__write_shdr(out, (shoff + 256), 23, 3, 0, shstroff);
    const size_t _t4 = SelfHostElf64__write_shdr_tail(out, s4, 33, 0, 0, 0);
    (void)_t4;
    return total;
}

size_t al_emit_elf64_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, uint16_t machine, al_span_u8 out) {
    return SelfHostElf64__emit_object(src, tokens, code, text_len, fn_dir, machine, out);
}

