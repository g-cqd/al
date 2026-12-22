/// High-Volume Deterministic Stress Suite for `std/concurrency/async` Combinators & Channel Wraparound (`proven`).
proven mod compiler.tests.t_async_stress_suite

use al.std.concurrency.async.combinators
use al.std.concurrency.async.core
use al.std.concurrency.async.time_channel

test "AsyncChannelState sustains 100 wraparound send/recv cycles and exact linear cancelAndDrain" {
    var ring = Span<u64>(stack: 16)
    var ch = AsyncChannelState(capacity: 16)
    var sum: u64 = 0
    for round in 0..100 {
        for j in 0..8 {
            expect(ch.trySend(&ring, (round as u64) *% 8 +% (j as u64)))
        }
        for _j in 0..8 {
            let p: PollValue = ch.pollRecv(ring)
            expect(p.isReady())
            sum +%= p.value
        }
    }
    // Sum of 0..799 = 799 * 800 / 2 = 319_600
    expect(sum == 319_600 && ch.count() == 0)

    expect(ch.trySend(&ring, 501) && ch.trySend(&ring, 502) && ch.trySend(&ring, 503))
    var drained = Span<u64>(stack: 8)
    let dn: usize = ch.cancelAndDrain(ring, &drained)
    expect(dn == 3 && drained[0] == 501 && drained[1] == 502 && drained[2] == 503 && ch.count() == 0)
    expect(!ch.trySend(&ring, 504) && ch.pollRecv(ring).status == 3)
}

test "VirtualTestClock drives bursty AsyncDebounce & AsyncThrottle with zero wall-clock nondeterminism" {
    var clk = VirtualTestClock(startNs: 1_000)
    var db = AsyncDebounce(quietWindowNs: 250)
    var th = AsyncThrottle(intervalNs: 200)
    var emittedTh: usize = 0

    for i in 0..20 {
        let v = (i as u64) +% 1
        db.push(v, atNs: clk.nowNs())
        if th.offer(v, clk).isReady() {
            emittedTh +%= 1
        }
        clk.advance(byNs: 50)
    }
    // 20 offers spaced 50ns apart across 1000ns -> interval 200ns admits indices 0,4,8,12,16 = 5 emissions
    expect(emittedTh == 5)
    // Debounce was pushed at t=1950 (value 20), quietWindow=250 -> deadline=2200, currently t=2000
    expect(db.poll(clk).isPending())
    clk.advance(byNs: 200)
    let finalPoll: PollValue = db.poll(clk)
    expect(finalPoll.isReady() && finalPoll.value == 20)
}
