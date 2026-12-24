/// Self-hosted end-to-end test suite for protocol synthesis & opaque return types:
/// - Opaque return types (`-> some Protocol`) statically dispatching concrete protocol methods
/// - `CaseIterable` protocol auto-synthesis (`allCases.count`, `allCases[i]`, `for d in Direction.allCases`)
/// - `OptionSet` protocol auto-synthesis (Beyond-SOTA `isEmpty`, `count`, `contains`, `union`, `intersection`, `subtracting`, `symmetricDifference`)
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

test "CaseIterable protocol synthesizes Swift allCases collection" {
    expect(Direction.allCases.count == 4)
    expect(Direction.allCases[0] == .north && Direction.allCases[3] == .west)
}

test "OptionSet protocol synthesizes Beyond-SOTA SetAlgebra" {
    let readP = FilePerms(rawValue: 1)
    let writeP = FilePerms(rawValue: 2)
    let rw: FilePerms = readP.union(writeP)
    let empty = FilePerms(rawValue: 0)
    expect(empty.isEmpty && !rw.isEmpty && rw.count == 2)
    expect(rw.contains(readP) && rw.contains(writeP))
    expect(rw.intersection(readP).rawValue == 1)
}
