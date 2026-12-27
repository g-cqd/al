/// Flat SoA Apple Property List Document Model (`al.std.encoding.plist.document`).
///
/// Stores an entire parsed or constructed plist in 7 contiguous growable buffers inside one linear
/// RAII `PlistDocument: Releasable` (16 B per `PlistNode`, intrusive linked dict/array entries for
/// O(1) mutation without shifting, single contiguous UTF-8/data `String` arena, zero per-node mallocs).
///
/// ```al
/// var doc: PlistDocument = PlistDocument.emptyDict()
/// defer { doc.release() }
/// let r: u32 = doc.root
/// let ok: bool = doc.setString(r, key: b"Label", value: b"dev.al.plist")
/// var out = Span<u8>(stack: 32)
/// ok && doc.getString(r, key: b"Label", &out) == 12
/// ```
proven mod al.std.encoding.plist.document

use al.std.collections.array
use al.std.math.float_math
use al.std.text.string
use al.std.text.substring

/// Wire format of a parsed or emitted Apple Property List.
pub struct PlistFormat: Sendable {
    pub static var unknown: u8 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    pub static var xml: u8 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var binary: u8 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var openStep: u8 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
}

/// Canonical `PlistNode` value kind constants (100% compatible with legacy `PlistKind.*`).
pub struct PlistKind: Sendable {
    pub static var none: u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    pub static var string: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var integer: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var signedInt: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var boolTrue: u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
    pub static var boolFalse: u32 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static var array: u32 spec { effects no_alloc, no_recursion; ensures result == 5 } { 5 }
    pub static var dict: u32 spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }
    pub static var data: u32 spec { effects no_alloc, no_recursion; ensures result == 7 } { 7 }
    pub static var real: u32 spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }
    pub static var date: u32 spec { effects no_alloc, no_recursion; ensures result == 9 } { 9 }
    pub static var nullVal: u32 spec { effects no_alloc, no_recursion; ensures result == 10 } { 10 }
    pub static var unsignedInt: u32 spec { effects no_alloc, no_recursion; ensures result == 11 } { 11 }
    pub static var uid: u32 spec { effects no_alloc, no_recursion; ensures result == 12 } { 12 }
    pub static var set: u32 spec { effects no_alloc, no_recursion; ensures result == 13 } { 13 }
}

/// Typed error enum for all plist parsing, validation, security-limit, and serialization failures.
pub enum PlistError: Error, Equatable, Sendable {
    case invalidFormat
    case malformedSyntax
    case unexpectedEof
    case invalidTrailer
    case invalidMarker
    case circularReference
    case limitExceeded
    case forbiddenDtd
    case invalidUtf16
    case invalidBase64
    case invalidDate
    case invalidHex
    case nonStringDictKey
    case duplicateKey
    case notFound
    case typeMismatch
    case bufferTooSmall
}

/// Security & compatibility options controlling plist decoding (`allowLossyUtf16`, `rejectDuplicateKeys`, budgets).
pub struct PlistOptions: Sendable {
    pub let maxNodes: u32
    pub let maxDepth: u32
    pub let maxArenaBytes: usize
    pub let rejectDuplicateKeys: bool
    pub let allowLossyUtf16: bool

    /// Default hardened Apple-compatible options (strict UTF-16BE, last-wins dup keys, 65,536 nodes, 128 depth, 64 MiB arena).
    pub init(
        maxNodes: u32 = 65_536, maxDepth: u32 = 128, maxArenaBytes: usize = 67_108_864,
        rejectDuplicateKeys: bool = false, allowLossyUtf16: bool = false
    ) {
        Self(maxNodes: maxNodes, maxDepth: maxDepth, maxArenaBytes: maxArenaBytes, rejectDuplicateKeys: rejectDuplicateKeys, allowLossyUtf16: allowLossyUtf16)
    }

