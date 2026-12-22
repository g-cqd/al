/// Pure-`al` Cryptographic Object Cache Integrity (Scalar FIPS 180-4 SHA-256 + `O_NOFOLLOW` Sidecars) (SH-7).
///
/// Authenticates cached `.o` shards on disk with key-bound `.sha256` sidecars (`"al-pure-obj-v1\0" || basename || "\0" || bytes`)
/// opened strictly via `O_NOFOLLOW` (`256` on Darwin), `0o600` sidecar permissions, and `O_DIRECTORY | O_NOFOLLOW`
/// cache-directory validation, rejecting symlink attacks, cross-key replay, and tampered/truncated object files.
mod compiler.driver.al_pure_cache

use compiler.driver.al_pure_fs

native fun unlink(_ path: Str) -> i32
native fun fchmod(_ fd: i32, _ mode: i32) -> i32

/// Scalar FIPS 180-4 SHA-256 and key-bound `O_NOFOLLOW` object-cache sidecar verifier.
pub struct PureCache {
    private static fun rotr32(_ x: u32, _ n: u32) -> u32
    spec { requires n > 0 && n < 32 } {
        (x >> n) | (x << (32 -% n))
    }

    private static fun loadBE32(_ buf: Span<u8>, at off: usize) -> u32 {
        ((buf[off] as u32) << 24)
        | ((buf[off +% 1] as u32) << 16)
        | ((buf[off +% 2] as u32) << 8)
        | (buf[off +% 3] as u32)
    }

    private static fun initKPart1(k: inout Span<u32>) {
        k[0] = 0x428a2f98
        k[1] = 0x71374491
        k[2] = 0xb5c0fbcf
        k[3] = 0xe9b5dba5
        k[4] = 0x3956c25b
        k[5] = 0x59f111f1
        k[6] = 0x923f82a4
        k[7] = 0xab1c5ed5
        k[8] = 0xd807aa98
        k[9] = 0x12835b01
        k[10] = 0x243185be
        k[11] = 0x550c7dc3
        k[12] = 0x72be5d74
        k[13] = 0x80deb1fe
        k[14] = 0x9bdc06a7
        k[15] = 0xc19bf174
        k[16] = 0xe49b69c1
        k[17] = 0xefbe4786
        k[18] = 0x0fc19dc6
        k[19] = 0x240ca1cc
        k[20] = 0x2de92c6f
        k[21] = 0x4a7484aa
        k[22] = 0x5cb0a9dc
        k[23] = 0x76f988da
        k[24] = 0x983e5152
        k[25] = 0xa831c66d
        k[26] = 0xb00327c8
        k[27] = 0xbf597fc7
        k[28] = 0xc6e00bf3
        k[29] = 0xd5a79147
        k[30] = 0x06ca6351
        k[31] = 0x14292967
    }

    private static fun initKPart2(k: inout Span<u32>) {
        k[32] = 0x27b70a85
        k[33] = 0x2e1b2138
        k[34] = 0x4d2c6dfc
        k[35] = 0x53380d13
        k[36] = 0x650a7354
        k[37] = 0x766a0abb
        k[38] = 0x81c2c92e
        k[39] = 0x92722c85
        k[40] = 0xa2bfe8a1
        k[41] = 0xa81a664b
        k[42] = 0xc24b8b70
        k[43] = 0xc76c51a3
        k[44] = 0xd192e819
        k[45] = 0xd6990624
        k[46] = 0xf40e3585
        k[47] = 0x106aa070
        k[48] = 0x19a4c116
        k[49] = 0x1e376c08
        k[50] = 0x2748774c
        k[51] = 0x34b0bcb5
        k[52] = 0x391c0cb3
        k[53] = 0x4ed8aa4a
        k[54] = 0x5b9cca4f
        k[55] = 0x682e6ff3
        k[56] = 0x748f82ee
        k[57] = 0x78a5636f
        k[58] = 0x84c87814
        k[59] = 0x8cc70208
        k[60] = 0x90befffa
        k[61] = 0xa4506ceb
        k[62] = 0xbef9a3f7
        k[63] = 0xc67178f2
    }

