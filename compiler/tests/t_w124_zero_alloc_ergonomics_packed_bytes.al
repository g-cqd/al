/// Wave 124 (`t1299` / `W124-F`): Zero-Alloc `File.readInto`, 8x-Leaner Packed `File.readPackedBytes`,
/// `fstat` Pre-Sized `File.readAllFromFd`, and Stride-Safe `Array<u8>.copyPackedBytes` Regression Suite.
proven mod compiler.tests.t_w124_zero_alloc_ergonomics_packed_bytes

use al.std.collections.array
use al.std.io.dir
use al.std.io.file
use al.std.text.string

private fun readIntoZeroAlloc(_ path: Str, _ out: inout Span<u8>) throws(IOError) -> usize
spec { effects io.fs, no_alloc, no_recursion } {
    try File.readAllInto(path: path, &out)
}

suite "Wave 124 (t1299) — Zero-Alloc File.readInto, 1-Byte-Packed readPackedBytes & Array.copyPackedBytes" {
    serialized throws test "File.readInto reads binary/NUL payloads into stack Span<u8> with ZERO heap allocs & rejects overflow" {
        let path: Str = "/tmp/al-w124-readinto.bin"
        defer { let _u: bool = do { try FS.remove(path)
            true } catch _ { false } }
        let payload: Span<u8> = [0x00, 0x01, 0x7F, 0x80, 0xFE, 0xFF, 0x41, 0x4C, 0x0A, 0x00, 0x55]
        try File.writeBytes(path: path, payload)

        // Exact-fit stack buffer (0 heap allocs, proven `effects no_alloc`!)
        var exactBuf = Span<u8>(stack: 11)
        let nExact: usize = try readIntoZeroAlloc(path, &exactBuf)
        expect(nExact == payload.count && exactBuf == payload)

        // Oversized stack buffer reads exact byte count
        var bigBuf = Span<u8>(stack: 64)
        let nBig: usize = try readIntoZeroAlloc(path, &bigBuf)
        expect(nBig == payload.count && bigBuf[0..nBig] == payload)

        // Undersized buffer MUST fail closed with IOError.readFailed (never silently truncate!)
        var smallBuf = Span<u8>(stack: 8)
        let overflowRejected: bool = do {
            let _n: usize = try readIntoZeroAlloc(path, &smallBuf)
            false
        } catch err {
            switch err { case .readFailed { true } default { false } }
        }
        expect(overflowRejected)
    }

    serialized throws test "File.readPackedBytes uses 1B/byte (asSpan().count == N, NOT 8*N), single fstat alloc & 0 leaks" {
        let smallPath: Str = "/tmp/al-w124-packed-small.bin"
        let bigPath: Str = "/tmp/al-w124-packed-big.bin"
        defer {
            let _u0: bool = do { try FS.remove(smallPath)
                true } catch _ { false }
            let _u1: bool = do { try FS.remove(bigPath)
                true } catch _ { false }
        }

        // 1. 8 B binary file with embedded NULs -> exact 8-byte packed Span<u8> (NOT 64 bytes!), .asSubstring() safe!
        let smallPayload: Span<u8> = [0x00, 0x42, 0x00, 0xFF, 0x80, 0x7F, 0x0A, 0x5A]
        try File.writeBytes(path: smallPath, smallPayload)
        var sSmall: String = try File.readPackedBytes(path: smallPath)
        defer { sSmall.release() }
        let spSmall: Span<u8> = sSmall.asSpan()
        expect(sSmall.count == 8 && sSmall.capacity == 32 && spSmall.count == 8 && spSmall == smallPayload)
        expect(sSmall.asSubstring().count == 8)

        // 2. 1,000-byte binary file -> exact 1,000-byte packed Span<u8> (NOT 8,000 bytes!) & exact 1-shot fstat capacity!
        var bigPayload = Span<u8>(stack: 1000)
        for i in 0..1000 { bigPayload[i] = ((i *% 37 +% 13) & 255) as u8 }
        try File.writeBytes(path: bigPath, bigPayload)
        var sBig: String = try File.readPackedBytes(path: bigPath)
        defer { sBig.release() }
        let spBig: Span<u8> = sBig.asSpan()
        expect(sBig.count == 1000 && spBig.count == 1000 && spBig == bigPayload)
        // Single fstat-pre-sized allocation (no wasteful 256 -> 512 -> 1024 -> 2048 realloc cascade!)
        expect(sBig.capacity == 1000)
    }

    serialized throws test "Array<u8>.copyPackedBytes extracts exact 1B-per-byte Span<u8> from File.readBytes with 0 leaks" {
        let path: Str = "/tmp/al-w124-arr-packed.bin"
        defer { let _u: bool = do { try FS.remove(path)
            true } catch _ { false } }
        let payload: Span<u8> = [0xDE, 0xAD, 0x00, 0xBE, 0xEF, 0x01, 0x7F, 0x80, 0xFF]
        try File.writeBytes(path: path, payload)

        var arr: Array<u8> = try File.readBytes(path: path)
        defer { arr.release() }
        expect(arr.count == 9 && arr.asSpan().count == 72)

        var packed = Span<u8>(stack: 16)
        let n: usize = arr.copyPackedBytes(into: &packed)
        expect(n == 9 && packed[0..n] == payload)

        // Truncated destination respects out.count bound safely
        var shortDst = Span<u8>(stack: 4)
        let nShort: usize = arr.copyPackedBytes(into: &shortDst)
        expect(nShort == 4 && shortDst[0] == 0xDE && shortDst[3] == 0xBE)
    }
}
