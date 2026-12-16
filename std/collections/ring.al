/// `FormalSAT`-proven power-of-2 ring-buffer arithmetic & byte ring queue (`proven`, zero heap).
///
/// Foundation for HPACK/QPACK dynamic tables, HTTP/2 & QUIC stream buffers, and reactor queues.
proven mod al.std.collections.ring

use al.std.core.ops
use al.std.core.literals

/// Power-of-2 circular buffer index math with machine-checked bounds & wrap invariants.
pub struct RingMath: Sendable {
    /// Returns `true` iff `capacity` is a non-zero power of two (`capacity > 0 && (capacity & (capacity - 1)) == 0`).
    pub static fun isPowerOfTwo(_ capacity: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (capacity > 0 && (capacity & (capacity -% 1)) == 0)
    } {
        capacity > 0 && (capacity & (capacity -% 1)) == 0
    }

    /// Maps logical position `index` into `[0, capacity)` for any power-of-2 `capacity`.
    pub static fun slot(_ index: usize, capacity: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires capacity > 0 && (capacity & (capacity -% 1)) == 0
        ensures  result < capacity
    } {
        index & (capacity -% 1)
    }

    /// Returns number of occupied elements (`tail -% head <= capacity`).
    pub static fun used(head: usize, tail: usize, capacity: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires capacity > 0 && (tail -% head) <= capacity
        ensures  result <= capacity
    } {
        tail -% head
    }

    /// Returns number of free slots (`capacity - used`).
    pub static fun freeSpace(head: usize, tail: usize, capacity: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires capacity > 0 && (tail -% head) <= capacity
        ensures  result <= capacity
        ensures  result + (tail -% head) == capacity
    } {
        capacity -% (tail -% head)
    }

    /// Computes relative ring slot `(newestIndex - relativeOffset) & (capacity - 1)` for HPACK/QPACK reverse indexing.
    pub static fun reverseSlot(newestIndex: usize, relativeOffset: usize, capacity: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires capacity > 0 && (capacity & (capacity -% 1)) == 0
        ensures  result < capacity
    } {
        (newestIndex -% relativeOffset) & (capacity -% 1)
    }
}

/// Zero-allocation byte ring-buffer state (`head`, `tail`, `capacity` = power of 2) operating over a caller `Span<u8>`.
pub struct ByteRing: ExpressibleByIntegerLiteral {
    /// Monotonic read cursor (index in buffer is `head & (capacity - 1)`).
    pub var head: usize
    /// Monotonic write cursor (`tail -% head` equals buffered byte count).
    pub var tail: usize
    /// Power-of-two ring capacity in bytes.
    pub let capacity: usize

    invariant {
        self.capacity > 0 && (self.capacity & (self.capacity -% 1)) == 0
    }

    /// Initializes a [[ByteRing]] directly from a power-of-two capacity (`var ring = ByteRing(capacity: 8)`).
    pub init(capacity: usize)
    spec {
        effects no_alloc, no_recursion
        requires capacity > 0 && (capacity & (capacity -% 1)) == 0
        ensures  result.head == 0 && result.tail == 0 && result.capacity == capacity
    } { ByteRing(head: 0, tail: 0, capacity: capacity) }

    /// Initializes a [[ByteRing]] directly from a power-of-two capacity literal (`var ring: ByteRing = 8`).
    pub init(integerLiteral capacity: i64)
    spec {
        effects no_alloc, no_recursion
        requires capacity > 0 && ((capacity as usize) & ((capacity as usize) -% 1)) == 0
        ensures  result.head == 0 && result.tail == 0 && result.capacity == capacity as usize
    } { ByteRing(head: 0, tail: 0, capacity: capacity as usize) }

    /// Resets `head` and `tail` to empty in `O(1)` (`Resettable`).
    pub mutating fun reset()
    spec {
        effects no_alloc, no_recursion
        ensures self.head == 0 && self.tail == 0
    } {
        self.head = 0
        self.tail = 0
    }

