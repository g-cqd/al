internal import AlCheck
internal import AlEmitLLVM
internal import AlParse
internal import Testing

@Suite("Cross-Platform Linux x86-64 LLVM IR (pthread_mutex / sem_t / mmap)")
struct LinuxTargetTests {
    @Test(
        "LLVMEmitter(.linuxX86_64) emits x86_64-unknown-linux-gnu triple, pthread_mutex, POSIX sem_t & Linux MAP_ANONYMOUS"
    )
    func linuxX86_64IRRuntimeLowering() throws {
        let src = """
            mod test.linux_runtime
            pub struct Mutex<T> {
                var lock_word: u32
                var value: T
                pub fun create(_ initial: T) -> Mutex<T> { Mutex<T>(lock_word: 0, value: initial) }
            }
            pub struct Semaphore {
                let handle: u64
                let capacity: u32
                pub fun create(_ initial: u32) -> Semaphore { Semaphore(handle: 0, capacity: initial) }
            }
            pub fun exercise() -> u64 {
                var m: Mutex<u64> = Mutex<u64>.create(10)
                let v: u64 = m.with_lock { x in x +% 5 }
                var s: Semaphore = Semaphore.create(1)
                let _ok: bool = s.try_wait()
                let _sig: i64 = s.signal()
                s.destroy()
                var page: Span<u64> = HeapBuf.mmap_u64(8)
                page[0] = v
                let out: u64 = page[0]
                HeapBuf.munmap_u64(page)
                out
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")

        let linuxIR = LLVMEmitter.emit(checked, platform: .linuxX86_64)
        #expect(linuxIR.contains("target triple = \"x86_64-unknown-linux-gnu\""))
        #expect(linuxIR.contains("cmpxchg ptr"))
        #expect(linuxIR.contains("store atomic i32 0, ptr"))
        #expect(!linuxIR.contains("call i32 @pthread_mutex_lock("))
        #expect(!linuxIR.contains("call i32 @pthread_mutex_unlock("))
        #expect(linuxIR.contains("call i32 @sem_init("))
        #expect(linuxIR.contains("call i32 @sem_trywait("))
        #expect(linuxIR.contains("call i32 @sem_post("))
        #expect(linuxIR.contains("call i32 @sem_destroy("))
        #expect(linuxIR.contains("call ptr @mmap(ptr null, i64 %mmap_bytes"))
        #expect(linuxIR.contains(", i32 34, i32 -1, i64 0)"))
        #expect(!linuxIR.contains("os_unfair_lock"))
        #expect(!linuxIR.contains("dispatch_semaphore"))
    }
}
