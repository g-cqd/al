internal import AlCheck
internal import AlLink
internal import AlPackage
internal import AlParse
internal import Testing

#if canImport(Darwin) && arch(arm64)
    internal import Darwin

    @_silgen_name("sys_icache_invalidate")
    private func sysICacheInvalidate(_ start: UnsafeMutableRawPointer, _ len: Int)
#endif

@Suite("TPDE-style single-pass AArch64 backend, hybrid specialization & incremental query Engine (t260)")
struct TPDEAndQueryEngineTests {
    @Test("IncrementalQueryEngine skips unchanged functions and recomputes only modified functions & callers")
    func incrementalQueryEngineTracksTransitiveDeps() throws {
        let v1 = """
            safe mod probe.t260_inc
            pub fun leaf(_ x: u64) -> u64 { x +% 1 }
            pub fun caller(_ x: u64) -> u64 { leaf(x) +% 2 }
            pub fun unrelated(_ x: u64) -> u64 { x *% 3 }
            """
        let v2 = """
            safe mod probe.t260_inc
            pub fun leaf(_ x: u64) -> u64 { x +% 10 }
            pub fun caller(_ x: u64) -> u64 { leaf(x) +% 2 }
            pub fun unrelated(_ x: u64) -> u64 { x *% 3 }
            """
        let engine = IncrementalQueryEngine()
        let c1 = Checker.check(try Parser.parse(v1))
        #expect(c1.isValid)
        let (_, stats1) = engine.evaluateModule(c1) { name, _ in "ir:\(name):v1" }
        #expect(stats1.cacheHits == 0)
        #expect(stats1.cacheMisses == 3)

        // Unchanged rebuild hits 100% cache!
        let (_, statsSame) = engine.evaluateModule(c1) { name, _ in "ir:\(name):again" }
        #expect(statsSame.cacheHits == 3)
        #expect(statsSame.cacheMisses == 0)

        // Editing `leaf` recomputes ONLY `leaf` and `caller`, keeping `unrelated` cached!
        let c2 = Checker.check(try Parser.parse(v2))
        #expect(c2.isValid)
        let (_, stats2) = engine.evaluateModule(c2) { name, _ in "ir:\(name):v2" }
        #expect(stats2.cacheHits == 1)
        #expect(stats2.recomputedDeclarations == ["caller", "leaf"])

        // Fuel-bounded hybrid specialization plan respects budget and falls back cleanly.
        let plan = IncrementalQueryEngine.planHybridSpecialization(
            genericCalls: [("hotA", 20), ("hotB", 30), ("coldHuge", 100)],
            fuelBudget: 60
        )
        #expect(plan.specializedCalls == ["hotA", "hotB"])
        #expect(plan.sharedWitnessFallbacks == ["coldHuge"])
        #expect(plan.fuelRemaining == 10)
    }

    @Test("TPDEArm64Backend emits executable ARM64 machine code directly without LLVM (W^X MAP_JIT)")
    func tpdeDirectArm64Execution() throws {
        let src = """
            safe mod probe.t260_tpde
            pub fun mix(_ a: u64, _ b: u64) -> u64 {
                let s: u64 = a +% b
                (s ^ a) +% 42
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid)
        guard case .function(let fn) = checked.module.declarations.first,
            let sig = checked.functionTypes[fn.name]
        else {
            Issue.record("expected function mix")
            return
        }
        let mc = try #require(TPDEArm64Backend.compileFunction(fn, sig: sig))
        #expect(mc.words.last == 0xD65F_03C0)  // ARM64 RET
        #expect(mc.bytes.count == mc.words.count * 4)

        #if canImport(Darwin) && arch(arm64)
            let pageSize = Int(getpagesize())
            let mem = mmap(nil, pageSize, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANON | MAP_JIT, -1, 0)
            guard mem != MAP_FAILED, let ptr = mem else {
                Issue.record("mmap MAP_JIT failed")
                return
            }
            defer { _ = munmap(ptr, pageSize) }
            pthread_jit_write_protect_np(0)
            let rawBytes = mc.bytes
            _ = rawBytes.withUnsafeBytes { srcBuf in
                memcpy(ptr, srcBuf.baseAddress, srcBuf.count)
            }
            pthread_jit_write_protect_np(1)
            sysICacheInvalidate(ptr, rawBytes.count)

            typealias MixFn = @convention(c) (UInt64, UInt64) -> UInt64
            let callable = unsafeBitCast(ptr, to: MixFn.self)
            // mix(10, 7) == ((10 + 7) ^ 10) + 42 == (17 ^ 10) + 42 == 27 + 42 == 69
            #expect(callable(10, 7) == 69)
            #expect(callable(100, 23) == (((100 &+ 23) ^ 100) &+ 42))
        #endif
    }
}
