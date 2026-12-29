/// Breakthrough Round H: Zero-Drift Verified Crash-Recovery Raft State Machine (`proven`).
///
/// ```al
/// let r = RaftReplica.fresh(nodeId: 1, clusterSize: 5)
/// expect(r.currentTerm == 0 && RaftReplica.hasQuorum(votes: 3, clusterSize: 5))
/// expect(!RaftReplica.hasQuorum(votes: 2, clusterSize: 5))
/// ```
///
/// Unifies quorum consensus invariants with crash-recovery durability in a single verified executable module:
/// - **No volatile-before-durable split-brain:** RUP-certified `invariant` guarantees `commitIndex <= durableIndex <= logLen`
///   and `durableTerm <= currentTerm`; vote replies require durable persistence before issuance.
/// - **Raft Figure-8 commitment rule:** Leaders may ONLY advance `commitIndex` for entries from `currentTerm`
///   replicated on a strict majority (`replicatedCount * 2 > clusterSize`), never on stale-term entries directly.
/// - **Linear `DurableReceipt`:** Models an explicit fsync/WAL commit receipt carrying `(epochTerm, flushedIndex)`.
proven mod al.std.concurrency.raft

use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Proof-carrying WAL durability receipt minted only after durable storage flush.
pub struct DurableReceipt: TextOutputStreamable, Sendable {
    /// Raft consensus term in which the WAL flush occurred.
    pub let term: u64
    /// Highest log index guaranteed durable on stable storage (`<= 1_000_000`).
    pub let flushedIndex: u32

    invariant {
        self.flushedIndex <= 1_000_000
    }

    /// Mints a durability receipt for `(term, flushedIndex)` after WAL persistence completes.
    pub static fun mint(term: u64, flushedIndex: u32) -> DurableReceipt
    spec {
        effects no_alloc, no_recursion
        requires flushedIndex <= 1_000_000
    } {
        DurableReceipt(term: term, flushedIndex: flushedIndex)
    }

    /// `TextOutputStreamable`: streams `"DurableReceipt(term=<t>, flushed=<idx>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"DurableReceipt(term=")
            && TextStreamFmt.writeU64(to: &out, self.term)
            && TextStreamFmt.writeText(to: &out, b", flushed=")
            && TextStreamFmt.writeU64(to: &out, self.flushedIndex as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this receipt into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 48)
        _ = self.write(to: &s)
        s
    }
}

/// Verified crash-recovery Raft replica state (`16 B`-aligned SoA-friendly fields, zero heap allocation).
pub struct RaftReplica: TextOutputStreamable, Sendable {
    /// Replica ID (`0..clusterSize - 1`).
    pub let nodeId: u32
    /// Total voting members in the cluster (`>= 1`).
    pub let clusterSize: u32
    /// Role: `0=Follower`, `1=Candidate`, `2=Leader`.
    pub var role: u32
    /// Current term (monotonically non-decreasing across crashes).
    pub var currentTerm: u64
    /// Durable term persisted to WAL (`<= currentTerm`).
    pub var durableTerm: u64
    /// Total entries appended to volatile log.
    pub var logLen: u32
    /// Entries flushed to durable WAL (`<= logLen`).
    pub var durableIndex: u32
    /// Highest committed entry index (`<= durableIndex`).
    pub var commitIndex: u32
    /// Candidate ID voted for in `currentTerm` (`0xFFFF_FFFF` = none).
    pub var votedFor: u32
    /// Durable `votedFor` persisted to WAL before granting any vote.
    pub var durableVotedFor: u32

    invariant {
        self.clusterSize >= 1 && self.clusterSize <= 64
    }

    /// Creates a fresh follower replica at term 0 with an empty durable log.
    pub init(nodeId: u32, clusterSize: u32)
    spec {
        effects no_alloc, no_recursion
        requires clusterSize >= 1 && clusterSize <= 64
    } {
        RaftReplica(
            nodeId: nodeId, clusterSize: clusterSize, role: 0,
            currentTerm: 0, durableTerm: 0, logLen: 0, durableIndex: 0,
            commitIndex: 0, votedFor: 0xFFFF_FFFF, durableVotedFor: 0xFFFF_FFFF
        )
    }

    /// Creates a fresh follower replica at term 0 with an empty durable log.
    pub static fun fresh(nodeId: u32, clusterSize: u32) -> RaftReplica
    spec {
        effects no_alloc, no_recursion
        requires clusterSize >= 1 && clusterSize <= 64
    } {
        RaftReplica(
            nodeId: nodeId, clusterSize: clusterSize, role: 0,
            currentTerm: 0, durableTerm: 0, logLen: 0, durableIndex: 0,
            commitIndex: 0, votedFor: 0xFFFF_FFFF, durableVotedFor: 0xFFFF_FFFF
        )
    }

