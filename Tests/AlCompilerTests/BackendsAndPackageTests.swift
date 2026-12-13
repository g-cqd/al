internal import AlCheck
internal import AlEmitArm64
internal import AlEmitC
internal import AlEmitLLVM
internal import AlEmitObject
internal import AlEmitWasm
internal import AlEmitX86_64
internal import AlLink
internal import AlPackage
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("al 3-Lane Backends, Native Runner, Test Runner & Package Manager")
struct BackendsAndPackageTests {
    private static let sampleProgram = """
        proven mod aemi.e2e

        pub fun clamp(_ value: i32, from low: i32, to high: i32) -> i32
        spec {
            requires low <= high
            ensures  result >= low && result <= high
        } {
            value < low ? low : (value > high ? high : value)
        }

        pub fun midpoint(_ lo: usize, _ hi: usize) -> usize
        spec {
            requires lo <= hi
            ensures  result >= lo && result <= hi
        } {
            lo + ((hi - lo) >> 1)
        }

        pub fun find_byte(_ buf: Span<u8>, target needle: u8) -> usize
        spec { ensures true } {
            for i in 0..buf.count {
                if buf[i] == needle { return i }
            }
            buf.count
        }

        pub fun ct_eq(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool
        spec {
            effects  constant_time
            requires a.count == b.count
        } {
            var diff: secret u8 = 0
            for i in 0..a.count { diff |= a[i] ^ b[i] }
            diff == 0
        }
        """

