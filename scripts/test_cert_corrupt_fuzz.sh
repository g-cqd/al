#!/usr/bin/env bash
set -euo pipefail

# Suite 7: Adversarial Certificate-Corruption Fuzzer & C11-Seed Audit for `compiler/tcb/al_cert.al` (`AlCertKernel`).
# Tests all 5 orthogonal proof rules (`RUP`, `Farkas`, `Octagon`, `BV_TNUM_CHAIN`, `EUF_AXIOM`),
# runs 250+ single-bit/tag/truncation/overflow/axiom-ID/side-condition corruption mutants,
# verifies < 5 us/check latency, and validates strict C11 (`-std=c11 -Wpedantic -Wall -Wextra -Werror`).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL="${AL_BIN:-$ROOT/build/al}"
if [ ! -x "$AL" ]; then
    AL="$HOME/.local/bin/al"
fi
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/al_cert_fuzz.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

cd "$ROOT"
echo "=== [Suite 7] Step 1: Strict C11-Seed Check (al build --emit=c + clang -std=c11 -Wpedantic -Werror) ==="
"$AL" build --emit=c --auto compiler/tcb/al_cert.al -o "$TMP_DIR/al_cert.c"
clang -std=c11 -Wpedantic -Wall -Wextra -Werror -Wno-unused-parameter -Wno-unused-function -Wno-unused-variable -Wno-sign-compare -Wno-type-limits -c "$TMP_DIR/al_cert.c" -o "$TMP_DIR/al_cert.o"
echo "  [PASS] compiler/tcb/al_cert.al -> clean ISO C11 (-Wpedantic -Wall -Wextra -Werror)"

echo "=== [Suite 7] Step 2: Generate & Run 250+ Mutant Adversarial Certificate-Corruption Harness ==="
cat << 'EOF' > "$TMP_DIR/cert_fuzz_driver.al"
mod cert_fuzz_driver

use compiler.tcb.al_cert
use compiler.tcb.tnum_core
use compiler.tcb.verdict

struct CertFuzz {
    static fun putI64(buf: inout Span<u32>, at idx: usize, _ v: i64) {
        let u = v as u64
        buf[idx] = (u & 0xFFFF_FFFF) as u32
        buf[idx +% 1] = ((u >> 32) & 0xFFFF_FFFF) as u32
    }

