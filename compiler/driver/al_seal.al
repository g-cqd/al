/// Pre-`dlopen` 2-Stage Merkle Build Seal (`~2–4 ms` warm `--cache` hits, zero LLVM load).
///
/// Checked at the top of `al build --cache <dir>` BEFORE spawning `dlopen(libLLVM.dylib)`:
/// - Stage 1 (fast `lstat` sweep): verifies every input source file, `al.toml` (when present, preventing
///   stale capability builds), and the output binary still have identical `(inode, size, mtime_sec, mtime_nsec)`,
///   plus identical `optFlags` and compiler binary identity (`argv[0]` stat).
/// - Stage 2 (content tamper guard): verifies the output binary matches its SHA-256 recorded in the seal
///   (`O_NOFOLLOW`, `0o600`), failing closed to full compilation on any mismatch or symlink.
mod compiler.driver.al_seal

use compiler.driver.al_cache
use compiler.driver.al_fs

native fun open(_ path: Str, _ flags: i32, _ mode: i32) -> i32
native fun read(_ fd: i32, _ buf: Str, _ count: usize) -> i64
native fun close(_ fd: i32) -> i32
native fun fchmod(_ fd: i32, _ mode: i32) -> i32
native fun unlink(_ path: Str) -> i32
native fun lstat(_ path: Str, _ statBuf: Str) -> i32
native fun dlsym(_ handle: Str, _ sym: Str) -> Str

/// Pre-`dlopen` Merkle build seal reader & writer (`<outExe>.alseal`).
pub struct DriverSeal {
    private static fun openReadNoFollowFlags() -> i32 {
        Target.os == .linux ? (Target.arch == .arm64 ? 32_768 : 131_072) : 256
    }

    private static fun openWriteCreateNoFollowFlags() -> i32 {
        Target.os == .linux ? (Target.arch == .arm64 ? 33_345 : 131_649) : 1793
    }

    private static fun statMeta(_ path: Str, out: inout Span<u64>) -> bool {
        var st = Span<u64>(stack: 24)
        if lstat(path, st.ptr) != 0 {
            return false
        }
        if Target.os == .linux {
            // Linux x86-64: st_ino@8 (st[1]), st_size@48 (st[6]), st_mtim@88 (st[11], st[12]).
            // Linux arm64:  st_ino@8 (st[1]), st_size@48 (st[6]), st_mtim@72 (st[9], st[10]).
            out[0] = st[1]
            out[1] = st[6]
            out[2] = Target.arch == .arm64 ? st[9] : st[11]
            out[3] = Target.arch == .arm64 ? st[10] : st[12]
        } else {
            // Darwin arm64 struct stat: st_ino@8 (st[1]), st_mtimespec@48 (st[6], st[7]), st_size@96 (st[12])
            out[0] = st[1]
            out[1] = st[12]
            out[2] = st[6]
            out[3] = st[7]
        }
        true
    }

    private static fun buildSealPath(_ outExe: Str, outPath: inout Span<u8>) {
        var p: usize = DriverFS.copyStr(outExe, &outPath, at: 0)
        if p > 0 && outPath[p -% 1] == 0 {
            p -%= 1
        }
        let _end: usize = DriverFS.copyStr(".alseal", &outPath, at: p)
    }

    private static fun putU64LE(buf: inout Span<u8>, at off: usize, _ v: u64) {
        if off +% 8 > buf.count {
            return
        }
        for i in 0..8 {
            buf[off +% i] = ((v >> ((i *% 8) as u64)) & 0xFF) as u8
        }
    }

    private static fun getU64LE(_ buf: Span<u8>, at off: usize) -> u64 {
        if off +% 8 > buf.count {
            return 0
        }
        var v: u64 = 0
        for i in 0..8 {
            v = v | ((buf[off +% i] as u64) << ((i *% 8) as u64))
        }
        v
    }

    private static fun putStatRecord(buf: inout Span<u8>, pos: inout usize, _ path: Str, _ meta: Span<u64>) -> bool {
        let pLen: usize = DriverFS.strLength(path)
        if pos +% 34 +% pLen >= buf.count {
            return false
        }
        DriverSeal.putU64LE(&buf, at: pos, meta[0])
        DriverSeal.putU64LE(&buf, at: pos +% 8, meta[1])
        DriverSeal.putU64LE(&buf, at: pos +% 16, meta[2])
        DriverSeal.putU64LE(&buf, at: pos +% 24, meta[3])
        buf[pos +% 32] = (pLen & 0xFF) as u8
        buf[pos +% 33] = ((pLen >> 8) & 0xFF) as u8
        let pp: *u8 = path
        for i in 0..pLen {
            buf[pos +% 34 +% i] = pp[i]
        }
        pos +%= 34 +% pLen
        true
    }

