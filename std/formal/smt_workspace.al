/// Reusable Scratch Arena for Batch `QF_ABV` + `EUF` SMT Solving (`proven mod`, zero per-query `calloc`/`free`).
///
/// `SmtSolver.checkScript` allocates ~13.5 MiB of scratch slabs (`cnf`, `bitPool`, `rupBuf`, `nodes`, `argsPool`,
/// `syms`, `symVal`, `asserts`) on every call. In batch verification (`al verify`, `al cert-llvm`, `al cert-arm64`,
/// differential fuzzing), allocating the 3 large slabs (`bitPool`, `cnf`, `rupBuf` = `12 MiB`) once and reusing
/// them across queries via [[SmtSolver.checkScriptWithSlabs]] eliminates repeated `calloc`/`munmap` syscalls and
/// zero-page faults while staying strictly compliant with `inout` exclusivity and parameter-count hygiene.
///
/// ```al
/// var cnf = Span<u32>(heap: SmtWorkspace.cnfCap)
/// var bitPool = Span<u32>(heap: SmtWorkspace.bitPoolCap)
/// expect(SmtWorkspace.hasMinCapacities(cnfCap: cnf.count, bitPoolCap: bitPool.count, rupCap: SmtWorkspace.rupCap, certifyRup: true))
/// cnf.deallocate()
/// bitPool.deallocate()
/// ```
proven mod al.std.formal.smt_workspace

use al.std.core.ops

/// Canonical slab dimensions and telemetry descriptor for reusable batch SMT workspaces.
pub struct SmtWorkspace: Equatable, Hashable, Sendable {
    /// Required bit-vector literal pool length (`524_288` `u32` = `2 MiB`).
    pub static let bitPoolCap: usize = 524_288
    /// Required CNF clause arena length (`2_097_152` `u32` = `8 MiB`).
    pub static let cnfCap: usize = 2_097_152
    /// Required RUP proof buffer length when `certifyRup == true` (`524_288` `u32` = `2 MiB`).
    pub static let rupCap: usize = 524_288

    /// Number of queries served across reusable slabs.
    pub var queriesServed: u64
    /// Cumulative CNF words emitted across reused queries.
    pub var totalCnfWords: u64

    /// Creates a fresh telemetry tracker for a reusable SMT workspace.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub init()
    spec {
        effects no_alloc, no_recursion
        ensures result.queriesServed == 0 && result.totalCnfWords == 0
    } {
        SmtWorkspace(queriesServed: 0, totalCnfWords: 0)
    }

    /// Validates that caller-owned reusable slabs (`bitPool`, `cnf`, `rupBuf`) meet minimum required sizes.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hasMinCapacities(cnfCap: usize, bitPoolCap: usize, rupCap: usize, certifyRup: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        if cnfCap < SmtWorkspace.cnfCap || bitPoolCap < SmtWorkspace.bitPoolCap {
            return false
        }
        !certifyRup || rupCap >= SmtWorkspace.rupCap
    }
}

#assert(reflect.sizeOf(SmtWorkspace) == 16)
#assert(reflect.alignOf(SmtWorkspace) == 8)
#assert(reflect.isValueType(SmtWorkspace))
#assert(!reflect.isLinear(SmtWorkspace))

suite "al.std.formal.smt_workspace — Reusable Batch SMT Scratch Arena Metadata" {
    test "validates slab capacities and tracks batch query telemetry" {
        var ws = SmtWorkspace()
        expect(ws.queriesServed == 0 && ws.totalCnfWords == 0)
        expect(SmtWorkspace.hasMinCapacities(cnfCap: 2_097_152, bitPoolCap: 524_288, rupCap: 524_288, certifyRup: true))
        expect(!SmtWorkspace.hasMinCapacities(cnfCap: 2_097_152, bitPoolCap: 524_288, rupCap: 16, certifyRup: true))
        expect(SmtWorkspace.hasMinCapacities(cnfCap: 2_097_152, bitPoolCap: 524_288, rupCap: 16, certifyRup: false))
    }
}