    private static fun initH(h: inout Span<u32>) {
        h[0] = 0x6a09e667
        h[1] = 0xbb67ae85
        h[2] = 0x3c6ef372
        h[3] = 0xa54ff53a
        h[4] = 0x510e527f
        h[5] = 0x9b05688c
        h[6] = 0x1f83d9ab
        h[7] = 0x5be0cd19
    }

    private static fun compressBlock(h: inout Span<u32>, _ blk: Span<u8>, at off: usize, _ k: Span<u32>, w: inout Span<u32>) {
        for i in 0..16 {
            w[i] = PureCache.loadBE32(blk, at: off +% i *% 4)
        }
        for i in 16..64 {
            let s0: u32 = PureCache.rotr32(w[i -% 15], 7) ^ PureCache.rotr32(w[i -% 15], 18) ^ (w[i -% 15] >> 3)
            let s1: u32 = PureCache.rotr32(w[i -% 2], 17) ^ PureCache.rotr32(w[i -% 2], 19) ^ (w[i -% 2] >> 10)
            w[i] = w[i -% 16] +% s0 +% w[i -% 7] +% s1
        }
        var a: u32 = h[0]
        var b: u32 = h[1]
        var c: u32 = h[2]
        var d: u32 = h[3]
        var e: u32 = h[4]
        var f: u32 = h[5]
        var g: u32 = h[6]
        var hh: u32 = h[7]
        for i in 0..64 {
            let s1: u32 = PureCache.rotr32(e, 6) ^ PureCache.rotr32(e, 11) ^ PureCache.rotr32(e, 25)
            let ch: u32 = (e & f) ^ ((~e) & g)
            let t1: u32 = hh +% s1 +% ch +% k[i] +% w[i]
            let s0: u32 = PureCache.rotr32(a, 2) ^ PureCache.rotr32(a, 13) ^ PureCache.rotr32(a, 22)
            let maj: u32 = (a & b) ^ (a & c) ^ (b & c)
            let t2: u32 = s0 +% maj
            hh = g
            g = f
            f = e
            e = d +% t1
            d = c
            c = b
            b = a
            a = t1 +% t2
        }
        h[0] +%= a
        h[1] +%= b
        h[2] +%= c
        h[3] +%= d
        h[4] +%= e
        h[5] +%= f
        h[6] +%= g
        h[7] +%= hh
    }

    private static fun absorbByte(_ b: u8, h: inout Span<u32>, tail: inout Span<u8>, st: inout Span<u64>, _ k: Span<u32>, w: inout Span<u32>) {
        let tl = st[0] as usize
        tail[tl] = b
        let nextLen: usize = tl +% 1
        st[1] +%= 1
        if nextLen == 64 {
            PureCache.compressBlock(&h, tail, at: 0, k, &w)
            st[0] = 0
        } else {
            st[0] = nextLen as u64
        }
    }

    private static fun absorbDomainPrefix(_ path: Str, h: inout Span<u32>, tail: inout Span<u8>, st: inout Span<u64>, _ k: Span<u32>, w: inout Span<u32>) {
        let dom: Str = "al-pure-obj-v1"
        for i in 0..14 {
            PureCache.absorbByte(unsafe { UnsafeRawBuffer.stringByte(dom, at: i as u64) }, &h, &tail, &st, k, &w)
        }
        PureCache.absorbByte(0, &h, &tail, &st, k, &w)
        let n: usize = PureFS.strLength(path)
        var base: usize = 0
        for i in 0..n {
            if unsafe { UnsafeRawBuffer.stringByte(path, at: i as u64) } == 47 {
                base = i +% 1
            }
        }
        for i in base..n {
            PureCache.absorbByte(unsafe { UnsafeRawBuffer.stringByte(path, at: i as u64) }, &h, &tail, &st, k, &w)
        }
        PureCache.absorbByte(0, &h, &tail, &st, k, &w)
    }

