import AlCheck
import AlParse
import Foundation
import Testing

@Suite("Performance Regression: Linear O(d) Nested-If Checking (t217 / C-7)")
struct PerfNestedIfTests {
    @Test("Checker.check handles 25, 60, and 500 nested ifs in O(d) time without exponential blowup")
    func testDeepNestedIfLinearTime() throws {
        for depth in [25, 60] {
            var src = "mod probe.if_\(depth)\npub fun f(_ a: i64) -> i64 {\n"
            src += String(repeating: "if a > 0 { ", count: depth)
            src += "return a "
            src += String(repeating: "} ", count: depth)
            src += "\n  0\n}\n"
            let parsed = try Parser.parse(src)
            let t0 = ContinuousClock.now
            let checked = Checker.check(parsed)
            let elapsed = ContinuousClock.now - t0
            #expect(checked.isValid, "depth \(depth) failed: \(checked.diagnostics)")
            #expect(elapsed < .seconds(1), "depth \(depth) took \(elapsed) (expected linear O(d))")
        }
        // Verify 200 & 500 nested ifs parse (iterative 512 KB-safe) & check linearly on 8 MB CLI stack
        for depth in [200, 500] {
            var deepSrc = "mod probe.if_\(depth)\npub fun f(_ a: i64) -> i64 {\n"
            deepSrc += String(repeating: "if a > 0 { ", count: depth)
            deepSrc += "return a "
            deepSrc += String(repeating: "} ", count: depth)
            deepSrc += "\n  0\n}\n"
            let parsed = try Parser.parse(deepSrc)
            let box = LockedResult()
            let sema = DispatchSemaphore(value: 0)
            let worker = Thread {
                let t0 = ContinuousClock.now
                let ok = Checker.check(parsed).isValid
                box.set(ok: ok, elapsed: ContinuousClock.now - t0)
                sema.signal()
            }
            worker.stackSize = 8 * 1024 * 1024
            worker.start()
            sema.wait()
            let res = box.get()
            #expect(res.ok, "depth \(depth) failed")
            #expect(res.elapsed < .seconds(2), "depth \(depth) took \(res.elapsed)")
        }
    }

    private final class LockedResult: @unchecked Sendable {
        private let lock = NSLock()
        private var ok = false
        private var elapsed: Duration = .zero

        func set(ok: Bool, elapsed: Duration) {
            lock.lock()
            self.ok = ok
            self.elapsed = elapsed
            lock.unlock()
        }

        func get() -> (ok: Bool, elapsed: Duration) {
            lock.lock()
            defer { lock.unlock() }
            return (ok, elapsed)
        }
    }

    @Test("Unknown types inside deeply nested ifs are reported exactly once (no duplicate diagnostics)")
    func testNestedIfUnknownTypeSingleDiagnostic() throws {
        var src = "mod probe.if_unknown\npub fun f(_ a: i64) -> i64 {\n"
        src += String(repeating: "if a > 0 { ", count: 15)
        src += "let x: NoSuchLocal = 1\nlet y: i64 = a as NoSuchCast\nreturn y\n"
        src += String(repeating: "} ", count: 15)
        src += "\n  0\n}\n"
        let checked = Checker.check(try Parser.parse(src))
        #expect(!checked.isValid)
        let localHits = checked.diagnostics.filter { $0.message.contains("NoSuchLocal") }
        let castHits = checked.diagnostics.filter { $0.message.contains("NoSuchCast") }
        #expect(localHits.count == 1)
        #expect(castHits.count == 1)
    }
}
