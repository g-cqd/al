mod docs.snippets.book_08_concurrency

// al:region rate_limiter
pub actor RateLimiter {
    var tokens: u64
    let capacity: u64

    /// Synchronous actor method; callers outside the actor invoke it with `await`.
    pub mutating fun tryAcquire(cost: u64) -> bool {
        if self.tokens < cost { return false }
        self.tokens -= cost
        true
    }

    /// Explicitly opt out of actor isolation for immutable constants or pure helpers.
    pub nonisolated static fun defaultWindowMs() -> u64 {
        1_000
    }
}

pub fun makeLimiter(capacity: u64) -> RateLimiter {
    RateLimiter(tokens: capacity, capacity: capacity)
}
// al:endregion rate_limiter

// al:region fetch_quota
pub async fun fetchQuota() -> bool {
    var limiter: RateLimiter = makeLimiter(capacity: 4)
    await limiter.tryAcquire(cost: 1)
}
// al:endregion fetch_quota

// al:region account
pub actor Auditor {
    pub fun approve(_ amount: u64) -> bool {
        amount <= 1_000
    }
}

pub actor Account {
    var balance: u64

    pub async mutating fun debitAfterAudit(amount: u64, auditor: Auditor) -> bool {
        if self.balance < amount { return false }
        let approved: bool = await auditor.approve(amount)
        // Re-check `self.balance` after `await` because another task may have mutated it.
        if !approved || self.balance < amount { return false }
        self.balance -= amount
        true
    }
}
// al:endregion account

// al:region parallel_sum
pub fun computeHalf(_ n: u64) -> u64 {
    n / 2
}

pub async fun parallelSum(_ a: u64, _ b: u64) -> u64 {
    async let left: u64 = computeHalf(a)
    async let right: u64 = computeHalf(b)
    (await left) +% (await right)
}
// al:endregion parallel_sum

async test "actors and async let execute concurrently" {
    expect(RateLimiter.defaultWindowMs() == 1_000)
    expect(await fetchQuota())
    expect(await parallelSum(20, 40) == 30)
}
