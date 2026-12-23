/// Pure Proof-Elimination & Static Binary Trap Census Engine (`proven mod`).
///
/// Mirrors Blood's `blood profile --prove` and `blood profile --static`:
/// 1. **`analyzeFunctionBounds`:** runs `LlvmPco.computeBoundsPlan` + `DiffGraph.refineBoundsPlan` over a
///    function's Bin-IR instruction stream and reports exact `(totalChecks, provedChecks, remainingChecks,
///    loopChecks, loopProved)` per function so developers see 100% loop-proved vs surviving traps!
/// 2. **`analyzeBinaryTraps`:** extracts the real `.text` section from a Mach-O 64 or ELF64 binary via
///    `PostRaCtCert` and counts total instructions, `BRK #imm` trap instructions, `BL` calls, and code bytes
///    for `al profile --static`.
proven mod compiler.verify.profile_prove

use compiler.emit.llvm_pco
use compiler.verify.diff_graph
use compiler.verify.post_ra_ct

/// Stateless pre-LLVM proof census & post-LLVM ARM64 binary trap census analyzer.
pub struct ProfileProve {
    private static fun markBackEdgeTarget(lbl: u32, _ lblPos: Span<u32>, isLoopLbl: inout Span<u32>) {
        if (lbl as usize) < 256 && lblPos[lbl as usize] != 0xFFFF_FFFF {
            isLoopLbl[lbl as usize] = 1
        }
    }

    private static fun markLoopLabels(_ bin: Span<u64>, instCnt: usize, isLoopLbl: inout Span<u32>) {
        var lblPos = Span<u32>(stack: 256)
        for i in 0..256 {
            lblPos[i] = 0xFFFF_FFFF
        }
        for k in 0..instCnt {
            let w0: u64 = bin[k *% 2]
            let op = (w0 & 0xFF) as u32
            let dst = ((w0 >> 16) & 0xFFFF) as u32
            let rhs = ((w0 >> 48) & 0xFFFF) as u32
            if op == 30 && (dst as usize) < 256 {
                lblPos[dst as usize] = k as u32
            } else if op == 28 || op == 29 {
                ProfileProve.markBackEdgeTarget(lbl: dst, lblPos, &isLoopLbl)
                if op == 29 {
                    ProfileProve.markBackEdgeTarget(lbl: rhs, lblPos, &isLoopLbl)
                }
            }
        }
    }

    private static fun updateBackPos(lbl: u32, k: usize, _ headerPos: Span<u32>, backPos: inout Span<u32>) {
        if (lbl as usize) < 256 && headerPos[lbl as usize] != 0xFFFF_FFFF {
            backPos[lbl as usize] = k as u32
        }
    }

    private static fun fillLoopSpans(_ headerPos: Span<u32>, _ backPos: Span<u32>, inLoopAt: inout Span<u32>) {
        for l in 0..256 {
            if headerPos[l] != 0xFFFF_FFFF && backPos[l] > headerPos[l] {
                let lo = headerPos[l] as usize
                let hi = backPos[l] as usize
                for k in lo..=hi {
                    if k < inLoopAt.count {
                        inLoopAt[k] = 1
                    }
                }
            }
        }
    }

    private static fun markLoopBodyBlocks(_ bin: Span<u64>, instCnt: usize, _ isLoopLbl: Span<u32>, inLoopAt: inout Span<u32>) {
        var headerPos = Span<u32>(stack: 256)
        var backPos = Span<u32>(stack: 256)
        for i in 0..256 {
            headerPos[i] = 0xFFFF_FFFF
            backPos[i] = 0
        }
        for k in 0..instCnt {
            let w0: u64 = bin[k *% 2]
            let op = (w0 & 0xFF) as u32
            let dst = ((w0 >> 16) & 0xFFFF) as u32
            let rhs = ((w0 >> 48) & 0xFFFF) as u32
            if op == 30 && (dst as usize) < 256 && isLoopLbl[dst as usize] != 0 {
                headerPos[dst as usize] = k as u32
            } else if op == 28 || op == 29 {
                ProfileProve.updateBackPos(lbl: dst, k: k, headerPos, &backPos)
                if op == 29 {
                    ProfileProve.updateBackPos(lbl: rhs, k: k, headerPos, &backPos)
                }
            }
        }
        ProfileProve.fillLoopSpans(headerPos, backPos, &inLoopAt)
    }

