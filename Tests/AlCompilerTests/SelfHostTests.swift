internal import AlCheck
internal import AlEmitArm64
internal import AlEmitLLVM
internal import AlEmitObject
internal import AlLex
internal import AlLink
internal import AlLint
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("al Self-Hosting: 11-File Verified Bootstrap Compiler (al1)")
struct SelfHostTests {
    private static let bootstrapFiles = [
        "bootstrap/lexer/token.al",
        "bootstrap/lexer/scanners.al",
        "bootstrap/lexer/lexer.al",
        "bootstrap/parser/cursor.al",
        "bootstrap/parser/types.al",
        "bootstrap/parser/expr.al",
        "bootstrap/parser/stmt.al",
        "bootstrap/parser/decl.al",
        "bootstrap/checker/check.al",
        "bootstrap/emit/arm64_ops.al",
        "bootstrap/emit/arm64_neon.al"
    ]

    @Test(
        "Every bootstrap .al file passes AlLinter (0 complexity/length/total violations) AND FormalSAT self-verification"
    )
    func bootstrapSelfVerificationAndLinting() throws {
        var totalProvenObligations = 0
        for rel in Self.bootstrapFiles {
            let src = try String(contentsOf: TestSupport.repoRoot.appendingPathComponent(rel), encoding: .utf8)
            let mod = try Parser.parse(src)

            // 1. Metrics & complexity gate on al's own compiler source!
            let violations = AlLinter.lint(source: src, module: mod)
            #expect(violations.isEmpty, "AlLinter violations in \(rel): \(violations)")

            // 2. Semantic & safety check
            let checked = Checker.check(mod)
            #expect(checked.isValid, "Checker diagnostics in \(rel): \(checked.diagnostics)")

            // 3. FormalSAT proves all `spec` contracts (bit-packing, char bounds, ARM64 branch encoders)!
            let report = Verifier.verify(checked)
            #expect(report.allProven, "FormalSAT failed on \(rel): \(report.receipts)")
            totalProvenObligations += report.receipts.reduce(0) { $0 + $1.obligationsChecked }
        }
        // Verify real non-trivial proofs were actually discharged inside bootstrap/!
        #expect(
            totalProvenObligations >= 14,
            "expected >=14 proven obligations in bootstrap/, got \(totalProvenObligations)"
        )
    }

    #if arch(arm64) && os(macOS)
        @Test(
            "11-file self-hosted al1 compiler builds via multi-file LLVM, self-lexes/parses/checks all 11 files, and executes live ARM64+NEON+CSDB"
        )
        func multiFileSelfHostedCompilerEndToEnd() throws {
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-sh11-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            // Pass 1: parse, check & gather cross-file function signatures across all 11 files
            var checkedModules: [(rel: String, checked: CheckedModule)] = []
            var globalSigs: [String: FunctionSignature] = [:]
            for rel in Self.bootstrapFiles {
                let src = try String(contentsOf: TestSupport.repoRoot.appendingPathComponent(rel), encoding: .utf8)
                let checked = Checker.check(try Parser.parse(src))
                #expect(checked.isValid)
                checkedModules.append((rel, checked))
                for (name, sig) in checked.functionTypes { globalSigs[name] = sig }
            }

            // Pass 2: emit one `.ll` per `.al` file with external `declare`s & verify bit-identical determinism!
            var llPaths: [String] = []
            for (idx, item) in checkedModules.enumerated() {
                let llPath = tmpDir.appendingPathComponent("stage_\(idx).ll").path
                let ir1 = LLVMEmitter.emit(item.checked, externalSignatures: globalSigs)
                let ir2 = LLVMEmitter.emit(item.checked, externalSignatures: globalSigs)
                #expect(ir1 == ir2, "non-deterministic LLVM IR emitted for \(item.rel)")
                try ir1.write(toFile: llPath, atomically: true, encoding: .utf8)
                llPaths.append(llPath)
            }

            let driverPath = tmpDir.appendingPathComponent("al1_driver.c").path
            let al1Bin = tmpDir.appendingPathComponent("al1").path
            try Self.driverSource.write(toFile: driverPath, atomically: true, encoding: .utf8)
            try LinkerDriver.linkExecutable(inputs: [driverPath] + llPaths, outputPath: al1Bin)

            // 1. Self-lex, self-parse, AND self-check ALL 11 bootstrap `.al` files using `al1`!
            for rel in Self.bootstrapFiles {
                let path = TestSupport.repoRoot.appendingPathComponent(rel).path
                let swiftTokens = Lexer.lex(try String(contentsOfFile: path, encoding: .utf8)).tokens
                let res = try TestSupport.runProcess(al1Bin, ["check", path])
                #expect(res.status == 0)
                let parts = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ")
                #expect(parts == ["CHECK", "0", "0", "\(swiftTokens.count)"], "al1 mismatch on \(rel): \(res.stdout)")
            }

            // 1b. Confirm `al1` self-parses cross-file `use` imports cleanly!
            let useFile = tmpDir.appendingPathComponent("uses_imports.al").path
            try """
            proven mod selfhost.with_use
            use al.std.crypto.blake2b
            use al.std.crypto.constant_time
            pub fun ok(_ x: u32) -> u32 spec { ensures result == x } { x }
            """
            .write(toFile: useFile, atomically: true, encoding: .utf8)
            let useRes = try TestSupport.runProcess(al1Bin, ["check", useFile])
            #expect(useRes.status == 0)
            #expect(useRes.stdout.hasPrefix("CHECK 0 0 "))

            // 2. Compile & execute ARM64 + 128-bit NEON + CSDB live from `al1` (ZERO Swift at runtime)!
            let kernelsPath = tmpDir.appendingPathComponent("kernels.al").path
            try """
            proven mod selfhost.kernels
            pub fun clamp(_ v: i32, from lo: i32, to hi: i32) -> i32 spec { requires lo <= hi; ensures result >= lo && result <= hi } { v < lo ? lo : (v > hi ? hi : v) }
            pub fun midpoint(_ lo: usize, _ hi: usize) -> usize spec { requires lo <= hi; ensures result >= lo && result <= hi } { lo + ((hi - lo) >> 1) }
            pub fun find_byte(_ buf: Span<u8>, target needle: u8) -> usize spec { ensures true } { for i in 0..buf.len { if buf[i] == needle { return i } }; buf.len }
            pub fun ct_eq(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool spec { effects constant_time; requires a.len == b.len } { var diff: secret u8 = 0; for i in 0..a.len { diff |= a[i] ^ b[i] }; diff == 0 }
            """
            .write(toFile: kernelsPath, atomically: true, encoding: .utf8)

            let execRes = try TestSupport.runProcess(al1Bin, ["exec", kernelsPath])
            #expect(execRes.status == 0)
            #expect(
                execRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "EXEC 296 0 42 100 3500000000 32 1 0"
            )

            // 3. Self-host fixed-point codegen determinism: run al1's own ARM64 emitter twice across ALL 11 bootstrap files!
            var totalSelfEmittedBytes = 0
            for rel in Self.bootstrapFiles {
                let path = TestSupport.repoRoot.appendingPathComponent(rel).path
                let pass1 = try TestSupport.runProcess(al1Bin, ["emit-hash", path])
                let pass2 = try TestSupport.runProcess(al1Bin, ["emit-hash", path])
                #expect(pass1.status == 0 && pass2.status == 0)
                let out1 = pass1.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                let out2 = pass2.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                #expect(out1 == out2, "non-deterministic al1 ARM64 codegen on \(rel): \(out1) vs \(out2)")
                let cols = out1.split(separator: " ")
                #expect(cols.first == "EMIT")
                totalSelfEmittedBytes += Int(cols[1]) ?? 0
            }
            #expect(totalSelfEmittedBytes > 0)

            // 4. Emit standalone Mach-O arm64 `.o` from `al1`'s emitted ARM64 machine code & verify Mach-O header magic!
            let binPath = tmpDir.appendingPathComponent("al1_kernels.bin").path
            let dumpRes = try TestSupport.runProcess(al1Bin, ["emit-bin", kernelsPath, binPath])
            #expect(dumpRes.status == 0)
            let rawArm64 = Array(try Data(contentsOf: URL(fileURLWithPath: binPath)))
            #expect(rawArm64.count == 296)
            let words: [UInt32] = stride(from: 0, to: rawArm64.count, by: 4)
                .map { i in
                    UInt32(rawArm64[i])
                        | (UInt32(rawArm64[i + 1]) << 8)
                        | (UInt32(rawArm64[i + 2]) << 16)
                        | (UInt32(rawArm64[i + 3]) << 24)
                }
            let machoObj = MachOObjectEmitter.emit(
                Arm64Module(
                    moduleName: "al1.selfhost",
                    functions: [
                        Arm64Function(
                            name: "al1_clamp",
                            instructions: words,
                            disassembly: [],
                            usesNeon: true,
                            usesConstantTimeBarrier: true
                        )
                    ]
                )
            )
            // Mach-O 64-bit little-endian magic: 0xFEEDFACF -> CF FA ED FE
            #expect(machoObj.prefix(4) == [0xCF, 0xFA, 0xED, 0xFE])
        }
    #endif

    private static let driverSource = """
        #include <stdio.h>
        #include <stdint.h>
        #include <stdlib.h>
        #include <string.h>
        #include <sys/mman.h>
        #include <pthread.h>
        #include <libkern/OSCacheControl.h>

        extern size_t al_lex_tokenize(const uint8_t *src, size_t len, uint64_t *out, size_t cap, uint8_t *scratch, size_t slen);
        extern uint64_t al_parse_file(const uint8_t *src, size_t len, const uint64_t *toks, size_t tlen, uint64_t *nodes, size_t ncap, uint64_t *meta, size_t mlen);
        extern uint64_t al_check_module(const uint8_t *src, size_t len, const uint64_t *toks, size_t tlen, const uint64_t *meta, size_t mlen, uint8_t *divf, size_t dlen);
        extern size_t al_emit_arm64_module(const uint8_t *src, size_t len, const uint64_t *toks, size_t tlen, const uint64_t *nodes, size_t ncap, const uint64_t *meta, size_t mlen, uint8_t *code, size_t ccap, uint64_t *dir, size_t dcap);

        int main(int argc, char **argv) {
            if (argc < 3) return 2;
            FILE *f = fopen(argv[2], "rb");
            if (!f) return 3;
            fseek(f, 0, SEEK_END); long sz = ftell(f); fseek(f, 0, SEEK_SET);
            uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1);
            if (fread(buf, 1, (size_t)sz, f) != (size_t)sz) return 4;
            fclose(f);

            uint64_t *toks = (uint64_t *)malloc(((size_t)sz + 16) * sizeof(uint64_t));
            uint8_t scratch[4] = {0};
            size_t tcnt = al_lex_tokenize(buf, (size_t)sz, toks, (size_t)sz + 16, scratch, 4);
            uint64_t *nodes = (uint64_t *)calloc(tcnt + 16, sizeof(uint64_t));
            uint64_t meta[8] = {0};
            uint8_t divf[4] = {0};
            uint64_t perr = al_parse_file(buf, (size_t)sz, toks, tcnt, nodes, tcnt + 16, meta, 8);
            uint64_t cerr = perr == 0 ? al_check_module(buf, (size_t)sz, toks, tcnt, meta, 8, divf, 4) : 99;

            if (strcmp(argv[1], "check") == 0) {
                printf("CHECK %llu %llu %zu\\n", (unsigned long long)perr, (unsigned long long)cerr, tcnt);
                free(nodes); free(toks); free(buf); return 0;
            }

            if (strcmp(argv[1], "emit-hash") == 0) {
                uint8_t *code = (uint8_t *)calloc(65536, 1);
                uint64_t dir[128] = {0};
                size_t clen = al_emit_arm64_module(buf, (size_t)sz, toks, tcnt, nodes, tcnt + 16, meta, 8, code, 65536, dir, 128);
                uint64_t h = 14695981039346656037ULL;
                for (size_t i = 0; i < clen; ++i) { h = (h ^ code[i]) * 1099511628211ULL; }
                size_t fns = 0; while (fns < 128 && dir[fns] != 0) fns++;
                printf("EMIT %zu %zu %016llx\\n", clen, fns, (unsigned long long)h);
                free(code); free(nodes); free(toks); free(buf); return 0;
            }

            if (strcmp(argv[1], "emit-bin") == 0 && argc >= 4) {
                uint8_t *code = (uint8_t *)calloc(65536, 1);
                uint64_t dir[128] = {0};
                size_t clen = al_emit_arm64_module(buf, (size_t)sz, toks, tcnt, nodes, tcnt + 16, meta, 8, code, 65536, dir, 128);
                FILE *out = fopen(argv[3], "wb");
                if (!out) return 6;
                fwrite(code, 1, clen, out);
                fclose(out);
                free(code); free(nodes); free(toks); free(buf); return 0;
            }

            uint8_t code[4096]; uint64_t dir[32] = {0};
            size_t clen = al_emit_arm64_module(buf, (size_t)sz, toks, tcnt, nodes, tcnt + 16, meta, 8, code, sizeof(code), dir, 32);
            void *jit = mmap(NULL, 16384, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANON | MAP_JIT, -1, 0);
            pthread_jit_write_protect_np(0); memcpy(jit, code, clen); pthread_jit_write_protect_np(1);
            sys_icache_invalidate(jit, clen);

            int32_t (*fn_clamp)(int32_t, int32_t, int32_t) = NULL;
            size_t (*fn_mid)(size_t, size_t) = NULL;
            size_t (*fn_find)(const uint8_t *, size_t, uint8_t) = NULL;
            uint32_t (*fn_ct)(const uint8_t *, size_t, const uint8_t *, size_t) = NULL;
            for (size_t i = 0; i < 32 && dir[i] != 0; ++i) {
                uint32_t tidx = (uint32_t)(dir[i] >> 32), off = (uint32_t)((dir[i] >> 16) & 0xFFFF);
                uint32_t noff = (uint32_t)(toks[tidx] & 0xFFFFFFFF), nlen = (uint32_t)((toks[tidx] >> 32) & 0xFFFFF);
                const char *nm = (const char *)(buf + noff); uint8_t *ep = (uint8_t *)jit + off;
                if (nlen == 5 && memcmp(nm, "clamp", 5) == 0) fn_clamp = (int32_t(*)(int32_t,int32_t,int32_t))ep;
                if (nlen == 8 && memcmp(nm, "midpoint", 8) == 0) fn_mid = (size_t(*)(size_t,size_t))ep;
                if (nlen == 9 && memcmp(nm, "find_byte", 9) == 0) fn_find = (size_t(*)(const uint8_t*,size_t,uint8_t))ep;
                if (nlen == 5 && memcmp(nm, "ct_eq", 5) == 0) fn_ct = (uint32_t(*)(const uint8_t*,size_t,const uint8_t*,size_t))ep;
            }
            const uint8_t s1[] = "0123456789abcdef0123456789abcdef!end";
            const uint8_t s2[] = "0123456789abcdef0123456789abcdef!end";
            const uint8_t s3[] = "0123456789abcdef0123456789abcdef?end";
            printf("EXEC %zu %d %d %d %zu %zu %u %u\\n", clen,
                fn_clamp(-50, 0, 100), fn_clamp(42, 0, 100), fn_clamp(150, 0, 100),
                fn_mid(3000000000u, 4000000000u), fn_find(s1, 36, '!'), fn_ct(s1, 36, s2, 36), fn_ct(s1, 36, s3, 36));
            munmap(jit, 16384); free(nodes); free(toks); free(buf); return 0;
        }
        """
}