    /// Standard hardened defaults and strict audit presets.
    pub static fun defaults() -> PlistOptions spec { effects no_alloc, no_recursion } {
        PlistOptions(maxNodes: 65_536, maxDepth: 128, maxArenaBytes: 67_108_864, rejectDuplicateKeys: false, allowLossyUtf16: false)
    }
    pub static fun strictAudit() -> PlistOptions spec { effects no_alloc, no_recursion } {
        PlistOptions(maxNodes: 65_536, maxDepth: 128, maxArenaBytes: 67_108_864, rejectDuplicateKeys: true, allowLossyUtf16: false)
    }
}

/// 16-byte compact value view of one node in a `PlistDocument`.
pub struct PlistNode: Sendable {
    pub let kind: u8
    pub let flags: u8
    pub let aux: u16
    pub let count: u32
    pub let payload: u64
}

/// Flat SoA `linear` Apple Property List document supporting XML, `bplist00`, and OpenStep.
pub linear struct PlistDocument: Releasable {
    pub var format: u8
    pub var root: u32
    pub var hadDuplicateKeys: bool
    var nodeMeta: Array<u64>
    var nodePayload: Array<u64>
    var arrayItems: Array<u64>
    var dictKeys: Array<u32>
    var dictVals: Array<u32>
    var dictNext: Array<u32>
    var arena: String

    pub static var noNode: u32 spec { effects no_alloc, no_recursion; ensures result == 0xFFFF_FFFF } { 0xFFFF_FFFF }
    pub init(format: u8 = 1) { Self(format: format, root: 0xFFFF_FFFF, hadDuplicateKeys: false, nodeMeta: Array<u64>(), nodePayload: Array<u64>(), arrayItems: Array<u64>(), dictKeys: Array<u32>(), dictVals: Array<u32>(), dictNext: Array<u32>(), arena: String(capacity: 256)) }
    pub static fun emptyDict(format: u8 = 1) -> PlistDocument { var doc = PlistDocument(format: format)
        doc.root = doc.addDict()
        doc }
    pub var nodeCount: usize { self.nodeMeta.count }
    pub var arenaBytes: usize { self.arena.count }

    private static fun packMeta(kind: u32, flags: u8, aux: u16, count: u32) -> u64 spec { effects no_alloc, no_recursion } { ((kind & 0xFF) as u64) | ((flags as u64) << 8) | ((aux as u64) << 16) | ((count as u64) << 32) }
    /// Returns the 16-byte `PlistNode` view at `id` (or `PlistKind.none` if out of bounds).
    pub fun nodeAt(_ id: u32) -> PlistNode {
        let idx = id as usize
        if idx >= self.nodeMeta.count { return PlistNode(kind: 0, flags: 0, aux: 0, count: 0, payload: 0) }
        let m: u64 = self.nodeMeta.get(idx)
        PlistNode(kind: (m & 0xFF) as u8, flags: ((m >> 8) & 0xFF) as u8, aux: ((m >> 16) & 0xFFFF) as u16, count: (m >> 32) as u32, payload: self.nodePayload.get(idx))
    }
    /// Returns the `PlistKind` of node `id` (`PlistKind.none` if invalid).
    pub fun nodeKind(_ id: u32) -> u32 { (id as usize) < self.nodeMeta.count ? ((self.nodeMeta.get(id as usize) & 0xFF) as u32) : PlistKind.none }
    private mutating fun pushNode(kind: u32, flags: u8, count: u32, payload: u64) -> u32 { let id = self.nodeMeta.count as u32
        self.nodeMeta.append(PlistDocument.packMeta(kind: kind, flags: flags, aux: 0, count: count))
        self.nodePayload.append(payload)
        id }
    pub mutating fun addNull() -> u32 { self.pushNode(kind: PlistKind.nullVal, flags: 0, count: 0, payload: 0) }
    pub mutating fun addBool(_ v: bool) -> u32 { self.pushNode(kind: v ? PlistKind.boolTrue : PlistKind.boolFalse, flags: 0, count: 0, payload: 0) }
    pub mutating fun addInt(_ v: i64) -> u32 { self.pushNode(kind: PlistKind.signedInt, flags: 0, count: 0, payload: v as u64) }
    pub mutating fun addUInt(_ v: u64) -> u32 { self.pushNode(kind: PlistKind.unsignedInt, flags: 0, count: 0, payload: v) }
    pub mutating fun addReal(_ v: f64, wasF32: bool = false) -> u32 { self.pushNode(kind: PlistKind.real, flags: wasF32 ? 2 : 0, count: 0, payload: Math.f64ToBits(v)) }
    pub mutating fun addDate(_ appleEpochSec: f64) -> u32 { self.pushNode(kind: PlistKind.date, flags: 0, count: 0, payload: Math.f64ToBits(appleEpochSec)) }
    pub mutating fun addUid(_ uidVal: u32) -> u32 { self.pushNode(kind: PlistKind.uid, flags: 0, count: 0, payload: uidVal as u64) }
    pub mutating fun addString(_ bytes: Span<u8>) -> u32 { let off = self.arena.count as u64
        self.arena.appendBytes(bytes)
        self.pushNode(kind: PlistKind.string, flags: 0, count: bytes.count as u32, payload: off) }
    pub mutating fun addData(_ bytes: Span<u8>) -> u32 { let off = self.arena.count as u64
        self.arena.appendBytes(bytes)
        self.pushNode(kind: PlistKind.data, flags: 0, count: bytes.count as u32, payload: off) }
    pub mutating fun addStringSub(_ sub: Substring) -> u32 { let off = self.arena.count as u64
        self.arena.appendSubstring(sub)
        self.pushNode(kind: PlistKind.string, flags: 0, count: sub.count as u32, payload: off) }
    pub mutating fun addDataSub(_ sub: Substring) -> u32 { let off = self.arena.count as u64
        self.arena.appendSubstring(sub)
        self.pushNode(kind: PlistKind.data, flags: 0, count: sub.count as u32, payload: off) }
    pub mutating fun addArray() -> u32 { self.pushNode(kind: PlistKind.array, flags: 0, count: 0, payload: 0xFFFF_FFFF_FFFF_FFFF) }
    pub mutating fun addSet() -> u32 { self.pushNode(kind: PlistKind.set, flags: 0, count: 0, payload: 0xFFFF_FFFF_FFFF_FFFF) }
    pub mutating fun addDict() -> u32 { self.pushNode(kind: PlistKind.dict, flags: 0, count: 0, payload: 0xFFFF_FFFF_FFFF_FFFF) }

    /// Returns a zero-copy `Substring` view of a string or data node's bytes in the arena.
    pub fun nodeSubstring(_ id: u32) -> Substring {
        let n: PlistNode = self.nodeAt(id)
        if (n.kind as u32) != PlistKind.string && (n.kind as u32) != PlistKind.data {
            return self.arena.asSubstring().slice(from: 0, to: 0)
        }
        let off = n.payload as usize
        let len = n.count as usize
        if off > self.arena.count || len > self.arena.count -% off {
            return self.arena.asSubstring().slice(from: 0, to: 0)
        }
        self.arena.asSubstring().slice(from: off, to: off +% len)
    }

    /// Copies a string or data node's bytes into `out`, returning byte length copied.
    pub fun copyNodeBytes(_ id: u32, out: inout Span<u8>) -> usize { self.nodeSubstring(id).copyInto(&out, at: 0) }

    /// Compares two string nodes lexicographically (`< 0` if `a < b`, `0` if equal, `> 0` if `a > b`).
    pub fun compareStrings(_ a: u32, _ b: u32) -> i32 {
        let sa: Substring = self.nodeSubstring(a)
        let sb: Substring = self.nodeSubstring(b)
        let lim: usize = sa.count < sb.count ? sa.count : sb.count
        for i in 0..lim {
            let ca: u8 = sa.byteAt(i)
            let cb: u8 = sb.byteAt(i)
            if ca != cb { return ca < cb ? -1 : 1 }
        }
        sa.count < sb.count ? -1 : (sa.count > sb.count ? 1 : 0)
    }

    /// Appends `valNode` to an array or set container (`O(1)` tail-linked).
    pub mutating fun arrayAppend(_ arrId: u32, _ valNode: u32) -> bool {
        let idx = arrId as usize
        if idx >= self.nodeMeta.count { return false }
        let n: PlistNode = self.nodeAt(arrId)
        if (n.kind as u32) != PlistKind.array && (n.kind as u32) != PlistKind.set { return false }
        let linkIdx = self.arrayItems.count as u32
        self.arrayItems.append((valNode as u64) | (0xFFFF_FFFF << 32))
        let head = (n.payload & 0xFFFF_FFFF) as u32
        let tail = (n.payload >> 32) as u32
        if head == 0xFFFF_FFFF {
            self.nodePayload.set(idx, (linkIdx as u64) | ((linkIdx as u64) << 32))
        } else {
            let oldVal: u64 = self.arrayItems.get(tail as usize) & 0xFFFF_FFFF
            self.arrayItems.set(tail as usize, oldVal | ((linkIdx as u64) << 32))
            self.nodePayload.set(idx, (head as u64) | ((linkIdx as u64) << 32))
        }
        self.nodeMeta.set(idx, PlistDocument.packMeta(kind: n.kind as u32, flags: n.flags, aux: n.aux, count: n.count +% 1))
        true
    }

    /// Appends a new string node to array `arrId`.
    pub mutating fun arrayAppendString(_ arrId: u32, value: Span<u8>) -> bool { let s: u32 = self.addString(value)
        self.arrayAppend(arrId, s) }

    /// Returns the number of elements in array/set `arrId`.
    pub fun arrayCount(_ arrId: u32) -> usize {
        let n: PlistNode = self.nodeAt(arrId)
        ((n.kind as u32) == PlistKind.array || (n.kind as u32) == PlistKind.set) ? (n.count as usize) : 0
    }

    /// Returns the child node ID at `index` in array/set `arrId` (or `PlistDocument.noNode`).
    pub fun arrayItemAt(_ arrId: u32, index: usize) -> u32 {
        let n: PlistNode = self.nodeAt(arrId)
        if ((n.kind as u32) != PlistKind.array && (n.kind as u32) != PlistKind.set) || index >= (n.count as usize) { return PlistDocument.noNode }
        var cur = (n.payload & 0xFFFF_FFFF) as u32
        var i: usize = 0
        while cur != 0xFFFF_FFFF && (cur as usize) < self.arrayItems.count limit self.arrayItems.count {
            let entry: u64 = self.arrayItems.get(cur as usize)
            if i == index { return (entry & 0xFFFF_FFFF) as u32 }
            cur = (entry >> 32) as u32
            i +%= 1
        }
        PlistDocument.noNode
    }

    /// Collects all child node IDs of array/set `arrId` into `out`, returning count written.
    pub fun collectArrayItems(_ arrId: u32, out: inout Span<u32>) -> usize {
        let n: PlistNode = self.nodeAt(arrId)
        if (n.kind as u32) != PlistKind.array && (n.kind as u32) != PlistKind.set { return 0 }
        var cur = (n.payload & 0xFFFF_FFFF) as u32
        var w: usize = 0
        while cur != 0xFFFF_FFFF && (cur as usize) < self.arrayItems.count && w < out.count limit self.arrayItems.count {
            let entry: u64 = self.arrayItems.get(cur as usize)
            out[w] = (entry & 0xFFFF_FFFF) as u32
            w +%= 1
            cur = (entry >> 32) as u32
        }
        w
    }

    /// Looks up `key` inside dictionary `dictId`, returning the value node ID (or `PlistDocument.noNode`).
    pub fun lookup(_ dictId: u32, key: Span<u8>) -> u32 {
        let n: PlistNode = self.nodeAt(dictId)
        if (n.kind as u32) != PlistKind.dict { return PlistDocument.noNode }
        var cur = (n.payload & 0xFFFF_FFFF) as u32
        while cur != 0xFFFF_FFFF && (cur as usize) < self.dictKeys.count limit self.dictKeys.count {
            let vNode: u32 = self.dictVals.get(cur as usize)
            if vNode != PlistDocument.noNode && self.nodeSubstring(self.dictKeys.get(cur as usize)).equalsLiteral(key) { return vNode }
            cur = self.dictNext.get(cur as usize)
        }
        PlistDocument.noNode
    }

    /// Traverses slash-separated dictionary keys (e.g. `b"EnvironmentVariables/PATH"`) from `self.root`.
    pub fun lookupPath(_ path: Span<u8>) -> u32 {
        var cur: u32 = self.root
        var start: usize = 0
        while start < path.count && cur != PlistDocument.noNode limit path.count {
            var end: usize = start
            while end < path.count && path[end] != '/' limit path.count { end +%= 1 }
            if end > start { cur = self.lookup(cur, key: path[start..end]) }
            start = end < path.count ? (end +% 1) : path.count
        }
        cur
    }

    /// Inserts or updates `(keyNode, valNode)` in dictionary `dictId` using **CWE-436 last-wins** semantics.
    pub mutating fun dictPutNode(_ dictId: u32, keyNode: u32, valNode: u32, rejectDuplicate: bool = false) -> bool {
        let idx = dictId as usize
        if idx >= self.nodeMeta.count || self.nodeKind(dictId) != PlistKind.dict { return false }
        let n: PlistNode = self.nodeAt(dictId)
        let keySub: Substring = self.nodeSubstring(keyNode)
        var cur = (n.payload & 0xFFFF_FFFF) as u32
        while cur != 0xFFFF_FFFF && (cur as usize) < self.dictKeys.count limit self.dictKeys.count {
            if self.dictVals.get(cur as usize) != PlistDocument.noNode && self.nodeSubstring(self.dictKeys.get(cur as usize)).equals(keySub) {
                self.hadDuplicateKeys = true
                if rejectDuplicate { return false }
                self.dictVals.set(cur as usize, valNode)
                return true
            }
            cur = self.dictNext.get(cur as usize)
        }
        let eIdx = self.dictKeys.count as u32
        self.dictKeys.append(keyNode)
        self.dictVals.append(valNode)
        self.dictNext.append(0xFFFF_FFFF)
        let head = (n.payload & 0xFFFF_FFFF) as u32
        let tail = (n.payload >> 32) as u32
        if head == 0xFFFF_FFFF {
            self.nodePayload.set(idx, (eIdx as u64) | ((eIdx as u64) << 32))
        } else {
            self.dictNext.set(tail as usize, eIdx)
            self.nodePayload.set(idx, (head as u64) | ((eIdx as u64) << 32))
        }
        self.nodeMeta.set(idx, PlistDocument.packMeta(kind: PlistKind.dict, flags: n.flags, aux: n.aux, count: n.count +% 1))
        true
    }

    /// Typed dictionary setters (`CWE-436` last-wins): node, string, bool, signed/unsigned int, real, date, UID, data.
    pub mutating fun setNode(_ dictId: u32, key: Span<u8>, valNode: u32) -> bool { let k: u32 = self.addString(key)
        self.dictPutNode(dictId, keyNode: k, valNode: valNode, rejectDuplicate: false) }
    pub mutating fun setString(_ dictId: u32, key: Span<u8>, value: Span<u8>) -> bool { let v: u32 = self.addString(value)
        self.setNode(dictId, key: key, valNode: v) }
    pub mutating fun setBool(_ dictId: u32, key: Span<u8>, value: bool) -> bool { let v: u32 = self.addBool(value)
        self.setNode(dictId, key: key, valNode: v) }
    pub mutating fun setInt(_ dictId: u32, key: Span<u8>, value: i64) -> bool { let v: u32 = self.addInt(value)
        self.setNode(dictId, key: key, valNode: v) }
    pub mutating fun setUInt(_ dictId: u32, key: Span<u8>, value: u64) -> bool { let v: u32 = self.addUInt(value)
        self.setNode(dictId, key: key, valNode: v) }
    pub mutating fun setReal(_ dictId: u32, key: Span<u8>, value: f64) -> bool { let v: u32 = self.addReal(value, wasF32: false)
        self.setNode(dictId, key: key, valNode: v) }
    pub mutating fun setDate(_ dictId: u32, key: Span<u8>, appleSec: f64) -> bool { let v: u32 = self.addDate(appleSec)
        self.setNode(dictId, key: key, valNode: v) }
    pub mutating fun setUid(_ dictId: u32, key: Span<u8>, value: u32) -> bool { let v: u32 = self.addUid(value)
        self.setNode(dictId, key: key, valNode: v) }
    pub mutating fun setData(_ dictId: u32, key: Span<u8>, value: Span<u8>) -> bool { let v: u32 = self.addData(value)
        self.setNode(dictId, key: key, valNode: v) }

    /// Removes `key` from dictionary `dictId` (`O(1)` tombstone), returning `true` if found.
    pub mutating fun removeKey(_ dictId: u32, key: Span<u8>) -> bool {
        let idx = dictId as usize
        if idx >= self.nodeMeta.count || self.nodeKind(dictId) != PlistKind.dict { return false }
        let n: PlistNode = self.nodeAt(dictId)
        var cur = (n.payload & 0xFFFF_FFFF) as u32
        while cur != 0xFFFF_FFFF && (cur as usize) < self.dictKeys.count limit self.dictKeys.count {
            if self.dictVals.get(cur as usize) != PlistDocument.noNode && self.nodeSubstring(self.dictKeys.get(cur as usize)).equalsLiteral(key) {
                self.dictVals.set(cur as usize, PlistDocument.noNode)
                self.nodeMeta.set(idx, PlistDocument.packMeta(kind: PlistKind.dict, flags: n.flags, aux: n.aux, count: n.count > 0 ? (n.count -% 1) : 0))
                return true
            }
            cur = self.dictNext.get(cur as usize)
        }
        false
    }

    /// Number of active entries in dictionary `dictId`.
    pub fun dictCount(_ dictId: u32) -> usize { self.nodeKind(dictId) == PlistKind.dict ? (self.nodeAt(dictId).count as usize) : 0 }

    /// Collects all active `(keyNode, valNode)` pairs of dictionary `dictId` into `(outKeys, outVals)`.
    pub fun collectDictEntries(_ dictId: u32, outKeys: inout Span<u32>, outVals: inout Span<u32>) -> usize {
        let n: PlistNode = self.nodeAt(dictId)
        if (n.kind as u32) != PlistKind.dict { return 0 }
        var cur = (n.payload & 0xFFFF_FFFF) as u32
        var w: usize = 0
        while cur != 0xFFFF_FFFF && (cur as usize) < self.dictKeys.count && w < outKeys.count && w < outVals.count limit self.dictKeys.count {
            let vNode: u32 = self.dictVals.get(cur as usize)
            if vNode != PlistDocument.noNode { outKeys[w] = self.dictKeys.get(cur as usize)
                outVals[w] = vNode
                w +%= 1 }
            cur = self.dictNext.get(cur as usize)
        }
        w
    }

    /// Sorts parallel `(keys, vals)[0..count]` lexicographically by key string (insertion sort, `no_alloc`).
    pub fun sortDictEntries(keys: inout Span<u32>, vals: inout Span<u32>, count: usize) {
        if count <= 1 { return }
        for i in 1..count {
            let k: u32 = keys[i]
            let v: u32 = vals[i]
            var j: usize = i
            while j > 0 && self.compareStrings(keys[j -% 1], k) > 0 limit count {
                keys[j] = keys[j -% 1]
                vals[j] = vals[j -% 1]
                j -%= 1
            }
            keys[j] = k
            vals[j] = v
        }
    }

    /// Typed dictionary getters: string, raw data, signed/unsigned int, bool, real, date, and UID.
    pub fun getString(_ dictId: u32, key: Span<u8>, out: inout Span<u8>) -> usize { let vn: u32 = self.lookup(dictId, key: key)
        self.nodeKind(vn) == PlistKind.string ? self.copyNodeBytes(vn, &out) : 0 }
    pub fun getData(_ dictId: u32, key: Span<u8>, out: inout Span<u8>) -> usize { let vn: u32 = self.lookup(dictId, key: key)
        self.nodeKind(vn) == PlistKind.data ? self.copyNodeBytes(vn, &out) : 0 }
    pub fun getInt(_ dictId: u32, key: Span<u8>, okOut: inout Span<bool>) -> i64 spec { requires okOut.count >= 1 } {
        okOut[0] = false
        let vn: u32 = self.lookup(dictId, key: key)
        let k: u32 = self.nodeKind(vn)
        if k == PlistKind.signedInt { okOut[0] = true
            return self.nodeAt(vn).payload as i64 }
        if k == PlistKind.unsignedInt && self.nodeAt(vn).payload <= 0x7FFF_FFFF_FFFF_FFFF { okOut[0] = true
            return self.nodeAt(vn).payload as i64 }
        0
    }
    pub fun getUInt(_ dictId: u32, key: Span<u8>, okOut: inout Span<bool>) -> u64 spec { requires okOut.count >= 1 } {
        okOut[0] = false
        let vn: u32 = self.lookup(dictId, key: key)
        let k: u32 = self.nodeKind(vn)
        if k == PlistKind.unsignedInt { okOut[0] = true
            return self.nodeAt(vn).payload }
        if k == PlistKind.signedInt && (self.nodeAt(vn).payload as i64) >= 0 { okOut[0] = true
            return self.nodeAt(vn).payload }
        0
    }
    pub fun getBool(_ dictId: u32, key: Span<u8>, okOut: inout Span<bool>) -> bool spec { requires okOut.count >= 1 } {
        okOut[0] = false
        let k: u32 = self.nodeKind(self.lookup(dictId, key: key))
        if k == PlistKind.boolTrue || k == PlistKind.boolFalse { okOut[0] = true
            return k == PlistKind.boolTrue }
        false
    }
    pub fun getReal(_ dictId: u32, key: Span<u8>, okOut: inout Span<bool>) -> f64 spec { requires okOut.count >= 1 } {
        okOut[0] = false
        let vn: u32 = self.lookup(dictId, key: key)
        if self.nodeKind(vn) != PlistKind.real { return 0.0 }
        okOut[0] = true
        Math.bitsToF64(self.nodeAt(vn).payload)
    }
    pub fun getDate(_ dictId: u32, key: Span<u8>, okOut: inout Span<bool>) -> f64 spec { requires okOut.count >= 1 } {
        okOut[0] = false
        let vn: u32 = self.lookup(dictId, key: key)
        if self.nodeKind(vn) != PlistKind.date { return 0.0 }
        okOut[0] = true
        Math.bitsToF64(self.nodeAt(vn).payload)
    }
    pub fun getUid(_ dictId: u32, key: Span<u8>, okOut: inout Span<bool>) -> u32 spec { requires okOut.count >= 1 } {
        okOut[0] = false
        let vn: u32 = self.lookup(dictId, key: key)
        if self.nodeKind(vn) == PlistKind.uid { okOut[0] = true
            return self.nodeAt(vn).payload as u32 }
        if self.nodeKind(vn) == PlistKind.dict && self.dictCount(vn) == 1 {
            let v: u64 = self.getUInt(vn, key: b"CF$UID", &okOut)
            if okOut[0] == true && v <= 0xFFFF_FFFF { return v as u32 }
            okOut[0] = false
        }
        0
    }
    /// Deterministically releases all 7 backing buffers (`0` leaks).
    pub consuming fun release() { self.nodeMeta.release()
        self.nodePayload.release()
        self.arrayItems.release()
        self.dictKeys.release()
        self.dictVals.release()
        self.dictNext.release()
        self.arena.release() }
}
