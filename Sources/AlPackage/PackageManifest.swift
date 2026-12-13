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
        var name = ""
        var version = "0.1.0"
        var policy: SafetyPolicy = .safe
        var deps: [DependencySpec] = []
        var workspaceMembers: [String] = []
        var section = ""

        for rawLine in toml.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = stripComment(String(rawLine)).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("[") && line.hasSuffix("]") {
                section = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                continue
            }
            guard let eqIdx = line.firstIndex(of: "=") else {
                throw PackageError("invalid al.toml line: '\(line)'")
            }
            let key = line[..<eqIdx].trimmingCharacters(in: .whitespaces)
            let val = line[line.index(after: eqIdx)...].trimmingCharacters(in: .whitespaces)

            if section == "package" {
                switch key {
                    case "name": name = unquote(val)
                    case "version": version = unquote(val)
                    case "policy": policy = try parsePolicy(unquote(val))
                    case "edition", "description", "license", "authors": break
                    default:
                        throw PackageError("unknown key '\(key)' in [package] section of al.toml")
                }
            } else if section == "dependencies" {
                deps.append(try parseDependency(name: key, inlineTable: val))
            } else if section == "workspace" {
                guard key == "members" else {
                    throw PackageError("unknown key '\(key)' in [workspace] section of al.toml")
                }
                workspaceMembers = parseOrderedStringArray(val)
            } else {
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

    private static func parseDependency(name: String, inlineTable: String) throws(PackageError) -> DependencySpec {
        guard inlineTable.hasPrefix("{") && inlineTable.hasSuffix("}") else {
            throw PackageError("dependency '\(name)' must use inline table '{ path = \"...\", ... }'")
        }
        let body = String(inlineTable.dropFirst().dropLast())
        var path = ""
        var minPolicy: SafetyPolicy = .safe
        var allowed: Set<String> = ["total"]

        for entry in splitTopLevel(body, by: ",") {
            guard let eqIdx = entry.firstIndex(of: "=") else { continue }
            let key = entry[..<eqIdx].trimmingCharacters(in: .whitespaces)
            let val = entry[entry.index(after: eqIdx)...].trimmingCharacters(in: .whitespaces)
            switch key {
                case "path": path = unquote(val)
                case "min_policy": minPolicy = try parsePolicy(unquote(val))
                case "allow_effects": allowed = parseStringArray(val)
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

    private static func parseStringArray(_ raw: String) -> Set<String> {
        Set(parseOrderedStringArray(raw))
    }

    private static func parseOrderedStringArray(_ raw: String) -> [String] {
        guard raw.hasPrefix("[") && raw.hasSuffix("]") else { return [] }
        let inner = String(raw.dropFirst().dropLast())
        return splitTopLevel(inner, by: ",").map { unquote($0) }.filter { !$0.isEmpty }
    }

    private static func splitTopLevel(_ text: String, by sep: Character) -> [String] {
        var result: [String] = []
        var cur = ""
        var bracketDepth = 0
        var inQuotes = false
        for ch in text {
            if ch == "\"" { inQuotes.toggle() }
            if !inQuotes {
                if ch == "[" { bracketDepth += 1 } else if ch == "]" { bracketDepth -= 1 }
                if ch == sep && bracketDepth == 0 {
                    result.append(cur.trimmingCharacters(in: .whitespaces))
                    cur = ""
                    continue
                }
            }
            cur.append(ch)
        }
        let tail = cur.trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty { result.append(tail) }
        return result
    }

    private static func stripComment(_ line: String) -> String {
        var inQuotes = false
        for idx in line.indices {
            if line[idx] == "\"" { inQuotes.toggle() }
            if line[idx] == "#" && !inQuotes { return String(line[..<idx]) }
        }
        return line
    }

    private static func unquote(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"") && trimmed.count >= 2 {
            return String(trimmed.dropFirst().dropLast())
        }
        return trimmed
    }
}
