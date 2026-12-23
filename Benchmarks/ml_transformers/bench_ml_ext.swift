// Bespoke Swift 6.4 benchmark part 2 (swiftc -O -whole-module-optimization), Basalt pendant.
import Darwin
import Foundation

@inline(__always)
func nowNs() -> UInt64 {
    var ts = timespec()
    clock_gettime(CLOCK_MONOTONIC, &ts)
    return UInt64(ts.tv_sec) &* 1_000_000_000 &+ UInt64(ts.tv_nsec)
}

@inline(__always)
func dotF32(_ a: UnsafePointer<Float>, _ b: UnsafePointer<Float>, _ n: Int) -> Float {
    var acc: Float = 0.0
    for i in 0 ..< n { acc = acc.addingProduct(a[i], b[i]) }
    return acc
}

func benchFlashAttnOnline() {
    let maxSeq = 256, nH = 4, nKv = 2, hd = 64, pos = 255
    let total = maxSeq * nKv * hd
    var kCache = ContiguousArray<Float>(repeating: 0, count: total)
    var vCache = ContiguousArray<Float>(repeating: 0, count: total)
    for i in 0 ..< total {
        kCache[i] = (Float((i * 7) % 13) - 6.0) * 0.1
        vCache[i] = (Float((i * 5 + 3) % 11) - 5.0) * 0.1
    }
    var qVec = ContiguousArray<Float>(repeating: 0, count: 256)
    var attnOut = ContiguousArray<Float>(repeating: 0, count: 256)
    for i in 0 ..< 256 { qVec[i] = (Float((i * 11) % 9) - 4.0) * 0.15 }
    let scale: Float = 1.0 / sqrtf(Float(hd))
    let iters = 300
    kCache.withUnsafeBufferPointer { kb in
        vCache.withUnsafeBufferPointer { vb in
            qVec.withUnsafeMutableBufferPointer { qb in
                attnOut.withUnsafeMutableBufferPointer { ab in
                    let kp = kb.baseAddress!, vp = vb.baseAddress!, qp = qb.baseAddress!, ap = ab.baseAddress!
                    let t0 = nowNs()
                    var acc: Float = 0.0
                    for it in 0 ..< iters {
                        qp[it & 255] += 0.001
                        for qh in 0 ..< nH {
                            let kvh = qh / (nH / nKv)
                            let ao = ap.advanced(by: qh * hd)
                            let qs = qp.advanced(by: qh * hd)
                            for d in 0 ..< hd { ao[d] = 0.0 }
                            var m: Float = -.infinity, l: Float = 0.0
                            for t in 0 ... pos {
                                let kvOff = (t * nKv + kvh) * hd
                                let score = dotF32(qs, kp.advanced(by: kvOff), hd) * scale
                                let vs = vp.advanced(by: kvOff)
                                if l == 0.0 {
                                    m = score; l = 1.0
                                    for d in 0 ..< hd { ao[d] = vs[d] }
                                } else if score > m {
                                    let alpha = expf(m - score)
                                    l = l * alpha + 1.0; m = score
                                    for d in 0 ..< hd { ao[d] = ao[d] * alpha + vs[d] }
                                } else {
                                    let beta = expf(score - m)
                                    l += beta
                                    for d in 0 ..< hd { ao[d] = ao[d].addingProduct(beta, vs[d]) }
                                }
                            }
                            let invL = 1.0 / l
                            for d in 0 ..< hd { ao[d] *= invL }
                        }
                        acc += ap[0] + ap[255]
                    }
                    let dt = nowNs() &- t0
                    print("flash_attn_online_256 \(dt) \(iters) \(Int64(acc * 100.0))")
                }
            }
        }
    }
}

let kGauss16: [Float] = [
    -2.7326, -2.0690, -1.6180, -1.2562, -0.9424, -0.6568, -0.3881, -0.1284,
     0.1284,  0.3881,  0.6568,  0.9424,  1.2562,  1.6180,  2.0690,  2.7326
]

@inline(__always)
func fwhtInPlace(_ buf: UnsafeMutablePointer<Float>, _ dim: Int) {
    var h = 1
    while h < dim {
        let step = h << 1
        var b = 0
        while b < dim {
            for j in 0 ..< h {
                let u = buf[b &+ j], v = buf[b &+ j &+ h]
                buf[b &+ j] = u + v
                buf[b &+ j &+ h] = u - v
            }
            b &+= step
        }
        h = step
    }
    let inv: Float = 1.0 / sqrtf(Float(dim))
    for i in 0 ..< dim { buf[i] *= inv }
}

@inline(__always)
func nearest4(_ v: Float, _ cents: UnsafePointer<Float>) -> UInt8 {
    var lo = 0, hi = 15
    for _ in 0 ..< 4 {
        let mid = (lo &+ hi) >> 1
        if v > 0.5 * (cents[mid] + cents[mid &+ 1]) { lo = mid &+ 1 } else { hi = mid }
    }
    return UInt8(lo)
}

