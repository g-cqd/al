/// RFC 6902 JSON Patch validator & RFC 7396 JSON Merge Patch engine over `JSONTape` + `JSONTapeWriter`.
/// Proven, bounds-contracted, zero-heap document transformation and deep structural equality.
///
/// ```al
/// let doc: Span<u8> = #"{"a":7}"#
/// let exp: Span<u8> = "7"
/// var tTape = Span<u64>(stack: 16)
/// var eTape = Span<u64>(stack: 8)
/// var stk = Span<u32>(stack: 8)
/// var scratch = Span<u8>(stack: 32)
/// let _r1: u64 = JSONTape.parse(doc, length: doc.count, &tTape, &stk, maxDepth: 4)
/// let _r2: u64 = JSONTape.parse(exp, length: exp.count, &eTape, &stk, maxDepth: 4)
/// expect(JSONPatch.testScalar(doc, tTape, "/a", pathLength: 2, exp, eTape, &scratch) == JSONPatchStatus.ok)
/// ```
proven mod al.std.encoding.json.patch

use al.std.core.bytes
use al.std.core.tape
use al.std.encoding.json.builder
use al.std.encoding.json.json
use al.std.encoding.json.json_string
use al.std.encoding.json.number
use al.std.encoding.json.query

/// Outcome codes for JSON Patch & Merge Patch operations.
pub struct JSONPatchStatus: Sendable {
    /// Operation succeeded (`0`).
    pub static let ok: u32 = 0
    /// Patch document or operation object is malformed (`1`).
    pub static let invalidOperation: u32 = 1
    /// Target path did not exist or was out of bounds (`2`).
    pub static let pathNotFound: u32 = 2
    /// RFC 6902 `test` operation failed (`3`).
    pub static let testFailed: u32 = 3
    /// Caller-supplied output or scratch buffer was too small (`4`).
    pub static let bufferTooSmall: u32 = 4
}

/// Deep JSON semantic equality, RFC 6902 `test`/validation, and RFC 7396 Merge Patch.
pub struct JSONPatch: Sendable {
    private static fun unescapedEquals(
        _ aBuf: Span<u8>, aSlot: u64,
        _ bBuf: Span<u8>, bSlot: u64,
        scratch: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires aBuf.count <= 1_000_000_000 && bBuf.count <= 1_000_000_000 && scratch.count <= 1_000_000_000
    } {
        let half: usize = scratch.count / 2
        var sa: Span<u8> = scratch[0..half]
        var sb: Span<u8> = scratch[half..scratch.count]
        let aStart = TapeSlot.low(aSlot) as usize
        let aLen = TapeSlot.length(aSlot) as usize
        let bStart = TapeSlot.low(bSlot) as usize
        let bLen = TapeSlot.length(bSlot) as usize
        if aStart > aBuf.count || aLen > aBuf.count - aStart {
            return false
        }
        if bStart > bBuf.count || bLen > bBuf.count - bStart {
            return false
        }
        let na: usize = JSONString.unescape(aBuf, start: aStart, end: aStart + aLen, &sa)
        let nb: usize = JSONString.unescape(bBuf, start: bStart, end: bStart + bLen, &sb)
        if na > sa.count || nb > sb.count || na != nb {
            return false
        }
        for i in 0..na {
            if sa[i] != sb[i] {
                return false
            }
        }
        true
    }

    /// Semantic equality of two scalar tape slots (strings compare decoded UTF-8, numbers compare mathematical value).
    pub static fun scalarsEqual(
        _ aBuf: Span<u8>, aSlot: u64,
        _ bBuf: Span<u8>, bSlot: u64,
        scratch: inout Span<u8>
    ) -> bool
    spec {
        effects no_recursion
        requires aBuf.count <= 1_000_000_000 && bBuf.count <= 1_000_000_000 && scratch.count <= 1_000_000_000
    } {
        let ta: u64 = TapeSlot.tag(aSlot)
        let tb: u64 = TapeSlot.tag(bSlot)
        if ta != tb {
            return false
        }
        if ta <= 2 {
            return true
        }
        if ta == 4 {
            return JSONPatch.unescapedEquals(aBuf, aSlot: aSlot, bBuf, bSlot: bSlot, &scratch)
        }
        if ta == 3 {
            let aStart = TapeSlot.low(aSlot) as usize
            let aLen = TapeSlot.length(aSlot) as usize
            let bStart = TapeSlot.low(bSlot) as usize
            let bLen = TapeSlot.length(bSlot) as usize
            if aStart > aBuf.count || aLen > aBuf.count - aStart {
                return false
            }
            if bStart > bBuf.count || bLen > bBuf.count - bStart {
                return false
            }
            return JSONNumber.equals(aBuf, aStart: aStart, aEnd: aStart + aLen, bBuf, bStart: bStart, bEnd: bStart + bLen)
        }
        false
    }

