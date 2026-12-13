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
                let s: Span<u8> = StackBuf.alloc(2)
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
}
