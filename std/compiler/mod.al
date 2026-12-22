/// Semantic umbrella module for `al.std.compiler` — pure-`al` compiler IR optimization,
/// proof-carrying optimization & Study 31 ABI planners (`proof_opt`, `proof_abi`, `pco_lower`),
/// & single-pass native/GPU/Wasm backends (`egraph`, `metal_emit`, `tpde_arm64`, `tpde_x86_64`,
/// `tpde_obj`, `wasm_emit`).
proven mod al.std.compiler

use al.std.compiler.egraph
use al.std.compiler.metal_emit
use al.std.compiler.pco_lower
use al.std.compiler.proof_abi
use al.std.compiler.proof_opt
use al.std.compiler.tpde_arm64
use al.std.compiler.tpde_obj
use al.std.compiler.tpde_x86_64
use al.std.compiler.wasm_emit