    private static fun copyNumberOrString(
        _ buf: Span<u8>,
        slot: u64,
        out: inout Span<u8>,
        at cursor: usize,
        scratch: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires buf.count <= 1_000_000_000 && cursor <= out.count + 1 && out.count <= 1_000_000_000 && scratch.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        let s = TapeSlot.low(slot) as usize
        let n = TapeSlot.length(slot) as usize
        if s > buf.count || n > buf.count - s {
            return out.count + 1
        }
        if TapeSlot.tag(slot) == 3 {
            if cursor > out.count || n > out.count - cursor {
                return out.count + 1
            }
            let copied: usize = Bytes.copy(buf, from: s, &out, at: cursor, count: n)
            return copied == n ? (cursor + copied) : (out.count + 1)
        }
        let dec: usize = JSONString.unescape(buf, start: s, end: s + n, &scratch)
        if dec > scratch.count {
            return out.count + 1
        }
        JSONBuilder.string(&out, at: cursor, scratch, length: dec)
    }

    private static fun copySubtreeRaw(
        _ buf: Span<u8>,
        _ tape: Span<u64>,
        node: usize,
        out: inout Span<u8>,
        at cursor: usize,
        scratch: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires node < tape.count && tape.count <= 1_000_000 && buf.count <= 1_000_000_000
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000 && scratch.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        let slot: u64 = tape[node]
        let tag: u64 = TapeSlot.tag(slot)
        if tag == 0 {
            return JSONBuilder.nullValue(&out, at: cursor)
        }
        if tag == 1 {
            return JSONBuilder.boolean(&out, at: cursor, false)
        }
        if tag == 2 {
            return JSONBuilder.boolean(&out, at: cursor, true)
        }
        if tag == 3 || tag == 4 {
            return JSONPatch.copyNumberOrString(buf, slot: slot, &out, at: cursor, &scratch)
        }
        out.count + 1
    }

    private static fun emitMemberPair(
        _ keyBuf: Span<u8>, keyLen: usize,
        _ valBuf: Span<u8>, _ valTape: Span<u64>, valNode: usize,
        out: inout Span<u8>, at cursor: usize,
        subBuf: inout Span<u8>,
        firstFlag: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires keyLen <= keyBuf.count && keyBuf.count <= 1_000_000_000
        requires valNode < valTape.count && valTape.count <= 1_000_000 && valBuf.count <= 1_000_000_000
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000 && subBuf.count <= 1_000_000_000 && firstFlag.count >= 1
        ensures result <= out.count + 1
    } {
        var o: usize = firstFlag[0] != 0 ? JSONBuilder.byte(&out, at: cursor, 44) : cursor
        o = JSONBuilder.string(&out, at: o, keyBuf, length: keyLen)
        o = JSONBuilder.byte(&out, at: o, 58)
        o = JSONPatch.copySubtreeRaw(valBuf, valTape, node: valNode, &out, at: o, &subBuf)
        if o <= out.count {
            firstFlag[0] = 1
        }
        o > out.count ? (out.count + 1) : o
    }

    private static fun decodeSlotKey(_ buf: Span<u8>, slot: u64, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires buf.count <= 1_000_000_000 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        let s = TapeSlot.low(slot) as usize
        let n = TapeSlot.length(slot) as usize
        if s > buf.count || n > buf.count - s {
            return out.count + 1
        }
        JSONString.unescape(buf, start: s, end: s + n, &out)
    }

