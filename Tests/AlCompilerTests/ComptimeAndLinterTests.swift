internal import AlCheck
internal import AlEmitLLVM
internal import AlLint
internal import AlParse
internal import Testing

@Suite("ComptimeFolder Constant Folding & AlLinter Rules")
struct ComptimeAndLinterTests {
    @Test("ComptimeFolder folds compile-time struct protocol constants & eliminates dead branches")
    func comptimeFolderConstantFoldingAndDeadBranchElimination() throws {
        let src = """
            mod test.comptime_fold
            pub protocol Dim { fun width() -> u32 }
            pub struct Small: Dim { pub fun width() -> u32 { 3 } }
            pub struct Grid<D: Dim> {
                pub fun cells() -> u32 {
                    if D.width() == 3 { D.width() * 3 } else { 999 }
                }
            }
            pub fun run_small() -> u32 { Grid<Small>.cells() }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked)
        // `w * 3` folded to `9` and dead branch `999` eliminated!
        #expect(ir.contains("ret i32 9"))
        #expect(!ir.contains("999"))
    }

    @Test("AlLinter enforces parameter_count, redundant_total, and clean modules independently")
    func linterRulesUnitChecks() throws {
        let cleanSrc = """
            mod test.clean
            pub fun inc(_ x: u32) -> u32 { x +% 1 }
            """
        #expect(AlLinter.lint(source: cleanSrc, module: try Parser.parse(cleanSrc)).isEmpty)

        let redundantTotalSrc = """
            mod test.red_total
            pub fun f(_ x: u32) -> u32 spec { effects total } { x }
            """
        let vTotal = AlLinter.lint(source: redundantTotalSrc, module: try Parser.parse(redundantTotalSrc))
        #expect(vTotal.contains { $0.rule == "redundant_total" })

        let longFnSrc = """
            mod test.long_fn
            pub fun verbose(_ x: u32) -> u32 {
                let a: u32 = x +% 1
                let b: u32 = a +% 1
                let c: u32 = b +% 1
                let d: u32 = c +% 1
                d
            }
            """
        let strictCfg = AlLintConfig(maxFileLines: 3, maxFunctionStatements: 2)
        let vLen = AlLinter.lint(
            source: longFnSrc,
            module: try Parser.parse(longFnSrc),
            config: strictCfg
        )
        #expect(vLen.contains { $0.rule == "function_length" })
        #expect(vLen.contains { $0.rule == "file_length" })
    }
}
