import AlCheck
import AlEmitLLVM
import AlLink
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("Red-Team Fourth-Order Regressions (RT-4) & SemIR Pipeline (t207)")
struct RedTeamFourthOrderTests {
    @Test("RT-4 Exploits: tv.buf UAF, loop-carried .utf8 UAF, early-return if-span & enum switch-span")
    func testRt4ExploitsAndSpanControlFlow() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        // 1. CRITICAL-1 (tv.buf UAF) & CRITICAL-2 (loop-carried .utf8 UAF) must be rejected!
        let badSrc = """
            mod probe.rt4_bad
            use al.std.text.string
            pub local struct View { pub let buf: Span<u8> }
            pub fun fieldBorrowUaf() -> i32 {
                var s: String = "0123456789ABCDEFGH"
                let tv: View = View(buf: s.utf8)
                let w: Span<u8> = tv.buf
                s.release()
                w[0] as i32
            }
            pub fun loopCarriedUaf() -> i32 {
                var s: String = "0123456789ABCDEF"
                let v: Span<u8> = s.utf8
                var leaked: u8 = 0
                for i in 0..2 {
                    if v.count > 8 { leaked = v[8] }
                    s.append(33)
                }
                leaked as i32
            }
            """
        let badMod = ModuleLoader.resolve(try Parser.parse(badSrc), searchRoots: [root.path])
        let badChecked = Checker.check(badMod)
        #expect(!badChecked.isValid)
        #expect(
            badChecked.diagnostics.contains {
                $0.functionName == "fieldBorrowUaf" && $0.message.contains("dangling span view 'w'")
            }
        )
        #expect(
            badChecked.diagnostics.contains {
                $0.functionName == "loopCarriedUaf" && $0.message.contains("dangling span view 'v'")
            }
        )

        // 2. HIGH-3 (if with early return + .utf8) & HIGH-4 (enum switch returning .utf8) run cleanly!
        let goodSrc = """
            mod probe.rt4_good
            use al.std.text.string
            pub enum Pick { case a
                case b }
            pub fun pick(_ c: bool) -> u8 {
                let s1: String = "hello"
                let s2: String = "world"
                let v: Span<u8> = if c { return 99 } else { s2.utf8 }
                v[0]
            }
            pub fun choose(_ p: Pick) -> u8 {
                let s1: String = "AAAA"
                let s2: String = "BBBB"
                let v: Span<u8> = switch p {
                    case .a { s1.utf8 }
                    case .b { s2.utf8 }
                }
                v[0]
            }
            pub fun main() -> i32 {
                if pick(true) == 99 && pick(false) == 119 && choose(.a) == 65 && choose(.b) == 66 { 0 } else { 1 }
            }
            """
        let goodMod = ModuleLoader.resolve(try Parser.parse(goodSrc), searchRoots: [root.path])
        let goodChecked = Checker.check(goodMod)
        #expect(goodChecked.isValid, "unexpected errors: \(goodChecked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: goodChecked) == 0)
    }
}
