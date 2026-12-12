#if arch(arm64) && os(macOS)
    internal import Darwin

    @_silgen_name("sys_icache_invalidate")
    private func sysICacheInvalidate(_ start: UnsafeMutableRawPointer, _ len: Int)

    /// W^X-compliant Apple Silicon `MAP_JIT` executor and 2-generation hot-reload seam slot.
    ///
    /// Loads raw ARM64 + NEON machine code emitted by ``Arm64Emitter`` straight into executable
    /// memory (zero C compiler, zero linker, sub-millisecond live seam swapping!).
    public final class Arm64JitExecutor: @unchecked Sendable {
        private let pageSize: Int = 16_384
        private var pages: [UnsafeMutableRawPointer] = []

        public init() {}

        deinit {
            for ptr in pages {
                munmap(ptr, pageSize)
            }
        }

        /// Maps an ``Arm64Function`` into W^X `MAP_JIT` executable memory and returns its entry pointer.
        public func load(_ function: Arm64Function) throws(Arm64EmitError) -> UnsafeMutableRawPointer {
            let byteCount = function.byteCount
            guard byteCount <= pageSize else {
                throw Arm64EmitError("function '\(function.name)' exceeds single 16 KiB JIT page")
            }
            guard
                let mem = mmap(
                    nil,
                    pageSize,
                    PROT_READ | PROT_WRITE | PROT_EXEC,
                    MAP_PRIVATE | MAP_ANON | MAP_JIT,
                    -1,
                    0
                ), mem != MAP_FAILED
            else {
                throw Arm64EmitError("mmap(MAP_JIT) failed")
            }

            let words = function.instructions
            pthread_jit_write_protect_np(0)
            words.withUnsafeBytes { raw in
                if let base = raw.baseAddress {
                    memcpy(mem, base, raw.count)
                }
            }
            pthread_jit_write_protect_np(1)
            sysICacheInvalidate(mem, byteCount)

            pages.append(mem)
            return mem
        }

        public func callI32x3(_ fnPtr: UnsafeMutableRawPointer, _ a: Int32, _ b: Int32, _ c: Int32) -> Int32 {
            typealias Fn = @convention(c) (Int32, Int32, Int32) -> Int32
            return unsafeBitCast(fnPtr, to: Fn.self)(a, b, c)
        }

        public func callUsize2(_ fnPtr: UnsafeMutableRawPointer, _ a: UInt, _ b: UInt) -> UInt {
            typealias Fn = @convention(c) (UInt, UInt) -> UInt
            return unsafeBitCast(fnPtr, to: Fn.self)(a, b)
        }

        public func callFindByte(_ fnPtr: UnsafeMutableRawPointer, bytes: [UInt8], needle: UInt8) -> UInt {
            typealias Fn = @convention(c) (UnsafePointer<UInt8>, UInt, UInt8) -> UInt
            let fn = unsafeBitCast(fnPtr, to: Fn.self)
            return bytes.withUnsafeBufferPointer { buf in
                guard let base = buf.baseAddress else { return 0 }
                return fn(base, UInt(buf.count), needle)
            }
        }

        public func callCtEq(_ fnPtr: UnsafeMutableRawPointer, lhs: [UInt8], rhs: [UInt8]) -> Bool {
            typealias Fn = @convention(c) (UnsafePointer<UInt8>, UInt, UnsafePointer<UInt8>, UInt) -> UInt32
            let fn = unsafeBitCast(fnPtr, to: Fn.self)
            return lhs.withUnsafeBufferPointer { aBuf in
                rhs.withUnsafeBufferPointer { bBuf in
                    guard let aBase = aBuf.baseAddress, let bBase = bBuf.baseAddress else { return true }
                    return fn(aBase, UInt(aBuf.count), bBase, UInt(bBuf.count)) != 0
                }
            }
        }
    }

    /// 2-generation native ARM64 hot-reload seam slot (demonstrating `<1 ms` live code swap!).
    public final class Arm64SeamSlot: @unchecked Sendable {
        private let jit = Arm64JitExecutor()
        private var generations: [UnsafeMutableRawPointer?] = [nil, nil]
        private var activeIndex: Int = 0

        public init() {}

        public func swap(to function: Arm64Function) throws(Arm64EmitError) {
            let nextIndex = 1 - activeIndex
            generations[nextIndex] = try jit.load(function)
            activeIndex = nextIndex
        }

        public func callI32x3(_ a: Int32, _ b: Int32, _ c: Int32) -> Int32 {
            guard let ptr = generations[activeIndex] else { return 0 }
            return jit.callI32x3(ptr, a, b, c)
        }
    }
#endif
