proven mod test.reject_232

struct Inner {
    let key: Secret<u64>
}

struct Outer: Codable {
    let inner: Inner
    let tag: u32
}

fun main() -> i32 {
    let o = Outer(inner: Inner(key: Secret<u64>(1)), tag: 2)
    var out = Span<u8>(stack: 64)
    let n: usize = o.encodeJson(&out)
    n as i32
}
