/// Shared root module in the checked-in `fixtures/scale/local_diamond` fixture (`proven`).
proven mod core_d

use al.std.core.endian

pub enum OpKind {
    case add
    case mix
    case fold
}

pub struct Packet: Equatable {
    pub let hi: u64
    pub let lo: u64
}

pub struct Boxed<T> {
    pub let item: T
    pub let tag: u64
}

pub fun checkedLane(_ buf: Span<u8>, at off: usize) -> u64
spec {
    effects no_alloc, no_recursion
    requires off <= 1_000_000 && off + 4 <= buf.count && buf.count <= 1_000_000
} {
    Endian.loadLE32(buf, at: off) as u64
}

pub fun combine(_ a: u64, _ b: u64, _ kind: OpKind) -> u64
spec {
    effects no_alloc, no_recursion
} {
    let p = Packet(hi: a, lo: b)
    let eqBonus: u64 = p == Packet(hi: a, lo: b) ? 1 : 0
    let body: u64 = switch kind {
        case .add { a +% b }
        case .mix { (a *% 5) ^ b }
        case .fold { (a +% 17) ^ (b *% 3) }
    }
    body +% eqBonus
}
