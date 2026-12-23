/// VeriGate Chapter 8: Actors, reentrancy-safe await, async let, and @threadLocal counters.
// al:region concurrency_actors
mod verigate.concurrency

@threadLocal var workerFrames: u64 = 0

pub actor RateLimiter {
    var tokens: u64
    let capacity: u64

    /// Synchronous actor method; external callers invoke it with `await`.
    pub mutating fun tryAcquire(cost: u64) -> bool {
        if self.tokens < cost { return false }
        self.tokens -= cost
        true
    }

    /// Non-isolated pure constant helper callable without `await`.
    pub nonisolated static fun defaultWindowMs() -> u64 {
        1_000
    }
}

pub actor PolicyAuditor {
    pub fun allowBytes(_ bytes: u64) -> bool {
        bytes <= 1_500
    }
}

pub actor FlowGate {
    var quota: u64

    pub async mutating fun admitAfterAudit(bytes: u64, auditor: PolicyAuditor) -> bool {
        if self.quota < bytes { return false }
        let ok: bool = await auditor.allowBytes(bytes)
        // Re-check `self.quota` after `await` because another task may have mutated it.
        if !ok || self.quota < bytes { return false }
        self.quota -= bytes
        true
    }
}

pub fun computeShardCost(_ bytes: u64) -> u64 {
    bytes / 2
}

pub async fun fetchQuota() -> bool {
    var limiter = RateLimiter(tokens: 4, capacity: 4)
    await limiter.tryAcquire(cost: 1)
}

pub async fun parallelCost(_ a: u64, _ b: u64) -> u64 {
    async let left: u64 = computeShardCost(a)
    async let right: u64 = computeShardCost(b)
    (await left) +% (await right)
}

async test "VeriGate actors, async let, and @threadLocal execute cleanly" {
    workerFrames +%= 1
    expect(workerFrames == 1)
    expect(RateLimiter.defaultWindowMs() == 1_000)
    expect(await fetchQuota())
    expect(await parallelCost(20, 40) == 30)
}
// al:endregion concurrency_actors
