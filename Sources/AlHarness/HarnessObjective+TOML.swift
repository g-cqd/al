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
        var b = ThresholdBuilder()
        for (k, v) in value.entries {
            try b.apply(key: k, value: v, targetID: id)
        }
        return b.build()
    }

    private struct ThresholdBuilder {
        var minPolicy = HarnessThresholds().minPolicy
        var minKill = HarnessThresholds().minMutationKillPercent
        var minSpecKill = HarnessThresholds().minSpecMutationKillPercent
        var maxSteps = HarnessThresholds().maxSolverStepsPerFn
        var maxUnsafe = HarnessThresholds().maxUnsafeSites
        var maxUnsafePerKloc = HarnessThresholds().maxUnsafePerKloc
        var maxNative = HarnessThresholds().maxNativeImports
        var maxWelchT = HarnessThresholds().maxCtWelchT
        var maxCompile = HarnessThresholds().maxCompileMs
        var minKlocPerSec = HarnessThresholds().minCompileKlocPerSec
        var maxBin = HarnessThresholds().maxBinaryBytes
        var maxRss = HarnessThresholds().maxRssBytes
        var maxP99 = HarnessThresholds().maxP99RegressionRatio
        var maxTailAmp = HarnessThresholds().maxTailAmplification
        var maxLoad = HarnessThresholds().maxLoadRatio
        var maxDeclines = HarnessThresholds().maxOptDeclines
        var allowNoise = HarnessThresholds().allowLoadNoiseOverride
        var requireRepro = HarnessThresholds().requireReproducibleBuild

        mutating func apply(key: String, value v: TOMLValue, targetID id: String) throws(HarnessError) {
            switch key {
                case "min_policy": minPolicy = v.string ?? minPolicy
                case "min_mutation_kill_percent": minKill = v.double ?? v.integer.map(Double.init) ?? minKill
                case "min_spec_mutation_kill_percent":
                    minSpecKill = v.double ?? v.integer.map(Double.init) ?? minSpecKill
                case "max_solver_steps_per_fn": maxSteps = v.integer.map(Int.init) ?? maxSteps
                case "max_unsafe_sites": maxUnsafe = v.integer.map(Int.init) ?? maxUnsafe
                case "max_unsafe_per_kloc":
                    maxUnsafePerKloc = v.double ?? v.integer.map(Double.init) ?? maxUnsafePerKloc
                case "max_native_imports": maxNative = v.integer.map(Int.init) ?? maxNative
                case "max_ct_welch_t": maxWelchT = v.double ?? v.integer.map(Double.init) ?? maxWelchT
                case "max_compile_ms": maxCompile = v.double ?? v.integer.map(Double.init) ?? maxCompile
                case "min_compile_kloc_per_sec": minKlocPerSec = v.double ?? v.integer.map(Double.init) ?? minKlocPerSec
                case "max_binary_bytes": maxBin = v.integer.map(Int.init) ?? maxBin
                case "max_rss_bytes": maxRss = v.integer.map(Int.init) ?? maxRss
                case "max_p99_regression_ratio": maxP99 = v.double ?? v.integer.map(Double.init) ?? maxP99
                case "max_tail_amplification": maxTailAmp = v.double ?? v.integer.map(Double.init) ?? maxTailAmp
                case "max_load_ratio": maxLoad = v.double ?? v.integer.map(Double.init) ?? maxLoad
                case "max_opt_declines": maxDeclines = v.integer.map(Int.init) ?? maxDeclines
                case "allow_load_noise_override": allowNoise = v.bool ?? allowNoise
                case "require_reproducible_build": requireRepro = v.bool ?? requireRepro
                default: throw HarnessError("unknown threshold key 'targets.\(id).thresholds.\(key)'")
            }
        }

        func build() -> HarnessThresholds {
            HarnessThresholds(
                minPolicy: minPolicy,
                minMutationKillPercent: minKill,
                minSpecMutationKillPercent: minSpecKill,
                maxSolverStepsPerFn: maxSteps,
                maxUnsafeSites: maxUnsafe,
                maxUnsafePerKloc: maxUnsafePerKloc,
                maxNativeImports: maxNative,
                maxCtWelchT: maxWelchT,
                maxCompileMs: maxCompile,
                minCompileKlocPerSec: minKlocPerSec,
                maxBinaryBytes: maxBin,
                maxRssBytes: maxRss,
                maxP99RegressionRatio: maxP99,
                maxTailAmplification: maxTailAmp,
                maxLoadRatio: maxLoad,
                maxOptDeclines: maxDeclines,
                allowLoadNoiseOverride: allowNoise,
                requireReproducibleBuild: requireRepro
            )
        }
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