func benchTurboQuantRabitq() {
    let dim = 128, nVecs = 512
    var signs = ContiguousArray<Float>(repeating: 0, count: dim)
    var cents = ContiguousArray<Float>(repeating: 0, count: 16)
    var z: UInt64 = 0x5455_5242_4F51_5541
    for i in 0 ..< dim {
        z &+= 0x9E37_79B9_7F4A_7C15
        var x = z
        x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
        x = x ^ (x >> 31)
        signs[i] = (x & 1) == 0 ? 1.0 : -1.0
    }
    let invS: Float = 1.0 / sqrtf(Float(dim))
    for i in 0 ..< 16 { cents[i] = kGauss16[i] * invS }

    var allCodes = ContiguousArray<UInt8>(repeating: 0, count: nVecs * 64)
    var scales = ContiguousArray<Float>(repeating: 0, count: nVecs)
    var tmpX = ContiguousArray<Float>(repeating: 0, count: dim)
    var rot = ContiguousArray<Float>(repeating: 0, count: dim)
    var q = ContiguousArray<Float>(repeating: 0, count: dim)
    var rotQ = ContiguousArray<Float>(repeating: 0, count: dim)

    let sp = signs.withUnsafeBufferPointer { $0.baseAddress! }
    let cp = cents.withUnsafeBufferPointer { $0.baseAddress! }
    let acp = allCodes.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let scp = scales.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let txp = tmpX.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let rp = rot.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let qp = q.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let rqp = rotQ.withUnsafeMutableBufferPointer { $0.baseAddress! }

    for v in 0 ..< nVecs {
        for d in 0 ..< dim { txp[d] = (Float((v * 13 + d * 7) % 17) - 8.0) * 0.125 }
        let norm = sqrtf(dotF32(txp, txp, dim))
        let invN = 1.0 / norm
        for d in 0 ..< dim { rp[d] = txp[d] * invN * sp[d] }
        fwhtInPlace(rp, dim)
        var dotUX: Float = 0.0
        let cs = acp.advanced(by: v * 64)
        for j in 0 ..< 64 {
            let c0 = nearest4(rp[j * 2], cp), c1 = nearest4(rp[j * 2 + 1], cp)
            cs[j] = c0 | (c1 << 4)
            dotUX = dotUX.addingProduct(rp[j * 2], cp[Int(c0)])
            dotUX = dotUX.addingProduct(rp[j * 2 + 1], cp[Int(c1)])
        }
        scp[v] = norm / max(dotUX, 1e-6)
    }
    for d in 0 ..< dim { qp[d] = (Float((d * 5 + 1) % 11) - 5.0) * 0.2 }
    let iters = 400
    let t0 = nowNs()
    var acc: Float = 0.0
    for it in 0 ..< iters {
        qp[it & 127] += 0.001
        for d in 0 ..< dim { rqp[d] = qp[d] * sp[d] }
        fwhtInPlace(rqp, dim)
        for v in 0 ..< nVecs {
            let cs = acp.advanced(by: v * 64)
            var a0: Float = 0.0, a1: Float = 0.0
            for j in 0 ..< 64 {
                let b = Int(cs[j])
                a0 = a0.addingProduct(rqp[j &* 2], cp[b & 0x0F])
                a1 = a1.addingProduct(rqp[j &* 2 &+ 1], cp[b >> 4])
            }
            acc += (a0 + a1) * scp[v]
        }
    }
    let dt = nowNs() &- t0
    print("turboquant_fwht_rabitq \(dt) \(iters) \(Int64(acc * 10.0))")
}

func benchSpeculativeVerify() {
    let vocab = 256
    var draft = ContiguousArray<Float>(repeating: 0, count: vocab)
    var target = ContiguousArray<Float>(repeating: 0, count: vocab)
    var res = ContiguousArray<Float>(repeating: 0, count: vocab)
    let invV: Float = 1.0 / Float(vocab)
    for i in 0 ..< vocab {
        draft[i] = i == 0 ? 0.5 : (0.5 / Float(vocab - 1))
        target[i] = i == 1 ? 0.5 : (0.5 / Float(vocab - 1))
    }
    let iters = 4000
    draft.withUnsafeBufferPointer { db in
        target.withUnsafeBufferPointer { tb in
            res.withUnsafeMutableBufferPointer { rb in
                let dp = db.baseAddress!, tp = tb.baseAddress!, rp = rb.baseAddress!
                let t0 = nowNs()
                var tokSum: Int64 = 0
                for it in 0 ..< iters {
                    let coin = Float(it & 7) * 0.12
                    let ap = tp[0] / dp[0]
                    if coin >= ap {
                        var tot: Float = 0.0
                        for i in 0 ..< vocab {
                            let e = tp[i] - dp[i]
                            let p: Float = e > 0.0 ? e : 0.0
                            rp[i] = p; tot += p
                        }
                        let invT = 1.0 / tot, u = 0.35 + invV
                        var cdf: Float = 0.0, pick = 0
                        for i in 0 ..< vocab {
                            let p = rp[i] * invT
                            if p > 0.0 { pick = i; cdf += p; if cdf >= u { break } }
                        }
                        tokSum &+= Int64(pick)
                    }
                }
                let dt = nowNs() &- t0
                print("speculative_verify_256 \(dt) \(iters) \(tokSum)")
            }
        }
    }
}

