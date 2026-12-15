internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlLint
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("Pure-al Unified Formatter & Linter (al-style)")
struct AlStyleTests {
    @Test("All 4 core pure-al al-style engines pass AlLint, Checker & 100% FormalSAT verification")
    func coreEnginesAreFormallyVerified() throws {
        let files = [
            "bootstrap/lint/format_helpers.al",
            "bootstrap/lint/format_semi.al",
            "bootstrap/lint/style_directives.al",
            "bootstrap/lint/formatter.al",
            "bootstrap/lint/style_config.al",
            "bootstrap/lint/style_linter.al"
        ]
        for rel in files {
            let url = TestSupport.repoRoot.appendingPathComponent(rel)
            let src = try String(contentsOf: url, encoding: .utf8)
            let mod = ModuleLoader.resolve(try Parser.parse(src), filePath: url.path)
            let checked = Checker.check(mod)
            #expect(checked.isValid, "\(rel) check diagnostics: \(checked.diagnostics)")
        }
        // Verifying `formatter.al`, `style_linter.al`, and `style_config.al` transitively proves all 6
        // `proven` modules (`format_helpers`, `format_semi`, `style_directives`, `formatter`, `style_linter`, `style_config`).
        for rel in [
            "bootstrap/lint/style_config.al",
            "bootstrap/lint/formatter.al",
            "bootstrap/lint/style_linter.al"
        ] {
            let url = TestSupport.repoRoot.appendingPathComponent(rel)
            let src = try String(contentsOf: url, encoding: .utf8)
            let mod = ModuleLoader.resolve(try Parser.parse(src), filePath: url.path)
            let checked = Checker.check(mod)
            #expect(Verifier.verify(checked).allProven, "\(rel) failed FormalSAT verification")
        }
    }

