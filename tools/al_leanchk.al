/// `al-leanchk` — Standalone Streaming Lean 4.34 CIC Proof Verifier CLI (`tools/al_leanchk.al`).
///
/// Streams NDJSON exports in `64 KiB` chunks (O(1) I/O buffer, ready for 99.7 GB `constantterm/gln`)
/// and implements Lean Kernel Arena / `con-leche` 3-way exit codes:
/// - `0` = ACCEPT (verified cleanly with standard axioms `{propext, Classical.choice, Quot.sound}`)
/// - `1` = REJECT (parse, type, inductive, projection, or `--compare` cone error)
/// - `2` = DECLINE (active `sorryAx` or unauthorized axiom)
/// - `3` = USAGE / IO error
mod tools.al_leanchk

use al.std.formal.lean4
use al.std.io.file
use al.std.io.stdio
use al.std.process.args
use al.std.time.clock

/// Streams `path` in `64 KiB` chunks into `(wire, names, lvls, arena, decls)`.
/// Returns `0` on success, `1` on parse/wire error, `3` on I/O open/read failure.
private fun streamNdjsonFile(
    path: Str, wire: inout NdjsonWire, names: inout NameTable,
    lvls: inout LevelArena, arena: inout ExprArena, decls: inout DeclTable
) -> i32 {
    var f: File = do { try File.openRead(path: path) } catch _ { return 3 }
    defer { f.release() }
    var chunk = Span<u8>.allocate(count: 65_536)
    defer { chunk.deallocate() }
    while true limit 16_777_216 {
        let got: i64 = do { try f.readInto(&chunk, len: 65_536) } catch _ { return 3 }
        if got < 0 { return 3 }
        if got == 0 { break }
        if !NdjsonStream.feedChunk(&wire, &names, &lvls, &arena, &decls, chunk[0..(got as usize)]) { return 1 }
    }
    NdjsonStream.finish(&wire, &names, &lvls, &arena, &decls) ? 0 : 1
}

private fun exitCodeForReport(_ rep: VerifyReport, allowSorry: bool) -> i32 {
    if rep.code == CheckCode.ok { return 0 }
    if rep.code == CheckCode.sorryDeclined { return allowSorry ? 0 : 2 }
    if rep.code == CheckCode.errForbiddenAxiom { return 2 }
    1
}

private fun printVerdict(_ rep: VerifyReport, exitCode: i32, elapsedNs: u64) {
    let label: Span<u8> = exitCode == 0 ? b"al-leanchk: ACCEPT (" : (exitCode == 2 ? b"al-leanchk: DECLINE (" : b"al-leanchk: REJECT (")
    IO.print(label)
    IO.printU64(rep.checkedDecls as u64)
    IO.print(b" decls, code=")
    IO.printU64(rep.code as u64)
    IO.print(b", ")
    IO.printU64(elapsedNs / 1_000_000)
    IO.print(b".")
    IO.printU64((elapsedNs / 100_000) % 10)
    IO.println(b" ms)")
}

private fun runSingle(path: Str, allowSorry: bool) -> i32 {
    let t0: u64 = ContinuousClock.nowNanoseconds()
    var wire = NdjsonWire.create()
    var names = NameTable.create()
    var lvls = LevelArena(capacity: 65_536)
    var arena = ExprArena.create()
    var decls = DeclTable.create()
    defer {
        decls.deallocate()
        arena.deallocate()
        lvls.deallocate()
        names.deallocate()
        wire.deallocate()
    }
    let ioRc: i32 = streamNdjsonFile(path: path, &wire, &names, &lvls, &arena, &decls)
    let elapsed0: u64 = ContinuousClock.nowNanoseconds() -% t0
    if ioRc == 3 {
        IO.println(b"al-leanchk: ERROR (cannot read input file)")
        return 3
    }
    if ioRc != 0 {
        let rep = VerifyReport.fail(CheckCode.errParse, checked: 0, allowed: 0, sorry: 0, forb: 0, atIdx: wire.lineCount as u32)
        printVerdict(rep, exitCode: 1, elapsedNs: elapsed0)
        return 1
    }
    let rep: VerifyReport = TypeChecker.verifyDeclTable(names, wire, &arena, &lvls, decls)
    let rc: i32 = exitCodeForReport(rep, allowSorry: allowSorry)
    printVerdict(rep, exitCode: rc, elapsedNs: ContinuousClock.nowNanoseconds() -% t0)
    rc
}