@inline(__always)
func jsonStep(_ st: Int, _ depth: inout Int, _ mask: inout UInt32, _ b: UInt8) -> Int {
    if st == 7 { return 7 }
    if st == 1 {
        if b == 92 { return 2 }
        if b == 34 {
            let inObj = depth > 0 && ((mask >> (depth - 1)) & 1) == 1
            return depth == 0 ? 6 : (inObj ? 5 : 3)
        }
        return b >= 32 ? 1 : 7
    }
    if st == 2 { return 1 }
    if b == 32 || b == 9 || b == 10 || b == 13 { return st }
    if st == 4 {
        if b == 34 { return 1 }
        if b == 125 { depth -= 1; return depth == 0 ? 6 : 3 }
        return 7
    }
    if st == 5 { return b == 58 ? 0 : 7 }
    if st == 0 {
        if b == 123 && depth < 31 { mask |= (1 << depth); depth += 1; return 4 }
        if b == 91 && depth < 31 { mask &= ~(1 << depth); depth += 1; return 0 }
        if b == 34 { return 1 }
        if (b >= 48 && b <= 57) || b == 45 || b == 116 || b == 102 || b == 110 { return depth == 0 ? 6 : 3 }
        return 7
    }
    if st == 3 {
        if (b >= 48 && b <= 57) || b == 45 || b == 46 || (b >= 97 && b <= 122) { return 3 }
        let inObj = depth > 0 && ((mask >> (depth - 1)) & 1) == 1
        if b == 44 { return inObj ? 4 : 0 }
        if (inObj && b == 125) || (!inObj && b == 93) { depth -= 1; return depth == 0 ? 6 : 3 }
        return 7
    }
    return 7
}

func benchJsonGrammarMask() {
    let vocab = 1024
    let pat: [UInt8] = Array("{\"k\":42}BAD".utf8)
    var offs = ContiguousArray<UInt32>(repeating: 0, count: vocab)
    var lens = ContiguousArray<UInt32>(repeating: 0, count: vocab)
    var logits = ContiguousArray<Float>(repeating: 1.0, count: vocab)
    for i in 0 ..< vocab {
        let m = i & 3
        offs[i] = m == 0 ? 0 : (m == 1 ? 1 : (m == 2 ? 5 : 8))
        lens[i] = m == 0 ? 1 : (m == 1 ? 4 : 3)
    }
    let iters = 1000
    pat.withUnsafeBufferPointer { pb in
        offs.withUnsafeBufferPointer { ob in
            lens.withUnsafeBufferPointer { lb in
                logits.withUnsafeMutableBufferPointer { lgb in
                    let pp = pb.baseAddress!, op = ob.baseAddress!, lp = lb.baseAddress!, lgp = lgb.baseAddress!
                    let t0 = nowNs()
                    var sumAllowed: Int64 = 0
                    for _ in 0 ..< iters {
                        var allowed = 0
                        for tid in 0 ..< vocab {
                            var st = 4, dep = 1, msk: UInt32 = 1
                            var ok = true
                            let o = Int(op[tid]), l = Int(lp[tid])
                            for k in 0 ..< l {
                                st = jsonStep(st, &dep, &msk, pp[o &+ k])
                                if st == 7 { ok = false; break }
                            }
                            if ok { allowed &+= 1 } else { lgp[tid] = -.infinity }
                        }
                        sumAllowed &+= Int64(allowed)
                    }
                    let dt = nowNs() &- t0
                    print("json_grammar_mask_1024 \(dt) \(iters) \(sumAllowed)")
                }
            }
        }
    }
}

func benchEmbedTopK() {
    let docCount = 512, dim = 128, topK = 8
    var corpus = ContiguousArray<Float>(repeating: 0, count: docCount * dim)
    for d in 0 ..< docCount {
        for j in 0 ..< dim { corpus[d * dim + j] = (Float((d * 11 + j * 7) % 19) - 9.0) * 0.1 }
    }
    var query = ContiguousArray<Float>(repeating: 0, count: dim)
    for j in 0 ..< dim { query[j] = (Float((j * 5 + 3) % 13) - 6.0) * 0.15 }
    var outId = ContiguousArray<UInt32>(repeating: 0, count: topK)
    var outSc = ContiguousArray<Float>(repeating: 0, count: topK)
    let iters = 400
    corpus.withUnsafeBufferPointer { cb in
        query.withUnsafeMutableBufferPointer { qb in
            outId.withUnsafeMutableBufferPointer { ib in
                outSc.withUnsafeMutableBufferPointer { sb in
                    let cp = cb.baseAddress!, qp = qb.baseAddress!, ip = ib.baseAddress!, sp = sb.baseAddress!
                    let t0 = nowNs()
                    var acc: Float = 0.0
                    var idSum: Int64 = 0
                    for it in 0 ..< iters {
                        qp[it & 127] += 0.001
                        var filled = 0
                        var thresh: Float = -.infinity
                        for d in 0 ..< docCount {
                            let sc = dotF32(qp, cp.advanced(by: d &* dim), dim)
                            if filled < topK || sc > thresh {
                                var pos = filled
                                while pos > 0 && sp[pos &- 1] < sc {
                                    if pos < topK { ip[pos] = ip[pos &- 1]; sp[pos] = sp[pos &- 1] }
                                    pos &-= 1
                                }
                                if pos < topK { ip[pos] = UInt32(d); sp[pos] = sc }
                                if filled < topK { filled &+= 1 }
                                if filled == topK { thresh = sp[topK &- 1] }
                            }
                        }
                        acc += sp[0] + sp[7]
                        idSum &+= Int64(ip[0])
                    }
                    let dt = nowNs() &- t0
                    print("embed_topk_512x128 \(dt) \(iters) \(idSum + Int64(acc * 10.0))")
                }
            }
        }
    }
}

