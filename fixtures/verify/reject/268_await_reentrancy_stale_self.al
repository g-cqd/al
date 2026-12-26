/// Reject #268 (`AL-BUG-16` / `t684`): Actor reentrancy across `await` MUST havoc cached `self.*`
/// field refinements in `SpecVerifier` so stale pre-`await` assumptions (`self.balance >= 100`) are rejected!
proven mod fixtures.verify.reject.await_reentrancy_stale_self

pub fun yieldPoint() -> u64 { 0 }

pub struct Vault {
    pub var balance: u64

    pub mutating fun badWithdraw() -> u64
    spec {
        requires self.balance >= 100
        ensures result >= 100
    } {
        let _y: u64 = await yieldPoint()
        self.balance
    }
}
