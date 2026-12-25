/// Diamond root application joining `lib_b` and `lib_c` over shared `core_d`.
mod app

use core_d
use lib_b
use lib_c

pub fun compute(_ seed: u64) -> u64 {
    let l: u64 = leftStep(seed)
    let r: u64 = rightStep(seed)
    combine(l, r, OpKind.add)
}

pub fun main() -> i32 {
    let out: u64 = compute(11)
    // Deterministic expected value:
    // leftStep(11)  = ((11*5)^3) + 1 = (55^3)+1 = 52+1 = 53
    // rightStep(11) = lane=267; ((267+17)^(11*3)) + 1 = (284^33)+1 = 317+1 = 318
    // compute(11)   = (53 + 318) + 1 = 372
    out == 372 ? 0 : ((out & 0x7F) as i32)
}
