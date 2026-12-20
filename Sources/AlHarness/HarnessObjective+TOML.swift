internal import AemiTOML
internal import Foundation

extension HarnessManifest {
    public static func parseTOML(_ toml: String) throws(HarnessError) -> HarnessManifest {
        let doc: TOMLDocument
        do {
            doc = try TOMLDocument(parsing: toml)
        } catch {
            throw HarnessError("invalid harness.toml syntax: \(error)")
        }
        var schemaVersion = 1
        var name = "al"
        var timeoutSeconds = 60
        var baselinePath: String?
        var targets: [HarnessTargetSpec] = []

        for (section, value) in doc.root.entries {
            switch section {
                case "harness":
                    let meta = try parseHarnessSection(value)
                    schemaVersion = meta.schema
                    name = meta.name
                    timeoutSeconds = meta.timeout
                    baselinePath = meta.baseline
                case "targets":
                    guard value.kind == .table else {
                        throw HarnessError("[targets] must be a table of target specs")
                    }
                    for (targetID, specVal) in value.entries.sorted(by: { $0.0 < $1.0 }) {
                        targets.append(try parseTargetSpec(id: targetID, value: specVal))
                    }
                default:
                    throw HarnessError("unknown top-level section '[\(section)]' in harness.toml")
            }
        }
        guard !targets.isEmpty else { throw HarnessError("harness.toml defines no targets") }
        return HarnessManifest(
            schemaVersion: schemaVersion,
            name: name,
            timeoutSeconds: timeoutSeconds,
            baselinePath: baselinePath,
            targets: targets
        )
    }

    private struct HarnessMeta {
        let schema: Int
        let name: String
        let timeout: Int
        let baseline: String?
    }

    private static func parseHarnessSection(_ value: TOMLValue) throws(HarnessError) -> HarnessMeta {
        guard value.kind == .table else { throw HarnessError("[harness] must be a table") }
        var schema = 1
        var name = "al"
        var timeout = 60
        var baseline: String?
        for (k, v) in value.entries {
            switch k {
                case "schema_version":
                    guard let n = v.integer, n >= 1 else {
                        throw HarnessError("harness.schema_version must be >= 1")
                    }
                    schema = Int(n)
                case "name":
                    guard let s = v.string, !s.isEmpty else { throw HarnessError("harness.name must be non-empty") }
                    name = s
                case "timeout_seconds":
                    guard let n = v.integer, n >= 1 else {
                        throw HarnessError("harness.timeout_seconds must be >= 1")
                    }
                    timeout = Int(n)
                case "baseline":
                    guard let s = v.string else { throw HarnessError("harness.baseline must be a string") }
                    baseline = s.isEmpty ? nil : s
                default:
                    throw HarnessError("unknown key 'harness.\(k)' in harness.toml")
            }
        }
        return HarnessMeta(schema: schema, name: name, timeout: timeout, baseline: baseline)
    }

    private static func parseTargetSpec(id: String, value: TOMLValue) throws(HarnessError) -> HarnessTargetSpec {
        guard value.kind == .table else { throw HarnessError("target '\(id)' must be a table") }
        var paths: [String] = []
        var axes: [HarnessAxis] = HarnessAxis.allCases
        var profiles: [HarnessProfile] = [.fast, .full]
        var allowlist: [String] = []
        var thresholds = HarnessThresholds()

        for (k, v) in value.entries {
            switch k {
                case "paths": paths = try parseStringArray(v, key: "\(id).paths")
                case "axes": axes = try parseAxes(v, id: id)
                case "profiles": profiles = try parseProfiles(v, id: id)
                case "unsafe_allowlist": allowlist = try parseStringArray(v, key: "\(id).unsafe_allowlist")
                case "thresholds": thresholds = try parseThresholds(v, id: id)
                default: throw HarnessError("unknown key 'targets.\(id).\(k)'")
            }
        }
        guard !paths.isEmpty else { throw HarnessError("target '\(id)' must declare at least one path") }
        return HarnessTargetSpec(
            id: id,
            paths: paths,
            axes: axes,
            profiles: profiles,
            unsafeAllowlist: allowlist,
            thresholds: thresholds
        )
    }