    private static fun digestToHex(_ h: Span<u32>, hexOut: inout Span<u8>) {
        for wi in 0..8 {
            let v: u32 = h[wi]
            for nib in 0..8 {
                let shift: u32 = (7 -% nib as u32) *% 4
                let d = ((v >> shift) & 0xF) as u8
                hexOut[wi *% 8 +% nib] = d < 10 ? (48 +% d) : (87 +% d)
            }
        }
    }

    private static fun finalizeSha256(h: inout Span<u32>, tail: inout Span<u8>, tailLen: usize, totalBytes: u64, _ k: Span<u32>, w: inout Span<u32>) {
        tail[tailLen] = 0x80
        var p: usize = tailLen +% 1
        if p > 56 {
            for i in p..64 {
                tail[i] = 0
            }
            PureCache.compressBlock(&h, tail, at: 0, k, &w)
            p = 0
        }
        for i in p..56 {
            tail[i] = 0
        }
        let bitLen: u64 = totalBytes *% 8
        for i in 0..8 {
            tail[56 +% i] = ((bitLen >> ((56 -% i *% 8) as u64)) & 0xFF) as u8
        }
        PureCache.compressBlock(&h, tail, at: 0, k, &w)
    }

    /// Computes FIPS 180-4 SHA-256 hex digest of `data[0..dataLen]` into `hexOut[0..64]`.
    pub static fun sha256HexBytes(_ data: Span<u8>, dataLen: usize, hexOut: inout Span<u8>) {
        var h = Span<u32>(stack: 8)
        var k = Span<u32>(stack: 64)
        var w = Span<u32>(stack: 64)
        var tail = Span<u8>(stack: 64)
        PureCache.initH(&h)
        PureCache.initKPart1(&k)
        PureCache.initKPart2(&k)
        var off: usize = 0
        for off +% 64 <= dataLen limit 65536 {
            PureCache.compressBlock(&h, data, at: off, k, &w)
            off +%= 64
        }
        let rem: usize = dataLen -% off
        for i in 0..rem {
            tail[i] = data[off +% i]
        }
        PureCache.finalizeSha256(&h, &tail, tailLen: rem, totalBytes: dataLen as u64, k, &w)
        PureCache.digestToHex(h, &hexOut)
    }

    private static fun openDirNoFollowFlags() -> i32 {
        if Target.os == .linux {
            return Target.arch == .arm64 ? 49_152 : 196_608
        }
        1_048_832
    }

    private static fun openReadNoFollowFlags() -> i32 {
        if Target.os == .linux {
            return Target.arch == .arm64 ? 32_768 : 131_072
        }
        256
    }

    private static fun openWriteCreateNoFollowFlags() -> i32 {
        if Target.os == .linux {
            return Target.arch == .arm64 ? 33_345 : 131_649
        }
        1793
    }

    /// Returns `true` iff `dirPath` is a real directory (not a symlink — `O_RDONLY | O_DIRECTORY | O_NOFOLLOW`).
    pub static fun isSafeCacheDirectory(_ dirPath: Str) -> bool {
        let fd: i32 = open(dirPath, PureCache.openDirNoFollowFlags(), 0)
        if (fd as u32) >= 0x8000_0000 {
            return false
        }
        let _cl: i32 = close(fd)
        true
    }

    private static fun absorbChunk(_ ioBuf: Span<u8>, got: usize, h: inout Span<u32>, tail: inout Span<u8>, st: inout Span<u64>, _ k: Span<u32>, w: inout Span<u32>) {
        var bi: usize = 0
        for bi < got && st[0] != 0 limit 64 {
            PureCache.absorbByte(ioBuf[bi], &h, &tail, &st, k, &w)
            bi +%= 1
        }
        for bi +% 64 <= got limit 1024 {
            PureCache.compressBlock(&h, ioBuf, at: bi, k, &w)
            st[1] +%= 64
            bi +%= 64
        }
        for bi < got limit 64 {
            PureCache.absorbByte(ioBuf[bi], &h, &tail, &st, k, &w)
            bi +%= 1
        }
    }

