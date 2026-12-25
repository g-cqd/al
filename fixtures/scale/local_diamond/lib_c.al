/// Right diamond branch importing `core_d`.
mod lib_c

use core_d

pub fun rightStep(_ x: u64) -> u64 {
    var buf = Span<u8>(stack: 8)
    buf[0] = (x & 0xFF) as u8
    buf[1] = 1
    buf[2] = 0
    buf[3] = 0
    let lane: u64 = checkedLane(buf, at: 0)
    combine(lane, x, OpKind.fold)
}
