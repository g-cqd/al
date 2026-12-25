/// Direct-from-disk **10 GiB Streaming General LRAT + RAT Proof File Verifier** (`proven mod`).
///
/// Verifies arbitrary standard SAT Competition DIMACS `.cnf` + ASCII `.lrat` proof files up to
/// `10_737_418_240` bytes (`10 GiB`) directly from disk in single-pass `O(|proof|)` time, with:
///   - Full RUP unit-propagation hint verification (`h > 0`),
///   - Full RAT (Resolution Asymmetric Tautology) negative-hint verification (`-r < 0`), supporting
///     unrestricted default Kissat / CaDiCaL proofs with all inprocessing enabled,
///   - Clause deletion (`<cid> d <cids...> 0`) plus in-place arena compaction so deleted clauses
///     never exhaust RAM across multi-gigabyte proof streams.
///
/// ```al
/// let ok: bool = LratStreamChecker.verifyFiles(cnfPath: "/nonexistent.cnf", lratPath: "/nonexistent.lrat", maxBytes: 1024)
/// expect(!ok)
/// ```
proven mod al.std.formal.lrat_stream

use al.std.formal.lrat_ops
use al.std.formal.lrat_stream_io
use al.std.formal.lrat_stream_rat
use al.std.io.file

/// Dynamic 10 GiB streaming LRAT + RAT verifier over standard DIMACS `.cnf` and ASCII `.lrat` files.
///
/// Internal metadata (`meta` of length 8):
///   `[0]=arenaLen, [1]=maxCid, [2]=ratGen, [3]=numVars, [4]=nextNeg, [5]=firstNeg, [6]=negPivot, [7]=cid`.
/// Stream state (`ioSt` of length 6):
///   `[0]=pos, [1]=len, [2]=eof, [3]=bytesRead, [4]=maxBytes, [5]=fd`.
pub struct LratStreamChecker: Sendable {
    private static fun writeClauseIntoArena(
        cid: usize,
        _ tmpLits: Span<u32>,
        litLen: usize,
        arena: inout Span<u32>,
        offsets: inout Span<usize>,
        meta: inout Span<usize>
    ) -> bool {
        if cid <= meta[1] || cid >= offsets.count || offsets[cid] != 0 || meta[0] +% litLen +% 1 > arena.count {
            return false
        }
        let pos: usize = meta[0]
        for k in 0..litLen {
            arena[pos +% k] = tmpLits[k]
        }
        arena[pos +% litLen] = 0
        offsets[cid] = pos +% 1
        meta[0] = pos +% litLen +% 1
        if cid > meta[1] {
            meta[1] = cid
        }
        true
    }

    /// Parses raw literals of a derived clause (allowing fresh Extended-Resolution variables up to `16_777_215`).
    /// Writes `[litLen, maxVarSeen]` into `outInfo`, returning `false` on malformed literal/EOF.
    private static fun readDerivedRawLits(
        buf: inout Span<u8>,
        ioSt: inout Span<u64>,
        firstLit: i64,
        tmpLits: inout Span<u32>,
        outInfo: inout Span<usize>
    ) -> bool
    spec { effects io.stdio } {
        let fd = ioSt[5] as i32
        var litLen: usize = 0
        var maxV: usize = 0
        var cur: i64 = firstLit
        var tokVal = Span<i64>(stack: 1)
        for _l in 0..16_777_216 {
            if cur == 0 {
                outInfo[0] = litLen
                outInfo[1] = maxV
                return true
            }
            let lit: u32 = LratStreamIo.dimacsToAlLit(cur, numVars: 16_777_215)
            if lit == 0 || litLen >= tmpLits.count {
                return false
            }
            let v = (lit >> 1) as usize
            if v > maxV {
                maxV = v
            }
            tmpLits[litLen] = lit
            litLen +%= 1
            if LratStreamIo.nextToken(fd: fd, &buf, &ioSt, &tokVal) != 1 {
                return false
            }
            cur = tokVal[0]
        }
        false
    }

