import AlCheck
import AlParse
import AlVerify
import Testing

extension StructFieldSoundnessTests {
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
