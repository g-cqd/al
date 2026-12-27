/// Semantic umbrella module for `al.std.math` — exposes `Math64` (`<= 1 ULP` `f64`), `FloatMath` (`f32`),
/// `FastRandom` (`Xoshiro256PlusPlus`) & `SplitMix64`, `SIMDOperations`, `NdSpan`/`NdOps`,
/// `LinAlg` (BLIS SIMD GEMM) & `LinAlgSolve` (LU/Cholesky/QR/OLS), `Decimal`, `Geometry`, and `WideInt`.
proven mod al.std.math

use al.std.math.decimal
use al.std.math.float64_math
use al.std.math.float_math
use al.std.math.geometry
use al.std.math.linalg
use al.std.math.linalg_solve
use al.std.math.nd_span
use al.std.math.random
use al.std.math.simd
use al.std.math.wide_int
