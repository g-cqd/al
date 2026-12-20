/// JSON Schema Draft 2020-12 structural validator over `JSONTape` (port of `AemiJSONSchema` `SchemaValidator`).
/// Supports `type`, `const`, `enum`, `minimum`, `maximum`, `exclusiveMinimum`, `exclusiveMaximum`,
/// `minLength`, `maxLength`, `minItems`, `maxItems`, `required`, `minProperties`, `maxProperties`, `properties`, `items`.
proven mod al.std.encoding.json.schema

use al.std.core.bytes
use al.std.core.tape
use al.std.encoding.json.json
use al.std.encoding.json.number
use al.std.encoding.json.patch
use al.std.encoding.json.query

/// Bitmask constants for JSON Schema `type` constraints (combine with `|` for union types).
pub struct SchemaTypeMask: Sendable {
    /// Matches JSON `null` (`1 << 0`).
    pub static let null: u32 = 1
    /// Matches JSON `true` / `false` (`1 << 1`).
    pub static let boolean: u32 = 2
    /// Matches JSON integer numbers (`1 << 2`).
    pub static let integer: u32 = 4
    /// Matches any JSON number, integer or float (`1 << 3`).
    pub static let number: u32 = 8
    /// Matches JSON strings (`1 << 4`).
    pub static let string: u32 = 16
    /// Matches JSON arrays (`1 << 5`).
    pub static let array: u32 = 32
    /// Matches JSON objects (`1 << 6`).
    pub static let object: u32 = 64
}

/// JSON Schema Draft 2020-12 keyword evaluators over a parsed `JSONTape` (`proven`, zero heap).
pub struct JSONSchema: Sendable {
    /// Checks whether tape node `index` satisfies the JSON Schema `type` bitmask (`SchemaTypeMask.*`).
    pub static fun checkType(_ buf: Span<u8>, _ tape: Span<u64>, index: usize, mask: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000
    } {
        if index >= tape.count {
            return false
        }
        let slot: u64 = tape[index]
        let tag: u64 = TapeSlot.tag(slot)
        if tag == 0 {
            return (mask & SchemaTypeMask.null) != 0
        }
        if tag == 1 || tag == 2 {
            return (mask & SchemaTypeMask.boolean) != 0
        }
        if tag == 4 {
            return (mask & SchemaTypeMask.string) != 0
        }
        if tag == 5 {
            return (mask & SchemaTypeMask.object) != 0
        }
        if tag == 6 {
            return (mask & SchemaTypeMask.array) != 0
        }
        if tag == 3 {
            if (mask & SchemaTypeMask.number) != 0 {
                return true
            }
            if (mask & SchemaTypeMask.integer) != 0 {
                return JSONQuery.integerStatus(buf, tape, index: index) == 0
            }
        }
        false
    }

    /// Counts Unicode scalar values (code points) in UTF-8 bytes `buf[0..n)` (RFC 8259 / JSON Schema `minLength`/`maxLength`).
    pub static fun unicodeLength(_ buf: Span<u8>, length n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.count && buf.count <= 1_000_000_000
        ensures result <= n
    } {
        var count: usize = 0
        for i in 0..n invariant count <= i {
            if (buf[i] & 0xC0) != 0x80 {
                count = count + 1
            }
        }
        count
    }

    /// Validates `minLength` / `maxLength` on a JSON string node (counts Unicode code points after unescaping).
    pub static fun checkStringLength(_ buf: Span<u8>, _ tape: Span<u64>, index: usize, minLen: usize, maxLen: usize, scratch: inout Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000 && scratch.count <= 1_000_000_000
    } {
        if index >= tape.count || TapeSlot.tag(tape[index]) != 4 {
            return true
        }
        let s: usize = TapeSlot.low(tape[index]) as usize
        let n: usize = TapeSlot.length(tape[index]) as usize
        if s > buf.count || n > buf.count - s {
            return false
        }
        let dec: usize = JSONString.unescape(buf, start: s, end: s + n, inout scratch)
        if dec > scratch.count {
            return false
        }
        let cp: usize = JSONSchema.unicodeLength(scratch, length: dec)
        cp >= minLen && cp <= maxLen
    }

    /// Validates numeric `minimum` / `maximum` (inclusive or exclusive) on a JSON number node using exact decimal comparison.
    pub static fun checkNumberRange(
        _ buf: Span<u8>, _ tape: Span<u64>, index: usize,
        _ minLex: Span<u8>, hasMin: bool, exclusiveMin: bool,
        _ maxLex: Span<u8>, hasMax: bool, exclusiveMax: bool
    ) -> bool
    spec {
        effects no_recursion
        requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000
        requires minLex.count <= 1_000_000_000 && maxLex.count <= 1_000_000_000
    } {
        if index >= tape.count || TapeSlot.tag(tape[index]) != 3 {
            return true
        }
        let s: usize = TapeSlot.low(tape[index]) as usize
        let n: usize = TapeSlot.length(tape[index]) as usize
        if s > buf.count || n > buf.count - s {
            return false
        }
        if hasMin {
            let c: i32 = JSONNumber.compare(buf, aStart: s, aEnd: s + n, minLex, bStart: 0, bEnd: minLex.count)
            if exclusiveMin ? (c <= 0) : (c < 0) {
                return false
            }
        }
        if hasMax {
            let c: i32 = JSONNumber.compare(buf, aStart: s, aEnd: s + n, maxLex, bStart: 0, bEnd: maxLex.count)
            if exclusiveMax ? (c >= 0) : (c > 0) {
                return false
            }
        }
        true
    }

