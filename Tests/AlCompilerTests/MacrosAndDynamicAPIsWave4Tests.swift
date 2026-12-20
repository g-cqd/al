import Foundation
import Testing

@testable import AlCheck
@testable import AlEmitLLVM
@testable import AlLink
@testable import AlParse

@Suite("Wave 4: Unified @Name Macro Engine, @Observable, @propertyWrapper & Dynamic APIs")
struct MacrosAndDynamicAPIsWave4Tests {
    @Test(
        "1. @Observable (inline change tracking) & @ObservationIgnored expand via Tier-0 macro with zero compiler hacks"
    )
    func observableMacroInlineAndIgnored() throws {
        let src = """
            safe mod test.w4_observable

            @Observable
            pub struct Counter {
                pub var count: u64 = 0
                pub var step: u64 = 1
                @ObservationIgnored pub var scratch: u64 = 0
            }

            pub fun main() -> i32 {
                var c = Counter(count: 0, step: 1, scratch: 0)
                c.count = 0
                let noopRev: u64 = c.obs_revision
                c.scratch = 999
                let afterIgnoredRev: u64 = c.obs_revision
                c.count += 5
                let afterCountRev: u64 = c.obs_revision
                let countDirty: bool = c.__obs_field_changed(0)
                let stepClean: bool = !c.__obs_field_changed(1)
                c.__obs_clear_dirty()
                c.step = 4
                let afterStepRev: u64 = c.obs_revision
                let stepOnly: bool = c.obs_dirty == 2
                if noopRev == 0 && afterIgnoredRev == 0 && afterCountRev == 1
                    && countDirty && stepClean && afterStepRev == 2 && stepOnly
                    && c.count == 5 && c.step == 4 && c.scratch == 999
                { 0 } else { 1 }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("2. @Observable(.notifying) adds opt-in subscriber revision hook alongside zero-overhead dirty mask")
    func observableNotifyingMode() throws {
        let src = """
            safe mod test.w4_obs_notifying

            @Observable(.notifying)
            pub struct Meter {
                pub var level: u64 = 0
            }

            pub fun main() -> i32 {
                var m = Meter()
                let before: u64 = m.notificationCount
                m.level = 10
                m.level = 10
                m.level = 20
                if before == 0 && m.notificationCount == 2 && m.obs_revision == 2 && m.level == 20 { 0 } else { 1 }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("3. @propertyWrapper lowers through Tier-0 macro engine (_backing, wrappedValue, $projectedValue)")
    func propertyWrapperViaTier0() throws {
        let src = """
            safe mod test.w4_prop_wrapper

            @propertyWrapper
            pub struct Clamped {
                private var value: i64
                private let lo: i64
                private let hi: i64

                pub init(wrappedValue: i64, min: i64, max: i64) {
                    let c: i64 = wrappedValue < min ? min : (wrappedValue > max ? max : wrappedValue)
                    Clamped(value: c, lo: min, hi: max)
                }

                pub var wrappedValue: i64 {
                    get { self.value }
                    set {
                        self.value = newValue < self.lo ? self.lo : (newValue > self.hi ? self.hi : newValue)
                    }
                }

                pub var projectedValue: bool {
                    get { self.value == self.hi }
                }
            }

            pub struct AudioMixer {
                @Clamped(min: 0, max: 100)
                pub var volume: i64 = 50
            }

            pub fun main() -> i32 {
                var m = AudioMixer()
                let v0: i64 = m.volume
                let max0: bool = m.projected_volume
                m.volume = 150
                let v1: i64 = m.volume
                let max1: bool = m.projected_volume
                m.volume = -20
                let v2: i64 = m.volume
                if v0 == 50 && !max0 && v1 == 100 && max1 && v2 == 0 { 0 } else { 1 }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("4. Unified @Name freestanding macros (@expect, @file, @line) & user declarative macro definitions")
    func freestandingAndUserDeclarativeMacros() throws {
        let src = """
            safe mod test.w4_macros

            macro doubleSum(a, b) = ((a +% b) *% 2)

            pub fun main() -> i32 {
                let v: u64 = @doubleSum(10, 11)
                let ok: bool = @expect(v == 42)
                let ln: u64 = @line
                if ok && v == 42 && ln > 0 { 0 } else { 1 }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("5. @dynamicMemberLookup (Str & KeyPath), callAsFunction, @dynamicCallable & @resultBuilder")
    func dynamicAPIsAndResultBuilder() throws {
        let src = """
            safe mod test.w4_dynamic

            @dynamicMemberLookup
            pub struct EnvLookup {
                pub let base: i64
                pub fun subscriptDynamicMember(_ name: Str) -> i64 {
                    let firstByte: u8 = unsafe { UnsafeRawBuffer.stringByte(name, at: 0) }
                    self.base +% (firstByte == 112 ? 4 : 0)
                }
            }

            pub struct Point {
                pub let x: i64
                pub let y: i64
            }

            @dynamicMemberLookup
            pub struct Lens {
                pub let target: Point
            }

            pub struct Multiplier {
                pub let factor: i64
                pub fun callAsFunction(_ x: i64) -> i64 {
                    x *% self.factor
                }
            }

            @dynamicCallable
            pub struct Adder {
                pub let bias: i64
                pub fun dynamicallyCall(withArguments args: Span<i64>) -> i64 {
                    var acc: i64 = self.bias
                    for a in args { acc = acc +% a }
                    acc
                }
            }

            @resultBuilder
            pub struct SumBuilder {
                pub static fun buildBlock(_ parts: i64...) -> i64 {
                    var total: i64 = 0
                    for p in parts { total = total +% p }
                    total
                }
            }

            @SumBuilder
            pub fun totalScore() -> i64 {
                10
                20
                12
            }

            pub fun main() -> i32 {
                let env = EnvLookup(base: 38)
                let eVal: i64 = env.port
                let lens = Lens(target: Point(x: 15, y: 27))
                let lp: i64 = lens.x +% lens.y
                let mul = Multiplier(factor: 6)
                let mVal: i64 = mul(7)
                let add = Adder(bias: 2)
                let dVal: i64 = add(10, 15, 15)
                let bVal: i64 = totalScore()
                if eVal == 42 && lp == 42 && mVal == 42 && dVal == 42 && bVal == 42 { 0 } else { 1 }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("6. Tier-1 pure sandbox macro VM evaluates loops deterministically, blocks unsafe, and enforces fuel caps")
    func tier1SandboxVMAndFuelCaps() throws {
        let fnSrc = """
            safe mod test.w4_vm
            pub fun sumTo(_ n: i64) -> i64 {
                var acc: i64 = 0
                for i in 1..=n {
                    acc += i
                }
                acc
            }
            pub fun unsafeProbe() -> i64 {
                unsafe { 1 }
            }
            """
        let mod = try Parser.parse(fnSrc)
        let fns = mod.declarations.compactMap { d -> FunctionDecl? in
            if case .function(let f) = d { return f }
            return nil
        }
        let sumFn = try #require(fns.first { $0.name == "sumTo" })
        let unsafeFn = try #require(fns.first { $0.name == "unsafeProbe" })

        let r1 = try MacroSandboxVM.evaluate(function: sumFn, args: [.int(10)])
        #expect(r1 == .int(55))
        #expect(throws: MacroSandboxVM.VMError.fuelExhausted) {
            _ = try MacroSandboxVM.evaluate(
                function: sumFn,
                args: [.int(1_000)],
                limits: MacroSandboxVM.Limits(maxSteps: 50)
            )
        }
        #expect(throws: MacroSandboxVM.VMError.unsupportedOperation("unsafe blocks are forbidden inside pure macro VM"))
        {
            _ = try MacroSandboxVM.evaluate(function: unsafeFn, args: [])
        }
    }

    @Test(
        "7. Tier-0 @Equatable, @Hashable, @OptionSet, @CaseIterable + Tier-1 procedural `macro fun` & `@url` validation"
    )
    func synthesizedProtocolMacrosAndTier1ProceduralMacroFun() throws {
        let src = """
            safe mod test.w4_synth_and_tier1

            use al.std.core.ops

            @Hashable
            @Codable
            pub struct Coord {
                pub let x: i64
                pub let y: i64
            }

            @OptionSet
            pub struct NetFlags {
                pub let rawValue: u64
                pub static let tcp: NetFlags = NetFlags(rawValue: 1)
                pub static let tls: NetFlags = NetFlags(rawValue: 2)
                pub static let quic: NetFlags = NetFlags(rawValue: 4)
            }

            @CaseIterable
            pub enum TrafficLight {
                case red
                case amber
                case green
            }

            macro fun ctSumTo(_ n: i64) -> i64 {
                var acc: i64 = 0
                for i in 1..=n { acc += i }
                acc
            }

            pub fun main() -> i32
            spec { effects unsafe } {
                let a = Coord(x: 3, y: 4)
                let b = Coord(x: 3, y: 4)
                let c = Coord(x: 3, y: 5)
                var h1 = Hasher(k0: 1, k1: 2)
                a.hash(into: inout h1)
                var h2 = Hasher(k0: 1, k1: 2)
                b.hash(into: inout h2)
                let eqOk: bool = (a == b) && (a != c) && (h1.finalize() == h2.finalize())

                let both: NetFlags = NetFlags.tcp.union(NetFlags.tls)
                let flagsOk: bool = both.contains(NetFlags.tcp) && both.contains(NetFlags.tls)
                    && !both.contains(NetFlags.quic)
                    && both.subtracting(NetFlags.tls) == NetFlags.tcp

                let casesOk: bool = TrafficLight.allCasesCount() == 3
                let codableOk: bool = Coord.encodedFieldCount() == 2 && a.encodedByteCount() == 16
                let ctVal: i64 = @ctSumTo(9)
                let endpoint: Str = @url("https://aemi.studio/al")
                let firstByte: u8 = unsafe { UnsafeRawBuffer.stringByte(endpoint, at: 0) }
                if eqOk && flagsOk && casesOk && codableOk && ctVal == 45 && firstByte == 104 { 0 } else { 1 }
            }
            """
        let resolved = ModuleLoader.resolve(try Parser.parse(src))
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)

        let badUrlSrc = """
            safe mod test.w4_bad_url
            pub fun bad() -> Str { @url("not a valid url") }
            """
        let badChecked = Checker.check(try Parser.parse(badUrlSrc))
        #expect(!badChecked.isValid)
        #expect(badChecked.diagnostics.contains { $0.message.contains("@url invalid URL literal") })
    }

    @Test("8. Generic @propertyWrapper (@Boxed<T>), explicit KeyPath `lens[\\Point.x]` & MacroSandboxVM memoization")
    func genericPropertyWrapperKeyPathAndMemoization() throws {
        let src = """
            safe mod test.w4_p8b

            @propertyWrapper
            pub struct Boxed<T> {
                private var stored: T

                pub init(wrappedValue: T) {
                    Boxed<T>(stored: wrappedValue)
                }

                pub var wrappedValue: T {
                    get { self.stored }
                    set { self.stored = newValue }
                }

                pub var projectedValue: T {
                    get { self.stored }
                }
            }

            pub struct Holder {
                @Boxed<i64>
                pub var score: i64 = 40
            }

            pub struct Vec2 {
                pub let x: i64
                pub let y: i64
            }

            @dynamicMemberLookup
            pub struct Vec2Lens {
                pub let target: Vec2
            }

            macro fun ctDouble(_ n: i64) -> i64 { n *% 2 }

            pub fun main() -> i32 {
                var h = Holder()
                h.score = 42
                let proj: i64 = h.projected_score
                let lens = Vec2Lens(target: Vec2(x: 19, y: 23))
                let kpSum: i64 = lens[\\Vec2.x] +% lens[\\.y]
                let m1: i64 = @ctDouble(21)
                let m2: i64 = @ctDouble(21)
                if h.score == 42 && proj == 42 && kpSum == 42 && m1 == 42 && m2 == 42 { 0 } else { 1 }
            }
            """
        let beforeHits = MacroSandboxVM.cacheStats().hits
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
        #expect(
            MacroSandboxVM.cacheStats().hits > beforeHits,
            "expected second @ctDouble(21) to hit MacroSandboxVM memo cache"
        )
    }

    @Test(
        "9. Slice 9A Security: MacroSandboxVM Int64.min/-1 & memory caps, recursive macro bomb, @url smuggling & private KeyPath isolation"
    )
    func macroAndDynamicSecurityHardening() throws {
        // 1. Int64.min / -1 and Int64.min % -1 must throw .arithmeticOverflow (never SIGILL crash!).
        let divMinSrc = """
            safe mod test.s9a_div
            pub fun boom(_ a: i64, _ b: i64) -> i64 { a / b }
            """
        let divMod = try Parser.parse(divMinSrc)
        guard case .function(let divFn) = divMod.declarations.first else {
            Issue.record("expected function")
            return
        }
        #expect(throws: MacroSandboxVM.VMError.arithmeticOverflow("signed integer division overflow")) {
            _ = try MacroSandboxVM.evaluate(function: divFn, args: [.int(Int64.min), .int(-1)])
        }

        // 2. Oversized string argument (> 64 KiB) must be rejected by memoryLimitExceeded.
        let idSrc = """
            safe mod test.s9a_mem
            pub fun echo(_ s: Str) -> Str { s }
            """
        let idMod = try Parser.parse(idSrc)
        guard case .function(let idFn) = idMod.declarations.first else {
            Issue.record("expected function")
            return
        }
        let huge = String(repeating: "A", count: 70_000)
        do {
            _ = try MacroSandboxVM.evaluate(function: idFn, args: [.str(huge)])
            Issue.record("expected memoryLimitExceeded")
        } catch MacroSandboxVM.VMError.memoryLimitExceeded {
            // expected
        }

        // 3. Recursive declarative macro bomb must fail with expansion depth diagnostic (never stack overflow!).
        let bombSrc = """
            safe mod test.s9a_bomb
            macro a(x) = @b(x)
            macro b(x) = @a(x)
            pub fun main() -> i32 { @a(1) as i32 }
            """
        let bombChecked = Checker.check(try Parser.parse(bombSrc))
        #expect(!bombChecked.isValid)
        #expect(bombChecked.diagnostics.contains { $0.message.contains("maximum expansion depth") })

        // 4. @url rejects CRLF smuggling, userinfo '@', backslashes, and oversized URLs.
        for hostile in [
            "https://good.com@evil.com/path",
            "https://example.com/a\\r\\nX-Injected: 1",
            "https://example.com\\\\evil",
            "https://example.com/" + String(repeating: "a", count: 2100)
        ] {
            let uSrc = """
                safe mod test.s9a_url
                pub fun get() -> Str { @url("\(hostile)") }
                """
            let uChecked = Checker.check(try Parser.parse(uSrc))
            #expect(!uChecked.isValid, "hostile @url '\(hostile.prefix(40))' must be rejected")
            #expect(uChecked.diagnostics.contains { $0.message.contains("@url invalid URL literal") })
        }

        // 5. Cross-module private field access via KeyPath subscript `lens[\SecretBox.pin]` is blocked!
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-s9a-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        try """
        safe mod vault
        pub struct SecretBox {
            private let pin: i64
            pub let label: i64
            pub init(label: i64) { SecretBox(pin: 9999, label: label) }
        }
        """
        .write(to: tmpDir.appendingPathComponent("vault.al"), atomically: true, encoding: .utf8)
        let callerPath = tmpDir.appendingPathComponent("caller.al").path
        let callerSrc = """
            safe mod caller
            use vault
            @dynamicMemberLookup
            pub struct BoxLens { pub let target: SecretBox }
            pub fun leak() -> i64 {
                let lens = BoxLens(target: SecretBox(label: 1))
                lens[\\SecretBox.pin]
            }
            """
        let resolved = ModuleLoader.resolve(
            try Parser.parse(callerSrc),
            filePath: callerPath,
            searchRoots: [tmpDir.path]
        )
        let leakChecked = Checker.check(resolved)
        #expect(!leakChecked.isValid, "KeyPath subscript must not bypass cross-module private field visibility")
    }

    @Test("10. Slice 9E Convenience: native `h.$score` projected-value syntax & full readable `al expand` output")
    func nativeDollarProjectedValueAndPrettyExpand() throws {
        let src = """
            safe mod test.w4_p9e

            @propertyWrapper
            pub struct Boxed<T> {
                private var stored: T

                pub init(wrappedValue: T) {
                    Boxed<T>(stored: wrappedValue)
                }

                pub var wrappedValue: T {
                    get { self.stored }
                    set { self.stored = newValue }
                }

                pub var projectedValue: T {
                    get { self.stored }
                }
            }

            @Observable
            pub struct Counter {
                pub var count: i64 = 0
                @Boxed<i64>
                pub var score: i64 = 10
            }

            macro fun ctAnswer(_ n: i64) -> i64 { n *% 2 }

            pub fun main() -> i32 {
                var c = Counter()
                c.count = 1
                c.score = @ctAnswer(21)
                let viaDollar: i64 = c.$score
                if viaDollar == 42 && c.obs_revision > 0 { 0 } else { 1 }
            }
            """
        let parsed = try Parser.parse(src)
        var diags: [CheckDiagnostic] = []
        let expanded = Checker.expandMacros(in: parsed, diagnostics: &diags)
        #expect(diags.isEmpty, "expand diags: \(diags)")
        let pretty = MacroSandboxVM.renderExpandedSummary(expanded)
        #expect(pretty.contains("pub struct Counter"))
        #expect(pretty.contains("private var _score: Boxed<i64>"))
        #expect(pretty.contains("fun __get_projected_score"))
        #expect(pretty.contains("42"), "expected @ctAnswer(21) expanded to 42 in readable output:\n\(pretty)")

        let checked = Checker.check(parsed)
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }
}