func benchSparse24Gemv() {
    let rows = 256, cols = 1024, gpr = cols / 4, mStride = (gpr + 1) / 2, vStride = gpr * 2
    var dense = ContiguousArray<Float>(repeating: 0, count: rows * cols)
    var vals = ContiguousArray<Float>(repeating: 0, count: rows * vStride)
    var meta = ContiguousArray<UInt8>(repeating: 0, count: rows * mStride)
    for i in 0 ..< (rows * cols) { dense[i] = (Float((i * 13) % 17) - 8.0) * 0.125 }
    for r in 0 ..< rows {
        for g in 0 ..< gpr {
            let gb = r * cols + g * 4
            var b0 = 0, b1 = 1
            var m0 = abs(dense[gb]), m1 = abs(dense[gb + 1])
            if m1 > m0 { swap(&b0, &b1); swap(&m0, &m1) }
            for j in 2 ..< 4 {
                let m = abs(dense[gb + j])
                if m > m0 { b1 = b0; m1 = m0; b0 = j; m0 = m }
                else if m > m1 { b1 = j; m1 = m }
            }
            let lo = min(b0, b1), hi = max(b0, b1)
            vals[r * vStride + g * 2] = dense[gb + lo]
            vals[r * vStride + g * 2 + 1] = dense[gb + hi]
            let nib = UInt8((lo & 3) | ((hi & 3) << 2))
            meta[r * mStride + (g >> 1)] |= (g & 1) == 0 ? nib : (nib << 4)
        }
    }
    var x = ContiguousArray<Float>(repeating: 0, count: cols)
    var out = ContiguousArray<Float>(repeating: 0, count: rows)
    for j in 0 ..< cols { x[j] = (Float((j * 7) % 11) - 5.0) * 0.1 }
    let iters = 300
    vals.withUnsafeBufferPointer { vb in
        meta.withUnsafeBufferPointer { mb in
            x.withUnsafeMutableBufferPointer { xb in
                out.withUnsafeMutableBufferPointer { ob in
                    let vp = vb.baseAddress!, mp = mb.baseAddress!, xp = xb.baseAddress!, op = ob.baseAddress!
                    let t0 = nowNs()
                    var acc: Float = 0.0
                    for it in 0 ..< iters {
                        xp[it & 255] += 0.001
                        for r in 0 ..< rows {
                            let vr = vp.advanced(by: r &* vStride)
                            let mr = mp.advanced(by: r &* mStride)
                            var sum: Float = 0.0
                            for g in 0 ..< gpr {
                                let nib = Int((mr[g >> 1] >> ((g & 1) &* 4)) & 0x0F)
                                sum = sum.addingProduct(vr[g &* 2], xp[g &* 4 &+ (nib & 3)])
                                sum = sum.addingProduct(vr[g &* 2 &+ 1], xp[g &* 4 &+ ((nib >> 2) & 3)])
                            }
                            op[r] = sum
                        }
                        acc += op[0] + op[rows - 1]
                    }
                    let dt = nowNs() &- t0
                    print("sparse24_gemv_256x1024 \(dt) \(iters) \(Int64(acc * 10.0))")
                }
            }
        }
    }
}

func benchVitPatchAttn() {
    let seqLen = 16, hd = 64
    var img = ContiguousArray<Float>(repeating: 0, count: 16 * 16 * 3)
    var patches = ContiguousArray<Float>(repeating: 0, count: 16 * 48)
    var q = ContiguousArray<Float>(repeating: 0, count: seqLen * hd)
    var k = ContiguousArray<Float>(repeating: 0, count: seqLen * hd)
    var v = ContiguousArray<Float>(repeating: 0, count: seqLen * hd)
    var out = ContiguousArray<Float>(repeating: 0, count: seqLen * hd)
    var scores = ContiguousArray<Float>(repeating: 0, count: seqLen)
    for i in 0 ..< (16 * 16 * 3) { img[i] = (Float((i * 5) % 13) - 6.0) * 0.1 }
    for i in 0 ..< (seqLen * hd) {
        q[i] = (Float((i * 7) % 11) - 5.0) * 0.15
        k[i] = (Float((i * 5 + 1) % 11) - 5.0) * 0.15
        v[i] = (Float((i * 3 + 2) % 9) - 4.0) * 0.15
    }
    let invS: Float = 1.0 / sqrtf(Float(hd))
    let iters = 500
    let ip = img.withUnsafeBufferPointer { $0.baseAddress! }
    let pp = patches.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let qp = q.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let kp = k.withUnsafeBufferPointer { $0.baseAddress! }
    let vp = v.withUnsafeBufferPointer { $0.baseAddress! }
    let op = out.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let sp = scores.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let t0 = nowNs()
    var acc: Float = 0.0
    for it in 0 ..< iters {
        qp[it & 255] += 0.001
        var pi = 0
        for gy in 0 ..< 4 {
            for gx in 0 ..< 4 {
                let dst = pp.advanced(by: pi * 48)
                var kk = 0
                for py in 0 ..< 4 {
                    for px in 0 ..< 4 {
                        let so = ((gy * 4 + py) * 16 + (gx * 4 + px)) * 3
                        dst[kk] = ip[so]; dst[kk + 1] = ip[so + 1]; dst[kk + 2] = ip[so + 2]; kk += 3
                    }
                }
                pi += 1
            }
        }
        for qi in 0 ..< seqLen {
            var mx: Float = -.infinity
            for ki in 0 ..< seqLen {
                let s = dotF32(qp.advanced(by: qi * hd), kp.advanced(by: ki * hd), hd) * invS
                sp[ki] = s
                if s > mx { mx = s }
            }
            var sum: Float = 0.0
            for ki in 0 ..< seqLen { let e = expf(sp[ki] - mx); sp[ki] = e; sum += e }
            let inv = 1.0 / sum
            for ki in 0 ..< seqLen { sp[ki] *= inv }
            let ao = op.advanced(by: qi * hd)
            for d in 0 ..< hd { ao[d] = 0.0 }
            for ki in 0 ..< seqLen {
                let w = sp[ki]
                let vs = vp.advanced(by: ki * hd)
                for d in 0 ..< hd { ao[d] = ao[d].addingProduct(w, vs[d]) }
            }
        }
        acc += pp[0] + op[0] + op[seqLen * hd - 1]
    }
    let dt = nowNs() &- t0
    print("vit_patch_bidir_attn \(dt) \(iters) \(Int64(acc * 100.0))")
}

