import AlCheck
import AlParse
import Testing

/// Memory-safety rules of the checker: heap-buffer ownership, non-escapable spans, duplicate
/// definitions and linear-value consistency across branches.
@Suite("Memory safety: heap ownership, non-escapable spans, duplicates, linear branches")
struct MemorySafetyTests {
    private func diagnostics(_ body: String) throws -> [String] {
        Checker.check(try Parser.parse("safe mod t.mem\n" + body)).diagnostics.map(\.message)
    }

    private func expectRejected(_ body: String, containing fragment: String) throws {
        let diags = try diagnostics(body)
        #expect(diags.contains { $0.contains(fragment) }, "expected '\(fragment)', got \(diags)")
    }

    private func expectAccepted(_ body: String) throws {
        let diags = try diagnostics(body)
        #expect(diags.isEmpty, "expected no diagnostics, got \(diags)")
    }

    @Test("Heap buffers: use after free, double free, leaks, wrong owner or deallocator are rejected")
    func heapOwnershipRejections() throws {
        let prelude =
            "fun apply(_ g: (u8) -> u8) -> u8 { g(1) }\n"
            + "pub fun f(_ c: bool, _ n: usize, p: inout Span<u8>) -> u8 {\n var h: Span<u8> = Span<u8>.allocate(count: 16)\n"
        let cases: [(String, String)] = [
            ("h.deallocate()\n h[0] }", "used after it is freed"),
            ("h.deallocate()\n h.deallocate()\n 0 }", "freed twice"),
            ("0 }", "not freed when the function returns"),
            ("if c { h.deallocate() }\n 0 }", "may not be freed when the function returns"),
            ("if c { return 1 }\n h.deallocate()\n 0 }", "not freed when the function returns"),
            ("h.deallocate()\n p.deallocate()\n 0 }", "'p' was not allocated on the heap"),
            ("let g: Span<u8> = h\n h.deallocate()\n g[0] }", "cannot be copied"),
            ("for i in 0..n { h.deallocate() }\n 0 }", "cannot be freed inside a loop"),
            ("defer { h.deallocate() }\n h.deallocate()\n 0 }", "freed twice"),
            ("let k: u8 = apply({ x in h[0] })\n h.deallocate()\n k }", "cannot be captured by a closure")
        ]
        for (tail, fragment) in cases {
            try expectRejected(prelude + " " + tail, containing: fragment)
        }
        try expectRejected(
            "pub fun g() { var m: Span<u64> = Span<u64>(mapped: 8)\n m.deallocate() }",
            containing: "matching call"
        )
        try expectRejected("pub fun g() -> usize { Span<u8>.allocate(count: 16).count }", containing: "must be bound")
    }

    @Test("Heap buffers: direct frees, defers, early-exit frees, loop-local buffers and mmap are accepted")
    func heapOwnershipAccepted() throws {
        try expectAccepted(
            """
            pub fun direct() -> u8 {
                var h: Span<u8> = Span<u8>.allocate(count: 16)
                h[0] = 7
                let v: u8 = h[0]
                h.deallocate()
                v
            }
            pub fun deferred(_ c: bool) -> u8 {
                var h: Span<u8> = Span<u8>.allocate(count: 16)
                defer { h.deallocate() }
                if c { return 1 }
                h[0]
            }
            pub fun early(_ c: bool) -> u8 {
                var h: Span<u8> = Span<u8>.allocate(count: 16)
                if c {
                    h.deallocate()
                    return 1
                }
                h.deallocate()
                0
            }
            pub fun per_iteration(_ n: usize) {
                for i in 0..n {
                    var t: Span<u8> = Span<u8>.allocate(count: 4)
                    defer { t.deallocate() }
                    t[0] = 1
                }
            }
            pub fun mapped() {
                var m: Span<u64> = Span<u64>(mapped: 8)
                m[0] = 1
            }
            """
        )
    }