    @Test("Inline al test runner executes examples/clamp.al tests natively after FormalSAT proof")
    func nativeAlTestRunner() throws {
        let src = try String(
            contentsOf: TestSupport.repoRoot.appendingPathComponent("examples/clamp.al"),
            encoding: .utf8
        )
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid)
        #expect(Verifier.verify(checked).allProven)
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 2)
        #expect(outcomes.allSatisfy { $0.passed })
    }

    @Test("Lane 3 C11 and Lane 1 WebAssembly binary execute identically")
    func c11AndWasmExecution() throws {
        let checked = Checker.check(try Parser.parse(Self.sampleProgram))
        #expect(checked.isValid)
        #expect(Verifier.verify(checked).allProven)

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-e2e-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let hPath = tmpDir.appendingPathComponent("e2e.h")
        let cPath = tmpDir.appendingPathComponent("driver.c")
        let binPath = tmpDir.appendingPathComponent("driver")
        try CEmitter.emit(checked).write(to: hPath, atomically: true, encoding: .utf8)
        try """
        #include <stdio.h>
        #include "e2e.h"
        int main(void) {
            const uint8_t s1[] = "hello\\nworld", s2[] = "hello\\nworld", s3[] = "hello\\nworlX";
            al_span_u8 a = { s1, 11 }, b = { s2, 11 }, c = { s3, 11 };
            printf("%d %zu %zu %d %d\\n", clamp(150, 0, 100), midpoint(3000000000u, 4000000000u), find_byte(a, '\\n'), ct_eq(a, b) ? 1 : 0, ct_eq(a, c) ? 1 : 0);
            return 0;
        }
        """
        .write(to: cPath, atomically: true, encoding: .utf8)

        #expect(
            try TestSupport.runProcess("/usr/bin/clang", ["-O2", "-std=c11", cPath.path, "-o", binPath.path]).status
                == 0
        )
        let nativeRun = try TestSupport.runProcess(binPath.path, [])
        #expect(nativeRun.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "100 3500000000 5 1 0")

        let wasmBytes = try WasmEmitter.emit(checked)
        #expect(Array(wasmBytes.prefix(8)) == [0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00])
        if let nodePath = ["/opt/homebrew/bin/node", "/usr/local/bin/node", "/usr/bin/node"]
            .first(where: {
                FileManager.default.isExecutableFile(atPath: $0)
            })
        {
            let wasmPath = tmpDir.appendingPathComponent("e2e.wasm")
            try Data(wasmBytes).write(to: wasmPath)
            let js = """
                const fs = require('fs');
                WebAssembly.instantiate(fs.readFileSync(\(String(reflecting: wasmPath.path)))).then(({ instance }) => {
                    const { memory, clamp, midpoint, find_byte, ct_eq } = instance.exports;
                    const mem = new Uint8Array(memory.buffer);
                    const enc = new TextEncoder();
                    mem.set(enc.encode("hello\\nworld"), 0);
                    mem.set(enc.encode("hello\\nworld"), 32);
                    mem.set(enc.encode("hello\\nworlX"), 64);
                    console.log(`${clamp(150, 0, 100)} ${midpoint(3000000000, 4000000000) >>> 0} ${find_byte(0, 11, 10)} ${ct_eq(0, 11, 32, 11)} ${ct_eq(0, 11, 64, 11)}`);
                });
                """
            let wasmRun = try TestSupport.runProcess(nodePath, ["-e", js])
            #expect(wasmRun.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "100 3500000000 5 1 0")
        }
    }

    #if arch(arm64) && os(macOS)
        @Test("Lane 1 Direct ARM64+NEON+CSDB, hot reload, Mach-O/ELF64 .o, Lane 2 LLVM IR & hello-project runner")
        func nativeSiliconLanesAndObjects() throws {
            let checked = Checker.check(try Parser.parse(Self.sampleProgram))
            let armMod = try Arm64Emitter.emit(checked)
            let jit = Arm64JitExecutor()

            let pClamp = try jit.load(try #require(armMod.function(named: "clamp")))
            let pMid = try jit.load(try #require(armMod.function(named: "midpoint")))
            let pFind = try jit.load(try #require(armMod.function(named: "find_byte")))
            let pCt = try jit.load(try #require(armMod.function(named: "ct_eq")))

            #expect(jit.callI32x3(pClamp, -50, 0, 100) == 0)
            #expect(jit.callI32x3(pClamp, 999, 0, 100) == 100)
            #expect(jit.callUsize2(pMid, 3_000_000_000, 4_000_000_000) == 3_500_000_000)
            let big = Array(repeating: UInt8(ascii: "a"), count: 73) + [UInt8(ascii: "!")] + Array("tail".utf8)
            #expect(jit.callFindByte(pFind, bytes: big, needle: UInt8(ascii: "!")) == 73)
            let secret = Array("0123456789abcdef0123456789abcdef_secret!".utf8)
            var flipped = secret
            flipped[flipped.count - 1] ^= 1
            #expect(jit.callCtEq(pCt, lhs: secret, rhs: secret) == true)
            #expect(jit.callCtEq(pCt, lhs: secret, rhs: flipped) == false)

            // Live 2-generation ARM64 hot-reload seam swap
            let v1 = try #require(
                try Arm64Emitter.emit(
                    Checker.check(
                        try Parser.parse("mod h\npub fun c(_ a: i32, _ b: i32, _ c: i32) -> i32 { a + b + c }")
                    )
                )
                .function(named: "c")
            )
            let v2 = try #require(
                try Arm64Emitter.emit(
                    Checker.check(
                        try Parser.parse("mod h\npub fun c(_ a: i32, _ b: i32, _ c: i32) -> i32 { (a * b) + c }")
                    )
                )
                .function(named: "c")
            )
            let seam = Arm64SeamSlot()
            try seam.swap(to: v1)
            #expect(seam.callI32x3(3, 4, 5) == 12)
            try seam.swap(to: v2)
            #expect(seam.callI32x3(3, 4, 5) == 17)

            // Mach-O .a archive + Lane 2 LLVM IR + ELF64 x86-64 AVX2 objdump verification
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-lanes-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            let archivePath = tmpDir.appendingPathComponent("libal.a").path
            let llPath = tmpDir.appendingPathComponent("kernels.ll").path
            let elfPath = tmpDir.appendingPathComponent("x64.o").path
            try LinkerDriver.buildStaticLibrary(armMod, outputArchivePath: archivePath)
            try LLVMEmitter.emit(checked).write(toFile: llPath, atomically: true, encoding: .utf8)
            try Data(Elf64ObjectEmitter.emit(try X64Emitter.emit(checked))).write(to: URL(fileURLWithPath: elfPath))

            let disasm = try TestSupport.runProcess("/usr/bin/objdump", ["-d", "--x86-asm-syntax=intel", elfPath])
            #expect(disasm.status == 0)
            #expect(disasm.stdout.contains("vpbroadcastb") && disasm.stdout.contains("lfence"))

            // Direct `hello-project` execution on Apple Silicon
            let helloSrc = try String(
                contentsOf: TestSupport.repoRoot.appendingPathComponent("examples/hello-project/src/lib.al"),
                encoding: .utf8
            )
            let helloChecked = Checker.check(try Parser.parse(helloSrc))
            #expect(try Arm64ModuleRunner.runMain(try Arm64Emitter.emit(helloChecked)) == 0)
        }
    #endif
}
