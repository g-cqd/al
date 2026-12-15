internal import AemiTOML
public import AlParse
internal import Foundation

public struct PackageError: Error, Sendable, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

public struct DependencySpec: Sendable, Equatable {
    public let name: String
    public let path: String
    public let minPolicy: SafetyPolicy
    public let allowedEffects: Set<String>

    public init(name: String, path: String, minPolicy: SafetyPolicy, allowedEffects: Set<String>) {
        self.name = name
        self.path = path
        self.minPolicy = minPolicy
        self.allowedEffects = allowedEffects
    }
}

/// Parsed `al.toml` package manifest with workspace members & capability-sandboxed dependency rules.
/// Powered by `AemiTOML` (full spec-compliant TOML 1.0 parser with strict key & section validation).
public struct PackageManifest: Sendable, Equatable {
    public let name: String
    public let version: String
    public let policy: SafetyPolicy
    public let dependencies: [DependencySpec]
    public let workspaceMembers: [String]

    public init(
        name: String,
        version: String,
        policy: SafetyPolicy,
        dependencies: [DependencySpec],
        workspaceMembers: [String] = []
    ) {
        self.name = name
        self.version = version
        self.policy = policy
        self.dependencies = dependencies
        self.workspaceMembers = workspaceMembers
    }

    public static func parse(_ toml: String) throws(PackageError) -> PackageManifest {
        let doc: TOMLDocument
        do {
            doc = try TOMLDocument(parsing: toml)
        } catch {
            throw PackageError("invalid al.toml syntax: \(error)")
        }

        var name = ""
        var version = "0.1.0"
        var policy: SafetyPolicy = .safe
        var deps: [DependencySpec] = []
        var workspaceMembers: [String] = []

        for (section, table) in doc.root.entries {
            guard table.kind == .table else {
                throw PackageError("unexpected top-level key '\(section)' in al.toml")
            }
            switch section {
                case "package":
                    let pkg = try parsePackageSection(table)
                    name = pkg.name
                    version = pkg.version
                    policy = pkg.policy
                case "dependencies":
                    for (depName, depVal) in table.entries {
                        deps.append(try parseDependency(name: depName, value: depVal))
                    }
                case "workspace":
                    workspaceMembers = try parseWorkspaceSection(table)
                default:
                    throw PackageError("unknown section '[\(section)]' in al.toml")
            }
        }

        guard !name.isEmpty else { throw PackageError("al.toml missing [package] name") }
        return PackageManifest(
            name: name,
            version: version,
            policy: policy,
            dependencies: deps,
            workspaceMembers: workspaceMembers
        )
    }

    /// Strictly validates a package or dependency identifier (`^[A-Za-z_][A-Za-z0-9_-]*$`, max 128 chars)
    /// to prevent path traversal (`..`, `/`, `\`, leading `.`) when emitting build artifacts.
    public static func isValidIdentifier(_ name: String) -> Bool {
        let bytes = Array(name.utf8)
        guard !bytes.isEmpty, bytes.count <= 128 else { return false }
        let first = bytes[0]
        let firstOK = (first >= 65 && first <= 90) || (first >= 97 && first <= 122) || first == 95
        guard firstOK else { return false }
        for b in bytes.dropFirst() {
            let ok =
                (b >= 65 && b <= 90) || (b >= 97 && b <= 122)
                || (b >= 48 && b <= 57) || b == 95 || b == 45
            if !ok { return false }
        }
        return true
    }

    private static func parsePackageSection(
        _ table: TOMLValue
    ) throws(PackageError) -> (name: String, version: String, policy: SafetyPolicy) {
        var name = ""
        var version = "0.1.0"
        var policy: SafetyPolicy = .safe
        for (key, val) in table.entries {
            switch key {
                case "name":
                    guard let s = val.string else { throw PackageError("[package].name must be a string") }
                    guard isValidIdentifier(s) else {
                        throw PackageError(
                            "invalid [package].name '\(s)': must match ^[A-Za-z_][A-Za-z0-9_-]*$ (no path separators or '..')"
                        )
                    }
                    name = s
                case "version":
                    guard let s = val.string else { throw PackageError("[package].version must be a string") }
                    version = s
                case "policy":
                    guard let s = val.string else { throw PackageError("[package].policy must be a string") }
                    policy = try parsePolicy(s)
                case "edition", "description", "license", "authors":
                    break
                default:
                    throw PackageError("unknown key '\(key)' in [package] section of al.toml")
            }
        }
        return (name, version, policy)
    }

    private static func parseWorkspaceSection(_ table: TOMLValue) throws(PackageError) -> [String] {
        var members: [String] = []
        for (key, val) in table.entries {
            guard key == "members" else {
                throw PackageError("unknown key '\(key)' in [workspace] section of al.toml")
            }
            guard val.kind == .array else {
                throw PackageError("[workspace].members must be an array of strings")
            }
            members = val.elements.compactMap(\.string).filter { !$0.isEmpty }
        }
        return members
    }

    private static func parseDependency(name: String, value: TOMLValue) throws(PackageError) -> DependencySpec {
        guard isValidIdentifier(name) else {
            throw PackageError(
                "invalid dependency name '\(name)': must match ^[A-Za-z_][A-Za-z0-9_-]*$"
            )
        }
        guard value.kind == .table else {
            throw PackageError("dependency '\(name)' must use inline table '{ path = \"...\", ... }'")
        }
        var path = ""
        var minPolicy: SafetyPolicy = .safe
        var allowed: Set<String> = ["total"]

        for (key, val) in value.entries {
            switch key {
                case "path":
                    guard let s = val.string else {
                        throw PackageError("dependency '\(name)' path must be a string")
                    }
                    path = s
                case "min_policy":
                    guard let s = val.string else {
                        throw PackageError("dependency '\(name)' min_policy must be a string")
                    }
                    minPolicy = try parsePolicy(s)
                case "allow_effects":
                    guard val.kind == .array else {
                        throw PackageError("dependency '\(name)' allow_effects must be an array of strings")
                    }
                    allowed = Set(val.elements.compactMap(\.string).filter { !$0.isEmpty })
                default:
                    throw PackageError("unknown key '\(key)' in dependency '\(name)' of al.toml")
            }
        }
        guard !path.isEmpty else { throw PackageError("dependency '\(name)' missing 'path'") }
        return DependencySpec(name: name, path: path, minPolicy: minPolicy, allowedEffects: allowed)
    }

    private static func parsePolicy(_ text: String) throws(PackageError) -> SafetyPolicy {
        switch text {
            case "draft": return .draft
            case "safe": return .safe
            case "proven": return .proven
            case "sealed": return .sealed
            default: throw PackageError("unknown safety policy '\(text)' in al.toml")
        }
    }
}
