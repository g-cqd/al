/// Semantic umbrella module for `al.std.formal` — `al` linear proof witnesses, SAT, SOTA 2WL CDCL,
/// independent RUP & linear-time LRAT verifiers, SwissTable `FingerprintSet`, full `QF_ABV` + `EUF` SMT-LIB2 solver,
/// multi-theory `CDCL(T)` (EUF + exact Rational Simplex LRA/LIA + incremental unsat cores), `QF_FP` IEEE-754 theory,
/// symbolic SAT-backed IC3/PDR + TLA+ WF/SF liveness checker, GenMC/TruSt RC11/ARMv8 weak-memory checker,
/// predicative MLTT proof kernel (`ReflectLRAT`) + proof tactics (`rfl`/`omega`/`bvDecide`/`inductionNat`), and DPOR.
proven mod al.std.formal

use al.std.formal.arm64_lift
use al.std.formal.cdcl
use al.std.formal.cdcl_analyze
use al.std.formal.cdcl_bcp
use al.std.formal.cdcl_heap
use al.std.formal.cdcl_t
use al.std.formal.checked_buf
use al.std.formal.checked_math
use al.std.formal.contracts
use al.std.formal.diff_graph
use al.std.formal.diff_spfa
use al.std.formal.dpor
use al.std.formal.euf
use al.std.formal.farkas
use al.std.formal.fingerprint_set
use al.std.formal.ic3
use al.std.formal.ic3_frames
use al.std.formal.ieee_fp
use al.std.formal.kernel
use al.std.formal.kernel_conv
use al.std.formal.kernel_term
use al.std.formal.liveness
use al.std.formal.liveness_scc
use al.std.formal.llvm_ir_lift
use al.std.formal.llvm_tv
use al.std.formal.lrat
use al.std.formal.lrat_ops
use al.std.formal.lrat_stream
use al.std.formal.lrat_stream_io
use al.std.formal.lrat_stream_rat
use al.std.formal.model_eval
use al.std.formal.octagon
use al.std.formal.octagon_witness
use al.std.formal.rup
use al.std.formal.sat
use al.std.formal.simplex_lra
use al.std.formal.smt
use al.std.formal.smt_blast
use al.std.formal.smt_blast_dag
use al.std.formal.smt_blast_div
use al.std.formal.smt_blast_gates
use al.std.formal.smt_blast_ops
use al.std.formal.smt_buf
use al.std.formal.smt_dag
use al.std.formal.smt_lexer
use al.std.formal.smt_parser
use al.std.formal.smt_solver
use al.std.formal.smt_workspace
use al.std.formal.tactics
use al.std.formal.unsat_core
use al.std.formal.verdict
use al.std.formal.weak_memory
use al.std.formal.weak_memory_axioms
use al.std.formal.witness
