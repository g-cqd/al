/// E2E Regression Suite — `extern "C" { ... }` Blocks, `extern "C" fun` / `native "C" fun`,
/// and Live `libc` FFI Calls (`t604` + `t605` + `t606`).
proven mod al.compiler.tests.t_extern_c_and_import_c

pub extern "C" {
    fun strnlen(_ s: Str, _ maxLen: usize) -> usize
    fun memchr(_ buf: *u8, _ ch: i32, _ n: usize) -> *u8;
    pub fun abs(_ x: i32) -> i32
}

extern "C" fun strncmp(_ a: Str, _ b: Str, _ n: usize) -> i32

native "C" fun labs(_ x: i64) -> i64

fun measureCStr(_ s: Str) -> usize
spec { effects unsafe } {
    unsafe { strnlen(s, 256) }
}

fun cmpCStr(_ a: Str, _ b: Str, _ n: usize) -> i32
spec { effects unsafe } {
    unsafe { strncmp(a, b, n) }
}

test "extern \"C\" blocks, extern \"C\" fun, and native \"C\" fun link & execute against libc" {
    expect(measureCStr("hello_al_ffi") == 12)
    expect(measureCStr("") == 0)
    expect(cmpCStr("alpha", "alpha", 5) == 0)
    expect(cmpCStr("alpha", "beta", 5) < 0)
    expect(unsafe { abs(-42) } == 42)
    expect(unsafe { labs(-1_000_000_000_000) } == 1_000_000_000_000)

    var buf = Span<u8>(stack: 4)
    buf[0] = 10
    buf[1] = 20
    buf[2] = 30
    buf[3] = 40
    let hit: *u8 = unsafe { memchr(buf.rawPtr, 30, 4) }
    let miss: *u8 = unsafe { memchr(buf.rawPtr, 99, 4) }
    expect((hit as u64) == ((buf.rawPtr as u64) +% 2) && (miss as u64) == 0)
}
