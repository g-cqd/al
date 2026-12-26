/// Strongly-Typed AST -> `LlvmBuilder` Statement & Block Lowering Facade (Wave 44 `t808`).
///
/// Forwards statement/block lowering into `LlvmAstStmt` / `LlvmAstHelpers` for `LlvmBinEmit`;
/// LLVM text IR (`al emit-llvm`) is now unified with the C-API backend via `DriverEmitLlvm` (`LLVMPrintModuleToString`).
proven mod compiler.emit.llvm_ast

use compiler.emit.llvm_ast_helpers
use compiler.emit.llvm_ast_stmt
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_stmt_slot

/// Strongly-typed statement & block lowering facade (zero text generation).
pub struct LlvmAstLower {
    pub static fun initTestFailSlot(ir: inout Span<u64>, bst: inout Span<u32>) { LlvmAstHelpers.initTestFailSlot(&ir, &bst) }
    pub static fun emitTestReturn(_ v: LlvmVal, isVoidVal: bool, expected: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>) { LlvmAstHelpers.emitTestReturn(v, isVoidVal: isVoidVal, expected: expected, &ir, &bst) }
    pub static fun lowerStatement(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) { LlvmAstStmt.lowerStatement(src, tokens, ast, extra, syms, &lvars, node, tailReturn: tailReturn, &ir, &bst, &cpool) }
    pub static fun lowerBlock(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) { LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, node, tailReturn: tailReturn, &ir, &bst, &cpool) }
    pub static fun lowerBlockIntoSlot(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, blk: u32, slot: LlvmVal, targetTy: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) { LlvmAstStmt.lowerBlockIntoSlot(src, tokens, ast, extra, syms, &lvars, blk: blk, slot: slot, targetTy: targetTy, &ir, &bst, &cpool) }
}
