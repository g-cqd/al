internal import AemiJSON
internal import Foundation

/// Outcome of an individual check or axis.
public enum AxisStatus: String, Codable, Sendable, Equatable {
    case pass
    case fail
    case skipped
}

/// Severity of a diagnostic finding emitted by a harness check.
public enum FindingSeverity: String, Codable, Sendable, Equatable {
    case error
    case warning
    case note
}

/// Measured numeric evidence recorded by a check (always grounded in real tool/binary/profiler output).
public struct CheckMetric: Codable, Sendable, Equatable {
    public let name: String
    public let value: Double
    public let unit: String
    public let limit: Double?

    public init(name: String, value: Double, unit: String, limit: Double? = nil) {
        self.name = name
        self.value = value
        self.unit = unit
        self.limit = limit
    }
}

/// Structured, SARIF-compatible finding attached to a verdict.
public struct CheckFinding: Codable, Sendable, Equatable {
    public let ruleID: String
    public let severity: FindingSeverity
    public let file: String
    public let line: Int
    public let message: String

    public init(ruleID: String, severity: FindingSeverity, file: String, line: Int = 1, message: String) {
        self.ruleID = ruleID
        self.severity = severity
        self.file = file
        self.line = max(1, line)
        self.message = message
    }
}

/// Verdict for one `(axis, target, checkName)` execution.
public struct CheckVerdict: Codable, Sendable, Equatable {
    public let axis: HarnessAxis
    public let targetID: String
    public let checkName: String
    public let status: AxisStatus
    public let durationMs: Double
    public let summary: String
    public let metrics: [CheckMetric]
    public let findings: [CheckFinding]
    public let specHashes: [String: String]

    public init(
        axis: HarnessAxis,
        targetID: String,
        checkName: String,
        status: AxisStatus,
        durationMs: Double,
        summary: String,
        metrics: [CheckMetric] = [],
        findings: [CheckFinding] = [],
        specHashes: [String: String] = [:]
    ) {
        self.axis = axis
        self.targetID = targetID
        self.checkName = checkName
        self.status = status
        self.durationMs = durationMs
        self.summary = summary
        self.metrics = metrics
        self.findings = findings
        self.specHashes = specHashes
    }
}

/// Regression delta detected when comparing a run against a committed baseline JSON.
public struct BaselineDelta: Codable, Sendable, Equatable {
    public let targetID: String
    public let key: String
    public let baselineValue: String
    public let currentValue: String
    public let regressed: Bool
    public let detail: String

    public init(
        targetID: String,
        key: String,
        baselineValue: String,
        currentValue: String,
        regressed: Bool,
        detail: String
    ) {
        self.targetID = targetID
        self.key = key
        self.baselineValue = baselineValue
        self.currentValue = currentValue
        self.regressed = regressed
        self.detail = detail
    }
}

/// Host telemetry captured at harness run time (never report perf without load & hardware context).
public struct HostTelemetry: Codable, Sendable, Equatable {
    public let os: String
    public let arch: String
    public let coreCount: Int
    public let loadAvg1m: Double
    public let timestampUTC: String

    public init(os: String, arch: String, coreCount: Int, loadAvg1m: Double, timestampUTC: String) {
        self.os = os
        self.arch = arch
        self.coreCount = coreCount
        self.loadAvg1m = loadAvg1m
        self.timestampUTC = timestampUTC
    }
}

