import AlCheck
import AlParse
import Testing

@Suite("Immutability of let bindings and non-mut parameters; test bodies are diagnosed")
struct ImmutabilityTests {
    private func errors(_ src: String) throws -> [String] {
        Checker.check(try Parser.parse("mod probe.imm\n" + src)).diagnostics
            .map {
                "\($0.functionName ?? "") \($0.message.prefix(20))"
            }
    }

    @Test("Assigning, writing through or mutating a field of a let or borrowed parameter is rejected")
    func rejectsMutation() throws {
        let found = try errors(
            """
            pub struct P {
                var x: u32
                pub fun bad(self) { self.x = 2 }
            }
            pub fun a() -> u32 {
                let x: u32 = 1
                x = 2
                x
            }
            pub fun b() -> u8 {
                let s: Span<u8> = Span<u8>(stack: 2)
                s[0] = 3
                s[0]
            }
            pub fun c(_ s: Span<u8>) -> u8 {
                s[0] = 3
                s[0]
            }
            pub fun d(_ p: P) -> u32 {
                p.x = 5
                p.x
            }
            test "t" {
                let n: u32 = 1
                n = 2
                n == 2
            }
            """
        )
        #expect(
            found == [
                "P.bad cannot mutate a fiel",
                "a cannot assign to 'x'",
                "b cannot write through",
                "c cannot write through",
                "d cannot mutate a fiel",
                "test t cannot assign to 'n'"
            ],
            "got \(found)"
        )
    }

    @Test("var, mut and out parameters, mut self, and a let that shadows only inside a block are allowed")
    func allowsMutation() throws {
        let found = try errors(
            """
            pub struct C {
                var n: u32
                pub fun bump(mut self) { self.n = self.n +% 1 }
            }
            pub fun shadow(_ a: u32) -> u32 {
                var x: u32 = a
                if a > 2 {
                    let x: u32 = 0
                    return x
                }
                x = 3
                x
            }
            pub fun mut_param(mut s: Span<u8>) { s[0] = 1 }
            pub fun out_param(out r: u32) { r = 4 }
            test "declassify is allowed in tests" {
                var b: Span<u8> = [1, 2]
                b[0] = 9
                reflect.declassify(b[0] == 9)
            }
            """
        )
        #expect(found.isEmpty, "got \(found)")
    }
}
