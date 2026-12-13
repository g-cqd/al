import AlCheck
import AlEmitLLVM
import AlParse
import Testing

/// A span parameter `xs` is lowered to two LLVM arguments; their names must not collide with other
/// parameters such as `xs_len` / `xs_ptr`, which are ordinary al identifiers.
@Suite("LLVM parameter naming")
struct LLVMParamNamingTests {
    @Test("Span and struct parameters do not collide with similarly named scalar parameters")
    func derivedParamNamesAreUnique() throws {
        let src = """
            mod t.naming
            struct P {
                let a: u32
            }
            pub fun g(_ xs: Span<u8>, xs_len: usize, xs_ptr: usize) -> usize { xs_len +% xs_ptr +% xs.count }
            pub fun h(_ p: P, p_arg: u32) -> u32 { p.a +% p_arg }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diags: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked)
        for line in ir.split(separator: "\n") where line.hasPrefix("define ") {
            let args = line.split(separator: "(", maxSplits: 1).last.map(String.init) ?? ""
            let names = args.split(separator: "%").dropFirst().map { $0.prefix { $0 != "," && $0 != ")" } }
            #expect(Set(names).count == names.count, "duplicate LLVM argument names in: \(line)")
        }
    }
}