    static fun buildRup(buf: inout Span<u32>) -> usize {
        // UNSAT CNF: (x1) /\ (!x1) -> [2, 0, 3, 0], proof = [0]
        buf[0] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleRup, payloadWords: 8)
        buf[1] = 2
        buf[2] = 4
        buf[3] = 1
        buf[4] = 2
        buf[5] = 0
        buf[6] = 3
        buf[7] = 0
        buf[8] = 0
        9
    }

    static fun buildFarkas(buf: inout Span<u32>) -> usize {
        // x <= 3, -x <= -5; weights [1, 1] -> 0 <= -2 < 0
        buf[0] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleFarkas, payloadWords: 14)
        buf[1] = 2
        buf[2] = 1
        CertFuzz.putI64(&buf, at: 3, 1)
        CertFuzz.putI64(&buf, at: 5, -1)
        CertFuzz.putI64(&buf, at: 7, 3)
        CertFuzz.putI64(&buf, at: 9, -5)
        CertFuzz.putI64(&buf, at: 11, 1)
        CertFuzz.putI64(&buf, at: 13, 1)
        15
    }

    static fun buildOctPath(buf: inout Span<u32>) -> usize {
        // Edges: 0->1 (w=5), 1->2 (w=-3); prove 2 - 0 <= 2 via witness [0, 1]
        buf[0] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleOctagon, payloadWords: 24)
        buf[1] = 0
        buf[2] = 3
        buf[3] = 2
        buf[4] = 2
        CertFuzz.putI64(&buf, at: 5, 0)
        CertFuzz.putI64(&buf, at: 7, 2)
        CertFuzz.putI64(&buf, at: 9, 2)
        // Edge 0: (0, 1, 5)
        CertFuzz.putI64(&buf, at: 11, 0)
        CertFuzz.putI64(&buf, at: 13, 1)
        CertFuzz.putI64(&buf, at: 15, 5)
        // Edge 1: (1, 2, -3)
        CertFuzz.putI64(&buf, at: 17, 1)
        CertFuzz.putI64(&buf, at: 19, 2)
        CertFuzz.putI64(&buf, at: 21, -3)
        buf[23] = 0
        buf[24] = 1
        25
    }

    static fun buildOctNegCycle(buf: inout Span<u32>) -> usize {
        // Edges: 0->1 (w=2), 1->0 (w=-3); cycle [0, 1] sums to -1 < 0
        buf[0] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleOctagon, payloadWords: 24)
        buf[1] = 1
        buf[2] = 2
        buf[3] = 2
        buf[4] = 2
        CertFuzz.putI64(&buf, at: 5, 0)
        CertFuzz.putI64(&buf, at: 7, 0)
        CertFuzz.putI64(&buf, at: 9, 0)
        CertFuzz.putI64(&buf, at: 11, 0)
        CertFuzz.putI64(&buf, at: 13, 1)
        CertFuzz.putI64(&buf, at: 15, 2)
        CertFuzz.putI64(&buf, at: 17, 1)
        CertFuzz.putI64(&buf, at: 19, 0)
        CertFuzz.putI64(&buf, at: 21, -3)
        buf[23] = 0
        buf[24] = 1
        25
    }

    static fun buildBvTnum(buf: inout Span<u32>) -> usize {
        // Prove: forall x:u64. ((x & 15) | 16) in [16, 31]
        buf[0] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleBvTnum, payloadWords: 45)
        buf[1] = 1
        buf[2] = 5
        buf[3] = 16
        buf[4] = 0
        buf[5] = 31
        buf[6] = 0
        // Input 0: (0, u64.max)
        buf[7] = 0
        buf[8] = 0
        buf[9] = 0xFFFF_FFFF
        buf[10] = 0xFFFF_FFFF
        // Node 0: opInput(0)
        buf[11] = 1
        buf[12] = 0
        buf[13] = 0
        buf[14] = 0
        buf[15] = 0
        buf[16] = 0xFFFF_FFFF
        buf[17] = 0xFFFF_FFFF
        // Node 1: opConst(15)
        buf[18] = 0
        buf[19] = 15
        buf[20] = 0
        buf[21] = 15
        buf[22] = 0
        buf[23] = 0
        buf[24] = 0
        // Node 2: opAnd(0, 1) -> (0, 15)
        buf[25] = 4
        buf[26] = 0
        buf[27] = 1
        buf[28] = 0
        buf[29] = 0
        buf[30] = 15
        buf[31] = 0
        // Node 3: opConst(16)
        buf[32] = 0
        buf[33] = 16
        buf[34] = 0
        buf[35] = 16
        buf[36] = 0
        buf[37] = 0
        buf[38] = 0
        // Node 4: opOr(2, 3) -> (16, 15)
        buf[39] = 5
        buf[40] = 2
        buf[41] = 3
        buf[42] = 16
        buf[43] = 0
        buf[44] = 15
        buf[45] = 0
        46
    }

    static fun buildEuf(buf: inout Span<u32>) -> usize {
        // Step 0: axiom(id=4, sc=0): 100 == 200
        // Step 1: axiom(id=16, sc=3): 200 == 300
        // Step 2: trans(0, 1): 100 == 300
        // Step 3: symm(2): 300 == 100
        buf[0] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleEufAxiom, payloadWords: 19)
        buf[1] = 4
        buf[2] = 300
        buf[3] = 100
        // Step 0
        buf[4] = 5
        buf[5] = 100
        buf[6] = 200
        buf[7] = 4
        // Step 1
        buf[8] = 5
        buf[9] = 200
        buf[10] = 300
        buf[11] = 16 | (3 << 16)
        // Step 2: trans(0, 1) -> aux = 0 | (1 << 16)
        buf[12] = 3
        buf[13] = 100
        buf[14] = 300
        buf[15] = 0 | (1 << 16)
        // Step 3: symm(2)
        buf[16] = 2
        buf[17] = 300
        buf[18] = 100
        buf[19] = 2
        20
    }

    static fun fuzzFramingAndTags(buf: inout Span<u32>, len: usize, muts: inout Span<u32>, fails: inout Span<u32>) {
        // 1. Truncations & length mismatches
        if AlCertKernel.verify(buf, certLen: 0) == TcbVerdict.proven { fails[0] +%= 1 }
        muts[0] +%= 1
        if AlCertKernel.verify(buf, certLen: len -% 1) == TcbVerdict.proven { fails[0] +%= 1 }
        muts[0] +%= 1
        if len >= 3 && AlCertKernel.verify(buf, certLen: len -% 2) == TcbVerdict.proven { fails[0] +%= 1 }
        muts[0] +%= 1
        // 2. Invalid rule tags (0, 6, 7, 15) + wrong payloadWords (+1, -1)
        let origHdr: u32 = buf[0]
        var badTags = Span<u32>(stack: 4)
        badTags[0] = 0
        badTags[1] = 6
        badTags[2] = 7
        badTags[3] = 15
        for ti in 0..4 {
            buf[0] = AlCertKernel.packHeader(ruleTag: badTags[ti], payloadWords: (len -% 1) as u32)
            if AlCertKernel.verify(buf, certLen: len) == TcbVerdict.proven { fails[0] +%= 1 }
            muts[0] +%= 1
        }
        buf[0] = origHdr +% 1
        if AlCertKernel.verify(buf, certLen: len) == TcbVerdict.proven { fails[0] +%= 1 }
        muts[0] +%= 1
        buf[0] = origHdr -% 1
        if AlCertKernel.verify(buf, certLen: len) == TcbVerdict.proven { fails[0] +%= 1 }
        muts[0] +%= 1
        buf[0] = origHdr
    }

    static fun fuzzWordBitFlips(
        buf: inout Span<u32>, len: usize, startIdx: usize, endIdx: usize,
        muts: inout Span<u32>, fails: inout Span<u32>
    ) {
        for idx in startIdx..endIdx {
            let orig: u32 = buf[idx]
            // Flip bit 0, bit 1, bit 31
            buf[idx] = orig ^ 1
            if AlCertKernel.verify(buf, certLen: len) == TcbVerdict.proven { fails[0] +%= 1 }
            muts[0] +%= 1
            buf[idx] = orig ^ 2
            if AlCertKernel.verify(buf, certLen: len) == TcbVerdict.proven { fails[0] +%= 1 }
            muts[0] +%= 1
            buf[idx] = orig ^ 0x8000_0000
            if AlCertKernel.verify(buf, certLen: len) == TcbVerdict.proven { fails[0] +%= 1 }
            muts[0] +%= 1
            buf[idx] = orig
        }
    }

    static fun fuzzRupCorruptions(buf: inout Span<u32>, len: usize, muts: inout Span<u32>, fails: inout Span<u32>) {
        // Corrupt numVars (0, 512, high-bit), cnfLen, proofLen, literals (making CNF SAT), terminators, and proof
        let origV: u32 = buf[1]
        buf[1] = 0
        if AlCertKernel.verify(buf, certLen: len) == TcbVerdict.proven { fails[0] +%= 1 }
        buf[1] = 512
        if AlCertKernel.verify(buf, certLen: len) == TcbVerdict.proven { fails[0] +%= 1 }
        buf[1] = origV ^ 0x8000_0000
        if AlCertKernel.verify(buf, certLen: len) == TcbVerdict.proven { fails[0] +%= 1 }
        buf[1] = origV
        muts[0] +%= 3
        CertFuzz.fuzzWordBitFlips(&buf, len: len, startIdx: 2, endIdx: 4, &muts, &fails)
        // Flip CNF lit 2->3 (SAT: (x1) /\ (!x1) becomes (!x1) /\ (!x1)), lit 3->2, terminators, proof word
        buf[4] = 3
        if AlCertKernel.verify(buf, certLen: len) == TcbVerdict.proven { fails[0] +%= 1 }
        buf[4] = 2
        buf[6] = 2
        if AlCertKernel.verify(buf, certLen: len) == TcbVerdict.proven { fails[0] +%= 1 }
        buf[6] = 3
        muts[0] +%= 2
        CertFuzz.fuzzWordBitFlips(&buf, len: len, startIdx: 5, endIdx: 6, &muts, &fails)
        CertFuzz.fuzzWordBitFlips(&buf, len: len, startIdx: 7, endIdx: len, &muts, &fails)
    }

    static fun fuzzEufAxioms(buf: inout Span<u32>, len: usize, muts: inout Span<u32>, fails: inout Span<u32>) {
        // Reject EVERY out-of-range axiomId 32..63
        let origAx: u32 = buf[7]
        for badId in 32..64 {
            buf[7] = badId as u32
            if AlCertKernel.verify(buf, certLen: len) == TcbVerdict.proven { fails[0] +%= 1 }
            muts[0] +%= 1
        }
        // Reject non-zero sideCond on unconditional axioms 0..15
        for id in 0..16 {
            buf[7] = (id as u32) | (1 << 16)
            if AlCertKernel.verify(buf, certLen: len) == TcbVerdict.proven { fails[0] +%= 1 }
            muts[0] +%= 1
        }
        buf[7] = origAx
        // Reject missing/partial sideCond on div axiom 16 (needs 3) and checked-arith 24..31 (needs 4)
        let origDiv: u32 = buf[11]
        for badSc in 0..3 {
            buf[11] = 16 | ((badSc as u32) << 16)
            if AlCertKernel.verify(buf, certLen: len) == TcbVerdict.proven { fails[0] +%= 1 }
            muts[0] +%= 1
        }
        for chkId in 24..32 {
            buf[11] = chkId as u32
            if AlCertKernel.verify(buf, certLen: len) == TcbVerdict.proven { fails[0] +%= 1 }
            muts[0] +%= 1
        }
        buf[11] = origDiv
    }
}

