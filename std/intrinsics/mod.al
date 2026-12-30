/// Semantic umbrella module for `al.std.intrinsics` — exposes hardware SIMD vector intrinsics
/// (`Simd2`, `Simd4`, `Simd16`, `Bits`, `Math`), lock-free 128-bit CPU capability probing
/// (`CpuCaps`, `CpuCapsCache`, `IsaCluster`), single-proxy multi-ISA acceleration (`AlAccel`, `AlAccelMat`),
/// and hardware Castagnoli CRC32C (`Crc32c`, streaming `Crc32cHasher`).
proven mod al.std.intrinsics

use al.std.intrinsics.accel
use al.std.intrinsics.accel_mat
use al.std.intrinsics.cpu_caps
use al.std.intrinsics.crc32c
use al.std.intrinsics.simd
