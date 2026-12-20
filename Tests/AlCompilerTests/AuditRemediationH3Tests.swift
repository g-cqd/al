internal import AlCheck
internal import AlEmitLLVM
internal import AlLex
internal import AlLink
internal import AlPackage
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("Security & Soundness Audit Remediation (H3: Concurrency, Actors, mut ABI, Guards, Cache & Tier-0/1)")
struct AuditRemediationH3Tests {
    @Test("H3 [M3]: Unawaited async let auto-joins on scope exit and early return (no stack use-after-return)")
    func asyncLetAutoJoinsOnScopeExitAndEarlyReturn() throws {
        let src = """
            mod test.asyncjoin
            pub async fun earlyExit(_ flag: bool) -> i32 {
                async let bg: i32 = 40 + 2
                if flag {
                    return 7
                }
                let v: i32 = await bg
                v
            }
            pub async fun main() -> i32 {
                let a: i32 = await earlyExit(true)
                let b: i32 = await earlyExit(false)
                if a == 7 && b == 42 { 0 } else { 1 }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked)
        let joinCount = ir.components(separatedBy: "call i32 @pthread_join(").count - 1
        #expect(joinCount >= 2, "expected auto-join on early return + await/exit, got \(joinCount)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("H3 [A2]: mut scalar & struct parameters pass by ptr noalias and mutate caller variables")
    func mutScalarAndStructParamABI() throws {
        let src = """
            mod test.mutabi
            pub struct Counter { pub var value: i32 }
            pub fun incScalar(x: inout i32, by delta: i32) {
                x += delta
            }
            pub fun bumpStruct(c: inout Counter) {
                c.value += 10
            }
            pub fun main() -> i32 {
                var n: i32 = 5
                incScalar(inout n, by: 37)
                var c: Counter = Counter(value: 32)
                bumpStruct(inout c)
                if n == 42 && c.value == 42 { 0 } else { 1 }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked, platform: .darwinArm64)
        #expect(ir.contains("define void @incScalar(ptr noalias nonnull nocapture %x, i32 noundef %delta)"))
        #expect(ir.contains("define void @bumpStruct(ptr noalias nonnull nocapture %c)"))
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("H3 [S1]: TaskGroup.run and async let reject capturing unsynchronized mutable outer var")
    func concurrentDataRaceCaptureRejected() throws {
        let taskGroupRace = """
            mod test.tgrace
            pub fun racy() -> i64 {
                var total: i64 = 0
                TaskGroup<u64>.run(workers: 4) { wid in
                    total += 1
                }
                total
            }
            """
        let tgChecked = Checker.check(try Parser.parse(taskGroupRace))
        #expect(!tgChecked.isValid)
        #expect(tgChecked.diagnostics.contains { $0.message.contains("data race") && $0.message.contains("total") })

        let asyncLetRace = """
            mod test.alrace
            pub async fun racyAsync() -> i64 {
                var shared: i64 = 0
                async let bg: i64 = {
                    shared += 1
                    shared
                }
                let v: i64 = await bg
                v
            }
            """
        let alChecked = Checker.check(try Parser.parse(asyncLetRace))
        #expect(!alChecked.isValid)
        #expect(alChecked.diagnostics.contains { $0.message.contains("data race") && $0.message.contains("shared") })
    }

    @Test("H3 [A3]: actor methods inherit actor isolation + lock and block external direct field access")
    func actorIsolationAndDirectFieldAccessBlocked() throws {
        let directFieldSrc = """
            mod test.actoriso
            pub actor Bank {
                pub var balance: i64
                pub mutating fun deposit(_ amount: i64) {
                    self.balance += amount
                }
            }
            pub fun steal(b: inout Bank) -> i64 {
                b.balance = 0
                b.balance
            }
            """
        let checked = Checker.check(try Parser.parse(directFieldSrc))
        #expect(!checked.isValid)
        #expect(
            checked.diagnostics.contains { $0.message.contains("actor-isolated") && $0.message.contains("mutated") }
        )
        #expect(checked.diagnostics.contains { $0.message.contains("actor-isolated") && $0.message.contains("read") })

        let validActorSrc = """
            mod test.actorok
            pub actor Vault {
                pub var balance: i64
                pub mutating fun add(_ n: i64) -> i64 {
                    self.balance += n
                    self.balance
                }
            }
            pub async fun useVault(v: inout Vault) -> i64 {
                await v.add(5)
            }
            """
        let validChecked = Checker.check(try Parser.parse(validActorSrc))
        #expect(validChecked.isValid, "unexpected errors: \(validChecked.diagnostics)")
        let ir = LLVMEmitter.emit(validChecked, platform: .darwinArm64)
        // Per-instance actor lock: locks `self.__al_actor_lock` via GEP instead of a global per-type lock!
        #expect(ir.contains("getelementptr inbounds %struct.Vault, ptr %self, i32 0, i32 1"))
        #expect(ir.contains("call void @os_unfair_lock_lock(ptr %alock_p"))

        let missingAwaitSrc = """
            mod test.actornoawait
            pub actor Vault {
                pub var balance: i64
                pub mutating fun add(_ n: i64) -> i64 {
                    self.balance += n
                    self.balance
                }
            }
            pub fun badCall(v: inout Vault) -> i64 {
                v.add(5)
            }
            """
        let badChecked = Checker.check(try Parser.parse(missingAwaitSrc))
        #expect(!badChecked.isValid)
        #expect(badChecked.diagnostics.contains { $0.message.contains("requires 'await'") })
    }