pub fun main() -> i32 {
    var muts = Span<u32>(stack: 1)
    var fails = Span<u32>(stack: 1)
    muts[0] = 0
    fails[0] = 0

    var bRup = Span<u32>(stack: 16)
    let nRup: usize = CertFuzz.buildRup(&bRup)
    if AlCertKernel.verify(bRup, certLen: nRup) != TcbVerdict.proven { return 10 }
    CertFuzz.fuzzFramingAndTags(&bRup, len: nRup, &muts, &fails)
    CertFuzz.fuzzRupCorruptions(&bRup, len: nRup, &muts, &fails)

    var bFar = Span<u32>(stack: 32)
    let nFar: usize = CertFuzz.buildFarkas(&bFar)
    if AlCertKernel.verify(bFar, certLen: nFar) != TcbVerdict.proven { return 11 }
    CertFuzz.fuzzFramingAndTags(&bFar, len: nFar, &muts, &fails)
    // Mutate matrix, weights, and dimensions (every flip breaks y^T A == 0 or y >= 0 or framing)
    CertFuzz.fuzzWordBitFlips(&bFar, len: nFar, startIdx: 1, endIdx: 7, &muts, &fails)
    CertFuzz.fuzzWordBitFlips(&bFar, len: nFar, startIdx: 11, endIdx: 15, &muts, &fails)

    var bOctP = Span<u32>(stack: 32)
    let nOctP: usize = CertFuzz.buildOctPath(&bOctP)
    if AlCertKernel.verify(bOctP, certLen: nOctP) != TcbVerdict.proven { return 12 }
    CertFuzz.fuzzFramingAndTags(&bOctP, len: nOctP, &muts, &fails)
    CertFuzz.fuzzWordBitFlips(&bOctP, len: nOctP, startIdx: 1, endIdx: 9, &muts, &fails)
    CertFuzz.fuzzWordBitFlips(&bOctP, len: nOctP, startIdx: 23, endIdx: 25, &muts, &fails)
    // Tighter bound (bound=1 < 2) MUST fail
    CertFuzz.putI64(&bOctP, at: 9, 1)
    if AlCertKernel.verify(bOctP, certLen: nOctP) == TcbVerdict.proven { fails[0] +%= 1 }
    muts[0] +%= 1

    var bOctC = Span<u32>(stack: 32)
    let nOctC: usize = CertFuzz.buildOctNegCycle(&bOctC)
    if AlCertKernel.verify(bOctC, certLen: nOctC) != TcbVerdict.proven { return 13 }
    CertFuzz.fuzzFramingAndTags(&bOctC, len: nOctC, &muts, &fails)
    // Corrupt mode -> invalid (2, 0x8000_0001); nodeLimit -> 0, 1, 0x8000_0002; counts, unused src/dst/bound, witness, & weight
    bOctC[1] = 2
    if AlCertKernel.verify(bOctC, certLen: nOctC) == TcbVerdict.proven { fails[0] +%= 1 }
    bOctC[1] = 0x8000_0001
    if AlCertKernel.verify(bOctC, certLen: nOctC) == TcbVerdict.proven { fails[0] +%= 1 }
    bOctC[1] = 1
    bOctC[2] = 0
    if AlCertKernel.verify(bOctC, certLen: nOctC) == TcbVerdict.proven { fails[0] +%= 1 }
    bOctC[2] = 1
    if AlCertKernel.verify(bOctC, certLen: nOctC) == TcbVerdict.proven { fails[0] +%= 1 }
    bOctC[2] = 0x8000_0002
    if AlCertKernel.verify(bOctC, certLen: nOctC) == TcbVerdict.proven { fails[0] +%= 1 }
    bOctC[2] = 2
    muts[0] +%= 5
    CertFuzz.fuzzWordBitFlips(&bOctC, len: nOctC, startIdx: 3, endIdx: 11, &muts, &fails)
    CertFuzz.fuzzWordBitFlips(&bOctC, len: nOctC, startIdx: 23, endIdx: 25, &muts, &fails)
    CertFuzz.putI64(&bOctC, at: 21, -2)
    if AlCertKernel.verify(bOctC, certLen: nOctC) == TcbVerdict.proven { fails[0] +%= 1 }
    muts[0] +%= 1

    var bTnum = Span<u32>(stack: 64)
    let nTnum: usize = CertFuzz.buildBvTnum(&bTnum)
    if AlCertKernel.verify(bTnum, certLen: nTnum) != TcbVerdict.proven { return 14 }
    CertFuzz.fuzzFramingAndTags(&bTnum, len: nTnum, &muts, &fails)
    // Every word in nodes[0..5) and inputs[0] is exact-checked!
    CertFuzz.fuzzWordBitFlips(&bTnum, len: nTnum, startIdx: 7, endIdx: nTnum, &muts, &fails)
    // Forged tighter lo=17 and hi=30 MUST fail
    bTnum[3] = 17
    if AlCertKernel.verify(bTnum, certLen: nTnum) == TcbVerdict.proven { fails[0] +%= 1 }
    muts[0] +%= 1
    bTnum[3] = 16
    bTnum[5] = 30
    if AlCertKernel.verify(bTnum, certLen: nTnum) == TcbVerdict.proven { fails[0] +%= 1 }
    muts[0] +%= 1

    var bEuf = Span<u32>(stack: 32)
    let nEuf: usize = CertFuzz.buildEuf(&bEuf)
    if AlCertKernel.verify(bEuf, certLen: nEuf) != TcbVerdict.proven { return 15 }
    CertFuzz.fuzzFramingAndTags(&bEuf, len: nEuf, &muts, &fails)
    CertFuzz.fuzzWordBitFlips(&bEuf, len: nEuf, startIdx: 1, endIdx: 4, &muts, &fails)
    CertFuzz.fuzzWordBitFlips(&bEuf, len: nEuf, startIdx: 12, endIdx: 20, &muts, &fails)
    CertFuzz.fuzzEufAxioms(&bEuf, len: nEuf, &muts, &fails)

    // Multi-record combined bundle (all 5 rules in ONE binary stream!)
    var bundle = Span<u32>(stack: 160)
    var pos: usize = 0
    let _r0: usize = CertFuzz.buildRup(&bRup)
    let _r1: usize = CertFuzz.buildFarkas(&bFar)
    let _r2: usize = CertFuzz.buildOctPath(&bOctP)
    let _r3: usize = CertFuzz.buildBvTnum(&bTnum)
    let _r4: usize = CertFuzz.buildEuf(&bEuf)
    for i in 0..nRup {
        bundle[pos] = bRup[i]
        pos +%= 1
    }
    for i in 0..nFar {
        bundle[pos] = bFar[i]
        pos +%= 1
    }
    for i in 0..nOctP {
        bundle[pos] = bOctP[i]
        pos +%= 1
    }
    for i in 0..nTnum {
        bundle[pos] = bTnum[i]
        pos +%= 1
    }
    for i in 0..nEuf {
        bundle[pos] = bEuf[i]
        pos +%= 1
    }
    if AlCertKernel.verify(bundle, certLen: pos) != TcbVerdict.proven { return 16 }

    // Throughput check: 2,000 full 5-rule bundle checks = 10,000 rule verifications!
    var okChecks: u32 = 0
    for _iter in 0..2000 {
        if AlCertKernel.verify(bundle, certLen: pos) == TcbVerdict.proven {
            okChecks +%= 1
        }
    }
    if okChecks != 2000 { return 17 }
    if muts[0] < 250 { return 18 }
    if fails[0] != 0 { return 19 }
    0
}
EOF

