/// VeriGate Chapter 8 (Part 2): Multi-worker `TaskGroup<T>.run(workers: N)` fan-out with `Atomic<u64>`.
// al:region fan_out_ingress
mod verigate.fanout

use al.std.concurrency.atomic
use al.std.concurrency.task

pub fun fanOutIngress() -> u64 {
    var total = Atomic<u64>(0)
    TaskGroup<u64>.run(workers: 4) { wid in
        let _ = total.fetchAdd(((wid as u64) + 1) * 5)
    }
    total.load()
}

test "VeriGate TaskGroup fans out across 4 workers" {
    expect(fanOutIngress() == 50)
}
// al:endregion fan_out_ingress