    private static fun hashFileKeyBoundNoFollow(_ path: Str, hexOut: inout Span<u8>) -> bool {
        let fd: i32 = open(path, PureCache.openReadNoFollowFlags(), 0)
        if (fd as u32) >= 0x8000_0000 {
            return false
        }
        var h = Span<u32>(stack: 8)
        var k = Span<u32>(stack: 64)
        var w = Span<u32>(stack: 64)
        var tail = Span<u8>(stack: 64)
        var st = Span<u64>(stack: 2)
        var ioBuf = Span<u8>(heap: 65_536)
        PureCache.initH(&h)
        PureCache.initKPart1(&k)
        PureCache.initKPart2(&k)
        PureCache.absorbDomainPrefix(path, &h, &tail, &st, k, &w)
        var fileBytes: u64 = 0
        var ok = true
        for _iter in 0..8192 {
            let nr: i64 = read(fd, ioBuf.ptr, 65_536)
            let nu = nr as u64
            if nu == 0 {
                break
            }
            if nu >= 0x8000_0000_0000_0000 {
                ok = false
                break
            }
            let got = nu as usize
            fileBytes +%= (got as u64)
            PureCache.absorbChunk(ioBuf, got: got, &h, &tail, &st, k, &w)
        }
        let _cl: i32 = close(fd)
        if !ok || fileBytes == 0 {
            return false
        }
        PureCache.finalizeSha256(&h, &tail, tailLen: st[0] as usize, totalBytes: st[1], k, &w)
        PureCache.digestToHex(h, &hexOut)
        true
    }

    private static fun buildTaggedSidecarPath(_ objPath: Str, _ suffix: Str, outPath: inout Span<u8>) {
        let n: usize = PureFS.strLength(objPath)
        var p: usize = 0
        for i in 0..n {
            if p +% 16 < outPath.count {
                outPath[p] = unsafe { UnsafeRawBuffer.stringByte(objPath, at: i as u64) }
                p +%= 1
            }
        }
        let _s: usize = PureFS.copyStr(suffix, &outPath, at: p)
    }

    private static fun buildSidecarPath(_ objPath: Str, outPath: inout Span<u8>) {
        PureCache.buildTaggedSidecarPath(objPath, ".sha256", &outPath)
    }

    /// Writes `<outExe>.alkey` containing `<manifestKeyHex64>\n<exeSha256Hex64>\n` (`O_NOFOLLOW`, `0o600`).
    pub static fun writeExeManifest(_ outExe: Str, _ manifestKeyHex: Span<u8>) -> bool {
        var exeHex = Span<u8>(stack: 64)
        if manifestKeyHex.count < 64 || !PureCache.hashFileKeyBoundNoFollow(outExe, &exeHex) {
            return false
        }
        var buf = Span<u8>(stack: 132)
        for i in 0..64 {
            buf[i] = manifestKeyHex[i]
        }
        buf[64] = 10
        for i in 0..64 {
            buf[65 +% i] = exeHex[i]
        }
        buf[129] = 10
        var keyPath = Span<u8>(stack: 528)
        PureCache.buildTaggedSidecarPath(outExe, ".alkey", &keyPath)
        let _u: i32 = unlink(keyPath.ptr)
        let fd: i32 = open(keyPath.ptr, PureCache.openWriteCreateNoFollowFlags(), 384)
        if (fd as u32) >= 0x8000_0000 {
            return false
        }
        let _fm: i32 = fchmod(fd, 384)
        let ok: bool = PureFS.writeAll(fd: fd, buf, byteCount: 130)
        let _cl: i32 = close(fd)
        ok
    }