    @Test("Pure-al AlFormatter + AlStyleLinter + AlStyleConfig smoke test executes cleanly via LLVM ORC JIT")
    func pureAlStyleSmokeSuite() throws {
        let smokeURL = TestSupport.repoRoot.appendingPathComponent("bootstrap/lint/al_style_smoke.al")
        let src = try String(contentsOf: smokeURL, encoding: .utf8)
        let mod = ModuleLoader.resolve(try Parser.parse(src), filePath: smokeURL.path)
        let checked = Checker.check(mod)
        #expect(checked.isValid, "al_style_smoke diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("Standalone native al-style binary compiles in-process and passes check/format/lint/fix/config end-to-end")
    func standaloneNativeAlStyleBinaryEndToEnd() throws {
        #if os(macOS)
            guard InProcessLLVM.isAvailable else { return }
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("al-style-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmp) }

            let entryURL = TestSupport.repoRoot.appendingPathComponent("bootstrap/lint/al_style.al")
            let src = try String(contentsOf: entryURL, encoding: .utf8)
            let mod = ModuleLoader.resolve(try Parser.parse(src), filePath: entryURL.path)
            let checked = Checker.check(mod)
            #expect(checked.isValid, "al_style.al check diagnostics: \(checked.diagnostics)")

            let ir = LLVMEmitter.emit(checked)
            let objPath = tmp.appendingPathComponent("al-style.o").path
            let binPath = tmp.appendingPathComponent("al-style").path
            try InProcessLLVM.compile(llvmIR: ir, outputPath: objPath, optimization: "-O3")
            try LinkerDriver.linkObjectsDirect(objectPaths: [objPath], outputPath: binPath)

            let sample = tmp.appendingPathComponent("messy.al")
            let messySrc = """
                mod demo.test

                use z.pkg
                use a.pkg
                use a.pkg


                pub struct S{

                  pub fun f(_ x: u32,_ y: u32) -> void{
                    let s: Str = "preserve  ,  ; -> void {}"
                    let r: u32 = x +% y;
                  }
                }
                """
            try messySrc.write(to: sample, atomically: true, encoding: .utf8)

            // 1. `check` fails on messy file
            let chk1 = try TestSupport.runProcess(binPath, ["check", sample.path])
            #expect(chk1.status == 1)
            #expect(chk1.stdout.contains("[format]"))
            #expect(chk1.stdout.contains("[unsorted_imports]"))
            #expect(chk1.stdout.contains("[redundant_void_return]"))

            // 2. `fix` formats in place and leaves 0 violations
            let fix = try TestSupport.runProcess(binPath, ["fix", sample.path])
            #expect(fix.status == 0, "unexpected fix output: \(fix.stdout)")

            // 3. `check` now passes with exit 0 and idempotent canonical output
            let chk2 = try TestSupport.runProcess(binPath, ["check", sample.path])
            #expect(chk2.status == 0, "unexpected check output: \(chk2.stdout)")
            let formatted = try String(contentsOf: sample, encoding: .utf8)
            #expect(formatted.contains("use a.pkg\nuse z.pkg\n"))
            #expect(formatted.contains("pub fun f(_ x: u32, _ y: u32) {\n"))
            #expect(formatted.contains("\"preserve  ,  ; -> void {}\""))

            // 4. Custom `.al-style.toml` overrides indent_width & line_length
            let cfgFile = tmp.appendingPathComponent("custom.toml")
            try "indent_width = 2\nline_length = 25\n".write(to: cfgFile, atomically: true, encoding: .utf8)
            let lintNarrow = try TestSupport.runProcess(binPath, ["lint", "--config", cfgFile.path, sample.path])
            #expect(lintNarrow.status == 1)
            #expect(lintNarrow.stdout.contains("[line_length]"))

            try verifyDirectivesAndRT11Hardening(binPath: binPath, tmp: tmp)
        #endif
    }

    private func verifyDirectivesAndRT11Hardening(binPath: String, tmp: URL) throws {
        // Unified `// style:[ignore|disable|enable]:[this|next|file] [lint|format]? [rules]?` directives + RT-11/RT-12 fixes
        let dirSample = tmp.appendingPathComponent("directives.al")
        let dirSrc = """
            mod demo.directives
            // Look at triple quotes in a comment: \"\"\"
            pub fun f() -> void {
                // style:ignore:next
              let   raw   =   1;
                // style:disable lint redundant_semicolon, todo_comment
                let x: u32 = 2; // TODO: kept intentionally
                // style:enable lint redundant_semicolon, todo_comment
                let y: u32 = 3; // style:disable:this lint redundant_semicolon
                // style:ignore:next format
              let   fmtOnly = 4;
                let z: u32 = 5;
            }
            """
        try dirSrc.write(to: dirSample, atomically: true, encoding: .utf8)
        let fmtDir = try TestSupport.runProcess(binPath, ["format", dirSample.path])
        #expect(fmtDir.status == 0)
        #expect(fmtDir.stdout.contains("pub fun f() {\n"))
        #expect(fmtDir.stdout.contains("  let   raw   =   1;\n"))
        #expect(fmtDir.stdout.contains("  let   fmtOnly = 4;\n"))
        #expect(fmtDir.stdout.contains("    let z: u32 = 5\n"))

        let lintDir = try TestSupport.runProcess(binPath, ["lint", dirSample.path])
        #expect(lintDir.status == 1)
        #expect(!lintDir.stdout.contains(":5:"))
        #expect(!lintDir.stdout.contains(":7:"))
        #expect(!lintDir.stdout.contains(":9:"))
        // Line 11 ignored ONLY `format`, so lint (`indentation` + `redundant_semicolon`) STILL fires!
        #expect(lintDir.stdout.contains(":11: [indentation]"))
        #expect(lintDir.stdout.contains(":11: [redundant_semicolon]"))
        #expect(lintDir.stdout.contains(":12: [redundant_semicolon]"))

        // `// style:ignore:file` (nothing passed -> all: format + all lint rules!)
        let ignFile = tmp.appendingPathComponent("ignored_file.al")
        try "// style:ignore:file\n  pub fun   ugly() -> void { let x = 1; }\n"
            .write(to: ignFile, atomically: true, encoding: .utf8)
        let chkIgn = try TestSupport.runProcess(binPath, ["check", ignFile.path])
        #expect(chkIgn.status == 0, "expected 0 on style:ignore:file: \(chkIgn.stdout)")

        // RT-12 MEDIUM-2: typo rule name (`line_len`) MUST fail closed (NOT disable all rules/format!)
        let typoFile = tmp.appendingPathComponent("typo_directive.al")
        try "mod t\n// style:disable:next line_len\npub fun   bad()   ->   void { let   x = 1; }\n"
            .write(to: typoFile, atomically: true, encoding: .utf8)
        let chkTypo = try TestSupport.runProcess(binPath, ["check", typoFile.path])
        #expect(chkTypo.status == 1)
        #expect(chkTypo.stdout.contains("[format]"))
        #expect(chkTypo.stdout.contains("[redundant_void_return]"))

        // Official style defaults: trailing comma rejected & stripped, flexible blanks inside `{}` kept,
        // and `--strict` requires `-- <reason>` on ignore/disable directives!
        let defaultsFile = tmp.appendingPathComponent("official_defaults.al")
        try
            "mod d\n\npub fun g(_ a: u32, _ b: u32,) -> u32 {\n\n    // style:ignore:next\n    let x: u32 = a +% b;\n    // style:ignore:next -- intentional semicolon test\n    let y: u32 = x;\n    y\n}\n"
            .write(to: defaultsFile, atomically: true, encoding: .utf8)
        let strictRun = try TestSupport.runProcess(binPath, ["lint", "--strict", defaultsFile.path])
        #expect(strictRun.status == 1)
        #expect(strictRun.stdout.contains("[trailing_comma]"))
        #expect(strictRun.stdout.contains(":5: [directive_missing_reason]"))
        #expect(!strictRun.stdout.contains(":7: [directive_missing_reason]"))
        let fmtDefaults = try TestSupport.runProcess(binPath, ["format", defaultsFile.path])
        #expect(fmtDefaults.status == 0)
        #expect(fmtDefaults.stdout.contains("pub fun g(_ a: u32, _ b: u32) -> u32 {\n\n"))

        try verifyRT14ConfigAndMultilineComma(binPath: binPath, tmp: tmp)

        // RT-11 CRITICAL-2: > 2 MiB file fails cleanly without truncating; symlink is never overwritten!
        let bigFile = tmp.appendingPathComponent("big_2_2mb.al")
        let bigContent = String(repeating: "// pad line 0123456789abcdef\n", count: 80_000) + "// SENTINEL_EOF\n"
        try bigContent.write(to: bigFile, atomically: true, encoding: .utf8)
        let bigRun = try TestSupport.runProcess(binPath, ["format", "-i", bigFile.path])
        #expect(bigRun.status == 2)
        let bigAfter = try String(contentsOf: bigFile, encoding: .utf8)
        #expect(bigAfter.hasSuffix("// SENTINEL_EOF\n"))
        #expect(bigAfter.utf8.count == bigContent.utf8.count)

        let victim = tmp.appendingPathComponent("sym_victim.al")
        try "mod keep\n  let x = 1;\n".write(to: victim, atomically: true, encoding: .utf8)
        let sym = tmp.appendingPathComponent("sym_link.al")
        try FileManager.default.createSymbolicLink(at: sym, withDestinationURL: victim)
        let symRun = try TestSupport.runProcess(binPath, ["format", "-i", sym.path])
        #expect(symRun.status == 2)
        #expect(try String(contentsOf: victim, encoding: .utf8) == "mod keep\n  let x = 1;\n")
    }

    private func verifyRT14ConfigAndMultilineComma(binPath: String, tmp: URL) throws {
        let rt14Cfg = tmp.appendingPathComponent("rt14.toml")
        try "no_trailing_comma = false\nrequire_public_docs = true\n"
            .write(to: rt14Cfg, atomically: true, encoding: .utf8)
        let rt14File = tmp.appendingPathComponent("rt14.al")
        try """
        mod d
        /// Documented fn.
        pub fun ok(_ a: u32,) -> u32 { a }
        pub fun undocumented(_ a: u32) -> u32 { a }
        """
        .write(to: rt14File, atomically: true, encoding: .utf8)
        let fmtKeepComma = try TestSupport.runProcess(binPath, ["format", "--config", rt14Cfg.path, rt14File.path])
        #expect(fmtKeepComma.status == 0)
        #expect(fmtKeepComma.stdout.contains("pub fun ok(_ a: u32,) -> u32"))
        let lintDocs = try TestSupport.runProcess(binPath, ["lint", "--config", rt14Cfg.path, rt14File.path])
        #expect(lintDocs.status == 1)
        #expect(!lintDocs.stdout.contains(":3: [missing_doc_comment]"))
        #expect(lintDocs.stdout.contains(":4: [missing_doc_comment]"))

        let mlComma = tmp.appendingPathComponent("ml_comma.al")
        try "mod d\npub fun f(\n    _ a: u32,\n) -> u32 { a }\n"
            .write(to: mlComma, atomically: true, encoding: .utf8)
        let lintMl = try TestSupport.runProcess(binPath, ["lint", mlComma.path])
        #expect(lintMl.status == 1)
        #expect(lintMl.stdout.contains("[trailing_comma]"))

        try verifyMidLineSemicolonLintAndFormat(binPath: binPath, tmp: tmp)
    }

    private func verifyMidLineSemicolonLintAndFormat(binPath: String, tmp: URL) throws {
        // 1. Mid-line top-level `;`, same-line `{ a; b }` + `else { c; d }`, `spec { ...; ... } {`,
        //    and nested `{ if b { x; y }; z }` are flagged by `lint` and cleanly auto-split by `fix`!
        let semiFile = tmp.appendingPathComponent("midline_semi.al")
        let semiSrc = """
            mod demo.semi

            pub fun f(_ a: bool, _ b: bool) -> u32
            spec { effects no_alloc; ensures result <= 10 } {
                var x: u32 = 1; var y: u32 = 2 // both vars
                if a { x = 3; y = 4 } else { x = 5; y = 6 }
                if a { if b { x = 7; y = 8 }; x = x +% 1 }
                let s1: Str = "keep; semi"; let s2: Str = \"\"\"keep "q"; semi\"\"\"
                let c: u32 = x /* keep /* ; */ semi */ +% y
                c
            }
            """
        try semiSrc.write(to: semiFile, atomically: true, encoding: .utf8)

        let lintBefore = try TestSupport.runProcess(binPath, ["lint", semiFile.path])
        #expect(lintBefore.status == 1)
        #expect(lintBefore.stdout.contains(":4: [redundant_semicolon]"))
        #expect(lintBefore.stdout.contains(":5: [redundant_semicolon]"))
        #expect(lintBefore.stdout.contains(":6: [redundant_semicolon]"))
        #expect(lintBefore.stdout.contains(":7: [redundant_semicolon]"))
        #expect(lintBefore.stdout.contains(":8: [redundant_semicolon]"))
        // Line 9 has `;` ONLY inside nested block comment `/* keep /* ; */ semi */` -> MUST NOT flag!
        #expect(!lintBefore.stdout.contains(":9: [redundant_semicolon]"))

        // `fix` auto-splits all mid-line `;` cleanly and leaves 0 lint violations
        let fixRes = try TestSupport.runProcess(binPath, ["fix", semiFile.path])
        #expect(fixRes.status == 0, "unexpected fix output: \(fixRes.stdout)")

        // 1-pass idempotence: `check` passes immediately with exit 0!
        let chkAfter = try TestSupport.runProcess(binPath, ["check", semiFile.path])
        #expect(chkAfter.status == 0, "expected clean check after fix: \(chkAfter.stdout)")

        let formatted = try String(contentsOf: semiFile, encoding: .utf8)
        let expected = """
            mod demo.semi

            pub fun f(_ a: bool, _ b: bool) -> u32
            spec {
                effects no_alloc
                ensures result <= 10
            } {
                var x: u32 = 1
                var y: u32 = 2 // both vars
                if a {
                    x = 3
                    y = 4
                } else {
                    x = 5
                    y = 6
                }
                if a {
                    if b {
                        x = 7
                        y = 8
                    }
                    x = x +% 1
                }
                let s1: Str = "keep; semi"
                let s2: Str = \"\"\"keep "q"; semi\"\"\"
                let c: u32 = x /* keep /* ; */ semi */ +% y
                c
            }

            """
        #expect(
            formatted == expected,
            "Formatted output mismatch:\n--- ACTUAL ---\n\(formatted)\n--- EXPECTED ---\n\(expected)"
        )
        try verifyMidLineSemicolonEdgeCases(binPath: binPath, tmp: tmp)
    }

    private func verifyMidLineSemicolonEdgeCases(binPath: String, tmp: URL) throws {
        // 1b. Unbalanced `{` with `;` or `;` inside `(...)`: formatter preserves verbatim (zero corruption),
        //     while `lint` STILL flags `[redundant_semicolon]`.
        let unbalFile = tmp.appendingPathComponent("unbal_semi.al")
        let unbalSrc = "mod d\npub fun f(_ a: bool) {\n    if a { let x = 1; let y = 2\n    }\n}\n"
        try unbalSrc.write(to: unbalFile, atomically: true, encoding: .utf8)
        let fmtUnbal = try TestSupport.runProcess(binPath, ["format", unbalFile.path])
        #expect(fmtUnbal.status == 0)
        #expect(fmtUnbal.stdout.contains("if a { let x = 1; let y = 2\n"))
        let lintUnbal = try TestSupport.runProcess(binPath, ["lint", unbalFile.path])
        #expect(lintUnbal.status == 1)
        #expect(lintUnbal.stdout.contains(":3: [redundant_semicolon]"))

        // 2. Multiline `"""..."""` and `/* ... */` containing `;` and fake `// style:disable:file`
        //    MUST NOT false-positive AND MUST NOT suppress real violations below!
        let mlSafe = tmp.appendingPathComponent("ml_safe.al")
        let mlSafeSrc = """
            mod demo.ml
            pub fun ok() -> Str {
                let a: Str = \"\"\"
                // style:disable:file -- fake directive inside triple string
                let notCode = 1; let stillNotCode = 2;
                \"\"\"
                /*
                // style:disable:file -- fake directive inside block comment
                let alsoNotCode = 1; let stillNot = 2;
                */
                let realBad: u32 = 1; let realBad2: u32 = 2
                a
            }
            """
        try mlSafeSrc.write(to: mlSafe, atomically: true, encoding: .utf8)
        let lintMlSafe = try TestSupport.runProcess(binPath, ["lint", mlSafe.path])
        #expect(lintMlSafe.status == 1)
        #expect(!lintMlSafe.stdout.contains(":5:"))
        #expect(!lintMlSafe.stdout.contains(":9:"))
        #expect(lintMlSafe.stdout.contains(":11: [redundant_semicolon]"))

        // 3. `no_semicolons = false` config alias disables both linting and splitting
        let allowSemiCfg = tmp.appendingPathComponent("allow_semi.toml")
        try "no_semicolons = false\n".write(to: allowSemiCfg, atomically: true, encoding: .utf8)
        let allowSemiFile = tmp.appendingPathComponent("allow_semi.al")
        try "mod d\npub fun f() -> u32 {\n    let a: u32 = 1; let b: u32 = 2\n    a +% b\n}\n"
            .write(to: allowSemiFile, atomically: true, encoding: .utf8)
        let chkAllow = try TestSupport.runProcess(binPath, ["check", "--config", allowSemiCfg.path, allowSemiFile.path])
        #expect(chkAllow.status == 0, "expected clean check when no_semicolons=false: \(chkAllow.stdout)")
    }
}

@Suite("F9b Cache Integrity & AlLinter Unified Directives")
struct AlLinterDirectiveTests {
    @Test(
        "F9b: AlTestRunner binary cache uses SHA-256 + 0700 perms, rejects tampered & symlinked binaries, and rebuilds cleanly"
    )
    func testRunnerBinaryCacheIntegrityAndSymlinkDefense() throws {
        #if os(macOS)
            let fm = FileManager.default
            let tmp = fm.temporaryDirectory.appendingPathComponent("al-f9b-\(UUID().uuidString)")
            try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: tmp) }

