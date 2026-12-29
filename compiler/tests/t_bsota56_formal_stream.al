/// End-to-End Regression Suite — `BSOTA-56 W92-C` (`t1107`):
/// `TextOutputStreamable` (`TextSpanSink` 0-alloc & owned `String` byte-for-byte parity) on
/// `std/formal/{verdict,witness,contracts}.al` (`0` leaks).
proven mod compiler.tests.t_bsota56_formal_stream

use al.std.formal.contracts
use al.std.formal.verdict
use al.std.formal.witness
use al.std.text.string
use al.std.text.text_stream

test "t1107 #1: ProofVerdict, UnknownReason & InsertStatus TextOutputStreamable parity (0 leaks)" {
    let p: ProofVerdict = ProofVerdict.proven()
    let r: ProofVerdict = ProofVerdict.refuted()
    let u: ProofVerdict = ProofVerdict.unknown(.budgetExhausted)
    let uNone: ProofVerdict = ProofVerdict.unknown(.none)

    var b1 = Span<u8>(stack: 64)
    var s1 = TextSpanSink(buffer: b1)
    expect(p.write(to: &s1) && s1.written == b"PROVEN" && p.toString().utf8 == s1.written)

    var b2 = Span<u8>(stack: 64)
    var s2 = TextSpanSink(buffer: b2)
    expect(r.write(to: &s2) && s2.written == b"REFUTED" && r.toString().utf8 == s2.written)

    var b3 = Span<u8>(stack: 64)
    var s3 = TextSpanSink(buffer: b3)
    expect(u.write(to: &s3) && s3.written == b"UNKNOWN(budgetExhausted)" && u.toString().utf8 == s3.written)
    expect(uNone.toString().utf8 == b"UNKNOWN")

    let st: InsertStatus = .duplicate
    var b4 = Span<u8>(stack: 32)
    var s4 = TextSpanSink(buffer: b4)
    expect(st.write(to: &s4) && s4.written == b"duplicate" && st.toString().utf8 == s4.written)
}

test "t1107 #2: Linear ProofWitness & VerifiedHandle borrow-streaming without consuming (0 leaks)" {
    let w = ProofWitness.mint(claimTag: 0x5349_4731)
    var wBuf = Span<u8>(stack: 64)
    var wSink = TextSpanSink(buffer: wBuf)
    expect(w.write(to: &wSink) && wSink.written == b"ProofWitness(claim=0x53494731)")
    expect(w.toString().utf8 == wSink.written)

    let vh = VerifiedHandle.wrap(handle: 42, witness: consume w)
    var hBuf = Span<u8>(stack: 80)
    var hSink = TextSpanSink(buffer: hBuf)
    expect(vh.write(to: &hSink) && hSink.written == b"VerifiedHandle(handle=42, claim=0x53494731)")
    expect(vh.toString().utf8 == hSink.written)
    expect(vh.unwrap() == 42)
}

test "t1107 #3: ContractWitness, RefinedRangeU64, NonZeroU64 & SnapshotU64 TextOutputStreamable parity (0 leaks)" {
    let cw: ContractWitness = ContractWitness.certify(claimTag: 7, subjectHash: 0xCAFE, predicateHolds: true)
    var b1 = Span<u8>(stack: 80)
    var s1 = TextSpanSink(buffer: b1)
    expect(cw.write(to: &s1) && s1.written == b"ContractWitness(tag=7, hash=0xcafe, valid=true)" && cw.toString().utf8 == s1.written)

    let rr: RefinedRangeU64 = RefinedRangeU64.validate(443, minVal: 1, maxVal: 65_535)
    var b2 = Span<u8>(stack: 96)
    var s2 = TextSpanSink(buffer: b2)
    expect(rr.write(to: &s2) && s2.written == b"RefinedRangeU64(value=443, min=1, max=65535, ok=true)" && rr.toString().utf8 == s2.written)

    let nz: NonZeroU64 = NonZeroU64.make(0)
    var b3 = Span<u8>(stack: 64)
    var s3 = TextSpanSink(buffer: b3)
    expect(nz.write(to: &s3) && s3.written == b"NonZeroU64(value=1, ok=false)" && nz.toString().utf8 == s3.written)

    let sn: SnapshotU64 = SnapshotU64.capture(10)
    var b4 = Span<u8>(stack: 64)
    var s4 = TextSpanSink(buffer: b4)
    expect(sn.write(to: &s4) && s4.written == b"SnapshotU64(before=10)" && sn.toString().utf8 == s4.written)
}
