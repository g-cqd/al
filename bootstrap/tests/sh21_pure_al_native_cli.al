/// 100% Pure-`al` Standalone Native CLI Executable (SH21):
/// ZERO Swift, ZERO C11, ZERO `al1_shim.c`, ZERO `.ll` text, ZERO `clang`!
/// Declares POSIX `open`/`read`/`write`/`close` via `native fun`, uses `.count` on `Span`,
/// and compiles directly via `al3 build -O3` (`LLVMBuild*` + raw `/usr/bin/ld` `ld_prime`)!
mod bootstrap.tests.sh21_pure_al_native_cli

native fun write(_ fd: i32, _ buf: Str, _ count: usize) -> i64
native fun open(_ path: Str, _ oflag: i32, _ mode: i32) -> i32
native fun read(_ fd: i32, _ buf: Str, _ count: usize) -> i64
native fun close(_ fd: i32) -> i32

/// Pure-`al` standalone `main()` exercising direct POSIX `write` + `open`/`read`/`close` + `.count`!
pub fun main() -> i32 {
    let banner: Span<u8> = "SH21 pure-al native CLI: ZERO Swift, ZERO C, ZERO clang!\n"
    let wrote: i64 = write(1, banner.ptr, banner.count)
    if wrote != (banner.count as i64) {
        return 1
    }

    let fd: i32 = open("bootstrap/tests/sh21_pure_al_native_cli.al", 0, 0)
    if fd < 0 {
        return 2
    }
    var buf: Span<u8> = Span<u8>(stack: 64)
    let n: i64 = read(fd, buf.ptr, buf.count)
    let _c: i32 = close(fd)
    if n < 3 || buf[0] != 47 || buf[1] != 47 || buf[2] != 47 {
        return 3
    }
    0
}
