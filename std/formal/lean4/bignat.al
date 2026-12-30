/// `al` Arbitrary-Precision Lean 4.34 Kernel `Nat` Pool & All 15 Built-in Operations
/// (`std/formal/lean4/bignat.al`, `proven`, `no_alloc`, `no_recursion`).
///
/// Canonical trimmed little-endian `u32` limbs (`0` has `len == 0`; nonzero has top limb `!= 0`)
/// in caller-owned `(limbs, table, meta)` with `u64` fast-path and fail-closed `invalidId = 0xFFFF_FFFF`.
/// Exact Lean 4.34 semantics: monus `sub`, `div(a,0)==0`, `mod(a,0)==a`, `pow` cap `<= 2^24`,
/// Euclidean `gcd`, `beq`, `ble`, `land`, `lor`, `xor`, `shiftLeft`, `shiftRight`.
///
/// ```al
/// var limbs = Span<u32>(stack: 256)
/// var table = Span<u32>(stack: 64)
/// var meta: Span<u32> = [0, 0]
/// let a: u32 = BigNatPool.parseDec(b"18446744073709551616", &limbs, &table, &meta)
/// let b: u32 = BigNatPool.fromU64(7, &limbs, &table, &meta)
/// let q: u32 = BigNatPool.div(a, b, &limbs, &table, &meta)
/// let r: u32 = BigNatPool.mod(a, b, &limbs, &table, &meta)
/// expect(BigNatPool.beq(BigNatPool.add(BigNatPool.mul(q, b, &limbs, &table, &meta), r, &limbs, &table, &meta), a, limbs, table, meta))
/// ```
proven mod al.std.formal.lean4.bignat