    /// Assumes negated literals of `tmpLits[0..litLen)`, returning `0`=err, `1`=ok, `2`=tautology.
    private static fun assumeDerivedLits(
        _ tmpLits: Span<u32>,
        litLen: usize,
        numVars: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        trailLen: inout Span<u32>
    ) -> u32 {
        var isTaut: bool = false
        for i in 0..litLen {
            let ar: u32 = LratOps.assignLit(tmpLits[i] ^ 1, numVars: numVars, &assign, &trail, &trailLen)
            if ar == 3 {
                return 0
            }
            if ar == 2 {
                isTaut = true
            }
        }
        isTaut ? 2 : 1
    }

    private static fun replayInitialHints(
        buf: inout Span<u8>,
        ioSt: inout Span<u64>,
        _ arena: Span<u32>,
        _ offsets: Span<usize>,
        numVars: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        trailLen: inout Span<u32>,
        outRes: inout Span<usize>
    ) -> bool
    spec { effects io.stdio } {
        let fd = ioSt[5] as i32
        var conflict: usize = 0
        var tokVal = Span<i64>(stack: 1)
        for _h in 0..268_435_456 {
            if LratStreamIo.nextToken(fd: fd, &buf, &ioSt, &tokVal) != 1 {
                return false
            }
            let hv: i64 = tokVal[0]
            if hv == 0 {
                outRes[0] = conflict
                outRes[1] = 0
                return true
            }
            if hv < 0 {
                outRes[0] = conflict
                outRes[1] = (0 -% hv) as usize
                return true
            }
            let hcid = hv as usize
            if hcid >= offsets.count || offsets[hcid] == 0 {
                return false
            }
            let r: u32 = LratOps.applyHintClause(
                arena, start: offsets[hcid] -% 1, numVars: numVars, &assign, &trail, &trailLen
            )
            if r == 0 {
                return false
            }
            if r == 2 {
                conflict = 1
            }
        }
        false
    }

    /// Checks one derived step (`tmpLits[0..litLen)` already parsed & `assign`/`trail` sized for `meta[3]`).
    /// Returns `0` = rejected, `1` = valid tautology (skip store), `2` = valid empty (`UNSAT`),
    /// `3` = valid non-empty clause ready to store.
    private static fun checkDerivedStep(
        buf: inout Span<u8>,
        ioSt: inout Span<u64>,
        litLen: usize,
        _ arena: Span<u32>,
        _ offsets: Span<usize>,
        ratMark: inout Span<u32>,
        meta: inout Span<usize>,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        _ tmpLits: Span<u32>
    ) -> u32
    spec { effects io.stdio } {
        var trailLen: Span<u32> = [0]
        let ar: u32 = LratStreamChecker.assumeDerivedLits(
            tmpLits, litLen: litLen, numVars: meta[3], &assign, &trail, &trailLen
        )
        var hRes = Span<usize>(stack: 2)
        if ar == 0 || !LratStreamChecker.replayInitialHints(
            &buf, &ioSt, arena, offsets, numVars: meta[3], &assign, &trail, &trailLen, &hRes
        ) {
            LratOps.unwind(&assign, trail, &trailLen, to: 0)
            return 0
        }
        let savedCid: usize = meta[7]
        meta[4] = litLen
        meta[6] = litLen > 0 ? ((tmpLits[0] ^ 1) as usize) : 0
        meta[7] = ar == 2 ? 1 : 0
        let stepOk: bool = LratStreamRat.finishStepValidation(
            &buf, &ioSt, arena, offsets, &ratMark, &meta, &assign, &trail, &trailLen, hRes
        )
        meta[7] = savedCid
        LratOps.unwind(&assign, trail, &trailLen, to: 0)
        if !stepOk {
            return 0
        }
        if litLen == 0 {
            return 2
        }
        ar == 2 ? 1 : 3
    }

