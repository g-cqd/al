import AlCheck
import AlParse
import Foundation
import Testing

/// A `private` top-level function or constant is visible in its own module only, also after the module is
/// merged into an importer that declares the same name.
@Suite("Private module scope")
struct PrivateModuleScopeTests {
    @Test("A private top-level declaration neither collides with nor is replaced by an importer's")
    func privateDeclarationsStayInTheirModule() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-private-scope-\(UUID().uuidString)")
            .appendingPathComponent("xmod_priv")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory.deletingLastPathComponent()) }
        let other = """
            mod xmod_priv.other
            private let flag: bool = false
            private fun helper(_ x: i32) -> i32 { x +% 1 }
            pub fun fromOther() -> i32 {
                if flag { 10 } else { helper(19) }
            }
            """
        let main = """
            mod xmod_priv.main
            use xmod_priv.other
            pub let flag: bool = true
            pub fun helper(_ x: i32) -> i32 { x +% 100 }
            pub fun fromMain() -> i32 {
                if flag { helper(1) } else { 2 }
            }
            """
        try other.write(to: directory.appendingPathComponent("other.al"), atomically: true, encoding: .utf8)
        let mainPath = directory.appendingPathComponent("main.al")
        try main.write(to: mainPath, atomically: true, encoding: .utf8)
        let resolved = ModuleLoader.resolve(try Parser.parse(main), filePath: mainPath.path)
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "\(checked.diagnostics)")
        var bodies: [String: BlockExpr] = [:]
        for case .function(let function) in checked.module.declarations { bodies[function.name] = function.body }
        // Each module's condition was decided by its own constant, and calls its own helper.
        guard case .call(.ident(let otherCallee), _, _)? = bodies["fromOther"]?.trailingExpr,
            case .call(.ident(let mainCallee), _, _)? = bodies["fromMain"]?.trailingExpr
        else {
            Issue.record("both conditions should be decided: \(String(describing: bodies["fromOther"]))")
            return
        }
        #expect(mainCallee == "helper")
        #expect(otherCallee != "helper" && otherCallee.hasSuffix("helper"))
        #expect(bodies[otherCallee] != nil, "the imported module's private helper is kept under its scoped name")
    }
}