let kIq4Nl: [Float] = [
    -127.0, -104.0, -83.0, -65.0, -49.0, -35.0, -22.0, -10.0,
       1.0,   13.0,  25.0,  38.0,  53.0,  69.0,  89.0, 113.0
]

func dotIq4Xs(_ src: UnsafePointer<UInt8>, _ x: UnsafePointer<Float>, _ lut: UnsafePointer<Float>, blocks: Int) -> Float {
    var acc: Float = 0.0
    for blk in 0 ..< blocks {
        let b = src.advanced(by: blk &* 136)
        let d = Float(Float16(bitPattern: UInt16(b[0]) | (UInt16(b[1]) << 8)))
        let hiSc = Int(UInt16(b[2]) | (UInt16(b[3]) << 8))
        for grp in 0 ..< 8 {
            let ps = b[4 &+ (grp >> 1)]
            let lo = Int((ps >> ((grp & 1) &* 4)) & 0x0F)
            let level = (lo | (((hiSc >> (grp &* 2)) & 3) << 4)) &- 32
            let scale = d * Float(level)
            let q = b.advanced(by: 8 &+ grp &* 16)
            let xp = x.advanced(by: blk &* 256 &+ grp &* 32)
            var s: Float = 0.0
            for j in 0 ..< 16 {
                let p = Int(q[j])
                s = s.addingProduct(lut[p & 0x0F], xp[j])
                s = s.addingProduct(lut[p >> 4], xp[16 &+ j])
            }
            acc = acc.addingProduct(scale, s)
        }
    }
    return acc
}

func benchIq4XsMatVec() {
    let rows = 256, bpr = 4, cols = bpr * 256, total = rows * bpr
    var w = ContiguousArray<UInt8>(repeating: 0, count: total * 136)
    var x = ContiguousArray<Float>(repeating: 0, count: cols)
    var out = ContiguousArray<Float>(repeating: 0, count: rows)
    for b in 0 ..< total {
        w[b * 136] = 0x00; w[b * 136 + 1] = 0x34; w[b * 136 + 2] = 0xAA; w[b * 136 + 3] = 0xAA
        for s in 0 ..< 4 { w[b * 136 + 4 + s] = UInt8((b + s * 3) & 0xFF) }
        for j in 0 ..< 128 { w[b * 136 + 8 + j] = UInt8((b * 19 + j * 7) & 0xFF) }
    }
    for i in 0 ..< cols { x[i] = Float((i % 13) - 6) * 0.125 }
    let iters = 200
    w.withUnsafeBufferPointer { wb in
        x.withUnsafeMutableBufferPointer { xb in
            out.withUnsafeMutableBufferPointer { ob in
                kIq4Nl.withUnsafeBufferPointer { lb in
                    let wp = wb.baseAddress!, xp = xb.baseAddress!, op = ob.baseAddress!, lp = lb.baseAddress!
                    for r in 0 ..< rows { op[r] = dotIq4Xs(wp.advanced(by: r * bpr * 136), xp, lp, blocks: bpr) }
                    let t0 = nowNs()
                    var acc: Float = 0.0
                    for it in 0 ..< iters {
                        xp[it & 255] += 0.0001
                        for r in 0 ..< rows { op[r] = dotIq4Xs(wp.advanced(by: r * bpr * 136), xp, lp, blocks: bpr) }
                        acc += op[0] + op[rows - 1]
                    }
                    let dt = nowNs() &- t0
                    print("iq4_xs_matvec \(dt) \(iters) \(Int64(acc * 10.0))")
                }
            }
        }
    }
}

