import AlCheck
import AlParse
import Foundation
import Testing

/// Non-`pub` fields of standard-library types are private to the standard library: other code cannot read them,
/// write them, or set them through memberwise construction, so it cannot forge a value that bypasses the type's
/// initializer and contract. Fields stay visible inside the standard library and between modules of one package.
@Suite("Field visibility across modules")
struct FieldVisibilityTests {
    private func diagnostics(_ source: String) throws -> [String] {
        let resolved = ModuleLoader.resolve(try Parser.parse(source), searchRoots: [TestSupport.repoRoot.path])
        return Checker.check(resolved).diagnostics.map(\.message)
    }

    @Test("Memberwise construction of a standard-library type with a hidden field is rejected")
    func forgingIsRejected() throws {
        let diags = try diagnostics(
            """
            mod probe.forge
            use al.std.core.units
            use al.std.io.file
            pub fun zeroPort() -> PortNumber {
                PortNumber(value: 0)
            }
            pub fun forgedDescriptor() -> i32 {
                let f: File = File(fd: 2)
                let raw: i32 = f.rawFileDescriptor()
                f.release()
                raw
            }
            """
        )
        #expect(diags.contains { $0.contains("cannot construct 'PortNumber' memberwise") }, "\(diags)")
        #expect(diags.contains { $0.contains("cannot construct 'File' memberwise") }, "\(diags)")
    }

    @Test("Reading or writing a hidden field is rejected, including from an extension and through Self")
    func accessIsRejected() throws {
        let diags = try diagnostics(
            """
            mod probe.read
            use al.std.core.units
            pub fun readPrivate() -> u16 {
                let p: PortNumber = 443
                p.value
            }
            extend PortNumber {
                pub static fun zero() -> PortNumber {
                    Self(value: 0)
                }
                pub fun leak() -> u16 {
                    self.value
                }
            }
            """
        )
        #expect(diags.filter { $0.contains("field 'PortNumber.value' is not public") }.count == 2, "\(diags)")
        #expect(diags.contains { $0.contains("cannot construct 'PortNumber' memberwise") }, "\(diags)")
    }

    @Test("Public fields, initializers and literal conformances stay usable")
    func publicSurfaceStillWorks() throws {
        let diags = try diagnostics(
            """
            mod probe.ok
            use al.std.core.units
            use al.std.time.civil
            pub fun port() -> PortNumber {
                443
            }
            pub fun year() -> i64 {
                let d: CivilDate = CivilDate(year: 2026, month: 5, day: 1)
                d.year
            }
            """
        )
        #expect(diags.isEmpty, "\(diags)")
    }
}
