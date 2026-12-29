/// End-to-End Regression Suite — `BSOTA-56 W88-C` (`t1087`):
/// `TextOutputStreamable` & Ergonomic Inspection on `BitSet256`, `Deque<T>`, and `ByteRing` (`0` leaks).
proven mod compiler.tests.t_bsota56_collections_ergonomics

use al.std.collections.bitset
use al.std.collections.deque
use al.std.collections.ring
use al.std.text.string
use al.std.text.text_stream

test "t1087 #1: BitSet256 TextOutputStreamable (TextSpanSink 0-alloc + String toString) & firstSetBit()" {
    var empty = BitSet256()
    expect(empty.isEmpty && empty.firstSetBit() == nil)
    var buf = Span<u8>(stack: 64)
    var sink = TextSpanSink(buffer: buf)
    expect(empty.write(to: &sink) && sink.written == b"{}")

    var s = BitSet256()
    s.insert(0)
    s.insert(3)
    s.insert(7)
    s.insert(130)
    expect(!s.isEmpty && (s.firstSetBit() ?? 999) == 0)

    var buf2 = Span<u8>(stack: 64)
    var sink2 = TextSpanSink(buffer: buf2)
    expect(s.write(to: &sink2) && sink2.written == b"{0, 3, 7, 130}")

    let owned: String = s.toString()
    expect(owned.utf8 == b"{0, 3, 7, 130}")

    s.remove(0)
    expect((s.firstSetBit() ?? 999) == 3)
}

test "t1087 #2: Deque<u64> isEmpty, isFull, remainingCapacity, peekFirst/peekLast wrap-around & writeSummary (0 leaks)" {
    var dq = Deque<u64>(capacity: 4)
    defer { dq.release() }
    expect(dq.isEmpty && !dq.isFull && dq.remainingCapacity == 4)
    expect(dq.peekFirst() == nil && dq.peekLast() == nil)

    dq.pushBack(10)
    dq.pushBack(20)
    dq.pushFront(5)
    dq.pushFront(1)
    expect(!dq.isEmpty && dq.isFull && dq.remainingCapacity == 0)
    expect((dq.peekFirst() ?? 0) == 1 && (dq.peekLast() ?? 0) == 20)

    // Pop & re-push across power-of-2 wrap boundary
    expect(dq.popFrontOr(0) == 1 && !dq.isFull && dq.remainingCapacity == 1)
    dq.pushBack(30)
    expect(dq.isFull && (dq.peekFirst() ?? 0) == 5 && (dq.peekLast() ?? 0) == 30)

    var buf = Span<u8>(stack: 64)
    var sink = TextSpanSink(buffer: buf)
    expect(dq.writeSummary(to: &sink) && sink.written == b"Deque(count=4, capacity=4)")
}

test "t1087 #3: ByteRing isEmpty, isFull, remainingCapacity, TextOutputStreamable & writeSummary (0 leaks)" {
    var backing = Span<u8>(stack: 8)
    var ring = ByteRing(capacity: 8)
    expect(ring.isEmpty && !ring.isFull && ring.remainingCapacity == 8)

    var s0Buf = Span<u8>(stack: 64)
    var s0 = TextSpanSink(buffer: s0Buf)
    expect(ring.write(to: &s0) && s0.written == b"ByteRing(used=0, capacity=8)")

    expect(ring.append(&backing, b"ABCDEFGH") == 8)
    expect(!ring.isEmpty && ring.isFull && ring.remainingCapacity == 0)

    var s1Buf = Span<u8>(stack: 64)
    var s1 = TextSpanSink(buffer: s1Buf)
    expect(ring.writeSummary(to: &s1) && s1.written == b"ByteRing(used=8, capacity=8)")

    var out = Span<u8>(stack: 4)
    expect(ring.pop(backing, &out, length: 3) == 3)
    expect(!ring.isFull && ring.remainingCapacity == 3)

    let str: String = ring.toString()
    expect(str.utf8 == b"ByteRing(used=5, capacity=8)")
}