private fun runCompare(chalPath: Str, solPath: Str) -> i32 {
    let t0: u64 = ContinuousClock.nowNanoseconds()
    var sWire = NdjsonWire.create()
    var sNames = NameTable.create()
    var sLvls = LevelArena(capacity: 4096)
    var sArena = ExprArena.create()
    var sDecls = DeclTable.create()
    defer {
        sDecls.deallocate()
        sArena.deallocate()
        sLvls.deallocate()
        sNames.deallocate()
        sWire.deallocate()
    }
    let sIo: i32 = streamNdjsonFile(path: solPath, &sWire, &sNames, &sLvls, &sArena, &sDecls)
    if sIo != 0 {
        IO.println(sIo == 3 ? b"al-leanchk: ERROR (cannot read solution file)" : b"al-leanchk: REJECT (solution parse error)")
        return sIo
    }
    let sRep: VerifyReport = TypeChecker.verifyDeclTable(sNames, sWire, &sArena, &sLvls, sDecls)
    if sRep.code != CheckCode.ok {
        let rc: i32 = exitCodeForReport(sRep, allowSorry: false)
        printVerdict(sRep, exitCode: rc, elapsedNs: ContinuousClock.nowNanoseconds() -% t0)
        return rc
    }
    var cWire = NdjsonWire.create()
    var cNames = NameTable.create()
    var cLvls = LevelArena(capacity: 4096)
    var cArena = ExprArena.create()
    var cDecls = DeclTable.create()
    defer {
        cDecls.deallocate()
        cArena.deallocate()
        cLvls.deallocate()
        cNames.deallocate()
        cWire.deallocate()
    }
    let cIo: i32 = streamNdjsonFile(path: chalPath, &cWire, &cNames, &cLvls, &cArena, &cDecls)
    if cIo != 0 {
        IO.println(cIo == 3 ? b"al-leanchk: ERROR (cannot read challenge file)" : b"al-leanchk: REJECT (challenge parse error)")
        return cIo
    }
    let cRep: VerifyReport = Lean4Kernel.compareDeclTables(cNames, cLvls, cArena, cDecls, sNames, sLvls, sArena, sDecls)
    let rc: i32 = exitCodeForReport(cRep, allowSorry: false)
    printVerdict(cRep, exitCode: rc, elapsedNs: ContinuousClock.nowNanoseconds() -% t0)
    rc
}

pub fun main(argc: i32, argv: Str) -> i32 {
    let n: usize = ProcessArgs.count(argc: argc)
    if n < 2 {
        IO.println(b"usage: al-leanchk [--allow-sorry] <proof.ndjson> | al-leanchk --compare <challenge.ndjson> <solution.ndjson>")
        return 3
    }
    let arg1: Str = ProcessArgs.at(argc: argc, argv, index: 1)
    if ProcessArgs.equals(arg1, b"--compare") {
        if n < 4 {
            IO.println(b"usage: al-leanchk --compare <challenge.ndjson> <solution.ndjson>")
            return 3
        }
        return runCompare(chalPath: ProcessArgs.at(argc: argc, argv, index: 2), solPath: ProcessArgs.at(argc: argc, argv, index: 3))
    }
    if ProcessArgs.equals(arg1, b"--allow-sorry") {
        if n < 3 {
            IO.println(b"usage: al-leanchk --allow-sorry <proof.ndjson>")
            return 3
        }
        return runSingle(path: ProcessArgs.at(argc: argc, argv, index: 2), allowSorry: true)
    }
    runSingle(path: arg1, allowSorry: false)
}
