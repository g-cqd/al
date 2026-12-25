/// Post-`v0.52.0` new capabilities benchmark (`HEAD`):
/// - Swift-style `: Codable` zero-alloc JSON (`encodeJsonBytes` vs legacy `JSONEncoder`), Protobuf, TOML, YAML
/// - Reusable `SmtWorkspace` 12 MiB slabs (`SmtSolver.checkScriptWithSlabs` vs fresh `checkScript`)
/// - New verified crypto/net stack (`Ed25519.sign`, `NistEC.signP256`, `Blake2s.hash`, `SHA512.hash`,
///   `XChaCha20Poly1305.seal`, `CryptoKeyRouter` LPM).
proven mod benchmarks.comprehensive.new_features_bench

use al.std.bench.clock
use al.std.core.protocols
use al.std.crypto.blake2s
use al.std.crypto.ecdsa_p256
use al.std.crypto.ed25519
use al.std.crypto.sha512
use al.std.crypto.xchacha20
use al.std.encoding.codable
use al.std.formal.smt_solver
use al.std.formal.smt_workspace
use al.std.io.stdio
use al.std.net.lpm
use al.std.text.substring

pub struct BenchRecord: Codable {
    @field(1) pub let port: u32
    @field(2) pub let drift: i64
    @field(3) pub let tls: bool
    @field(4) pub let timeout: f64
    @field(5) pub let host: Substring
    @field(6) pub let maxConn: u16
    @field(7) pub let priority: i8
}

fun emitMetric(_ name: Span<u8>, iters: u64, ns: u64, unit: Span<u8>)
spec { effects io.stdio } {
    let perOp: u64 = iters > 0 ? (ns / iters) : 0
    IO.print(b"FEAT=")
    IO.print(name)
    IO.print(b" ITERS=")
    IO.printU64(iters)
    IO.print(b" TOTAL_NS=")
    IO.printU64(ns)
    IO.print(b" NS_PER_OP=")
    IO.printU64(perOp)
    IO.print(b" UNIT=")
    IO.println(unit)
}

fun benchCodable() -> u64
spec { effects io.stdio } {
    let rec = BenchRecord(
        port: 8443, drift: -123_456, tls: true, timeout: 2.5,
        host: Substring.fromSpan(b"warp.example"), maxConn: 4096, priority: -5
    )
    let iters: usize = 100_000
    var buf = Span<u8>(stack: 256)
    var sink: u64 = 0

    var t0: u64 = BenchClock.nowNanoseconds()
    for _ in 0..iters { sink +%= rec.encodeJsonBytes(&buf) as u64 }
    emitMetric(b"Codable.encodeJsonBytes", iters: iters as u64, ns: BenchClock.nowNanoseconds() -% t0, unit: b"ns/op")
    let jLen: usize = rec.encodeJsonBytes(&buf)

    t0 = BenchClock.nowNanoseconds()
    for _ in 0..25_000 {
        var enc = JSONEncoder(capacity: 256)
        rec.encodeJson(&enc)
        sink +%= enc.asSubstring().count as u64
        enc.release()
    }
    emitMetric(b"Legacy.JSONEncoder", iters: 25_000, ns: BenchClock.nowNanoseconds() -% t0, unit: b"ns/op")

    t0 = BenchClock.nowNanoseconds()
    for _ in 0..iters {
        do {
            let r: BenchRecord = try BenchRecord.decodeJson(buf[0..jLen])
            sink +%= r.port as u64
        } catch _ {}
    }
    emitMetric(b"Codable.decodeJson", iters: iters as u64, ns: BenchClock.nowNanoseconds() -% t0, unit: b"ns/op")

    var pBuf = Span<u8>(stack: 256)
    t0 = BenchClock.nowNanoseconds()
    for _ in 0..iters { sink +%= rec.encodeProto(&pBuf) as u64 }
    emitMetric(b"Codable.encodeProto", iters: iters as u64, ns: BenchClock.nowNanoseconds() -% t0, unit: b"ns/op")
    let pLen: usize = rec.encodeProto(&pBuf)

    t0 = BenchClock.nowNanoseconds()
    for _ in 0..iters {
        do {
            let r: BenchRecord = try BenchRecord.decodeProto(pBuf, length: pLen)
            sink +%= r.port as u64
        } catch _ {}
    }
    emitMetric(b"Codable.decodeProto", iters: iters as u64, ns: BenchClock.nowNanoseconds() -% t0, unit: b"ns/op")

    var tBuf = Span<u8>(stack: 256)
    t0 = BenchClock.nowNanoseconds()
    for _ in 0..iters { sink +%= rec.encodeToml(&tBuf) as u64 }
    emitMetric(b"Codable.encodeToml", iters: iters as u64, ns: BenchClock.nowNanoseconds() -% t0, unit: b"ns/op")
    sink
}