    @Test("Spans cannot be returned or stored, including through generics and enum payloads")
    func spansDoNotEscape() throws {
        try expectRejected(
            "pub fun dangling() -> Span<u8> { var b: Span<u8> = Span<u8>(stack: 16)\n b }",
            containing: "cannot return Span<u8>"
        )
        try expectRejected("struct Holder { let s: Span<u8> }", containing: "field 'Holder.s'")
        try expectRejected("enum E { case some(Span<u8>) }", containing: "cannot carry Span<u8>")
        try expectRejected(
            """
            struct Box<T> { let v: T }
            pub fun keep(_ s: Span<u8>) -> u32 {
                let b: Box<Span<u8>> = Box<Span<u8>>(v: s)
                0
            }
            """,
            containing: "Box__Span__u8.v"
        )
    }

    @Test("Duplicate definitions are rejected; overloads with different parameters are not")
    func duplicateDefinitions() throws {
        try expectRejected(
            "fun helper() -> u32 { 1 }\nfun helper() -> u32 { 2 }\npub fun f() -> u32 { helper() }",
            containing: "defined more than once"
        )
        try expectRejected("struct A { let x: u32 }\nstruct A { let y: u32 }", containing: "defined 2 times")
        try expectAccepted(
            """
            fun area(w: u32) -> u32 { w }
            fun area(w: u32, h: u32) -> u32 { w * h }
            pub fun f() -> u32 { area(w: 2) + area(w: 2, h: 3) }
            """
        )
    }

    @Test("A linear value consumed on only one branch of an if without else is rejected")
    func linearBranchConsistency() throws {
        let leaky = """
            linear struct Token {
                let id: u32
                pub consuming fun burn() -> u32 { self.id }
            }
            pub fun maybe(_ c: bool) -> u32 {
                let t: Token = Token(id: 1)
                if c { let _: u32 = t.burn() }
                0
            }
            """
        try expectRejected(leaky, containing: "consumed on some 'if' branches but not others")
        try expectAccepted(
            """
            linear struct Token {
                let id: u32
                pub consuming fun burn() -> u32 { self.id }
            }
            pub fun early(_ c: bool) -> u32 {
                let t: Token = Token(id: 1)
                if c { return t.burn() }
                t.burn()
            }
            """
        )
    }