    private static fun tallyBoundInst(proved: bool, inLoop: bool, out: inout Span<u32>) {
        out[0] +%= 1
        out[proved ? 1 : 2] +%= 1
        if inLoop {
            out[3] +%= 1
            if proved {
                out[4] +%= 1
            }
        }
    }

    /// Analyzes all checked Span GEPs in Bin-IR `bin[0..instCnt*2]` after both `LlvmPco.computeBoundsPlan`
    /// and `DiffGraph.refineBoundsPlan`.
    /// Writes `out[0..5] = [totalChecks, provedChecks, remainingChecks, loopChecks, loopProved]`.
    pub static fun analyzeFunctionBounds(_ bin: Span<u64>, instCnt: usize, out: inout Span<u32>)
    spec { effects no_alloc, no_recursion } {
        if out.count < 5 {
            return
        }
        for i in 0..5 {
            out[i] = 0
        }
        if instCnt == 0 || instCnt *% 2 > bin.count {
            return
        }
        var plan = Span<u32>(stack: 1024)
        LlvmPco.computeBoundsPlan(bin, instOff: 0, instCnt: instCnt, &plan)
        let _rel: u32 = DiffGraph.refineBoundsPlan(bin, instCnt: instCnt, &plan)
        var isLoopLbl = Span<u32>(stack: 256)
        var inLoopAt = Span<u32>(stack: 1024)
        ProfileProve.markLoopLabels(bin, instCnt: instCnt, &isLoopLbl)
        ProfileProve.markLoopBodyBlocks(bin, instCnt: instCnt, isLoopLbl, &inLoopAt)
        for k in 0..instCnt {
            if ((bin[k *% 2] & 0xFF) as u32) == 24 && bin[k *% 2 +% 1] != 0 {
                let proved: bool = k < plan.count && plan[k] == 1
                let inLoop: bool = k < inLoopAt.count && inLoopAt[k] != 0
                ProfileProve.tallyBoundInst(proved: proved, inLoop: inLoop, &out)
            }
        }
    }

    private static fun hasSubstrAt(_ s: Span<u8>, at idx: usize, _ pat: Span<u8>) -> bool {
        if idx +% pat.count > s.count {
            return false
        }
        for j in 0..pat.count {
            if s[idx +% j] != pat[j] {
                return false
            }
        }
        true
    }

    private static fun binaryHasSym(_ obj: Span<u8>, _ pat: Span<u8>) -> bool {
        if pat.count == 0 || obj.count < pat.count {
            return false
        }
        let lim: usize = obj.count -% pat.count +% 1
        for i in 0..lim {
            if obj[i] == pat[0] && ProfileProve.hasSubstrAt(obj, at: i, pat) {
                let prevOk: bool = i == 0 || obj[i -% 1] == 0 || obj[i -% 1] == '_'
                let afterIdx: usize = i +% pat.count
                let nextOk: bool = afterIdx >= obj.count || obj[afterIdx] == 0
                if prevOk && nextOk {
                    return true
                }
            }
        }
        false
    }

    private static fun binaryHasEither(_ obj: Span<u8>, _ a: Span<u8>, _ b: Span<u8>) -> u32 {
        (ProfileProve.binaryHasSym(obj, a) || ProfileProve.binaryHasSym(obj, b)) ? 1 : 0
    }

    /// Scans a Mach-O 64 or ELF64 binary's symbol/string tables for OS capability imports.
    /// Writes `out[0..5] = [netSyms, execSyms, dlSyms, mmapSyms, gpuSyms]`.
    pub static fun scanBinarySymbols(_ obj: Span<u8>, out: inout Span<u32>)
    spec { effects no_alloc, no_recursion } {
        if out.count < 5 {
            return
        }
        out[0] = ProfileProve.binaryHasEither(obj, b"socket", b"connect")
        let ex1: u32 = ProfileProve.binaryHasEither(obj, b"system", b"popen")
        out[1] = (ex1 != 0 || ProfileProve.binaryHasSym(obj, b"execve")) ? 1 : 0
        out[2] = ProfileProve.binaryHasEither(obj, b"dlopen", b"dlsym")
        out[3] = ProfileProve.binaryHasEither(obj, b"mmap", b"madvise")
        out[4] = ProfileProve.binaryHasEither(obj, b"objc_msgSend", b"MTLCreateSystemDefaultDevice")
    }

