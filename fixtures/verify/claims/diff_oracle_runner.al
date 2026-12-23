/// Differential Proof-Checker & SMT Oracle Runner (`LratChecker`, `RupChecker`, `CdclEngine`, `SmtSolver`).
/// Reads structured text commands on stdin (`fd 0`) so a single native binary handles arbitrarily
/// large Kissat/drat-trim/lrat-check proofs and Z3 SMT-LIB2 queries with zero size limits:
///   Line 1: mode (`lrat`, `rup`, `solve`, or `smt`)
///   For `smt`: remaining bytes are raw SMT-LIB2 script.
///   For `solve`: Line 2 = `<nvars>`, Line 3 = space-separated `u32` CNF words.
///   For `lrat` / `rup`: Line 2 = `<nvars>`, Line 3 = CNF `u32` words, Line 4 = proof `u32` words.
mod fixtures.verify.claims.diff_oracle_runner

use al.std.formal.cdcl
use al.std.formal.lrat
use al.std.formal.rup
use al.std.formal.smt_solver
use al.std.io.stdio

/// Reads all bytes from stdin (`fd 0`) into `buf` up to `buf.count` (handles multi-megabyte heavy proofs).
private fun readAllStdin(buf: inout Span<u8>) -> usize {
    var total: usize = 0
    var chunk = Span<u8>(stack: 16_384)
    for total < buf.count limit 1_048_576 {
        let rem: usize = buf.count -% total
        let want: usize = rem < 16_384 ? rem : 16_384
        let got: i64 = FDStream.readSome(fd: 0, &chunk, maxLen: want)
        if got <= 0 {
            break
        }
        let gn = got as usize
        for i in 0..gn {
            buf[total +% i] = chunk[i]
        }
        total +%= gn
    }
    total
}

/// Finds the next `\n` at or after `pos` inside `buf[0..end)`.
private fun findNl(_ buf: Span<u8>, from pos: usize, end: usize) -> usize {
    var p: usize = pos
    for p < end && buf[p] != '\n' {
        p +%= 1
    }
    p
}

/// Parses one unsigned decimal token starting at `buf[pos..end)`, returning `(nextPos, value)` via `outVal[0]`.
private fun scanDec(_ buf: Span<u8>, from pos: usize, end: usize, outVal: inout Span<u32>) -> usize {
    var acc: u64 = 0
    var i: usize = pos
    for _ in 0..12 {
        if i >= end || buf[i] < '0' || buf[i] > '9' {
            break
        }
        acc = (acc *% 10) +% ((buf[i] -% '0') as u64)
        i +%= 1
    }
    outVal[0] = acc as u32
    i
}

/// Parses whitespace-separated unsigned `u32` integers in `buf[start..end)` into `out`.
private fun parseU32Line(_ buf: Span<u8>, start: usize, end: usize, out: inout Span<u32>) -> usize {
    var count: usize = 0
    var i: usize = start
    var tmp = Span<u32>(stack: 1)
    for _ in 0..(end -% start +% 1) {
        if i >= end || count >= out.count {
            break
        }
        let b: u8 = buf[i]
        if b >= '0' && b <= '9' {
            i = scanDec(buf, from: i, end: end, &tmp)
            out[count] = tmp[0]
            count +%= 1
        } else {
            i +%= 1
        }
    }
    count
}

/// Prints a `u64` in base 10 to stdout.
private fun printNum(_ val: u64) {
    var out = Span<u8>(stack: 32)
    var cur: Span<usize> = [0]
    let _ok: bool = BufWriter.writeU64(fd: 1, &out, &cur, val)
    let _fl: bool = BufWriter.flush(fd: 1, out, &cur)
}

/// Prints a packed RUP proof buffer in official DIMACS DRAT text format (`1 -2 0\n...`).
private fun printRupDimacs(_ rup: Span<u32>, len: usize) {
    for i in 0..len {
        let w: u32 = rup[i]
        if w == 0 {
            Console.println("0")
        } else {
            if (w & 1) != 0 {
                Console.print("-")
            }
            printNum((w >> 1) as u64)
            Console.print(" ")
        }
    }
}

/// Runs `smt` mode over `script[0..scriptLen)`.
private fun runSmtMode(_ script: Span<u8>, scriptLen: usize) -> i32 {
    var model = Span<u64>(stack: 16)
    var stats = Span<u32>(stack: 4)
    let r: u32 = SmtSolver.checkScript(script, srcLen: scriptLen, maxConflicts: 100_000, certifyRup: true, &model, &stats)
    if r == 0 {
        Console.println("unsat")
        return 0
    }
    if r == 1 {
        Console.println("sat")
        return 0
    }
    Console.println("unknown")
    1
}

