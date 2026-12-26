/// Verification suite for Wave 21 `t633` (frontend `ubsan_minimal` checks under `--sanitize=ubsan`)
/// and `t622` (`al test --batch` multi-file batched execution).
mod compiler.tests.t_ubsan_and_batch

fun safeShift32(v: u32, amt: u32) -> u32 { v << amt }
fun safeShift64(v: u64, amt: u64) -> u64 { v >> amt }
fun signedDiv32(a: i32, b: i32) -> i32 { a / b }
fun derefPtr(_ p: *u32) -> u32 { unsafe { p[0] } }

suite "UBSan Frontend Checks & Batch Runner" {
    test "valid shifts, divisions, and non-null pointer loads pass cleanly" {
        var amt32: u32 = 5
        var amt64: u64 = 12
        expect(safeShift32(v: 1, amt: amt32) == 32)
        expect(safeShift64(v: 4096, amt: amt64) == 1)
        var denom: i32 = -7
        expect(signedDiv32(a: 42, b: denom) == -6)
        var buf = Span<u32>(stack: 4)
        buf[0] = 0x1234_5678
        expect(derefPtr(buf.rawPtr as *u32) == 0x1234_5678)
    }

    test "signed INT_MIN / -1 traps cleanly (with ubsan kind=2 under --sanitize=ubsan)" {
        var min32: i32 = -2_147_483_647 -% 1
        var neg1: i32 = -1
        expectTrap {
            let _v: i32 = signedDiv32(a: min32, b: neg1)
        }
    }

    test "null pointer dereference traps cleanly (with ubsan kind=3 under --sanitize=ubsan)" {
        var addr: u64 = 0
        expectTrap {
            let v: u32 = derefPtr(addr as *u32)
            expect(v == 0xDEAD_BEEF)
        }
    }
}
