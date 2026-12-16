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
            pub struct Holder {
                pub let v: i32
                pub fun usesPrivate(self) -> i32 {
                    if flag { 10 } else { helper(19) }
                }
                pub fun hidesIt(self, flag: bool) -> i32 {
                    if flag { 1 } else { 2 }
                }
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
        // A sibling method with a parameter of the same name changes nothing for the method that means the
        // private constant, and keeps its own parameter, with the label callers write.
        for case .structDecl(let holder) in checked.module.declarations where holder.name == "Holder" {
            let usesPrivate = holder.methods.first { $0.name == "usesPrivate" }
            let hidesIt = holder.methods.first { $0.name == "hidesIt" }
            #expect(usesPrivate?.body.trailingExpr == bodies["fromOther"]?.trailingExpr)
            guard case .ifExpr(.ident(let condition), _, _)? = hidesIt?.body.trailingExpr else {
                Issue.record("a parameter is a run-time value: its branch stays")
                continue
            }
            #expect(hidesIt?.params.contains { $0.name == condition && $0.externalLabel == "flag" } == true)
        }
    }

    /// A default value is expanded at the call site, where a private name of the declaring module means
    /// nothing. Reported where the function is declared, under the name the author wrote.
    @Test("A function other modules can call may not use a private name in a default value")
    func defaultValuesUseOnlyWhatCallersCan() throws {
        let source = """
            mod probe.defaults
            private fun helper() -> i32 { 42 }
            private let base: i32 = 7
            pub fun open() -> i32 { 1 }
            pub fun usesFunction(_ x: i32 = helper()) -> i32 { x }
            pub fun usesConstant(_ x: i32 = base) -> i32 { x }
            pub fun usesPublic(_ x: i32 = open()) -> i32 { x }
            pub fun usesParameter(_ base: i32, _ y: i32 = base) -> i32 { y }
            private fun inner(_ x: i32 = helper()) -> i32 { x }
            pub fun callsInner() -> i32 { inner() }
            pub struct Holder {
                pub let v: i32
                private static fun secret() -> i32 { 3 }
                pub fun method(self, _ x: i32 = Holder.secret()) -> i32 { x }
            }
            """
        let diagnostics = Checker.check(try Parser.parse(source)).diagnostics
        func reported(_ name: String) -> String? {
            diagnostics.first { $0.functionName == name && $0.message.contains("which is private") }?.message
        }
        #expect(reported("usesFunction")?.contains("uses 'helper'") == true, "\(diagnostics)")
        #expect(reported("usesConstant")?.contains("uses 'base'") == true, "\(diagnostics)")
        #expect(reported("Holder.method")?.contains("uses 'secret'") == true, "\(diagnostics)")
        for name in ["usesPublic", "usesParameter", "inner", "callsInner"] {
            #expect(reported(name) == nil, "\(name): \(diagnostics)")
        }
    }
}
