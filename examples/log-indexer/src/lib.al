proven mod log_indexer

use scanner

/// Multi-package workspace log-line indexer combining `use scanner` with `FormalSAT` proofs.
pub struct LogIndexer {
    /// Counts lines (`1 + newline_count` when non-empty, `0` when empty).
    pub fun count_lines(_ payload: Span<u8>) -> usize
    spec {
        ensures true
    } {
        if payload.count == 0 { return 0 }
        let newlines: usize = LogScanner.count_byte(payload, target: 10)
        newlines +% 1
    }

    /// Computes capped batch size for parallel index shards (`1 <= result <= 64`).
    pub fun shard_count(_ total_lines: u32) -> u32
    spec {
        ensures result >= 1 && result <= 64
    } {
        total_lines <= 64 ? (total_lines == 0 ? 1 : total_lines) : 64
    }
}

suite "Multi-Package Workspace: log_indexer + scanner" {
    test "LogIndexer counts SIMD-scanned log lines across package boundaries" {
        var log: Span<u8> = StackBuf.alloc(40)
        for i in 0..40 { log[i] = 65 }
        log[9] = 10
        log[29] = 10
        LogIndexer.count_lines(log) == 3 && LogIndexer.shard_count(0) == 1 && LogIndexer.shard_count(1000) == 64
    }
}
