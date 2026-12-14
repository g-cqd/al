internal import AlCheck
internal import AlEmitLLVM
internal import AlEmitMetal
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("Red-Team Remediation Regression Suite (All 29 thread-6 Findings across SH-Prep 1&2, SH-2, SH-5, SH-6)")
struct RedTeamRemediationTests {
    @Test("CRITICAL-1 & 2: local struct blocks mut-param span escape & Span<u8>->Span<u64> element smuggling")
    func localStructBlocksEscapeAndElementSmuggling() throws {
        let uafSrc = """
            mod probe.p21
            pub local struct View { pub var buf: Span<u8> }
            pub fun poison(mut out: View) {
                var dead: Span<u8> = StackBuf.alloc(4)
                dead[0] = 77
                out.buf = dead
            }
            """
        let uafChecked = Checker.check(try Parser.parse(uafSrc))
        #expect(!uafChecked.isValid)
        #expect(uafChecked.diagnostics.contains { $0.message.contains("caller-owned 'mut' local struct") })

        let smuggleSrc = """
            mod probe.p14b
            pub local struct View { pub var buf: Span<u64> }
            pub fun main() -> i32 {
                var bytes: Span<u8> = StackBuf.alloc(4)
                var v: View = View(buf: bytes)
                v.buf[0] as i32
            }
            """
        let smuggleChecked = Checker.check(try Parser.parse(smuggleSrc))
        #expect(!smuggleChecked.isValid)
        #expect(
            smuggleChecked.diagnostics.contains { $0.message.contains("Span<u64>") && $0.message.contains("Span<u8>") }
        )
    }

    @Test(
        "CRITICAL-3 & 4: Actor per-instance lock is Linux-safe (no 40B OOB), reentrant per-instance, non-readonly self"
    )
    func actorPerInstanceLockSoundness() throws {
        let src = """
            mod probe.actor_sound
            pub actor Counter {
                pub var total: i64
                pub fun bump(mut self, _ n: i64) -> i64 { self.total += n; self.total }
                pub fun read(self) -> i64 { self.total }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let darwinIR = LLVMEmitter.emit(checked, platform: .darwinArm64)
        // Non-mut `read(self)` MUST NOT mark `%self` `readonly` since it mutates `__al_actor_lock`!
        #expect(darwinIR.contains("define i64 @Counter__read(ptr noalias %self)"))
        // Uses per-instance owner/depth fields rather than process-wide TLS `@__al_actor_depth_Counter`!
        #expect(!darwinIR.contains("@__al_actor_depth_Counter"))
        #expect(darwinIR.contains("load atomic i64, ptr %aown_p"))

        let linuxIR = LLVMEmitter.emit(checked, platform: .linuxX86_64)
        #expect(linuxIR.contains("cmpxchg ptr %alock_p"))
        #expect(!linuxIR.contains("pthread_mutex_lock"))
    }

    @Test(
        "CRITICAL-5 & MEDIUM-9: Nested member += verifies overflow in proven mod, traps at runtime & bumps observable"
    )
    func nestedMemberAssignOverflowAndObservable() throws {
        let ovfSrc = """
            proven mod probe.p20b
            pub struct Inner { pub var x: u8 }
            pub struct Outer { pub var inner: Inner }
            pub fun boom(_ a: u8, _ b: u8) -> u8
            spec { effects no_alloc, no_recursion } {
                var o: Outer = Outer(inner: Inner(x: a))
                o.inner.x += b
                o.inner.x
            }
            """
        let checked = Checker.check(try Parser.parse(ovfSrc))
        #expect(checked.isValid)
        // Verifier MUST reject unproven u8 overflow in nested member +=!
        let report = Verifier.verify(checked)
        #expect(!report.allProven, "unproven o.inner.x += b MUST fail FormalSAT")
        let safeSrc = """
            mod probe.p20b_safe
            pub struct Inner { pub var x: u8 }
            pub struct Outer { pub var inner: Inner }
            pub fun boom(_ a: u8, _ b: u8) -> u8 {
                var o: Outer = Outer(inner: Inner(x: a))
                o.inner.x += b
                o.inner.x
            }
            """
        let safeChecked = Checker.check(try Parser.parse(safeSrc))
        let ir = LLVMEmitter.emit(safeChecked)
        #expect(ir.contains("llvm.uadd.with.overflow.i8"))

        let obsSrc = """
            mod probe.obs_nested
            pub struct Inner { pub var x: i32 }
            pub observable struct Model {
                pub var inner: Inner
                pub var count: i32
            }
            pub fun main() -> i32 {
                var m: Model = Model(inner: Inner(x: 1), count: 0)
                let v0: u64 = m.__obs_version
                m.inner.x = 42
                if m.inner.x == 42 && m.__obs_version > v0 { 0 } else { 1 }
            }
            """
        let obsChecked = Checker.check(try Parser.parse(obsSrc))
        #expect(obsChecked.isValid, "unexpected errors: \(obsChecked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: obsChecked) == 0)
    }

    @Test("HIGH-6, 7 & 8: local struct concurrent capture, nested assign type mismatch, closure arity/return checks")
    func localStructCaptureNestedTypeAndClosureChecks() throws {
        let raceSrc = """
            mod probe.p30
            pub local struct View { pub var buf: Span<u8> }
            pub async fun race() -> u64 {
                var arr: Span<u8> = StackBuf.alloc(4)
                let v: View = View(buf: arr)
                async let a: u64 = v.buf[0] as u64
                arr[0] = 99
                await a
            }
            """
        let raceChecked = Checker.check(try Parser.parse(raceSrc))
        #expect(!raceChecked.isValid)
        #expect(raceChecked.diagnostics.contains { $0.message.contains("data race") })

        let badClosures = """
            mod probe.closures
            pub struct Inner { pub var x: i64 }
            pub struct Outer { pub var inner: Inner }
            pub fun apply(_ f: (u64) -> u64, _ x: u64) -> u64 { f(x) }
            pub fun badRet() -> u64 { return { x in x +% 1 } }
            pub fun badAll() -> u64 {
                var buf: Span<u8> = StackBuf.alloc(4)
                var o: Outer = Outer(inner: Inner(x: 1))
                o.inner.x = buf
                let f1: (u64) -> u64 = { x, y in x +% y }
                let f2: (u64) -> u64 = { x in x == 0 }
                apply({ x, y in x +% y }, 10)
            }
            """
        let bcChecked = Checker.check(try Parser.parse(badClosures))
        #expect(!bcChecked.isValid)
        #expect(bcChecked.diagnostics.contains { $0.message.contains("return from 'badRet'") })
        #expect(bcChecked.diagnostics.contains { $0.message.contains("o.inner.x") })
        #expect(bcChecked.diagnostics.contains { $0.message.contains("arity mismatch in binding 'f1'") })
        #expect(bcChecked.diagnostics.contains { $0.message.contains("return type of binding 'f2'") })
        #expect(bcChecked.diagnostics.contains { $0.message.contains("closure argument 1 of 'apply'") })
    }

    @Test(
        "SH-6 Red-Team: SSO .utf8 borrow-invalidation, rvalue leak, pushString NUL cap, movemask, Dictionary keys & rehash"
    )
    func sh6RedTeamFixes() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let ssoBad = """
            mod probe.sso_bad
            use al.std.text.string
            pub fun makeHeap() -> String { let s: String = "0123456789ABCDEFGH"; s }
            pub fun take(_ s: String) -> usize { s.count }
            pub fun badBorrowAfterAppend() -> u8 {
                var s: String = "0123456789ABCDEF"
                let v: Span<u8> = s.utf8
                s.append(33)
                v[8]
            }
            pub fun badBorrowAfterRelease() -> u8 {
                var s: String = "0123456789ABCDEFGH"
                let v: Span<u8> = s.utf8
                s.release()
                v[0]
            }
            pub fun badTempUtf8() -> u8 {
                let v: Span<u8> = makeHeap().utf8
                v[0]
            }
            pub fun badStrToString() -> usize { take("Hello") }
            pub fun badMovemask() -> u32 {
                let v: Simd4<u32> = Simd4<u32>.splat(1)
                v.movemask()
            }
            """
        let ssoMod = ModuleLoader.resolve(try Parser.parse(ssoBad), searchRoots: [root.path])
        let ssoChecked = Checker.check(ssoMod)
        #expect(!ssoChecked.isValid)
        #expect(
            ssoChecked.diagnostics.contains {
                $0.functionName == "badBorrowAfterAppend" && $0.message.contains("dangling span view")
            }
        )
        #expect(
            ssoChecked.diagnostics.contains {
                $0.functionName == "badBorrowAfterRelease" && $0.message.contains("dangling span view")
            }
        )
        #expect(
            ssoChecked.diagnostics.contains {
                $0.functionName == "badTempUtf8" && $0.message.contains("temporary linear")
            }
        )
        #expect(
            ssoChecked.diagnostics.contains {
                $0.functionName == "badStrToString" && $0.message.contains("string literal 'Str'")
            }
        )
        #expect(
            ssoChecked.diagnostics.contains { $0.functionName == "badMovemask" && $0.message.contains("Simd16<u8>") }
        )

        let badDict = """
            mod probe.bad_dict
            use al.std.collections.dictionary
            pub struct Key { pub let a: u64 }
            pub fun f() -> usize {
                var d1: Dictionary<Key, u64> = Dictionary<Key, u64>.empty()
                var d2: Dictionary<f64, u64> = Dictionary<f64, u64>.empty()
                d1.count + d2.count
            }
            """
        let bdMod = ModuleLoader.resolve(try Parser.parse(badDict), searchRoots: [root.path])
        let bdChecked = Checker.check(bdMod)
        #expect(!bdChecked.isValid)
        #expect(bdChecked.diagnostics.contains { $0.message.contains("Dictionary key type") })
    }

    @Test("SH-6 Red-Team (runtime): pushString NUL cap, Dictionary no spurious rehash & cuteXorSwizzle")
    func sh6RedTeamRuntimeFixes() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let runtimeOk = """
            mod probe.sh6_ok
            use al.std.text.string
            use al.std.collections.dictionary
            pub fun main() -> i32 {
                var s: String = "hi"
                do { try s.pushString("ab", count: 200) } catch { return 99 }
                var d: Dictionary<u64, u64> = Dictionary<u64, u64>.create(capacity: 16)
                for i in 0..13 { d[i as u64] = i as u64 }
                let capBefore: usize = d.capacity
                d[0] = 999
                if s.count == 4 && capBefore == 16 && d.capacity == 16 && d[0] == 999 { 0 } else { 1 }
            }
            """
        let okMod = ModuleLoader.resolve(try Parser.parse(runtimeOk), searchRoots: [root.path])
        let okChecked = Checker.check(okMod)
        #expect(okChecked.isValid, "unexpected errors: \(okChecked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: okChecked) == 0)

        for row in 0 ..< 16 {
            for col in 0 ..< 8 {
                let sw = AlEmitMetalContracts.cuteXorSwizzle(row: row, colChunk: col, mask: 7)
                #expect(AlEmitMetalContracts.cuteXorSwizzle(row: row, colChunk: sw, mask: 7) == col)
            }
        }
    }
}

@Suite("Red-Team Second-Order Bypass Regressions (RT-2)")
struct RedTeamSecondOrderTests {
    @Test(
        "RT-2 Bypasses: whole-struct local escape, .utf8 gen/alias/mut-arg, fnType param mismatch & embedded NUL String"
    )
    func secondOrderBypassRegressions() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let badSrc = """
            mod probe.rt2
            use al.std.text.string
            pub local struct View { pub var buf: Span<u8> }
            pub fun growIt(mut s: String) { s.append(33) }
            pub fun poisonWhole(mut out: View) {
                var dead: Span<u8> = StackBuf.alloc(4)
                out = View(buf: dead)
            }
            pub fun revalidateBypass() -> u8 {
                var s: String = "0123456789ABCDEF"
                let v1: Span<u8> = s.utf8
                s.append(33)
                let _v2: Span<u8> = s.utf8
                v1[8]
            }
            pub fun aliasBypass() -> u8 {
                var s: String = "0123456789ABCDEFGH"
                let v: Span<u8> = s.utf8
                let w: Span<u8> = v
                s.release()
                w[0]
            }
            pub fun mutArgBypass() -> u8 {
                var s: String = "0123456789ABCDEF"
                let v: Span<u8> = s.utf8
                growIt(mut s)
                v[8]
            }
            pub fun fnParamMismatch() -> u64 {
                let g: (Span<u8>) -> u64 = { s in s[0] as u64 }
                let f: (u64) -> u64 = g
                f(4096)
            }
            """
        let badMod = ModuleLoader.resolve(try Parser.parse(badSrc), searchRoots: [root.path])
        let checked = Checker.check(badMod)
        #expect(!checked.isValid)
        #expect(
            checked.diagnostics.contains { $0.functionName == "poisonWhole" && $0.message.contains("local struct") }
        )
        #expect(
            checked.diagnostics.contains {
                $0.functionName == "revalidateBypass" && $0.message.contains("dangling span view 'v1'")
            }
        )
        #expect(
            checked.diagnostics.contains {
                $0.functionName == "aliasBypass" && $0.message.contains("dangling span view 'w'")
            }
        )
        #expect(
            checked.diagnostics.contains {
                $0.functionName == "mutArgBypass" && $0.message.contains("dangling span view 'v'")
            }
        )
        #expect(
            checked.diagnostics.contains { $0.functionName == "fnParamMismatch" && $0.message.contains("parameter 1") }
        )

        // Embedded NUL literal preserves exact byte count (5, not 2!) via O(1) String.fromLiteralBytes:
        let nulSrc = """
            mod probe.nul_str
            use al.std.text.string
            pub fun main() -> i32 {
                let s: String = "ab\\0cd"
                if s.count == 5 && s[0] == 97 && s[2] == 0 && s[4] == 100 { 0 } else { 1 }
            }
            """
        let nulMod = ModuleLoader.resolve(try Parser.parse(nulSrc), searchRoots: [root.path])
        let nulChecked = Checker.check(nulMod)
        #expect(nulChecked.isValid, "unexpected errors: \(nulChecked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: nulChecked) == 0)
    }
}