/// Zero-allocation arbitrary-precision Lean 4.34 kernel `Nat` pool (`proven`, `no_alloc`, `no_recursion`).
pub struct BigNatPool: Sendable {
    /// Fail-closed sentinel returned on OOM, malformed input, or cap exceeded.
    pub static var invalidId: u32 spec { effects no_alloc, no_recursion } { 0xFFFF_FFFF }
    /// Maximum exponent permitted for kernel `Nat.pow` (`2^24`, matching Lean 4 OOM DoS cap).
    pub static var maxPowExp: u64 spec { effects no_alloc, no_recursion } { 16_777_216 }
    /// Maximum limb count per `BigNat` value (`256` `u32` limbs = `8,192` bits).
    pub static var maxLimbs: usize spec { effects no_alloc, no_recursion } { 256 }
    /// Initializes pool metadata `meta = [limbUsed = 0, count = 0]`.
    pub static fun init(meta: inout Span<u32>) spec { effects no_alloc, no_recursion; requires meta.count >= 2 } {
        meta[0] = 0
        meta[1] = 0
    }
    private static fun isValid(_ id: u32, _ limbs: Span<u32>, _ table: Span<u32>, _ meta: Span<u32>) -> bool spec { effects no_alloc, no_recursion } {
        if meta.count < 2 || id == 0xFFFF_FFFF || id >= meta[1] { return false }
        let ti: usize = (id as usize) *% 2
        if ti +% 1 >= table.count { return false }
        let off = table[ti] as usize
        let len = table[ti +% 1] as usize
        len <= 256 && off <= limbs.count && len <= limbs.count -% off
    }
    private static fun sliceOf(_ id: u32, _ limbs: Span<u32>, _ table: Span<u32>) -> Span<u32> spec { effects no_alloc, no_recursion } {
        let ti: usize = (id as usize) *% 2
        let off = table[ti] as usize
        limbs[off..(off +% (table[ti +% 1] as usize))]
    }
    private static fun trimLen(_ buf: Span<u32>, _ n0: usize) -> usize spec { effects no_alloc, no_recursion; requires n0 <= buf.count; ensures result <= n0 } {
        var n: usize = n0
        while n > 0 && buf[n -% 1] == 0 limit 257 { n -%= 1 }
        n
    }
    private static fun commit(_ src: Span<u32>, len0: usize, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        if meta.count < 2 || len0 > src.count { return 0xFFFF_FFFF }
        let len: usize = BigNatPool.trimLen(src, len0)
        let id: u32 = meta[1]
        let ti: usize = (id as usize) *% 2
        let off = meta[0] as usize
        if len > 256 || ti +% 1 >= table.count || off > limbs.count || len > limbs.count -% off { return 0xFFFF_FFFF }
        for i in 0..len { limbs[off +% i] = src[i] }
        table[ti] = off as u32
        table[ti +% 1] = len as u32
        meta[0] = (off +% len) as u32
        meta[1] = id +% 1
        id
    }
    private static fun cloneId(_ a: u32, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        let sa: Span<u32> = BigNatPool.sliceOf(a, limbs, table)
        var cp = Span<u32>(stack: 256)
        for i in 0..sa.count { cp[i] = sa[i] }
        BigNatPool.commit(cp, len0: sa.count, &limbs, &table, &meta)
    }
    /// Interns a `u64` value (`0`, `1`, or `2` canonical limbs).
    pub static fun fromU64(_ val: u64, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        var buf = Span<u32>(stack: 2)
        buf[0] = (val & 0xFFFF_FFFF) as u32
        buf[1] = (val >> 32) as u32
        BigNatPool.commit(buf, len0: val == 0 ? 0 : (buf[1] == 0 ? 1 : 2), &limbs, &table, &meta)
    }
    /// Returns exact `u64` if `id` fits in `64` bits, else `nil`.
    pub static fun toU64(_ id: u32, _ limbs: Span<u32>, _ table: Span<u32>, _ meta: Span<u32>) -> u64? spec { effects no_alloc, no_recursion } {
        if !BigNatPool.isValid(id, limbs, table, meta) { return nil }
        let s: Span<u32> = BigNatPool.sliceOf(id, limbs, table)
        if s.count > 2 { return nil }
        if s.count == 0 { return 0 }
        let lo: u64 = s[0]
        if s.count == 1 { return lo }
        let hi: u64 = s[1]
        lo | (hi << 32)
    }
    /// Returns canonical limb count (`0` iff value is zero; `0xFFFF_FFFF` if invalid).
    pub static fun limbCount(_ id: u32, _ limbs: Span<u32>, _ table: Span<u32>, _ meta: Span<u32>) -> usize spec { effects no_alloc, no_recursion } {
        BigNatPool.isValid(id, limbs, table, meta) ? (table[(id as usize) *% 2 +% 1] as usize) : 0xFFFF_FFFF
    }
    private static fun mulAddU32(buf: inout Span<u32>, len: inout usize, mul: u64, add: u64) -> bool spec { effects no_alloc, no_recursion } {
        var carry: u64 = add
        for i in 0..len {
            let v: u64 = buf[i]
            let prod: u64 = v *% mul +% carry
            buf[i] = (prod & 0xFFFF_FFFF) as u32
            carry = prod >> 32
        }
        if carry != 0 {
            if len >= 256 || len >= buf.count { return false }
            buf[len] = carry as u32
            len +%= 1
        }
        true
    }
    /// Parses a non-empty ASCII decimal digit span into a canonical `BigNatId` (`invalidId` on error).
    pub static fun parseDec(_ digits: Span<u8>, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        if digits.count == 0 || digits.count > 4096 { return 0xFFFF_FFFF }
        var buf = Span<u32>(stack: 256)
        var len: usize = 0
        var i: usize = 0
        while i < digits.count limit 512 {
            var chunk: u64 = 0
            var mult: u64 = 1
            for _k in 0..9 {
                if i >= digits.count { break }
                let ch: u8 = digits[i]
                if ch < '0' || ch > '9' { return 0xFFFF_FFFF }
                let d: u64 = ch -% '0'
                chunk = chunk *% 10 +% d
                mult *%= 10
                i +%= 1
            }
            if !BigNatPool.mulAddU32(&buf, &len, mul: mult, add: chunk) { return 0xFFFF_FFFF }
        }
        BigNatPool.commit(buf, len0: len, &limbs, &table, &meta)
    }
    private static fun cmpSlices(_ a: Span<u32>, la: usize, _ b: Span<u32>, lb: usize) -> i32 spec { effects no_alloc, no_recursion; requires la <= a.count && lb <= b.count } {
        if la != lb { return la < lb ? -1 : 1 }
        var i: usize = la
        while i > 0 limit 257 {
            i -%= 1
            if a[i] != b[i] { return a[i] < b[i] ? -1 : 1 }
        }
        0
    }
    /// Compares two `BigNat` values (`-1` if `a < b`, `0` if `a == b`, `1` if `a > b`, `-2` if invalid).
    pub static fun cmp(_ a: u32, _ b: u32, _ limbs: Span<u32>, _ table: Span<u32>, _ meta: Span<u32>) -> i32 spec { effects no_alloc, no_recursion } {
        if !BigNatPool.isValid(a, limbs, table, meta) || !BigNatPool.isValid(b, limbs, table, meta) { return -2 }
        let sa: Span<u32> = BigNatPool.sliceOf(a, limbs, table)
        let sb: Span<u32> = BigNatPool.sliceOf(b, limbs, table)
        BigNatPool.cmpSlices(sa, sa.count, sb, sb.count)
    }
    /// Lean 4 kernel `Nat.beq`: exact equality (`false` on invalid IDs).
    pub static fun beq(_ a: u32, _ b: u32, _ limbs: Span<u32>, _ table: Span<u32>, _ meta: Span<u32>) -> bool spec { effects no_alloc, no_recursion } { BigNatPool.cmp(a, b, limbs, table, meta) == 0 }
    /// Lean 4 kernel `Nat.ble`: exact `a <= b` (`false` on invalid IDs).
    pub static fun ble(_ a: u32, _ b: u32, _ limbs: Span<u32>, _ table: Span<u32>, _ meta: Span<u32>) -> bool spec { effects no_alloc, no_recursion } {
        let c: i32 = BigNatPool.cmp(a, b, limbs, table, meta)
        c == -1 || c == 0
    }
    private static fun addLimbs(_ a: Span<u32>, la: usize, _ b: Span<u32>, lb: usize, out: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion; requires la <= a.count && lb <= b.count } {
        let n: usize = la >= lb ? la : lb
        var carry: u64 = 0
        for i in 0..n {
            let av: u64 = i < la ? a[i] : 0
            let bv: u64 = i < lb ? b[i] : 0
            let sum: u64 = av +% bv +% carry
            out[i] = (sum & 0xFFFF_FFFF) as u32
            carry = sum >> 32
        }
        if carry != 0 {
            if n >= 256 || n >= out.count { return 0xFFFF_FFFF }
            out[n] = carry as u32
            return n +% 1
        }
        n
    }
    private static fun subLimbsInPlace(a: inout Span<u32>, la: inout usize, _ b: Span<u32>, lb: usize) spec { effects no_alloc, no_recursion; requires la <= a.count && lb <= b.count } {
        var borrow: u64 = 0
        for i in 0..la {
            let av: u64 = a[i]
            let bLimb: u64 = i < lb ? b[i] : 0
            let bv: u64 = bLimb +% borrow
            a[i] = (av >= bv ? (av -% bv) : ((1 << 32) +% av -% bv)) as u32
            borrow = av >= bv ? 0 : 1
        }
        la = BigNatPool.trimLen(a, la)
    }
    /// Lean 4 kernel `Nat.succ`: returns `a + 1`.
    pub static fun succ(_ a: u32, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        if !BigNatPool.isValid(a, limbs, table, meta) { return 0xFFFF_FFFF }
        let sa: Span<u32> = BigNatPool.sliceOf(a, limbs, table)
        var one: Span<u32> = [1]
        var out = Span<u32>(stack: 256)
        let n: usize = BigNatPool.addLimbs(sa, sa.count, one, 1, &out)
        n == 0xFFFF_FFFF ? 0xFFFF_FFFF : BigNatPool.commit(out, len0: n, &limbs, &table, &meta)
    }
    /// Lean 4 kernel `Nat.add`: returns `a + b`.
    pub static fun add(_ a: u32, _ b: u32, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        if !BigNatPool.isValid(a, limbs, table, meta) || !BigNatPool.isValid(b, limbs, table, meta) { return 0xFFFF_FFFF }
        let sa: Span<u32> = BigNatPool.sliceOf(a, limbs, table)
        let sb: Span<u32> = BigNatPool.sliceOf(b, limbs, table)
        var out = Span<u32>(stack: 256)
        let n: usize = BigNatPool.addLimbs(sa, sa.count, sb, sb.count, &out)
        n == 0xFFFF_FFFF ? 0xFFFF_FFFF : BigNatPool.commit(out, len0: n, &limbs, &table, &meta)
    }
    /// Lean 4 kernel `Nat.sub` (monus): returns `a - b` if `a > b`, else `0`.
    pub static fun sub(_ a: u32, _ b: u32, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        let c: i32 = BigNatPool.cmp(a, b, limbs, table, meta)
        if c == -2 { return 0xFFFF_FFFF }
        if c <= 0 { return BigNatPool.fromU64(0, &limbs, &table, &meta) }
        let sa: Span<u32> = BigNatPool.sliceOf(a, limbs, table)
        let sb: Span<u32> = BigNatPool.sliceOf(b, limbs, table)
        var out = Span<u32>(stack: 256)
        for i in 0..sa.count { out[i] = sa[i] }
        var la: usize = sa.count
        BigNatPool.subLimbsInPlace(&out, &la, sb, sb.count)
        BigNatPool.commit(out, len0: la, &limbs, &table, &meta)
    }
    private static fun mulLimbs(_ a: Span<u32>, la: usize, _ b: Span<u32>, lb: usize, out: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion; requires la <= a.count && lb <= b.count } {
        if la == 0 || lb == 0 { return 0 }
        let maxN: usize = la +% lb
        if maxN > 256 || maxN > out.count { return 0xFFFF_FFFF }
        for k in 0..maxN { out[k] = 0 }
        for i in 0..la {
            var carry: u64 = 0
            let av: u64 = a[i]
            for j in 0..lb {
                let bv: u64 = b[j]
                let cur: u64 = out[i +% j]
                let prod: u64 = av *% bv +% cur +% carry
                out[i +% j] = (prod & 0xFFFF_FFFF) as u32
                carry = prod >> 32
            }
            out[i +% lb] = carry as u32
        }
        BigNatPool.trimLen(out, maxN)
    }
    /// Lean 4 kernel `Nat.mul`: returns `a * b`.
    pub static fun mul(_ a: u32, _ b: u32, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        if !BigNatPool.isValid(a, limbs, table, meta) || !BigNatPool.isValid(b, limbs, table, meta) { return 0xFFFF_FFFF }
        let sa: Span<u32> = BigNatPool.sliceOf(a, limbs, table)
        let sb: Span<u32> = BigNatPool.sliceOf(b, limbs, table)
        var out = Span<u32>(stack: 256)
        let n: usize = BigNatPool.mulLimbs(sa, sa.count, sb, sb.count, &out)
        n == 0xFFFF_FFFF ? 0xFFFF_FFFF : BigNatPool.commit(out, len0: n, &limbs, &table, &meta)
    }
    private static fun shl1AddBit(r: inout Span<u32>, lr: inout usize, bit: u32) spec { effects no_alloc, no_recursion; requires lr <= 256 && r.count >= 257 } {
        var carry: u32 = bit
        for i in 0..lr {
            let v: u32 = r[i]
            r[i] = (v << 1) | carry
            carry = v >> 31
        }
        if carry != 0 {
            r[lr] = carry
            lr +%= 1
        }
    }
    private static fun divModU32(_ a: Span<u32>, la: usize, d: u64, qOut: inout Span<u32>, lq: inout usize, rOut: inout Span<u32>, lr: inout usize) spec { effects no_alloc, no_recursion; requires la <= a.count && d > 0 && qOut.count >= 256 && rOut.count >= 1 } {
        var rem: u64 = 0
        var i: usize = la
        while i > 0 limit 257 {
            i -%= 1
            let ai: u64 = a[i]
            let cur: u64 = (rem << 32) | ai
            qOut[i] = (cur / d) as u32
            rem = cur % d
        }
        lq = BigNatPool.trimLen(qOut, la)
        if rem != 0 {
            rOut[0] = rem as u32
            lr = 1
        }
    }
    private static fun divModLimbs(_ a: Span<u32>, la: usize, _ b: Span<u32>, lb: usize, qOut: inout Span<u32>, lq: inout usize, rOut: inout Span<u32>, lr: inout usize) spec { effects no_alloc, no_recursion; requires la <= a.count && lb <= b.count && lb > 0 && qOut.count >= 256 && rOut.count >= 257 } {
        for i in 0..la { qOut[i] = 0 }
        lq = 0
        lr = 0
        if BigNatPool.cmpSlices(a, la, b, lb) < 0 {
            for i in 0..la { rOut[i] = a[i] }
            lr = la
            return
        }
        if lb == 1 {
            let d: u64 = b[0]
            BigNatPool.divModU32(a, la, d: d, &qOut, &lq, &rOut, &lr)
            return
        }
        var limbIdx: usize = la
        while limbIdx > 0 limit 257 {
            limbIdx -%= 1
            let word: u32 = a[limbIdx]
            var bitIdx: u32 = 32
            while bitIdx > 0 limit 33 {
                bitIdx -%= 1
                BigNatPool.shl1AddBit(&rOut, &lr, bit: (word >> bitIdx) & 1)
                if BigNatPool.cmpSlices(rOut, lr, b, lb) >= 0 {
                    BigNatPool.subLimbsInPlace(&rOut, &lr, b, lb)
                    qOut[limbIdx] = qOut[limbIdx] | (1 << bitIdx)
                }
            }
        }
        lq = BigNatPool.trimLen(qOut, la)
    }
    private static fun divOrMod(_ a: u32, _ b: u32, wantMod: bool, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        if !BigNatPool.isValid(a, limbs, table, meta) || !BigNatPool.isValid(b, limbs, table, meta) { return 0xFFFF_FFFF }
        let sa: Span<u32> = BigNatPool.sliceOf(a, limbs, table)
        let sb: Span<u32> = BigNatPool.sliceOf(b, limbs, table)
        if sb.count == 0 {
            return wantMod ? BigNatPool.cloneId(a, &limbs, &table, &meta) : BigNatPool.fromU64(0, &limbs, &table, &meta)
        }
        var q = Span<u32>(stack: 256)
        var r = Span<u32>(stack: 257)
        var lq: usize = 0
        var lr: usize = 0
        BigNatPool.divModLimbs(sa, sa.count, sb, sb.count, &q, &lq, &r, &lr)
        wantMod ? BigNatPool.commit(r, len0: lr, &limbs, &table, &meta) : BigNatPool.commit(q, len0: lq, &limbs, &table, &meta)
    }
    /// Lean 4 kernel `Nat.div` (`div(a, 0) == 0`).
    pub static fun div(_ a: u32, _ b: u32, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } { BigNatPool.divOrMod(a, b, wantMod: false, &limbs, &table, &meta) }
    /// Lean 4 kernel `Nat.mod` (`mod(a, 0) == a`).
    pub static fun mod(_ a: u32, _ b: u32, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } { BigNatPool.divOrMod(a, b, wantMod: true, &limbs, &table, &meta) }
    private static fun copyLimbs(dst: inout Span<u32>, _ src: Span<u32>, n: usize) spec { effects no_alloc, no_recursion; requires n <= src.count && n <= dst.count } {
        for i in 0..n { dst[i] = src[i] }
    }
    /// Lean 4 kernel `Nat.pow` with DoS cap (`exp <= 16_777_216`, fail-closed `invalidId` above cap or > 8192 bits).
    pub static fun pow(_ baseId: u32, _ expId: u32, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        if !BigNatPool.isValid(baseId, limbs, table, meta) { return 0xFFFF_FFFF }
        guard let expVal = BigNatPool.toU64(expId, limbs, table, meta) else { return 0xFFFF_FFFF }
        if expVal > BigNatPool.maxPowExp { return 0xFFFF_FFFF }
        let sb: Span<u32> = BigNatPool.sliceOf(baseId, limbs, table)
        var res = Span<u32>(stack: 256)
        res[0] = 1
        var lRes: usize = 1
        var base = Span<u32>(stack: 256)
        BigNatPool.copyLimbs(&base, sb, n: sb.count)
        var lBase: usize = sb.count
        var tmp = Span<u32>(stack: 256)
        var e: u64 = expVal
        while e > 0 limit 32 {
            if (e & 1) != 0 {
                lRes = BigNatPool.mulLimbs(res, lRes, base, lBase, &tmp)
                if lRes == 0xFFFF_FFFF { return 0xFFFF_FFFF }
                BigNatPool.copyLimbs(&res, tmp, n: lRes)
            }
            e = e >> 1
            if e > 0 {
                lBase = BigNatPool.mulLimbs(base, lBase, base, lBase, &tmp)
                if lBase == 0xFFFF_FFFF { return 0xFFFF_FFFF }
                BigNatPool.copyLimbs(&base, tmp, n: lBase)
            }
        }
        BigNatPool.commit(res, len0: lRes, &limbs, &table, &meta)
    }
    /// Lean 4 kernel `Nat.gcd` (`gcd(a, 0) == a`, `gcd(0, b) == b`, zero intermediate pool bloat).
    pub static fun gcd(_ a: u32, _ b: u32, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        if !BigNatPool.isValid(a, limbs, table, meta) || !BigNatPool.isValid(b, limbs, table, meta) { return 0xFFFF_FFFF }
        let sa: Span<u32> = BigNatPool.sliceOf(a, limbs, table)
        let sb: Span<u32> = BigNatPool.sliceOf(b, limbs, table)
        var x = Span<u32>(stack: 256)
        var y = Span<u32>(stack: 256)
        BigNatPool.copyLimbs(&x, sa, n: sa.count)
        BigNatPool.copyLimbs(&y, sb, n: sb.count)
        var lx: usize = sa.count
        var ly: usize = sb.count
        var q = Span<u32>(stack: 256)
        var r = Span<u32>(stack: 257)
        while ly > 0 limit 16_384 {
            var lq: usize = 0
            var lr: usize = 0
            BigNatPool.divModLimbs(x, lx, y, ly, &q, &lq, &r, &lr)
            BigNatPool.copyLimbs(&x, y, n: ly)
            lx = ly
            BigNatPool.copyLimbs(&y, r, n: lr)
            ly = lr
        }
        BigNatPool.commit(x, len0: lx, &limbs, &table, &meta)
    }
    private static fun bitOp(_ a: u32, _ b: u32, kind: u32, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        if !BigNatPool.isValid(a, limbs, table, meta) || !BigNatPool.isValid(b, limbs, table, meta) { return 0xFFFF_FFFF }
        let sa: Span<u32> = BigNatPool.sliceOf(a, limbs, table)
        let sb: Span<u32> = BigNatPool.sliceOf(b, limbs, table)
        let n: usize = kind == 0 ? (sa.count <= sb.count ? sa.count : sb.count) : (sa.count >= sb.count ? sa.count : sb.count)
        var out = Span<u32>(stack: 256)
        for i in 0..n {
            let av: u32 = i < sa.count ? sa[i] : 0
            let bv: u32 = i < sb.count ? sb[i] : 0
            out[i] = kind == 0 ? (av & bv) : (kind == 1 ? (av | bv) : (av ^ bv))
        }
        BigNatPool.commit(out, len0: n, &limbs, &table, &meta)
    }
    /// Lean 4 kernel `Nat.land`: bitwise AND.
    pub static fun land(_ a: u32, _ b: u32, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } { BigNatPool.bitOp(a, b, kind: 0, &limbs, &table, &meta) }
    /// Lean 4 kernel `Nat.lor`: bitwise OR.
    pub static fun lor(_ a: u32, _ b: u32, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } { BigNatPool.bitOp(a, b, kind: 1, &limbs, &table, &meta) }
    /// Lean 4 kernel `Nat.xor`: bitwise XOR.
    pub static fun xor(_ a: u32, _ b: u32, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } { BigNatPool.bitOp(a, b, kind: 2, &limbs, &table, &meta) }
    private static fun shlLimbs(_ src: Span<u32>, la: usize, wSh: usize, bSh: u32, out: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion; requires la <= src.count } {
        let outN: usize = la +% wSh +% (bSh == 0 ? 0 : 1)
        if outN > 256 || outN > out.count { return 0xFFFF_FFFF }
        for i in 0..outN { out[i] = 0 }
        var carry: u32 = 0
        for i in 0..la {
            let v: u32 = src[i]
            out[i +% wSh] = bSh == 0 ? v : ((v << bSh) | carry)
            carry = bSh == 0 ? 0 : (v >> (32 -% bSh))
        }
        if bSh != 0 { out[la +% wSh] = carry }
        outN
    }
    /// Lean 4 kernel `Nat.shiftLeft`: capped safely at `maxLimbs * 32` bits (`invalidId` on overflow).
    pub static fun shiftLeft(_ a: u32, _ shId: u32, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        if !BigNatPool.isValid(a, limbs, table, meta) { return 0xFFFF_FFFF }
        guard let sh = BigNatPool.toU64(shId, limbs, table, meta) else { return 0xFFFF_FFFF }
        if sh > 8192 { return 0xFFFF_FFFF }
        let sa: Span<u32> = BigNatPool.sliceOf(a, limbs, table)
        if sa.count == 0 || sh == 0 { return BigNatPool.cloneId(a, &limbs, &table, &meta) }
        var out = Span<u32>(stack: 256)
        let n: usize = BigNatPool.shlLimbs(sa, sa.count, wSh: (sh >> 5) as usize, bSh: (sh & 31) as u32, &out)
        n == 0xFFFF_FFFF ? 0xFFFF_FFFF : BigNatPool.commit(out, len0: n, &limbs, &table, &meta)
    }
    /// Lean 4 kernel `Nat.shiftRight`: logical right shift (`0` when shift exceeds bit length).
    pub static fun shiftRight(_ a: u32, _ shId: u32, limbs: inout Span<u32>, table: inout Span<u32>, meta: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        if !BigNatPool.isValid(a, limbs, table, meta) || !BigNatPool.isValid(shId, limbs, table, meta) { return 0xFFFF_FFFF }
        guard let sh = BigNatPool.toU64(shId, limbs, table, meta) else { return BigNatPool.fromU64(0, &limbs, &table, &meta) }
        let sa: Span<u32> = BigNatPool.sliceOf(a, limbs, table)
        let wSh = (sh >> 5) as usize
        if sh >= 8192 || wSh >= sa.count { return BigNatPool.fromU64(0, &limbs, &table, &meta) }
        let bSh = (sh & 31) as u32
        let outN: usize = sa.count -% wSh
        var out = Span<u32>(stack: 256)
        for i in 0..outN {
            let hi: u32 = (i +% 1 < outN) ? sa[i +% wSh +% 1] : 0
            out[i] = bSh == 0 ? sa[i +% wSh] : ((sa[i +% wSh] >> bSh) | (hi << (32 -% bSh)))
        }
        BigNatPool.commit(out, len0: outN, &limbs, &table, &meta)
    }
}

