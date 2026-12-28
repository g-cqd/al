/// Wave 74 (`t1018` — `BSOTA-55 C1 + C2`) Verification Suite:
/// 1. `C1` — Multiple `some P` parameters in one function (`2..3` independent opaque params, including
///    `inout some ByteIn` + `inout some ByteOut` + `some ByteFilter`) across multiple distinct conformer pairs;
/// 2. `C2` — Protocol method dispatch on generic struct fields (`LimitedReader<SliceIn>`, `LimitedReader<ConstIn>`,
///    calling mutating `self.inner.nextByte()` and borrowing `self.inner.peekRemaining()` across multi-word conformers);
/// 3. Combined `C1 + C2`: passing `&limitedSlice` and `&limitedConst` directly into `copyAll(from: &lim, to: &dst)`
///    with zero vtables, zero heap allocations, `--cert=ct` (`PostRaCtCert`) compatibility, and `0` leaks!
proven mod compiler.tests.t_bsota55_multi_some_and_generic_field_proto

use al.std.crypto.constant_time

pub protocol ByteIn {
    mutating fun nextByte() -> u32
    fun peekAt(_ offset: usize) -> u32
}

pub protocol ByteOut {
    mutating fun writeByte(_ b: u8) -> bool
}

pub protocol ByteXform {
    fun apply(_ b: u8) -> u8
}

pub struct SliceIn: ByteIn {
    pub let data: Span<u8>
    pub var pos: usize

    pub mutating fun nextByte() -> u32
    spec { effects constant_time, no_alloc, no_recursion } {
        if self.pos >= self.data.count { return 0xFFFF_FFFF }
        let b: u8 = self.data[self.pos]
        self.pos +%= 1
        b as u32
    }

    pub fun peekAt(_ offset: usize) -> u32 {
        let idx: usize = self.pos +% offset
        idx < self.data.count ? (self.data[idx] as u32) : 0xFFFF_FFFF
    }
}

pub struct ConstIn: ByteIn {
    pub let byteVal: u8
    pub var left: usize

    pub mutating fun nextByte() -> u32
    spec { effects constant_time, no_alloc, no_recursion } {
        if self.left == 0 { return 0xFFFF_FFFF }
        self.left -%= 1
        self.byteVal as u32
    }

    pub fun peekAt(_ offset: usize) -> u32 {
        offset < self.left ? (self.byteVal as u32) : 0xFFFF_FFFF
    }
}

pub struct SumOut: ByteOut {
    pub var count: usize
    pub var sum: u64

    pub mutating fun writeByte(_ b: u8) -> bool
    spec { effects constant_time, no_alloc, no_recursion } {
        self.count +%= 1
        self.sum +%= (b as u64)
        true
    }
}

pub struct XorOut: ByteOut {
    pub var count: usize
    pub var acc: u64
    pub let salt: u64

    pub mutating fun writeByte(_ b: u8) -> bool
    spec { effects constant_time, no_alloc, no_recursion } {
        self.count +%= 1
        self.acc = (self.acc ^ (b as u64)) +% self.salt
        true
    }
}

pub struct AddOneXform: ByteXform {
    pub let delta: u8
    pub fun apply(_ b: u8) -> u8 { b +% self.delta }
}

pub struct XorXform: ByteXform {
    pub let mask: u8
    pub fun apply(_ b: u8) -> u8 { b ^ self.mask }
}

pub struct LimitedReader<R: ByteIn>: ByteIn {
    pub var inner: R
    pub var remaining: usize

    pub mutating fun nextByte() -> u32
    spec { effects constant_time, no_alloc, no_recursion } {
        if self.remaining == 0 { return 0xFFFF_FFFF }
        self.remaining -%= 1
        self.inner.nextByte()
    }

    pub fun peekAt(_ offset: usize) -> u32 {
        offset < self.remaining ? self.inner.peekAt(offset) : 0xFFFF_FFFF
    }
}

pub fun copyAll(from r: inout some ByteIn, to w: inout some ByteOut) -> usize {
    var n: usize = 0
    while true limit 64 {
        let ch: u32 = r.nextByte()
        if ch == 0xFFFF_FFFF { break }
        let _ok: bool = w.writeByte(ch as u8)
        n +%= 1
    }
    n
}

pub fun copyTransformed(from r: inout some ByteIn, to w: inout some ByteOut, using xf: some ByteXform) -> usize {
    var n: usize = 0
    while true limit 64 {
        let ch: u32 = r.nextByte()
        if ch == 0xFFFF_FFFF { break }
        let _ok: bool = w.writeByte(xf.apply(ch as u8))
        n +%= 1
    }
    n
}

pub fun ctStepPair(_ r: inout some ByteIn, _ w: inout some ByteOut) -> u32
spec { effects constant_time, no_alloc, no_recursion } {
    let ch: u32 = r.nextByte()
    let _ok: bool = w.writeByte((ch & 0xFF) as u8)
    ch
}

