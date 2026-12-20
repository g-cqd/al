import Testing

@testable import AlCheck
@testable import AlEmitLLVM
@testable import AlLink
@testable import AlParse

@Suite("Wave 5: Semantic std/ Overhaul, Umbrella Module Imports & std/encoding/")
struct StdlibSemanticOverhaulWave5Tests {
    @Test(
        "1. Semantic umbrella imports (`use al.std.time`, `use al.std.core`, `use al.std.observation`, `use al.std.encoding.json`)"
    )
    func umbrellaImportsResolveAndRun() throws {
        let src = """
            safe mod test.w5_umbrellas

            use al.std.time
            use al.std.core
            use al.std.observation
            use al.std.encoding.json

            pub fun main() -> i32 {
                let d: CalendarDate = CalendarDate(year: 2026, month: 12, day: 20)
                let secs: i64 = ISO8601.minimumSeconds()
                let perms: FilePermissions = FilePermissions.read.union(FilePermissions.write)
                let n: u64 = 256
                let slabOk: bool = RegionSlab.slotByteOffset(slot: 2, slotBytes: 64, slotCount: 8, guardPageBytes: 4096) > 4096
                var tape: Span<u64> = Span<u64>(stack: 16)
                var stk: Span<u32> = Span<u32>(stack: 8)
                let srcJson: Str = "[1,2,3]"
                let jsonOk: bool = (JSONTape.parse(srcJson.utf8, length: 7, inout tape, inout stk, maxDepth: 8) & 1) == 0
                if d.isValid() && secs == -62167219200 && perms.contains(FilePermissions.read)
                    && n.isPowerOfTwo() && slabOk && jsonOk
                { 0 } else { 1 }
            }
            """
        let resolved = ModuleLoader.resolve(try Parser.parse(src))
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test(
        "2. Clean HTTP & Net facades (`use al.std.http`, `use al.std.http.wire`, `use al.std.net.sys`) resolve cleanly"
    )
    func httpAndNetFacadesResolve() throws {
        let src = """
            safe mod test.w5_facades

            use al.std.http.wire
            use al.std.net.sys
            use al.std.encoding.base64
            use al.std.encoding.protobuf

            pub fun main() -> i32 {
                let b64Len: usize = Base64.encodedLength(3)
                let protoMin: i64 = ProtoWKT.minTimestampSeconds
                if b64Len == 4 && protoMin == -62_135_596_800 && POSIXNet.sockStream == 1 { 0 } else { 1 }
            }
            """
        let resolved = ModuleLoader.resolve(try Parser.parse(src))
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }
}