proof "BigNatPool invariants" {
    assert BigNatPool.invalidId == 0xFFFF_FFFF && BigNatPool.maxPowExp == 16_777_216 && BigNatPool.maxLimbs == 256
}

suite "std.formal.lean4.bignat — Lean 4.34 Kernel Nat Smoke" {
    test "64-bit boundary, div/mod 0, monus sub, and pow cap" {
        var limbs = Span<u32>(stack: 512)
        var table = Span<u32>(stack: 128)
        var meta: Span<u32> = [0, 0]
        let z: u32 = BigNatPool.fromU64(0, &limbs, &table, &meta)
        let n64: u32 = BigNatPool.parseDec(b"18446744073709551616", &limbs, &table, &meta)
        let s: u32 = BigNatPool.fromU64(7, &limbs, &table, &meta)
        expect(BigNatPool.toU64(n64, limbs, table, meta) == nil && BigNatPool.beq(BigNatPool.div(n64, z, &limbs, &table, &meta), z, limbs, table, meta))
        expect(BigNatPool.beq(BigNatPool.mod(n64, z, &limbs, &table, &meta), n64, limbs, table, meta) && BigNatPool.beq(BigNatPool.sub(s, n64, &limbs, &table, &meta), z, limbs, table, meta))
        expect(BigNatPool.pow(s, BigNatPool.fromU64(16_777_217, &limbs, &table, &meta), &limbs, &table, &meta) == BigNatPool.invalidId)
    }
}