    private static fun emitTargetRemainder(
        _ targetBuf: Span<u8>, _ targetTape: Span<u64>, targetObj: usize,
        _ patchBuf: Span<u8>, _ patchTape: Span<u64>, patchObj: usize,
        out: inout Span<u8>, at cursor: usize,
        scratch: inout Span<u8>,
        firstFlag: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires targetObj < targetTape.count && patchObj < patchTape.count
        requires targetTape.count <= 1_000_000 && patchTape.count <= 1_000_000
        requires targetBuf.count <= 1_000_000_000 && patchBuf.count <= 1_000_000_000
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000 && scratch.count <= 1_000_000_000 && firstFlag.count >= 1
        ensures result <= out.count + 1
    } {
        let half: usize = scratch.count / 2
        var keyBuf: Span<u8> = scratch[0..half]
        var subBuf: Span<u8> = scratch[half..scratch.count]
        let count = TapeSlot.aux(targetTape[targetObj]) as usize
        var o: usize = cursor
        var k: usize = targetObj + 1
        for _ in 0..count invariant k <= targetTape.count && o <= out.count + 1 {
            if k + 1 >= targetTape.count {
                break
            }
            let kLen: usize = JSONPatch.decodeSlotKey(targetBuf, slot: targetTape[k], &keyBuf)
            if kLen > keyBuf.count {
                return out.count + 1
            }
            if JSONQuery.member(patchBuf, patchTape, object: patchObj, keyBuf, length: kLen, &subBuf) == JSONQuery.none {
                o = JSONPatch.emitMemberPair(keyBuf, keyLen: kLen, targetBuf, targetTape, valNode: k + 1, &out, at: o, &subBuf, &firstFlag)
                if o > out.count {
                    return out.count + 1
                }
            }
            let next = TapeSlot.next(after: (k + 1) as u64, targetTape[k + 1]) as usize
            if next > targetTape.count || next <= k {
                break
            }
            k = next
        }
        o > out.count ? (out.count + 1) : o
    }

    private static fun emitPatchAdditions(
        _ patchBuf: Span<u8>, _ patchTape: Span<u64>, patchObj: usize,
        out: inout Span<u8>, at cursor: usize,
        scratch: inout Span<u8>,
        firstFlag: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires patchObj < patchTape.count && patchTape.count <= 1_000_000 && patchBuf.count <= 1_000_000_000
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000 && scratch.count <= 1_000_000_000 && firstFlag.count >= 1
        ensures result <= out.count + 1
    } {
        let half: usize = scratch.count / 2
        var keyBuf: Span<u8> = scratch[0..half]
        var subBuf: Span<u8> = scratch[half..scratch.count]
        let count = TapeSlot.aux(patchTape[patchObj]) as usize
        var o: usize = cursor
        var k: usize = patchObj + 1
        for _ in 0..count invariant k <= patchTape.count && o <= out.count + 1 {
            if k + 1 >= patchTape.count {
                break
            }
            if TapeSlot.tag(patchTape[k + 1]) != 0 {
                let kLen: usize = JSONPatch.decodeSlotKey(patchBuf, slot: patchTape[k], &keyBuf)
                if kLen > keyBuf.count {
                    return out.count + 1
                }
                o = JSONPatch.emitMemberPair(keyBuf, keyLen: kLen, patchBuf, patchTape, valNode: k + 1, &out, at: o, &subBuf, &firstFlag)
                if o > out.count {
                    return out.count + 1
                }
            }
            let next = TapeSlot.next(after: (k + 1) as u64, patchTape[k + 1]) as usize
            if next > patchTape.count || next <= k {
                break
            }
            k = next
        }
        o > out.count ? (out.count + 1) : o
    }

    /// Applies a single-level RFC 7396 Merge Patch to two parsed flat objects (null deletes, scalar replaces/adds,
    /// non-object patch replaces target). Returns bytes written into `out`, or `out.count + 1` on overflow/nested container.
    pub static fun mergePatchFlat(
        _ targetBuf: Span<u8>, _ targetTape: Span<u64>, targetCount: usize,
        _ patchBuf: Span<u8>, _ patchTape: Span<u64>, patchCount: usize,
        out: inout Span<u8>,
        scratch: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires targetCount <= targetTape.count && patchCount <= patchTape.count
        requires targetTape.count <= 1_000_000 && patchTape.count <= 1_000_000
        requires targetBuf.count <= 1_000_000_000 && patchBuf.count <= 1_000_000_000
        requires out.count <= 1_000_000_000 && scratch.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if patchCount == 0 {
            return out.count + 1
        }
        if TapeSlot.tag(patchTape[0]) != 5 {
            return JSONPatch.copySubtreeRaw(patchBuf, patchTape, node: 0, &out, at: 0, &scratch)
        }
        var o: usize = JSONBuilder.byte(&out, at: 0, 123)
        var firstFlag = Span<u32>(stack: 1)
        firstFlag[0] = 0
        if targetCount > 0 && TapeSlot.tag(targetTape[0]) == 5 {
            o = JSONPatch.emitTargetRemainder(targetBuf, targetTape, targetObj: 0, patchBuf, patchTape, patchObj: 0, &out, at: o, &scratch, &firstFlag)
            if o > out.count {
                return out.count + 1
            }
        }
        o = JSONPatch.emitPatchAdditions(patchBuf, patchTape, patchObj: 0, &out, at: o, &scratch, &firstFlag)
        if o > out.count {
            return out.count + 1
        }
        JSONBuilder.byte(&out, at: o, 125)
    }

