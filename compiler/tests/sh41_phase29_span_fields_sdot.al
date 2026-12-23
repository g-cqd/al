/// Phase 29 E2E Regression Suite — `Span<T>` & `*T`/`Str` Struct Fields (`ByteCursor`, `&h.buf`
/// `inout Span<T>` Reassignment, `--check-leaks`) and Hardware ARM64 NEON `Simd4.sdot` / `udot`
/// (`@llvm.aarch64.neon.sdot.v4i32.v16i8` / `udot`).
mod al.compiler.tests.sh41_phase29_span_fields_sdot

pub struct ByteCursor {
    pub let data: Span<u8>
    pub var offset: usize

    pub fun peek() -> u8 {
        self.offset < self.data.count ? self.data[self.offset] : 0
    }

    pub mutating fun advance() -> u8 {
        if self.offset >= self.data.count {
            return 0
        }
        let b: u8 = self.data[self.offset]
        self.offset +%= 1
        b
    }
}

pub struct SpanHolder {
    pub var buf: Span<u32>
    pub var tag: u32
    pub let label: Str
}

pub struct Phase29Ops {
    pub static fun growBuf(arena: inout Span<u32>, minCap: usize) {
        if arena.count >= minCap {
            return
        }
        var next = Span<u32>(heap: minCap)
        for i in 0..arena.count {
            next[i] = arena[i]
        }
        arena.deallocate()
        arena = next
    }

    pub static fun dotInt8x16(_ a: Span<u8>, _ b: Span<u8>) -> i32 {
        let va: Simd16<u8> = Simd16<u8>.load(a, at: 0)
        let vb: Simd16<u8> = Simd16<u8>.load(b, at: 0)
        let acc: Simd4<u32> = Simd4<u32>.zero().sdot(va, vb)
        acc.reduce_add() as i32
    }

    pub static fun dotUint8x16(_ a: Span<u8>, _ b: Span<u8>) -> u32 {
        let va: Simd16<u8> = Simd16<u8>.load(a, at: 0)
        let vb: Simd16<u8> = Simd16<u8>.load(b, at: 0)
        let acc: Simd4<u32> = Simd4<u32>.zero().udot(va, vb)
        acc.reduce_add()
    }
}

test "Phase 29: Span<u8> & Str struct fields (ByteCursor + mutating advance + &h.buf inout grow)" {
    let data: Span<u8> = b"hello"
    var c = ByteCursor(data: data, offset: 1)
    expect(c.offset == 1 && c.data.count == 5 && c.peek() == 'e')
    expect(c.advance() == 'e' && c.advance() == 'l' && c.offset == 3)
    expect(c.peek() == 'l')

    var h = SpanHolder(buf: Span<u32>(heap: 2), tag: 99, label: "ml")
    h.buf[0] = 10
    h.buf[1] = 20
    Phase29Ops.growBuf(&h.buf, minCap: 8)
    expect(h.tag == 99 && h.buf.count == 8 && h.buf[0] == 10 && h.buf[1] == 20 && h.buf[7] == 0)
    let lp: *u8 = h.label
    expect(lp[0] == 'm' && lp[1] == 'l')
    h.buf.deallocate()
}

test "Phase 29: Hardware NEON Simd4.sdot (signed i8x16) & udot (unsigned u8x16)" {
    // Signed bytes: -2 (0xFE) * 3 = -6 across all 16 lanes => -96; +2 * 5 across 16 lanes => +160
    var sa = Span<u8>(stack: 16)
    var sb = Span<u8>(stack: 16)
    for i in 0..16 {
        sa[i] = i < 8 ? 0xFE : 2
        sb[i] = i < 8 ? 3 : 5
    }
    let sSum: i32 = Phase29Ops.dotInt8x16(sa, sb)
    // 8 * (-2 * 3) + 8 * (2 * 5) = -48 + 80 = 32
    expect(sSum == 32)

    var ua = Span<u8>(stack: 16)
    var ub = Span<u8>(stack: 16)
    for i in 0..16 {
        ua[i] = (i +% 1) as u8
        ub[i] = 2
    }
    // 2 * (1 + 2 + ... + 16) = 2 * 136 = 272
    let uSum: u32 = Phase29Ops.dotUint8x16(ua, ub)
    expect(uSum == 272)
}
