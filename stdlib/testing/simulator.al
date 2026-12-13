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
    forbid splitBrain
}

/// Fault-injection profile for FoundationDB / TigerBeetle-style Deterministic Simulation Testing.
/// All probabilities are expressed in exact basis points (`0..10_000`).
pub struct SimulationFaultConfig: Equatable {
    let dropPacketBasisPoints: u16
    let tornWriteBasisPoints: u16
    let maximumClockSkewNanoseconds: u64

    /// Value equality (`a == b`, derived `a != b`).
    /// @req(DST-001)
    pub operator fun ==(self, _ other: SimulationFaultConfig) -> bool
    spec { effects no_alloc, no_recursion } {
        self.dropPacketBasisPoints == other.dropPacketBasisPoints
            && self.tornWriteBasisPoints == other.tornWriteBasisPoints
            && self.maximumClockSkewNanoseconds == other.maximumClockSkewNanoseconds
    }

    /// Constructs a fault-injection profile with clamped basis-point rates (`<= 10_000`).
    ///
    /// @req(DST-001)
    pub fun create(dropPacketBasisPoints: u16, tornWriteBasisPoints: u16, maximumClockSkewNanoseconds: u64) -> SimulationFaultConfig
    spec {
        effects no_alloc, no_recursion
        ensures result.dropPacketBasisPoints <= 10_000
        ensures result.tornWriteBasisPoints <= 10_000
    } {
        SimulationFaultConfig(
            dropPacketBasisPoints: dropPacketBasisPoints > 10_000 ? 10_000 : dropPacketBasisPoints,
            tornWriteBasisPoints: tornWriteBasisPoints > 10_000 ? 10_000 : tornWriteBasisPoints,
            maximumClockSkewNanoseconds: maximumClockSkewNanoseconds
        )
    }

    /// Deterministically decides whether a fault at `rate_bps` fires given a PRNG sample `draw`.
    ///
    /// @req(DST-002)
    pub fun shouldInject(rateBasisPoints: u16, draw: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires rateBasisPoints <= 10_000
        ensures  rateBasisPoints == 0 ==> result == false
        ensures  rateBasisPoints == 10_000 ==> result == true
    } {
        (draw % 10_000) < (rateBasisPoints as u64)
    }
}

/// Seeded deterministic simulation world uniting virtual time, PRNG, and fault counters.
pub struct SimulationWorld: ExpressibleByIntegerLiteral {
    var prngState: u64
    var clockNanoseconds: u64
    var packetsDropped: u32
    var tornWrites: u32

    /// Initializes a [[SimulationWorld]] directly from a 64-bit seed literal (`var w: SimulationWorld = 42`).
    /// @req(DST-001)
    pub fun fromIntegerLiteral(_ seed: i64) -> SimulationWorld
    spec {
        effects no_alloc, no_recursion
        ensures result.prngState == seed as u64
        ensures result.clockNanoseconds == 0 && result.packetsDropped == 0 && result.tornWrites == 0
    } { SimulationWorld(prngState: seed as u64, clockNanoseconds: 0, packetsDropped: 0, tornWrites: 0) }

    /// Creates a deterministic simulation world from a 64-bit `seed`.
    ///
    /// @req(DST-001)
    pub fun create(seed: u64) -> SimulationWorld
    spec {
        effects no_alloc, no_recursion
        ensures result.prngState == seed
        ensures result.clockNanoseconds == 0
        ensures result.packetsDropped == 0
        ensures result.tornWrites == 0
    } {
        SimulationWorld(prngState: seed, clockNanoseconds: 0, packetsDropped: 0, tornWrites: 0)
    }

    /// Advances the virtual simulation clock monotonically by `step_ns` without overflow.
    ///
    /// @req(DST-003)
    pub fun tick(mut self, stepNanoseconds: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires self.clockNanoseconds <= 1_000_000_000_000_000
        requires stepNanoseconds <= 1_000_000_000_000
        ensures  result >= self.clockNanoseconds
    } {
        self.clockNanoseconds += stepNanoseconds
        self.clockNanoseconds
    }

    /// Draws the next deterministic 64-bit sample and evaluates packet-drop injection.
    ///
    /// @req(DST-002)
    pub fun tryDeliverPacket(mut self, dropBasisPoints: u16) -> bool
    spec {
        effects no_alloc, no_recursion
        requires dropBasisPoints <= 10_000
        requires self.packetsDropped < 0xFFFFFFFF
    } {
        self.prngState = SplitMix64.step(self.prngState)
        let sample: u64 = SplitMix64.mix(self.prngState)
        if SimulationFaultConfig.shouldInject(rateBasisPoints: dropBasisPoints, draw: sample) {
            self.packetsDropped += 1
            return false
        }
        true
    }
}

suite "Deterministic Simulation Testing (DST) & IC3 TwoPhaseCommit" {
    test "SimulationWorld reproduces identical fault sequences from the same 64-bit seed" {
        let cfg: SimulationFaultConfig = SimulationFaultConfig.create(
            dropPacketBasisPoints: 2500,
            tornWriteBasisPoints: 500,
            maximumClockSkewNanoseconds: 1_000_000
        )
        var w1: SimulationWorld = 0x1EAD_BEEF_CAFE_0001
        var w2: SimulationWorld = 0x1EAD_BEEF_CAFE_0001
        var identical: bool = true
        for _step in 0..32 {
            let t1: u64 = w1.tick(stepNanoseconds: 1000)
            let t2: u64 = w2.tick(stepNanoseconds: 1000)
            let d1: bool = w1.tryDeliverPacket(dropBasisPoints: cfg.dropPacketBasisPoints)
            let d2: bool = w2.tryDeliverPacket(dropBasisPoints: cfg.dropPacketBasisPoints)
            if t1 != t2 || d1 != d2 { identical = false }
        }
        identical
            && w1.clockNanoseconds == 32_000
            && w1.packetsDropped == w2.packetsDropped
            && w1.packetsDropped > 0
            && w1.packetsDropped < 32
    }
}
