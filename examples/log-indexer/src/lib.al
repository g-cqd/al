proven mod log_indexer

use scanner

/// Multi-package workspace log-line indexer combining `use scanner` with `FormalSAT` proofs.
pub struct LogIndexer {
    pub static let maxShards: u32 = 64

    /// Counts lines (`1 + newline_count` when non-empty, `0` when empty).
    pub static fun countLines(_ payload: Span<u8>) -> usize
    spec {
        ensures true
    } {
        if payload.count == 0 {
            return 0
        }
        let newlines: usize = LogScanner.countByte(payload, target: 10)
        newlines +% 1
    }

    /// Computes capped batch size for parallel index shards (`1 <= result <= 64`).
    pub static fun shardCount(_ totalLines: u32) -> u32
    spec {
        ensures result >= 1 && result <= 64
    } {
        totalLines <= LogIndexer.maxShards ? (totalLines == 0 ? 1 : totalLines) : LogIndexer.maxShards
    }
}

suite "Multi-Package Workspace: log_indexer + scanner" {
    test "LogIndexer counts SIMD-scanned log lines across package boundaries" {
        var log = Span<u8>(capacity: 40)
        for i in 0..40 {
            log[i] = 65
        }
        log[9] = 10
        log[29] = 10
        expect(LogIndexer.countLines(log) == 3)
        expect(LogIndexer.shardCount(0) == 1)
        expect(LogIndexer.shardCount(1000) == LogIndexer.maxShards)
    }
}
