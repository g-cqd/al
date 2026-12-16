import AlDiagnostics
import AlParse
import Testing

@Suite("Dead stores and unused bindings")
struct DeadStoreTests {
    private func findings(_ body: String) throws -> [Finding] {
        DeadStores.analyze(try Parser.parse("mod probe.ds\n" + body), file: "ds.al")
    }

    @Test("Overwritten initializers, lost final writes and unused lets are reported at their source position")
    func reportsDeadStores() throws {
        let found = try findings(
            """
            pub fun overwritten(_ a: u64) -> u64 {
                var x: u64 = a *% 3
                x = a +% 1
                x
            }
            pub fun lost_last(_ a: u64) -> u64 {
                var acc: u64 = a
                acc = acc +% 5
                a
            }
            pub fun unused_let(_ a: u64) -> u64 {
                let tmp: u64 = a *% 2
                a
            }
            """
        )
        let summary = found.map { "\($0.ruleID) \($0.symbol ?? "") \($0.line ?? 0):\($0.column ?? 0)" }
        #expect(
            summary == [
                "dead-store overwritten.x 3:9",
                "dead-store lost_last.acc 9:5",
                "unused-binding unused_let.tmp 13:9"
            ],
            "got \(summary)"
        )
    }

    @Test("Branches, loops, loop-carried values, defers, resets, shadowing, break and _names are not reported")
    func noFalsePositives() throws {
        let found = try findings(
            """
            pub fun branch(_ c: bool, _ a: u64) -> u64 {
                var x: u64 = a
                if c { x = a +% 1 }
                x
            }
            pub fun carried(_ n: usize) -> u64 {
                var prev: u64 = 1
                var cur: u64 = 1
                for _i in 0..n {
                    let next: u64 = prev +% cur
                    prev = cur
                    cur = next
                }
                cur
            }
            pub fun deferred(_ a: u64) -> u64 {
                var log: u64 = 0
                defer { log = log +% 0 }
                log = a
                a
            }
            pub fun reset(_ a: u64) -> u64 {
                var x: u64 = 0
                x = a
                x
            }
            pub fun shadow(_ a: u64) -> u64 {
                var x: u64 = a
                if a > 3 {
                    let x: u64 = 7
                    return x
                }
                x
            }
            pub fun cond_loop(_ n: u64) -> u64 {
                var i: u64 = 0
                var s: u64 = 0
                for i < n invariant i <= n limit n - i {
                    s = s +% i
                    i += 1
                }
                s
            }
            pub fun early(_ n: usize) -> usize {
                var found: usize = n
                for i in 0..n {
                    if i == 3 {
                        found = i
                        break
                    }
                }
                found
            }
            pub fun caught(_ a: u64) -> u64 {
                var seen: u64 = a
                let r: bool = do {
                    seen = a +% 1
                    false
                } catch _ {
                    seen == 0
                }
                r ? seen : 0
            }
            pub fun ignored(_ a: u64) -> u64 {
                let _unused: u64 = a
                a
            }
            pub fun out_param(buf: inout Span<u8>, _ v: u8) {
                var tmp: u8 = v
                tmp = tmp +% 1
                buf[0] = tmp
            }
            """
        )
        #expect(found.isEmpty, "got \(found.map(\.message))")
    }
}