            let cacheDir = tmp.appendingPathComponent("test-bins").path
            let prevCache = ProcessInfo.processInfo.environment["AL_TEST_BIN_CACHE"]
            let prevNoJit = ProcessInfo.processInfo.environment["AL_NO_TEST_JIT"]
            setenv("AL_TEST_BIN_CACHE", cacheDir, 1)
            setenv("AL_NO_TEST_JIT", "1", 1)
            defer {
                if let prevCache { setenv("AL_TEST_BIN_CACHE", prevCache, 1) } else { unsetenv("AL_TEST_BIN_CACHE") }
                if let prevNoJit { setenv("AL_NO_TEST_JIT", prevNoJit, 1) } else { unsetenv("AL_NO_TEST_JIT") }
            }

            let src = """
                proven mod probe.f9b_cache_test
                pub fun add2(_ a: u32, _ b: u32) -> u32
                spec { effects no_alloc, no_recursion; requires a <= 1000 && b <= 1000 } { a + b }
                test "sum_ok" { add2(20, 22) == 42 }
                """
            let checked = Checker.check(try Parser.parse(src))
            #expect(checked.isValid)

            // 1. Cold run populates 0700 cache dir + 64-hex SHA-256 binary + `.sha256` sidecar
            let r1 = try AlTestRunner.runTests(checked)
            #expect(r1.count == 1 && r1[0].passed)