    private static func parseAxes(_ value: TOMLValue, id: String) throws(HarnessError) -> [HarnessAxis] {
        let raw = try parseStringArray(value, key: "\(id).axes")
        var out: [HarnessAxis] = []
        for item in raw {
            guard let axis = HarnessAxis(rawValue: item.uppercased()) else {
                throw HarnessError("invalid axis '\(item)' in target '\(id)' (expected A..F)")
            }
            out.append(axis)
        }
        return out
    }

    private static func parseProfiles(_ value: TOMLValue, id: String) throws(HarnessError) -> [HarnessProfile] {
        let raw = try parseStringArray(value, key: "\(id).profiles")
        var out: [HarnessProfile] = []
        for item in raw {
            guard let profile = HarnessProfile(rawValue: item.lowercased()) else {
                throw HarnessError("invalid profile '\(item)' in target '\(id)' (expected fast|full)")
            }
            out.append(profile)
        }
        return out
    }

    private static func parseThresholds(_ value: TOMLValue, id: String) throws(HarnessError) -> HarnessThresholds {
        guard value.kind == .table else { throw HarnessError("targets.\(id).thresholds must be a table") }
        let d = HarnessThresholds()
        var minPolicy = d.minPolicy
        var minKill = d.minMutationKillPercent
        var maxUnsafe = d.maxUnsafeSites
        var maxNative = d.maxNativeImports
        var maxCompile = d.maxCompileMs
        var maxBin = d.maxBinaryBytes
        var maxRss = d.maxRssBytes
        var maxP99 = d.maxP99RegressionRatio
        var maxLoad = d.maxLoadRatio
        var maxDeclines = d.maxOptDeclines
        var allowNoise = d.allowLoadNoiseOverride

        for (k, v) in value.entries {
            switch k {
                case "min_policy": minPolicy = v.string ?? minPolicy
                case "min_mutation_kill_percent": minKill = v.double ?? v.integer.map(Double.init) ?? minKill
                case "max_unsafe_sites": maxUnsafe = v.integer.map(Int.init) ?? maxUnsafe
                case "max_native_imports": maxNative = v.integer.map(Int.init) ?? maxNative
                case "max_compile_ms": maxCompile = v.double ?? v.integer.map(Double.init) ?? maxCompile
                case "max_binary_bytes": maxBin = v.integer.map(Int.init) ?? maxBin
                case "max_rss_bytes": maxRss = v.integer.map(Int.init) ?? maxRss
                case "max_p99_regression_ratio": maxP99 = v.double ?? v.integer.map(Double.init) ?? maxP99
                case "max_load_ratio": maxLoad = v.double ?? v.integer.map(Double.init) ?? maxLoad
                case "max_opt_declines": maxDeclines = v.integer.map(Int.init) ?? maxDeclines
                case "allow_load_noise_override": allowNoise = v.bool ?? allowNoise
                default: throw HarnessError("unknown threshold key 'targets.\(id).thresholds.\(k)'")
            }
        }
        return HarnessThresholds(
            minPolicy: minPolicy,
            minMutationKillPercent: minKill,
            maxUnsafeSites: maxUnsafe,
            maxNativeImports: maxNative,
            maxCompileMs: maxCompile,
            maxBinaryBytes: maxBin,
            maxRssBytes: maxRss,
            maxP99RegressionRatio: maxP99,
            maxLoadRatio: maxLoad,
            maxOptDeclines: maxDeclines,
            allowLoadNoiseOverride: allowNoise
        )
    }

    private static func parseStringArray(_ value: TOMLValue, key: String) throws(HarnessError) -> [String] {
        guard value.kind == .array else { throw HarnessError("'\(key)' must be an array of strings") }
        var out: [String] = []
        for elem in value.elements {
            guard let s = elem.string else { throw HarnessError("'\(key)' elements must be strings") }
            out.append(s)
        }
        return out
    }
}