    @Test("Diagnostics map back to the line of the declaration, including overloaded functions")
    func diagnosticsHaveSourcePositions() throws {
        let src = """
            safe mod t.loc

            fun area(w: u32) -> u32 { w }
            fun area(w: u32, h: u32) -> u32 {
                var tmp: Span<u8> = Span<u8>.allocate(count: 4)
                w * h
            }

            pub fun leaky(_ c: bool) -> u8 {
                var h: Span<u8> = Span<u8>.allocate(count: 16)
                if c { h.deallocate() }
                0
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        let lines = checked.diagnostics.compactMap { diag in checked.location(of: diag).map { (diag.message, $0.line) }
        }
        #expect(lines.contains { $0.0.contains("'h'") && $0.1 == 9 }, "got \(lines)")
        #expect(lines.contains { $0.0.contains("'tmp'") && $0.1 == 4 }, "got \(lines)")
    }

    @Test("An outer buffer freed inside a loop is accepted on a path that then returns, rejected otherwise")
    func loopFreeThenReturn() throws {
        let src = """
            mod probe.loop_free
            pub fun leave(_ n: usize) -> usize {
                var b: Span<u8> = Span<u8>.allocate(count: 8)
                for i in 0..n {
                    if i == 3 {
                        b.deallocate()
                        return i
                    }
                }
                b.deallocate()
                0
            }
            pub fun again(_ n: usize) -> usize {
                var b: Span<u8> = Span<u8>.allocate(count: 8)
                for i in 0..n {
                    if i == 3 { b.deallocate() }
                }
                0
            }
            pub fun escape(_ n: usize) -> usize {
                var b: Span<u8> = Span<u8>.allocate(count: 8)
                for i in 0..n {
                    if i == 3 {
                        b.deallocate()
                        break
                    }
                }
                0
            }
            """
        let diags = Checker.check(try Parser.parse(src)).diagnostics
        let looped = Set(diags.filter { $0.message.contains("inside a loop") }.compactMap(\.functionName))
        #expect(looped == ["again", "escape"], "got \(diags.map(\.message))")
    }

    @Test("A slice of a heap buffer used after the buffer is freed is rejected, in functions and in tests")
    func sliceUseAfterFree() throws {
        let src = """
            mod probe.slice_uaf
            pub fun bad() -> u64 {
                var buf: Span<u64> = Span<u64>.allocate(count: 4)
                let win = buf[0..2]
                buf.deallocate()
                win[0]
            }
            pub fun fine() -> u64 {
                var buf: Span<u64> = Span<u64>.allocate(count: 4)
                buf[0] = 7
                let win = buf[0..2]
                let v: u64 = win[0]
                buf.deallocate()
                v
            }
            test "uaf in a test" {
                var buf: Span<u64> = Span<u64>.allocate(count: 4)
                let win = buf[1..4]
                buf.deallocate()
                win[0] == 0
            }
            """
        let diags = Checker.check(try Parser.parse(src)).diagnostics
        let flagged = Set(diags.filter { $0.message.contains("is used after") }.compactMap(\.functionName))
        #expect(flagged == ["bad", "test uaf in a test"], "got \(diags.map(\.message))")
    }

    @Test("Borrows through struct constructors, ternaries, blocks and reassignment are tracked; shadowing ends")
    func borrowsThroughExpressions() throws {
        let src = """
            mod probe.borrows
            pub local struct View { pub let s: Span<u8> }
            pub fun viaStruct() -> u8 {
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let v: View = View(s: buf[0..4])
                buf.deallocate()
                v.s[0]
            }
            pub fun viaTernary() -> u8 {
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let alias: Span<u8> = true ? buf : buf
                buf.deallocate()
                alias[0]
            }
            pub fun viaBlock() -> u8 {
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let win: Span<u8> = { buf[0..4] }
                buf.deallocate()
                win[0]
            }
            pub fun viaBranchAssignment(_ c: bool) -> u8 {
                var dummy: Span<u8> = Span<u8>(stack: 4)
                var win: Span<u8> = dummy
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                if c { win = buf[0..4] } else { win = dummy }
                buf.deallocate()
                win[0]
            }
            pub fun shadowEnds() -> u64 {
                var win: u64 = 42
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                if true {
                    let win: Span<u8> = buf[0..4]
                    let _x: u8 = win[0]
                }
                buf.deallocate()
                win
            }
            pub fun metadataIsNotABorrow() -> u64 {
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let n: usize = buf.count
                buf.deallocate()
                n as u64
            }
            """
        let diags = Checker.check(try Parser.parse(src)).diagnostics
        let flagged = Set(diags.filter { $0.message.contains("is used after") }.compactMap(\.functionName))
        #expect(
            flagged == ["viaStruct", "viaTernary", "viaBlock", "viaBranchAssignment"],
            "got \(diags.map { "\($0.functionName ?? ""): \($0.message)" })"
        )
    }

    @Test("Closures cannot capture heap borrows or smuggle them into outer locals across free")
    func closureCannotCaptureOrSmuggleHeapBorrow() throws {
        let src = """
            mod probe.closure_borrow
            pub local struct View { pub var s: Span<u8> }
            fun run(_ f: (u64) -> u64) -> u64 { f(0) }
            pub fun viaClosureBorrow() -> u8 {
                var dummy: Span<u8> = Span<u8>(stack: 4)
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let w: Span<u8> = buf[0..4]
                let v: View = {
                    var tmp: View = View(s: dummy)
                    let _r: u64 = run({ _val in
                        tmp = View(s: w)
                        0
                    })
                    tmp
                }
                buf.deallocate()
                v.s[0]
            }
            """
        let diags = Checker.check(try Parser.parse(src)).diagnostics.map(\.message)
        #expect(diags.contains { $0.contains("cannot be captured by a closure") }, "got \(diags)")
        #expect(diags.contains { $0.contains("is used after") }, "got \(diags)")

        // A closure parameter that merely shadows an outer heap borrow is NOT a capture.
        let shadowedSrc = """
            mod probe.closure_shadow
            pub fun shadowParam() -> u64 {
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let w: Span<u8> = buf[0..4]
                let f: (u64) -> u64 = { w in w +% 1 }
                let r: u64 = f(w[0] as u64)
                buf.deallocate()
                r
            }
            """
        let shadowDiags = Checker.check(try Parser.parse(shadowedSrc)).diagnostics
        #expect(shadowDiags.isEmpty, "unexpected diagnostics: \(shadowDiags)")
    }
}
