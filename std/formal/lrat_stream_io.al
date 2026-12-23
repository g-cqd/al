/// Streaming `64 KiB` chunked byte reader & DIMACS/LRAT tokenizer (`proven`, scales to `10 GiB` proof files).
///
/// Designed for [[LratStreamChecker]] so multi-gigabyte SAT Competition `.cnf` and ASCII `.lrat`
/// proof files (up to `10_737_418_240` bytes = `10 GiB`) verify in strictly single-pass `O(|proof|)`
/// time without buffering the full file in RAM.
///
/// ```al
/// expect(LratStreamIo.maxStreamBytes() == 10_737_418_240)
/// expect(LratStreamIo.dimacsToAlLit(1, numVars: 10) == 2 && LratStreamIo.dimacsToAlLit(-1, numVars: 10) == 3)
/// ```
proven mod al.std.formal.lrat_stream_io

use al.std.io.stdio

/// Streaming byte reader & signed-integer / `'d'`-tag tokenizer over a POSIX file descriptor.
pub struct LratStreamIo: Sendable {
    /// Maximum proof file byte size (`10_737_418_240` bytes = `10 GiB`).
    pub static fun maxStreamBytes() -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result == 10_737_418_240
    } {
        10_737_418_240
    }

    /// Initializes reader state `st = [pos, len, eof, bytesRead, maxBytes]` (`st.count >= 5`).
    pub static fun initState(maxBytes: u64, st: inout Span<u64>) {
        st[0] = 0
        st[1] = 0
        st[2] = 0
        st[3] = 0
        st[4] = maxBytes <= 10_737_418_240 ? maxBytes : 10_737_418_240
    }

    /// Refills `buf` from `fd`. Returns `true` if at least 1 byte is now available.
    private static fun refill(fd: i32, buf: inout Span<u8>, st: inout Span<u64>) -> bool
    spec { effects io.stdio } {
        if st[2] != 0 || st[3] >= st[4] {
            st[2] = 1
            return false
        }
        let rem: u64 = st[4] -% st[3]
        let cap: usize = buf.count < 65_536 ? buf.count : 65_536
        let want: usize = (rem < (cap as u64)) ? (rem as usize) : cap
        if want == 0 {
            st[2] = 1
            return false
        }
        let got: i64 = FDStream.readSome(fd: fd, &buf, maxLen: want)
        if got <= 0 {
            st[2] = 1
            return false
        }
        st[0] = 0
        st[1] = got as u64
        st[3] = st[3] +% (got as u64)
        true
    }

    /// Peeks the next byte (`0..255`), or returns `256` on EOF / byte-limit reached.
    pub static fun peekByte(fd: i32, buf: inout Span<u8>, st: inout Span<u64>) -> u32
    spec { effects io.stdio } {
        if st[0] < st[1] {
            return buf[st[0] as usize] as u32
        }
        if !LratStreamIo.refill(fd: fd, &buf, &st) {
            return 256
        }
        buf[st[0] as usize] as u32
    }

    /// Consumes and returns the next byte (`0..255`), or `256` on EOF.
    pub static fun readByte(fd: i32, buf: inout Span<u8>, st: inout Span<u64>) -> u32
    spec { effects io.stdio } {
        let b: u32 = LratStreamIo.peekByte(fd: fd, &buf, &st)
        if b < 256 {
            st[0] = st[0] +% 1
        }
        b
    }

    private static fun isWs(_ b: u32) -> bool {
        b == 32 || b == 9 || b == 10 || b == 13
    }

    private static fun skipCommentLine(fd: i32, buf: inout Span<u8>, st: inout Span<u64>)
    spec { effects io.stdio } {
        for _c in 0..10_737_418_240 {
            let cb: u32 = LratStreamIo.readByte(fd: fd, &buf, &st)
            if cb == 256 || cb == 10 {
                return
            }
        }
    }

    /// Skips ASCII whitespace and `c ... \n` DIMACS comment lines.
    pub static fun skipWsComments(fd: i32, buf: inout Span<u8>, st: inout Span<u64>)
    spec { effects io.stdio } {
        for _ in 0..10_737_418_240 {
            let b: u32 = LratStreamIo.peekByte(fd: fd, &buf, &st)
            if LratStreamIo.isWs(b) {
                st[0] = st[0] +% 1
                continue
            }
            if b == 99 {
                LratStreamIo.skipCommentLine(fd: fd, &buf, &st)
                continue
            }
            return
        }
    }

    private static fun readSignedInt(fd: i32, neg: bool, buf: inout Span<u8>, st: inout Span<u64>, outVal: inout Span<i64>) -> u32
    spec { effects io.stdio } {
        var digits: u32 = 0
        var acc: u64 = 0
        for _d in 0..24 {
            let b: u32 = LratStreamIo.peekByte(fd: fd, &buf, &st)
            if b < 48 || b > 57 {
                break
            }
            st[0] = st[0] +% 1
            if acc > 900_000_000_000_000_000 {
                return 3
            }
            acc = (acc *% 10) +% ((b -% 48) as u64)
            digits +%= 1
        }
        if digits == 0 {
            return 3
        }
        let sVal = acc as i64
        outVal[0] = neg ? (0 -% sVal) : sVal
        1
    }

    /// Reads the next token from an ASCII DIMACS or LRAT stream.
    /// Returns: `0` = EOF, `1` = signed integer in `outVal[0]`, `2` = `'d'` delete marker, `3` = syntax error.
    pub static fun nextToken(fd: i32, buf: inout Span<u8>, st: inout Span<u64>, outVal: inout Span<i64>) -> u32
    spec { effects io.stdio } {
        LratStreamIo.skipWsComments(fd: fd, &buf, &st)
        let first: u32 = LratStreamIo.peekByte(fd: fd, &buf, &st)
        if first == 256 {
            return 0
        }
        if first == 100 {
            st[0] = st[0] +% 1
            let nxt: u32 = LratStreamIo.peekByte(fd: fd, &buf, &st)
            return (nxt == 256 || LratStreamIo.isWs(nxt)) ? 2 : 3
        }
        var neg: bool = false
        if first == 45 {
            neg = true
            st[0] = st[0] +% 1
        }
        LratStreamIo.readSignedInt(fd: fd, neg: neg, &buf, &st, &outVal)
    }

    /// Skips only ASCII whitespace (`' '`, `'\t'`, `'\n'`, `'\r'`), never comment lines.
    private static fun skipWsOnly(fd: i32, buf: inout Span<u8>, st: inout Span<u64>)
    spec { effects io.stdio } {
        for _ in 0..10_737_418_240 {
            let b: u32 = LratStreamIo.peekByte(fd: fd, &buf, &st)
            if !LratStreamIo.isWs(b) {
                return
            }
            st[0] = st[0] +% 1
        }
    }

    /// Parses the DIMACS `p cnf <numVars> <numClauses>` header line into `outHeader[0..2]`.
    pub static fun readDimacsHeader(
        fd: i32,
        buf: inout Span<u8>,
        st: inout Span<u64>,
        outHeader: inout Span<u64>
    ) -> bool
    spec { effects io.stdio } {
        LratStreamIo.skipWsComments(fd: fd, &buf, &st)
        if LratStreamIo.readByte(fd: fd, &buf, &st) != 112 {
            return false
        }
        LratStreamIo.skipWsOnly(fd: fd, &buf, &st)
        if LratStreamIo.readByte(fd: fd, &buf, &st) != 99 {
            return false
        }
        if LratStreamIo.readByte(fd: fd, &buf, &st) != 110 {
            return false
        }
        if LratStreamIo.readByte(fd: fd, &buf, &st) != 102 {
            return false
        }
        var v = Span<i64>(stack: 1)
        if LratStreamIo.nextToken(fd: fd, &buf, &st, &v) != 1 || v[0] <= 0 {
            return false
        }
        outHeader[0] = v[0] as u64
        if LratStreamIo.nextToken(fd: fd, &buf, &st, &v) != 1 || v[0] < 0 {
            return false
        }
        outHeader[1] = v[0] as u64
        true
    }

    /// Reads one 0-terminated clause from DIMACS CNF descriptor `fd` into `tmpLits`, returning length or `0xFFFF_FFFF`.
    pub static fun readDimacsClause(
        fd: i32,
        buf: inout Span<u8>,
        ioSt: inout Span<u64>,
        firstLit: i64,
        numVars: usize,
        tmpLits: inout Span<u32>
    ) -> usize
    spec { effects io.stdio } {
        var litLen: usize = 0
        var cur: i64 = firstLit
        var tokVal = Span<i64>(stack: 1)
        for _l in 0..16_777_216 {
            if cur == 0 {
                return litLen
            }
            let lit: u32 = LratStreamIo.dimacsToAlLit(cur, numVars: numVars)
            if lit == 0 || litLen >= tmpLits.count {
                return 0xFFFF_FFFF
            }
            tmpLits[litLen] = lit
            litLen +%= 1
            if LratStreamIo.nextToken(fd: fd, &buf, &ioSt, &tokVal) != 1 {
                return 0xFFFF_FFFF
            }
            cur = tokVal[0]
        }
        0xFFFF_FFFF
    }

    /// Reads an LRAT clause-deletion line `<cids...> 0` and zeroes deleted entries in `offsets`.
    pub static fun readDeleteLine(
        fd: i32,
        buf: inout Span<u8>,
        ioSt: inout Span<u64>,
        offsets: inout Span<usize>
    ) -> bool
    spec { effects io.stdio } {
        var tokVal = Span<i64>(stack: 1)
        for _d in 0..268_435_456 {
            let tk: u32 = LratStreamIo.nextToken(fd: fd, &buf, &ioSt, &tokVal)
            if tk != 1 || tokVal[0] < 0 {
                return false
            }
            if tokVal[0] == 0 {
                return true
            }
            let cid = tokVal[0] as usize
            if cid < offsets.count {
                offsets[cid] = 0
            }
        }
        false
    }

    /// Converts a signed DIMACS literal (`±v`) into packed `al` literal (`2*v` or `2*v+1`), or `0` if invalid.
    pub static fun dimacsToAlLit(_ signedLit: i64, numVars: usize) -> u32
    spec {
        effects no_alloc, no_recursion
    } {
        if signedLit == 0 {
            return 0
        }
        let isNeg: bool = signedLit < 0
        let absV: u64 = isNeg ? ((0 -% signedLit) as u64) : (signedLit as u64)
        if absV == 0 || absV > (numVars as u64) || absV > 16_777_215 {
            return 0
        }
        let base: u32 = (absV as u32) << 1
        isNeg ? (base | 1) : base
    }
}

suite "std.formal.lrat_stream_io — Streaming 10 GiB DIMACS/LRAT Tokenizer" {
    test "converts DIMACS literals and validates 10 GiB byte cap" {
        expect(LratStreamIo.maxStreamBytes() == 10_737_418_240)
        expect(LratStreamIo.dimacsToAlLit(1, numVars: 10) == 2)
        expect(LratStreamIo.dimacsToAlLit(-1, numVars: 10) == 3)
        expect(LratStreamIo.dimacsToAlLit(10, numVars: 10) == 20)
        expect(LratStreamIo.dimacsToAlLit(-10, numVars: 10) == 21)
        expect(LratStreamIo.dimacsToAlLit(11, numVars: 10) == 0)
        expect(LratStreamIo.dimacsToAlLit(0, numVars: 10) == 0)
    }
}
