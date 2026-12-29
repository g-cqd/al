/// Wave 91 (`t1101` — `BSOTA-56 W91-A`) Verification Suite:
/// `TextOutputStream` summaries & ergonomic inspection across `OrderedDictionary`, `OrderedSet`, & `Set`.
///
/// Proves byte-for-byte parity between 0-alloc `TextSpanSink` and owned `String` for `writeSummary`/`summaryString`,
/// plus optional `get`/`firstKey`/`lastKey`/`first`/`last`/`capacity` — all with `0` leaks under `--sanitize=all --check-leaks`!
proven mod compiler.tests.t_bsota56_ordered_set_dict_stream

use al.std.collections.ordered_dictionary
use al.std.collections.ordered_set
use al.std.collections.set
use al.std.core.bytes
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

suite "Wave 91 t1101 (BSOTA-56 W91-A): OrderedDictionary, OrderedSet & Set TextOutputStream" {
    test "OrderedDictionary get/firstKey/lastKey & writeSummary/summaryString match on TextSpanSink & String" {
        var od = OrderedDictionary<u64, u64>()
        defer { od.release() }
        expect(od.isEmpty && od.firstKey() == nil && od.lastKey() == nil && od.get(1) == nil)
        od.set(20, 200)
        od.set(10, 100)
        od.set(30, 300)
        expect((od.firstKey() ?? 0) == 20 && (od.lastKey() ?? 0) == 30 && (od.get(10) ?? 0) == 100 && od.get(99) == nil)

        var buf = Span<u8>(stack: 64)
        var sink = TextSpanSink(buffer: buf)
        var str = String()
        expect(od.writeSummary(to: &sink) && od.writeSummary(to: &str))
        var sum: String = od.summaryString()
        expect(Substring(sink.written) == "OrderedDictionary(count=3)")
        expect(sink.count == str.count && sink.count == sum.count && Bytes.equals(sink.written, at: 0, len: sink.count, str.asSpan()) && Bytes.equals(sink.written, at: 0, len: sink.count, sum.asSpan()))
    }

    test "OrderedSet first/last & writeSummary/summaryString match on TextSpanSink & String" {
        var os = OrderedSet<u64>()
        defer { os.release() }
        expect(os.isEmpty && os.first() == nil && os.last() == nil)
        expect(os.append(7) && os.append(42) && os.append(99) && !os.append(42))
        expect((os.first() ?? 0) == 7 && (os.last() ?? 0) == 99)

        var buf = Span<u8>(stack: 64)
        var sink = TextSpanSink(buffer: buf)
        var str = String()
        expect(os.writeSummary(to: &sink) && os.writeSummary(to: &str))
        var sum: String = os.summaryString()
        expect(Substring(sink.written) == "OrderedSet(count=3)")
        expect(sink.count == str.count && sink.count == sum.count && Bytes.equals(sink.written, at: 0, len: sink.count, str.asSpan()) && Bytes.equals(sink.written, at: 0, len: sink.count, sum.asSpan()))
    }

    test "Set capacity & writeSummary/summaryString match on TextSpanSink & String (empty & populated, 0 leaks)" {
        var s = Set<u64>()
        defer { s.release() }
        expect(s.isEmpty && s.capacity == 0)
        var b0 = Span<u8>(stack: 64)
        var k0 = TextSpanSink(buffer: b0)
        expect(s.writeSummary(to: &k0) && Substring(k0.written) == "Set(count=0, capacity=0)")

        expect(s.insert(1) && s.insert(2) && s.insert(3))
        expect(s.count == 3 && s.capacity == 16)
        var b1 = Span<u8>(stack: 64)
        var k1 = TextSpanSink(buffer: b1)
        var str = String()
        expect(s.writeSummary(to: &k1) && s.writeSummary(to: &str))
        var sum: String = s.summaryString()
        expect(Substring(k1.written) == "Set(count=3, capacity=16)")
        expect(k1.count == str.count && k1.count == sum.count && Bytes.equals(k1.written, at: 0, len: k1.count, str.asSpan()) && Bytes.equals(k1.written, at: 0, len: k1.count, sum.asSpan()))
    }
}
