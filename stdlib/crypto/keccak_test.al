/// FIPS 202 known-answer tests for `al.std.crypto.keccak` (expected values from an independent implementation).
mod al.std.crypto.keccak_test

use al.std.crypto.keccak

suite "FIPS 202 SHA-3 and SHAKE known answers" {
    test "SHA3-256 of the empty string and of 'abc'" {
        var msg: Span<u8> = StackBuf.alloc(3)
        msg[0] = 0x61; msg[1] = 0x62; msg[2] = 0x63
        var d0: Span<u8> = StackBuf.alloc(32)
        var d1: Span<u8> = StackBuf.alloc(32)
        Keccak.sha3_256(msg, len: 0, mut d0)
        Keccak.sha3_256(msg, len: 3, mut d1)
        // a7ffc6f8...8434a and 3a985da7...431532
        d0[0] == 0xa7 && d0[1] == 0xff && d0[30] == 0x43 && d0[31] == 0x4a
            && d1[0] == 0x3a && d1[1] == 0x98 && d1[30] == 0x15 && d1[31] == 0x32
    }

    test "SHA3-256 across rate boundaries (136, 200 and 300 bytes)" {
        var a3: Span<u8> = StackBuf.alloc(200)
        for i in 0..200 { a3[i] = 0xa3 }
        var pat: Span<u8> = StackBuf.alloc(300)
        for i in 0..300 { pat[i] = ((i * 7 + 3) & 0xff) as u8 }
        var d200: Span<u8> = StackBuf.alloc(32)
        var d136: Span<u8> = StackBuf.alloc(32)
        var d300: Span<u8> = StackBuf.alloc(32)
        Keccak.sha3_256(a3, len: 200, mut d200)
        Keccak.sha3_256(pat, len: 136, mut d136)
        Keccak.sha3_256(pat, len: 300, mut d300)
        // 79f38ade...31787, 743bd32e...35cc45, 064af340...d61879
        d200[0] == 0x79 && d200[1] == 0xf3 && d200[31] == 0x87
            && d136[0] == 0x74 && d136[1] == 0x3b && d136[31] == 0x45
            && d300[0] == 0x06 && d300[1] == 0x4a && d300[31] == 0x79
    }

    test "SHA3-512 of 'abc'" {
        var msg: Span<u8> = StackBuf.alloc(3)
        msg[0] = 0x61; msg[1] = 0x62; msg[2] = 0x63
        var d: Span<u8> = StackBuf.alloc(64)
        Keccak.sha3_512(msg, len: 3, mut d)
        // b751850b...4eec53f0
        d[0] == 0xb7 && d[1] == 0x51 && d[62] == 0x53 && d[63] == 0xf0
    }

    test "SHAKE128 and SHAKE256 of the empty string, and multi-block SHAKE128 output" {
        var empty: Span<u8> = StackBuf.alloc(1)
        var s128: Span<u8> = StackBuf.alloc(32)
        var s256: Span<u8> = StackBuf.alloc(64)
        Keccak.shake128(empty, len: 0, mut s128, out_len: 32)
        Keccak.shake256(empty, len: 0, mut s256, out_len: 64)
        var pat: Span<u8> = StackBuf.alloc(300)
        for i in 0..300 { pat[i] = ((i * 7 + 3) & 0xff) as u8 }
        var long: Span<u8> = StackBuf.alloc(200)
        Keccak.shake128(pat, len: 300, mut long, out_len: 200)
        // 7f9c2ba4...66ef26, 46b9dd2b...b7c4be, e1fe170e...b8a3c5ea
        s128[0] == 0x7f && s128[1] == 0x9c && s128[31] == 0x26
            && s256[0] == 0x46 && s256[1] == 0xb9 && s256[63] == 0xbe
            && long[0] == 0xe1 && long[1] == 0xfe && long[2] == 0x17 && long[3] == 0x0e
            && long[196] == 0xb8 && long[197] == 0xa3 && long[198] == 0xc5 && long[199] == 0xea
    }
}