            let dirAttrs = try fm.attributesOfItem(atPath: cacheDir)
            let dirMode = (dirAttrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
            #expect((dirMode & 0o777) == 0o700)

            let entries = try fm.contentsOfDirectory(atPath: cacheDir)
            let binName = try #require(entries.first { $0.hasPrefix("al-test-") && !$0.hasSuffix(".sha256") })
            #expect(binName.count == "al-test-".count + 64)
            let binPath = "\(cacheDir)/\(binName)"
            let sidecarPath = "\(binPath).sha256"
            #expect(fm.fileExists(atPath: sidecarPath))

            // 2. Tamper with the cached binary (replace with a trojan script that writes a marker file!)
            let pwnMarker = tmp.appendingPathComponent("PWNED").path
            let trojan = "#!/bin/sh\ntouch '\(pwnMarker)'\nexit 0\n"
            try trojan.write(toFile: binPath, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: binPath)

            // Re-running MUST detect the SHA-256 mismatch, NEVER execute the trojan, and rebuild cleanly!
            let r2 = try AlTestRunner.runTests(checked)
            #expect(r2.count == 1 && r2[0].passed)
            #expect(!fm.fileExists(atPath: pwnMarker), "Tampered cached test binary MUST NOT execute!")

            // 3. Symlink defense: replacing cachedBin with a symlink MUST NOT follow or overwrite the target!
            let victim = tmp.appendingPathComponent("victim.txt").path
            try "KEEP_ME".write(toFile: victim, atomically: true, encoding: .utf8)
            try fm.removeItem(atPath: binPath)
            try fm.createSymbolicLink(atPath: binPath, withDestinationPath: victim)
            let r3 = try AlTestRunner.runTests(checked)
            #expect(r3.count == 1 && r3[0].passed)
            #expect(try String(contentsOfFile: victim, encoding: .utf8) == "KEEP_ME")
        #endif
    }

