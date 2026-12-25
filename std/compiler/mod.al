/// Semantic umbrella module for `al.std.compiler` — `al` compiler IR optimization,
/// proof-carrying, SOTA & algebraic/combinatorial planners (`proof_opt`, `proof_abi`,
/// `bounds_opt`, `opt_pipeline`, `theory_opt`, `algebra_opt`, `combinatorics_opt`, `pco_lower`),
/// & single-pass native/GPU/Wasm backends (`egraph`, `metal_emit`, `tpde_arm64`, `tpde_x86_64`,
/// `tpde_obj`, `wasm_emit`).
proven mod al.std.compiler

use al.std.compiler.algebra_opt
use al.std.compiler.bounds_opt
use al.std.compiler.combinatorics_opt
use al.std.compiler.egraph
use al.std.compiler.egraph_explain
use al.std.compiler.metal_emit
use al.std.compiler.opt_pipeline
use al.std.compiler.pco_lower
use al.std.compiler.proof_abi
use al.std.compiler.proof_opt
use al.std.compiler.theory_opt
use al.std.compiler.tpde_arm64
use al.std.compiler.tpde_arm64_ext
use al.std.compiler.tpde_jit
use al.std.compiler.tpde_macho_exec
use al.std.compiler.tpde_obj
use al.std.compiler.tpde_x86_64
use al.std.compiler.tpde_x86_64_ext
use al.std.compiler.wasm_emit
use al.std.compiler.wasm_simd_emit
