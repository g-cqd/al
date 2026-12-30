/// `al.std.formal.lean4.ndjson_stream` — SIMD 64B `movemask64` Streaming `lean4export 3.1.0` NDJSON Parser & `DeclTable`.
///
/// ```al
/// var w = NdjsonWire.create()
/// expect(w.wireName(0) == 0 && w.wireLevel(0) == 0 && w.errorCode == 0)
/// w.deallocate()
/// ```
proven mod al.std.formal.lean4.ndjson_stream
use al.std.collections.array
use al.std.core.tape
use al.std.encoding.json.json
use al.std.encoding.json.json_string
use al.std.encoding.json.query
use al.std.formal.lean4.arena
use al.std.formal.lean4.bignat
use al.std.formal.lean4.levels
use al.std.io.bulk_scan
use al.std.text.ascii
pub struct DeclKind: Sendable {
    pub static let axiomDecl: u8 = 1
    pub static let defDecl: u8 = 2
    pub static let opaqueDecl: u8 = 3
    pub static let thmDecl: u8 = 4
    pub static let quotDecl: u8 = 5
    pub static let indType: u8 = 6
    pub static let indCtor: u8 = 7
    pub static let indRec: u8 = 8
    pub static let errOk: u32 = 0
    pub static let errSyntax: u32 = 1
    pub static let errDanglingRef: u32 = 2
    pub static let errDuplicateDecl: u32 = 3
    pub static let errSurrogate: u32 = 4
    pub static let errUnknownTag: u32 = 5
}
pub linear struct DeclTable: Releasable {
    var meta: Array<u64>
    var typeHs: Array<u64>
    var valHs: Array<u64>
    var auxA: Array<u64>
    var auxB: Array<u64>
    var lpPool: Array<u32>
    var lpSpan: Array<u64>
    var buckets: Array<u32>
    var nextSlot: Array<u32>
    var recRules: Array<u64>
    pub static fun create() -> DeclTable {
        var dt = DeclTable(meta: Array<u64>(capacity: 64), typeHs: Array<u64>(capacity: 64), valHs: Array<u64>(capacity: 64), auxA: Array<u64>(capacity: 64), auxB: Array<u64>(capacity: 64), lpPool: Array<u32>(capacity: 64), lpSpan: Array<u64>(capacity: 64), buckets: Array<u32>(capacity: 128), nextSlot: Array<u32>(capacity: 64), recRules: Array<u64>(capacity: 64))
        for _ in 0..128 { dt.buckets.append(0xFFFF_FFFF) }
        dt
    }
    pub fun count() -> usize spec { effects no_alloc, no_recursion } { self.meta.count }
    pub fun kindAt(_ i: usize) -> u8 spec { effects no_alloc, no_recursion } { i < self.meta.count ? (((self.meta.get(i) >> 32) & 0xFF) as u8) : 0 }
    pub fun nameAt(_ i: usize) -> u32 spec { effects no_alloc, no_recursion } { i < self.meta.count ? ((self.meta.get(i) & 0xFFFF_FFFF) as u32) : 0 }
    pub fun typeAt(_ i: usize) -> u64 spec { effects no_alloc, no_recursion } { i < self.typeHs.count ? self.typeHs.get(i) : ExprHandle.invalid }
    pub fun valAt(_ i: usize) -> u64 spec { effects no_alloc, no_recursion } { i < self.valHs.count ? self.valHs.get(i) : ExprHandle.invalid }
    pub fun auxAAt(_ i: usize) -> u64 spec { effects no_alloc, no_recursion } { i < self.auxA.count ? self.auxA.get(i) : 0 }
    pub fun auxBAt(_ i: usize) -> u64 spec { effects no_alloc, no_recursion } { i < self.auxB.count ? self.auxB.get(i) : 0 }
    pub fun lpCountAt(_ i: usize) -> usize spec { effects no_alloc, no_recursion } { i < self.lpSpan.count ? ((self.lpSpan.get(i) >> 32) as usize) : 0 }
    pub fun lpAt(_ i: usize, _ k: usize) -> u32 spec { effects no_alloc, no_recursion } { self.lpPool.get(((self.lpSpan.get(i) & 0xFFFF_FFFF) as usize) +% k) }
    pub fun recRuleCountAt(_ i: usize) -> usize spec { effects no_alloc, no_recursion } { ((self.auxBAt(i) >> 40) & 0xFFFF) as usize }
    pub fun recRuleCtorAt(_ i: usize, _ k: usize) -> u32 spec { effects no_alloc, no_recursion } { (self.recRules.get(((((self.auxBAt(i) >> 16) & 0xFFFFFF) as usize) +% k) *% 2) & 0xFFFF_FFFF) as u32 }
    pub fun recRuleFieldsAt(_ i: usize, _ k: usize) -> u32 spec { effects no_alloc, no_recursion } { ((self.recRules.get(((((self.auxBAt(i) >> 16) & 0xFFFFFF) as usize) +% k) *% 2) >> 32) & 0xFFFF_FFFF) as u32 }
    pub fun recRuleRhsAt(_ i: usize, _ k: usize) -> u64 spec { effects no_alloc, no_recursion } { self.recRules.get(((((self.auxBAt(i) >> 16) & 0xFFFFFF) as usize) +% k) *% 2 +% 1) }
    pub fun recRuleTotal() -> usize spec { effects no_alloc, no_recursion } { self.recRules.count / 2 }
    pub mutating fun pushRecRule(ctorName: u32, nFields: u32, rhs: u64) {
        self.recRules.append((ctorName as u64) | ((nFields as u64) << 32))
        self.recRules.append(rhs)
    }
    private static fun mix(_ id: u32) -> usize spec { effects no_alloc, no_recursion } { (((id as u64) *% 0x9E37_79B9_7F4A_7C15) >> 32) as usize }
    pub fun findByName(_ nameId: u32) -> u32 spec { effects no_alloc, no_recursion } {
        var cur = self.buckets.get(DeclTable.mix(nameId) & (self.buckets.count -% 1))
        while cur != 0xFFFF_FFFF limit 1_048_576 {
            if self.nameAt(cur as usize) == nameId { return cur }
            cur = self.nextSlot.get(cur as usize)
        }
        0xFFFF_FFFF
    }
    pub mutating fun addDecl(kind: u8, nameId: u32, lps: Span<u32>, typeH: u64, valH: u64, auxA: u64, auxB: u64) -> bool {
        if nameId == 0 || self.findByName(nameId) != 0xFFFF_FFFF { return false }
        let idx = self.meta.count as u32
        let lpOff = self.lpPool.count as u64
        for i in 0..lps.count { self.lpPool.append(lps[i]) }
        self.meta.append((nameId as u64) | ((kind as u64) << 32))
        self.typeHs.append(typeH)
        self.valHs.append(valH)
        self.auxA.append(auxA)
        self.auxB.append(auxB)
        self.lpSpan.append(((lps.count as u64) << 32) | (lpOff & 0xFFFF_FFFF))
        let b = DeclTable.mix(nameId) & (self.buckets.count -% 1)
        self.nextSlot.append(self.buckets.get(b))
        self.buckets.set(b, idx)
        if self.meta.count *% 4 >= self.buckets.count *% 3 { self.rehash() }
        true
    }
    private mutating fun rehash() {
        let nc = self.buckets.count *% 2
        self.buckets.clear()
        for _ in 0..nc { self.buckets.append(0xFFFF_FFFF) }
        for i in 0..self.meta.count {
            let nb = DeclTable.mix(self.nameAt(i)) & (nc -% 1)
            self.nextSlot.set(i, self.buckets.get(nb))
            self.buckets.set(nb, i as u32)
        }
    }
    pub consuming fun deallocate() {
        self.meta.release()
        self.typeHs.release()
        self.valHs.release()
        self.auxA.release()
        self.auxB.release()
        self.lpPool.release()
        self.lpSpan.release()
        self.buckets.release()
        self.nextSlot.release()
        self.recRules.release()
    }
    pub consuming fun release() { self.deallocate() }
}
pub linear struct NdjsonWire: Releasable {
    var wireNames: Array<u32>
    var wireLevels: Array<u32>
    var wireExprs: Array<u64>
    var pendingBuf: Span<u8>
    var pendingLen: usize
    var natLimbs: Array<u32>
    var natSpans: Array<u64>
    pub var formatMajor: u32
    pub var formatMinor: u32
    pub var lineCount: u64
    pub var errorCode: u32
    pub static fun create() -> NdjsonWire {
        var w = NdjsonWire(wireNames: Array<u32>(capacity: 256), wireLevels: Array<u32>(capacity: 256), wireExprs: Array<u64>(capacity: 512), pendingBuf: Span<u8>.allocate(count: 4096), pendingLen: 0, natLimbs: Array<u32>(capacity: 256), natSpans: Array<u64>(capacity: 64), formatMajor: 0, formatMinor: 0, lineCount: 0, errorCode: 0)
        w.wireNames.append(0)
        w.wireLevels.append(0)
        w
    }
    pub mutating fun pushPending(_ src: Span<u8>, lo: usize, hi: usize) {
        let add = hi -% lo
        if self.pendingLen +% add > self.pendingBuf.count {
            var nc = self.pendingBuf.count *% 2
            while nc < self.pendingLen +% add limit 32 { nc *%= 2 }
            var nb = Span<u8>.allocate(count: nc)
            for i in 0..self.pendingLen { nb[i] = self.pendingBuf[i] }
            self.pendingBuf.deallocate()
            self.pendingBuf = nb
        }
        for i in 0..add { self.pendingBuf[self.pendingLen +% i] = src[lo +% i] }
        self.pendingLen +%= add
    }
    pub fun wireName(_ wi: u32) -> u32 spec { effects no_alloc, no_recursion } { (wi as usize) < self.wireNames.count ? self.wireNames.get(wi as usize) : 0xFFFF_FFFF }
    pub fun wireLevel(_ wi: u32) -> u32 spec { effects no_alloc, no_recursion } { (wi as usize) < self.wireLevels.count ? self.wireLevels.get(wi as usize) : 0xFFFF_FFFF }
    pub fun wireExpr(_ wi: u32) -> u64 spec { effects no_alloc, no_recursion } { (wi as usize) < self.wireExprs.count ? self.wireExprs.get(wi as usize) : ExprHandle.invalid }
    pub fun wireExprCount() -> usize spec { effects no_alloc, no_recursion } { self.wireExprs.count }
    pub fun natCount() -> usize spec { effects no_alloc, no_recursion } { self.natSpans.count }
    pub fun natLimbCount(_ id: u32) -> usize spec { effects no_alloc, no_recursion } { (id as usize) < self.natSpans.count ? ((self.natSpans.get(id as usize) >> 32) as usize) : 0 }
    pub fun natLimbAt(_ id: u32, _ k: usize) -> u32 spec { effects no_alloc, no_recursion } { self.natLimbs.get(((self.natSpans.get(id as usize) & 0xFFFF_FFFF) as usize) +% k) }
    pub fun natToU64(_ id: u32) -> u64? spec { effects no_alloc, no_recursion } { self.natLimbCount(id) == 0 ? 0 : (self.natLimbCount(id) == 1 ? (self.natLimbAt(id, 0) as u64) : (self.natLimbCount(id) == 2 ? ((self.natLimbAt(id, 0) as u64) | ((self.natLimbAt(id, 1) as u64) << 32)) : nil)) }
    pub mutating fun internBigNat(_ digits: Span<u8>) -> u32 {
        var limbs = Span<u32>(stack: 256)
        var tbl = Span<u32>(stack: 4)
        var meta: Span<u32> = [0, 0]
        let tid = BigNatPool.parseDec(digits, &limbs, &tbl, &meta)
        if tid == BigNatPool.invalidId { return BigNatPool.invalidId }
        let cnt = BigNatPool.limbCount(tid, limbs, tbl, meta)
        self.natSpans.append(((cnt as u64) << 32) | ((self.natLimbs.count as u64) & 0xFFFF_FFFF))
        for i in 0..cnt { self.natLimbs.append(limbs[i]) }
        (self.natSpans.count -% 1) as u32
    }
    pub mutating fun setErr(_ code: u32) -> bool spec { effects no_alloc, no_recursion } {
        if self.errorCode == 0 { self.errorCode = code }
        false
    }
    private static fun bindU32(_ arr: inout Array<u32>, _ wi: u32, _ id: u32) -> bool {
        if wi == 0 || (wi as usize) > 4_194_304 { return false }
        while arr.count <= (wi as usize) limit 4_194_304 { arr.append(0xFFFF_FFFF) }
        if arr.get(wi as usize) != 0xFFFF_FFFF { return false }
        arr.set(wi as usize, id)
        true
    }
    pub mutating fun bindName(_ wi: u32, _ id: u32) -> bool { NdjsonWire.bindU32(&self.wireNames, wi, id) ? true : self.setErr(DeclKind.errDanglingRef) }
    pub mutating fun bindLevel(_ wi: u32, _ id: u32) -> bool { (id != LevelUtil.invalidId && NdjsonWire.bindU32(&self.wireLevels, wi, id)) ? true : self.setErr(DeclKind.errDanglingRef) }
    pub mutating fun bindExpr(_ wi: u32, _ h: u64) -> bool {
        if h == ExprHandle.invalid || (wi as usize) > 4_194_304 { return self.setErr(DeclKind.errDanglingRef) }
        while self.wireExprs.count <= (wi as usize) limit 4_194_304 { self.wireExprs.append(ExprHandle.invalid) }
        if self.wireExprs.get(wi as usize) != ExprHandle.invalid { return self.setErr(DeclKind.errDanglingRef) }
        self.wireExprs.set(wi as usize, h)
        true
    }
    pub consuming fun deallocate() {
        self.wireNames.release()
        self.wireLevels.release()
        self.wireExprs.release()
        self.pendingBuf.deallocate()
        self.natLimbs.release()
        self.natSpans.release()
    }
    pub consuming fun release() { self.deallocate() }
}
pub struct TapeUtil: Sendable {
    private static fun hex4(_ s: Span<u8>, _ p: usize) -> u32 spec { effects no_alloc, no_recursion } { (p +% 4 <= s.count && ASCII.isHexDigit(s[p]) && ASCII.isHexDigit(s[p +% 1]) && ASCII.isHexDigit(s[p +% 2]) && ASCII.isHexDigit(s[p +% 3])) ? ((ASCII.hexValue(s[p]) << 12) | (ASCII.hexValue(s[p +% 1]) << 8) | (ASCII.hexValue(s[p +% 2]) << 4) | ASCII.hexValue(s[p +% 3])) : 0xFFFF_FFFF }
    private static fun stepUni(_ s: Span<u8>, _ i: usize, hi: usize) -> usize spec { effects no_alloc, no_recursion } {
        let cp = TapeUtil.hex4(s, i +% 2)
        if cp == 0xFFFF_FFFF || (cp >= 0xDC00 && cp <= 0xDFFF) { return 0 }
        let nxt = i +% 6
        if cp < 0xD800 || cp > 0xDBFF { return nxt }
        (nxt +% 6 <= hi && s[nxt] == '\\' && s[nxt +% 1] == 'u' && TapeUtil.hex4(s, nxt +% 2) >= 0xDC00 && TapeUtil.hex4(s, nxt +% 2) <= 0xDFFF) ? (nxt +% 6) : 0
    }
    pub static fun hasLoneSurrogate(_ s: Span<u8>, lo: usize, hi: usize) -> bool spec { effects no_alloc, no_recursion } {
        var i = lo
        while i < hi limit 1_048_576 {
            if s[i] == '\\' && i +% 1 < hi {
                if s[i +% 1] == 'u' {
                    let nxt = TapeUtil.stepUni(s, i, hi: hi)
                    if nxt == 0 { return true }
                    i = nxt
                } else { i +%= 2 }
                continue
            }
            i +%= 1
        }
        false
    }
    pub static fun u64At(_ buf: Span<u8>, _ tape: Span<u64>, _ idx: usize) -> u64? spec { effects no_alloc, no_recursion } {
        if idx >= tape.count || TapeSlot.tag(tape[idx]) != (JSONKind.number as u64) { return nil }
        let lo = TapeSlot.low(tape[idx]) as usize
        let len = TapeSlot.length(tape[idx]) as usize
        if len == 0 || len > 20 || lo +% len > buf.count { return nil }
        var v: u64 = 0
        for i in 0..len {
            if !ASCII.isDigit(buf[lo +% i]) { return nil }
            v = v *% 10 +% ((buf[lo +% i] -% '0') as u64)
        }
        v
    }
    pub static fun fieldU64(_ buf: Span<u8>, _ tape: Span<u64>, _ obj: usize, _ key: Span<u8>) -> u64? spec { effects no_alloc, no_recursion } { JSONQuery.member(buf, tape, object: obj, token: key, tokenLength: key.count) == JSONQuery.none ? nil : TapeUtil.u64At(buf, tape, JSONQuery.member(buf, tape, object: obj, token: key, tokenLength: key.count)) }
    pub static fun decodeStrAt(_ buf: Span<u8>, _ tape: Span<u64>, _ idx: usize, out: inout Span<u8>, outLen: inout usize) -> u32 spec { effects no_alloc, no_recursion } {
        if idx >= tape.count || TapeSlot.tag(tape[idx]) != (JSONKind.string as u64) { return DeclKind.errSyntax }
        let lo = TapeSlot.low(tape[idx]) as usize
        let hi = lo +% (TapeSlot.length(tape[idx]) as usize)
        if hi > buf.count || TapeUtil.hasLoneSurrogate(buf, lo: lo, hi: hi) { return hi > buf.count ? DeclKind.errSyntax : DeclKind.errSurrogate }
        outLen = JSONString.unescape(buf, start: lo, end: hi, &out)
        outLen > out.count ? DeclKind.errSyntax : 0
    }
    pub static fun readU32Arr(_ buf: Span<u8>, _ tape: Span<u64>, _ arrIdx: usize, out: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion } {
        if arrIdx >= tape.count || TapeSlot.tag(tape[arrIdx]) != (JSONKind.array as u64) || (TapeSlot.aux(tape[arrIdx]) as usize) > out.count { return 0xFFFF_FFFF }
        var cur = arrIdx +% 1
        for i in 0..(TapeSlot.aux(tape[arrIdx]) as usize) {
            guard let v = TapeUtil.u64At(buf, tape, cur) else { return 0xFFFF_FFFF }
            out[i] = v as u32
            cur = TapeSlot.next(after: cur as u64, tape[cur]) as usize
        }
        TapeSlot.aux(tape[arrIdx]) as usize
    }
    pub static fun strEq(_ buf: Span<u8>, _ tape: Span<u64>, _ idx: usize, _ pat: Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
        if idx >= tape.count || TapeSlot.tag(tape[idx]) != (JSONKind.string as u64) { return false }
        if (TapeSlot.length(tape[idx]) as usize) != pat.count || (TapeSlot.low(tape[idx]) as usize) +% pat.count > buf.count { return false }
        for i in 0..pat.count { if buf[(TapeSlot.low(tape[idx]) as usize) +% i] != pat[i] { return false } }
        true
    }
}
pub struct NdjsonStream: Sendable {
    private static fun mem(_ b: Span<u8>, _ t: Span<u64>, _ obj: usize, _ k: Span<u8>) -> usize spec { effects no_alloc, no_recursion } { JSONQuery.member(b, t, object: obj, token: k, tokenLength: k.count) }
    private static fun parseMetaVer(_ w: inout NdjsonWire, _ b: Span<u8>, _ t: Span<u64>, _ mObj: usize) -> bool {
        let ver = NdjsonStream.mem(b, t, mObj, b"format") == JSONQuery.none ? JSONQuery.none : NdjsonStream.mem(b, t, NdjsonStream.mem(b, t, mObj, b"format"), b"version")
        var tmp = Span<u8>(stack: 32)
        var n: usize = 0
        if ver != JSONQuery.none && TapeUtil.decodeStrAt(b, t, ver, &tmp, &n) != 0 { return w.setErr(DeclKind.errSyntax) }
        if n >= 3 && ASCII.isDigit(tmp[0]) && tmp[1] == '.' && ASCII.isDigit(tmp[2]) {
            w.formatMajor = (tmp[0] -% '0') as u32
            w.formatMinor = (tmp[2] -% '0') as u32
        }
        true
    }
    private static fun handleName(_ w: inout NdjsonWire, _ names: inout NameTable, _ b: Span<u8>, _ t: Span<u64>) -> bool {
        guard let wi = TapeUtil.fieldU64(b, t, 0, b"in") else { return w.setErr(DeclKind.errSyntax) }
        let sObj = NdjsonStream.mem(b, t, 0, b"str")
        if sObj != JSONQuery.none {
            guard let wPre = TapeUtil.fieldU64(b, t, sObj, b"pre") else { return w.setErr(DeclKind.errSyntax) }
            let preId = w.wireName(wPre as u32)
            if preId == 0xFFFF_FFFF { return w.setErr(DeclKind.errDanglingRef) }
            var tmp = Span<u8>(stack: 1024)
            var len: usize = 0
            let rc = TapeUtil.decodeStrAt(b, t, NdjsonStream.mem(b, t, sObj, b"str"), &tmp, &len)
            return rc != 0 ? w.setErr(rc) : w.bindName(wi as u32, names.internStr(pre: preId, tmp[0..len]))
        }
        let nObj = NdjsonStream.mem(b, t, 0, b"num")
        if nObj == JSONQuery.none { return w.setErr(DeclKind.errUnknownTag) }
        guard let wPre = TapeUtil.fieldU64(b, t, nObj, b"pre"), let iv = TapeUtil.fieldU64(b, t, nObj, b"i") else { return w.setErr(DeclKind.errSyntax) }
        let preId = w.wireName(wPre as u32)
        preId == 0xFFFF_FFFF ? w.setErr(DeclKind.errDanglingRef) : w.bindName(wi as u32, names.internNum(pre: preId, iv))
    }
    private static fun handleLevel(_ w: inout NdjsonWire, _ levels: inout LevelArena, _ b: Span<u8>, _ t: Span<u64>) -> bool {
        guard let wi = TapeUtil.fieldU64(b, t, 0, b"il") else { return w.setErr(DeclKind.errSyntax) }
        if let s = TapeUtil.fieldU64(b, t, 0, b"succ") {
            let la = w.wireLevel(s as u32)
            return la == 0xFFFF_FFFF ? w.setErr(DeclKind.errDanglingRef) : w.bindLevel(wi as u32, levels.mkSucc(la))
        }
        if let p = TapeUtil.fieldU64(b, t, 0, b"param") {
            let nid = w.wireName(p as u32)
            return nid == 0xFFFF_FFFF ? w.setErr(DeclKind.errDanglingRef) : w.bindLevel(wi as u32, levels.mkParam(nid))
        }
        let mx = NdjsonStream.mem(b, t, 0, b"max")
        let arrIdx = mx != JSONQuery.none ? mx : NdjsonStream.mem(b, t, 0, b"imax")
        var pair = Span<u32>(stack: 2)
        if arrIdx == JSONQuery.none || TapeUtil.readU32Arr(b, t, arrIdx, &pair) != 2 { return w.setErr(arrIdx == JSONQuery.none ? DeclKind.errUnknownTag : DeclKind.errSyntax) }
        let la = w.wireLevel(pair[0])
        let lb = w.wireLevel(pair[1])
        (la == 0xFFFF_FFFF || lb == 0xFFFF_FFFF) ? w.setErr(DeclKind.errDanglingRef) : w.bindLevel(wi as u32, mx != JSONQuery.none ? levels.mkMax(la, lb) : levels.mkIMax(la, lb))
    }
    private static fun buildConstExpr(_ w: NdjsonWire, _ levels: LevelArena, _ exprs: inout ExprArena, _ b: Span<u8>, _ t: Span<u64>, _ cObj: usize) -> u64 {
        guard let wn = TapeUtil.fieldU64(b, t, cObj, b"name") else { return ExprHandle.invalid }
        var wus = Span<u32>(stack: 32)
        let n = TapeUtil.readU32Arr(b, t, NdjsonStream.mem(b, t, cObj, b"us"), &wus)
        if w.wireName(wn as u32) == 0xFFFF_FFFF || n == 0xFFFF_FFFF { return ExprHandle.invalid }
        var hasLp = false
        for i in 0..n {
            wus[i] = w.wireLevel(wus[i])
            if wus[i] == 0xFFFF_FFFF { return ExprHandle.invalid }
            if !levels.allParamsBound(wus[i], paramNames: []) { hasLp = true }
        }
        exprs.mkConst(nameId: w.wireName(wn as u32), levels: wus[0..n], hasLevelParam: hasLp, tier: 0)
    }
    private static fun buildAppOrBinder(_ w: NdjsonWire, _ exprs: inout ExprArena, _ b: Span<u8>, _ t: Span<u64>) -> u64 {
        let aObj = NdjsonStream.mem(b, t, 0, b"app")
        let lObj = NdjsonStream.mem(b, t, 0, b"lam")
        let bObj = aObj != JSONQuery.none ? aObj : (lObj != JSONQuery.none ? lObj : NdjsonStream.mem(b, t, 0, b"forallE"))
        if bObj == JSONQuery.none { return ExprHandle.invalid }
        guard let wa = TapeUtil.fieldU64(b, t, bObj, aObj != JSONQuery.none ? b"fn" : b"type"), let wb = TapeUtil.fieldU64(b, t, bObj, aObj != JSONQuery.none ? b"arg" : b"body") else { return ExprHandle.invalid }
        (w.wireExpr(wa as u32) == ExprHandle.invalid || w.wireExpr(wb as u32) == ExprHandle.invalid) ? ExprHandle.invalid : (aObj != JSONQuery.none ? exprs.mkApp(w.wireExpr(wa as u32), w.wireExpr(wb as u32), tier: 0) : (lObj != JSONQuery.none ? exprs.mkLam(tyH: w.wireExpr(wa as u32), bodyH: w.wireExpr(wb as u32), tier: 0) : exprs.mkForallE(tyH: w.wireExpr(wa as u32), bodyH: w.wireExpr(wb as u32), tier: 0)))
    }
    private static fun buildExtraExpr(_ w: NdjsonWire, _ exprs: inout ExprArena, _ b: Span<u8>, _ t: Span<u64>) -> u64 {
        let leObj = NdjsonStream.mem(b, t, 0, b"letE")
        if leObj != JSONQuery.none {
            guard let wt = TapeUtil.fieldU64(b, t, leObj, b"type"), let wv = TapeUtil.fieldU64(b, t, leObj, b"value"), let wb = TapeUtil.fieldU64(b, t, leObj, b"body") else { return ExprHandle.invalid }
            return (w.wireExpr(wt as u32) != ExprHandle.invalid && w.wireExpr(wv as u32) != ExprHandle.invalid && w.wireExpr(wb as u32) != ExprHandle.invalid) ? exprs.mkLetE(tyH: w.wireExpr(wt as u32), valH: w.wireExpr(wv as u32), bodyH: w.wireExpr(wb as u32), tier: 0) : ExprHandle.invalid
        }
        let prObj = NdjsonStream.mem(b, t, 0, b"proj")
        if prObj != JSONQuery.none {
            guard let wn = TapeUtil.fieldU64(b, t, prObj, b"typeName"), let idx = TapeUtil.fieldU64(b, t, prObj, b"idx"), let ws = TapeUtil.fieldU64(b, t, prObj, b"struct") else { return ExprHandle.invalid }
            return (w.wireName(wn as u32) != 0xFFFF_FFFF && w.wireExpr(ws as u32) != ExprHandle.invalid) ? exprs.mkProj(typeNameId: w.wireName(wn as u32), fieldIdx: idx as u32, structH: w.wireExpr(ws as u32), tier: 0) : ExprHandle.invalid
        }
        let mdObj = NdjsonStream.mem(b, t, 0, b"mdata")
        if mdObj == JSONQuery.none { return ExprHandle.invalid }
        guard let we = TapeUtil.fieldU64(b, t, mdObj, b"expr") else { return ExprHandle.invalid }
        w.wireExpr(we as u32)
    }
    private static fun handleLitExpr(_ w: inout NdjsonWire, _ exprs: inout ExprArena, _ b: Span<u8>, _ t: Span<u64>, wi: u32, slot: usize, isNat: bool) -> bool {
        var tmp = Span<u8>(stack: 1024)
        var len: usize = 0
        let rc = TapeUtil.decodeStrAt(b, t, slot, &tmp, &len)
        if rc != 0 { return w.setErr(rc) }
        if !isNat { return w.bindExpr(wi, exprs.mkStrLit(tmp[0..len], tier: 0)) }
        let bid = w.internBigNat(tmp[0..len])
        bid == BigNatPool.invalidId ? w.setErr(DeclKind.errSyntax) : w.bindExpr(wi, exprs.mkNatLit(bid as u64, tier: 0))
    }
    private static fun handleExpr(_ w: inout NdjsonWire, _ levels: LevelArena, _ exprs: inout ExprArena, _ b: Span<u8>, _ t: Span<u64>) -> bool {
        guard let wi = TapeUtil.fieldU64(b, t, 0, b"ie") else { return w.setErr(DeclKind.errSyntax) }
        if let bv = TapeUtil.fieldU64(b, t, 0, b"bvar") { return w.bindExpr(wi as u32, exprs.mkBVar(bv as u32, tier: 0)) }
        if let sr = TapeUtil.fieldU64(b, t, 0, b"sort") {
            let lid = w.wireLevel(sr as u32)
            return lid == 0xFFFF_FFFF ? w.setErr(DeclKind.errDanglingRef) : w.bindExpr(wi as u32, exprs.mkSort(lid, hasLevelParam: !levels.allParamsBound(lid, paramNames: []), tier: 0))
        }
        let lit = NdjsonStream.mem(b, t, 0, b"natVal") != JSONQuery.none ? NdjsonStream.mem(b, t, 0, b"natVal") : NdjsonStream.mem(b, t, 0, b"strVal")
        if lit != JSONQuery.none { return NdjsonStream.handleLitExpr(&w, &exprs, b, t, wi: wi as u32, slot: lit, isNat: NdjsonStream.mem(b, t, 0, b"natVal") != JSONQuery.none) }
        let cObj = NdjsonStream.mem(b, t, 0, b"const")
        var h = cObj != JSONQuery.none ? NdjsonStream.buildConstExpr(w, levels, &exprs, b, t, cObj) : NdjsonStream.buildAppOrBinder(w, &exprs, b, t)
        if h == ExprHandle.invalid { h = NdjsonStream.buildExtraExpr(w, &exprs, b, t) }
        h == ExprHandle.invalid ? w.setErr(DeclKind.errDanglingRef) : w.bindExpr(wi as u32, h)
    }
    private static fun fieldBoolTrue(_ t: Span<u64>, _ slot: usize) -> bool spec { effects no_alloc, no_recursion } { slot != JSONQuery.none && slot < t.count && TapeSlot.tag(t[slot]) == (JSONKind.boolTrue as u64) }
    private static fun parseRecRules(_ w: NdjsonWire, _ decls: inout DeclTable, _ b: Span<u8>, _ t: Span<u64>, _ arrSlot: usize, auxB: inout u64) -> bool {
        if arrSlot == JSONQuery.none || arrSlot >= t.count || TapeSlot.tag(t[arrSlot]) != (JSONKind.array as u64) { return true }
        let cnt = TapeSlot.aux(t[arrSlot]) as usize
        let startR: u64 = decls.recRuleTotal()
        var cur = arrSlot +% 1
        for _ in 0..cnt {
            guard let wc = TapeUtil.fieldU64(b, t, cur, b"ctor"), let nf = TapeUtil.fieldU64(b, t, cur, b"nfields"), let wr = TapeUtil.fieldU64(b, t, cur, b"rhs") else { return false }
            if w.wireName(wc as u32) == 0xFFFF_FFFF || w.wireExpr(wr as u32) == ExprHandle.invalid { return false }
            decls.pushRecRule(ctorName: w.wireName(wc as u32), nFields: nf as u32, rhs: w.wireExpr(wr as u32))
            cur = TapeSlot.next(after: cur as u64, t[cur]) as usize
        }
        auxB = (auxB & 0xFFFF) | ((startR & 0xFF_FFFF) << 16) | (((cnt & 0xFFFF) as u64) << 40)
        true
    }
    private static fun packDefHints(_ b: Span<u8>, _ t: Span<u64>, _ obj: usize, _ kind: u8, auxA: inout u64, auxB: inout u64) spec { effects no_alloc, no_recursion } {
        let hs = NdjsonStream.mem(b, t, obj, b"hints")
        if hs != JSONQuery.none && TapeUtil.strEq(b, t, hs, b"abbrev") { auxA = 1 }
        else if hs != JSONQuery.none { if let rh = TapeUtil.fieldU64(b, t, hs, b"regular") { auxA = 2 | (rh << 32) } }
        let sf = NdjsonStream.mem(b, t, obj, b"safety")
        if sf != JSONQuery.none && !TapeUtil.strEq(b, t, sf, b"safe") { auxB |= TapeUtil.strEq(b, t, sf, b"unsafe") ? 0x40000 : 0x80000 }
        if NdjsonStream.fieldBoolTrue(t, NdjsonStream.mem(b, t, obj, b"isUnsafe")) { if kind == DeclKind.indRec { auxA |= (1 << 49) } else { auxB |= 0x40000 } }
    }
    private static fun packDeclAux(_ w: NdjsonWire, _ b: Span<u8>, _ t: Span<u64>, _ obj: usize, _ kind: u8, auxA: inout u64, auxB: inout u64) spec { effects no_alloc, no_recursion } {
        let np: u64 = TapeUtil.fieldU64(b, t, obj, b"numParams") ?? 0
        if kind == DeclKind.indType {
            auxA = (np & 0xFFFF) | (NdjsonStream.fieldBoolTrue(t, NdjsonStream.mem(b, t, obj, b"isRec")) ? 0x10000 : 0)
            auxB = (TapeUtil.fieldU64(b, t, obj, b"numIndices") ?? 0) & 0xFFFF
        } else if kind == DeclKind.indCtor {
            let indId: u64 = (TapeUtil.fieldU64(b, t, obj, b"induct") != nil ? w.wireName((TapeUtil.fieldU64(b, t, obj, b"induct") ?? 0) as u32) : 0)
            auxA = (np & 0xFFFF) | (((TapeUtil.fieldU64(b, t, obj, b"cidx") ?? 0) & 0xFFFF) << 16) | (indId << 32)
            auxB = (TapeUtil.fieldU64(b, t, obj, b"numFields") ?? 0) & 0xFFFF
        } else if kind == DeclKind.indRec {
            auxA = (np & 0xFFFF) | (((TapeUtil.fieldU64(b, t, obj, b"numMotives") ?? 0) & 0xFFFF) << 16) | (((TapeUtil.fieldU64(b, t, obj, b"numMinors") ?? 0) & 0xFFFF) << 32) | (NdjsonStream.fieldBoolTrue(t, NdjsonStream.mem(b, t, obj, b"k")) ? (1 << 48) : 0)
            auxB = (TapeUtil.fieldU64(b, t, obj, b"numIndices") ?? 0) & 0xFFFF
        } else {
            let ks = NdjsonStream.mem(b, t, obj, b"kind")
            if ks != JSONQuery.none { auxA = TapeUtil.strEq(b, t, ks, b"type") ? 0 : (TapeUtil.strEq(b, t, ks, b"ctor") ? 1 : (TapeUtil.strEq(b, t, ks, b"lift") ? 2 : 3)) }
        }
        NdjsonStream.packDefHints(b, t, obj, kind, &auxA, &auxB)
    }
    private static fun parseDeclLps(_ w: inout NdjsonWire, _ b: Span<u8>, _ t: Span<u64>, _ obj: usize, lps: inout Span<u32>, nLp: inout usize) -> bool {
        if NdjsonStream.mem(b, t, obj, b"levelParams") == JSONQuery.none { return true }
        nLp = TapeUtil.readU32Arr(b, t, NdjsonStream.mem(b, t, obj, b"levelParams"), &lps)
        if nLp == 0xFFFF_FFFF { return w.setErr(DeclKind.errSyntax) }
        for i in 0..nLp {
            if w.wireName(lps[i]) == 0xFFFF_FFFF { return w.setErr(DeclKind.errDanglingRef) }
            lps[i] = w.wireName(lps[i])
        }
        true
    }
    private static fun parseDeclObj(_ w: inout NdjsonWire, _ decls: inout DeclTable, _ b: Span<u8>, _ t: Span<u64>, _ obj: usize, _ kind: u8) -> bool {
        guard let wn = TapeUtil.fieldU64(b, t, obj, b"name"), let wt = TapeUtil.fieldU64(b, t, obj, b"type") else { return w.setErr(DeclKind.errSyntax) }
        if w.wireName(wn as u32) == 0xFFFF_FFFF || w.wireExpr(wt as u32) == ExprHandle.invalid { return w.setErr(DeclKind.errDanglingRef) }
        var valH = ExprHandle.invalid
        if let wv = TapeUtil.fieldU64(b, t, obj, b"value") {
            valH = w.wireExpr(wv as u32)
            if valH == ExprHandle.invalid { return w.setErr(DeclKind.errDanglingRef) }
        }
        var lps = Span<u32>(stack: 32)
        var nLp: usize = 0
        if !NdjsonStream.parseDeclLps(&w, b, t, obj, &lps, &nLp) { return false }
        var auxA: u64 = 0
        var auxB: u64 = 0
        NdjsonStream.packDeclAux(w, b, t, obj, kind, &auxA, &auxB)
        if kind == DeclKind.indRec && !NdjsonStream.parseRecRules(w, &decls, b, t, NdjsonStream.mem(b, t, obj, b"rules"), &auxB) { return w.setErr(DeclKind.errDanglingRef) }
        decls.addDecl(kind: kind, nameId: w.wireName(wn as u32), lps: lps[0..nLp], typeH: w.wireExpr(wt as u32), valH: valH, auxA: auxA, auxB: auxB) ? true : w.setErr(DeclKind.errDuplicateDecl)
    }
    private static fun parseDeclOrArr(_ w: inout NdjsonWire, _ decls: inout DeclTable, _ b: Span<u8>, _ t: Span<u64>, _ slot: usize, _ kind: u8) -> bool {
        if slot >= t.count { return w.setErr(DeclKind.errSyntax) }
        if TapeSlot.tag(t[slot]) != (JSONKind.array as u64) { return NdjsonStream.parseDeclObj(&w, &decls, b, t, slot, kind) }
        var cur = slot +% 1
        for _ in 0..(TapeSlot.aux(t[slot]) as usize) {
            if !NdjsonStream.parseDeclObj(&w, &decls, b, t, cur, kind) { return false }
            cur = TapeSlot.next(after: cur as u64, t[cur]) as usize
        }
        true
    }
    private static fun handleInductive(_ w: inout NdjsonWire, _ decls: inout DeclTable, _ b: Span<u8>, _ t: Span<u64>, _ ind: usize) -> bool {
        let t0 = NdjsonStream.mem(b, t, ind, b"types") != JSONQuery.none ? NdjsonStream.mem(b, t, ind, b"types") : NdjsonStream.mem(b, t, ind, b"inductiveVals")
        let c0 = NdjsonStream.mem(b, t, ind, b"ctors") != JSONQuery.none ? NdjsonStream.mem(b, t, ind, b"ctors") : NdjsonStream.mem(b, t, ind, b"constructorVals")
        let r0 = NdjsonStream.mem(b, t, ind, b"recs") != JSONQuery.none ? NdjsonStream.mem(b, t, ind, b"recs") : NdjsonStream.mem(b, t, ind, b"recursorVals")
        if t0 == JSONQuery.none || !NdjsonStream.parseDeclOrArr(&w, &decls, b, t, t0, DeclKind.indType) { return false }
        (c0 == JSONQuery.none || NdjsonStream.parseDeclOrArr(&w, &decls, b, t, c0, DeclKind.indCtor)) && (r0 == JSONQuery.none || NdjsonStream.parseDeclOrArr(&w, &decls, b, t, r0, DeclKind.indRec))
    }
    private static fun dispatchDecl(_ w: inout NdjsonWire, _ decls: inout DeclTable, _ b: Span<u8>, _ t: Span<u64>) -> bool {
        if NdjsonStream.mem(b, t, 0, b"meta") != JSONQuery.none { return NdjsonStream.parseMetaVer(&w, b, t, NdjsonStream.mem(b, t, 0, b"meta")) }
        if NdjsonStream.mem(b, t, 0, b"axiom") != JSONQuery.none { return NdjsonStream.parseDeclOrArr(&w, &decls, b, t, NdjsonStream.mem(b, t, 0, b"axiom"), DeclKind.axiomDecl) }
        if NdjsonStream.mem(b, t, 0, b"def") != JSONQuery.none { return NdjsonStream.parseDeclOrArr(&w, &decls, b, t, NdjsonStream.mem(b, t, 0, b"def"), DeclKind.defDecl) }
        if NdjsonStream.mem(b, t, 0, b"opaque") != JSONQuery.none { return NdjsonStream.parseDeclOrArr(&w, &decls, b, t, NdjsonStream.mem(b, t, 0, b"opaque"), DeclKind.opaqueDecl) }
        if NdjsonStream.mem(b, t, 0, b"thm") != JSONQuery.none { return NdjsonStream.parseDeclOrArr(&w, &decls, b, t, NdjsonStream.mem(b, t, 0, b"thm"), DeclKind.thmDecl) }
        if NdjsonStream.mem(b, t, 0, b"quot") != JSONQuery.none { return NdjsonStream.parseDeclOrArr(&w, &decls, b, t, NdjsonStream.mem(b, t, 0, b"quot"), DeclKind.quotDecl) }
        NdjsonStream.mem(b, t, 0, b"inductive") != JSONQuery.none ? NdjsonStream.handleInductive(&w, &decls, b, t, NdjsonStream.mem(b, t, 0, b"inductive")) : w.setErr(DeclKind.errUnknownTag)
    }
    pub static fun parseLine(_ w: inout NdjsonWire, _ names: inout NameTable, _ levels: inout LevelArena, _ exprs: inout ExprArena, _ decls: inout DeclTable, _ s: Span<u8>, lo: usize, hi: usize) -> bool {
        var a = lo
        while a < hi && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r') limit 4096 { a +%= 1 }
        if a >= hi { return true }
        w.lineCount +%= 1
        var tape = Span<u64>(stack: 2048)
        var stk = Span<u32>(stack: 128)
        if (JSONTape.parse(s[a..hi], &tape, &stk, maxDepth: 32) >> 32) != JSONStatus.ok || TapeSlot.tag(tape[0]) != (JSONKind.object as u64) { return w.setErr(DeclKind.errSyntax) }
        if NdjsonStream.mem(s[a..hi], tape, 0, b"in") != JSONQuery.none { return NdjsonStream.handleName(&w, &names, s[a..hi], tape) }
        if NdjsonStream.mem(s[a..hi], tape, 0, b"il") != JSONQuery.none { return NdjsonStream.handleLevel(&w, &levels, s[a..hi], tape) }
        if NdjsonStream.mem(s[a..hi], tape, 0, b"ie") != JSONQuery.none { return NdjsonStream.handleExpr(&w, levels, &exprs, s[a..hi], tape) }
        NdjsonStream.dispatchDecl(&w, &decls, s[a..hi], tape)
    }
    private static fun feedLineBuf(_ w: inout NdjsonWire, _ names: inout NameTable, _ levels: inout LevelArena, _ exprs: inout ExprArena, _ decls: inout DeclTable) -> bool {
        let len = w.pendingLen
        w.pendingLen = 0
        var copy = Span<u8>.allocate(count: len > 0 ? len : 1)
        defer { copy.deallocate() }
        for i in 0..len { copy[i] = w.pendingBuf[i] }
        NdjsonStream.parseLine(&w, &names, &levels, &exprs, &decls, copy, lo: 0, hi: len)
    }
    pub static fun feedChunk(_ w: inout NdjsonWire, _ names: inout NameTable, _ levels: inout LevelArena, _ exprs: inout ExprArena, _ decls: inout DeclTable, _ chunk: Span<u8>) -> bool {
        var pos: usize = 0
        while pos < chunk.count limit 4_194_304 {
            let nl = BulkByteScan.findByte(chunk, '\n', from: pos, end: chunk.count)
            if nl == chunk.count { w.pushPending(chunk, lo: pos, hi: chunk.count)
                return true }
            if w.pendingLen > 0 { w.pushPending(chunk, lo: pos, hi: nl) }
            if !(w.pendingLen > 0 ? NdjsonStream.feedLineBuf(&w, &names, &levels, &exprs, &decls) : NdjsonStream.parseLine(&w, &names, &levels, &exprs, &decls, chunk, lo: pos, hi: nl)) { return false }
            pos = nl +% 1
        }
        true
    }
    pub static fun finish(_ w: inout NdjsonWire, _ names: inout NameTable, _ levels: inout LevelArena, _ exprs: inout ExprArena, _ decls: inout DeclTable) -> bool { w.pendingLen == 0 ? (w.errorCode == 0) : NdjsonStream.feedLineBuf(&w, &names, &levels, &exprs, &decls) }
    pub static fun feedAll(_ w: inout NdjsonWire, _ names: inout NameTable, _ levels: inout LevelArena, _ exprs: inout ExprArena, _ decls: inout DeclTable, _ data: Span<u8>) -> bool { NdjsonStream.feedChunk(&w, &names, &levels, &exprs, &decls, data) && NdjsonStream.finish(&w, &names, &levels, &exprs, &decls) }
}
