/// `al` stdlib evolution benchmark (`v0.52.0` @ `093973af` vs `HEAD`) — identical verified workloads
/// using APIs present in both versions: ProtoIndex, JSONTape, TOML, SHA-256, ChaCha20-Poly1305,
/// X25519, Argon2id, and TLS 1.3 record seal+open.
proven mod benchmarks.comprehensive.stdlib_evo

use al.std.bench.clock
use al.std.crypto.argon2
use al.std.crypto.chacha20
use al.std.crypto.sha256
use al.std.crypto.x25519
use al.std.encoding.json.json
use al.std.encoding.protobuf.codec
use al.std.encoding.protobuf.index
use al.std.encoding.toml
use al.std.io.stdio
use al.std.net.tls.tls13_record

fun emitRow(_ name: Span<u8>, ns: u64, chk: u64)
spec { effects io.stdio } {
    IO.print(b"STDLIB=")
    IO.print(name)
    IO.print(b" NS=")
    IO.printU64(ns)
    IO.print(b" CHK=")
    IO.printlnU64(chk)
}

fun benchProtoIndex() -> u64 {
    var msg = Span<u8>(heap: 16_384)
    var enc = ProtoEncoder.begin()
    for i in 0..500 {
        let _a: bool = enc.putFixed64(&msg, field: 1, (i as u64) *% 0x0102_0304_0506_0708)
        let _b: bool = enc.putFixed32(&msg, field: 2, (i as u32) *% 0x1122_3344)
        let _c: bool = enc.putVarint(&msg, field: 3, (i as u64) +% 1000)
    }
    let len: usize = enc.pos
    var entries = Span<u64>(heap: 8192)
    var stk = Span<u32>(stack: 32)
    var acc: u64 = 0
    for _ in 0..800 {
        acc +%= ProtoIndex.index(msg, start: 0, end: len, &entries, &stk, maxDepth: 16)
    }
    acc
}

fun benchJsonTape() -> u64 {
    let rec: Span<u8> = b"{\"id\":48219,\"ok\":true,\"lat\":312,\"host\":\"edge-gw\",\"tags\":[\"prod\",\"eu\"]},"
    var doc = Span<u8>(heap: 16_384)
    doc[0] = '['
    var p: usize = 1
    for _ in 0..200 {
        for k in 0..rec.count {
            if p +% 2 < doc.count {
                doc[p] = rec[k]
                p +%= 1
            }
        }
    }
    doc[p -% 1] = ']'
    var tape = Span<u64>(heap: 8192)
    var stk = Span<u32>(stack: 64)
    var acc: u64 = 0
    for _ in 0..400 {
        acc +%= JSONTape.parse(doc, length: p, &tape, &stk, maxDepth: 32)
    }
    acc
}

fun benchTomlScan() -> u64 {
    let line: Span<u8> = b"host = \"edge.local\"\nport = 8443\ntls = true\nmax_conn = 4096\n"
    var doc = Span<u8>(heap: 8192)
    var p: usize = 0
    for _ in 0..120 {
        for k in 0..line.count {
            if p < doc.count {
                doc[p] = line[k]
                p +%= 1
            }
        }
    }
    var acc: u64 = 0
    for _ in 0..600 {
        var off: usize = 0
        for off < p limit 2048 {
            let e: TOMLEntry = TOML.nextEntry(doc, from: off, end: p)
            if e.kind == TOMLLineKind.eof { break }
            acc +%= (e.valueEnd -% e.valueStart) as u64
            off = e.nextOffset
        }
    }
    acc
}

fun benchSha256() -> u64 {
    var msg = Span<u8>(heap: 65_536)
    for i in 0..65_536 { msg[i] = ((i *% 29 +% 7) & 0xFF) as u8 }
    var out = Span<u8>(stack: 32)
    var acc: u64 = 0
    for _ in 0..120 {
        SHA256.hash(msg, len: 65_536, &out)
        acc +%= out[0] as u64
    }
    acc
}

fun benchChachaPoly() -> u64 {
    var key = Span<u8>(stack: 32)
    var nonce = Span<u8>(stack: 12)
    var aad = Span<u8>(stack: 16)
    var pt = Span<u8>(heap: 16_384)
    var ct = Span<u8>(heap: 16_384)
    var tag = Span<u8>(stack: 16)
    for i in 0..32 { key[i] = i as u8 }
    for i in 0..16_384 { pt[i] = ((i *% 17 +% 3) & 0xFF) as u8 }
    var acc: u64 = 0
    for r in 0..400 {
        nonce[0] = (r & 0xFF) as u8
        ChaCha20Poly1305.seal(key, nonce, aad, aadLen: 16, pt, plaintextLen: 16_384, &ct, &tag)
        acc +%= tag[0] as u64
    }
    acc
}

