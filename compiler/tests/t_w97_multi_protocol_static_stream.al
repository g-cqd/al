/// Wave 97 (`t1130` / `W97-A`): Multi-Protocol Conformance (`SameFileStaticProto, TextOutputStreamable`),
/// SplitMix64 Non-Linear `multiOpaqueSpecTag`, & Duplicate `_ovXXX` Specialization Deduplication (`proven mod`, `0` leaks).
proven mod compiler.tests.t_w97_multi_protocol_static_stream

use al.std.core.units
use al.std.platform.gpu.metal
use al.std.text.string
use al.std.text.text_stream
use al.std.time.date

/// Same-file static-requirement protocol paired with cross-module `TextOutputStreamable`.
pub protocol LocalDeviceProto {
    static var isAccelerator: bool { get }
    static fun lineBytes() -> usize
}

pub struct LocalRefDevice: LocalDeviceProto, TextOutputStreamable, Sendable {
    pub let dispatches: u32

    pub static var isAccelerator: bool spec { effects no_alloc, no_recursion } { false }
    pub static fun lineBytes() -> usize spec { effects no_alloc, no_recursion } { 64 }

    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var nb = Span<u8>(stack: 16)
        let n: usize = TextFormatBuf.formatU64(self.dispatches as u64, into: &nb)
        out.write(text: b"LocalRefDevice(n=") && out.write(text: nb[0..n]) && out.write(text: b")")
    }

    pub fun toString() -> String {
        var s = String(capacity: 32)
        _ = self.write(to: &s)
        s
    }
}

private fun formatAnyStreamable(_ item: some TextOutputStreamable, to out: inout some TextOutputStream) -> bool {
    item.write(to: &out)
}

suite "W97-A: Multi-Protocol Static + TextOutputStreamable Conformance & Collision-Free Opaque Specs" {
    test "CPUReferenceDevice conforms to ComputeDevice & TextOutputStreamable with TextSpanSink + String + TextStreamFmt.writeValue parity" {
        var cpu = CPUReferenceDevice()
        expect(!CPUReferenceDevice.isGPU && CPUReferenceDevice.pageSize() == 128 && CPUReferenceDevice.alignPage(129) == 256)
        expect(cpu.recordDispatch() == 1 && cpu.recordDispatch() == 2)

        let want: Span<u8> = b"CPUReferenceDevice(dispatches=2, page=128)"
        var sb = Span<u8>(stack: 64)
        var sink = TextSpanSink(buffer: sb)
        expect(cpu.write(to: &sink) && sink.written == want)

        var strOut = String(capacity: 64)
        defer { strOut.release() }
        expect(cpu.write(to: &strOut) && strOut.utf8 == want)

        var owned: String = cpu.toString()
        defer { owned.release() }
        expect(owned.utf8 == want)

        // Direct 2-some cross-module call on (CPUReferenceDevice, TextSpanSink) & (CPUReferenceDevice, String)
        var sb2 = Span<u8>(stack: 64)
        var sink2 = TextSpanSink(buffer: sb2)
        expect(formatAnyStreamable(cpu, to: &sink2) && sink2.written == want)
        var str2 = String(capacity: 64)
        defer { str2.release() }
        expect(formatAnyStreamable(cpu, to: &str2) && str2.utf8 == want)
    }

    test "same-file LocalDeviceProto + cross-module TextOutputStreamable dispatch cleanly via static & some P" {
        let dev = LocalRefDevice(dispatches: 7)
        expect(!LocalRefDevice.isAccelerator && LocalRefDevice.lineBytes() == 64)

        let want: Span<u8> = b"LocalRefDevice(n=7)"
        var sb = Span<u8>(stack: 32)
        var sink = TextSpanSink(buffer: sb)
        expect(formatAnyStreamable(dev, to: &sink) && sink.written == want)

        var strOut = String(capacity: 32)
        defer { strOut.release() }
        expect(formatAnyStreamable(dev, to: &strOut) && strOut.utf8 == want)

        var owned: String = dev.toString()
        defer { owned.release() }
        expect(owned.utf8 == want)
    }

    test "many cross-module TextOutputStreamable conformers (incl. BasisPoints & CivilDate) compile without duplicate _ovXXX collisions" {
        let grid: DispatchGrid = DispatchGrid.for2D(cols: 64, rows: 32, tile: 16)
        let bp = BasisPoints(250)
        let dt = CivilDate(year: 2026, month: 4, day: 18)

        var b1 = Span<u8>(stack: 64)
        var s1 = TextSpanSink(buffer: b1)
        expect(grid.write(to: &s1) && s1.written == b"DispatchGrid(groups=4x2, threads=16x16)")

        var b2 = Span<u8>(stack: 32)
        var s2 = TextSpanSink(buffer: b2)
        expect(bp.write(to: &s2) && s2.count > 0)

        var b3 = Span<u8>(stack: 32)
        var s3 = TextSpanSink(buffer: b3)
        expect(dt.write(to: &s3) && s3.written == b"2026-04-18")
    }
}