func dotQ4ZeroExt(_ w: UnsafePointer<UInt8>, _ x: UnsafePointer<Float>, blocks: Int) -> Float {
    var acc: Float = 0.0
    for b in 0 ..< blocks {
        let blk = w.advanced(by: b &* 18)
        let scale = Float(Float16(bitPattern: UInt16(blk[0]) | (UInt16(blk[1]) << 8)))
        let xb = x.advanced(by: b &* 32)
        var s: Float = 0.0
        for j in 0 ..< 16 {
            let p = blk[2 &+ j]
            s = s.addingProduct(Float(Int(p & 0x0F) - 8), xb[j])
            s = s.addingProduct(Float(Int(p >> 4) - 8), xb[16 &+ j])
        }
        acc = acc.addingProduct(scale, s)
    }
    return acc
}

func matvecQ4Ext(_ w: UnsafePointer<UInt8>, _ x: UnsafePointer<Float>, rows: Int, cols: Int, _ out: UnsafeMutablePointer<Float>) {
    let bpr = cols / 32, rowB = bpr * 18
    for r in 0 ..< rows { out[r] = dotQ4ZeroExt(w.advanced(by: r &* rowB), x, blocks: bpr) }
}

func rmsNormExt(_ x: UnsafePointer<Float>, _ w: UnsafePointer<Float>, _ n: Int, _ out: UnsafeMutablePointer<Float>) {
    let inv: Float = 1.0 / sqrtf(dotF32(x, x, n) / Float(n) + 1e-5)
    for i in 0 ..< n { out[i] = x[i] * inv * w[i] }
}

func ropeNeoXExt(_ vec: UnsafeMutablePointer<Float>, _ nH: Int, _ hd: Int, _ pos: Int, _ invF: UnsafePointer<Float>) {
    if pos == 0 { return }
    let half = hd / 2
    for i in 0 ..< half {
        let ang = Float(pos) * invF[i], c = cosf(ang), s = sinf(ang)
        for h in 0 ..< nH {
            let v = vec.advanced(by: h &* hd)
            let x0 = v[i], x1 = v[half &+ i]
            v[i] = x0 * c - x1 * s
            v[half &+ i] = x0 * s + x1 * c
        }
    }
}

