internal import AlCheck
internal import AlEmitC
internal import AlEmitLLVM
internal import AlParse
internal import AlProcess
internal import Foundation
internal import Testing

@Suite("P3.1 polish: AlEmitC inner-block shadowing, AlParse 512 KiB depth bound & t14/t17/t18/t75 diagnostics (t269)")
struct P3PolishAndDiagnosticsTests {
    @Test("AlEmitC emits scoped C blocks for inner .block expressions matching LLVM -O2")
    func cEmitterHandlesInnerBlockShadowing() throws {
        let src = """
            safe mod probe.t269_c_block
            pub fun shadowBlock(_ x: u64) -> u64 {
                let v: u64 = x +% 1
                var acc: u64 = v
                {
                    let v: u64 = 100
                    acc = acc +% v
                }
                acc +% v
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-t269-cblock-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let llPath = tmp.appendingPathComponent("mod.ll").path
        let hPath = tmp.appendingPathComponent("mod.h").path
        try LLVMEmitter.emit(checked).write(toFile: llPath, atomically: true, encoding: .utf8)
        try CEmitter.emit(checked).write(toFile: hPath, atomically: true, encoding: .utf8)

        let drvLL = tmp.appendingPathComponent("drv_ll.c").path
        let drvC = tmp.appendingPathComponent("drv_c.c").path
        try """
        #include <stdint.h>
        #include <stdio.h>
        extern uint64_t shadowBlock(uint64_t);
        int main(void) { printf("%llu\\n", (unsigned long long)shadowBlock(5)); return 0; }
        """
        .write(toFile: drvLL, atomically: true, encoding: .utf8)
        try """
        #include <stdint.h>
        #include <stdio.h>
        #include "mod.h"
        int main(void) { printf("%llu\\n", (unsigned long long)shadowBlock(5)); return 0; }
        """
        .write(toFile: drvC, atomically: true, encoding: .utf8)

        // Expected: v=6, acc=6, inner v=100 -> acc=106, acc+v = 112
        let binLL = tmp.appendingPathComponent("bin_ll").path
        let binC = tmp.appendingPathComponent("bin_c").path
        #expect(AlProcess.run("/usr/bin/clang", args: ["-O2", llPath, drvLL, "-o", binLL]).status == 0)
        #expect(AlProcess.run("/usr/bin/clang", args: ["-std=c11", "-O2", "-Werror", drvC, "-o", binC]).status == 0)
        #expect(
            AlProcess.run(binLL, args: [], captureStdout: true).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                == "112"
        )
        #expect(
            AlProcess.run(binC, args: [], captureStdout: true).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                == "112"
        )
    }

    @Test("AlParse rejects 1200-deep nested braces cleanly without overflowing worker stacks")
    func rejectsDeepBracesCleanly() {
        let open = String(repeating: "{ ", count: 1200)
        let close = String(repeating: " }", count: 1200)
        let src = "safe mod probe.t269_deep\npub fun f() -> u64 \(open)1\(close)\n"
        #expect(throws: ParseError.self) {
            _ = try Parser.parse(src)
        }
    }

    @Test(
        "t14/t17/t18/t75: static self error, clean property names, static protocol req & generic call/member inference"
    )
    func stage0PolishDiagnosticsAndInference() throws {
        // t18 + t17: non-static impl of static protocol requirement & clean property names (no __get_).
        let badStatic = """
            safe mod probe.t18
            pub protocol Factory {
                static fun make() -> Self
                var value: u64 { get }
            }
            pub struct Widget: Factory {
                pub let x: u64
                pub fun make() -> Widget { Widget(x: 1) }
                pub var value: u32 { get { 1 } }
            }
            """
        let c18 = Checker.check(try Parser.parse(badStatic))
        #expect(!c18.isValid)
        #expect(c18.diagnostics.contains { $0.message.contains("must be declared 'static'") })
        #expect(c18.diagnostics.contains { $0.message.contains("property 'value'") && !$0.message.contains("__get_") })

        // t14: `self` inside `static fun` reports clean error without cascading void errors.
        let badSelf = """
            safe mod probe.t14
            pub struct S {
                pub let x: u64
                pub static fun f() -> u64 { self.x }
            }
            """
        let c14 = Checker.check(try Parser.parse(badSelf))
        #expect(!c14.isValid)
        #expect(c14.diagnostics.contains { $0.message.contains("'self' is not available inside 'S.f'") })

        // t75: generic function argument inference from function call & struct field member!
        let inferCallMember = """
            safe mod probe.t75
            pub struct Box { pub let count: u32 }
            pub fun identity<T>(_ x: T) -> T { x }
            pub fun makeBox() -> Box { Box(count: 7) }
            pub fun useInferred() -> u32 {
                let b = identity(makeBox())
                identity(b.count)
            }
            """
        let c75 = Checker.check(try Parser.parse(inferCallMember))
        #expect(c75.isValid, "diagnostics: \(c75.diagnostics)")
    }
}