fun benchSmtSlabs() -> u64
spec { effects io.stdio } {
    let q: Span<u8> = b"(declare-const x (_ BitVec 8))(assert (not (= (bvadd x x) (bvshl x #x01))))(check-sat)"
    let n: usize = 25
    var model = Span<u64>(stack: 16)
    var stats = Span<u32>(stack: 16)
    var sink: u64 = 0
    var t0: u64 = BenchClock.nowNanoseconds()
    for _ in 0..n {
        sink +%= SmtSolver.checkScript(q, srcLen: q.count, maxConflicts: 4096, certifyRup: true, &model, &stats) as u64
    }
    emitMetric(b"SmtSolver.freshAlloc", iters: n as u64, ns: BenchClock.nowNanoseconds() -% t0, unit: b"ns/query")

    var bitPool = Span<u32>(heap: SmtWorkspace.bitPoolCap)
    var cnf = Span<u32>(heap: SmtWorkspace.cnfCap)
    var rup = Span<u32>(heap: SmtWorkspace.rupCap)
    t0 = BenchClock.nowNanoseconds()
    for _ in 0..n {
        sink +%= SmtSolver.checkScriptWithSlabs(
            q, srcLen: q.count, maxConflicts: 4096, certifyRup: true,
            &bitPool, &cnf, &rup, &model, &stats
        ) as u64
    }
    emitMetric(b"SmtSolver.reuseSlabs", iters: n as u64, ns: BenchClock.nowNanoseconds() -% t0, unit: b"ns/query")
    sink
}

fun benchNewCryptoAndNet() -> u64
spec { effects io.stdio } {
    var seed = Span<u8>(stack: 32)
    var sig = Span<u8>(stack: 64)
    for i in 0..32 { seed[i] = (i +% 7) as u8 }
    let msg: Span<u8> = b"al-bench-crypto-message-payload-v0.53"
    var sink: u64 = 0

    var t0: u64 = BenchClock.nowNanoseconds()
    for _ in 0..200 {
        Ed25519.sign(seed, msg, len: msg.count, &sig)
        sink +%= sig[0] as u64
    }
    emitMetric(b"Ed25519.sign", iters: 200, ns: BenchClock.nowNanoseconds() -% t0, unit: b"ns/sign")

    var d = Span<u8>(stack: 32)
    var z = Span<u8>(stack: 32)
    var k = Span<u8>(stack: 32)
    d[31] = 3
    z[31] = 17
    k[31] = 5
    t0 = BenchClock.nowNanoseconds()
    for _ in 0..200 {
        let _ok: bool = ECDSAP256.signDigest(d, z, k, &sig)
        sink +%= sig[0] as u64
    }
    emitMetric(b"ECDSA.P256.sign", iters: 200, ns: BenchClock.nowNanoseconds() -% t0, unit: b"ns/sign")

    var buf64k = Span<u8>(heap: 65_536)
    for i in 0..65_536 { buf64k[i] = ((i *% 31 +% 1) & 0xFF) as u8 }
    var h32 = Span<u8>(stack: 32)
    var h64 = Span<u8>(stack: 64)
    t0 = BenchClock.nowNanoseconds()
    for _ in 0..200 {
        Blake2s.hash(buf64k, count: 65_536, &h32, digestLength: 32)
        sink +%= h32[0] as u64
    }
    emitMetric(b"Blake2s.64KiB", iters: 200, ns: BenchClock.nowNanoseconds() -% t0, unit: b"ns/64KiB")

    t0 = BenchClock.nowNanoseconds()
    for _ in 0..200 {
        SHA512.hash(buf64k, len: 65_536, &h64)
        sink +%= h64[0] as u64
    }
    emitMetric(b"SHA512.64KiB", iters: 200, ns: BenchClock.nowNanoseconds() -% t0, unit: b"ns/64KiB")

    var nonce24 = Span<u8>(stack: 24)
    var aad = Span<u8>(stack: 16)
    var ct = Span<u8>(heap: 16_384)
    var tag = Span<u8>(stack: 16)
    t0 = BenchClock.nowNanoseconds()
    for _ in 0..400 {
        XChaCha20Poly1305.seal(seed, nonce24: nonce24, aad: aad, aadLen: 16, pt: buf64k[0..16_384], ptLen: 16_384, &ct, &tag)
        sink +%= tag[0] as u64
    }
    emitMetric(b"XChaCha20Poly1305.16KiB", iters: 400, ns: BenchClock.nowNanoseconds() -% t0, unit: b"ns/16KiB")

    var pkt = Span<u8>(stack: 40)
    pkt[0] = 0x45
    pkt[12] = 10
    pkt[13] = 20
    pkt[14] = 30
    pkt[15] = 40
    t0 = BenchClock.nowNanoseconds()
    for _ in 0..500_000 {
        sink +%= CryptoKeyRouter.extractIPv4Address(pkt, packetLen: 40, isIngress: true) as u64
    }
    emitMetric(b"LPM.extractIPv4", iters: 500_000, ns: BenchClock.nowNanoseconds() -% t0, unit: b"ns/op")
    sink
}

fun main() -> i32
spec { effects io.stdio } {
    var s: u64 = benchCodable()
    s +%= benchSmtSlabs()
    s +%= benchNewCryptoAndNet()
    IO.print(b"SINK=")
    IO.printlnU64(s & 1)
    0
}
