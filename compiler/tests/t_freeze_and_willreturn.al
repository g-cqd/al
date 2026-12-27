/// Verification suite for Wave 24 `t683` (`AL-SEC-11` LLVM `freeze` at raw-pointer & FFI boundaries)
/// and `t685` (`AL-BUG-17` guarding `willreturn` against unbounded backward-edge loops).
mod compiler.tests.t_freeze_and_willreturn

extern "C" fun strlen(_ s: Str) -> usize

/// Raw-pointer dereference whose loaded value feeds signed arithmetic & branching (protected by `freeze`).
pub fun rawLoadAndBranch(_ ptr: *u32, idx: usize) -> u32 {
    let v: u32 = unsafe { ptr[idx] }
    let doubled: u32 = v +% v
    (doubled & 1) == 0 ? (v +% 1) : 0
}

/// External C FFI return value frozen before feeding branch/comparison logic.
pub fun ffiLenScore(_ s: Str) -> u64 {
    let n: usize = strlen(s)
    let m: u64 = (n as u64) +% 1
    m > 0 ? m : 0
}

/// Intentional unbounded spin/event loop (`while x != 0` with odd step — non-terminating when `stop == 0`,
/// exits cleanly when `stop != 0`). Must NOT receive `willreturn` so LLVM 23 `-O2` never deletes the loop!
pub fun guardedEventLoop(stop: u32) -> u32 {
    var x: u32 = 1
    var ticks: u32 = 0
    while x != 0 {
        ticks +%= 1
        if stop != 0 && ticks >= stop {
            return ticks
        }
        x = (x *% 2) +% 1
    }
    ticks
}

/// Pure non-terminating spin loop (never called in tests, compiled under `-O2` to prove loop body is preserved
/// instead of folded into `unreachable` / `ret 0`).
pub fun intentionalSpinLoop(seed: u32) -> u32 {
    var x: u32 = seed | 1
    while x != 0 {
        x = (x *% 2) +% 1
    }
    x
}

suite "AL-SEC-11 Freeze & AL-BUG-17 WillReturn Guard" {
    test "raw pointer load freeze preserves exact values and branch invariants" {
        var buf = Span<u32>(stack: 4)
        buf[0] = 41
        buf[1] = 0xFFFF_FFFE
        expect(rawLoadAndBranch(buf.rawPtr as *u32, idx: 0) == 42)
        expect(rawLoadAndBranch(buf.rawPtr as *u32, idx: 1) == 0xFFFF_FFFF)
    }

    test "FFI return value freeze preserves exact C strlen result" {
        expect(ffiLenScore("freeze") == 7)
        expect(ffiLenScore("") == 1)
    }

    test "guarded unbounded event loop executes exact tick count under -O2" {
        expect(guardedEventLoop(stop: 1) == 1)
        expect(guardedEventLoop(stop: 17) == 17)
        expect(guardedEventLoop(stop: 256) == 256)
    }
}