    @Test("H3 [R2]: switch if guards execute accurately, ??/T? rejected, RawBuf gated in proven")
    func switchGuardsAndUnimplementedSyntaxRejection() throws {
        let guardSrc = """
            mod test.swguard
            pub enum Event {
                case num(i32)
                case empty
            }
            pub fun classifyInt(_ x: i32, _ boost: bool) -> i32 {
                switch x {
                    case 1 if boost { 100 }
                    case 1 { 10 }
                    default { 0 }
                }
            }
            pub fun classifyEnum(_ e: Event) -> i32 {
                switch e {
                    case .num(v) if v > 10 { v * 2 }
                    case .num(v) { v + 1 }
                    case .empty { -1 }
                }
            }
            pub fun main() -> i32 {
                let a: i32 = classifyInt(1, true)
                let b: i32 = classifyInt(1, false)
                let c: i32 = classifyEnum(Event.num(20))
                let d: i32 = classifyEnum(Event.num(5))
                let e: i32 = classifyEnum(Event.empty)
                if a == 100 && b == 10 && c == 40 && d == 6 && e == -1 { 0 } else { 1 }
            }
            """
        let guardChecked = Checker.check(try Parser.parse(guardSrc))
        #expect(guardChecked.isValid, "unexpected errors: \(guardChecked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: guardChecked) == 0)

        let optChecked = Checker.check(
            try Parser.parse(
                """
                mod test.opt_support
                pub fun f(_ x: i32?) -> i32 { x ?? 0 }
                pub fun bad(_ x: i32) -> i32 { x ?? 0 }
                """
            )
        )
        #expect(!optChecked.isValid)
        #expect(!optChecked.diagnostics.contains { $0.functionName == "f" })
        #expect(
            optChecked.diagnostics.contains {
                $0.functionName == "bad" && $0.message.contains("operator '??' requires an optional left-hand operand")
            }
        )

