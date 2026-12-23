/// Self-hosted end-to-end test suite for protocol synthesis & opaque return types:
/// - Opaque return types (`-> some Protocol`) statically dispatching concrete protocol methods
/// - `CaseIterable` protocol auto-synthesis (`caseCount()`, `caseAt(_:)`)
/// - `OptionSet` protocol auto-synthesis (`isEmpty()`, `contains(_:)`, `union(_:)`, `intersection(_:)`)
mod compiler.tests.sh36_opaque_caseiterable_optionset

pub protocol Scorable {
    fun score() -> u64
}

pub struct Player: Scorable {
    pub let pts: u64
    pub fun score() -> u64 { self.pts }
}

pub fun makePlayer(n: u64) -> some Scorable {
    Player(pts: n)
}

pub enum Direction: CaseIterable {
    case north
    case south
    case east
    case west
}

pub struct FilePerms: OptionSet {
    pub let rawValue: u64
}

test "opaque return type -> some Protocol dispatches concrete methods statically" {
    let p = makePlayer(n: 42)
    expect(p.score() == 42)
}

test "CaseIterable protocol synthesizes caseCount() and caseAt(_:)" {
    expect(Direction.caseCount() == 4)
    expect(Direction.caseAt(0) == Direction.north && Direction.caseAt(3) == Direction.west)
}

test "OptionSet protocol synthesizes isEmpty, contains, union, intersection" {
    let readP = FilePerms(rawValue: 1)
    let writeP = FilePerms(rawValue: 2)
    let rw: FilePerms = readP.union(writeP)
    let empty = FilePerms(rawValue: 0)
    expect(empty.isEmpty() && !rw.isEmpty())
    expect(rw.contains(readP) && rw.contains(writeP))
    expect(rw.intersection(readP).rawValue == 1)
}
