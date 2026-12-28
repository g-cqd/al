/// Wave 76 (`t1023`) Cross-Module Helper Module (Module A):
/// Defines protocols, bounded generic `XLimitedReader<R: XByteIn>: XByteIn {` (same-line `{`
/// alongside `any XByteIn`!), cross-module `some P` copiers with ZERO local conformers,
/// and nested `some P -> some P` forwarding helpers.
proven mod compiler.tests.t_bsota55_xmod_helper

pub protocol XByteIn {
    mutating fun nextByte() -> u32
}

pub protocol XByteOut {
    mutating fun writeByte(_ b: u8) -> bool
}

pub protocol XTextSink {
    mutating fun putByte(_ b: u8) -> bool
}

pub protocol XStreamable {
    fun write(to sink: inout some XTextSink) -> bool
}

/// Concrete local conformer so `any XByteIn` existential witness has a valid concrete conformer
/// while `XLimitedReader<R: XByteIn>` (same-line `{`) is cleanly skipped by `ExistentialSynth`.
pub struct LocalConstIn: XByteIn {
    pub let val: u8
    pub var left: usize

    pub mutating fun nextByte() -> u32 {
        if self.left == 0 { return 0xFFFF_FFFF }
        self.left -%= 1
        self.val as u32
    }
}

/// Bounded generic struct with same-line `{` conforming to `XByteIn` (`ExistentialSynth` MUST skip it!).
pub struct XLimitedReader<R: XByteIn>: XByteIn {
    pub var inner: R
    pub var remaining: usize

    pub mutating fun nextByte() -> u32 {
        if self.remaining == 0 { return 0xFFFF_FFFF }
        self.remaining -%= 1
        self.inner.nextByte()
    }
}

/// Cross-module multi-`some` stream copier (zero local `XByteOut` conformers in Module A!).
pub struct XStream {
    pub static fun copyAll(from r: inout some XByteIn, to w: inout some XByteOut) -> usize {
        var n: usize = 0
        while true limit 64 {
            let ch: u32 = r.nextByte()
            if ch == 0xFFFF_FFFF { break }
            _ = w.writeByte(ch as u8)
            n +%= 1
        }
        n
    }

    /// Existential helper proving `any XByteIn` compiles cleanly alongside `XLimitedReader<R: XByteIn>: XByteIn {`.
    pub static fun drainAny(_ r: inout any XByteIn) -> u64 {
        var sum: u64 = 0
        while true limit 64 {
            let ch: u32 = r.nextByte()
            if ch == 0xFFFF_FFFF { break }
            sum +%= (ch as u64)
        }
        sum
    }
}

/// Nested `some P -> some P` forwarding helpers (zero local `XTextSink` or `XStreamable` conformers!).
pub struct XFormat {
    pub static fun writeDigit(to sink: inout some XTextSink, _ digit: u8) -> bool {
        sink.putByte(('0' as u8) +% (digit % 10))
    }

    /// Forwards `inout some XTextSink` directly into another `inout some XTextSink` callee.
    pub static fun writeTagged(to sink: inout some XTextSink, tag: u8, digit: u8) -> bool {
        sink.putByte(tag) && sink.putByte(':') && XFormat.writeDigit(to: &sink, digit)
    }

    /// Multi-`some` nested forwarding: invokes `item.write(to: &sink)` where both `item` and `sink` are `some P`!
    pub static fun writeFramed(_ item: some XStreamable, to sink: inout some XTextSink) -> bool {
        sink.putByte('[') && item.write(to: &sink) && sink.putByte(']')
    }
}

test "XStream.drainAny works with LocalConstIn while ExistentialSynth skips XLimitedReader<R>" {
    var c = LocalConstIn(val: 10, left: 3)
    var refIn: any XByteIn = any XByteIn(&c)
    expect(XStream.drainAny(&refIn) == 30)
}
