mod docs.snippets.book_08_taskgroup

// al:region fan_out_work
use al.std.concurrency.atomic
use al.std.concurrency.task

pub fun fanOutWork() -> u64 {
    var total = Atomic<u64>(0)
    TaskGroup<u64>.run(workers: 4) { wid in
        let _ = total.fetchAdd(((wid as u64) + 1) * 5)
    }
    total.load()
}
// al:endregion fan_out_work

test "TaskGroup fanOutWork runs across 4 threads" {
    expect(fanOutWork() == 50)
}
