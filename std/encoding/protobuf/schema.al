/// `al.std.encoding.protobuf.schema` — Zero-allocation `.proto` schema descriptor & wire-compatibility
/// breaking-change detector (`proven`, `no_alloc`, `no_recursion`), providing `AemiProtoCheck` /
/// `AemiProtobufSchema` parity (`BreakingChange`).
///
/// ```al
/// expect(ProtoBreakKind.fieldRemoved == 1 && ProtoBreakKind.wireTypeChanged == 2 && ProtoBreakKind.reservedReused == 4)
/// ```
proven mod al.std.encoding.protobuf.schema

/// Wire-compatibility breaking-change categories (`AemiProtoCheck` parity).
pub struct ProtoBreakKind: Sendable {
    /// Previously present field number was removed without reservation (`1`).
    pub static let fieldRemoved: u8 = 1
    /// Field changed its wire type (e.g. `varint` -> `lengthDelimited` or `fixed64`) (`2`).
    pub static let wireTypeChanged: u8 = 2
    /// Field name changed on an existing field number (breaks ProtoJSON / TextFormat) (`3`).
    pub static let fieldRenamed: u8 = 3
    /// Field number reused a previously reserved number (`4`).
    pub static let reservedReused: u8 = 4
    /// Field number is outside valid Protobuf range (`1..=536_870_911`) or in reserved `19_000..=19_999` (`5`).
    pub static let invalidFieldNumber: u8 = 5
    /// Duplicate field number within the same message descriptor (`6`).
    pub static let duplicateFieldNumber: u8 = 6
}

/// One message field descriptor used for schema validation and wire-compatibility diffing.
pub struct ProtoFieldDesc: Sendable {
    /// Protobuf field number (`1..=536_870_911`, excluding `19_000..=19_999`).
    pub let number: u32
    /// Wire type (`WireType.varint=0`, `fixed64=1`, `lengthDelimited=2`, `fixed32=5`).
    pub let wireType: u8
    /// 64-bit FNV-1a hash of the canonical field name (for rename detection).
    pub let nameHash: u64
    /// `true` iff this field is marked `reserved` rather than active.
    pub let isReserved: bool
}

/// One schema violation or breaking-change diagnostic emitted by `ProtoSchemaChecker`.
pub struct ProtoBreakFinding: Sendable {
    /// Violation kind (`ProtoBreakKind.*`).
    pub let kind: u8
    /// Field number involved in the violation.
    pub let fieldNumber: u32
}

/// Zero-allocation `.proto` schema validator & breaking-change detector (`proven`, `no_alloc`, `no_recursion`).
pub struct ProtoSchemaChecker: Sendable {
    /// Returns `true` iff `fieldNumber` is legal under Protobuf spec (`1..=536_870_911` and not `19_000..=19_999`).
    pub static fun isValidFieldNumber(_ fieldNumber: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (fieldNumber >= 1 && fieldNumber <= 536_870_911 && (fieldNumber < 19_000 || fieldNumber > 19_999))
    } {
        fieldNumber >= 1 && fieldNumber <= 536_870_911 && (fieldNumber < 19_000 || fieldNumber > 19_999)
    }

    /// Validates a single message descriptor for illegal field numbers and duplicate field numbers.
    /// Writes findings into `outFindings` and returns the finding count.
    pub static fun validateMessage(
        _ fields: Span<ProtoFieldDesc>,
        fieldCount: usize,
        outFindings: inout Span<ProtoBreakFinding>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires fieldCount <= fields.count && fieldCount <= 512
        ensures result <= outFindings.count
    } {
        var found: usize = 0
        for i in 0..fieldCount invariant found <= outFindings.count {
            let fi: ProtoFieldDesc = fields[i]
            if !ProtoSchemaChecker.isValidFieldNumber(fi.number) && found < outFindings.count {
                outFindings[found] = ProtoBreakFinding(kind: ProtoBreakKind.invalidFieldNumber, fieldNumber: fi.number)
                found +%= 1
            }
            for j in (i +% 1)..fieldCount {
                let fj: ProtoFieldDesc = fields[j]
                if fi.number == fj.number && found < outFindings.count {
                    outFindings[found] = ProtoBreakFinding(kind: ProtoBreakKind.duplicateFieldNumber, fieldNumber: fi.number)
                    found +%= 1
                }
            }
        }
        found
    }

    /// Looks up `fieldNumber` in `fields[0..fieldCount)`, returning its index or `fieldCount` if absent.
    private static fun findByNumber(_ fields: Span<ProtoFieldDesc>, fieldCount: usize, number: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires fieldCount <= fields.count && fieldCount <= 512
        ensures result <= fieldCount
    } {
        for i in 0..fieldCount {
            let f: ProtoFieldDesc = fields[i]
            if f.number == number {
                return i
            }
        }
        fieldCount
    }

    /// Appends one breaking-change finding if space remains, returning the updated count.
    private static fun pushFinding(
        outFindings: inout Span<ProtoBreakFinding>,
        found: usize,
        kind: u8,
        fieldNumber: u32
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires found <= outFindings.count
        ensures result >= found && result <= outFindings.count
    } {
        if found < outFindings.count {
            outFindings[found] = ProtoBreakFinding(kind: kind, fieldNumber: fieldNumber)
            return found +% 1
        }
        found
    }

