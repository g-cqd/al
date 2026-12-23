/// Self-hosted end-to-end test suite for Phase 23 language features:
/// - Opaque return types (`-> some Protocol`) statically dispatching concrete protocol methods
/// - `@derive(CaseIterable)` automatic synthesis (`caseCount()`, `caseAt(_:)`)
/// - `@derive(OptionSet)` automatic synthesis (`isEmpty()`, `contains(_:)`, `union(_:)`, `intersection(_:)`)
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

@derive(CaseIterable)
pub enum Direction {
    case north
    case south
    case east
    case west
}

@derive(OptionSet)
pub struct FilePerms {
    pub let rawValue: u64
}

test "opaque return type -> some Protocol dispatches concrete methods statically" {
    let p = makePlayer(n: 42)
    expect(p.score() == 42)
}

test "@derive(CaseIterable) synthesizes caseCount() and caseAt(_:)" {
    expect(Direction.caseCount() == 4)
    expect(Direction.caseAt(0) == Direction.north && Direction.caseAt(3) == Direction.west)
}

test "@derive(OptionSet) synthesizes isEmpty, contains, union, intersection" {
    let readP = FilePerms(rawValue: 1)
    let writeP = FilePerms(rawValue: 2)
    let rw: FilePerms = readP.union(writeP)
    let empty = FilePerms(rawValue: 0)
    expect(empty.isEmpty() && !rw.isEmpty())
    expect(rw.contains(readP) && rw.contains(writeP))
    expect(rw.intersection(readP).rawValue == 1)
}