    /// Returns the number of readable bytes currently buffered (`tail -% head`).
    pub fun count() -> usize
    spec {
        effects no_alloc, no_recursion
        requires self.capacity > 0 && (self.tail -% self.head) <= self.capacity
        ensures  result <= self.capacity
    } {
        self.tail -% self.head
    }

    /// Returns the number of free byte slots remaining before the ring is full.
    pub fun available() -> usize
    spec {
        effects no_alloc, no_recursion
        requires self.capacity > 0 && (self.tail -% self.head) <= self.capacity
        ensures  result <= self.capacity
    } {
        self.capacity -% (self.tail -% self.head)
    }

    /// Appends up to `length` bytes from `source[0..length)` into `buffer[0..capacity)`. Returns number of bytes written.
    ///
    /// ```al
    /// var ring: ByteRing = ByteRing(capacity: 8)
    /// var storage: Span<u8> = Span<u8>(capacity: 8)
    /// var src: Span<u8> = Span<u8>(capacity: 3)
    /// src[0] = 65
    /// src[1] = 66
    /// src[2] = 67
    /// var dst: Span<u8> = Span<u8>(capacity: 3)
    /// let wrote: usize = ring.push(inout storage, src, length: 3)
    /// let read: usize = ring.pop(storage, inout dst, length: 3)
    /// wrote == 3 && read == 3 && dst[0] == 65 && dst[2] == 67 && ring.count() == 0
    /// ```
    pub mutating fun push(buffer: inout Span<u8>, _ source: Span<u8>, length: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires self.capacity > 0 && (self.capacity & (self.capacity -% 1)) == 0 && self.capacity <= buffer.count
        requires (self.tail -% self.head) <= self.capacity
        requires length <= source.count && length <= 1_000_000
        ensures  result <= length && result <= self.capacity
    } {
        let free: usize = self.capacity -% (self.tail -% self.head)
        let take: usize = length <= free ? length : free
        let mask: usize = self.capacity -% 1
        for index in 0..take {
            let slotIndex: usize = (self.tail +% index) & mask
            if slotIndex < buffer.count && index < source.count { buffer[slotIndex] = source[index] }
        }
        self.tail = self.tail +% take
        take
    }

    /// Drains up to `length` bytes from `buffer[0..capacity)` into `destination[0..length)`. Returns number of bytes read.
    pub mutating fun pop(_ buffer: Span<u8>, destination: inout Span<u8>, length: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires self.capacity > 0 && (self.capacity & (self.capacity -% 1)) == 0 && self.capacity <= buffer.count
        requires (self.tail -% self.head) <= self.capacity
        requires length <= destination.count && length <= 1_000_000
        ensures  result <= length && result <= self.capacity
    } {
        let availableCount: usize = self.tail -% self.head
        let take: usize = length <= availableCount ? length : availableCount
        let mask: usize = self.capacity -% 1
        for index in 0..take {
            let slotIndex: usize = (self.head +% index) & mask
            if slotIndex < buffer.count && index < destination.count { destination[index] = buffer[slotIndex] }
        }
        self.head = self.head +% take
        take
    }
}

test "ByteRing wraps across power-of-2 boundary without loss" {
    var backing = Span<u8>(capacity: 8)
    var ring = ByteRing(capacity: 8)
    let firstSource: Span<u8> = "ABCDEF"
    let firstWritten: usize = ring.push(inout backing, firstSource, length: firstSource.count)

    var firstOutput = Span<u8>(capacity: 4)
    let firstRead: usize = ring.pop(backing, inout firstOutput, length: 4)

    let secondSource: Span<u8> = "abcde"
    let secondWritten: usize = ring.push(inout backing, secondSource, length: secondSource.count)

    var secondOutput = Span<u8>(capacity: 8)
    let secondRead: usize = ring.pop(backing, inout secondOutput, length: 7)
    ring.reset()

    firstWritten == 6 && firstRead == 4 && firstOutput[0] == 65 && firstOutput[3] == 68
        && secondWritten == 5 && secondRead == 7 && secondOutput[0] == 69 && secondOutput[1] == 70
        && secondOutput[2] == 97 && secondOutput[6] == 101 && ring.count == 0
}