/// Complete deterministic scorecard returned by `HarnessRunner.run`.
public struct HarnessReport: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let manifestName: String
    public let profile: HarnessProfile
    public let host: HostTelemetry
    public let verdicts: [CheckVerdict]
    public let baselineDeltas: [BaselineDelta]
    public let totalDurationMs: Double

    public var allPassed: Bool {
        let verdictsOK = verdicts.allSatisfy { $0.status != .fail }
        let deltasOK = baselineDeltas.allSatisfy { !$0.regressed }
        return verdictsOK && deltasOK
    }

    public init(
        schemaVersion: Int = 1,
        manifestName: String,
        profile: HarnessProfile,
        host: HostTelemetry,
        verdicts: [CheckVerdict],
        baselineDeltas: [BaselineDelta] = [],
        totalDurationMs: Double
    ) {
        self.schemaVersion = schemaVersion
        self.manifestName = manifestName
        self.profile = profile
        self.host = host
        self.verdicts = verdicts
        self.baselineDeltas = baselineDeltas
        self.totalDurationMs = totalDurationMs
    }

    public static func loadBaseline(fromPath path: String) throws(HarnessError) -> HarnessReport {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            throw HarnessError("unable to read harness baseline at '\(path)'")
        }
        do {
            return try AemiJSON.JSONDecoder().decode(HarnessReport.self, from: data)
        } catch {
            throw HarnessError("invalid harness baseline JSON '\(path)': \(error)")
        }
    }

    /// Computes phase-separated spec-hash, status, and metric regression deltas against `baseline`.
    public static func diff(
        baseline: HarnessReport,
        current: [CheckVerdict],
        toleranceRatio: Double = 0.15
    ) -> [BaselineDelta] {
        var deltas: [BaselineDelta] = []
        let currMap = Dictionary(
            uniqueKeysWithValues: current.map { ("\($0.axis.rawValue)|\($0.targetID)|\($0.checkName)", $0) }
        )
        for baseV in baseline.verdicts {
            let key = "\(baseV.axis.rawValue)|\(baseV.targetID)|\(baseV.checkName)"
            guard let currV = currMap[key] else {
                if baseV.status == .pass {
                    deltas.append(
                        BaselineDelta(
                            targetID: baseV.targetID,
                            key: baseV.checkName,
                            baselineValue: "pass",
                            currentValue: "missing",
                            regressed: true,
                            detail: "previously passing check was dropped from run"
                        )
                    )
                }
                continue
            }
            if baseV.status == .pass && currV.status == .fail {
                deltas.append(
                    BaselineDelta(
                        targetID: baseV.targetID,
                        key: baseV.checkName,
                        baselineValue: "pass",
                        currentValue: "fail",
                        regressed: true,
                        detail: currV.summary
                    )
                )
            }
            appendSpecHashDeltas(baseV: baseV, currV: currV, into: &deltas)
            appendMetricDeltas(baseV: baseV, currV: currV, toleranceRatio: toleranceRatio, into: &deltas)
        }
        return deltas
    }

    private static func appendSpecHashDeltas(
        baseV: CheckVerdict,
        currV: CheckVerdict,
        into deltas: inout [BaselineDelta]
    ) {
        for (fnName, baseHash) in baseV.specHashes.sorted(by: { $0.key < $1.key }) {
            guard let currHash = currV.specHashes[fnName] else {
                deltas.append(
                    BaselineDelta(
                        targetID: baseV.targetID,
                        key: "spec_hash.\(fnName)",
                        baselineValue: String(baseHash.prefix(12)),
                        currentValue: "missing",
                        regressed: true,
                        detail: "verified function '\(fnName)' removed from receipt"
                    )
                )
                continue
            }
            if baseHash != currHash {
                deltas.append(
                    BaselineDelta(
                        targetID: baseV.targetID,
                        key: "spec_hash.\(fnName)",
                        baselineValue: String(baseHash.prefix(12)),
                        currentValue: String(currHash.prefix(12)),
                        regressed: true,
                        detail: "canonical SMT hash changed for '\(fnName)'"
                    )
                )
            }
        }
    }

    private static func appendMetricDeltas(
        baseV: CheckVerdict,
        currV: CheckVerdict,
        toleranceRatio: Double,
        into deltas: inout [BaselineDelta]
    ) {
        let currMetrics = Dictionary(uniqueKeysWithValues: currV.metrics.map { ($0.name, $0) })
        for bm in baseV.metrics where bm.value > 0 {
            guard let cm = currMetrics[bm.name] else { continue }
            let isLowerBetter = bm.unit != "%"
            let ratio = (cm.value - bm.value) / bm.value
            let regressed = isLowerBetter ? (ratio > toleranceRatio) : (ratio < -toleranceRatio)
            if regressed {
                deltas.append(
                    BaselineDelta(
                        targetID: baseV.targetID,
                        key: bm.name,
                        baselineValue: String(format: "%.4g %@", bm.value, bm.unit),
                        currentValue: String(format: "%.4g %@", cm.value, cm.unit),
                        regressed: true,
                        detail: String(
                            format: "delta %+.1f%% exceeds %.1f%% tolerance",
                            ratio * 100,
                            toleranceRatio * 100
                        )
                    )
                )
            }
        }
    }
}