    /// Compares one old field `oldF` against `newFields[0..newCount)`, appending any breaking findings.
    private static fun checkSingleField(
        oldF: ProtoFieldDesc,
        _ newFields: Span<ProtoFieldDesc>,
        newCount: usize,
        outFindings: inout Span<ProtoBreakFinding>,
        foundIn: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires newCount <= newFields.count && newCount <= 512 && foundIn <= outFindings.count
        ensures result >= foundIn && result <= outFindings.count
    } {
        var found: usize = foundIn
        let hit: usize = ProtoSchemaChecker.findByNumber(newFields, fieldCount: newCount, number: oldF.number)
        if oldF.isReserved {
            if hit < newCount {
                let nf: ProtoFieldDesc = newFields[hit]
                if !nf.isReserved {
                    found = ProtoSchemaChecker.pushFinding(&outFindings, found: found, kind: ProtoBreakKind.reservedReused, fieldNumber: oldF.number)
                }
            }
            return found
        }
        if hit >= newCount {
            return ProtoSchemaChecker.pushFinding(&outFindings, found: found, kind: ProtoBreakKind.fieldRemoved, fieldNumber: oldF.number)
        }
        let newF: ProtoFieldDesc = newFields[hit]
        if newF.isReserved {
            return ProtoSchemaChecker.pushFinding(&outFindings, found: found, kind: ProtoBreakKind.fieldRemoved, fieldNumber: oldF.number)
        }
        if oldF.wireType != newF.wireType {
            found = ProtoSchemaChecker.pushFinding(&outFindings, found: found, kind: ProtoBreakKind.wireTypeChanged, fieldNumber: oldF.number)
        }
        if oldF.nameHash != newF.nameHash {
            found = ProtoSchemaChecker.pushFinding(&outFindings, found: found, kind: ProtoBreakKind.fieldRenamed, fieldNumber: oldF.number)
        }
        found
    }

    /// Compares `oldFields[0..oldCount)` against `newFields[0..newCount)` and emits all wire/JSON
    /// breaking changes (`fieldRemoved`, `wireTypeChanged`, `fieldRenamed`, `reservedReused`).
    pub static fun checkBreakingChanges(
        _ oldFields: Span<ProtoFieldDesc>,
        oldCount: usize,
        _ newFields: Span<ProtoFieldDesc>,
        newCount: usize,
        outFindings: inout Span<ProtoBreakFinding>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires oldCount <= oldFields.count && newCount <= newFields.count && oldCount <= 512 && newCount <= 512
        ensures result <= outFindings.count
    } {
        var found: usize = 0
        for i in 0..oldCount invariant found <= outFindings.count {
            let oldF: ProtoFieldDesc = oldFields[i]
            found = ProtoSchemaChecker.checkSingleField(oldF, newFields, newCount: newCount, &outFindings, foundIn: found)
        }
        found
    }
}

suite "al.std.encoding.protobuf.schema — .proto Schema & Breaking-Change Checker" {
    test "validates field number ranges (rejecting 0 and 19000..19999) and duplicate numbers" {
        var fields = Span<ProtoFieldDesc>(stack: 4)
        fields[0] = ProtoFieldDesc(number: 1, wireType: 0, nameHash: 100, isReserved: false)
        fields[1] = ProtoFieldDesc(number: 19_001, wireType: 0, nameHash: 200, isReserved: false)
        fields[2] = ProtoFieldDesc(number: 1, wireType: 2, nameHash: 300, isReserved: false)
        var out = Span<ProtoBreakFinding>(stack: 8)
        let n: usize = ProtoSchemaChecker.validateMessage(fields, fieldCount: 3, &out)
        expect(n == 2 && ProtoSchemaChecker.isValidFieldNumber(1) && !ProtoSchemaChecker.isValidFieldNumber(0) && !ProtoSchemaChecker.isValidFieldNumber(19_500))
    }

    test "detects removed fields, wire-type changes, renames & reserved-number reuse while allowing safe additive evolution" {
        var v1 = Span<ProtoFieldDesc>(stack: 4)
        v1[0] = ProtoFieldDesc(number: 1, wireType: 0, nameHash: 11, isReserved: false)
        v1[1] = ProtoFieldDesc(number: 2, wireType: 2, nameHash: 22, isReserved: false)
        v1[2] = ProtoFieldDesc(number: 3, wireType: 0, nameHash: 33, isReserved: true)

        // Safe additive v2: keeps 1, 2, reserved 3, adds field 4
        var v2Ok = Span<ProtoFieldDesc>(stack: 4)
        v2Ok[0] = v1[0]
        v2Ok[1] = v1[1]
        v2Ok[2] = v1[2]
        v2Ok[3] = ProtoFieldDesc(number: 4, wireType: 0, nameHash: 44, isReserved: false)
        var out = Span<ProtoBreakFinding>(stack: 8)
        expect(ProtoSchemaChecker.checkBreakingChanges(v1, oldCount: 3, v2Ok, newCount: 4, &out) == 0)

        // Breaking v3: changes wireType of field 1, removes field 2, reuses reserved field 3
        var v3Bad = Span<ProtoFieldDesc>(stack: 4)
        v3Bad[0] = ProtoFieldDesc(number: 1, wireType: 2, nameHash: 11, isReserved: false)
        v3Bad[1] = ProtoFieldDesc(number: 3, wireType: 0, nameHash: 99, isReserved: false)
        let nBad: usize = ProtoSchemaChecker.checkBreakingChanges(v1, oldCount: 3, v3Bad, newCount: 2, &out)
        expect(nBad == 3)
        let b0: ProtoBreakFinding = out[0]
        let b1: ProtoBreakFinding = out[1]
        let b2: ProtoBreakFinding = out[2]
        expect(b0.kind == ProtoBreakKind.wireTypeChanged && b1.kind == ProtoBreakKind.fieldRemoved && b2.kind == ProtoBreakKind.reservedReused)
    }
}
