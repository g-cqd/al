/// Stateless ARMv8 / C++20 weak-memory execution graph types (GenMC, CAV 2021).
public enum WeakMemoryOrdering: Int, Sendable, Equatable, Comparable {
    case relaxed = 0
    case acquire = 1
    case release = 2
    case acqRel = 3
    case seqCst = 4

    public static func < (lhs: WeakMemoryOrdering, rhs: WeakMemoryOrdering) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var hasAcquire: Bool { self == .acquire || self == .acqRel || self == .seqCst }
    public var hasRelease: Bool { self == .release || self == .acqRel || self == .seqCst }
}

/// A single memory event in a weak-memory litmus thread.
public enum MemoryOp: Sendable, Equatable {
    case load(location: String, reg: String, ordering: WeakMemoryOrdering)
    case store(location: String, value: Int, ordering: WeakMemoryOrdering)
    case fence(ordering: WeakMemoryOrdering)
}

/// Complete specification of a multi-thread weak-memory litmus test.
public struct WeakMemoryProgram: Sendable, Equatable {
    public let name: String
    public let threads: [[MemoryOp]]

    public init(name: String, threads: [[MemoryOp]]) {
        self.name = name
        self.threads = threads
    }
}

/// Exploration report returned by `ARMv8WeakMemoryChecker.explore`.
public struct WeakMemoryReport: Sendable, Equatable {
    public let programName: String
    public let consistentExecutions: Int
    public let reachableOutcomes: Set<[String: Int]>

    public init(programName: String, consistentExecutions: Int, reachableOutcomes: Set<[String: Int]>) {
        self.programName = programName
        self.consistentExecutions = consistentExecutions
        self.reachableOutcomes = reachableOutcomes
    }
}