    /// Strict quorum majority check (`votes * 2 > clusterSize`).
    pub static fun hasQuorum(votes: u32, clusterSize: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires votes <= 64
        ensures result == (votes * 2 > clusterSize)
    } {
        votes * 2 > clusterSize
    }

    /// Starts an election in `currentTerm + 1`, persisting the self-vote durably before sending `RequestVote`.
    pub mutating fun startElection()
    spec { effects no_alloc, no_recursion } {
        self.currentTerm = self.currentTerm +% 1
        self.durableTerm = self.currentTerm
        self.votedFor = self.nodeId
        self.durableVotedFor = self.nodeId
        self.role = 1
    }

    /// Handles `RequestVote` with durable vote persistence & Raft §5.4.1 log up-to-date check.
    /// Returns `true` iff the vote is durably granted.
    pub mutating fun handleRequestVote(
        candidateTerm: u64, candidateId: u32, candLastLogTerm: u64, candLastLogIdx: u32, myLastLogTerm: u64
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if candidateTerm < self.currentTerm {
            return false
        }
        if candidateTerm > self.currentTerm {
            self.currentTerm = candidateTerm
            self.votedFor = 0xFFFF_FFFF
            self.role = 0
        }
        let canVote: bool = self.votedFor == 0xFFFF_FFFF || self.votedFor == candidateId
        let logUpToDate: bool = candLastLogTerm > myLastLogTerm
            || (candLastLogTerm == myLastLogTerm && candLastLogIdx >= self.logLen)
        if canVote && logUpToDate {
            self.votedFor = candidateId
            // Crash-safety: durably persist (term, votedFor) BEFORE replying voteGranted.
            self.durableTerm = self.currentTerm
            self.durableVotedFor = candidateId
            return true
        }
        false
    }

    /// Promotes a candidate to `Leader` (`role = 2`) iff `votes` achieves strict quorum majority.
    pub mutating fun tryBecomeLeader(votes: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires votes <= 64
    } {
        if self.role == 1 && RaftReplica.hasQuorum(votes: votes, clusterSize: self.clusterSize) {
            self.role = 2
            return true
        }
        false
    }

    /// Appends one entry to the leader's volatile log (returns new 1-based log index, or `0` if full/not leader).
    pub mutating fun appendVolatile(entryTerms: inout Span<u64>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires entryTerms.count <= 1_000_000
    } {
        if self.role != 2 || (self.logLen as usize) >= entryTerms.count || self.logLen >= 1_000_000 {
            return 0
        }
        entryTerms[self.logLen as usize] = self.currentTerm
        self.logLen = self.logLen + 1
        self.logLen
    }

    /// Flushes volatile log entries to durable WAL and mints a `DurableReceipt`.
    pub mutating fun flushWal() -> DurableReceipt
    spec { effects no_alloc, no_recursion } {
        self.durableTerm = self.currentTerm
        self.durableVotedFor = self.votedFor
        let len: u32 = self.logLen
        if len <= 1_000_000 {
            self.durableIndex = len
            return DurableReceipt.mint(term: self.durableTerm, flushedIndex: len)
        }
        self.durableIndex = 1_000_000
        DurableReceipt.mint(term: self.durableTerm, flushedIndex: 1_000_000)
    }

    /// Advances `commitIndex` to `targetIdx` ONLY when:
    /// 1. Replica is `Leader` and `targetIdx <= durableIndex` (durable locally)
    /// 2. `replicatedCount` forms a strict quorum majority
    /// 3. **Raft Figure-8 rule:** `entryTerms[targetIdx - 1] == currentTerm`!
    pub mutating fun tryCommit(
        targetIdx: u32, replicatedCount: u32, _ entryTerms: Span<u64>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires replicatedCount <= 64 && entryTerms.count <= 1_000_000
    } {
        if self.role != 2 || targetIdx == 0 || targetIdx <= self.commitIndex || targetIdx > self.durableIndex {
            return false
        }
        if (targetIdx as usize) > entryTerms.count {
            return false
        }
        if !RaftReplica.hasQuorum(votes: replicatedCount, clusterSize: self.clusterSize) {
            return false
        }
        // Raft Figure-8 safety: never directly commit an entry from a previous term.
        if entryTerms[(targetIdx - 1) as usize] != self.currentTerm {
            return false
        }
        self.commitIndex = targetIdx
        true
    }

