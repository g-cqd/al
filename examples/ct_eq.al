sealed mod aemi.crypto.ct

pub fun ct_eq(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool
spec {
    effects  total, constant_time
    requires a.len == b.len
} {
    var diff: secret u8 = 0
    for i in 0..a.len {
        diff |= a[i] ^ b[i]
    }
    diff == 0
}