    private static fun sealMagic() -> u64 { 0x414C_5345_414C_3031 }

    private static fun writeSealFile(_ outExe: Str, _ buf: Span<u8>, byteCount: usize) -> bool {
        var sPath = Span<u8>(stack: 528)
        DriverSeal.buildSealPath(outExe, &sPath)
        let _u: i32 = unlink(sPath.ptr)
        let fd: i32 = open(sPath.ptr, DriverSeal.openWriteCreateNoFollowFlags(), 384)
        if (fd as u32) >= 0x8000_0000 {
            return false
        }
        let _fm: i32 = fchmod(fd, 384)
        let wrote: bool = DriverFS.writeAll(fd: fd, buf, byteCount: byteCount)
        let _cl: i32 = close(fd)
        wrote
    }

    private static fun bytesToHex32(_ digest: Span<u8>, hexOut: inout Span<u8>) {
        for i in 0..32 {
            let b: u8 = digest[i]
            let hi: u8 = (b >> 4) & 15
            let lo: u8 = b & 15
            hexOut[i *% 2] = hi < 10 ? (48 +% hi) : (87 +% hi)
            hexOut[i *% 2 +% 1] = lo < 10 ? (48 +% lo) : (87 +% lo)
        }
    }

    private static fun hashFileDarwinCC(fd: i32, hexOut: inout Span<u8>) -> i32 {
        if Target.os == .linux { return 0 }
        let rtldAddr: usize = 0 -% 2
        let rtldDef = rtldAddr as Str
        let fnInit: Str = dlsym(rtldDef, "CC_SHA256_Init")
        let fnUpd: Str = dlsym(rtldDef, "CC_SHA256_Update")
        let fnFin: Str = dlsym(rtldDef, "CC_SHA256_Final")
        if (fnInit as u64) == 0 || (fnUpd as u64) == 0 || (fnFin as u64) == 0 { return 0 }
        var ctx = Span<u8>(stack: 128)
        let _i: u64 = unsafe { UnsafeRawBuffer.call1(fnInit, ctx.rawPtr as u64) }
        var ioBuf = Span<u8>(heap: 65_536)
        var totalBytes: u64 = 0
        var ok = true
        for _iter in 0..8192 {
            let nr: i64 = read(fd, ioBuf.ptr, 65_536)
            let nu = nr as u64
            if nu == 0 { break }
            if nu >= 0x8000_0000_0000_0000 {
                ok = false
                break
            }
            let _u: u64 = unsafe { UnsafeRawBuffer.call3(fnUpd, ctx.rawPtr as u64, ioBuf.rawPtr as u64, nu) }
            totalBytes +%= nu
        }
        ioBuf.deallocate()
        if !ok || totalBytes == 0 { return -1 }
        var digest = Span<u8>(stack: 32)
        let _f: u64 = unsafe { UnsafeRawBuffer.call2(fnFin, digest.rawPtr as u64, ctx.rawPtr as u64) }
        DriverSeal.bytesToHex32(digest, &hexOut)
        1
    }

    private static fun hashOutFile(_ path: Str, hexOut: inout Span<u8>) -> bool {
        let fd: i32 = open(path, DriverSeal.openReadNoFollowFlags(), 0)
        if (fd as u32) >= 0x8000_0000 { return false }
        let ccRc: i32 = DriverSeal.hashFileDarwinCC(fd: fd, &hexOut)
        let ok: bool = ccRc != 0 ? (ccRc > 0) : DriverCache.sha256StreamFdScalar(fd: fd, &hexOut)
        let _cl: i32 = close(fd)
        ok
    }