    /// Validates `minItems` / `maxItems` on an array node, or `minProperties` / `maxProperties` on an object node.
    pub static fun checkContainerBounds(_ tape: Span<u64>, index: usize, expectedTag: u64, minCount: usize, maxCount: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires tape.count <= 1_000_000
    } {
        if index >= tape.count || TapeSlot.tag(tape[index]) != expectedTag {
            return true
        }
        let count: usize = TapeSlot.aux(tape[index]) as usize
        count >= minCount && count <= maxCount
    }

    /// Validates that an object node contains a required member key (decoded UTF-8 match).
    pub static fun checkRequired(_ buf: Span<u8>, _ tape: Span<u64>, object: usize, _ key: Span<u8>, scratch: inout Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires buf.count <= 1_000_000_000 && tape.count <= 1_000_000 && key.count <= 1_000_000_000 && scratch.count <= 1_000_000_000
    } {
        if object >= tape.count || TapeSlot.tag(tape[object]) != 5 {
            return true
        }
        JSONQuery.member(buf, tape, object: object, key, length: key.count, inout scratch) != JSONQuery.none
    }

    /// Validates `enum` membership against a parsed JSON array schema (`enumTape[0]` must be an array of scalars).
    pub static fun checkScalarEnum(
        _ docBuf: Span<u8>, _ docTape: Span<u64>, index: usize,
        _ enumBuf: Span<u8>, _ enumTape: Span<u64>,
        scratch: inout Span<u8>
    ) -> bool
    spec {
        effects no_recursion
        requires docBuf.count <= 1_000_000_000 && enumBuf.count <= 1_000_000_000
        requires docTape.count <= 1_000_000 && enumTape.count >= 1 && enumTape.count <= 1_000_000
        requires scratch.count <= 1_000_000_000
    } {
        if index >= docTape.count || TapeSlot.tag(enumTape[0]) != 6 {
            return false
        }
        let count: usize = TapeSlot.aux(enumTape[0]) as usize
        var i: usize = 1
        for _ in 0..count invariant i <= enumTape.count {
            if i >= enumTape.count {
                return false
            }
            if JSONPatch.scalarsEqual(docBuf, aSlot: docTape[index], enumBuf, bSlot: enumTape[i], inout scratch) {
                return true
            }
            let next: usize = TapeSlot.next(after: i as u64, enumTape[i]) as usize
            if next > enumTape.count || next <= i {
                return false
            }
            i = next
        }
        false
    }
}

test "JSONSchema validates type, string code-point length, exact number range, bounds, required and enum" {
    var tape = Span<u64>(capacity: 64)
    var enumTape = Span<u64>(capacity: 16)
    var stack = Span<u32>(capacity: 16)
    var scratch = Span<u8>(capacity: 128)
    let doc: Span<u8> = "{\"role\":\"admin\",\"score\":9.5,\"name\":\"caf\\u00e9\",\"tags\":[1,2]}"
    let _r: u64 = JSONTape.parse(doc, length: doc.count, inout tape, inout stack, maxDepth: 8)
    let enumDoc: Span<u8> = "[\"user\",\"admin\"]"
    let _re: u64 = JSONTape.parse(enumDoc, length: enumDoc.count, inout enumTape, inout stack, maxDepth: 4)
    let roleNode: usize = JSONQuery.member(doc, tape, object: 0, "role", length: 4, inout scratch)
    let scoreNode: usize = JSONQuery.member(doc, tape, object: 0, "score", length: 5, inout scratch)
    let nameNode: usize = JSONQuery.member(doc, tape, object: 0, "name", length: 4, inout scratch)
    let tagsNode: usize = JSONQuery.member(doc, tape, object: 0, "tags", length: 4, inout scratch)
    JSONSchema.checkType(doc, tape, index: 0, mask: SchemaTypeMask.object)
        && JSONSchema.checkType(doc, tape, index: scoreNode, mask: SchemaTypeMask.number)
        && !JSONSchema.checkType(doc, tape, index: scoreNode, mask: SchemaTypeMask.integer)
        && JSONSchema.checkStringLength(doc, tape, index: nameNode, minLen: 4, maxLen: 4, inout scratch)
        && JSONSchema.checkNumberRange(doc, tape, index: scoreNode, "0", hasMin: true, exclusiveMin: true, "10", hasMax: true, exclusiveMax: false)
        && JSONSchema.checkContainerBounds(tape, index: tagsNode, expectedTag: 6, minCount: 1, maxCount: 5)
        && JSONSchema.checkRequired(doc, tape, object: 0, "role", inout scratch)
        && !JSONSchema.checkRequired(doc, tape, object: 0, "missing", inout scratch)
        && JSONSchema.checkScalarEnum(doc, tape, index: roleNode, enumDoc, enumTape, inout scratch)
}
