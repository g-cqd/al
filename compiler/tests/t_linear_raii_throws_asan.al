/// Wave 40 (`t774`): Linear RAII + `throws` + Early-Return + Nested-Scope ASan/TSan Regression Suite.
///
/// Guards against BOTH bugs uncovered while diagnosing `std/net/tcp.al` under `--sanitize=all`:
/// 1. Uninitialized RAII `i1` live-flag UB when a `let g2 = try ...` throws after `g1` is bound
///    (`flushTryDefers` previously ran AFTER `g2` pushed its entry onto `bst[32]`, reading `g2`'s
///    uninitialized `alloca i1` live-flag and calling `g2.release()` on garbage stack memory!).
/// 2. Exact LIFO `release()` count across succeeding `try`, throwing `try`, early `return`,
///    nested scopes, and heap `Span` cleanup under `--sanitize=all --check-leaks`.
mod compiler.tests.t_linear_raii_throws_asan

pub enum GuardErr {
    case initFailed
    case stepFailed
}

pub linear struct TrackedGuard {
    pub let id: u64
    pub let log: Span<u64>

    pub static fun openOk(id: u64, log: Span<u64>) throws(GuardErr) -> TrackedGuard {
        TrackedGuard(id: id, log: log)
    }

    pub static fun openFail(id: u64, log: Span<u64>) throws(GuardErr) -> TrackedGuard {
        if id == 999 { return TrackedGuard(id: id, log: log) }
        throw .initFailed
    }

    pub fun checkedAdd(_ delta: u64) throws(GuardErr) -> u64 {
        if delta == 0 { throw .stepFailed }
        self.id +% delta
    }

    pub consuming fun release() {
        var s = self.log
        if s.count >= 4 {
            let idx = s[0] as usize
            s[0] = s[0] +% 1
            s[1] = s[1] +% self.id
            if idx < 2 { s[2 +% idx] = self.id }
        }
    }
}

pub fun dirtyStackFrame() -> u64 {
    var junk = Span<u8>(stack: 256)
    for i in 0..256 { junk[i] = 0xFF }
    junk[0] as u64
}

pub fun bothSucceed(log: Span<u64>) throws(GuardErr) -> u64 {
    let g1: TrackedGuard = try TrackedGuard.openOk(id: 10, log: log)
    let g2: TrackedGuard = try TrackedGuard.openOk(id: 20, log: log)
    let a: u64 = try g1.checkedAdd(1)
    let b: u64 = try g2.checkedAdd(2)
    a +% b
}

pub fun secondOpenThrows(log: Span<u64>) throws(GuardErr) -> u64 {
    let g1: TrackedGuard = try TrackedGuard.openOk(id: 10, log: log)
    let g2: TrackedGuard = try TrackedGuard.openFail(id: 20, log: log)
    g1.id +% g2.id
}

pub fun earlyReturnReleasesOnlyBound(log: Span<u64>, stopEarly: bool) throws(GuardErr) -> u64 {
    let g1: TrackedGuard = try TrackedGuard.openOk(id: 7, log: log)
    if stopEarly { return g1.id }
    let g2: TrackedGuard = try TrackedGuard.openOk(id: 13, log: log)
    g1.id +% g2.id
}

pub fun nestedScopeAndHeapSpan(log: Span<u64>) throws(GuardErr) -> u64 {
    let outer: TrackedGuard = try TrackedGuard.openOk(id: 3, log: log)
    var buf = Span<u64>(heap: 8)
    buf[0] = outer.id
    var innerSum: u64 = 0
    if buf[0] == 3 {
        let inner: TrackedGuard = try TrackedGuard.openOk(id: 5, log: log)
        innerSum = try inner.checkedAdd(1)
    }
    let res: u64 = buf[0] +% innerSum
    res
}

test "Linear RAII throws: dirty stack + throwing second try releases ONLY g1 with zero ASan/UBSan errors" {
    let _d: u64 = dirtyStackFrame()
    var log = Span<u64>(stack: 4)
    for i in 0..4 { log[i] = 0 }
    var caught = false
    do {
        let _r: u64 = try secondOpenThrows(log: log)
    } catch _e {
        caught = true
    }
    expect(caught && log[0] == 1 && log[1] == 10 && log[2] == 10)
}

test "Linear RAII throws: succeeding try releases both in LIFO order, early return releases bound only, nested scope + heap Span zero leaks" {
    var log = Span<u64>(stack: 4)
    for i in 0..4 { log[i] = 0 }
    let r1: u64 = do { try bothSucceed(log: log) } catch _e { 0 }
    expect(r1 == 33 && log[0] == 2 && log[1] == 30 && log[2] == 20 && log[3] == 10)

    for i in 0..4 { log[i] = 0 }
    let r2: u64 = do { try earlyReturnReleasesOnlyBound(log: log, stopEarly: true) } catch _e { 0 }
    expect(r2 == 7 && log[0] == 1 && log[1] == 7)

    for i in 0..4 { log[i] = 0 }
    let r3: u64 = do { try nestedScopeAndHeapSpan(log: log) } catch _e { 0 }
    expect(r3 == 9 && log[0] == 2 && log[1] == 8 && log[2] == 5 && log[3] == 3)
}
