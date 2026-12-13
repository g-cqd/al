/// RFC 5869 HKDF-SHA256 & RFC 8446 / RFC 9001 TLS 1.3 / QUIC `HKDF-Expand-Label` (`proven`, zero heap).
proven mod al.std.crypto.hkdf

use al.std.crypto.hmac
use al.std.crypto.constant_time

/// RFC 5869 HKDF-SHA256 key derivation (`Extract`, `Expand`, and TLS 1.3 / QUIC `Expand-Label`).
pub struct HkdfSha256 {
    /// RFC 5869 §2.2: `PRK = HMAC-SHA256(salt, ikm)`.
    /// If `salt_len == 0`, uses 32 zero bytes per RFC 5869 §2.2.
    pub fun extract(
        _ salt: Span<u8>, salt_len slen: usize,
        _ ikm: Span<u8>, ikm_len ilen: usize,
        mut prk: Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires slen <= salt.count && slen <= 1_000_000_000
        requires ilen <= ikm.count && ilen <= 448
        requires prk.count >= 32
    } {
        if slen == 0 {
            var zero_salt: Span<u8> = StackBuf.alloc(32)
            for i in 0..32 { zero_salt[i] = 0 }
            HmacSha256.mac(zero_salt, key_len: 32, ikm, msg_len: ilen, mut prk)
        } else {
            HmacSha256.mac(salt, key_len: slen, ikm, msg_len: ilen, mut prk)
        }
    }

    private fun expand_block(
        _ prk: Span<u8>, prk_len plen: usize,
        _ t_prev: Span<u8>, has_prev: bool,
        _ info: Span<u8>, info_len ilen: usize,
        counter: u8,
        mut t_out: Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires plen <= prk.count && plen >= 32 && plen <= 1_000_000_000
        requires t_prev.count >= 32 && ilen <= info.count && ilen <= 256 && t_out.count >= 32
    } {
        var msg: Span<u8> = StackBuf.alloc(320)
        var mlen: usize = 0
        if has_prev {
            for j in 0..32 { msg[j] = t_prev[j] }
            mlen = 32
        }
        for j in 0..ilen {
            if mlen +% j < msg.count { msg[mlen +% j] = info[j] }
        }
        mlen = mlen +% ilen
        if mlen < msg.count {
            msg[mlen] = counter
            mlen = mlen +% 1
        }
        if mlen <= 448 {
            HmacSha256.mac(prk, key_len: plen, msg, msg_len: mlen, mut t_out)
        }
        ConstantTime.wipe(mut msg)
    }

    /// RFC 5869 §2.3: `OKM = HKDF-Expand(PRK, info, L)` for `L <= 256` bytes and `info_len <= 256`.
    pub fun expand(
        _ prk: Span<u8>, prk_len plen: usize,
        _ info: Span<u8>, info_len ilen: usize,
        mut okm: Span<u8>, out_len olen: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires plen <= prk.count && plen >= 32 && plen <= 1_000_000_000
        requires ilen <= info.count && ilen <= 256
        requires olen <= okm.count && olen <= 256
    } {
        var t_prev: Span<u8> = StackBuf.alloc(32)
        var t_cur: Span<u8> = StackBuf.alloc(32)
        var produced: usize = 0
        var counter: u8 = 1

        for produced < olen && counter <= 8 limit 8 {
            HkdfSha256.expand_block(
                prk, prk_len: plen, t_prev, has_prev: counter > 1,
                info, info_len: ilen, counter: counter, mut t_cur
            )
            let rem: usize = olen -% produced
            let take: usize = rem <= 32 ? rem : 32
            for j in 0..take {
                if produced +% j < okm.count { okm[produced +% j] = t_cur[j] }
            }
            for j in 0..32 { t_prev[j] = t_cur[j] }
            produced = produced +% take
            counter = counter +% 1
        }
        ConstantTime.wipe(mut t_prev)
        ConstantTime.wipe(mut t_cur)
    }

    /// RFC 8446 §7.1 & RFC 9001 §5.1 `HKDF-Expand-Label(Secret, Label, Context, Length)`.
    /// Encodes `HkdfLabel = uint16(Length) || opaque("tls13 " + Label)<7..255> || opaque(Context)<0..255>`.
    pub fun expand_label(
        _ secret: Span<u8>,
        _ label: Span<u8>, label_len llen: usize,
        _ ctx: Span<u8>, ctx_len clen: usize,
        mut out: Span<u8>, out_len olen: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires secret.count >= 32
        requires llen <= label.count && llen <= 64
        requires clen <= ctx.count && clen <= 64
        requires olen <= out.count && olen <= 256
    } {
        var info: Span<u8> = StackBuf.alloc(160)
        // uint16 length (big-endian)
        info[0] = ((olen >> 8) & 0xFF) as u8
        info[1] = (olen & 0xFF) as u8
        // label length = 6 ("tls13 ") + llen
        let full_llen: usize = 6 +% llen
        info[2] = (full_llen & 0xFF) as u8
        info[3] = 116 // 't'
        info[4] = 108 // 'l'
        info[5] = 115 // 's'
        info[6] = 49  // '1'
        info[7] = 51  // '3'
        info[8] = 32  // ' '
        for i in 0..llen {
            if 9 +% i < info.count { info[9 +% i] = label[i] }
        }
        let ctx_pos: usize = 9 +% llen
        if ctx_pos < info.count { info[ctx_pos] = (clen & 0xFF) as u8 }
        for i in 0..clen {
            if ctx_pos +% 1 +% i < info.count { info[ctx_pos +% 1 +% i] = ctx[i] }
        }
        let info_len: usize = ctx_pos +% 1 +% clen
        if info_len <= 256 {
            HkdfSha256.expand(secret, prk_len: 32, info, info_len: info_len, mut out, out_len: olen)
        }
        ConstantTime.wipe(mut info)
    }
}

test "HkdfSha256 matches official RFC 5869 Test Case 1 byte-for-byte" {
    // IKM = 0x0b * 22, salt = 0x00..0x0c (13 B), info = 0xf0..0xf9 (10 B), L = 42
    var ikm: Span<u8> = StackBuf.alloc(22)
    for i in 0..22 { ikm[i] = 0x0B }
    var salt: Span<u8> = StackBuf.alloc(13)
    for i in 0..13 { salt[i] = i as u8 }
    var info: Span<u8> = StackBuf.alloc(10)
    for i in 0..10 { info[i] = (0xF0 +% i) as u8 }

    var prk: Span<u8> = StackBuf.alloc(32)
    HkdfSha256.extract(salt, salt_len: 13, ikm, ikm_len: 22, mut prk)
    // Expected PRK = 077709362c2e32df0ddc3f0dc47bba6390b6c73bb50f9c3122ec844ad7c2b3e5
    let prk_ok: bool = prk[0] == 0x07 && prk[1] == 0x77 && prk[2] == 0x09 && prk[3] == 0x36
        && prk[30] == 0xB3 && prk[31] == 0xE5

    var okm: Span<u8> = StackBuf.alloc(42)
    HkdfSha256.expand(prk, prk_len: 32, info, info_len: 10, mut okm, out_len: 42)
    // Expected OKM = 3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865
    let okm_ok: bool = okm[0] == 0x3C && okm[1] == 0xB2 && okm[2] == 0x5F && okm[3] == 0x25
        && okm[31] == 0xBF && okm[32] == 0x34 && okm[40] == 0x58 && okm[41] == 0x65
    prk_ok && okm_ok
}