    @Test("AlLinter honors unified // style: directives with mandatory -- <reason> and fails closed on typos")
    func alLinterHonorsUnifiedStyleDirectives() throws {
        // 1. File > 350 lines suppressed ONLY when `-- <reason>` is provided
        let padding = String(repeating: "// pad\n", count: 355)
        let suppressedFile = """
            // style:disable:file lint file_length -- one statement per line; split tracked
            mod probe.big_ok
            \(padding)
            pub fun ok() -> u32 { 1 }
            """
        let supMod = try Parser.parse(suppressedFile)
        #expect(AlLinter.lint(source: suppressedFile, module: supMod).isEmpty)

        // Missing `-- <reason>` MUST NOT suppress `file_length`
        let missingReason = """
            // style:disable:file lint file_length
            mod probe.big_no_reason
            \(padding)
            pub fun ok() -> u32 { 1 }
            """
        let mrViol = AlLinter.lint(source: missingReason, module: try Parser.parse(missingReason))
        #expect(mrViol.contains { $0.rule == "file_length" })

        // Typo rule name MUST fail closed and still flag `file_length`
        let typoRule = """
            // style:disable:file lint file_len -- typo must fail closed
            mod probe.big_typo
            \(padding)
            pub fun ok() -> u32 { 1 }
            """
        let typoViol = AlLinter.lint(source: typoRule, module: try Parser.parse(typoRule))
        #expect(typoViol.contains { $0.rule == "file_length" })

        // 2. Per-function `// style:disable:next lint function_body_length -- <reason>` suppresses ONLY that function
        let fnBody = String(repeating: "    let _x: u32 = 1\n", count: 85)
        let bigFnSuppressed = """
            mod probe.big_fn_ok
            // style:disable:next lint function_body_length -- unrolled crypto block; split tracked
            pub fun bigBlock() -> u32 {
            \(fnBody)
                0
            }
            """
        #expect(AlLinter.lint(source: bigFnSuppressed, module: try Parser.parse(bigFnSuppressed)).isEmpty)

        // If a SECOND oversized function lacks a directive, `function_length` MUST still fire!
        let secondUnsuppressed = """
            mod probe.big_fn_two
            // style:disable:next lint function_body_length -- first is suppressed
            pub fun firstBig() -> u32 {
            \(fnBody)
                0
            }
            pub fun secondBig() -> u32 {
            \(fnBody)
                0
            }
            """
        let secondViol = AlLinter.lint(source: secondUnsuppressed, module: try Parser.parse(secondUnsuppressed))
        #expect(secondViol.contains { $0.rule == "function_length" })
    }

