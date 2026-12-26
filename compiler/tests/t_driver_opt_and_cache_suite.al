/// Dedicated Compiler `DriverCache` SHA-256 Fingerprinting & Path-Safety Suite (`proven`).
mod compiler.tests.t_driver_opt_and_cache_suite

use compiler.driver.al_cache

test "DriverCache SHA-256 hex fingerprinting is deterministic, edit-sensitive and validates cache dirs" {
    let a: Span<u8> = b"pub fun add(_ x: u64) -> u64 { x +% 1 }"
    let b: Span<u8> = b"pub fun add(_ x: u64) -> u64 { x +% 2 }"
    var h1 = Span<u8>(stack: 65)
    var h2 = Span<u8>(stack: 65)
    var h3 = Span<u8>(stack: 65)
    DriverCache.sha256HexBytes(a, dataLen: a.count, &h1)
    DriverCache.sha256HexBytes(a, dataLen: a.count, &h2)
    DriverCache.sha256HexBytes(b, dataLen: b.count, &h3)
    var same = true
    var diff = false
    for i in 0..64 {
        if h1[i] != h2[i] {
            same = false
        }
        if h1[i] != h3[i] {
            diff = true
        }
    }
    expect(same && diff)
    // `/private/tmp` on macOS (where `/tmp` is a symlink rejected by O_NOFOLLOW); `/tmp` on Linux.
    let safeTmp: Str = Target.os == .linux ? "/tmp" : "/private/tmp"
    expect(DriverCache.isSafeCacheDirectory(safeTmp) && !DriverCache.isSafeCacheDirectory("/nonexistent_al_cache_xyz"))
}
