import AlMutate
import AlParse
import Testing

@Suite("Mutant source positions")
struct AlMutateLocationTests {
    private func sites(_ src: String) throws -> [String] {
        let plan = AlMutationPlanner.plan(
            resolvedModule: try Parser.parse(src),
            filePath: "loc.al",
            options: AlPlanOptions(tier: .experimental, subsumption: .none)
        )
        return plan.sites.map { "\($0.line):\($0.column) \($0.original)->\($0.replacement)" }.sorted()
    }

    @Test("Every mutant of one operator node sits on that node's token, in source order, past generics and spec")
    func exactOperatorPositions() throws {
        let found = try sites(
            """
            mod probe.loc
            pub fun f(_ a: u64, _ b: u64, _ c: u64) -> u64 {
                a +% b +% c
            }
            pub fun g(_ a: u64, _ b: u64) -> bool
            spec { ensures result == (a < b) } {
                let s: Span<u8> = Span<u8>(stack: 2)
                a < b && s.count < 0x3
            }
            pub fun h(_ a: u64) -> u64 { a << 2 }
            """
        )
        #expect(
            found == [
                "10:32 <<->>>",
                "10:35 2->3",
                "3:12 +%->+",
                "3:12 +%->-%",
                "3:7 +%->+",
                "3:7 +%->-%",
                "5:5 ensures[0]->(removed)",
                "8:11 &&->||",
                "8:22 <-><=",
                "8:24 3->4",
                "8:7 <-><="
            ],
            "got \(found)"
        )
    }

    @Test("Loop bodies, if statements, element writes and call arguments are mutated, each on its own token")
    func nestedCoverage() throws {
        let found = try sites(
            """
            mod probe.nested
            pub fun mix(_ xs: Span<u64>, out: inout Span<u64>) {
                for i in 0..xs.count {
                    if xs[i] > 7 { out[i] = xs[i] ^ 3 }
                }
            }
            """
        )
        #expect(found.contains("4:18 >->>="), "got \(found)")
        #expect(found.contains("4:39 ^->&"), "got \(found)")
        #expect(found.contains("4:41 3->4"), "got \(found)")
        #expect(found.contains("3:15 ..->..="), "got \(found)")
    }

    @Test("Past --max-per-function, sites are spread over the whole function and the overflow is counted")
    func capSpreadsAndCounts() throws {
        let src = """
            mod probe.cap
            pub fun many(_ a: u64) -> u64 {
                let b: u64 = a +% 1
                let c: u64 = b +% 2
                let d: u64 = c +% 3
                let e: u64 = d +% 4
                e +% 5
            }
            """
        let plan = AlMutationPlanner.plan(
            resolvedModule: try Parser.parse(src),
            filePath: "cap.al",
            options: AlPlanOptions(tier: .experimental, subsumption: .none, maxMutantsPerFunction: 3)
        )
        let lines = plan.sites.map(\.line)
        #expect(plan.sites.count == 3 && plan.truncatedCount > 0, "got \(plan.sites.count), \(plan.truncatedCount)")
        #expect(lines.min() == 3 && (lines.max() ?? 0) >= 6, "got lines \(lines)")
        #expect(plan.sites.map(\.siteIndex) == [1, 2, 3])
    }

    @Test("Mutants of functions using checker sugar (throw .case) compile in the schema and run against the tests")
    func schemaCompilesSugaredMutants() throws {
        let src = """
            mod probe.sugar_mutants
            pub enum E {
                case tooBig
            }
            pub fun check(_ x: u64) throws(E) -> u64 {
                if x > 10 { throw .tooBig }
                x +% 1
            }
            throws test "small" { try check(3) == 4 }
            test "big" {
                do {
                    let _v: u64 = try check(11)
                    false
                } catch _ {
                    true
                }
            }
            """
        let report = AlMutationEngine.runOnModule(
            try Parser.parse(src),
            filePath: "sugar.al",
            config: AlMutationRunConfig(oracle: .test, proveEquivalence: false)
        )
        #expect((report.unanalyzed ?? []).isEmpty, "got \(report.unanalyzed ?? [])")
        #expect(report.killedMutants > 0, "got \(report.outcomes.map { "\($0.verdict) \($0.detail ?? "")" })")
    }
}
