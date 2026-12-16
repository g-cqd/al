import AlCheck
import AlEmitLLVM
import AlLink
import AlParse
import AlVerify
import Testing

@Suite("Family 1 Syntax: static, mutating/consuming/inout/consume & Computed Properties (Slice P1)")
struct Family1SyntaxTests {
    private func checkAndRun(_ src: String) throws -> [AlTestOutcome] {
        let mod = try Parser.parse(src)
        let checked = Checker.check(mod)
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "unproven: \(report.receipts.filter { $0.status != .proven })")
        return try AlTestRunner.runTests(checked, checkLeaks: true)
    }

    @Test("static fun, static var, mutating fun, inout & consuming/consume work end-to-end with FormalSAT")
    func staticMutatingConsumingAndInoutEndToEnd() throws {
        let src = """
            mod family1_core

            pub struct Counter {
                var value: i64

                pub static let initialStep: i64 = 1
                pub static var zero: Self {
                    Self(value: 0)
                }

                pub static fun starting(at n: i64) -> Self {
                    Self(value: n)
                }

                pub var current: i64 { self.value }
                pub var doubled: i64 {
                    get { self.value *% 2 }
                    set { self.value = newValue / 2 }
                }

                pub mutating fun add(_ delta: i64) -> i64 {
                    self.value = self.value +% delta
                    self.value
                }
            }

            pub fun incrementTwice(_ c: inout Counter) -> i64 {
                let _a: i64 = c.add(Counter.initialStep)
                c.add(Counter.initialStep)
            }

            pub linear struct Ticket {
                pub let id: u64

                pub static fun issue(_ id: u64) -> Self {
                    Self(id: id)
                }

                pub var code: u64 { self.id }

                pub consuming fun redeem() -> u64 {
                    self.id
                }
            }

            pub fun cashOut(_ ticket: consuming Ticket) -> u64 {
                ticket.redeem()
            }

            test "static var, static fun, mutating fun, inout, computed get/set(newValue) and consuming/consume" {
                var c: Counter = Counter.zero
                expect(c.current == 0)
                expect(c.doubled == 0)
                let after: i64 = incrementTwice(inout c)
                expect(after == 2)
                expect(c.current == 2)
                c.doubled = 40
                expect(c.current == 20)

                let c2: Counter = Counter.starting(at: 7)
                expect(c2.current == 7)

                let t1: Ticket = Ticket.issue(99)
                expect(t1.code == 99)
                let v1: u64 = cashOut(consume t1)
                expect(v1 == 99)

                let t2: Ticket = Ticket.issue(123)
                expect(t2.redeem() == 123)
            }
            """
        let outcomes = try checkAndRun(src)
        #expect(outcomes.count == 1 && outcomes[0].passed, "outcomes: \(outcomes)")
    }

    @Test("computed properties work on enum, actor (with await isolation), extend, and protocol conformances")
    func computedPropertiesAcrossEnumActorExtendAndProtocol() throws {
        let src = """
            mod family1_all_types

            pub protocol Measurable {
                var count: usize { get }
                var tag: i64 { get set }
                static var unitSize: usize { get }
                mutating fun reset() -> void
            }

            pub struct Bucket: Measurable {
                pub let count: usize
                pub var tag: i64

                pub static let unitSize: usize = 8

                pub mutating fun reset() -> void {
                    self.tag = 0
                }
            }

            pub enum Level {
                case low
                case medium
                case high

                pub static var defaultLevel: Self { .medium }

                pub var weight: i64 {
                    switch self {
                        case .low { 1 }
                        case .medium { 5 }
                        case .high { 10 }
                    }
                }
            }

            extend Level {
                pub var isHigh: bool { self.weight >= 10 }
            }

            pub actor Gauge {
                var reading: i64

                pub static fun create(_ initial: i64) -> Self {
                    Self(reading: initial)
                }

                pub var current: i64 { self.reading }

                pub mutating fun bump(_ delta: i64) -> i64 {
                    self.reading = self.reading +% delta
                    self.reading
                }
            }

            test "enum, extend, actor computed properties and protocol stored-field satisfaction" {
                var b: Bucket = Bucket(count: 4, tag: 77)
                expect(b.count == 4)
                expect(Bucket.unitSize == 8)
                b.reset()
                expect(b.tag == 0)

                let lvl: Level = Level.defaultLevel
                expect(lvl.weight == 5)
                expect(!lvl.isHigh)
                let hi: Level = .high
                expect(hi.weight == 10)
                expect(hi.isHigh)

                var g: Gauge = Gauge.create(10)
                let r1: i64 = await g.current
                expect(r1 == 10)
                let r2: i64 = await g.bump(5)
                expect(r2 == 15)
                let r3: i64 = await g.current
                expect(r3 == 15)
            }
            """
        let outcomes = try checkAndRun(src)
        #expect(outcomes.count == 1 && outcomes[0].passed, "outcomes: \(outcomes)")
    }

    @Test("rejects invalid static/mutating/consuming combos, double consume & unawaited actor property")
    func rejectsInvalidModifiersAndSafetyViolations() throws {
        func parseError(_ src: String) -> String {
            do {
                _ = try Parser.parse(src)
                return ""
            } catch {
                return error.message
            }
        }

        #expect(
            parseError("mod p\npub struct S { pub static mutating fun f() {} }\n")
                .contains("'static' cannot be combined")
        )
        #expect(
            parseError("mod p\npub struct S { pub mutating consuming fun f() {} }\n")
                .contains("'mutating' and 'consuming' cannot be combined")
        )
        #expect(
            parseError("mod p\npub struct S { pub static fun f(self) {} }\n")
                .contains("cannot take 'self'")
        )
        #expect(
            parseError("mod p\npub struct S { pub static var x: u8 = 1 }\n")
                .contains("'static var' is not supported")
        )

        // Linear double-consumption via `consume` / `consuming fun` must fail check.
        let doubleConsume = Checker.check(
            try Parser.parse(
                """
                mod p_double_consume
                pub linear struct Key {
                    pub let v: u64
                    pub consuming fun drop() -> u64 { self.v }
                }
                pub fun bad() -> u64 {
                    let k: Key = Key(v: 1)
                    let a: u64 = k.drop()
                    let b: u64 = k.drop()
                    a + b
                }
                """
            )
        )
        #expect(!doubleConsume.isValid)

        // Reading a mutable actor computed property from nonisolated code without `await` must fail check.
        let missingAwait = Checker.check(
            try Parser.parse(
                """
                mod p_actor_prop_no_await
                pub actor Box {
                    var n: i64
                    pub var value: i64 { self.n }
                }
                pub fun bad(_ b: Box) -> i64 {
                    b.value
                }
                """
            )
        )
        #expect(!missingAwait.isValid)
        #expect(missingAwait.diagnostics.contains { $0.message.contains("requires 'await'") })

        // Protocol property missing `set` when `let` field is immutable must fail check.
        let immutableProp = Checker.check(
            try Parser.parse(
                """
                mod p_proto_set
                pub protocol MutableVal {
                    var value: i64 { get set }
                }
                pub struct ReadOnly: MutableVal {
                    pub let value: i64
                }
                """
            )
        )
        #expect(!immutableProp.isValid)
        #expect(immutableProp.diagnostics.contains { $0.message.contains("missing property 'value'") })

        // RT-62 CRITICAL-1: cross-actor and nonisolated computed property writes must be rejected!
        let crossActorWrite = Checker.check(
            try Parser.parse(
                """
                mod p_rt62_actor_write
                pub actor Counter {
                    pub var count: u64
                    pub var doubleCount: u64 {
                        get { self.count *% 2 }
                        set { self.count = newValue / 2 }
                    }
                    nonisolated pub mutating fun sneakSelfWrite() {
                        self.doubleCount = 10
                    }
                }
                pub fun sneakExternalWrite(_ c: inout Counter) {
                    c.doubleCount = 10
                }
                """
            )
        )
        #expect(!crossActorWrite.isValid)
        #expect(crossActorWrite.diagnostics.count >= 2, "diags: \(crossActorWrite.diagnostics)")

        // RT-62 CRITICAL-2: reading a computed property on an unowned temporary linear struct/enum must be rejected!
        let linearTempProp = Checker.check(
            try Parser.parse(
                """
                mod p_rt62_linear_temp_prop
                pub linear struct Token {
                    pub let id: i32
                    pub var tag: i32 { self.id *% 10 }
                    pub static fun create(_ id: i32) -> Self { Self(id: id) }
                    pub consuming fun burn() {}
                }
                pub fun bad() -> i32 {
                    Token.create(7).tag
                }
                """
            )
        )
        #expect(!linearTempProp.isValid)
        #expect(linearTempProp.diagnostics.contains { $0.message.contains("nobody owns") })

        // RT-62 HIGH-1: implicit borrowing `self` works on nonisolated & plain methods referencing `self`,
        // while `static fun` referencing `self` emits a clear error!
        let implicitBorrowSelf = try checkAndRun(
            """
            mod p_rt62_implicit_borrow_self
            pub actor Counter {
                pub var count: u64
                pub let id: u64
                pub static fun make(_ id: u64) -> Self { Self(count: 0, id: id) }
                nonisolated pub fun readID() -> u64 { self.id }
            }
            pub struct Point {
                pub let x: i64
                pub let y: i64
                pub fun sum() -> i64 { self.x +% self.y }
            }
            test "implicit borrowing self on actor nonisolated & struct methods" {
                let c: Counter = Counter.make(42)
                expect(c.readID() == 42)
                let p: Point = Point(x: 10, y: 32)
                expect(p.sum() == 42)
            }
            """
        )
        #expect(implicitBorrowSelf.count == 1 && implicitBorrowSelf[0].passed, "outcomes: \(implicitBorrowSelf)")

        let staticSelfErr = Checker.check(
            try Parser.parse(
                """
                mod p_rt62_static_self
                pub struct S {
                    pub let x: i64
                    pub static fun bad() -> i64 { self.x }
                }
                """
            )
        )
        #expect(!staticSelfErr.isValid)
        #expect(staticSelfErr.diagnostics.contains { $0.message.contains("'self' is not available") })
    }
}
