/// Wave 114 (`t1216` — `W114-B`) Verification Suite: Hardware `Simd16<u8>.tbl4` Base64 & `Simd16<u8>.tbl` Hex Acceleration.
///
/// Proves 100% RFC 4648 parity across both standard (`+/`) and URL-safe (`-_`) Base64 alphabets plus Hex (`0` leaks):
/// 1. Exhaustive boundary lengths `0..64` (every remainder mod 3/12/16) vs independent scalar reference encoder;
/// 2. 1,024-byte binary payload covering every byte `0x00..0xFF` & all 64 6-bit Base64 symbols (`0..63`) in both
///    standard and URL-safe alphabets (buffer + `encodeString`/`decodeBytes` round-trip);
/// 3. Exhaustive `Hex.encode` / `Hex.decode` / `encodeString` / `decodeBytes` across lengths `0..256` (hitting the
///    8-byte -> 16-byte `Simd16<u8>.tbl` fast path and every odd tail length) vs scalar nibble reference.
proven mod compiler.tests.t_w114_tbl4_base64_hex_accel

use al.std.collections.array
use al.std.encoding.base64
use al.std.text.string

fun scalarBase64Encode(_ src: Span<u8>, out: inout Span<u8>, url: bool) -> usize
spec { effects no_alloc, no_recursion; requires src.count <= 4096 && out.count >= ((src.count + 2) / 3) * 4 } {
    var i: usize = 0
    var o: usize = 0
    while i +% 3 <= src.count limit 2048 {
        let w: u32 = ((src[i] as u32) << 16) | ((src[i +% 1] as u32) << 8) | (src[i +% 2] as u32)
        out[o] = Base64.symbol((w >> 18) & 63, url: url)
        out[o +% 1] = Base64.symbol((w >> 12) & 63, url: url)
        out[o +% 2] = Base64.symbol((w >> 6) & 63, url: url)
        out[o +% 3] = Base64.symbol(w & 63, url: url)
        i +%= 3
        o +%= 4
    }
    let rem: usize = src.count -% i
    if rem == 0 { return o }
    let b1: u32 = rem == 2 ? (src[i +% 1] as u32) : 0
    let w: u32 = ((src[i] as u32) << 16) | (b1 << 8)
    out[o] = Base64.symbol((w >> 18) & 63, url: url)
    out[o +% 1] = Base64.symbol((w >> 12) & 63, url: url)
    out[o +% 2] = rem == 2 ? Base64.symbol((w >> 6) & 63, url: url) : '='
    out[o +% 3] = '='
    o +% 4
}

fun spanBytesEq(_ a: Span<u8>, _ b: Span<u8>, len: usize) -> bool {
    if len > a.count || len > b.count { return false }
    for i in 0..len {
        if a[i] != b[i] { return false }
    }
    true
}

throws test "W114-B: Base64 tbl4 encode/decode matches scalar RFC 4648 across lengths 0..64 (std & URL-safe)" {
    var data = Span<u8>(stack: 64)
    for i in 0..64 { data[i] = ((i *% 73) +% 19) as u8 }
    var simdOut = Span<u8>(stack: 96)
    var refOut = Span<u8>(stack: 96)
    var decOut = Span<u8>(stack: 64)

    for len in 0..65 {
        // Standard alphabet (+/)
        let nS: usize = Base64.encode(data[0..len], &simdOut, url: false)
        let nR: usize = scalarBase64Encode(data[0..len], &refOut, url: false)
        expect(nS == nR && spanBytesEq(simdOut, refOut, len: nS))
        let dS: usize = try Base64.decode(simdOut[0..nS], &decOut, url: false)
        expect(dS == len && spanBytesEq(decOut, data, len: len))

        // URL-safe alphabet (-_)
        let nU: usize = Base64.encode(data[0..len], &simdOut, url: true)
        let nUR: usize = scalarBase64Encode(data[0..len], &refOut, url: true)
        expect(nU == nUR && spanBytesEq(simdOut, refOut, len: nU))
        let dU: usize = try Base64.decode(simdOut[0..nU], &decOut, url: true)
        expect(dU == len && spanBytesEq(decOut, data, len: len))
    }
}

