/// Self-hosted P3 regression suite (`compiler/tests/sh32_typed_pointers.al`):
/// 1. Option B typed pointer syntax: `*T` (read-only), `*inout T` (mutable), `*void`
/// 2. Dereference (`*p`), deref store (`*p = v`, `*p += v`), typed indexing (`p[i]`, `p[i] = v`)
/// 3. `span.rawPtr` typed pointer extraction & `*inout T` -> `*T` / `*void` zero-cost coercion
/// 4. Regression tests for `var s: Span<u8>` reassignment (updates BOTH `ptr` AND `count`!)
///    and nested ternary `a ? "FASTER" : (b ? "SLOWER" : "NO_CHANGE")`!
safe mod compiler.tests.sh32_typed_pointers

use al.std.text.substring

fun copyU32(src: *u32, dst: *inout u32, count: usize) {
    for i in 0..count {
        dst[i] = src[i] *% 2
    }
}

fun bumpFirst(p: *inout i64, delta: i64) {
    *p += delta
}

fun readFirst(p: *i64) -> i64 {
    *p
}

fun asOpaque(p: *u8) -> *void {
    p as *void
}

fun pickVerdict(a: bool, b: bool) -> Span<u8> {
    a ? "FASTER" : (b ? "SLOWER" : "NO_CHANGE")
}

suite "compiler.tests.sh32_typed_pointers — P3 *T / *inout T / *void & Span Reassignment" {
    test "*T, *inout T, *void, span.rawPtr, *p, *p += v, p[i] & p[i] = v work end-to-end" {
        var inBuf: Span<u32> = [10, 20, 30, 40]
        var outBuf = Span<u32>(stack: 4)
        let srcPtr: *u32 = inBuf.rawPtr
        let dstPtr: *inout u32 = outBuf.rawPtr
        copyU32(src: srcPtr, dst: dstPtr, count: 4)
        expect(outBuf[0] == 20 && outBuf[1] == 40 && outBuf[2] == 60 && outBuf[3] == 80)

        var nums: Span<i64> = [-5, 100]
        let mp: *inout i64 = nums.rawPtr
        bumpFirst(p: mp, delta: 12)
        expect(readFirst(p: mp) == 7 && nums[0] == 7)
        *mp = -99
        expect(*mp == -99 && mp[1] == 100)

        var bytes: Span<u8> = [65, 66]
        let vp: *void = asOpaque(p: bytes.rawPtr)
        let back: *u8 = vp as *u8
        expect(back[0] == 'A' && back[1] == 'B')

        // Direct `u64 <-> *T / *inout T` casts (`inttoptr` / `ptrtoint`) + compound `p[i] += delta`!
        var floats: Span<f32> = [1.5, 2.25]
        let fp: *inout f32 = floats.rawPtr
        let addr: u64 = fp as u64
        expect(addr != 0)
        let rp: *f32 = addr as *f32
        expect(rp[0] == 1.5 && rp[1] == 2.25)
        let wp: *inout f32 = addr as *inout f32
        wp[1] += 3.75
        expect(floats[1] == 6.0 && rp[1] == 6.0)
        floats[0] += 0.5
        expect(floats[0] == 2.0)

        // Direct cast-write `(addr as *inout f32)[0] = v` and `*(addr as *inout f32) += v`!
        (addr as *inout f32)[0] = 9.0
        *(addr as *inout f32) += 1.5
        expect(floats[0] == 10.5)
    }

    test "var Span<u8> and Substring reassignment updates count accurately & nested ternary strings work" {
        var s: Span<u8> = "NO_CHANGE"
        expect(s.count == 9 && s == "NO_CHANGE")
        s = "FASTER"
        expect(s.count == 6 && s == "FASTER")
        s = "OK"
        expect(s.count == 2 && s == "OK")

        var sub: Substring = "LONG_LABEL"
        expect(sub.count == 10 && sub == "LONG_LABEL")
        sub = "HI"
        expect(sub.count == 2 && sub == "HI")

        let v1: Span<u8> = pickVerdict(a: true, b: false)
        let v2: Span<u8> = pickVerdict(a: false, b: true)
        let v3: Span<u8> = pickVerdict(a: false, b: false)
        expect(v1.count == 6 && v1 == "FASTER")
        expect(v2.count == 6 && v2 == "SLOWER")
        expect(v3.count == 9 && v3 == "NO_CHANGE")
    }
}