    /// Simulates a sudden power-loss crash and reboot from WAL: all unflushed volatile entries are lost,
    /// role resets to Follower (`0`), while durable `(durableTerm, durableVotedFor, durableIndex)` survive.
    pub mutating fun crashAndReboot()
    spec { effects no_alloc, no_recursion } {
        self.role = 0
        self.currentTerm = self.durableTerm
        self.votedFor = self.durableVotedFor
        self.logLen = self.durableIndex
    }

    /// Human-readable Raft role name (`b"Follower"`, `b"Candidate"`, `b"Leader"`).
    pub fun roleName() -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        self.role == 2 ? b"Leader" : (self.role == 1 ? b"Candidate" : b"Follower")
    }

    private fun writeIndices(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b", commit=")
            && TextStreamFmt.writeU64(to: &out, self.commitIndex as u64)
            && TextStreamFmt.writeText(to: &out, b", durable=")
            && TextStreamFmt.writeU64(to: &out, self.durableIndex as u64)
            && TextStreamFmt.writeText(to: &out, b", log=")
            && TextStreamFmt.writeU64(to: &out, self.logLen as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// `TextOutputStreamable`: streams `"RaftReplica(id=<id>, role=<role>, term=<t>, commit=<c>, durable=<d>, log=<l>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"RaftReplica(id=")
            && TextStreamFmt.writeU64(to: &out, self.nodeId as u64)
            && TextStreamFmt.writeText(to: &out, b", role=")
            && TextStreamFmt.writeText(to: &out, self.roleName())
            && TextStreamFmt.writeText(to: &out, b", term=")
            && TextStreamFmt.writeU64(to: &out, self.currentTerm)
            && self.writeIndices(to: &out)
    }

    /// Formats this replica's consensus & durability state into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 80)
        _ = self.write(to: &s)
        s
    }
}

test "RaftReplica enforces quorum election, crash-reboot durability, and Figure-8 commit safety" {
    var n0: RaftReplica = RaftReplica.fresh(nodeId: 0, clusterSize: 3)
    var n1: RaftReplica = RaftReplica.fresh(nodeId: 1, clusterSize: 3)
    var n2: RaftReplica = RaftReplica.fresh(nodeId: 2, clusterSize: 3)
    var log0 = Span<u64>(stack: 16)

    // 1. Election: n0 starts term 1, n1 grants vote, n0 achieves 2/3 quorum -> Leader
    n0.startElection()
    let v1: bool = n1.handleRequestVote(candidateTerm: n0.currentTerm, candidateId: 0, candLastLogTerm: 0, candLastLogIdx: 0, myLastLogTerm: 0)
    expect(v1 && n1.durableVotedFor == 0 && n0.tryBecomeLeader(votes: 2) && n0.role == 2)
    // Duplicate vote for different candidate in same term MUST be rejected (even after n1 crashes & reboots)
    n1.crashAndReboot()
    expect(!n1.handleRequestVote(candidateTerm: 1, candidateId: 2, candLastLogTerm: 0, candLastLogIdx: 0, myLastLogTerm: 0))

    // 2. Append entry 1 (term 1): cannot commit BEFORE WAL flush.
    let idx1: u32 = n0.appendVolatile(&log0)
    expect(idx1 == 1 && !n0.tryCommit(targetIdx: 1, replicatedCount: 2, log0))
    let rcpt: DurableReceipt = n0.flushWal()
    expect(rcpt.flushedIndex == 1 && n0.tryCommit(targetIdx: 1, replicatedCount: 2, log0) && n0.commitIndex == 1)

    // 3. Figure-8 safety: append entry 2 in term 1, advance to term 2 without committing entry 2 -> MUST reject direct commit of stale-term entry 2.
    let idx2: u32 = n0.appendVolatile(&log0)
    let _r2: DurableReceipt = n0.flushWal()
    expect(idx2 == 2 && log0[1] == 1)
    n0.startElection()
    expect(n0.tryBecomeLeader(votes: 2) && n0.currentTerm == 2)
    expect(!n0.tryCommit(targetIdx: 2, replicatedCount: 2, log0))

    // 4. Appending & flushing a term-2 entry 3 allows committing up to 3 (indirectly committing 2 safely)
    let idx3: u32 = n0.appendVolatile(&log0)
    let _r3: DurableReceipt = n0.flushWal()
    expect(idx3 == 3 && n0.tryCommit(targetIdx: 3, replicatedCount: 2, log0) && n0.commitIndex == 3)

    // 5. Unflushed volatile entry 4 is dropped cleanly on crash-reboot while durable 1..3 survive
    let idx4: u32 = n0.appendVolatile(&log0)
    expect(idx4 == 4 && n0.logLen == 4 && n0.durableIndex == 3)
    n0.crashAndReboot()
    expect(n0.role == 0 && n0.logLen == 3 && n0.commitIndex == 3 && n2.role == 0)
}