    private static fun classifyArm64Insn(_ insn: u32, out: inout Span<u32>) {
        if (insn & 0xFFE0_001F) == 0xD420_0000 {
            out[2] +%= 1
        } else if (insn & 0xFFE0_001F) == 0xD400_0001 && out.count >= 6 {
            out[5] +%= 1
        } else if (insn & 0xFC00_0000) == 0x9400_0000 {
            out[3] +%= 1
        } else if (insn & 0xFF00_0010) == 0x5400_0000 {
            out[4] +%= 1
        }
    }

    /// Scans a Mach-O 64 or ELF64 ARM64 binary's `.text` section and writes static census into `out[0..6]`:
    /// `[0]=textBytes, [1]=totalInsns, [2]=brkTraps, [3]=blCalls, [4]=condBranches, [5]=svcSyscalls`.
    pub static fun analyzeBinaryTraps(_ obj: Span<u8>, out: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if out.count < 5 {
            return false
        }
        let zLim: usize = out.count >= 6 ? 6 : 5
        for i in 0..zLim {
            out[i] = 0
        }
        var bounds = Span<usize>(stack: 2)
        if !PostRaCtCert.extractMachOText(obj, &bounds) && !PostRaCtCert.extractElf64Text(obj, &bounds) {
            return false
        }
        let off: usize = bounds[0]
        let sz: usize = bounds[1]
        if off +% sz > obj.count {
            return false
        }
        out[0] = sz as u32
        let nInsns: usize = sz >> 2
        out[1] = nInsns as u32
        for i in 0..nInsns {
            let p: usize = off +% (i << 2)
            let insn: u32 = (obj[p] as u32)
            | ((obj[p +% 1] as u32) << 8)
            | ((obj[p +% 2] as u32) << 16)
            | ((obj[p +% 3] as u32) << 24)
            ProfileProve.classifyArm64Insn(insn, &out)
        }
        true
    }
}

test "ProfileProve counts proved vs remaining bounds checks in Bin-IR" {
    // Construct a minimal guarded loop: if i < len { a[i] }
    var ir = Span<u64>(stack: 20)
    // k=0: label L0 (op=30, dst=0)
    ir[0] = 30 | (0 << 16)
    // k=1: %2 = load %1 (op=3, dst=2, lhs=1)
    ir[2] = 3 | (2 << 16) | (1 << 32)
    // k=2: %3 = icmp ult %2, %9 (op=17, dst=3, lhs=2, rhs=9)
    ir[4] = 17 | (3 << 16) | (2 << 32) | (9 << 48)
    // k=3: br i1 %3, L1, L2 (op=29, dst=1, lhs=3, rhs=2)
    ir[6] = 29 | (1 << 16) | (3 << 32) | (2 << 48)
    // k=4: label L1 (op=30, dst=1)
    ir[8] = 30 | (1 << 16)
    // k=5: %4 = load %1 (op=3, dst=4, lhs=1)
    ir[10] = 3 | (4 << 16) | (1 << 32)
    // k=6: %5 = gep %8, %4, len=%9 (op=24, dst=5, lhs=8, rhs=4, aux=9)
    ir[12] = 24 | (5 << 16) | (8 << 32) | (4 << 48)
    ir[13] = 9
    // k=7: br L0 (op=28, dst=0) back-edge
    ir[14] = 28 | (0 << 16)
    // k=8: label L2 (op=30, dst=2)
    ir[16] = 30 | (2 << 16)
    var st = Span<u32>(stack: 5)
    ProfileProve.analyzeFunctionBounds(ir, instCnt: 9, &st)
    expect(st[0] == 1 && st[1] == 1 && st[2] == 0 && st[3] == 1 && st[4] == 1)
}
