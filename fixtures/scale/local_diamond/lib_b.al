/// Left diamond branch importing `core_d`.
proven mod lib_b

use core_d

pub fun leftStep(_ x: u64) -> u64
spec {
    effects no_alloc, no_recursion
} {
    let bx = Boxed<u64>(item: x, tag: 3)
    combine(bx.item, bx.tag, OpKind.mix)
}
