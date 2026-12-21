internal import AlCheck
internal import AlEmitLLVM
internal import AlParse
internal import AlVerify
internal import Foundation

extension AlMutationEngine {
    /// Rule-coded safety diagnostics, or the checker's linearity / secrecy / effect / isolation errors.
    static func isSafetyDiagnostic(_ diag: CheckDiagnostic) -> Bool {
        if let code = diag.code { return safetyCodes.contains(code) }
        let lower = diag.message.lowercased()
        return safetyPhrases.contains { lower.contains($0) }
    }

    static let safetyCodes: Set<String> = ["heap-ownership", "span-escape", "linear-branch"]

    static let safetyPhrases = [
        "linear value", "linear synchronization handle", "'secret'", "secret value", "timing side-channel",
        "constant_time", "no_alloc", "no_recursion", "'sealed'", "exclusivity", "'untrusted'", "declassify"
    ]

    /// The declaration of `site`'s function in a checked (desugared) module: same name, at the same index when the
    /// checker kept the order, otherwise the first declaration of that name.
    static func checkedFunction(of site: AlMutationSite, in module: ModuleFile) -> FunctionDecl? {
        let parts = site.functionName.split(separator: ".", maxSplits: 1).map(String.init)
        let owner = parts.count == 2 ? parts[0] : nil
        let name = parts.last ?? site.functionName
        let indices = [site.declIndex] + Array(module.declarations.indices)
        for i in indices where i < module.declarations.count {
            switch module.declarations[i] {
                case .function(let fn) where owner == nil && fn.name == name:
                    return fn
                case .structDecl(let sd) where sd.name == owner:
                    if let m = sd.methods.first(where: { $0.name == name }) { return m }
                case .enumDecl(let ed) where ed.name == owner:
                    if let m = ed.methods.first(where: { $0.name == name }) { return m }
                default:
                    continue
            }
        }
        return nil
    }

    static func buildMutatedModule(site: AlMutationSite, in resolved: ModuleFile) -> ModuleFile {
        var decls = resolved.declarations
        guard site.declIndex < decls.count else { return resolved }
        switch decls[site.declIndex] {
            case .function:
                decls[site.declIndex] = .function(site.mutatedFunction)
            case .structDecl(let sd):
                if let mIdx = site.methodIndex, mIdx < sd.methods.count {
                    var methods = sd.methods
                    methods[mIdx] = site.mutatedFunction
                    decls[site.declIndex] = .structDecl(sd.replacingMethods(methods))
                }
            case .enumDecl(let ed):
                if let mIdx = site.methodIndex, mIdx < ed.methods.count {
                    var methods = ed.methods
                    methods[mIdx] = site.mutatedFunction
                    decls[site.declIndex] = .enumDecl(ed.replacingMethods(methods))
                }
            default:
                break
        }
        return ModuleFile(
            policy: resolved.policy,
            isSeam: resolved.isSeam,
            name: resolved.name,
            imports: resolved.imports,
            declarations: decls,
            syntax: resolved.syntax,
            localDeclStartIndex: resolved.localDeclStartIndex
        )
    }
}