    /// Writes `<outExe>.alseal` capturing compiler identity, `optFlags`, `al.toml` (when present),
    /// output binary SHA-256 + stat, and all `fileCount` source file stats (`O_NOFOLLOW`, `0o600`).
    pub static fun writeSeal(
        _ selfBin: Str, _ outExe: Str, optFlags: u32,
        fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>
    ) -> bool {
        var selfSt = Span<u64>(stack: 4)
        var outSt = Span<u64>(stack: 4)
        var tomlSt = Span<u64>(stack: 4)
        var exeHex = Span<u8>(stack: 64)
        if !DriverSeal.statMeta(selfBin, &selfSt) || !DriverSeal.statMeta(outExe, &outSt)
            || !DriverSeal.hashOutFile(outExe, &exeHex) {
            return false
        }
        let hasToml: bool = DriverSeal.statMeta("al.toml", &tomlSt)
        var buf = Span<u8>(heap: 262_144)
        DriverSeal.putU64LE(&buf, at: 0, DriverSeal.sealMagic())
        let tomlBit: u64 = hasToml ? 1 : 0
        DriverSeal.putU64LE(&buf, at: 8, (optFlags as u64) | (tomlBit << 32))
        DriverSeal.putU64LE(&buf, at: 16, fileCount as u64)
        for i in 0..4 {
            DriverSeal.putU64LE(&buf, at: 24 +% (i *% 8), selfSt[i])
            DriverSeal.putU64LE(&buf, at: 56 +% (i *% 8), outSt[i])
            DriverSeal.putU64LE(&buf, at: 88 +% (i *% 8), hasToml ? tomlSt[i] : 0)
        }
        for i in 0..64 {
            buf[120 +% i] = exeHex[i]
        }
        var pos: usize = 184
        var fSt = Span<u64>(stack: 4)
        var ok = true
        for k in 0..fileCount {
            let pOff = pathOffs[order[k] as usize] as usize
            let fPath: Str = pathPool[pOff..pathPool.count].ptr
            if !DriverSeal.statMeta(fPath, &fSt) || !DriverSeal.putStatRecord(&buf, &pos, fPath, fSt) {
                ok = false
                break
            }
        }
        let wrote: bool = ok && DriverSeal.writeSealFile(outExe, buf, byteCount: pos)
        buf.deallocate()
        wrote
    }

    private static fun statMatchesBuf(_ buf: Span<u8>, at off: usize, _ st: Span<u64>) -> bool {
        DriverSeal.getU64LE(buf, at: off) == st[0]
            && DriverSeal.getU64LE(buf, at: off +% 8) == st[1]
            && DriverSeal.getU64LE(buf, at: off +% 16) == st[2]
            && DriverSeal.getU64LE(buf, at: off +% 24) == st[3]
    }

    private static fun verifyHeader(_ buf: Span<u8>, _ selfBin: Str, _ outExe: Str, optFlags: u32) -> bool {
        if DriverSeal.getU64LE(buf, at: 0) != DriverSeal.sealMagic() {
            return false
        }
        let packed: u64 = DriverSeal.getU64LE(buf, at: 8)
        if (packed & 0xFFFF_FFFF) != (optFlags as u64) {
            return false
        }
        let wantToml: bool = (packed >> 32) != 0
        var selfSt = Span<u64>(stack: 4)
        var outSt = Span<u64>(stack: 4)
        var tomlSt = Span<u64>(stack: 4)
        if !DriverSeal.statMeta(selfBin, &selfSt) || !DriverSeal.statMeta(outExe, &outSt) {
            return false
        }
        let hasToml: bool = DriverSeal.statMeta("al.toml", &tomlSt)
        if hasToml != wantToml {
            return false
        }
        if !DriverSeal.statMatchesBuf(buf, at: 24, selfSt) || !DriverSeal.statMatchesBuf(buf, at: 56, outSt) {
            return false
        }
        !wantToml || DriverSeal.statMatchesBuf(buf, at: 88, tomlSt)
    }

    private static fun verifySourceStats(_ buf: Span<u8>, nBytes: usize, fileCount: usize) -> bool {
        var pos: usize = 184
        var pBuf = Span<u8>(stack: 512)
        var fSt = Span<u64>(stack: 4)
        for _ in 0..fileCount {
            if pos +% 34 > nBytes {
                return false
            }
            let pLen: usize = (buf[pos +% 32] as usize) | ((buf[pos +% 33] as usize) << 8)
            if pLen == 0 || pLen >= 510 || pos +% 34 +% pLen > nBytes {
                return false
            }
            for i in 0..pLen {
                pBuf[i] = buf[pos +% 34 +% i]
            }
            pBuf[pLen] = 0
            if !DriverSeal.statMeta(pBuf.ptr, &fSt) || !DriverSeal.statMatchesBuf(buf, at: pos, fSt) {
                return false
            }
            pos +%= 34 +% pLen
        }
        pos == nBytes
    }

    private static fun verifyExeHash(_ outExe: Str, _ buf: Span<u8>) -> bool {
        var exeHex = Span<u8>(stack: 64)
        if !DriverSeal.hashOutFile(outExe, &exeHex) {
            return false
        }
        var diff: u8 = 0
        for i in 0..64 {
            diff = diff | (exeHex[i] ^ buf[120 +% i])
        }
        diff == 0
    }

