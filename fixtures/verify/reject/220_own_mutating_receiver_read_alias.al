// Reject (R6-P0-5 / 1C): reading a field of a `mutating` method's receiver in the same call (`p.addVal(p.x)`)
// MUST be rejected as an exclusivity violation (`E0102`).
mod fixtures.verify.reject.own_mutating_receiver_read_alias

pub struct Counter {
    pub var x: u32
    pub mutating fun addVal(_ delta: u32) { self.x +%= delta }
}

pub fun bad() -> u32 {
    var p = Counter(x: 10)
    p.addVal(p.x)
    p.x
}