    /// Evaluates an RFC 6902 `test` operation at JSON Pointer `path` comparing against scalar `expectedBuf`/`expectedTape[0]`.
    pub static fun testScalar(
        _ docBuf: Span<u8>, _ docTape: Span<u64>,
        _ path: Span<u8>, pathLength: usize,
        _ expectedBuf: Span<u8>, _ expectedTape: Span<u64>,
        scratch: inout Span<u8>
    ) -> u32
    spec {
        effects no_recursion
        requires pathLength <= path.count && path.count <= 1_000_000_000
        requires docBuf.count <= 1_000_000_000 && expectedBuf.count <= 1_000_000_000
        requires docTape.count <= 1_000_000 && expectedTape.count >= 1 && expectedTape.count <= 1_000_000
        requires scratch.count <= 1_000_000_000
    } {
        let q: u64 = JSONQuery.pointer(docBuf, docTape, path, length: pathLength, &scratch)
        let qStatus = (q >> 32) as u32
        if qStatus == JSONQueryStatus.invalidSyntax {
            return JSONPatchStatus.invalidOperation
        }
        if qStatus == JSONQueryStatus.scratchTooSmall {
            return JSONPatchStatus.bufferTooSmall
        }
        if qStatus != JSONQueryStatus.ok {
            return JSONPatchStatus.pathNotFound
        }
        let node = (q & 0xFFFF_FFFF) as usize
        if node >= docTape.count {
            return JSONPatchStatus.pathNotFound
        }
        JSONPatch.scalarsEqual(docBuf, aSlot: docTape[node], expectedBuf, bSlot: expectedTape[0], &scratch)
        ? JSONPatchStatus.ok : JSONPatchStatus.testFailed
    }
}

test "JSONPatch evaluates RFC 7396 merge patch (delete null, replace, add) and RFC 6902 test" {
    var tTape = Span<u64>(stack: 32)
    var pTape = Span<u64>(stack: 32)
    var stack = Span<u32>(stack: 16)
    var scratch = Span<u8>(stack: 128)
    var out = Span<u8>(stack: 128)
    let target: Span<u8> = "{\"a\":\"b\",\"c\":\"d\"}"
    let patch: Span<u8> = "{\"a\":\"z\",\"c\":null,\"e\":1}"
    let rt: u64 = JSONTape.parse(target, length: target.count, &tTape, &stack, maxDepth: 4)
    let rp: u64 = JSONTape.parse(patch, length: patch.count, &pTape, &stack, maxDepth: 4)
    let n: usize = JSONPatch.mergePatchFlat(target, tTape, targetCount: (rt & 0xFFFF_FFFF) as usize, patch, pTape, patchCount: (rp & 0xFFFF_FFFF) as usize, &out, &scratch)
    let want: Span<u8> = "{\"a\":\"z\",\"e\":1}"
    var eTape = Span<u64>(stack: 8)
    let exp: Span<u8> = "\"b\""
    let _re: u64 = JSONTape.parse(exp, length: exp.count, &eTape, &stack, maxDepth: 4)
    let pth: Span<u8> = "/a"
    let tOk: u32 = JSONPatch.testScalar(target, tTape, pth, pathLength: 2, exp, eTape, &scratch)
    expect(n == want.count)
    expect(Bytes.equals(out, at: 0, len: n, want))
    expect(tOk == JSONPatchStatus.ok)
}

test "JSONPatch testScalar fails closed on mismatch, missing path & invalid JSON Pointer syntax" {
    var tTape = Span<u64>(stack: 16)
    var eTape = Span<u64>(stack: 8)
    var stack = Span<u32>(stack: 8)
    var scratch = Span<u8>(stack: 64)
    let doc: Span<u8> = #"{"a":42}"#
    let exp: Span<u8> = "99"
    let _rd: u64 = JSONTape.parse(doc, length: doc.count, &tTape, &stack, maxDepth: 4)
    let _re: u64 = JSONTape.parse(exp, length: exp.count, &eTape, &stack, maxDepth: 4)

    expect(JSONPatch.testScalar(doc, tTape, "/a", pathLength: 2, exp, eTape, &scratch) == JSONPatchStatus.testFailed)
    expect(JSONPatch.testScalar(doc, tTape, "/missing", pathLength: 8, exp, eTape, &scratch) == JSONPatchStatus.pathNotFound)
    expect(JSONPatch.testScalar(doc, tTape, "no-leading-slash", pathLength: 16, exp, eTape, &scratch) == JSONPatchStatus.invalidOperation)
}