    /// Reads next LRAT line header: `0`=err, `1`=delete done, `2`=derived lits in `tmpLits[0..meta[4])` (maxVar in `meta[5]`).
    private static fun readStepHeader(
        buf: inout Span<u8>,
        ioSt: inout Span<u64>,
        offsets: inout Span<usize>,
        meta: inout Span<usize>,
        tmpLits: inout Span<u32>
    ) -> u32
    spec { effects io.stdio } {
        let lratFd = ioSt[5] as i32
        var tokVal = Span<i64>(stack: 1)
        let tk: u32 = LratStreamIo.nextToken(fd: lratFd, &buf, &ioSt, &tokVal)
        if tk != 1 || tokVal[0] <= 0 {
            return 0
        }
        meta[7] = tokVal[0] as usize
        let tk2: u32 = LratStreamIo.nextToken(fd: lratFd, &buf, &ioSt, &tokVal)
        if tk2 == 2 {
            return LratStreamIo.readDeleteLine(fd: lratFd, &buf, &ioSt, &offsets) ? 1 : 0
        }
        if tk2 != 1 {
            return 0
        }
        var litInfo = Span<usize>(stack: 2)
        if !LratStreamChecker.readDerivedRawLits(&buf, &ioSt, firstLit: tokVal[0], &tmpLits, &litInfo) {
            return 0
        }
        meta[4] = litInfo[0]
        meta[5] = litInfo[1]
        2
    }

    private static fun zeroU8Span(_ n: usize) -> Span<u8> {
        var s = Span<u8>(capacity: n)
        for i in 0..n {
            s[i] = 0
        }
        s
    }

    private static fun commitCheckedClause(
        cid: usize,
        litLen: usize,
        _ tmpLits: Span<u32>,
        arena: inout Span<u32>,
        offsets: inout Span<usize>,
        meta: inout Span<usize>
    ) -> bool {
        meta[4] != 0 && LratStreamChecker.writeClauseIntoArena(
            cid: cid, tmpLits, litLen: litLen, &arena, &offsets, &meta
        )
    }

    /// Streams LRAT/RAT steps from `lratFd`, supporting Extended-Resolution variables & `10 GiB` growth.
    private static fun runProofLoop(
        lratFd: i32,
        maxBytes: u64,
        ioBuf: inout Span<u8>,
        ioSt: inout Span<u64>,
        arenaIn: inout Span<u32>,
        offsetsIn: inout Span<usize>,
        ratMarkIn: inout Span<u32>,
        meta: inout Span<usize>
    ) -> bool
    spec { effects io.stdio } {
        var arena: Span<u32> = arenaIn
        var offsets: Span<usize> = offsetsIn
        var ratMark: Span<u32> = ratMarkIn
        LratStreamIo.initState(maxBytes: maxBytes, &ioSt)
        ioSt[5] = lratFd as u64
        var assign: Span<u8> = LratStreamChecker.zeroU8Span(meta[3] +% 64)
        var trail = Span<u32>(capacity: meta[3] +% 64)
        var tmpLits = Span<u32>(capacity: 262_144)
        for _step in 0..268_435_456 {
            let hdrRes: u32 = LratStreamChecker.readStepHeader(&ioBuf, &ioSt, &offsets, &meta, &tmpLits)
            if hdrRes != 2 {
                if hdrRes == 0 {
                    return false
                }
                continue
            }
            let litLen: usize = meta[4]
            meta[3] = meta[5] > meta[3] ? meta[5] : meta[3]
            if meta[3] +% 4 > assign.count {
                let nvCap: usize = (meta[3] *% 2) +% 64
                assign = LratStreamRat.growU8(assign, newCap: nvCap)
                trail = LratStreamRat.growU32(trail, used: 0, newCap: nvCap)
            }
            let sr: u32 = LratStreamChecker.checkDerivedStep(
                &ioBuf, &ioSt, litLen: litLen, arena, offsets, &ratMark, &meta, &assign, &trail, tmpLits
            )
            if sr == 0 || sr == 2 {
                return sr == 2
            }
            if sr != 3 {
                continue
            }
            let cid: usize = meta[7]
            if cid >= offsets.count {
                let nc: usize = LratStreamRat.nextCidCap(curCap: offsets.count, cid: cid)
                if nc == 0 {
                    return false
                }
                offsets = LratStreamRat.growUsize(offsets, newCap: nc)
                ratMark = LratStreamRat.growU32(ratMark, used: ratMark.count, newCap: nc)
            }
            arena = LratStreamRat.ensureArenaSpace(&arena, &offsets, &meta, need: litLen +% 1)
            if !LratStreamChecker.commitCheckedClause(
                cid: cid, litLen: litLen, tmpLits, &arena, &offsets, &meta
            ) {
                return false
            }
        }
        false
    }

