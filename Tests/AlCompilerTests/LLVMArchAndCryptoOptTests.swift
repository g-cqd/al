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
                s.store(&ct, at: 0)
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
                s.store(&pt, at: 0)
            }
            pub fun main() -> i32 spec { effects no_alloc, no_recursion } {
                let pt: Span<u8> = [0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff]
                var ct = Span<u8>(capacity: 16)
                var rt = Span<u8>(capacity: 16)
                aesEnc(pt, &ct)
                if ct[0] != 0x69 || ct[1] != 0xc4 || ct[14] != 0xc5 || ct[15] != 0x5a { return 1 }
                aesDec(ct, &rt)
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
                innerKernel(a, &dst, n)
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
                    ChaCha20.xorStream(key, counter: 1, nonce, inp, len: n, &o1)
                    ChaCha20.xorStreamSimd(key, counter: 1, nonce, inp, len: n, &o2)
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
