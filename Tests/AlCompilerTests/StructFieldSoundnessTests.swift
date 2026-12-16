import AlCheck
import AlParse
import AlVerify
import Testing

/// Field bindings of struct values must never go stale: after a reassignment, a copy, a branch, a loop, a `mut`
/// argument, a `mut self` call or an inner block, a proof about `p.field` or `result.field` reflects the current
/// value. Every function named `…Lie` states something false and must be refuted; the others must prove.
@Suite("Verifier: struct field bindings are never stale", .serialized)
struct StructFieldSoundnessTests {
    private func verdicts(_ source: String) throws -> (proven: Set<String>, refuted: Set<String>) {
        let checked = Checker.check(try Parser.parse(source))
        #expect(checked.isValid, "\(checked.diagnostics)")
        let receipts = Verifier.verify(checked).receipts
        return (
            Set(receipts.filter { $0.status == .proven }.map(\.functionName)),
            Set(receipts.filter { $0.status != .proven }.map(\.functionName))
        )
    }

    @Test("Initializer results, inner blocks, reassignment, branches and loops")
    func initializerValues() throws {
        let source = """
            proven mod probe.r20
            pub struct Box {
                pub let x: u64
                pub init(_ x: u64)
                spec {
                    effects no_alloc, no_recursion
                } {
                    Self(x: x)
                }
            }
            pub fun makeTen() -> Box
            spec {
                effects no_alloc, no_recursion
            } {
                Box(10)
            }
            pub fun directLie(_ other: Box) -> Box
            spec {
                effects no_alloc, no_recursion
                ensures result.x == 10
            } {
                let _u: Box = { makeTen() }
                other
            }
            pub fun sneaky(_ other: Box) -> Box
            spec {
                effects no_alloc, no_recursion
            } {
                let _u: Box = { makeTen() }
                other
            }
            pub fun proveCallerLie() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                let b: Box = sneaky(Box(99))
                b.x
            }
            pub fun proveReassignLie() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                var p: Box = Box(10)
                p = Box(99)
                p.x
            }
            pub fun halfBranch(_ c: bool, _ other: Box) -> Box
            spec {
                effects no_alloc, no_recursion
                ensures result.x == 10
            } {
                if c { Box(10) } else { other }
            }
            pub fun loopLie(_ n: u64) -> u64
            spec {
                effects no_alloc, no_recursion
                requires n >= 1 && n <= 4
                ensures result == 10
            } {
                var p: Box = Box(10)
                for i in 0..n {
                    p = Box(99)
                }
                p.x
            }
            pub fun branchAssignLie(_ c: bool) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                var p: Box = Box(10)
                if c {
                    p = Box(99)
                }
                p.x
            }
            pub fun copyLie(_ other: Box) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                var p: Box = Box(10)
                p = other
                p.x
            }
            pub fun trueReassign() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 99
            } {
                var p: Box = Box(10)
                p = Box(99)
                p.x
            }
            pub fun trueCopy(_ other: Box) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == other.x
            } {
                var p: Box = Box(10)
                p = other
                p.x
            }
            pub fun trueHalf(_ c: bool, _ other: Box) -> Box
            spec {
                effects no_alloc, no_recursion
                ensures c ==> result.x == 10
                ensures !c ==> result.x == other.x
            } {
                if c { Box(10) } else { other }
            }
            pub fun trueBranchAssign(_ c: bool) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10 || result == 99
            } {
                var p: Box = Box(10)
                if c {
                    p = Box(99)
                }
                p.x
            }
            """
        let result = try verdicts(source)
        #expect(
            result.refuted == [
                "directLie", "proveCallerLie", "proveReassignLie", "halfBranch", "loopLie", "branchAssignLie", "copyLie"
            ],
            "refuted: \(result.refuted.sorted())"
        )
        #expect(result.proven.isSuperset(of: ["trueReassign", "trueCopy", "trueHalf", "trueBranchAssign", "sneaky"]))
    }

    @Test("mut arguments, mut self, swaps through the old fields, early returns, switch arms, local structs")
    func mutationAndControlFlow() throws {
        let source = """
            proven mod probe.r20b
            pub struct Pair {
                pub var a: u64
                pub var b: u64
                pub mutating fun bump()
                spec {
                    effects no_alloc, no_recursion
                } {
                    self.a = 99
                }
            }
            pub local struct Holder {
                pub var data: Span<u8>
                pub var n: u64
            }
            fun overwrite(p: inout Pair)
            spec {
                effects no_alloc, no_recursion
            } {
                p = Pair(a: 99, b: 99)
            }
            fun early(_ c: bool) -> Pair
            spec {
                effects no_alloc, no_recursion
            } {
                if c {
                    return Pair(a: 1, b: 1)
                }
                Pair(a: 2, b: 2)
            }
            pub fun mutArgLie() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                var p: Pair = Pair(a: 10, b: 10)
                overwrite(inout p)
                p.a
            }
            pub fun mutSelfLie() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                var p: Pair = Pair(a: 10, b: 10)
                p.bump()
                p.a
            }
            pub fun swapLie() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 1
            } {
                var p: Pair = Pair(a: 1, b: 2)
                p = Pair(a: p.b, b: p.a)
                p.a
            }
            pub fun swapTrue() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 2
            } {
                var p: Pair = Pair(a: 1, b: 2)
                p = Pair(a: p.b, b: p.a)
                p.a +% (p.b -% 1)
            }
            pub fun earlyLie(_ c: bool) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 2
            } {
                let p: Pair = early(c)
                p.a
            }
            pub fun holderLie(_ s: Span<u8>) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                var h: Holder = Holder(data: s, n: 10)
                h = Holder(data: s, n: 99)
                h.n
            }
            pub fun switchLie(_ k: u8, _ other: Pair) -> Pair
            spec {
                effects no_alloc, no_recursion
                ensures result.a == 1
            } {
                switch k {
                    case 0 { Pair(a: 1, b: 1) }
                    default { other }
                }
            }
            pub fun memberLie() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                var p: Pair = Pair(a: 10, b: 10)
                p.a = 99
                p.a
            }
            """
        let result = try verdicts(source)
        #expect(
            result.refuted == [
                "mutArgLie", "mutSelfLie", "swapLie", "earlyLie", "holderLie", "switchLie", "memberLie"
            ],
            "refuted: \(result.refuted.sorted())"
        )
        #expect(result.proven.contains("swapTrue"))
    }

    @Test("A mut struct argument changes only the fields its callee can write; nested mutating receivers are tracked")
    func frameAndNestedReceivers() throws {
        let source = """
            proven mod probe.r20c
            pub struct Cursor {
                pub var pos: u64
                pub var count: u64
            }
            pub struct Inner {
                pub var v: u64
                pub mutating fun bump()
                spec {
                    effects no_alloc, no_recursion
                } {
                    self.v = 99
                }
            }
            pub struct Outer {
                pub var inner: Inner
                pub var tag: u64
            }
            fun advance(c: inout Cursor)
            spec {
                effects no_alloc, no_recursion
            } {
                c.pos = c.pos +% 1
            }
            fun advanceTwice(c: inout Cursor)
            spec {
                effects no_alloc, no_recursion
            } {
                advance(inout c)
                advance(inout c)
            }
            fun advanceLoop(c: inout Cursor, _ n: u64)
            spec {
                effects no_alloc, no_recursion
                requires n <= 8
            } {
                for i in 0..n {
                    c.pos = c.pos +% 1
                }
            }
            pub fun frameTrue() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 7
            } {
                var c: Cursor = Cursor(pos: 0, count: 7)
                advanceTwice(inout c)
                advanceLoop(inout c, 3)
                c.count
            }
            pub fun frameLie() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 0
            } {
                var c: Cursor = Cursor(pos: 0, count: 7)
                advanceLoop(inout c, 3)
                c.pos
            }
            pub fun nestedLie() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 1
            } {
                var o: Outer = Outer(inner: Inner(v: 1), tag: 5)
                o.inner.bump()
                o.inner.v
            }
            """
        let result = try verdicts(source)
        #expect(result.refuted == ["frameLie", "nestedLie"], "refuted: \(result.refuted.sorted())")
        #expect(result.proven.contains("frameTrue"))
    }

    @Test("Struct values from if/switch/block/method right-hand sides, shadowing, and struct-typed field assignment")
    func controlFlowRightHandSides() throws {
        let source = """
            proven mod probe.r21
            pub struct Box {
                pub var x: u64
                pub init(_ x: u64)
                spec {
                    effects no_alloc, no_recursion
                } {
                    Self(x: x)
                }
                pub fun doubled() -> Box
                spec {
                    effects no_alloc, no_recursion
                } {
                    Box(self.x *% 2)
                }
            }
            pub struct Inner {
                pub var v: u64
            }
            pub struct Outer {
                pub var inner: Inner
                pub var tag: u64
            }
            pub fun ifAssignLie(_ c: bool) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                var p: Box = Box(10)
                p = if c { Box(99) } else { Box(88) }
                p.x
            }
            pub fun switchAssignLie(_ k: u64) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                var p: Box = Box(10)
                p = switch k {
                    case 0 { Box(99) }
                    default { Box(88) }
                }
                p.x
            }
            pub fun blockAssignLie() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                var p: Box = Box(10)
                p = { Box(99) }
                p.x
            }
            pub fun shadowLie(_ c: bool) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                let p: Box = Box(10)
                let q: u64 = {
                    let p: Box = if c { Box(99) } else { Box(88) }
                    p.x
                }
                q
            }
            pub fun untypedShadowLie(_ other: Box) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                let p: Box = Box(10)
                let q: u64 = {
                    let p = other
                    p.x
                }
                q
            }
            pub fun methodAssignLie() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                var p: Box = Box(10)
                p = p.doubled()
                p.x
            }
            pub fun nestedAssignLie() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 1
            } {
                var o: Outer = Outer(inner: Inner(v: 1), tag: 0)
                o.inner = Inner(v: 99)
                o.inner.v
            }
            pub fun resultPollutionLie(_ c: bool, _ other: Box) -> Box
            spec {
                effects no_alloc, no_recursion
                ensures result.x == 99
            } {
                var p: Box = Box(10)
                p = if c { Box(99) } else { Box(99) }
                other
            }
            pub fun ifAssignTrue(_ c: bool) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 99 || result == 88
            } {
                var p: Box = Box(10)
                p = if c { Box(99) } else { Box(88) }
                p.x
            }
            pub fun methodAssignTrue() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 20
            } {
                var p: Box = Box(10)
                p = p.doubled()
                p.x
            }
            pub fun nestedAssignTrue() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 99
            } {
                var o: Outer = Outer(inner: Inner(v: 1), tag: 0)
                o.inner = Inner(v: 99)
                o.inner.v
            }
            pub fun branchKeepsOld(_ c: bool) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 11 || result == 10
            } {
                var p: Box = Box(10)
                p = if c { Box(p.x + 1) } else { p }
                p.x
            }
            """
        let result = try verdicts(source)
        #expect(
            result.refuted == [
                "ifAssignLie", "switchAssignLie", "blockAssignLie", "shadowLie", "untypedShadowLie", "methodAssignLie",
                "nestedAssignLie", "resultPollutionLie"
            ],
            "refuted: \(result.refuted.sorted())"
        )
        #expect(
            result.proven.isSuperset(of: ["ifAssignTrue", "methodAssignTrue", "nestedAssignTrue", "branchKeepsOld"]),
            "proven: \(result.proven.sorted())"
        )
    }

    @Test("Nested struct fields, untyped ternary shadowing and enum payload bindings never keep an old value")
    func nestedFieldsAndPayloadBindings() throws {
        let source = """
            proven mod probe.r22
            pub struct Inner {
                pub var v: u64
            }
            pub struct Outer {
                pub var inner: Inner
            }
            pub enum Maybe {
                case none
                case some(u64)
            }
            pub enum MaybeInner {
                case none
                case some(Inner)
            }
            pub fun nestedIfLie(_ c: bool) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                var o: Outer = Outer(inner: Inner(v: 10))
                o.inner.v = 10
                o = if c { Outer(inner: Inner(v: 99)) } else { Outer(inner: Inner(v: 88)) }
                o.inner.v
            }
            pub fun nestedDirectLie() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                var o: Outer = Outer(inner: Inner(v: 10))
                o.inner.v = 10
                o = Outer(inner: Inner(v: 99))
                o.inner.v
            }
            pub fun nestedShadowLie(_ c: bool) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                var o: Outer = Outer(inner: Inner(v: 10))
                o.inner.v = 10
                let o: Outer = if c { Outer(inner: Inner(v: 99)) } else { Outer(inner: Inner(v: 88)) }
                o.inner.v
            }
            pub fun ternaryUntypedLie(_ c: bool) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                var p: Inner = Inner(v: 10)
                p.v = 10
                let p = c ? Inner(v: 99) : Inner(v: 88)
                p.v
            }
            pub fun nestedCopyLie(_ other: Outer) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                var o: Outer = Outer(inner: Inner(v: 10))
                o = other
                o.inner.v
            }
            pub fun payloadShadowLie(_ m: Maybe) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                let v: u64 = 10
                switch m {
                    case .some(let v) { v }
                    case .none { 10 }
                }
            }
            pub fun payloadStructShadowLie(_ m: MaybeInner) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                let p: Inner = Inner(v: 10)
                switch m {
                    case .some(let p) { p.v }
                    case .none { 10 }
                }
            }
            pub fun scalarShadowsStructLie(_ n: u64) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                let p: Inner = Inner(v: 10)
                let q: u64 = {
                    let p: Inner = Inner(v: n)
                    p.v
                }
                q
            }
            pub fun nestedDirectTrue() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 99
            } {
                var o: Outer = Outer(inner: Inner(v: 10))
                o = Outer(inner: Inner(v: 99))
                o.inner.v
            }
            pub fun nestedCopyTrue(_ other: Outer) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == other.inner.v
            } {
                var o: Outer = Outer(inner: Inner(v: 10))
                o = other
                o.inner.v
            }
            pub fun payloadOuterKept(_ m: Maybe) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 10
            } {
                let v: u64 = 10
                let seen: u64 = switch m {
                    case .some(let v) { v }
                    case .none { 0 }
                }
                v
            }
            pub fun nestedSwapTrue() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 7
            } {
                var o: Outer = Outer(inner: Inner(v: 6))
                o = Outer(inner: Inner(v: o.inner.v + 1))
                o.inner.v
            }
            """
        let result = try verdicts(source)
        // Not proven: refuted, or deferred (functions over nested-struct or enum-payload parameters).
        let lies: Set<String> = [
            "nestedIfLie", "nestedDirectLie", "nestedShadowLie", "ternaryUntypedLie", "nestedCopyLie",
            "payloadShadowLie", "payloadStructShadowLie", "scalarShadowsStructLie"
        ]
        #expect(result.proven.isDisjoint(with: lies), "falsely proven: \(result.proven.intersection(lies).sorted())")
        #expect(
            result.proven.isSuperset(of: ["nestedDirectTrue", "nestedSwapTrue"]),
            "proven: \(result.proven.sorted())"
        )
    }
}
