/// Semantic umbrella module for `al.std.formal` — pure-`al` linear proof witnesses, SAT, SOTA 2WL CDCL,
/// independent RUP verifier, SwissTable `FingerprintSet`, full `QF_ABV` + `EUF` SMT-LIB2 solver, and DPOR checker.
safe mod al.std.formal

use al.std.formal.cdcl
use al.std.formal.dpor
use al.std.formal.fingerprint_set
use al.std.formal.rup
use al.std.formal.sat
use al.std.formal.smt
use al.std.formal.smt_blast
use al.std.formal.smt_parser
use al.std.formal.smt_solver
use al.std.formal.witness
