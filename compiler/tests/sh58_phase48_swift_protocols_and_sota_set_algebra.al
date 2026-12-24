/// Phase 48 E2E Lock: Swift-Idiomatic `CaseIterable` (`static var allCases` zero-alloc `BidirectionalCollection`
/// + `for c in E.allCases`), Swift-Idiomatic `RawRepresentable` (`var rawValue` + fail-closed `init?(rawValue:)`),
/// and Beyond-SOTA `OptionSet` / `SetAlgebra` (hardware `popcount`/`tzcnt`/BLSI/BLSR, full Boolean lattice,
/// mutating in-place ops on `let rawValue`, wire sanitization, and CT-6 branchless predicates).
proven mod compiler.tests.sh58_phase48_swift_protocols_and_sota_set_algebra

use al.std.core.ops
use al.std.core.protocols

pub enum HttpStatus: CaseIterable, RawRepresentable {
    case ok = 200
    case created
    case accepted
    case notFound = 404
}

pub struct WireCaps: OptionSet, Equatable, Hashable, Sendable {
    pub let rawValue: u64
    pub static let empty: WireCaps = WireCaps(rawValue: 0)
    pub static let read: WireCaps = WireCaps(rawValue: 1)
    pub static let write: WireCaps = WireCaps(rawValue: 2)
    pub static let execute: WireCaps = WireCaps(rawValue: 4)
    pub static let admin: WireCaps = WireCaps(rawValue: 8)
    pub static let allKnown: WireCaps = WireCaps(rawValue: 15)
}

suite "Phase 48 — Swift CaseIterable/RawRepresentable & Beyond-SOTA OptionSet/SetAlgebra" {
    test "CaseIterable synthesizes zero-alloc allCases collection with .count, .isEmpty, [i], .first(), .last() & for-in" {
        expect(HttpStatus.allCases.count == 4)
        expect(!HttpStatus.allCases.isEmpty)
        expect(HttpStatus.allCases.startIndex == 0 && HttpStatus.allCases.endIndex == 4)
        expect(HttpStatus.allCases[0] == .ok && HttpStatus.allCases[1] == .created && HttpStatus.allCases[3] == .notFound)

        if let first = HttpStatus.allCases.first() {
            expect(first == .ok && first.rawValue == 200)
        } else {
            expect(false)
        }
        if let last = HttpStatus.allCases.last() {
            expect(last == .notFound && last.rawValue == 404)
        } else {
            expect(false)
        }

        var sumRaw: u32 = 0
        var count: usize = 0
        for s in HttpStatus.allCases {
            sumRaw +%= s.rawValue
            count +%= 1
        }
        expect(count == 4 && sumRaw == (200 +% 201 +% 202 +% 404))
    }

    test "RawRepresentable synthesizes var rawValue and fail-closed init?(rawValue:) returning nil on invalid wire values" {
        expect(HttpStatus.ok.rawValue == 200)
        expect(HttpStatus.created.rawValue == 201)
        expect(HttpStatus.accepted.rawValue == 202)
        expect(HttpStatus.notFound.rawValue == 404)

        if let hit = HttpStatus(rawValue: 202) {
            expect(hit == .accepted && hit.rawValue == 202)
        } else {
            expect(false)
        }
        let invalid: HttpStatus? = HttpStatus(rawValue: 500)
        expect(invalid == nil)
        let zeroInvalid: HttpStatus? = HttpStatus(rawValue: 0)
        expect(zeroInvalid == nil)
    }

    test "OptionSet synthesizes Beyond-SOTA Boolean lattice, hardware popcount/BLSR, mutating ops & CT-6 wire security" {
        let rw: WireCaps = WireCaps.read.union(.write)
        let rwx: WireCaps = rw.union(.execute)
        expect(WireCaps.empty.isEmpty && WireCaps.empty.count == 0 && !WireCaps.empty.isSingleton)
        expect(!rw.isEmpty && rw.count == 2 && !rw.isSingleton)
        expect(WireCaps.execute.isSingleton && WireCaps.execute.lowestBitIndex == 2)
        expect(rw.lowestBit == .read && rw.removingLowestBit() == .write)

        // Boolean Lattice laws (commutativity, absorption, strict/non-strict subset, disjoint, symDiff)
        expect(WireCaps.read.union(.write) == WireCaps.write.union(.read))
        expect(rw.union(rw.intersection(rwx)) == rw)
        expect(rw.isSubset(of: rwx) && rw.isStrictSubset(of: rwx) && !rw.isStrictSubset(of: rw))
        expect(rwx.isSuperset(of: rw) && rwx.isStrictSuperset(of: rw) && !rwx.isStrictSuperset(of: rwx))
        expect(rw.isDisjointWith(.admin) && !rw.isDisjointWith(.write))
        expect(rw.containsAny(.write) && !rw.containsAny(.admin))
        expect(rwx.subtracting(.write) == WireCaps.read.union(.execute))
        expect(rw.symmetricDifference(WireCaps.write.union(.execute)) == WireCaps.read.union(.execute))

        // Mutating in-place algebra & O(popcount) BLSR popLowestBit() iteration on `let rawValue` struct
        var cur: WireCaps = .empty
        expect(cur.insert(.read) && !cur.insert(.read))
        cur.formUnion(.execute)
        cur.formUnion(.admin)
        expect(cur.count == 3)
        expect(cur.remove(.execute) && !cur.remove(.execute) && cur.count == 2)
        cur.formSymmetricDifference(WireCaps.read.union(.write))
        expect(cur == WireCaps.write.union(.admin))
        cur.formIntersection(WireCaps.write.union(.execute).union(.admin))
        expect(cur.count == 2)

        var bitsSeen: u64 = 0
        var iters: usize = 0
        for !cur.isEmpty limit 64 {
            let bit: WireCaps = cur.popLowestBit()
            expect(bit.isSingleton)
            bitsSeen |= bit.rawValue
            iters +%= 1
        }
        expect(iters == 2 && bitsSeen == (2 | 8))

        // Security & CT-6 wire sanitization
        let untrusted = WireCaps(rawValue: 1 | 2 | 0x8000)
        expect(untrusted.hasUnknownBits(allowed: .allKnown))
        let clean: WireCaps = untrusted.masked(to: .allKnown)
        expect(!clean.hasUnknownBits(allowed: .allKnown) && clean == rw)
        expect(rwx.ctContains(.write) == 1 && rwx.ctContains(.admin) == 0)
        expect(rw.ctIsSubset(of: rwx) == 1 && rwx.ctIsSubset(of: rw) == 0)
    }
}
