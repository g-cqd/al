proven mod aemi.math

pub fun clamp(_ value: i32, from low: i32, to high: i32) -> i32
spec {
    effects  total
    requires low <= high
    ensures  result >= low && result <= high
} {
    if value < low { low }
    else if value > high { high }
    else { value }
}

pub fun midpoint(_ lo: usize, _ hi: usize) -> usize
spec {
    effects  total
    requires lo <= hi
    ensures  result >= lo && result <= hi
} {
    lo + ((hi - lo) >> 1)
}
