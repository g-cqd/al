/// Linux `@syscall` Unified ABI Parity Regression Test (`t922`):
/// Imports `al.std.io.posix`, `al.std.io.dir`, `al.std.process.posix`, `al.std.process.command`,
/// and `al.std.sandbox.landlock` in ONE translation unit to verify zero `@syscall` LLVMVerifyModule
/// signature collisions on Linux `x86_64` and `aarch64`, plus Darwin and `wasm32` safety.
proven mod compiler.tests.t_linux_syscall_abi_parity

use al.std.io.dir
use al.std.io.posix
use al.std.process.command
use al.std.process.posix
use al.std.sandbox.landlock

suite "Linux @syscall Unified ABI Parity (Posix.linuxSyscall + Dir + ProcessPosix + Landlock)" {
    test "Posix.linuxSyscall unifies syscall ABI across dir, process, and landlock with zero conflicts" {
        if Target.os != .linux {
            expect(Posix.linuxSyscall(434, a1: 0, a2: 0) == -1)
            expect(Posix.linuxSyscall(437, a1: 0, a2: 0, a3: 0, a4: 24) == -1)
        }
        let w: u64 = ProcessPosix.packPollFd(fd: 7, events: ProcessPosix.pollIn)
        expect((w & 0xFFFF_FFFF) == 7 && ProcessPosix.pollRevents(w) == 0)
        expect(Landlock.probeAbiVersion() == 0 || Target.os == .linux)
        let d: Dir = do { try Dir.open("/tmp") } catch _ { return }
        expect(d.rawFileDescriptor >= 0)
        d.release()
    }
}
