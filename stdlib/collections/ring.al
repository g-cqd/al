/// `FormalSAT`-proven power-of-2 ring-buffer arithmetic & byte ring queue (`proven`, zero heap).
///
/// Foundation for HPACK/QPACK dynamic tables, HTTP/2 & QUIC stream buffers, and reactor queues.
proven mod al.std.collections.ring

use al.std.core.ops
use al.std.core.literals

/// Power-of-2 circular buffer index math with machine-checked bounds & wrap invariants.
pub struct RingMath {
    /// Returns `true` iff `cap` is a non-zero power of two (`cap > 0 && (cap & (cap - 1)) == 0`).
    pub fun is_pow2(_ cap: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (cap > 0 && (cap & (cap -% 1)) == 0)
    } {
        cap > 0 && (cap & (cap -% 1)) == 0
    }

    /// Maps logical position `idx` into `[0, cap)` for any power-of-2 `cap`.
    pub fun slot(_ idx: usize, cap: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires cap > 0 && (cap & (cap -% 1)) == 0
        ensures  result < cap
    } {
        idx & (cap -% 1)
    }

    /// Returns number of occupied elements (`tail -% head <= cap`).
    pub fun used(head: usize, tail: usize, cap: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires cap > 0 && (tail -% head) <= cap
        ensures  result <= cap
    } {
        tail -% head
    }

    /// Returns number of free slots (`cap - used`).
    pub fun free_space(head: usize, tail: usize, cap: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires cap > 0 && (tail -% head) <= cap
        ensures  result <= cap
        ensures  result + (tail -% head) == cap
    } {
        cap -% (tail -% head)
    }

    /// Computes relative ring slot `(newest_idx - rel) & (cap - 1)` for HPACK/QPACK reverse indexing.
    pub fun reverse_slot(newest_idx: usize, rel: usize, cap: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires cap > 0 && (cap & (cap -% 1)) == 0
        ensures  result < cap
    } {
        (newest_idx -% rel) & (cap -% 1)
    }
}

/// Zero-allocation byte ring-buffer state (`head`, `tail`, `cap` = power of 2) operating over a caller `Span<u8>`.
pub struct ByteRing: Resettable, CapacityInitializable, ExpressibleByIntegerLiteral {
    pub var head: usize
    pub var tail: usize
    pub let cap: usize

    /// Initializes a [[ByteRing]] directly from a power-of-two capacity (`var r = ByteRing(capacity: 8)`).
    pub fun create(capacity: usize) -> ByteRing
    spec {
        effects no_alloc, no_recursion
        requires capacity > 0 && (capacity & (capacity -% 1)) == 0
        ensures  result.head == 0 && result.tail == 0 && result.cap == capacity
    } { ByteRing(head: 0, tail: 0, cap: capacity) }

    /// Initializes a [[ByteRing]] directly from a power-of-two capacity literal (`var r: ByteRing = 8`).
    pub fun fromIntegerLiteral(_ cap: i64) -> ByteRing
    spec {
        effects no_alloc, no_recursion
        requires cap > 0 && ((cap as usize) & ((cap as usize) -% 1)) == 0
        ensures  result.head == 0 && result.tail == 0 && result.cap == cap as usize
    } { ByteRing(head: 0, tail: 0, cap: cap as usize) }

    /// Resets `head` and `tail` to empty in `O(1)` (`Resettable`).
    pub fun reset(mut self)
    spec { effects no_alloc, no_recursion; ensures self.head == 0 && self.tail == 0 } {
        self.head = 0
        self.tail = 0
    }

    pub fun make(cap: usize) -> ByteRing
    spec {
        effects no_alloc, no_recursion
        requires cap > 0 && (cap & (cap -% 1)) == 0
        ensures  result.head == 0 && result.tail == 0 && result.cap == cap
    } {
        ByteRing(head: 0, tail: 0, cap: cap)
    }

    pub fun len(self) -> usize
    spec {
        effects no_alloc, no_recursion
        requires self.cap > 0 && (self.tail -% self.head) <= self.cap
        ensures  result <= self.cap
    } {
        self.tail -% self.head
    }

    pub fun available(self) -> usize
    spec {
        effects no_alloc, no_recursion
        requires self.cap > 0 && (self.tail -% self.head) <= self.cap
        ensures  result <= self.cap
    } {
        self.cap -% (self.tail -% self.head)
    }

    /// Appends up to `n` bytes from `src[0..n)` into `buf[0..cap)`. Returns number of bytes written.
    pub fun push(mut self, mut buf: Span<u8>, _ src: Span<u8>, len n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires self.cap > 0 && (self.cap & (self.cap -% 1)) == 0 && self.cap <= buf.count
        requires (self.tail -% self.head) <= self.cap
        requires n <= src.count && n <= 1_000_000
        ensures  result <= n && result <= self.cap
    } {
        let free: usize = self.cap -% (self.tail -% self.head)
        let take: usize = n <= free ? n : free
        let mask: usize = self.cap -% 1
        for i in 0..take {
            let s: usize = (self.tail +% i) & mask
            if s < buf.count && i < src.count { buf[s] = src[i] }
        }
        self.tail = self.tail +% take
        take
    }

    /// Drains up to `n` bytes from `buf[0..cap)` into `dst[0..n)`. Returns number of bytes read.
    pub fun pop(mut self, _ buf: Span<u8>, mut dst: Span<u8>, len n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires self.cap > 0 && (self.cap & (self.cap -% 1)) == 0 && self.cap <= buf.count
        requires (self.tail -% self.head) <= self.cap
        requires n <= dst.count && n <= 1_000_000
        ensures  result <= n && result <= self.cap
    } {
        let avail: usize = self.tail -% self.head
        let take: usize = n <= avail ? n : avail
        let mask: usize = self.cap -% 1
        for i in 0..take {
            let s: usize = (self.head +% i) & mask
            if s < buf.count && i < dst.count { dst[i] = buf[s] }
        }
        self.head = self.head +% take
        take
    }
}

test "ByteRing wraps across power-of-2 boundary without loss" {
    var backing = Span<u8>(capacity: 8)
    var ring = ByteRing(capacity: 8)
    let src1: Span<u8> = "ABCDEF"
    let w1: usize = ring.push(mut backing, src1, len: src1.count)

    var out1 = Span<u8>(capacity: 4)
    let r1: usize = ring.pop(backing, mut out1, len: 4)

    let src2: Span<u8> = "abcde"
    let w2: usize = ring.push(mut backing, src2, len: src2.count)

    var out2 = Span<u8>(capacity: 8)
    let r2: usize = ring.pop(backing, mut out2, len: 7)
    ring.reset()

    w1 == 6 && r1 == 4 && out1[0] == 65 && out1[3] == 68
        && w2 == 5 && r2 == 7 && out2[0] == 69 && out2[1] == 70 && out2[2] == 97 && out2[6] == 101
        && ring.count() == 0
}
