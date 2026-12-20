import AlCheck
import AlEmitC
import AlEmitLLVM
import AlLink
import AlParse
import AlProcess
import AlVerify
import Foundation
import Testing

@Suite("t214 + t215: AlEmitC 5 C11 Fixes, Safe-Mode RawBuf Gate & HTTP/1.1 + HPACK + ConnectionSlab Hardening")
struct C11AndHttpHardeningTests {
    @Test(
        "t214 (H-4): AlEmitC compiles cleanly with clang -std=c11 -Wall -Wextra -Werror and passes all 5 runtime checks"
    )
    func testAlEmitCFiveFixesEndToEnd() throws {
        let src = """
            mod probe.t214_c11
            pub fun ctReturn64(_ a: secret u64, _ b: secret u64) -> secret u64
            spec { effects constant_time, no_alloc, no_recursion } {
                a ^ b
            }
            pub fun satAddU8(_ a: u8, _ b: u8) -> u8 { a +| b }
            pub fun satAddU64(_ a: u64, _ b: u64) -> u64 { a +| b }
            pub fun satMulU32(_ a: u32, _ b: u32) -> u32 { a *| b }
            pub fun wrapSubI32(_ a: i32, _ b: i32) -> i32 { a -% b }
            pub fun rawSpanLen() -> usize {
                let s: Span<u8> = #"hello"#
                s.count
            }
            pub fun inclusiveMaxIter() -> u64 {
                var hits: u64 = 0
                for _i in 0xFFFF_FFFF_FFFF_FFFE..=0xFFFF_FFFF_FFFF_FFFF {
                    hits = hits +% 1
                }
                hits
            }
            pub fun sumOddInclusive() -> u64 {
                var acc: u64 = 0
                for i in 0..=4 {
                    if (i & 1) == 0 { continue }
                    acc = acc +% (i as u64)
                }
                acc
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let cHeader = CEmitter.emit(checked)
        #expect(cHeader.contains("al_ct_barrier_u64"))
        #expect(cHeader.contains("al_u8_add_sat"))
        #expect(cHeader.contains("al_u64_add_sat"))
        #expect(cHeader.contains("al_u32_mul_sat"))
        #expect(!cHeader.contains("#\"hello\"#"))

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-t214-c11-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let hdrURL = tmp.appendingPathComponent("mod.h")
        let drvURL = tmp.appendingPathComponent("driver.c")
        let binURL = tmp.appendingPathComponent("driver")
        try cHeader.write(to: hdrURL, atomically: true, encoding: .utf8)
        let driver = """
            #include "mod.h"
            int main(void) {
                if (ctReturn64(0x1122334455667788ULL, 0x00000000000000FFULL) != 0x1122334455667777ULL) return 1;
                if (satAddU8(200, 100) != 255) return 2;
                if (satAddU64(UINT64_MAX - 5ULL, 100ULL) != UINT64_MAX) return 3;
                if (satMulU32(1000000u, 1000000u) != UINT32_MAX) return 4;
                if (wrapSubI32(INT32_MIN, 1) != INT32_MAX) return 5;
                if (rawSpanLen() != 5u) return 6;
                if (inclusiveMaxIter() != 2ULL) return 7;
                if (sumOddInclusive() != 4ULL) return 8;
                return 0;
            }
            """
        try driver.write(to: drvURL, atomically: true, encoding: .utf8)
        let cc = AlProcess.run(
            "/usr/bin/clang",
            args: ["-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=undefined", drvURL.path, "-o", binURL.path],
            captureStdout: true,
            captureStderr: true
        )
        #expect(cc.status == 0, "clang failed:\n\(cc.stderr)\nHeader:\n\(cHeader)")
        let run = AlProcess.run(binURL.path, args: [], captureStdout: true, captureStderr: true)
        #expect(run.status == 0, "C11 driver failed with status \(run.status): \(run.stderr)")
    }

    @Test("t214 (H-6): RawBuf is rejected in default safe modules without 'effects unsafe'")
    func testRawBufGatedInSafeMode() throws {
        let badSafe = """
            mod probe.safe_raw_bad
            pub fun readMem(_ addr: u64) -> u8 { UnsafeRawBuffer.load<u8>(addr, at: 0) }
            """
        let badChecked = Checker.check(try Parser.parse(badSafe))
        #expect(!badChecked.isValid)
        #expect(badChecked.diagnostics.contains { $0.message.contains("requires 'effects unsafe'") })

        let goodSafe = """
            mod probe.safe_raw_ok
            pub fun readMem(_ addr: u64) -> u8 spec { effects unsafe } { UnsafeRawBuffer.load<u8>(addr, at: 0) }
            """
        let goodChecked = Checker.check(try Parser.parse(goodSafe))
        #expect(goodChecked.isValid, "unexpected errors: \(goodChecked.diagnostics)")
    }

    @Test(
        "t215 (H-1, M-1, RT-9 H-6/H-7): ChunkedCodec smuggling & truncation, H2C 24-byte preface, HPACK 31-bit & ConnectionSlab"
    )
    func testHttpAndConnSlabSecurityHardening() throws {
        let root = TestSupport.repoRoot
        let src = """
            mod probe.t215_http
            use al.std.http.types
            use al.std.http.h1.chunked
            use al.std.http.h1.parser
            use al.std.http.h2.hpack
            use al.std.http.server.conn_slab

            pub fun main() -> i32 {
                // 1. Bare LF in chunk extension MUST be rejected (no HTTP/1.1 request smuggling)!
                var dst: Span<u8> = Span<u8>(stack: 64)
                let smuggle: Span<u8> = "5;x\\nSMUG\\r\\nHello\\r\\n0\\r\\n\\r\\n"
                let r1: ChunkDecodeResult = ChunkedCodec.decode(smuggle, length: smuggle.count, inout dst, maximumBody: 64)
                if r1.status != HTTPError.invalidChunk { return 1 }

                // 2. Destination buffer smaller than decoded payload MUST return bodyTooLarge (never silent truncation)!
                var tiny4: Span<u8> = Span<u8>(stack: 4)
                let valid2: Span<u8> = "5\\r\\nHello\\r\\n6\\r\\n World\\r\\n0\\r\\n\\r\\n"
                let r2: ChunkDecodeResult = ChunkedCodec.decode(valid2, length: valid2.count, inout tiny4, maximumBody: 1024)
                if r2.status != HTTPError.bodyTooLarge { return 2 }

                // 3. HTTP1Parser.isH2CPreface MUST verify all 24 exact bytes!
                let fakePre: Span<u8> = "PRI * HTxxxxxxxxxxSMxxxx"
                let realPre: Span<u8> = "PRI * HTTP/2.0\\r\\n\\r\\nSM\\r\\n\\r\\n"
                if HTTP1Parser.isH2CPreface(fakePre, length: 24) { return 3 }
                if !HTTP1Parser.isH2CPreface(realPre, length: 24) { return 4 }

                // 4. HPACK.decodeInteger MUST reject > 2^31-1 AND > 5 continuation bytes while decoding RFC 7541 3-byte padded zero groups!
                var bigBuf: Span<u8> = Span<u8>(stack: 8)
                bigBuf[0] = 0x7F
                bigBuf[1] = 0xFF
                bigBuf[2] = 0xFF
                bigBuf[3] = 0xFF
                bigBuf[4] = 0xFF
                bigBuf[5] = 0x08
                let hBig: HPACKIntegerResult = HPACK.decodeInteger(bigBuf, at: 0, limit: 6, prefixBits: 7)
                if hBig.ok { return 5 }
                var overlong: Span<u8> = Span<u8>(stack: 8)
                overlong[0] = 0x1F
                overlong[1] = 0x80
                overlong[2] = 0x80
                overlong[3] = 0x80
                overlong[4] = 0x80
                overlong[5] = 0x80
                overlong[6] = 0x00
                let hOver: HPACKIntegerResult = HPACK.decodeInteger(overlong, at: 0, limit: 7, prefixBits: 5)
                if hOver.ok { return 6 }

                // 5. ConnectionSlab.closeSlot MUST NOT clear saturation (control[4]) when changelist is full (control[5] == 128)!
                var meta: Span<u64> = Span<u64>(stack: 32)
                var ctrl: Span<u64> = Span<u64>(stack: 12)
                var wheel: Span<u32> = Span<u32>(capacity: 49_408)
                var changes: Span<u8> = Span<u8>(stack: 4096)
                ConnectionSlab.initialize(inout meta, inout ctrl, inout wheel, slots: 4, ingressFileDescriptor: 99, nowNanoseconds: 1_000_000_000, headerTimeoutNanoseconds: 200_000_000)
                let s0: usize = ConnectionSlab.allocateSlot(inout meta, inout ctrl, inout wheel, inout changes, slots: 4, fileDescriptor: 999, nowNanoseconds: 1_000_000_000)
                ctrl[4] = 1
                ctrl[5] = 128
                ConnectionSlab.closeSlot(inout meta, inout ctrl, inout wheel, inout changes, slot: s0)
                if ctrl[4] != 1 { return 7 }
                0
            }
            """
        let checked = Checker.check(ModuleLoader.resolve(try Parser.parse(src), searchRoots: [root.path]))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let rc = try LLVMOrcSession.runMain(checked: checked)
        #expect(rc == 0)
    }
}