func benchQuantTransformerDecode() {
    let H = 64, L = 2, nH = 4, nKv = 2, hd = 16, M = 128, V = 64, maxSeq = 64
    let qDim = nH * hd, kvDim = nKv * hd
    var embed = ContiguousArray<Float>(repeating: 0, count: V * H)
    var norms = ContiguousArray<Float>(repeating: 1.0, count: (2 * L + 1) * H)
    for v in 0 ..< V { for d in 0 ..< H { embed[v * H + d] = Float(v + 1) * 0.02 + Float(d + 1) * 0.005 } }
    let qB = qDim * (H / 32) * 18, kvB = kvDim * (H / 32) * 18, oB = H * (qDim / 32) * 18
    let guB = M * (H / 32) * 18, dB = H * (M / 32) * 18
    let layerB = qB + kvB + kvB + oB + guB + guB + dB
    let totalB = L * layerB
    var qW = ContiguousArray<UInt8>(repeating: 0, count: totalB)
    for b in 0 ..< (totalB / 18) {
        qW[b * 18] = 0x00; qW[b * 18 + 1] = 0x24
        for j in 0 ..< 16 { qW[b * 18 + 2 + j] = UInt8((b * 13 + j * 7) & 0xFF) }
    }
    var kCache = ContiguousArray<Float>(repeating: 0, count: L * maxSeq * kvDim)
    var vCache = ContiguousArray<Float>(repeating: 0, count: L * maxSeq * kvDim)
    var invF = ContiguousArray<Float>(repeating: 0, count: hd / 2)
    for p in 0 ..< (hd / 2) { invF[p] = 1.0 / powf(10000.0, Float(2 * p) / Float(hd)) }
    var x = ContiguousArray<Float>(repeating: 0, count: H)
    var norm = ContiguousArray<Float>(repeating: 0, count: H)
    var q = ContiguousArray<Float>(repeating: 0, count: qDim)
    var k = ContiguousArray<Float>(repeating: 0, count: kvDim)
    var v = ContiguousArray<Float>(repeating: 0, count: kvDim)
    var attn = ContiguousArray<Float>(repeating: 0, count: qDim)
    var gate = ContiguousArray<Float>(repeating: 0, count: M)
    var up = ContiguousArray<Float>(repeating: 0, count: M)
    var logits = ContiguousArray<Float>(repeating: 0, count: V)
    let invSqrtD: Float = 1.0 / sqrtf(Float(hd))
    let seqs = 20, steps = 32

    let ep = embed.withUnsafeBufferPointer { $0.baseAddress! }
    let nmp = norms.withUnsafeBufferPointer { $0.baseAddress! }
    let qwp = qW.withUnsafeBufferPointer { $0.baseAddress! }
    let kcp = kCache.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let vcp = vCache.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let ifp = invF.withUnsafeBufferPointer { $0.baseAddress! }
    let xp = x.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let np = norm.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let qp = q.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let kp = k.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let vp = v.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let ap = attn.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let gp = gate.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let upp = up.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let lp = logits.withUnsafeMutableBufferPointer { $0.baseAddress! }

    let t0 = nowNs()
    var acc: Float = 0.0
    var tokSum: Int64 = 0
    for _ in 0 ..< seqs {
        var curTok = 1
        for pos in 0 ..< steps {
            memcpy(xp, ep.advanced(by: curTok * H), H * MemoryLayout<Float>.stride)
            for l in 0 ..< L {
                let lw = qwp.advanced(by: l * layerB)
                rmsNormExt(xp, nmp.advanced(by: l * 2 * H), H, np)
                matvecQ4Ext(lw, np, rows: qDim, cols: H, qp)
                matvecQ4Ext(lw.advanced(by: qB), np, rows: kvDim, cols: H, kp)
                matvecQ4Ext(lw.advanced(by: qB + kvB), np, rows: kvDim, cols: H, vp)
                ropeNeoXExt(qp, nH, hd, pos, ifp)
                ropeNeoXExt(kp, nKv, hd, pos, ifp)
                let ls = maxSeq * kvDim
                memcpy(kcp.advanced(by: l * ls + pos * kvDim), kp, kvDim * MemoryLayout<Float>.stride)
                memcpy(vcp.advanced(by: l * ls + pos * kvDim), vp, kvDim * MemoryLayout<Float>.stride)
                for qh in 0 ..< nH {
                    let kvh = qh / (nH / nKv)
                    let ao = ap.advanced(by: qh * hd)
                    let qs = qp.advanced(by: qh * hd)
                    for d in 0 ..< hd { ao[d] = 0.0 }
                    var m: Float = -.infinity, ll: Float = 0.0
                    for t in 0 ... pos {
                        let off = l * ls + t * kvDim + kvh * hd
                        let sc = dotF32(qs, kcp.advanced(by: off), hd) * invSqrtD
                        let vs = vcp.advanced(by: off)
                        if ll == 0.0 { m = sc; ll = 1.0; for d in 0 ..< hd { ao[d] = vs[d] } }
                        else if sc > m { let al = expf(m - sc); ll = ll * al + 1.0; m = sc; for d in 0 ..< hd { ao[d] = ao[d] * al + vs[d] } }
                        else { let be = expf(sc - m); ll += be; for d in 0 ..< hd { ao[d] = ao[d].addingProduct(be, vs[d]) } }
                    }
                    let invL = 1.0 / ll
                    for d in 0 ..< hd { ao[d] *= invL }
                }
                matvecQ4Ext(lw.advanced(by: qB + 2 * kvB), ap, rows: H, cols: qDim, np)
                for d in 0 ..< H { xp[d] += np[d] }
                rmsNormExt(xp, nmp.advanced(by: (l * 2 + 1) * H), H, np)
                let mw = lw.advanced(by: qB + 2 * kvB + oB)
                matvecQ4Ext(mw, np, rows: M, cols: H, gp)
                matvecQ4Ext(mw.advanced(by: guB), np, rows: M, cols: H, upp)
                for i in 0 ..< M { gp[i] = (gp[i] / (1.0 + expf(-gp[i]))) * upp[i] }
                matvecQ4Ext(mw.advanced(by: 2 * guB), gp, rows: H, cols: M, np)
                for d in 0 ..< H { xp[d] += np[d] }
            }
            rmsNormExt(xp, nmp.advanced(by: 2 * L * H), H, np)
            for r in 0 ..< V { lp[r] = dotF32(ep.advanced(by: r * H), np, H) }
            var best = 0
            for i in 1 ..< V { if lp[i] > lp[best] { best = i } }
            acc += lp[0]; curTok = best; tokSum &+= Int64(curTok)
        }
    }
    let dt = nowNs() &- t0
    print("quant_q4_transformer_tok \(dt) \(seqs * steps) \(tokSum + Int64(acc * 100.0))")
}

