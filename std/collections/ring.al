/// `FormalSAT`-proven power-of-2 ring-buffer arithmetic & byte ring queue (`proven`, zero heap).
///
/// Foundation for HPACK/QPACK dynamic tables, HTTP/2 & QUIC stream buffers, and reactor queues.
proven mod al.std.collections.ring

use al.std.core.literals
use al.std.core.ops
use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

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
        ensures result < capacity
    } {
        index & (capacity -% 1)
    }

    /// Returns number of occupied elements (`tail -% head <= capacity`).
    pub static fun used(head: usize, tail: usize, capacity: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires capacity > 0 && (tail -% head) <= capacity
        ensures result <= capacity
    } {
        tail -% head
    }

    /// Returns number of free slots (`capacity - used`).
    pub static fun freeSpace(head: usize, tail: usize, capacity: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires capacity > 0 && (tail -% head) <= capacity
        ensures result <= capacity
        ensures result + (tail -% head) == capacity
    } {
        capacity -% (tail -% head)
    }

    /// Computes relative ring slot `(newestIndex - relativeOffset) & (capacity - 1)` for HPACK/QPACK reverse indexing.
    pub static fun reverseSlot(newestIndex: usize, relativeOffset: usize, capacity: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires capacity > 0 && (capacity & (capacity -% 1)) == 0
        ensures result < capacity
    } {
        (newestIndex -% relativeOffset) & (capacity -% 1)
    }
}

/// Zero-allocation byte ring-buffer state (`head`, `tail`, `capacity` = power of 2) operating over a caller `Span<u8>`.
pub struct ByteRing: TextOutputStreamable, Sendable {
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
        ensures result.head == 0 && result.tail == 0 && result.capacity == capacity
    } { ByteRing(head: 0, tail: 0, capacity: capacity) }

    /// Resets `head` and `tail` to empty in `O(1)` (`Collection` parity with `Array.clear`/`Set.clear`/`Dictionary.clear`).
    pub mutating fun clear()
    spec {
        effects no_alloc, no_recursion
        ensures self.head == 0 && self.tail == 0
    } {
        self.head = 0
        self.tail = 0
    }

    /// `true` iff no unread bytes are currently buffered (`head == tail`).
    pub var isEmpty: bool { self.head == self.tail }

    /// `true` iff the ring buffer is completely full (`tail -% head == capacity`).
    pub var isFull: bool { (self.tail -% self.head) == self.capacity }

    /// Readable byte count currently buffered (`tail -% head`).
    pub var usedBytes: usize { self.tail -% self.head }

    /// Free byte slots remaining before the ring is full.
    pub var freeBytes: usize { self.capacity -% (self.tail -% self.head) }

    /// Readable byte count currently buffered (`tail -% head`).
    pub var count: usize { self.tail -% self.head }

    /// Free byte slots remaining before the ring is full.
    pub var available: usize { self.capacity -% (self.tail -% self.head) }

    /// Remaining writable byte capacity before the ring is full (`capacity - count`).
    pub var remainingCapacity: usize { self.capacity -% (self.tail -% self.head) }

    /// `TextOutputStreamable`: streams `"ByteRing(used=<n>, capacity=<c>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"ByteRing(used=")
            && TextStreamFmt.writeU64(to: &out, (self.tail -% self.head) as u64)
            && TextStreamFmt.writeText(to: &out, b", capacity=")
            && TextStreamFmt.writeU64(to: &out, self.capacity as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Streams a compact summary `"ByteRing(used=<n>, capacity=<c>)"` into any `TextOutputStream`.
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool { self.write(to: &out) }

    /// Formats `"ByteRing(used=<n>, capacity=<c>)"` into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 32)
        _ = self.write(to: &s)
        s
    }

    /// Appends up to `source.count` bytes from `source` into `buffer[0..capacity)`. Returns number of bytes written.
    ///
    /// ```al
    /// var ring: ByteRing = ByteRing(capacity: 8)
    /// var storage: Span<u8> = Span<u8>(capacity: 8)
    /// var src: Span<u8> = Span<u8>(capacity: 3)
    /// src[0] = 65
    /// src[1] = 66
    /// src[2] = 67
    /// var dst: Span<u8> = Span<u8>(capacity: 3)
    /// let wrote: usize = ring.append(&storage, src)
    /// let read: usize = ring.pop(storage, &dst, length: 3)
    /// wrote == 3 && read == 3 && dst[0] == 65 && dst[2] == 67 && ring.count == 0
    /// ```
    pub mutating fun append(buffer: inout Span<u8>, _ source: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires self.capacity > 0 && (self.capacity & (self.capacity -% 1)) == 0 && self.capacity <= buffer.count
        requires (self.tail -% self.head) <= self.capacity && source.count <= 1_000_000
        ensures result <= source.count && result <= self.capacity
    } {
        let free: usize = self.capacity -% (self.tail -% self.head)
        let take: usize = source.count <= free ? source.count : free
        let mask: usize = self.capacity -% 1
        for index in 0..take {
            let slotIndex: usize = (self.tail +% index) & mask
            if slotIndex < buffer.count && index < source.count {
                buffer[slotIndex] = source[index]
            }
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
        ensures result <= length && result <= self.capacity
    } {
        let availableCount: usize = self.tail -% self.head
        let take: usize = length <= availableCount ? length : availableCount
        let mask: usize = self.capacity -% 1
        for index in 0..take {
            let slotIndex: usize = (self.head +% index) & mask
            if slotIndex < buffer.count && index < destination.count {
                destination[index] = buffer[slotIndex]
            }
        }
        self.head = self.head +% take
        take
    }
}

test "ByteRing wraps across power-of-2 boundary without loss" {
    var backing = Span<u8>(capacity: 8)
    var ring = ByteRing(capacity: 8)
    let firstSource: Span<u8> = "ABCDEF"
    let firstWritten: usize = ring.append(&backing, firstSource)

    var firstOutput = Span<u8>(capacity: 4)
    let firstRead: usize = ring.pop(backing, &firstOutput, length: 4)

    let secondSource: Span<u8> = "abcde"
    let secondWritten: usize = ring.append(&backing, secondSource)

    var secondOutput = Span<u8>(capacity: 8)
    let secondRead: usize = ring.pop(backing, &secondOutput, length: 7)
    ring.clear()

    expect(firstWritten == 6)
    expect(firstRead == 4)
    expect(firstOutput[0] == 65)
    expect(firstOutput[3] == 68)
    expect(secondWritten == 5)
    expect(secondRead == 7)
    expect(secondOutput[0] == 69)
    expect(secondOutput[1] == 70)
    expect(secondOutput[2] == 97)
    expect(secondOutput[6] == 101)
    expect(ring.count == 0)
}