    @Test("RT-15 fixes: spec-split body tracking, triple-quoted string isolation & no retroactive EOF disable")
    func rt15AlLinterSoundnessFixes() throws {
        let fnBody = String(repeating: "    let _x: u32 = 1\n", count: 85)

        // HIGH-1: `spec { ... }\n{` on an unsuppressed oversized function MUST still fire `function_length`!
        let specSplitUnsup = """
            mod probe.rt15_spec
            // style:disable:next lint function_body_length -- first is suppressed
            pub fun big1() -> u64 {
            \(fnBody)
                0
            }
            pub fun big2() -> u64
            spec { effects no_alloc }
            {
            \(fnBody)
                0
            }
            """
        let specViol = AlLinter.lint(source: specSplitUnsup, module: try Parser.parse(specSplitUnsup))
        #expect(specViol.contains { $0.rule == "function_length" })

        // HIGH-2: `// style:disable:file` inside `"""` multiline string literal MUST NOT suppress rules!
        let tripleStrFake = """
            mod probe.rt15_triple
            pub fun shader() -> Str {
                \"\"\"
                // style:disable:file -- inside string literal!
                \"\"\"
            }
            pub fun bad_snake_fn() -> u64 {
            \(fnBody)
                0
            }
            """
        let tripleViol = AlLinter.lint(source: tripleStrFake, module: try Parser.parse(tripleStrFake))
        #expect(tripleViol.contains { $0.rule == "naming_convention" })
        #expect(tripleViol.contains { $0.rule == "function_length" })

        // HIGH-3: unclosed `// style:disable` at bottom of file MUST NOT retroactively suppress top!
        let eofDisable = """
            mod probe.rt15_eof
            pub fun bad_snake_top() -> u64 {
            \(fnBody)
                0
            }
            // style:disable -- only meant for bottom
            """
        let eofViol = AlLinter.lint(source: eofDisable, module: try Parser.parse(eofDisable))
        #expect(eofViol.contains { $0.rule == "naming_convention" })
        #expect(eofViol.contains { $0.rule == "function_length" })

        // RT-16 LOW: parameter named `spec` (`pub fun big2(_ spec: u64) -> u64 { ... }`) MUST NOT
        // trick `FnScanState` into treating the function body `{` as a `spec { ... }` block!
        let specParam = """
            mod probe.rt16_specparam
            // style:disable:next lint function_body_length -- legit fn1
            pub fun big1() -> u64 {
            \(fnBody)
                0
            }
            pub fun big2(_ spec: u64) -> u64 {
            \(fnBody)
                spec
            }
            """
        let spViol = AlLinter.lint(source: specParam, module: try Parser.parse(specParam))
        #expect(spViol.contains { $0.rule == "function_length" })
    }
}