    /// Returns `true` iff `outExe` and `<outExe>.alkey` exist (non-symlink), manifest key matches, AND `outExe` matches its recorded SHA-256.
    pub static fun verifyExeManifest(_ outExe: Str, _ expectedKeyHex: Span<u8>) -> bool {
        if expectedKeyHex.count < 64 {
            return false
        }
        var keyPath = Span<u8>(stack: 528)
        PureCache.buildTaggedSidecarPath(outExe, ".alkey", &keyPath)
        let fd: i32 = open(keyPath.ptr, PureCache.openReadNoFollowFlags(), 0)
        if (fd as u32) >= 0x8000_0000 {
            return false
        }
        var stored = Span<u8>(stack: 132)
        let nr: i64 = read(fd, stored.ptr, 132)
        let _cl: i32 = close(fd)
        if (nr as u64) != 130 || stored[64] != 10 {
            return false
        }
        var diff: u8 = 0
        for i in 0..64 {
            diff = diff | (expectedKeyHex[i] ^ stored[i])
        }
        if diff != 0 {
            return false
        }
        var exeHex = Span<u8>(stack: 64)
        if !PureCache.hashFileKeyBoundNoFollow(outExe, &exeHex) {
            return false
        }
        for i in 0..64 {
            diff = diff | (exeHex[i] ^ stored[65 +% i])
        }
        diff == 0
    }

    /// Writes key-bound `<objPath>.sha256` with `O_WRONLY|O_CREAT|O_TRUNC|O_NOFOLLOW` (`1793`) & `0o600` (`384`).
    pub static fun writeObjectSidecar(_ objPath: Str) -> bool {
        var hex = Span<u8>(stack: 64)
        if !PureCache.hashFileKeyBoundNoFollow(objPath, &hex) {
            return false
        }
        var sidePath = Span<u8>(stack: 528)
        PureCache.buildSidecarPath(objPath, &sidePath)
        let _u: i32 = unlink(sidePath.ptr)
        let fd: i32 = open(sidePath.ptr, PureCache.openWriteCreateNoFollowFlags(), 384)
        if (fd as u32) >= 0x8000_0000 {
            return false
        }
        let _fm: i32 = fchmod(fd, 384)
        let ok: bool = PureFS.writeAll(fd: fd, hex, byteCount: 64)
        let _cl: i32 = close(fd)
        ok
    }

    /// Returns `true` iff `objPath` and `<objPath>.sha256` are non-symlink regular files with matching key-bound SHA-256.
    pub static fun verifyCachedObject(_ objPath: Str) -> bool {
        var computed = Span<u8>(stack: 64)
        if !PureCache.hashFileKeyBoundNoFollow(objPath, &computed) {
            return false
        }
        var sidePath = Span<u8>(stack: 528)
        PureCache.buildSidecarPath(objPath, &sidePath)
        let fd: i32 = open(sidePath.ptr, PureCache.openReadNoFollowFlags(), 0)
        if (fd as u32) >= 0x8000_0000 {
            return false
        }
        var stored = Span<u8>(stack: 68)
        let nr: i64 = read(fd, stored.ptr, 68)
        let _cl: i32 = close(fd)
        if (nr as u64) != 64 {
            return false
        }
        var diff: u8 = 0
        for i in 0..64 {
            diff |= (computed[i] ^ stored[i])
        }
        diff == 0
    }
}

test "PureCache scalar SHA-256 matches FIPS 180-4 NIST abc vector" {
    var msg = Span<u8>(stack: 4)
    msg[0] = 97
    msg[1] = 98
    msg[2] = 99
    var hex = Span<u8>(stack: 64)
    PureCache.sha256HexBytes(msg, dataLen: 3, &hex)
    expect(hex[0] == 98)
    expect(hex[1] == 97)
    expect(hex[2] == 55)
    expect(hex[3] == 56)
    expect(hex[60] == 49)
    expect(hex[61] == 53)
    expect(hex[62] == 97)
    expect(hex[63] == 100)
}