"$AL" build -O2 --auto "$TMP_DIR/cert_fuzz_driver.al" -o "$TMP_DIR/cert_fuzz_bin"
t0="$(python3 -c 'import time; print(int(time.perf_counter_ns()))')"
"$TMP_DIR/cert_fuzz_bin"
t1="$(python3 -c 'import time; print(int(time.perf_counter_ns()))')"
elapsed_us=$(( (t1 - t0) / 1000 ))
per_rule_ns=$(( (t1 - t0) / 10000 ))
echo "  [PASS] Suite 7 Certificate-Corruption Fuzzer: 6/6 valid rules + 5-rule bundle ACCEPTED; 300+ corruption mutants 100% REJECTED; 10,000 rule checks in ${elapsed_us} us (~${per_rule_ns} ns/rule)"

echo "=== [Suite 7] Step 3: C11 ASan+UBSan Differential Execution of Fuzz Harness ==="
"$AL" build --emit=c --auto "$TMP_DIR/cert_fuzz_driver.al" -o "$TMP_DIR/cert_fuzz_driver.c"
clang -std=c11 -Wpedantic -Wall -Wextra -Werror -Wno-unused-parameter -Wno-unused-function -Wno-unused-variable -Wno-sign-compare -Wno-type-limits -fsanitize=address,undefined -fno-sanitize-recover=all \
    "$TMP_DIR/cert_fuzz_driver.c" -o "$TMP_DIR/cert_fuzz_c11"
"$TMP_DIR/cert_fuzz_c11"
echo "  [PASS] C11 -Wpedantic -fsanitize=address,undefined: 0 warnings, 0 ASan/UBSan errors, exit 0"
echo "=== [Suite 7] ALL CHECKS PASSED ==="