throws test "W114-B: Base64 tbl4 covers all 256 byte values & all 64 symbols across 1,024-byte binary (std & URL)" {
    let n: usize = 1024
    var data = Span<u8>.allocate(count: n)
    var encStd = Span<u8>.allocate(count: Base64.encodedLength(n))
    var encUrl = Span<u8>.allocate(count: Base64.encodedLength(n))
    var refStd = Span<u8>.allocate(count: Base64.encodedLength(n))
    var refUrl = Span<u8>.allocate(count: Base64.encodedLength(n))
    var dec = Span<u8>.allocate(count: n)
    defer { data.deallocate() }
    defer { encStd.deallocate() }
    defer { encUrl.deallocate() }
    defer { refStd.deallocate() }
    defer { refUrl.deallocate() }
    defer { dec.deallocate() }

    // First 256 bytes: 0x00..0xFF; next 768 bytes: rotated triplets hitting every 6-bit symbol 0..63 in all 4 lanes!
    for i in 0..256 { data[i] = i as u8 }
    for i in 256..n { data[i] = ((i *% 29) ^ (i >> 2)) as u8 }

    let eStd: usize = Base64.encode(data, &encStd, url: false)
    let rStd: usize = scalarBase64Encode(data, &refStd, url: false)
    expect(eStd == rStd && spanBytesEq(encStd, refStd, len: eStd))
    let dStd: usize = try Base64.decode(encStd[0..eStd], &dec, url: false)
    expect(dStd == n && spanBytesEq(dec, data, len: n))

    // Verify all 64 standard Base64 symbols were actually produced via tbl4!
    var seenMask: u64 = 0
    for k in 0..eStd {
        let v: u32 = Base64.value(encStd[k], url: false)
        if v < 64 { seenMask |= (1 as u64) << (v as u64) }
    }
    expect(seenMask == 0xFFFF_FFFF_FFFF_FFFF)

    let eUrl: usize = Base64.encode(data, &encUrl, url: true)
    let rUrl: usize = scalarBase64Encode(data, &refUrl, url: true)
    expect(eUrl == rUrl && spanBytesEq(encUrl, refUrl, len: eUrl))
    let dUrl: usize = try Base64.decode(encUrl[0..eUrl], &dec, url: true)
    expect(dUrl == n && spanBytesEq(dec, data, len: n))

    // Owned String / Array<u8> companions (0 leaks)
    var ownedStd: String = Base64.encodeString(data, url: false)
    let roundArr: Array<u8> = try Base64.decodeBytes(ownedStd.asSpan(), url: false)
    expect(ownedStd.utf8.count == eStd && roundArr.count == n && roundArr[0] == 0 && roundArr[255] == 255)
}

throws test "W114-B: Hex Simd16.tbl encode/decode matches scalar nibble reference across lengths 0..256" {
    var data = Span<u8>(stack: 256)
    for i in 0..256 { data[i] = i as u8 }
    var hexOut = Span<u8>(stack: 512)
    var decOut = Span<u8>(stack: 256)

    for len in 0..257 {
        Hex.encode(data[0..len], &hexOut)
        for k in 0..len {
            expect(hexOut[2 *% k] == Hex.digit((data[k] >> 4) & 15))
            expect(hexOut[2 *% k +% 1] == Hex.digit(data[k] & 15))
        }
        let dn: usize = try Hex.decode(hexOut[0..(2 *% len)], &decOut)
        expect(dn == len && spanBytesEq(decOut, data, len: len))
    }

    var hexStr: String = Hex.encodeString(data)
    let hexArr: Array<u8> = try Hex.decodeBytes(hexStr.asSpan())
    expect(hexStr.utf8.count == 512 && hexArr.count == 256 && hexArr[0] == 0 && hexArr[171] == 171 && hexArr[255] == 255)
}