@export("C")
pub fun ctMultiSomeEntry(_ x: u8) -> u64
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    var r = ConstIn(byteVal: x, left: 2)
    var w = SumOut(count: 0, sum: 0)
    let _a: u32 = ctStepPair(&r, &w)
    let _b: u32 = ctStepPair(&r, &w)
    w.sum
}

suite "Wave 74 t1018 (BSOTA-55 C1 + C2): Multi-some P & Generic Struct Field Protocol Dispatch" {
    test "C1: multi-some copyAll & 3-some copyTransformed specialize cleanly across distinct conformer tuples" {
        // Pair 1: (SliceIn, SumOut)
        var s1 = SliceIn(data: b"ABC", pos: 0)
        var out1 = SumOut(count: 0, sum: 0)
        let n1: usize = copyAll(from: &s1, to: &out1)
        expect(n1 == 3 && out1.count == 3 && out1.sum == (65 +% 66 +% 67))

        // Pair 2: (ConstIn, XorOut)
        var c1 = ConstIn(byteVal: 10, left: 3)
        var out2 = XorOut(count: 0, acc: 0, salt: 1)
        let n2: usize = copyAll(from: &c1, to: &out2)
        // step1: (0^10)+1 = 11; step2: (11^10)+1 = 2; step3: (2^10)+1 = 9
        expect(n2 == 3 && out2.count == 3 && out2.acc == 9)

        // Pair 3 (reversed/crossed): (SliceIn, XorOut) and (ConstIn, SumOut)
        var s2 = SliceIn(data: b"AB", pos: 0)
        var out3 = XorOut(count: 0, acc: 0, salt: 5)
        expect(copyAll(from: &s2, to: &out3) == 2 && out3.acc == (((0 ^ 65) +% 5) ^ 66) +% 5)

        var c2 = ConstIn(byteVal: 7, left: 4)
        var out4 = SumOut(count: 0, sum: 0)
        expect(copyAll(from: &c2, to: &out4) == 4 && out4.sum == 28)

        // 3 independent `some` parameters: (SliceIn, SumOut, AddOneXform) & (ConstIn, SumOut, XorXform)
        var s3 = SliceIn(data: b"ab", pos: 0)
        var out5 = SumOut(count: 0, sum: 0)
        let xf1 = AddOneXform(delta: 1)
        expect(copyTransformed(from: &s3, to: &out5, using: xf1) == 2 && out5.sum == (98 +% 99))

        var c3 = ConstIn(byteVal: 0x0F, left: 2)
        var out6 = SumOut(count: 0, sum: 0)
        let xf2 = XorXform(mask: 0x05)
        expect(copyTransformed(from: &c3, to: &out6, using: xf2) == 2 && out6.sum == 20)

        expect(ctMultiSomeEntry(21) == 42)
    }

    test "C2 + combined C1/C2: LimitedReader<SliceIn> & LimitedReader<ConstIn> dispatch inner methods & pass into copyAll" {
        var lr1 = LimitedReader<SliceIn>(inner: SliceIn(data: b"abcdef", pos: 0), remaining: 3)
        expect(lr1.peekAt(0) == 97 && lr1.peekAt(2) == 99 && lr1.peekAt(3) == 0xFFFF_FFFF)
        let b0: u32 = lr1.nextByte()
        let b1: u32 = lr1.nextByte()
        let b2: u32 = lr1.nextByte()
        let eof1: u32 = lr1.nextByte()
        expect(b0 == 97 && b1 == 98 && b2 == 99 && eof1 == 0xFFFF_FFFF && lr1.peekAt(0) == 0xFFFF_FFFF)

        var lr2 = LimitedReader(inner: ConstIn(byteVal: 42, left: 5), remaining: 2)
        expect(lr2.nextByte() == 42 && lr2.nextByte() == 42 && lr2.nextByte() == 0xFFFF_FFFF)

        // Combined C1 + C2: pass two distinct LimitedReader<R> specializations directly into multi-some copyAll!
        var limSlice = LimitedReader<SliceIn>(inner: SliceIn(data: b"ABCDE", pos: 0), remaining: 3)
        var dstA = SumOut(count: 0, sum: 0)
        let copiedA: usize = copyAll(from: &limSlice, to: &dstA)
        expect(copiedA == 3 && dstA.count == 3 && dstA.sum == (65 +% 66 +% 67))

        var limConst = LimitedReader(inner: ConstIn(byteVal: 11, left: 10), remaining: 4)
        var dstB = SumOut(count: 0, sum: 0)
        let copiedB: usize = copyAll(from: &limConst, to: &dstB)
        expect(copiedB == 4 && dstB.count == 4 && dstB.sum == 44)
    }
}
