/// Pure-`al` RFC 6479 2048-bit (32x64-bit) circular anti-replay window for datagram protocols (WireGuard / IPsec / DTLS).
///
/// ```al
/// var w = Span<u64>(stack: 33)
/// ReplayWindow.init(&w)
/// expect(ReplayWindow.accept(&w, counter: 0))
/// expect(!ReplayWindow.accept(&w, counter: 0))
/// ```
proven mod al.std.crypto.replay

/// RFC 6479 2048-bit lock-free circular anti-replay window stored in a 33-word `Span<u64>`
/// (`state[0..32)` = circular bitmap words, `state[32]` = `highest` counter).
pub struct ReplayWindow: Sendable {
    /// Required word count (`33` `u64`s = 32 bitmap words + 1 highest-counter word).
    pub static fun stateWordCount() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 33
    } { 33 }

    /// Maximum accepted transport counter (`2^64 - 2^4 - 2`).
    pub static fun maxCounter() -> u64
    spec {
        effects no_alloc, no_recursion
    } { 0xFFFF_FFFF_FFFF_FFEE }

    /// Initializes all 33 words of the replay window state to zero.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun init(state: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 33
    } {
        for i in 0..33 {
            state[i] = 0
        }
    }

    /// Effective RFC 6479 sliding-window span (`2048 - 64 = 1984`): reserves one redundant 64-bit word
    /// in the 32-word ring so advancing into block `b + 32` never clears counters still within the window.
    pub static fun windowSize() -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result == 1984
    } { 1984 }

    /// Read-only pre-check (`wouldAccept`) to reject stale/replayed counters BEFORE running AEAD decryption (DoS resistance).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun wouldAccept(state: Span<u64>, counter: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 33
    } {
        if counter > ReplayWindow.maxCounter() { return false }
        let highest: u64 = state[32]
        if counter > highest { return true }
        let delta: u64 = highest - counter
        if delta >= ReplayWindow.windowSize() { return false }
        let wordIdx = ((counter >> 6) & 31) as usize
        let bitMask: u64 = 1 << (counter & 63)
        (state[wordIdx] & bitMask) == 0
    }

    /// Checks and atomically records `counter` in the RFC 6479 sliding window (`[highest - 1983, maxCounter]`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun accept(state: inout Span<u64>, counter: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 33
    } {
        if counter > ReplayWindow.maxCounter() {
            return false
        }
        let highest: u64 = state[32]
        let wordIdx = ((counter >> 6) & 31) as usize
        let bitMask: u64 = 1 << (counter & 63)

        if counter > highest {
            let curBlock: u64 = counter >> 6
            let prevBlock: u64 = highest >> 6
            let diff: u64 = curBlock - prevBlock
            if diff >= 32 {
                for i in 0..32 {
                    state[i] = 0
                }
            } else {
                var step: u64 = 1
                for step <= diff limit 32 invariant step >= 1 {
                    let clrIdx = ((prevBlock +% step) & 31) as usize
                    state[clrIdx] = 0
                    step += 1
                }
            }
            state[wordIdx] = state[wordIdx] | bitMask
            state[32] = counter
            return true
        }

        let delta: u64 = highest - counter
        if delta >= ReplayWindow.windowSize() {
            return false
        }
        if (state[wordIdx] & bitMask) != 0 {
            return false
        }
        state[wordIdx] = state[wordIdx] | bitMask
        true
    }
}

suite "RFC 6479 Anti-Replay Window" {
    test "Accepts fresh, out-of-order within 1983, rejects duplicates, stale >=1984 & block-boundary replays" {
        var st = Span<u64>(stack: 33)
        ReplayWindow.init(&st)
        expect(ReplayWindow.accept(&st, counter: 0))
        expect(!ReplayWindow.accept(&st, counter: 0))
        expect(ReplayWindow.accept(&st, counter: 100))
        expect(ReplayWindow.accept(&st, counter: 50))
        expect(!ReplayWindow.accept(&st, counter: 50))
        expect(ReplayWindow.accept(&st, counter: 2048))
        expect(!ReplayWindow.accept(&st, counter: 0))
        expect(!ReplayWindow.accept(&st, counter: 64))
        expect(ReplayWindow.accept(&st, counter: 65))
        expect(!ReplayWindow.accept(&st, counter: 65))
        expect(ReplayWindow.accept(&st, counter: 10_000))
        expect(!ReplayWindow.accept(&st, counter: 8_016))
        expect(ReplayWindow.accept(&st, counter: 8_017))

        // Regression for RFC 6479 block-wrap replay attack (63 -> 2047 -> 2048 -> 63; 65 -> 2048 -> 65).
        ReplayWindow.init(&st)
        expect(ReplayWindow.accept(&st, counter: 63))
        expect(ReplayWindow.accept(&st, counter: 65))
        expect(ReplayWindow.accept(&st, counter: 2047))
        expect(!ReplayWindow.wouldAccept(st, counter: 63))
        expect(!ReplayWindow.accept(&st, counter: 63))
        expect(ReplayWindow.accept(&st, counter: 2048))
        expect(!ReplayWindow.wouldAccept(st, counter: 63))
        expect(!ReplayWindow.accept(&st, counter: 63))
        expect(!ReplayWindow.wouldAccept(st, counter: 65))
        expect(!ReplayWindow.accept(&st, counter: 65))

        // Regression for block 1 -> block 33 wrap (65 -> 2112 -> 65).
        ReplayWindow.init(&st)
        expect(ReplayWindow.accept(&st, counter: 65))
        expect(ReplayWindow.accept(&st, counter: 2112))
        expect(!ReplayWindow.wouldAccept(st, counter: 65))
        expect(!ReplayWindow.accept(&st, counter: 65))
    }
}
