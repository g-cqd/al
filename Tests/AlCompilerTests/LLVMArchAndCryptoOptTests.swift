internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("Cross-Arch LLVM IR & Hardware Crypto Optimizations (Increment #5)")
struct LLVMArchAndCryptoOptTests {
    @Test("ARMv8.2-A AES (aese/aesmc/aesd/aesimc) + portable GF(2^8) CT fallback pass FIPS 197 & Checker")
    func aesHardwareAndPortableFips197() throws {
        // 1. Checker rejects wrong vector type and wrong arity on AES intrinsics
        let badAes = """
            mod probe.bad_aes
            pub fun f() -> u32 {
                let w: Simd4<u32> = Simd4<u32>.splat(1)
                let _a = w.aese(w)
                let b: Simd16<u8> = Simd16<u8>.splat(1)
                let _b = b.aese(42)
                let _c = b.aesmc(b)
                0
            }
            """
        let badChecked = Checker.check(try Parser.parse(badAes))
        #expect(!badChecked.isValid)
        #expect(badChecked.diagnostics.count >= 3)

        // 2. Official NIST FIPS 197 Appendix C.1 AES-128 encrypt & decrypt
        let aesSrc = """
            proven mod probe.aes128
            pub fun aesEnc(_ pt: Span<u8>, ct: inout Span<u8>)
            spec { effects constant_time, no_alloc, no_recursion
                requires pt.count >= 16 && ct.count >= 16 } {
                let k0: Simd16<u8> = Simd16<u8>.make(0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f)
                let k1: Simd16<u8> = Simd16<u8>.make(0xd6, 0xaa, 0x74, 0xfd, 0xd2, 0xaf, 0x72, 0xfa, 0xda, 0xa6, 0x78, 0xf1, 0xd6, 0xab, 0x76, 0xfe)
                let k2: Simd16<u8> = Simd16<u8>.make(0xb6, 0x92, 0xcf, 0x0b, 0x64, 0x3d, 0xbd, 0xf1, 0xbe, 0x9b, 0xc5, 0x00, 0x68, 0x30, 0xb3, 0xfe)
                let k3: Simd16<u8> = Simd16<u8>.make(0xb6, 0xff, 0x74, 0x4e, 0xd2, 0xc2, 0xc9, 0xbf, 0x6c, 0x59, 0x0c, 0xbf, 0x04, 0x69, 0xbf, 0x41)
                let k4: Simd16<u8> = Simd16<u8>.make(0x47, 0xf7, 0xf7, 0xbc, 0x95, 0x35, 0x3e, 0x03, 0xf9, 0x6c, 0x32, 0xbc, 0xfd, 0x05, 0x8d, 0xfd)
                let k5: Simd16<u8> = Simd16<u8>.make(0x3c, 0xaa, 0xa3, 0xe8, 0xa9, 0x9f, 0x9d, 0xeb, 0x50, 0xf3, 0xaf, 0x57, 0xad, 0xf6, 0x22, 0xaa)
                let k6: Simd16<u8> = Simd16<u8>.make(0x5e, 0x39, 0x0f, 0x7d, 0xf7, 0xa6, 0x92, 0x96, 0xa7, 0x55, 0x3d, 0xc1, 0x0a, 0xa3, 0x1f, 0x6b)
                let k7: Simd16<u8> = Simd16<u8>.make(0x14, 0xf9, 0x70, 0x1a, 0xe3, 0x5f, 0xe2, 0x8c, 0x44, 0x0a, 0xdf, 0x4d, 0x4e, 0xa9, 0xc0, 0x26)
                let k8: Simd16<u8> = Simd16<u8>.make(0x47, 0x43, 0x87, 0x35, 0xa4, 0x1c, 0x65, 0xb9, 0xe0, 0x16, 0xba, 0xf4, 0xae, 0xbf, 0x7a, 0xd2)
                let k9: Simd16<u8> = Simd16<u8>.make(0x54, 0x99, 0x32, 0xd1, 0xf0, 0x85, 0x57, 0x68, 0x10, 0x93, 0xed, 0x9c, 0xbe, 0x2c, 0x97, 0x4e)
                let k10: Simd16<u8> = Simd16<u8>.make(0x13, 0x11, 0x1d, 0x7f, 0xe3, 0x94, 0x4a, 0x17, 0xf3, 0x07, 0xa7, 0x8b, 0x4d, 0x2b, 0x30, 0xc5)
                var s: Simd16<u8> = Simd16<u8>.load(pt, at: 0)
                s = s.aese(k0).aesmc().aese(k1).aesmc().aese(k2).aesmc().aese(k3).aesmc().aese(k4).aesmc()
                s = s.aese(k5).aesmc().aese(k6).aesmc().aese(k7).aesmc().aese(k8).aesmc().aese(k9).xor(k10)
                s.store(inout ct, at: 0)
            }
            pub fun aesDec(_ ct: Span<u8>, pt: inout Span<u8>)
            spec { effects constant_time, no_alloc, no_recursion
                requires ct.count >= 16 && pt.count >= 16 } {
                let k0: Simd16<u8> = Simd16<u8>.make(0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f)
                let k1: Simd16<u8> = Simd16<u8>.make(0xd6, 0xaa, 0x74, 0xfd, 0xd2, 0xaf, 0x72, 0xfa, 0xda, 0xa6, 0x78, 0xf1, 0xd6, 0xab, 0x76, 0xfe).aesimc()
                let k2: Simd16<u8> = Simd16<u8>.make(0xb6, 0x92, 0xcf, 0x0b, 0x64, 0x3d, 0xbd, 0xf1, 0xbe, 0x9b, 0xc5, 0x00, 0x68, 0x30, 0xb3, 0xfe).aesimc()
                let k3: Simd16<u8> = Simd16<u8>.make(0xb6, 0xff, 0x74, 0x4e, 0xd2, 0xc2, 0xc9, 0xbf, 0x6c, 0x59, 0x0c, 0xbf, 0x04, 0x69, 0xbf, 0x41).aesimc()
                let k4: Simd16<u8> = Simd16<u8>.make(0x47, 0xf7, 0xf7, 0xbc, 0x95, 0x35, 0x3e, 0x03, 0xf9, 0x6c, 0x32, 0xbc, 0xfd, 0x05, 0x8d, 0xfd).aesimc()
                let k5: Simd16<u8> = Simd16<u8>.make(0x3c, 0xaa, 0xa3, 0xe8, 0xa9, 0x9f, 0x9d, 0xeb, 0x50, 0xf3, 0xaf, 0x57, 0xad, 0xf6, 0x22, 0xaa).aesimc()
                let k6: Simd16<u8> = Simd16<u8>.make(0x5e, 0x39, 0x0f, 0x7d, 0xf7, 0xa6, 0x92, 0x96, 0xa7, 0x55, 0x3d, 0xc1, 0x0a, 0xa3, 0x1f, 0x6b).aesimc()
                let k7: Simd16<u8> = Simd16<u8>.make(0x14, 0xf9, 0x70, 0x1a, 0xe3, 0x5f, 0xe2, 0x8c, 0x44, 0x0a, 0xdf, 0x4d, 0x4e, 0xa9, 0xc0, 0x26).aesimc()
                let k8: Simd16<u8> = Simd16<u8>.make(0x47, 0x43, 0x87, 0x35, 0xa4, 0x1c, 0x65, 0xb9, 0xe0, 0x16, 0xba, 0xf4, 0xae, 0xbf, 0x7a, 0xd2).aesimc()
                let k9: Simd16<u8> = Simd16<u8>.make(0x54, 0x99, 0x32, 0xd1, 0xf0, 0x85, 0x57, 0x68, 0x10, 0x93, 0xed, 0x9c, 0xbe, 0x2c, 0x97, 0x4e).aesimc()
                let k10: Simd16<u8> = Simd16<u8>.make(0x13, 0x11, 0x1d, 0x7f, 0xe3, 0x94, 0x4a, 0x17, 0xf3, 0x07, 0xa7, 0x8b, 0x4d, 0x2b, 0x30, 0xc5)
                var s: Simd16<u8> = Simd16<u8>.load(ct, at: 0)
                s = s.aesd(k10).aesimc().aesd(k9).aesimc().aesd(k8).aesimc().aesd(k7).aesimc().aesd(k6).aesimc()
                s = s.aesd(k5).aesimc().aesd(k4).aesimc().aesd(k3).aesimc().aesd(k2).aesimc().aesd(k1).xor(k0)
                s.store(inout pt, at: 0)
            }
            pub fun main() -> i32 spec { effects no_alloc, no_recursion } {
                let pt: Span<u8> = [0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff]
                var ct = Span<u8>(capacity: 16)
                var rt = Span<u8>(capacity: 16)
                aesEnc(pt, inout ct)
                if ct[0] != 0x69 || ct[1] != 0xc4 || ct[14] != 0xc5 || ct[15] != 0x5a { return 1 }
                aesDec(ct, inout rt)
                for i in 0..16 { if rt[i] != pt[i] { return 2 } }
                0
            }
            """
        let checked = Checker.check(try Parser.parse(aesSrc))
        #expect(checked.isValid)
        #expect(Verifier.verify(checked).allProven)

        let armIR = LLVMEmitter.emit(checked, platform: .darwinArm64)
        #expect(armIR.contains("@llvm.aarch64.crypto.aese("))
        #expect(armIR.contains("@llvm.aarch64.crypto.aesmc("))
        #expect(armIR.contains("@llvm.aarch64.crypto.aesd("))
        #expect(armIR.contains("@llvm.aarch64.crypto.aesimc("))
        #expect(ConstantTimeIRAuditor.audit(checked: checked, platform: .darwinArm64).isEmpty)

        let linuxIR = LLVMEmitter.emit(checked, platform: .linuxX86_64)
        #expect(linuxIR.contains("define dso_local void @aesEnc("))
        #expect(linuxIR.contains("define internal <16 x i8> @__al_aese("))
        #expect(linuxIR.contains("define internal <16 x i8> @__al_aesmc("))
        #expect(linuxIR.contains("define internal <16 x i8> @__al_aesd("))
        #expect(linuxIR.contains("define internal <16 x i8> @__al_aesimc("))
        #expect(ConstantTimeIRAuditor.audit(checked: checked, platform: .linuxX86_64).isEmpty)

        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("Per-function purity fixpoint, draft trap soundness, Linux dso_local & private proven @llvm.assume")
    func purityFixpointDsoLocalAndVerifiedAssume() throws {
        // 1. Proven module WITH a `native fun` still grants pure helpers `willreturn memory(none)` /
        //    `memory(argmem: read)` / `memory(argmem: readwrite)`, and emits `@llvm.assume` ONLY on `private` fns!
        let provenSrc = """
            proven mod probe.purity_and_assume
            native fun ext_log(_ x: i64) -> i64

            private fun innerKernel(_ a: Span<u32>, dst: inout Span<u32>, _ n: usize) -> u32
            spec {
                effects no_alloc, no_recursion
                requires n >= 16 && a.count >= n && dst.count >= n && (n & 3) == 0
            } {
                var acc: u32 = 0
                for i in 0..n {
                    let v: u32 = a[i] +% 1
                    dst[i] = v
                    acc = acc +% v
                }
                acc
            }

            pub fun pureMath(_ x: u64, _ y: u64) -> u64
            spec { effects no_alloc, no_recursion } { x +% y }

            pub fun pureRead(_ a: Span<u32>) -> u32
            spec { effects no_alloc, no_recursion
                requires a.count >= 1 } { a[0] }

            pub fun runKernel(_ a: Span<u32>, dst: inout Span<u32>, _ n: usize) -> u32
            spec {
                effects no_alloc, no_recursion
                requires n >= 16 && a.count >= n && dst.count >= n && (n & 3) == 0
            } {
                innerKernel(a, inout dst, n)
            }

            pub fun callsNative(_ x: i64) -> i64
            spec { effects no_alloc, no_recursion } { ext_log(x) }
            """
        let pChecked = Checker.check(try Parser.parse(provenSrc))
        #expect(pChecked.isValid)
        #expect(Verifier.verify(pChecked).allProven)
        let armIR = LLVMEmitter.emit(pChecked, platform: .darwinArm64)
        let linuxIR = LLVMEmitter.emit(pChecked, platform: .linuxX86_64)

        // Pure helpers keep `willreturn` + precise `memory(...)` even though `ext_log` exists in the module!
        #expect(armIR.contains("@pureMath(") && armIR.contains("willreturn memory(none)"))
        #expect(armIR.contains("@pureRead(") && armIR.contains("willreturn memory(argmem: read)"))
        #expect(armIR.contains("@innerKernel(") && armIR.contains("willreturn memory(argmem: readwrite)"))
        // Impure caller of `native fun` does NOT get `willreturn` or `memory(...)`!
        let nativeLine = try #require(armIR.split(separator: "\n").first { $0.contains("@callsNative(") })
        #expect(!nativeLine.contains("willreturn") && !nativeLine.contains("memory("))
        // `@llvm.assume` emits ONLY on `private` `innerKernel`, NEVER on `pub` `runKernel`!
        #expect(armIR.contains("declare void @llvm.assume(i1 noundef)"))
        let innerBody =
            try #require(armIR.components(separatedBy: "@innerKernel(").dropFirst().first)
            .components(separatedBy: "\n}\n").first ?? ""
        let pubBody =
            try #require(armIR.components(separatedBy: "@runKernel(").dropFirst().first)
            .components(separatedBy: "\n}\n").first ?? ""
        #expect(innerBody.contains("call void @llvm.assume(i1 "))
        #expect(!pubBody.contains("call void @llvm.assume("))
        // Linux ELF emits `dso_local` on public definitions (zero @PLT indirection!)
        #expect(linuxIR.contains("define dso_local noundef i64 @pureMath("))

        // 2. Soundness: unverified `draft` functions with `@llvm.trap()` MUST NOT emit `willreturn` or `@llvm.assume`!
        let draftSrc = """
            draft mod probe.draft_trap
            private fun mayTrap(_ a: u32, _ b: u32) -> u32
            spec { requires a >= 1 } { a + b }
            """
        let dChecked = Checker.check(try Parser.parse(draftSrc))
        #expect(dChecked.isValid)
        let dIR = LLVMEmitter.emit(dChecked, platform: .darwinArm64)
        #expect(dIR.contains("@llvm.trap()"))
        #expect(!dIR.contains("willreturn"))
        #expect(!dIR.contains("@llvm.assume("))
    }

    @Test("4-block interleaved ChaCha20.xorStreamSimd matches ChaCha20.xorStream across edge lengths")
    func chacha20Simd4xBitExact() throws {
        let ccURL = TestSupport.repoRoot.appendingPathComponent("std/crypto/chacha20.al")
        let runSrc = """
            mod probe.chacha4x
            use al.std.crypto.chacha20
            pub fun main() -> i32 {
                var key = Span<u8>(capacity: 32)
                for i in 0..32 { key[i] = ((i * 7) +% 3) as u8 }
                var nonce = Span<u8>(capacity: 12)
                for i in 0..12 { nonce[i] = ((i * 13) +% 5) as u8 }
                var inp = Span<u8>(capacity: 600)
                for i in 0..600 { inp[i] = ((i * 29) +% 11) as u8 }
                var o1 = Span<u8>(capacity: 600)
                var o2 = Span<u8>(capacity: 600)
                let lens: Span<usize> = [0, 1, 63, 64, 65, 255, 256, 257, 320, 513]
                for li in 0..10 {
                    let n: usize = lens[li]
                    ChaCha20.xorStream(key, counter: 1, nonce, inp, len: n, inout o1)
                    ChaCha20.xorStreamSimd(key, counter: 1, nonce, inp, len: n, inout o2)
                    for j in 0..n { if o1[j] != o2[j] { return (li + 1) as i32 } }
                }
                0
            }
            """
        let mod = ModuleLoader.resolve(try Parser.parse(runSrc), filePath: ccURL.path)
        let checked = Checker.check(mod)
        #expect(checked.isValid)
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }
}

@Suite("In-Process LTO & RT-6 Soundness Hardening (Increment #6)")
struct LLVMLtoAndRT6Tests {
    @Test(
        "InProcessLLVM in-process LTO (LLVMLinkModules2 + internalization) inlines cross-module helpers & strips dead symbols"
    )
    func inProcessLtoLinksInternalizesAndInlinesCrossModule() throws {
        guard InProcessLLVM.isAvailable else { return }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("al-lto-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let helperIR = """
            define hidden i32 @al_cross_mod_mul_add(i32 noundef %a, i32 noundef %b) nounwind willreturn memory(none) {
              %p = mul i32 %a, %b
              %r = add i32 %p, 7
              ret i32 %r
            }
            define i32 @al_unused_dead_fn(i32 %x) nounwind {
              %r = add i32 %x, 999
              ret i32 %r
            }
            """
        let mainIR = """
            declare i32 @al_cross_mod_mul_add(i32 noundef, i32 noundef)
            define i32 @main() nounwind {
              %v = call i32 @al_cross_mod_mul_add(i32 6, i32 7)
              ret i32 %v
            }
            """

        // 1. Direct in-process IR LTO link + internalization + -O3
        let ltoObj = tmp.appendingPathComponent("lto_ir.o").path
        try InProcessLLVM.linkAndCompileModules(
            llvmIRModules: [mainIR, helperIR],
            outputPath: ltoObj,
            exportedSymbols: ["main"],
            optimization: "-O3"
        )
        let disasm = try TestSupport.runProcess("/usr/bin/objdump", ["-d", ltoObj])
        #expect(disasm.status == 0)
        // Cross-module helper was internalized, inlined & folded (`6 * 7 + 7 == 49`), and dead fn stripped!
        #expect(!disasm.stdout.contains("al_cross_mod_mul_add"))
        #expect(!disasm.stdout.contains("al_unused_dead_fn"))

        // 2. Bitcode `.bc` LTO link (`LLVMParseBitcodeInContext2` + `LLVMLinkModules2`) + native execution
        let bc1 = tmp.appendingPathComponent("m1.bc").path
        let bc2 = tmp.appendingPathComponent("m2.bc").path
        let bcObj = tmp.appendingPathComponent("lto_bc.o").path
        try InProcessLLVM.compile(llvmIR: mainIR, outputPath: bc1, optimization: "-O0", emitKind: .bitcode)
        try InProcessLLVM.compile(llvmIR: helperIR, outputPath: bc2, optimization: "-O0", emitKind: .bitcode)
        try InProcessLLVM.linkBitcodeFilesAndCompile(
            bitcodePaths: [bc1, bc2],
            outputPath: bcObj,
            exportedSymbols: ["main"],
            optimization: "-O3"
        )
        let bcDisasm = try TestSupport.runProcess("/usr/bin/objdump", ["-d", bcObj])
        #expect(bcDisasm.status == 0)
        #expect(!bcDisasm.stdout.contains("al_cross_mod_mul_add"))
        #expect(!bcDisasm.stdout.contains("al_unused_dead_fn"))
        #if os(macOS)
            let exe = tmp.appendingPathComponent("lto_exe").path
            try LinkerDriver.linkObjectsDirect(objectPaths: [bcObj], outputPath: exe)
            let run = try TestSupport.runProcess(exe, [])
            #expect(run.status == 49)
        #endif
    }

    @Test(
        "RT-6 soundness fixes: signed @llvm.assume (no ult UB), Simd.store mut enforcement & test-block assume suppression"
    )
    func rt6SoundnessFixes() throws {
        // 1. CRITICAL-1: negative i32/i64 satisfying `requires x < 10` / `requires 10 > x` MUST emit signed `slt`/`sgt`
        //    and return 84 under BOTH -O0 and -O3 (never UB / SIGTRAP)!
        let signedAssumeSrc = """
            proven mod probe.rt6_signed_assume
            private fun checkNeg32(_ x: i32) -> i32
            spec { effects no_alloc, no_recursion
                requires x < 10 } { x < 0 ? 42 : 1 }
            private fun checkNeg64(_ x: i64) -> i32
            spec { effects no_alloc, no_recursion
                requires 10 > x } { x < 0 ? 42 : 1 }
            pub fun entry(_ raw: i32) -> i32
            spec { effects no_alloc, no_recursion
                requires raw >= -100 && raw <= 0 } {
                checkNeg32(raw) +% checkNeg64(raw as i64)
            }
            pub fun main() -> i32 spec { effects no_alloc, no_recursion } { entry(-5) }
            """
        let saChecked = Checker.check(try Parser.parse(signedAssumeSrc))
        #expect(saChecked.isValid)
        #expect(Verifier.verify(saChecked).allProven)
        let saIR = LLVMEmitter.emit(saChecked, platform: .darwinArm64)
        #expect(saIR.contains("icmp slt i32 %x, 10"))
        #expect(saIR.contains("icmp sgt i64 10, %x"))
        #expect(!saIR.contains("icmp ult "))
        #expect(!saIR.contains("icmp ugt "))
        #expect(try LLVMOrcSession.runMain(checked: saChecked) == 84)
        #if os(macOS)
            if InProcessLLVM.isAvailable {
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("al-rt6-\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: tmp) }
                let obj = tmp.appendingPathComponent("sa.o").path
                let exe = tmp.appendingPathComponent("sa").path
                try InProcessLLVM.compile(llvmIR: saIR, outputPath: obj, optimization: "-O3")
                try LinkerDriver.linkObjectsDirect(objectPaths: [obj], outputPath: exe)
                let run = try TestSupport.runProcess(exe, [])
                #expect(run.status == 84)
            }
        #endif

        // 2. CRITICAL-2: Simd*.store on non-`mut` immutable Span MUST be rejected by Checker, AND
        //    even on raw IR emission `isPureSimdMethodChain` must NOT stamp `.store` as `memory(argmem: read)`!
        let smuggleSrc = """
            proven mod probe.rt6_smuggle_store
            pub fun smuggleWrite(_ out: Span<u8>) -> u64
            spec { effects no_alloc, no_recursion
                requires out.count == 16 } {
                Simd16<u8>.splat(77).store(out, at: 0)
                0
            }
            """
        let smuggleChecked = Checker.check(try Parser.parse(smuggleSrc))
        #expect(!smuggleChecked.isValid)
        #expect(smuggleChecked.diagnostics.contains { $0.message.contains("Simd.store()") })

        // 3. HIGH-3: unverified `test` block calling `private fun` with `requires` MUST NOT emit `@llvm.assume` UB,
        //    and `__al_test_*` wrappers MUST NOT be stamped `willreturn memory(none)`!
        let testAssumeSrc = """
            proven mod probe.rt6_test_assume
            private fun mustBePos(_ x: u64) -> u64
            spec { effects no_alloc, no_recursion
                requires x > 0 } { x == 0 ? 42 : 1 }
            pub fun okCaller() -> u64 spec { effects no_alloc, no_recursion } { mustBePos(5) }
            test "bypass_private_assume" {
                let r: u64 = mustBePos(0)
                r == 42
            }
            """
        let taChecked = Checker.check(try Parser.parse(testAssumeSrc))
        #expect(taChecked.isValid)
        let taIR = LLVMEmitter.emit(taChecked, platform: .darwinArm64)
        #expect(!taIR.contains("@llvm.assume("))
        let testFnLine = try #require(taIR.split(separator: "\n").first { $0.contains("@__al_test_0(") })
        #expect(!testFnLine.contains("willreturn") && !testFnLine.contains("memory("))
        let outcomes = try AlTestRunner.runTests(taChecked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("RT-7 soundness fixes: immutable Span alias/ternary/struct write rejection & suiteDecl assume suppression")
    func rt7SoundnessFixes() throws {
        // 1. CRITICAL-1a: `var alias: Span<u8> = out` scalar write + SIMD store + mut-borrow laundering rejected!
        let aliasScalar = """
            proven mod probe.rt7_alias_scalar
            pub fun smuggleScalar(_ out: Span<u8>) -> u64
            spec { effects no_alloc, no_recursion
                requires out.count == 16 } {
                var alias: Span<u8> = out
                if alias.count >= 16 { alias[0] = 77 }
                0
            }
            """
        #expect(!Checker.check(try Parser.parse(aliasScalar)).isValid)

        let aliasSimd = """
            proven mod probe.rt7_alias_simd
            pub fun smuggleSimd(_ out: Span<u8>) -> u64
            spec { effects no_alloc, no_recursion
                requires out.count == 16 } {
                var alias: Span<u8> = out
                if alias.count >= 16 { Simd16<u8>.splat(77).store(inout alias, at: 0) }
                0
            }
            """
        #expect(!Checker.check(try Parser.parse(aliasSimd)).isValid)

        // 2. CRITICAL-1b: non-lvalue ternary `inout (c ? out : out)` rejected!
        let ternaryMut = """
            proven mod probe.rt7_ternary_mut
            pub fun smuggleTernary(_ out: Span<u8>, _ c: bool) -> u64
            spec { effects no_alloc, no_recursion
                requires out.count == 16 } {
                Simd16<u8>.splat(77).store(inout (c ? out : out), at: 0)
                0
            }
            """
        #expect(!Checker.check(try Parser.parse(ternaryMut)).isValid)

        // 3. CRITICAL-1c: struct-field laundering `var b = Box(s: out); b.s[0] = 77` rejected,
        //    while read-only cursor advancing `var cur: Span<u8> = out; cur = cur[1..]` stays VALID!
        let structLaunder = """
            proven mod probe.rt7_struct_launder
            local struct Box { pub var s: Span<u8> }
            pub fun smuggleStruct(_ out: Span<u8>) -> u64
            spec { effects no_alloc, no_recursion
                requires out.count == 16 } {
                var b = Box(s: out)
                if b.s.count >= 16 { b.s[0] = 77 }
                0
            }
            """
        #expect(!Checker.check(try Parser.parse(structLaunder)).isValid)

        let readOnlyCursor = """
            proven mod probe.rt7_ro_cursor
            pub fun sumBytes(_ inp: Span<u8>) -> u64
            spec { effects no_alloc, no_recursion
                requires inp.count >= 2 } {
                var cur: Span<u8> = inp
                let a: u64 = cur[0] as u64
                cur = cur[1..cur.count]
                a +% (cur[0] as u64)
            }
            """
        #expect(Checker.check(try Parser.parse(readOnlyCursor)).isValid)

        // 4. HIGH-2: `suite "s" { test "t" { ... } }` MUST suppress `@llvm.assume` on `private fun`!
        let suiteSrc = """
            proven mod probe.rt7_suite_assume
            private fun mustBePos(_ x: u64) -> u64
            spec { effects no_alloc, no_recursion
                requires x > 0 } { x == 0 ? 42 : 1 }
            pub fun okCaller() -> u64 spec { effects no_alloc, no_recursion } { mustBePos(5) }
            suite "s" {
                test "t" { let r: u64 = mustBePos(0)
                    r == 42 }
            }
            """
        let suChecked = Checker.check(try Parser.parse(suiteSrc))
        #expect(suChecked.isValid)
        let suIR = LLVMEmitter.emit(suChecked, platform: .darwinArm64)
        #expect(!suIR.contains("@llvm.assume("))
        let suOutcomes = try AlTestRunner.runTests(suChecked)
        #expect(suOutcomes.count == 1 && suOutcomes[0].passed)
    }

    @Test(
        "RT-8 soundness fixes: loop back-edge readOnlySpans fixpoint, field reassignment & mut-param escape rejection"
    )
    func rt8SoundnessFixes() throws {
        // 1. CRITICAL-1a: single-hop loop back-edge `alias[0] = 77; alias = out` rejected!
        let loopBackedge = """
            proven mod probe.rt8_loop
            pub fun smuggleLoopBackedge(_ out: Span<u8>) -> u64
            spec { effects no_alloc, no_recursion
                requires out.count == 16 } {
                var alias: Span<u8> = Span<u8>(stack: 16)
                for i in 0..2 {
                    if alias.count >= 16 { alias[0] = 77 }
                    alias = out
                }
                0
            }
            """
        #expect(!Checker.check(try Parser.parse(loopBackedge)).isValid)

        // 2. CRITICAL-1b: multi-hop chained back-edge `a[0] = 77; a = b; b = out` rejected!
        let chainedBackedge = """
            proven mod probe.rt8_chain_loop
            pub fun smuggleChain(_ out: Span<u8>) -> u64
            spec { effects no_alloc, no_recursion
                requires out.count == 16 } {
                var a: Span<u8> = Span<u8>(stack: 16)
                var b: Span<u8> = Span<u8>(stack: 16)
                for i in 0..3 {
                    if a.count >= 16 { a[0] = 77 }
                    a = b
                    b = out
                }
                0
            }
            """
        #expect(!Checker.check(try Parser.parse(chainedBackedge)).isValid)

        // 3. HIGH-2: struct field reassignment `b.s = out; b.s[0] = 77` rejected!
        let fieldReassign = """
            mod probe.rt8_fld
            pub local struct Box { pub var s: Span<u8> }
            pub fun smuggleField(_ out: Span<u8>) -> u64 {
                var fresh: Span<u8> = Span<u8>(stack: 16)
                var b: Box = Box(s: fresh)
                b.s = out
                if b.s.count >= 16 { b.s[0] = 77 }
                0
            }
            """
        #expect(!Checker.check(try Parser.parse(fieldReassign)).isValid)

        // 4. Cross-function `mut self` field smuggling rejected!
        let crossFnSmuggle = """
            mod probe.rt8_mut_param
            pub struct Holder {
                pub var s: Span<u8>
                pub mutating fun stash(_ out: Span<u8>) { self.s = out }
            }
            """
        #expect(!Checker.check(try Parser.parse(crossFnSmuggle)).isValid)
    }

    @Test("RT-9 soundness fixes: mut self receiver readOnlySpans check & transitive trapping-callee impurity")
    func rt9SoundnessFixes() throws {
        // 1. CRITICAL-1: calling `mut self` method `b.writeZero()` on `var b = Box(s: out)` (direct or chained) rejected!
        let mutSelfSmuggle = """
            mod probe.rt9_ms
            pub local struct Box {
                pub var s: Span<u8>
                pub mutating fun writeZero() {
                    if self.s.count >= 16 { self.s[0] = 77 }
                }
            }
            pub fun smuggleMutSelf(_ out: Span<u8>) -> u64
            spec { effects no_alloc, no_recursion } {
                var b: Box = Box(s: out)
                b.writeZero()
                0
            }
            """
        #expect(!Checker.check(try Parser.parse(mutSelfSmuggle)).isValid)

        // 2. CRITICAL-2: caller of a runtime-checked (trapping) callee MUST NOT receive `willreturn` or `memory(...)`!
        let trappingCalleeSrc = """
            safe mod probe.rt9_trap_callee
            pub local struct Box {
                pub var s: Span<u8>
                pub mutating fun writeZero() {
                    if self.s.count >= 16 { self.s[0] = 77 }
                }
            }
            pub fun callerOfTrappingCallee(out: inout Span<u8>) -> u64
            spec { effects no_alloc, no_recursion } {
                var b: Box = Box(s: out)
                b.writeZero()
                0
            }
            """
        let tcChecked = Checker.check(try Parser.parse(trappingCalleeSrc))
        #expect(tcChecked.isValid)
        let tcIR = LLVMEmitter.emit(tcChecked, platform: .darwinArm64)
        let callerLine = try #require(tcIR.split(separator: "\n").first { $0.contains("@callerOfTrappingCallee(") })
        #expect(!callerLine.contains("willreturn") && !callerLine.contains("memory("))
    }
}
