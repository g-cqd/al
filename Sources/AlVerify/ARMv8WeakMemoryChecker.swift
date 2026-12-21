internal import CAlBootstrap

/// GenMC-style stateless axiomatic model checker for ARMv8 / RC11 weak memory (CAV 2021).
///
/// Delegates execution-graph exploration (`po ∪ rf` no-thin-air, `hb = (po ∪ sw)+`, per-location
/// `CoWW`/`CoWR`/`CoRW`/`CoRR`, RMW atomicity, and RC11 `seq_cst` acyclicity) directly to the
/// pure-`al` implementation in `std/formal/weak_memory.al` compiled into `CAlBootstrap`.
public enum ARMv8WeakMemoryChecker {
    public static func explore(_ program: WeakMemoryProgram) -> WeakMemoryReport {
        var locations: [String] = []
        var locIndex: [String: UInt32] = [:]
        var regs: [String] = []
        var regIndex: [String: UInt32] = [:]

        for thread in program.threads {
            for op in thread {
                switch op {
                    case .load(let loc, let reg, _):
                        if locIndex[loc] == nil {
                            locIndex[loc] = UInt32(locations.count)
                            locations.append(loc)
                        }
                        if regIndex[reg] == nil {
                            regIndex[reg] = UInt32(regs.count)
                            regs.append(reg)
                        }
                    case .store(let loc, _, _):
                        if locIndex[loc] == nil {
                            locIndex[loc] = UInt32(locations.count)
                            locations.append(loc)
                        }
                    case .fence:
                        break
                }
            }
        }

        var flatEvents: [UInt32] = []
        for (tid, thread) in program.threads.enumerated() {
            for op in thread {
                switch op {
                    case .load(let loc, let reg, let ord):
                        flatEvents.append(contentsOf: [
                            UInt32(tid), 0, locIndex[loc] ?? 0, UInt32(ord.rawValue), 0, regIndex[reg] ?? 0
                        ])
                    case .store(let loc, let val, let ord):
                        flatEvents.append(contentsOf: [
                            UInt32(tid), 1, locIndex[loc] ?? 0, UInt32(ord.rawValue), UInt32(bitPattern: Int32(val)), 0
                        ])
                    case .fence(let ord):
                        flatEvents.append(contentsOf: [UInt32(tid), 2, 0, UInt32(ord.rawValue), 0, 0])
                }
            }
        }

        let numEvents = flatEvents.count / 6
        let numLocs = max(locations.count, 1)
        let numRegs = regs.count
        var outOutcomes = [UInt32](repeating: 0, count: max(numRegs * 256, 16))
        var outStats = [UInt32](repeating: 0, count: 4)

        _ = flatEvents.withUnsafeMutableBufferPointer { evBuf in
            outOutcomes.withUnsafeMutableBufferPointer { outBuf in
                outStats.withUnsafeMutableBufferPointer { stBuf in
                    al_weak_memory_explore(
                        al_span_u32(ptr: evBuf.baseAddress, count: evBuf.count),
                        numEvents,
                        numLocs,
                        numRegs,
                        al_span_u32(ptr: outBuf.baseAddress, count: outBuf.count),
                        al_span_u32(ptr: stBuf.baseAddress, count: stBuf.count)
                    )
                }
            }
        }

        let consistentCount = Int(outStats[0])
        let uniqueCount = Int(outStats[1])
        var outcomes: Set<[String: Int]> = []
        if numRegs > 0 {
            for row in 0 ..< uniqueCount {
                var map: [String: Int] = [:]
                for (rIdx, regName) in regs.enumerated() {
                    let raw = outOutcomes[row * numRegs + rIdx]
                    map[regName] = Int(Int32(bitPattern: raw))
                }
                outcomes.insert(map)
            }
        }
        return WeakMemoryReport(
            programName: program.name,
            consistentExecutions: consistentCount,
            reachableOutcomes: outcomes
        )
    }
}
