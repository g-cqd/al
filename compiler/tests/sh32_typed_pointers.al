/// Regression suite for Option B typed pointers (`*T` with `let`/`var`/`inout`, `*void`, `span.rawPtr`, `*p`, `*p = v`, `p[i]`, `p[i] = v`, `p[i] += v`),
/// `let/var p: *T = u64` & `let/var a: u64 = p` coalescing, plus `var s: Span<u8>` reassignment and nested ternary string literals.
safe mod compiler.tests.sh32_typed_pointers

use al.std.text.substring

fun copyU32(src: *u32, dst: inout *u32, count: usize) {
    for i in 0..count {
        dst[i] = src[i] *% 2
    }
}

fun bumpFirst(p: inout *i64, delta: i64) {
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

suite "SH32 — Typed Pointers (*T + let/var/inout) + Coalescing + Span<u8> Reassignment" {
    test "Typed pointer *T read/write with let/var/inout, span.rawPtr, *p, p[i], *void, & u64 <-> *T coalescing" {
        var inBuf: Span<u32> = [10, 20, 30, 40]
        var outBuf = Span<u32>(stack: 4)
        let srcPtr = inBuf.rawPtr
        var dstPtr = outBuf.rawPtr
        copyU32(src: srcPtr, dst: &dstPtr, count: 4)
        expect(outBuf[0] == 20 && outBuf[1] == 40 && outBuf[2] == 60 && outBuf[3] == 80)

        var nums: Span<i64> = [-5, 100]
        var mp = nums.rawPtr
        bumpFirst(p: &mp, delta: 12)
        expect(readFirst(p: mp) == 7 && nums[0] == 7)
        *mp = -99
        expect(*mp == -99 && mp[1] == 100)

        var bytes: Span<u8> = [65, 66]
        let vp = asOpaque(p: bytes.rawPtr)
        let back: *u8 = vp
        expect(back[0] == 'A' && back[1] == 'B')

        // Direct `let/var p: *T = u64` & `let/var a: u64 = p` coalescing + `var p = addr as *T` + compound `p[i] += delta`!
        var floats: Span<f32> = [1.5, 2.25]
        var fp = floats.rawPtr
        let addr: u64 = fp
        expect(addr != 0)
        let rp: *f32 = addr
        expect(rp[0] == 1.5 && rp[1] == 2.25)
        var wp = addr as *f32
        wp[1] += 3.75
        expect(floats[1] == 6.0 && rp[1] == 6.0)
        var wp2: *f32 = addr
        wp2[0] += 0.5
        expect(floats[0] == 2.0)
    }

    test "var s: Span<u8> & Substring reassignment updates count + nested ternary strings" {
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
