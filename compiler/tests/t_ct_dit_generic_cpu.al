/// Wave 35 (`t749`): Constant-Time `PSTATE.DIT` Scheduling Fence Regression Suite.
///
/// Guards against LLVM 23 `-mcpu=generic` MachineScheduler hoisting secret ALU operations
/// (`ror`, `ubfiz`, `madd`) before `MSR DIT, #1` or sinking final ops (`eor`, `lsr`, `ubfx`,
/// `csel`) after `MSR DIT, Xn` (`PostRaCtCert` `maskDitCleared = 64`).
sealed mod compiler.tests.t_ct_dit_generic_cpu

use al.std.crypto.constant_time
use al.std.crypto.ml_kem_ntt16
use al.std.crypto.sha512

@export("C")
pub fun ctGenericDitActive() -> bool
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    ConstantTime.checkDITActive()
}

@export("C")
pub fun ctGenericCompress1(_ x: u32) -> u8
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    MLKEMNtt16.compress1(x & 2047)
}

@export("C")
pub fun ctGenericToCanonical(_ a: i32) -> u32
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    MLKEMNtt16.toCanonical(a)
}

@export("C")
pub fun ctGenericSha512Sigma(_ x: u64) -> u64
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    SHA512.rotr(x, by: 14) ^ SHA512.rotr(x, by: 18) ^ SHA512.rotr(x, by: 41)
}

test "CT DIT-fenced kernels compute exact bit-identical outputs across bool/u8/u32/u64 returns" {
    if Target.arch == .arm64 && Target.os == .macOS {
        expect(ctGenericDitActive())
    }
    expect(ctGenericCompress1(0) == 0 && ctGenericCompress1(1664) == 1)
    expect(ctGenericToCanonical(-1) == 3328 && ctGenericToCanonical(3329) == 0)
    expect(ctGenericSha512Sigma(0) == 0 && ctGenericSha512Sigma(1) != 0)
}
