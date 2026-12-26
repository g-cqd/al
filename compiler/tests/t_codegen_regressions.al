/// Permanent `-O2` + `--sanitize=all` codegen regression suite:
/// 1. Sub-64-bit `~x` (`LLVMConstInt` exact-width masking — prevents corrupt `APInt(32)` under `-O1/-O2/-O3`).
/// 2. `enum` `mutating fun` `self = Self.variant` (stores exact 4-byte `i32` enum tag, never 8-byte `ptr`).
/// 3. Immutable `let s: Span<f32>` from `unsafe { ptr[0..n] }` / `Span(ptr, count: n)` / `makeSpan<f32>(ptr, n)`.
proven mod compiler.tests.t_codegen_regressions

pub enum RegPhase {
    case idle
    case running
    case done

    pub static fun initial() -> RegPhase { RegPhase.idle }

    pub mutating fun advance() {
        switch self {
            case RegPhase.idle { self = Self.running }
            case RegPhase.running { self = Self.done }
            default { self = Self.done }
        }
    }
}

pub struct BitNotHelper {
    pub static fun inv32(_ x: u32) -> u32 { ~x }
    pub static fun inv16(_ x: u16) -> u16 { ~x }
    pub static fun inv8(_ x: u8) -> u8 { ~x }
    pub static fun clearAndSetHalf(packed: inout Span<u32>, at idx: usize, _ val: u32) {
        let wi: usize = idx >> 1
        let shift = ((idx & 1) << 4) as u32
        let mask: u32 = (0xFFFF as u32) << shift
        let bits: u32 = (val & 0xFFFF) << shift
        packed[wi] = (packed[wi] & (~mask)) | bits
    }
}

pub struct TypedSpanHelper {
    pub static fun readF32At(buf: Span<f32>, idx: usize) -> f32
    spec { effects no_alloc, no_recursion, unsafe } {
        let raw: *f32 = buf.rawPtr
        let view1: Span<f32> = unsafe { raw[0..buf.count] }
        let view2: Span<f32> = unsafe { Span(raw, count: buf.count) }
        let view3: Span<f32> = unsafe { UnsafeRawBuffer.makeSpan<f32>(raw, buf.count) }
        (view1[idx] + view2[idx] + view3[idx]) / 3.0
    }
}

suite "Wave 16 Codegen Regressions (-O2 & ASan)" {
    test "sub-64-bit bitwise NOT in internal static fun stays exact at -O2" {
        expect(BitNotHelper.inv32(0x0000_FFFF) == 0xFFFF_0000)
        expect(BitNotHelper.inv32(0x1234_5678) == 0xEDCB_A987)
        expect(BitNotHelper.inv16(0x00FF) == 0xFF00)
        expect(BitNotHelper.inv8(0x0F) == 0xF0)
        var packed = Span<u32>(stack: 4)
        for i in 0..4 {
            BitNotHelper.clearAndSetHalf(&packed, at: i, (i +% 1) as u32)
        }
        expect((packed[0] & 0xFFFF) == 1 && ((packed[0] >> 16) & 0xFFFF) == 2)
        expect((packed[1] & 0xFFFF) == 3 && ((packed[1] >> 16) & 0xFFFF) == 4)
    }

    test "mutating enum self assignment stores exact 4-byte enum tag (ASan clean)" {
        var p = RegPhase.initial()
        expect(p == RegPhase.idle)
        p.advance()
        expect(p == RegPhase.running)
        p.advance()
        expect(p == RegPhase.done)
    }

    test "immutable let Span<f32> from raw ptr slice/ctor/makeSpan loads full 4-byte f32" {
        var arr = Span<f32>(stack: 4)
        arr[0] = 1.5
        arr[1] = 2.25
        arr[2] = -3.75
        arr[3] = 42.5
        expect(TypedSpanHelper.readF32At(arr, idx: 0) == 1.5)
        expect(TypedSpanHelper.readF32At(arr, idx: 2) == -3.75)
        expect(TypedSpanHelper.readF32At(arr, idx: 3) == 42.5)
    }
}
