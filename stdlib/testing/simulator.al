proven mod al.std.testing.simulator

use al.std.core.ops
use al.std.core.literals
use al.std.testing.property

/// IC3-verified atomic Two-Phase Commit (2PC) distributed transaction protocol.
///
/// `AemiFormal.Symbolic` IC3 exhaustively proves that `committed` and `aborted` are mutually
/// exclusive and that the forbidden split-brain state `split_brain` is unreachable across
/// arbitrary transition sequences.
pub session TwoPhaseCommit {
    state idle -> prepared | aborted
    state prepared -> committed | aborted
    state committed
    state aborted
    forbid split_brain
}

/// Fault-injection profile for FoundationDB / TigerBeetle-style Deterministic Simulation Testing.
/// All probabilities are expressed in exact basis points (`0..10_000`).
pub struct SimulationFaultConfig: Equatable {
    let drop_packet_bps: u16
    let torn_write_bps: u16
    let max_clock_skew_ns: u64

    /// Value equality (`a == b`, derived `a != b`).
    /// @req(DST-001)
    pub operator fun ==(self, _ other: SimulationFaultConfig) -> bool
    spec { effects no_alloc, no_recursion } {
        self.drop_packet_bps == other.drop_packet_bps
            && self.torn_write_bps == other.torn_write_bps
            && self.max_clock_skew_ns == other.max_clock_skew_ns
    }

    /// Constructs a fault-injection profile with clamped basis-point rates (`<= 10_000`).
    ///
    /// @req(DST-001)
    pub fun create(drop_packet_bps: u16, torn_write_bps: u16, max_clock_skew_ns: u64) -> SimulationFaultConfig
    spec {
        effects no_alloc, no_recursion
        ensures result.drop_packet_bps <= 10_000
        ensures result.torn_write_bps <= 10_000
    } {
        SimulationFaultConfig(
            drop_packet_bps: drop_packet_bps > 10_000 ? 10_000 : drop_packet_bps,
            torn_write_bps: torn_write_bps > 10_000 ? 10_000 : torn_write_bps,
            max_clock_skew_ns: max_clock_skew_ns
        )
    }

    /// Deterministically decides whether a fault at `rate_bps` fires given a PRNG sample `draw`.
    ///
    /// @req(DST-002)
    pub fun should_inject(rate_bps: u16, draw: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires rate_bps <= 10_000
        ensures  rate_bps == 0 ==> result == false
        ensures  rate_bps == 10_000 ==> result == true
    } {
        (draw % 10_000) < (rate_bps as u64)
    }
}

/// Seeded deterministic simulation world uniting virtual time, PRNG, and fault counters.
pub struct SimulationWorld: ExpressibleByIntegerLiteral {
    var prng_state: u64
    var clock_ns: u64
    var packets_dropped: u32
    var torn_writes: u32

    /// Initializes a [[SimulationWorld]] directly from a 64-bit seed literal (`var w: SimulationWorld = 42`).
    /// @req(DST-001)
    pub fun fromIntegerLiteral(_ seed: i64) -> SimulationWorld
    spec {
        effects no_alloc, no_recursion
        ensures result.prng_state == seed as u64
        ensures result.clock_ns == 0 && result.packets_dropped == 0 && result.torn_writes == 0
    } { SimulationWorld(prng_state: seed as u64, clock_ns: 0, packets_dropped: 0, torn_writes: 0) }

    /// Creates a deterministic simulation world from a 64-bit `seed`.
    ///
    /// @req(DST-001)
    pub fun create(seed: u64) -> SimulationWorld
    spec {
        effects no_alloc, no_recursion
        ensures result.prng_state == seed
        ensures result.clock_ns == 0
        ensures result.packets_dropped == 0
        ensures result.torn_writes == 0
    } {
        SimulationWorld(prng_state: seed, clock_ns: 0, packets_dropped: 0, torn_writes: 0)
    }

    /// Advances the virtual simulation clock monotonically by `step_ns` without overflow.
    ///
    /// @req(DST-003)
    pub fun tick(mut self, step_ns: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires self.clock_ns <= 1_000_000_000_000_000
        requires step_ns <= 1_000_000_000_000
        ensures  result >= self.clock_ns
    } {
        self.clock_ns += step_ns
        self.clock_ns
    }

    /// Draws the next deterministic 64-bit sample and evaluates packet-drop injection.
    ///
    /// @req(DST-002)
    pub fun try_deliver_packet(mut self, drop_bps: u16) -> bool
    spec {
        effects no_alloc, no_recursion
        requires drop_bps <= 10_000
        requires self.packets_dropped < 0xFFFFFFFF
    } {
        self.prng_state = SplitMix64.step(self.prng_state)
        let sample: u64 = SplitMix64.mix(self.prng_state)
        if SimulationFaultConfig.should_inject(rate_bps: drop_bps, draw: sample) {
            self.packets_dropped += 1
            return false
        }
        true
    }
}

suite "Deterministic Simulation Testing (DST) & IC3 TwoPhaseCommit" {
    test "SimulationWorld reproduces identical fault sequences from the same 64-bit seed" {
        let cfg: SimulationFaultConfig = SimulationFaultConfig.create(
            drop_packet_bps: 2500,
            torn_write_bps: 500,
            max_clock_skew_ns: 1_000_000
        )
        var w1: SimulationWorld = 0x1EAD_BEEF_CAFE_0001
        var w2: SimulationWorld = 0x1EAD_BEEF_CAFE_0001
        var identical: bool = true
        for _step in 0..32 {
            let t1: u64 = w1.tick(step_ns: 1000)
            let t2: u64 = w2.tick(step_ns: 1000)
            let d1: bool = w1.try_deliver_packet(drop_bps: cfg.drop_packet_bps)
            let d2: bool = w2.try_deliver_packet(drop_bps: cfg.drop_packet_bps)
            if t1 != t2 || d1 != d2 { identical = false }
        }
        identical
            && w1.clock_ns == 32_000
            && w1.packets_dropped == w2.packets_dropped
            && w1.packets_dropped > 0
            && w1.packets_dropped < 32
    }
}