    /// Reads the next original DIMACS clause into `tmpLits`, returning `0`=EOF, `1`=error, `2`=clause length in `meta[4]`.
    private static fun readNextCnfClause(
        cnfFd: i32,
        ioBuf: inout Span<u8>,
        ioSt: inout Span<u64>,
        tmpLits: inout Span<u32>,
        meta: inout Span<usize>
    ) -> u32
    spec { effects io.stdio } {
        var tokVal = Span<i64>(stack: 1)
        let tk: u32 = LratStreamIo.nextToken(fd: cnfFd, &ioBuf, &ioSt, &tokVal)
        if tk == 0 {
            return 0
        }
        if tk != 1 {
            return 1
        }
        let litLen: usize = LratStreamIo.readDimacsClause(
            fd: cnfFd, &ioBuf, &ioSt, firstLit: tokVal[0], numVars: meta[3], &tmpLits
        )
        if litLen == 0xFFFF_FFFF {
            return 1
        }
        meta[4] = litLen
        2
    }

    /// Verifies standard DIMACS CNF (`cnfFd`) + ASCII LRAT/RAT proof (`lratFd`) directly from open descriptors.
    /// Dynamically compacts deleted clauses and grows buffers up to `10 GiB` (`2_684_354_560` words).
    pub static fun verifyFds(cnfFd: i32, lratFd: i32, maxBytes: u64 = 10_737_418_240) -> bool
    spec { effects io.stdio } {
        var ioBuf = Span<u8>(capacity: 65_536)
        var ioSt = Span<u64>(stack: 6)
        var hdr = Span<u64>(stack: 2)
        LratStreamIo.initState(maxBytes: maxBytes, &ioSt)
        ioSt[5] = cnfFd as u64
        let hdrOk: bool = LratStreamIo.readDimacsHeader(fd: cnfFd, &ioBuf, &ioSt, &hdr)
        let numVars = hdrOk ? (hdr[0] as usize) : 0
        if numVars == 0 || numVars > 16_777_215 {
            return false
        }
        var arena = Span<u32>(capacity: 1_048_576)
        var offsets = Span<usize>(capacity: 131_072)
        var ratMark = Span<u32>(capacity: 131_072)
        for i in 0..131_072 {
            offsets[i] = 0
            ratMark[i] = 0
        }
        var meta: Span<usize> = [0, 0, 0, numVars, 0, 0, 0, 0]
        var tmpLits = Span<u32>(capacity: 262_144)
        for _cl in 0..268_435_456 {
            let st: u32 = LratStreamChecker.readNextCnfClause(
                cnfFd: cnfFd, &ioBuf, &ioSt, &tmpLits, &meta
            )
            if st == 0 {
                break
            }
            if st == 1 {
                return false
            }
            let litLen: usize = meta[4]
            let cid: usize = meta[1] +% 1
            if cid >= offsets.count {
                let nc: usize = LratStreamRat.nextCidCap(curCap: offsets.count, cid: cid)
                if nc == 0 {
                    return false
                }
                offsets = LratStreamRat.growUsize(offsets, newCap: nc)
                ratMark = LratStreamRat.growU32(ratMark, used: ratMark.count, newCap: nc)
            }
            arena = LratStreamRat.ensureArenaSpace(&arena, &offsets, &meta, need: litLen +% 1)
            if meta[4] == 0 {
                return false
            }
            if !LratStreamChecker.writeClauseIntoArena(cid: cid, tmpLits, litLen: litLen, &arena, &offsets, &meta) {
                return false
            }
        }
        LratStreamChecker.runProofLoop(
            lratFd: lratFd, maxBytes: maxBytes, &ioBuf, &ioSt, &arena, &offsets, &ratMark, &meta
        )
    }