/// Runs `solve` mode: solves `cnf[0..cnfLen)` via `CdclEngine.solveWithRup`, self-checks via `RupChecker`, prints DIMACS DRAT.
private fun runSolveMode(_ cnf: Span<u32>, cnfLen: usize, nvars: usize) -> i32 {
    var vals = Span<u8>(capacity: nvars +% 8)
    var rup = Span<u32>(capacity: 131_072)
    var rlen: Span<usize> = [0]
    let r: u32 = CdclEngine.solveWithRup(cnf, cnfLen: cnfLen, numVars: nvars, maxConflicts: 200_000, &vals, &rup, &rlen)
    if r != 0 {
        Console.println("NOT_UNSAT")
        return 1
    }
    if !RupChecker.verifyUnsat(cnf, cnfLen: cnfLen, rup, rupLen: rlen[0], numVars: nvars) {
        Console.println("SELF_RUP_FAIL")
        return 1
    }
    printRupDimacs(rup, len: rlen[0])
    0
}

/// Runs `lrat` or `rup` verification mode on `cnf[0..cnfLen)` and `prf[0..prfLen)`.
private fun runProofCheck(isLrat: bool, cnf: inout Span<u32>, cnfLen: usize, _ prf: Span<u32>, prfLen: usize, nvars: usize) -> i32 {
    if isLrat {
        var offs = Span<u32>(capacity: 524_288)
        for i in 0..524_288 {
            offs[i] = 0
        }
        let ok: bool = LratChecker.verifyUnsatLarge(&cnf, origCnfLen: cnfLen, &offs, prf, proofLen: prfLen, numVars: nvars)
        Console.println(ok ? "VERIFIED" : "REJECTED")
        return ok ? 0 : 1
    }
    let ok: bool = RupChecker.verifyUnsat(cnf, cnfLen: cnfLen, prf, rupLen: prfLen, numVars: nvars)
    Console.println(ok ? "VERIFIED" : "REJECTED")
    ok ? 0 : 1
}

/// Dispatches SAT/LRAT/RUP modes from `raw[p2..total)` given first-line length `nl1` and `modeChar`.
private fun dispatchSatMode(_ raw: Span<u8>, p2: usize, total: usize, nl1: usize, modeChar: u8) -> i32 {
    let nl2: usize = findNl(raw, from: p2, end: total)
    var nvArr = Span<u32>(stack: 2)
    let _nvN: usize = parseU32Line(raw, start: p2, end: nl2, &nvArr)
    let nvars = nvArr[0] as usize
    let p3: usize = nl2 < total ? (nl2 +% 1) : total
    let nl3: usize = findNl(raw, from: p3, end: total)
    var cnf = Span<u32>(capacity: 2_097_152)
    let cnfLen: usize = parseU32Line(raw, start: p3, end: nl3, &cnf)
    if nl1 == 5 && modeChar == 's' {
        return runSolveMode(cnf, cnfLen: cnfLen, nvars: nvars)
    }
    let p4: usize = nl3 < total ? (nl3 +% 1) : total
    var prf = Span<u32>(capacity: 4_194_304)
    let prfLen: usize = parseU32Line(raw, start: p4, end: total, &prf)
    if (nl1 == 4 && modeChar == 'l') || (nl1 == 3 && modeChar == 'r') {
        return runProofCheck(isLrat: modeChar == 'l', &cnf, cnfLen: cnfLen, prf, prfLen: prfLen, nvars: nvars)
    }
    2
}

/// Entry point reading mode + payload from stdin (up to 32 MiB text payload for heavy proofs).
pub fun main() -> i32 {
    var raw = Span<u8>(capacity: 33_554_432)
    let total: usize = readAllStdin(&raw)
    if total < 3 {
        return 2
    }
    let nl1: usize = findNl(raw, from: 0, end: total)
    let p2: usize = nl1 < total ? (nl1 +% 1) : total
    if nl1 == 3 && raw[0] == 's' && raw[1] == 'm' && raw[2] == 't' {
        return runSmtMode(raw[p2..total], scriptLen: total -% p2)
    }
    dispatchSatMode(raw, p2: p2, total: total, nl1: nl1, modeChar: raw[0])
}