    private static fun printSealHit(t0: u64, fc: usize, _ outExe: Str, optFlags: u32) {
        DriverFS.printStr("al build (pre-dlopen Merkle seal hit): ")
        DriverFS.printU32(fc as u32)
        DriverFS.printStr(" files -> ")
        DriverFS.printStr(outExe)
        DriverFS.printStr(" (-O")
        DriverFS.printU32(optFlags & 7)
        DriverFS.printStr(", cached ")
        DriverFS.printU32(fc as u32)
        DriverFS.printStr("/")
        DriverFS.printU32(fc as u32)
        DriverFS.printStr(" shards, ")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
    }

    /// Pre-`dlopen` fast check: returns `true` iff `<outExe>.alseal` validates compiler identity,
    /// `optFlags`, `al.toml` (when present), all source file stats, AND `outExe` SHA-256 (`0` LLVM load).
    pub static fun tryFastHit(
        t0: u64, modeCode: u32, _ selfBin: Str, _ outExe: Str, _ cacheDir: Str, optFlags: u32
    ) -> bool {
        if modeCode != 7 || DriverFS.strLength(cacheDir) == 0 || DriverFS.strLength(outExe) == 0 {
            return false
        }
        var sPath = Span<u8>(stack: 528)
        DriverSeal.buildSealPath(outExe, &sPath)
        let fd: i32 = open(sPath.ptr, DriverSeal.openReadNoFollowFlags(), 0)
        if (fd as u32) >= 0x8000_0000 {
            return false
        }
        var buf = Span<u8>(heap: 262_144)
        let nr: i64 = read(fd, buf.ptr, 262_144)
        let _cl: i32 = close(fd)
        var ok = false
        var fc: usize = 0
        if nr >= 184 {
            fc = DriverSeal.getU64LE(buf, at: 16) as usize
            ok = fc > 0 && fc <= 16_384 && DriverSeal.verifyHeader(buf, selfBin, outExe, optFlags: optFlags)
                && DriverSeal.verifySourceStats(buf, nBytes: nr as usize, fileCount: fc)
                && DriverSeal.verifyExeHash(outExe, buf)
        }
        buf.deallocate()
        if ok {
            DriverSeal.printSealHit(t0: t0, fc: fc, outExe, optFlags: optFlags)
        }
        ok
    }

    /// Formats and prints the build summary banner (`modeCode == 6 || 7`).
    pub static fun printBuildBanner(_ t0: u64, modeCode: u32, fileCount: usize, _ outPath: Str, optLevel: u32, optFlags: u32, _ cacheStats: Span<u32>) {
        if modeCode != 6 && modeCode != 7 {
            return
        }
        let tag: Str = (optFlags & 262_144) != 0 ? "al build (TPDE --fast single-pass dev backend): " : ((optFlags & 32_768) != 0 ? "al build (ThinLTO --lto=thin + LLVMBuild* + ld_prime): " : (modeCode == 6 ? "al build-obj: " : "al build: "))
        DriverFS.printStr(tag)
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files -> ")
        DriverFS.printStr(outPath)
        DriverFS.printStr(" (-O")
        DriverFS.printU32(optLevel)
        if cacheStats[1] > 0 {
            DriverFS.printStr(", cached ")
            DriverFS.printU32(cacheStats[0])
            DriverFS.printStr("/")
            DriverFS.printU32(cacheStats[1])
            DriverFS.printStr(" shards")
        }
        DriverFS.printStr(", ")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
    }

    /// Prints resolved graph paths (`modeCode == 1`), returning `0`.
    pub static fun printResolvedPaths(fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>) -> i32 {
        for k in 0..fileCount {
            let pOff = pathOffs[order[k] as usize] as usize
            DriverFS.printStr(pathPool[pOff..pathPool.count].ptr)
            DriverFS.printStr("\n")
        }
        0
    }

    /// Writes `<outExe>.alseal` after a successful cached `build` (`modeCode == 7`).
    pub static fun maybeWriteSeal(
        rc: i32, modeCode: u32, _ selfBin: Str, _ outExe: Str, _ cacheDir: Str, optFlags: u32,
        fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>
    ) {
        if rc == 0 && modeCode == 7 && DriverFS.strLength(cacheDir) > 0 {
            let _ws: bool = DriverSeal.writeSeal(selfBin, outExe, optFlags: optFlags, fileCount: fileCount, order, pathPool, pathOffs)
        }
    }
}

test "DriverSeal round-trips 64-bit LE encoding and seal path generation" {
    var b = Span<u8>(stack: 16)
    DriverSeal.putU64LE(&b, at: 0, 0x0123_4567_89AB_CDEF)
    expect(DriverSeal.getU64LE(b, at: 0) == 0x0123_4567_89AB_CDEF)
    var p = Span<u8>(stack: 64)
    DriverSeal.buildSealPath("/tmp/demo", &p)
    expect(DriverFS.strEquals(p.ptr, "/tmp/demo.alseal"))
}