fun benchTls13Record() -> u64 {
    var key = Span<u8>(stack: 32)
    var iv = Span<u8>(stack: 12)
    var pt = Span<u8>(heap: 16_384)
    var rec = Span<u8>(heap: 16_640)
    var outPt = Span<u8>(heap: 16_640)
    for i in 0..32 { key[i] = (i +% 1) as u8 }
    for i in 0..12 { iv[i] = (i +% 9) as u8 }
    for i in 0..16_384 { pt[i] = ((i *% 13 +% 5) & 0xFF) as u8 }
    var acc: u64 = 0
    for seq in 0..200 {
        let rLen: usize = TLS13RecordLayer.sealRecord(cipherSuite: 0x1303, key, iv, seq: seq as u64, contentType: 23, pt, ptLen: 16_384, &rec)
        let res: TLS13RecordOpenResult = TLS13RecordLayer.openRecord(cipherSuite: 0x1303, key, iv, seq: seq as u64, rec, recordLen: rLen, &outPt)
        acc +%= res.plaintextLength as u64
    }
    acc
}

fun benchX25519() -> u64 {
    var sk = Span<u8>(stack: 32)
    var pk = Span<u8>(stack: 32)
    var out = Span<u8>(stack: 32)
    for i in 0..32 { sk[i] = (i +% 5) as u8 }
    pk[0] = 9
    var acc: u64 = 0
    for _ in 0..200 {
        let _ok: bool = X25519.scalarMult(sk, pk, &out)
        acc +%= out[0] as u64
    }
    acc
}

fun benchArgon2() -> u64 {
    var pw = Span<u8>(stack: 16)
    var salt = Span<u8>(stack: 16)
    var out = Span<u8>(stack: 32)
    let empty: Span<u8> = b""
    for i in 0..16 {
        pw[i] = (i +% 65) as u8
        salt[i] = (i +% 97) as u8
    }
    var acc: u64 = 0
    for _ in 0..12 {
        let _rc: i32 = Argon2.hash(pw, salt, empty, empty, memoryKib: 1024, passes: 2, lanes: 1, variant: 2, threads: 1, &out)
        acc +%= out[0] as u64
    }
    acc
}

fun main() -> i32
spec { effects io.stdio } {
    var totalNs: u64 = 0
    var t0: u64 = BenchClock.nowNanoseconds()
    var chk: u64 = benchProtoIndex()
    var dt: u64 = BenchClock.nowNanoseconds() -% t0
    totalNs +%= dt
    emitRow(b"PROTO_INDEX", ns: dt, chk: chk)

    t0 = BenchClock.nowNanoseconds()
    chk = benchJsonTape()
    dt = BenchClock.nowNanoseconds() -% t0
    totalNs +%= dt
    emitRow(b"JSON_TAPE", ns: dt, chk: chk)

    t0 = BenchClock.nowNanoseconds()
    chk = benchTomlScan()
    dt = BenchClock.nowNanoseconds() -% t0
    totalNs +%= dt
    emitRow(b"TOML_SCAN", ns: dt, chk: chk)

    t0 = BenchClock.nowNanoseconds()
    chk = benchSha256()
    dt = BenchClock.nowNanoseconds() -% t0
    totalNs +%= dt
    emitRow(b"SHA256_64K", ns: dt, chk: chk)

    t0 = BenchClock.nowNanoseconds()
    chk = benchChachaPoly()
    dt = BenchClock.nowNanoseconds() -% t0
    totalNs +%= dt
    emitRow(b"CHACHA_POLY_16K", ns: dt, chk: chk)

    t0 = BenchClock.nowNanoseconds()
    chk = benchTls13Record()
    dt = BenchClock.nowNanoseconds() -% t0
    totalNs +%= dt
    emitRow(b"TLS13_16K", ns: dt, chk: chk)

    t0 = BenchClock.nowNanoseconds()
    chk = benchX25519()
    dt = BenchClock.nowNanoseconds() -% t0
    totalNs +%= dt
    emitRow(b"X25519", ns: dt, chk: chk)

    t0 = BenchClock.nowNanoseconds()
    chk = benchArgon2()
    dt = BenchClock.nowNanoseconds() -% t0
    totalNs +%= dt
    emitRow(b"ARGON2_1M", ns: dt, chk: chk)

    IO.print(b"STDLIB_TOTAL_NS=")
    IO.printlnU64(totalNs)
    0
}
