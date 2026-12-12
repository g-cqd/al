#if arch(arm64) && os(macOS)
    internal import Darwin

    @_silgen_name("sys_icache_invalidate")
    private func sysICacheInvalidateRunner(_ start: UnsafeMutableRawPointer, _ len: Int)

    /// C-ABI vtable passed as `io: ConsoleCap` into compiled ARM64 `main(io: ConsoleCap)`.
    private struct RawConsoleCap {
        let printRaw: @convention(c) (UnsafePointer<UInt8>, UInt) -> Void
        let printInt: @convention(c) (Int64) -> Void
        let printLine: @convention(c) (UnsafePointer<UInt8>, UInt) -> Void
    }

    private func stdoutPrintRaw(_ ptr: UnsafePointer<UInt8>, _ len: UInt) {
        _ = Darwin.write(STDOUT_FILENO, ptr, Int(len))
    }

    private func stdoutPrintLine(_ ptr: UnsafePointer<UInt8>, _ len: UInt) {
        _ = Darwin.write(STDOUT_FILENO, ptr, Int(len))
        var nl: UInt8 = 0x0A
        _ = Darwin.write(STDOUT_FILENO, &nl, 1)
    }

    private func stdoutPrintInt(_ value: Int64) {
        let text = "\(value)\n"
        text.withCString { cstr in
            _ = Darwin.write(STDOUT_FILENO, cstr, strlen(cstr))
        }
    }

    /// Loads an entire multi-function ``Arm64Module`` into W^X `MAP_JIT` memory, patches sibling
    /// `bl` calls and 64-bit `rodata` string pointers, and executes `pub fun main(io: ConsoleCap)`
    /// directly on Apple Silicon — zero C compiler, zero clang, zero LLVM!
    public enum Arm64ModuleRunner {
        public static func runMain(_ module: Arm64Module) throws(Arm64EmitError) -> Int32 {
            guard module.function(named: "main") != nil else {
                throw Arm64EmitError("module '\(module.moduleName)' has no 'main' function")
            }

            // Lay out every function word-aligned in a single contiguous instruction buffer.
            var allWords: [UInt32] = []
            var fnWordOffsets: [String: Int] = [:]
            for fn in module.functions {
                fnWordOffsets[fn.name] = allWords.count
                allWords.append(contentsOf: fn.instructions)
            }

            let codeByteCount = allWords.count * 4
            let pageSize = max(16_384, ((codeByteCount + 16_383) / 16_384) * 16_384)
            guard
                let codeMem = mmap(
                    nil,
                    pageSize,
                    PROT_READ | PROT_WRITE | PROT_EXEC,
                    MAP_PRIVATE | MAP_ANON | MAP_JIT,
                    -1,
                    0
                ), codeMem != MAP_FAILED
            else {
                throw Arm64EmitError("mmap(MAP_JIT) failed for module runner")
            }
            defer { munmap(codeMem, pageSize) }

            // Pin read-only UTF-8 string pool (`rodata`) for the lifetime of `main`.
            let rodataBuf = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: max(1, module.rodata.count))
            defer { rodataBuf.deallocate() }
            if !module.rodata.isEmpty, let dstBase = rodataBuf.baseAddress {
                module.rodata.withUnsafeBytes { raw in
                    if let src = raw.baseAddress { memcpy(dstBase, src, raw.count) }
                }
            }
            let rodataBaseAddr = UInt64(UInt(bitPattern: rodataBuf.baseAddress))

            // Patch all sibling `bl` calls and 64-bit `rodata` string pointer loads!
            for fn in module.functions {
                guard let fnBase = fnWordOffsets[fn.name] else { continue }
                for reloc in fn.callRelocs {
                    guard let calleeWord = fnWordOffsets[reloc.callee] else {
                        throw Arm64EmitError("unresolved call to '\(reloc.callee)' from '\(fn.name)'")
                    }
                    let siteWord = fnBase + reloc.insnIndex
                    let delta = calleeWord - siteWord
                    let imm26 = UInt32(bitPattern: Int32(delta)) & 0x03FF_FFFF
                    allWords[siteWord] = 0x9400_0000 | imm26
                }
                for reloc in fn.rodataRelocs {
                    let addr = rodataBaseAddr &+ UInt64(reloc.rodataOffset)
                    let site = fnBase + reloc.insnIndex
                    let rd = reloc.reg.raw
                    allWords[site + 0] = 0xD280_0000 | (UInt32((addr >> 0) & 0xFFFF) << 5) | rd
                    allWords[site + 1] = 0xF2A0_0000 | (UInt32((addr >> 16) & 0xFFFF) << 5) | rd
                    allWords[site + 2] = 0xF2C0_0000 | (UInt32((addr >> 32) & 0xFFFF) << 5) | rd
                    allWords[site + 3] = 0xF2E0_0000 | (UInt32((addr >> 48) & 0xFFFF) << 5) | rd
                }
            }

            // Copy patched machine code into W^X `MAP_JIT` page and flush instruction cache.
            pthread_jit_write_protect_np(0)
            allWords.withUnsafeBytes { raw in
                if let src = raw.baseAddress { memcpy(codeMem, src, raw.count) }
            }
            pthread_jit_write_protect_np(1)
            sysICacheInvalidateRunner(codeMem, codeByteCount)

            guard let mainWord = fnWordOffsets["main"] else {
                throw Arm64EmitError("missing 'main' entry point")
            }
            let mainPtr = codeMem.advanced(by: mainWord * 4)
            let capBox = RawConsoleCap(
                printRaw: stdoutPrintRaw,
                printInt: stdoutPrintInt,
                printLine: stdoutPrintLine
            )
            return invokeMain(mainPtr, cap: capBox)
        }

        private static func invokeMain(_ mainPtr: UnsafeMutableRawPointer, cap: RawConsoleCap) -> Int32 {
            let vtable: [UnsafeRawPointer] = [
                unsafeBitCast(cap.printRaw, to: UnsafeRawPointer.self),
                unsafeBitCast(cap.printInt, to: UnsafeRawPointer.self),
                unsafeBitCast(cap.printLine, to: UnsafeRawPointer.self)
            ]
            typealias MainFn = @convention(c) (UnsafeRawPointer) -> Int32
            let entry = unsafeBitCast(mainPtr, to: MainFn.self)
            return vtable.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return 1 }
                return entry(base)
            }
        }
    }
#endif