        let provenRaw = Checker.check(
            try Parser.parse(
                """
                proven mod user.rawcheck
                pub fun leak(_ n: u64) -> u64 spec { ensures result == result } { UnsafeRawBuffer.alloc(bytes: n) }
                """
            )
        )
        #expect(!provenRaw.isValid)
        #expect(provenRaw.diagnostics.contains { $0.message.contains("requires 'effects unsafe'") })
    }

    @Test(
        "H3 [Security+A5]: BuildCache detects tampering/substitution, Lexer rejects >1MB strings, Observable >64 fields"
    )
    func cacheIntegrityLexerLimitAndObservableLimit() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-h3-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let cache = BuildCache(directoryPath: tmpDir.path)
        try cache.store(key: "keyA", artifact: Array("artifact-A".utf8))
        try cache.store(key: "keyB", artifact: Array("artifact-B".utf8))
        #expect(cache.lookup(key: "keyA") == Array("artifact-A".utf8))

        let pathA = tmpDir.appendingPathComponent("keyA.bin")
        let pathB = tmpDir.appendingPathComponent("keyB.bin")
        try Data(contentsOf: pathA).write(to: pathB)
        #expect(cache.lookup(key: "keyB") == nil)

        var bytesA = try Data(contentsOf: pathA)
        bytesA[bytesA.count - 1] ^= 0x01
        try bytesA.write(to: pathA)
        #expect(cache.lookup(key: "keyA") == nil)

        #expect(cache.lookup(key: "../etc/passwd") == nil)
        #expect(throws: PackageError.self) {
            try cache.store(key: "../evil", artifact: [1, 2, 3])
        }

        let hugeStr = "mod s\npub fun f() -> Str { \"" + String(repeating: "a", count: 1_048_600) + "\" }\n"
        let lexed = Lexer.lex(hugeStr)
        #expect(!lexed.diagnostics.isEmpty)
        #expect(lexed.diagnostics.contains { $0.message.contains("exceeds maximum 20-bit token length") })

        var obsFields = ""
        for i in 0 ..< 65 { obsFields += "    pub var f\(i): i32\n" }
        let obsSrc = "mod test.obs65\n@Observable\npub struct Huge {\n\(obsFields)}\n"
        let obsChecked = Checker.check(try Parser.parse(obsSrc))
        #expect(!obsChecked.isValid)
        #expect(obsChecked.diagnostics.contains { $0.message.contains("exceeding the 64-bit dirty-tracking limit") })
    }

    @Test("H3 [Research Tier-0/1]: Exact carry-chain tnum_add/tnum_sub & Pentagon symbolic bounds")
    func exactTnumAddSubAndPentagonDomain() {
        let aligned16 = AbstractBV(width: 64, lo: 0, hi: 0xFFF0, value: 0, mask: 0xFFF0)
        let added = aligned16.add(AbstractBV.constant(16, width: 64))
        #expect((added.mask & 0xF) == 0, "tnum_add must preserve low-4-bit alignment mask")
        #expect((added.value & 0xF) == 0, "tnum_add must preserve low-4-bit alignment value")
        #expect(added.lo == 16 && added.hi == 0x10000)

        let aligned8 = AbstractBV(width: 64, lo: 8, hi: 0x1008, value: 0, mask: 0x1FF8)
        let subbed = aligned8.sub(AbstractBV.constant(8, width: 64))
        #expect((subbed.mask & 0x7) == 0, "tnum_sub must preserve low-3-bit alignment")
        #expect(subbed.lo == 0 && subbed.hi == 0x1000)

        let proved = AbstractBV.tryProveFormula(
            decls: [
                "(declare-const i (_ BitVec 64))",
                "(declare-const a_len (_ BitVec 64))",
                "(declare-const b_len (_ BitVec 64))"
            ],
            assumptions: [
                "(assert (bvult i a_len))",
                "(assert (bvule a_len b_len))"
            ],
            formula: "(bvult i b_len)"
        )
        #expect(proved)

        let notProved = AbstractBV.tryProveFormula(
            decls: [
                "(declare-const i (_ BitVec 64))",
                "(declare-const a_len (_ BitVec 64))",
                "(declare-const b_len (_ BitVec 64))"
            ],
            assumptions: [
                "(assert (bvule i a_len))",
                "(assert (bvule a_len b_len))"
            ],
            formula: "(bvult i b_len)"
        )
        #expect(!notProved)
    }
}