    private static fun verifyWithCnf(cnfFd: i32, lratPath: Str, maxBytes: u64) -> bool
    spec { effects io.fs, io.stdio } {
        do {
            let lratFile: File = try File.openRead(path: lratPath)
            let res: bool = LratStreamChecker.verifyFds(
                cnfFd: cnfFd,
                lratFd: lratFile.rawFileDescriptor(),
                maxBytes: maxBytes
            )
            lratFile.release()
            res
        } catch {
            false
        }
    }

    /// Streams and verifies standard DIMACS CNF (`cnfPath`) + ASCII LRAT/RAT proof (`lratPath`),
    /// supporting up to `maxBytes` (`<= 10_737_418_240` bytes = `10 GiB`).
    pub static fun verifyFiles(cnfPath: Str, lratPath: Str, maxBytes: u64 = 10_737_418_240) -> bool
    spec { effects io.fs, io.stdio } {
        do {
            let cnfFile: File = try File.openRead(path: cnfPath)
            let ok: bool = LratStreamChecker.verifyWithCnf(
                cnfFd: cnfFile.rawFileDescriptor(), lratPath: lratPath, maxBytes: maxBytes
            )
            cnfFile.release()
            ok
        } catch {
            false
        }
    }
}

suite "std.formal.lrat_stream — 10 GiB Streaming General LRAT+RAT Verifier" {
    test "verifies standard DIMACS CNF + LRAT/RAT files on disk and rejects forged steps" {
        let cnfP: Str = "/tmp/al_lrat_stream_test.cnf"
        let okP: Str = "/tmp/al_lrat_stream_ok.lrat"
        let badP: Str = "/tmp/al_lrat_stream_bad.lrat"
        let ratP: Str = "/tmp/al_lrat_stream_rat.lrat"
        let cnfTxt: Span<u8> = b"c unit + rat test\np cnf 2 4\n1 2 0\n-1 2 0\n1 -2 0\n-1 -2 0\n"
        let okTxt: Span<u8> = b"5 2 0 1 2 0\n5 d 1 2 0\n6 0 5 3 4 0\n"
        let badTxt: Span<u8> = b"5 2 0 1 0\n6 0 5 3 4 0\n"
        let ratTxt: Span<u8> = b"5 2 0 1 2 0\n6 1 0 -2 5 -4 3 0\n7 0 5 6 4 0\n"
        let wroteOk: bool = do {
            try File.writeText(path: cnfP, cnfTxt)
            try File.writeText(path: okP, okTxt)
            try File.writeText(path: badP, badTxt)
            try File.writeText(path: ratP, ratTxt)
            true
        } catch {
            false
        }
        expect(wroteOk)
        expect(LratStreamChecker.verifyFiles(cnfPath: cnfP, lratPath: okP, maxBytes: 10_737_418_240))
        expect(LratStreamChecker.verifyFiles(cnfPath: cnfP, lratPath: ratP, maxBytes: 10_737_418_240))
        expect(!LratStreamChecker.verifyFiles(cnfPath: cnfP, lratPath: badP, maxBytes: 10_737_418_240))
    }
}
