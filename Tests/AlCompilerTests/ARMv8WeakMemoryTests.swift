internal import AlVerify
internal import Testing

@Suite("GenMC-style ARMv8 weak-memory model checker for Atomic<T> litmus tests (t257)")
struct ARMv8WeakMemoryTests {
    @Test("Message Passing (MP): relaxed allows stale data (flag=1, data=0), release/acquire forbids it")
    func messagePassingRelaxedVsReleaseAcquire() {
        // Classic ARMv8 MP litmus test:
        //   T0: data = 1; flag = 1
        //   T1: r1 = flag; r2 = data
        let relaxedMP = WeakMemoryProgram(
            name: "MP-relaxed",
            threads: [
                [
                    .store(location: "data", value: 1, ordering: .relaxed),
                    .store(location: "flag", value: 1, ordering: .relaxed)
                ],
                [
                    .load(location: "flag", reg: "r1", ordering: .relaxed),
                    .load(location: "data", reg: "r2", ordering: .relaxed)
                ]
            ]
        )
        let relaxedReport = ARMv8WeakMemoryChecker.explore(relaxedMP)
        // Under ARMv8 relaxed ordering, seeing flag=1 and stale data=0 IS reachable!
        #expect(relaxedReport.reachableOutcomes.contains(["r1": 1, "r2": 0]))

        // Upgrading flag store to .release and flag load to .acquire (std/concurrency/atomic.al default!)
        // MUST forbid the stale outcome (r1=1, r2=0)!
        let acqRelMP = WeakMemoryProgram(
            name: "MP-release-acquire",
            threads: [
                [
                    .store(location: "data", value: 1, ordering: .relaxed),
                    .store(location: "flag", value: 1, ordering: .release)
                ],
                [
                    .load(location: "flag", reg: "r1", ordering: .acquire),
                    .load(location: "data", reg: "r2", ordering: .relaxed)
                ]
            ]
        )
        let acqRelReport = ARMv8WeakMemoryChecker.explore(acqRelMP)
        #expect(!acqRelReport.reachableOutcomes.contains(["r1": 1, "r2": 0]))
        #expect(acqRelReport.reachableOutcomes.contains(["r1": 1, "r2": 1]))
    }

    @Test("Store Buffering (SB): release/acquire allows (r1=0, r2=0) on ARMv8, seq_cst forbids it")
    func storeBufferingAcqRelVsSeqCst() {
        // Classic Dekker / Store Buffering litmus test:
        //   T0: x = 1; r1 = y
        //   T1: y = 1; r2 = x
        let acqRelSB = WeakMemoryProgram(
            name: "SB-acqrel",
            threads: [
                [
                    .store(location: "x", value: 1, ordering: .release),
                    .load(location: "y", reg: "r1", ordering: .acquire)
                ],
                [
                    .store(location: "y", value: 1, ordering: .release),
                    .load(location: "x", reg: "r2", ordering: .acquire)
                ]
            ]
        )
        let acqRelReport = ARMv8WeakMemoryChecker.explore(acqRelSB)
        // Even with release/acquire, SB allows both threads to observe 0!
        #expect(acqRelReport.reachableOutcomes.contains(["r1": 0, "r2": 0]))

        // Upgrading to .seqCst forbids (r1=0, r2=0)!
        let seqCstSB = WeakMemoryProgram(
            name: "SB-seqcst",
            threads: [
                [
                    .store(location: "x", value: 1, ordering: .seqCst),
                    .load(location: "y", reg: "r1", ordering: .seqCst)
                ],
                [
                    .store(location: "y", value: 1, ordering: .seqCst),
                    .load(location: "x", reg: "r2", ordering: .seqCst)
                ]
            ]
        )
        let seqCstReport = ARMv8WeakMemoryChecker.explore(seqCstSB)
        #expect(!seqCstReport.reachableOutcomes.contains(["r1": 0, "r2": 0]))
        #expect(seqCstReport.reachableOutcomes.contains(["r1": 1, "r2": 1]))
    }
}