func benchLoraAdamWStep() {
    let dIn = 256, rank = 16, dOut = 256, nA = rank * dIn
    var x = ContiguousArray<Float>(repeating: 0, count: dIn)
    var A = ContiguousArray<Float>(repeating: 0, count: nA)
    var B = ContiguousArray<Float>(repeating: 0, count: dOut * rank)
    var dA = ContiguousArray<Float>(repeating: 0, count: nA)
    var dB = ContiguousArray<Float>(repeating: 0, count: dOut * rank)
    var mA = ContiguousArray<Float>(repeating: 0, count: nA)
    var vA = ContiguousArray<Float>(repeating: 0, count: nA)
    var h = ContiguousArray<Float>(repeating: 0, count: rank)
    var dH = ContiguousArray<Float>(repeating: 0, count: rank)
    var y = ContiguousArray<Float>(repeating: 0, count: dOut)
    var dY = ContiguousArray<Float>(repeating: 0, count: dOut)
    for i in 0 ..< dIn { x[i] = Float((i % 13) - 6) * 0.1 }
    for i in 0 ..< nA { A[i] = Float((i % 7) - 3) * 0.02 }
    for i in 0 ..< (dOut * rank) { B[i] = Float((i % 9) - 4) * 0.02 }
    let xp = x.withUnsafeBufferPointer { $0.baseAddress! }
    let ap = A.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let bp = B.withUnsafeBufferPointer { $0.baseAddress! }
    let dap = dA.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let dbp = dB.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let map = mA.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let vap = vA.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let hp = h.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let dhp = dH.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let yp = y.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let dyp = dY.withUnsafeMutableBufferPointer { $0.baseAddress! }

    func oneTrainStep(tgt: Int) -> Float {
        for i in 0 ..< dOut { yp[i] = 0.0 }
        for i in 0 ..< nA { dap[i] = 0.0; dbp[i] = 0.0 }
        for r in 0 ..< rank { hp[r] = dotF32(ap.advanced(by: r * dIn), xp, dIn) }
        for o in 0 ..< dOut { yp[o] = dotF32(bp.advanced(by: o * rank), hp, rank) }
        var mx = yp[0]; for i in 1 ..< dOut { if yp[i] > mx { mx = yp[i] } }
        var sm: Float = 0.0; for i in 0 ..< dOut { let e = expf(yp[i] - mx); dyp[i] = e; sm += e }
        let inv = 1.0 / sm; for i in 0 ..< dOut { dyp[i] *= inv }
        let loss = -logf(max(dyp[tgt], 1e-7))
        dyp[tgt] -= 1.0
        for r in 0 ..< rank { dhp[r] = 0.0 }
        for o in 0 ..< dOut {
            let dy = dyp[o]
            for r in 0 ..< rank { dbp[o * rank + r] += dy * hp[r]; dhp[r] += dy * bp[o * rank + r] }
        }
        for r in 0 ..< rank {
            let dh = dhp[r]
            for i in 0 ..< dIn { dap[r * dIn + i] += dh * xp[i] }
        }
        for i in 0 ..< nA {
            let g = dap[i]
            map[i] = 0.9 * map[i] + 0.1 * g
            vap[i] = 0.999 * vap[i] + 0.001 * g * g
            ap[i] = ap[i] * (1.0 - 1e-5) - 0.001 * ((map[i] * 10.0) / (sqrtf(vap[i] * 1000.0) + 1e-8))
        }
        return loss
    }
    _ = oneTrainStep(tgt: 7)
    let iters = 300
    let t0 = nowNs()
    var lossSum: Float = 0.0
    for it in 0 ..< iters { lossSum += oneTrainStep(tgt: it & 63) }
    let dt = nowNs() &- t0
    print("lora_r16_adamw_step \(dt) \(iters) \(Int64(lossSum * 10.0))")
}

func dotQ8Q8Ext(_ a: UnsafePointer<UInt8>, _ b: UnsafePointer<UInt8>, blocks: Int) -> Float {
    var acc: Float = 0.0
    for blk in 0 ..< blocks {
        let pa = a.advanced(by: blk &* 34), pb = b.advanced(by: blk &* 34)
        let da = Float(Float16(bitPattern: UInt16(pa[0]) | (UInt16(pa[1]) << 8)))
        let db = Float(Float16(bitPattern: UInt16(pb[0]) | (UInt16(pb[1]) << 8)))
        var s: Int32 = 0
        for j in 0 ..< 32 {
            s &+= Int32(Int8(bitPattern: pa[2 &+ j])) &* Int32(Int8(bitPattern: pb[2 &+ j]))
        }
        acc = acc.addingProduct(da * db, Float(s))
    }
    return acc
}

func benchQ8Q8SdotMatVec() {
    let rows = 256, bpr = 32, total = rows * bpr
    var w = ContiguousArray<UInt8>(repeating: 0, count: total * 34)
    var xQ8 = ContiguousArray<UInt8>(repeating: 0, count: bpr * 34)
    var out = ContiguousArray<Float>(repeating: 0, count: rows)
    for b in 0 ..< total {
        w[b * 34] = 0x00; w[b * 34 + 1] = 0x30
        for j in 0 ..< 32 { w[b * 34 + 2 + j] = UInt8((b * 31 + j * 11) & 0xFF) }
    }
    for b in 0 ..< bpr {
        xQ8[b * 34] = 0x00; xQ8[b * 34 + 1] = 0x34
        for j in 0 ..< 32 { xQ8[b * 34 + 2 + j] = UInt8(bitPattern: Int8(((b * 7 + j * 3) % 15) - 7)) }
    }
    let iters = 400
    w.withUnsafeBufferPointer { wb in
        xQ8.withUnsafeMutableBufferPointer { xb in
            out.withUnsafeMutableBufferPointer { ob in
                let wp = wb.baseAddress!, xp = xb.baseAddress!, op = ob.baseAddress!
                for r in 0 ..< rows { op[r] = dotQ8Q8Ext(wp.advanced(by: r * bpr * 34), xp, blocks: bpr) }
                let t0 = nowNs()
                var acc: Float = 0.0
                for it in 0 ..< iters {
                    xp[2 + (it & 31)] = UInt8(bitPattern: Int8((it & 15) - 7))
                    for r in 0 ..< rows { op[r] = dotQ8Q8Ext(wp.advanced(by: r * bpr * 34), xp, blocks: bpr) }
                    acc += op[0] + op[rows - 1]
                }
                let dt = nowNs() &- t0
                print("q8_q8_sdot_matvec \(dt) \(iters) \(Int64(acc * 10.0))")
            }
        }
    }
}

benchFlashAttnOnline()
benchTurboQuantRabitq()
benchSpeculativeVerify()
benchJsonGrammarMask()
benchEmbedTopK()
benchSparse24Gemv()
benchVitPatchAttn()
benchIq4XsMatVec()
benchQuantTransformerDecode()
benchLoraAdamWStep()
benchQ8Q8SdotMatVec()
