internal import AlCheck
internal import AlEmitArm64
internal import AlParse
internal import Testing

@Suite("Seam 2-Generation MAP_JIT Hot Reload & Layout Schema Diffing")
struct HotReloadAndSeamTests {
    @Test("HotReloadSchema detects identical vs changed struct layouts deterministically")
    func schemaFingerprintingAndDiff() throws {
        let s1 = Checker.check(try Parser.parse("proven seam mod s\npub struct P { let x: i32 }\n"))
        let s2 = Checker.check(try Parser.parse("proven seam mod s\npub struct P { let x: i32; let y: i64 }\n"))
        let h1 = HotReloadSchema.extract(from: s1)
        let h2 = HotReloadSchema.extract(from: s2)
        #expect(HotReloadSchema.diff(old: h1, new: h1) == .identical)
        #expect(HotReloadSchema.diff(old: h1, new: h2) == .requiresMigrateLens(changedStructs: ["P"]))
    }

    #if arch(arm64) && os(macOS)
        @Test("SeamDispatchTable performs 2-generation MAP_JIT hot reload, enforces migrate lenses & --freeze")
        func seamTwoGenHotReloadAndFreeze() throws {
            let gen0Src = """
                proven seam mod demo.seam
                pub struct State { let count: i32 }
                pub fun compute(_ a: i32, _ b: i32, _ c: i32) -> i32 {
                    a + b + c
                }
                """
            let gen1SameSchemaSrc = """
                proven seam mod demo.seam
                pub struct State { let count: i32 }
                pub fun compute(_ a: i32, _ b: i32, _ c: i32) -> i32 {
                    (a * 2) + b + c
                }
                """
            let gen2SchemaChangeSrc = """
                proven seam mod demo.seam
                pub struct State { let count: i32; let extra: i64 }
                pub fun compute(_ a: i32, _ b: i32, _ c: i32) -> i32 {
                    a + b + c
                }
                """

            let gen0Checked = Checker.check(try Parser.parse(gen0Src))
            let table = SeamDispatchTable()
            let r0 = try table.patch(checked: gen0Checked)
            #expect(r0.generation == 0)
            #expect(try table.callI32x3("compute", 10, 5, 2) == 17)

            let r1 = try table.patch(checked: Checker.check(try Parser.parse(gen1SameSchemaSrc)))
            #expect(r1.generation == 1)
            #expect(r1.compatibility == .identical)
            #expect(r1.patchMicros < 15_000)
            #expect(try table.callI32x3("compute", 10, 5, 2) == 27)

            let changedChecked = Checker.check(try Parser.parse(gen2SchemaChangeSrc))
            do {
                _ = try table.patch(checked: changedChecked, hasMigrateLens: false)
                Issue.record("expected schema change without migrate lens to fail")
            } catch {
                #expect(error.message.contains("State") && error.message.contains("migrate lens"))
            }
            let r2 = try table.patch(checked: changedChecked, hasMigrateLens: true)
            #expect(r2.generation == 0)
            #expect(r2.compatibility == .requiresMigrateLens(changedStructs: ["State"]))

            table.freeze()
            #expect(table.isFrozen)
            do {
                _ = try table.patch(checked: gen0Checked)
                Issue.record("expected frozen seam table to reject patch")
            } catch {
                #expect(error.message.contains("--freeze"))
            }
        }
    #endif
}
