// Bespoke Swift 6.4 benchmark (swiftc -O -whole-module-optimization), Basalt pendant.
// Uses Basalt's exact byte-offset Float16 dequantization, RMSNorm, NeoX RoPE, SwiGLU & GQA Transformer idioms.
import Darwin
import Foundation

@inline(__always)
func nowNs() -> UInt64 {
    var ts = timespec()
    clock_gettime(CLOCK_MONOTONIC, &ts)
    return UInt64(ts.tv_sec) &* 1_000_000_000 &+ UInt64(ts.tv_nsec)
}

@inline(__always)
func f16ToF32(_ lo: UInt8, _ hi: UInt8) -> Float {
    let bits = UInt16(lo) | (UInt16(hi) << 8)
    return Float(Float16(bitPattern: bits))
}

@inline(__always)
func dotF32(_ a: UnsafePointer<Float>, _ b: UnsafePointer<Float>, _ n: Int) -> Float {
    var acc: Float = 0.0
    for i in 0 ..< n {
        acc = acc.addingProduct(a[i], b[i])
    }
    return acc
}

func dotQ4_0(_ w: UnsafePointer<UInt8>, _ x: UnsafePointer<Float>, blocks: Int) -> Float {
    var acc: Float = 0.0
    for b in 0 ..< blocks {
        let blk = w.advanced(by: b &* 18)
        let scale = f16ToF32(blk[0], blk[1])
        let xb = x.advanced(by: b &* 32)
        var s: Float = 0.0
        for j in 0 ..< 16 {
            let p = blk[2 &+ j]
            let lo = Float(Int(p & 0x0F) - 8)
            let hi = Float(Int((p >> 4) & 0x0F) - 8)
            s = s.addingProduct(lo, xb[j])
            s = s.addingProduct(hi, xb[16 &+ j])
        }
        acc = acc.addingProduct(scale, s)
    }
    return acc
}

func dotQ8_0(_ w: UnsafePointer<UInt8>, _ x: UnsafePointer<Float>, blocks: Int) -> Float {
    var acc: Float = 0.0
    for b in 0 ..< blocks {
        let blk = w.advanced(by: b &* 34)
        let scale = f16ToF32(blk[0], blk[1])
        let xb = x.advanced(by: b &* 32)
        var s: Float = 0.0
        for j in 0 ..< 32 {
            let q = Int8(bitPattern: blk[2 &+ j])
            s = s.addingProduct(Float(q), xb[j])
        }
        acc = acc.addingProduct(scale, s)
    }
    return acc
}

func rmsNorm(_ x: UnsafePointer<Float>, _ w: UnsafePointer<Float>, _ n: Int, _ eps: Float, _ out: UnsafeMutablePointer<Float>) {
    let ss = dotF32(x, x, n)
    let inv: Float = 1.0 / sqrtf(ss / Float(n) + eps)
    for i in 0 ..< n {
        out[i] = x[i] * inv * w[i]
    }
}

func ropeNeoX(_ vec: UnsafeMutablePointer<Float>, heads: Int, hd: Int, pos: Int, invFreq: UnsafePointer<Float>) {
    if pos == 0 { return }
    let half = hd / 2
    let pf = Float(pos)
    for i in 0 ..< half {
        let ang = pf * invFreq[i]
        let c = cosf(ang)
        let s = sinf(ang)
        for h in 0 ..< heads {
            let v = vec.advanced(by: h &* hd)
            let x0 = v[i]
            let x1 = v[half &+ i]
            v[i] = x0 * c - x1 * s
            v[half &+ i] = x0 * s + x1 * c
        }
    }
}

func swiglu(_ g: UnsafePointer<Float>, _ u: UnsafePointer<Float>, _ n: Int, _ out: UnsafeMutablePointer<Float>) {
    for i in 0 ..< n {
        let x = g[i]
        out[i] = (x / (1.0 + expf(-x))) * u[i]
    }
}

func matvecF32(_ w: UnsafePointer<Float>, _ x: UnsafePointer<Float>, rows: Int, cols: Int, _ out: UnsafeMutablePointer<Float>) {
    for r in 0 ..< rows {
        out[r] = dotF32(w.advanced(by: r &* cols), x, cols)
    }
}

func softmaxInPlace(_ v: UnsafeMutablePointer<Float>, _ n: Int) {
    var mx = v[0]
    for i in 1 ..< n {
        if v[i] > mx { mx = v[i] }
    }
    var sum: Float = 0.0
    for i in 0 ..< n {
        let e = expf(v[i] - mx)
        v[i] = e
        sum += e
    }
    let inv = 1.0 / sum
    for i in 0 ..< n {
        v[i] *= inv
    }
}

func benchQ4Dot() {
    let blocks = 2048
    let elems = blocks * 32
    var w = ContiguousArray<UInt8>(repeating: 0, count: blocks * 18)
    var x = ContiguousArray<Float>(repeating: 0, count: elems)
    for b in 0 ..< blocks {
        w[b * 18] = 0x00
        w[b * 18 + 1] = (b & 1) == 0 ? 0x34 : 0x38
        for j in 0 ..< 16 {
            w[b * 18 + 2 + j] = UInt8((b * 13 + j * 7) & 0xFF)
        }
    }
    for i in 0 ..< elems {
        x[i] = Float((i % 17) - 8) * 0.125
    }
    let iters = 1000
    w.withUnsafeBufferPointer { wb in
        x.withUnsafeMutableBufferPointer { xb in
            let _ = dotQ4_0(wb.baseAddress!, xb.baseAddress!, blocks: blocks)
            let t0 = nowNs()
            var acc: Float = 0.0
            for it in 0 ..< iters {
                xb[it & 1023] += 0.0001
                acc += dotQ4_0(wb.baseAddress!, xb.baseAddress!, blocks: blocks)
            }
            let dt = nowNs() &- t0
            print("q4_0_dot \(dt) \(iters) \(Int64(acc * 10.0))")
        }
    }
}

func benchQ8MatVec() {
    let rows = 256, bpr = 32, cols = bpr * 32, totalBlocks = rows * bpr
    var w = ContiguousArray<UInt8>(repeating: 0, count: totalBlocks * 34)
    var x = ContiguousArray<Float>(repeating: 0, count: cols)
    var out = ContiguousArray<Float>(repeating: 0, count: rows)
    for b in 0 ..< totalBlocks {
        w[b * 34] = 0x00
        w[b * 34 + 1] = 0x30
        for j in 0 ..< 32 {
            w[b * 34 + 2 + j] = UInt8((b * 31 + j * 11) & 0xFF)
        }
    }
    for i in 0 ..< cols {
        x[i] = Float((i % 13) - 6) * 0.125
    }
    let iters = 200
    w.withUnsafeBufferPointer { wb in
        x.withUnsafeBufferPointer { xb in
            out.withUnsafeMutableBufferPointer { ob in
                let wp = wb.baseAddress!, xp = xb.baseAddress!, op = ob.baseAddress!
                for r in 0 ..< rows { op[r] = dotQ8_0(wp.advanced(by: r * bpr * 34), xp, blocks: bpr) }
                let t0 = nowNs()
                var acc: Float = 0.0
                for _ in 0 ..< iters {
                    for r in 0 ..< rows {
                        op[r] = dotQ8_0(wp.advanced(by: r * bpr * 34), xp, blocks: bpr)
                    }
                    acc += op[0] + op[rows - 1]
                }
                let dt = nowNs() &- t0
                print("q8_0_matvec \(dt) \(iters) \(Int64(acc * 10.0))")
            }
        }
    }
}

func benchSmolLM2Block() {
    let hidden = 576, inter = 1536
    var x = ContiguousArray<Float>(repeating: 0, count: hidden)
    var w = ContiguousArray<Float>(repeating: 1.0, count: hidden)
    var normOut = ContiguousArray<Float>(repeating: 0, count: hidden)
    var gate = ContiguousArray<Float>(repeating: 0, count: inter)
    var up = ContiguousArray<Float>(repeating: 0, count: inter)
    var act = ContiguousArray<Float>(repeating: 0, count: inter)
    var invFreq = ContiguousArray<Float>(repeating: 0, count: 32)
    for i in 0 ..< hidden { x[i] = Float((i % 19) - 9) * 0.1 }
    for i in 0 ..< inter {
        gate[i] = Float((i % 11) - 5) * 0.2
        up[i] = Float((i % 7) - 3) * 0.25
    }
    for p in 0 ..< 32 { invFreq[p] = 1.0 / powf(10000.0, Float(2 * p) / 64.0) }
    let iters = 2000
    x.withUnsafeBufferPointer { xb in
        w.withUnsafeBufferPointer { wb in
            normOut.withUnsafeMutableBufferPointer { nb in
                gate.withUnsafeBufferPointer { gb in
                    up.withUnsafeBufferPointer { ub in
                        act.withUnsafeMutableBufferPointer { ab in
                            invFreq.withUnsafeBufferPointer { ib in
                                rmsNorm(xb.baseAddress!, wb.baseAddress!, hidden, 1e-5, nb.baseAddress!)
                                ropeNeoX(nb.baseAddress!, heads: 9, hd: 64, pos: 1, invFreq: ib.baseAddress!)
                                swiglu(gb.baseAddress!, ub.baseAddress!, inter, ab.baseAddress!)
                                let t0 = nowNs()
                                var acc: Float = 0.0
                                for it in 0 ..< iters {
                                    rmsNorm(xb.baseAddress!, wb.baseAddress!, hidden, 1e-5, nb.baseAddress!)
                                    ropeNeoX(nb.baseAddress!, heads: 9, hd: 64, pos: it & 31, invFreq: ib.baseAddress!)
                                    swiglu(gb.baseAddress!, ub.baseAddress!, inter, ab.baseAddress!)
                                    acc += nb[0] + ab[0] + ab[inter - 1]
                                }
                                let dt = nowNs() &- t0
                                print("smollm2_norm_rope_swiglu \(dt) \(iters) \(Int64(acc * 100.0))")
                            }
                        }
                    }
                }
            }
        }
    }
}

func benchHfTransformerDecode() {
    let H = 64, L = 2, nH = 4, nKv = 2, hd = 16, M = 128, V = 64, maxSeq = 64
    let qDim = nH * hd, kvDim = nKv * hd
    let embSz = V * H
    let layerSz = H + qDim * H + kvDim * H + kvDim * H + H * qDim + H + M * H + M * H + H * M
    let totalW = embSz + L * layerSz + H
    var weights = ContiguousArray<Float>(repeating: 0, count: totalW)
    for v in 0 ..< V {
        for d in 0 ..< H { weights[v * H + d] = Float(v + 1) * 0.02 + Float(d + 1) * 0.005 }
    }
    for l in 0 ..< L {
        let b = embSz + l * layerSz
        let oQ = b + H, oK = oQ + qDim * H, oV = oK + kvDim * H, oO = oV + kvDim * H
        let oPN = oO + H * qDim, oGate = oPN + H, oUp = oGate + M * H, oDown = oUp + M * H
        for d in 0 ..< H { weights[b + d] = 1.0; weights[oPN + d] = 1.0 }
        for i in 0 ..< qDim * H { let v = Float((i % 9) - 4) * 0.02; weights[oQ + i] = v; weights[oO + i] = v }
        for i in 0 ..< kvDim * H { let v = Float((i % 9) - 4) * 0.02; weights[oK + i] = v; weights[oV + i] = v }
        for i in 0 ..< M * H { let v = Float((i % 7) - 3) * 0.015; weights[oGate + i] = v; weights[oUp + i] = v; weights[oDown + i] = v }
    }
    let fnOff = embSz + L * layerSz
    for d in 0 ..< H { weights[fnOff + d] = 1.0 }

    var kCache = ContiguousArray<Float>(repeating: 0, count: L * maxSeq * kvDim)
    var vCache = ContiguousArray<Float>(repeating: 0, count: L * maxSeq * kvDim)
    var invFreq = ContiguousArray<Float>(repeating: 0, count: hd / 2)
    for p in 0 ..< hd / 2 { invFreq[p] = 1.0 / powf(10000.0, Float(2 * p) / Float(hd)) }
    var x = ContiguousArray<Float>(repeating: 0, count: H)
    var norm = ContiguousArray<Float>(repeating: 0, count: H)
    var q = ContiguousArray<Float>(repeating: 0, count: qDim)
    var k = ContiguousArray<Float>(repeating: 0, count: kvDim)
    var v = ContiguousArray<Float>(repeating: 0, count: kvDim)
    var attn = ContiguousArray<Float>(repeating: 0, count: qDim)
    var gate = ContiguousArray<Float>(repeating: 0, count: M)
    var up = ContiguousArray<Float>(repeating: 0, count: M)
    var scores = ContiguousArray<Float>(repeating: 0, count: maxSeq)
    var logits = ContiguousArray<Float>(repeating: 0, count: V)
    let invSqrtD: Float = 1.0 / sqrtf(Float(hd))
    let seqs = 20, steps = 32

    weights.withUnsafeBufferPointer { wb in
        kCache.withUnsafeMutableBufferPointer { kb in
            vCache.withUnsafeMutableBufferPointer { vb in
                invFreq.withUnsafeBufferPointer { ib in
                    let wp = wb.baseAddress!, kcp = kb.baseAddress!, vcp = vb.baseAddress!, ifp = ib.baseAddress!
                    let xp = x.withUnsafeMutableBufferPointer { $0.baseAddress! }
                    let np = norm.withUnsafeMutableBufferPointer { $0.baseAddress! }
                    let qp = q.withUnsafeMutableBufferPointer { $0.baseAddress! }
                    let kp = k.withUnsafeMutableBufferPointer { $0.baseAddress! }
                    let vp = v.withUnsafeMutableBufferPointer { $0.baseAddress! }
                    let ap = attn.withUnsafeMutableBufferPointer { $0.baseAddress! }
                    let gp = gate.withUnsafeMutableBufferPointer { $0.baseAddress! }
                    let upP = up.withUnsafeMutableBufferPointer { $0.baseAddress! }
                    let sp = scores.withUnsafeMutableBufferPointer { $0.baseAddress! }
                    let lp = logits.withUnsafeMutableBufferPointer { $0.baseAddress! }

                    let t0 = nowNs()
                    var acc: Float = 0.0
                    var tokSum: Int64 = 0
                    for _ in 0 ..< seqs {
                        var curTok = 1
                        for pos in 0 ..< steps {
                            memcpy(xp, wp.advanced(by: curTok * H), H * MemoryLayout<Float>.stride)
                            for l in 0 ..< L {
                                let b = embSz + l * layerSz
                                let oQ = b + H, oK = oQ + qDim * H, oV = oK + kvDim * H, oO = oV + kvDim * H
                                let oPN = oO + H * qDim, oGate = oPN + H, oUp = oGate + M * H, oDown = oUp + M * H
                                rmsNorm(xp, wp.advanced(by: b), H, 1e-5, np)
                                matvecF32(wp.advanced(by: oQ), np, rows: qDim, cols: H, qp)
                                matvecF32(wp.advanced(by: oK), np, rows: kvDim, cols: H, kp)
                                matvecF32(wp.advanced(by: oV), np, rows: kvDim, cols: H, vp)
                                ropeNeoX(qp, heads: nH, hd: hd, pos: pos, invFreq: ifp)
                                ropeNeoX(kp, heads: nKv, hd: hd, pos: pos, invFreq: ifp)
                                let lStride = maxSeq * kvDim
                                memcpy(kcp.advanced(by: l * lStride + pos * kvDim), kp, kvDim * MemoryLayout<Float>.stride)
                                memcpy(vcp.advanced(by: l * lStride + pos * kvDim), vp, kvDim * MemoryLayout<Float>.stride)
                                for qh in 0 ..< nH {
                                    let kvh = qh / (nH / nKv)
                                    let qs = qp.advanced(by: qh * hd)
                                    for t in 0 ... pos {
                                        sp[t] = dotF32(qs, kcp.advanced(by: l * lStride + t * kvDim + kvh * hd), hd) * invSqrtD
                                    }
                                    softmaxInPlace(sp, pos + 1)
                                    let ao = ap.advanced(by: qh * hd)
                                    for d in 0 ..< hd { ao[d] = 0.0 }
                                    for t in 0 ... pos {
                                        let wv = sp[t]
                                        let vs = vcp.advanced(by: l * lStride + t * kvDim + kvh * hd)
                                        for d in 0 ..< hd { ao[d] += wv * vs[d] }
                                    }
                                }
                                matvecF32(wp.advanced(by: oO), ap, rows: H, cols: qDim, np)
                                for d in 0 ..< H { xp[d] += np[d] }
                                rmsNorm(xp, wp.advanced(by: oPN), H, 1e-5, np)
                                matvecF32(wp.advanced(by: oGate), np, rows: M, cols: H, gp)
                                matvecF32(wp.advanced(by: oUp), np, rows: M, cols: H, upP)
                                swiglu(gp, upP, M, gp)
                                matvecF32(wp.advanced(by: oDown), gp, rows: H, cols: M, np)
                                for d in 0 ..< H { xp[d] += np[d] }
                            }
                            rmsNorm(xp, wp.advanced(by: fnOff), H, 1e-5, np)
                            matvecF32(wp, np, rows: V, cols: H, lp)
                            var best = 0
                            for i in 1 ..< V { if lp[i] > lp[best] { best = i } }
                            acc += lp[0]
                            curTok = best
                            tokSum &+= Int64(curTok)
                        }
                    }
                    let dt = nowNs() &- t0
                    print("hf_transformer_decode \(dt) \(seqs * steps) \(tokSum + Int64(acc * 100.0))")
                }
            }
        }
    }
}

@inline(__always)
func scaleMinK4(_ s: UnsafePointer<UInt8>, _ idx: Int) -> (Int, Int) {
    if idx < 4 { return (Int(s[idx] & 63), Int(s[idx &+ 4] & 63)) }
    let lo = Int(s[idx &+ 4])
    let sc = (lo & 0x0F) | (Int((s[idx &- 4] >> 6) & 3) << 4)
    let mn = (lo >> 4) | (Int((s[idx] >> 6) & 3) << 4)
    return (sc, mn)
}

func dotQ4K(_ src: UnsafePointer<UInt8>, _ x: UnsafePointer<Float>, blocks: Int) -> Float {
    var acc: Float = 0.0
    for blk in 0 ..< blocks {
        let b = src.advanced(by: blk &* 144)
        let d = f16ToF32(b[0], b[1])
        let dmin = f16ToF32(b[2], b[3])
        let sb = b.advanced(by: 4)
        let qb = b.advanced(by: 16)
        for pair in 0 ..< 4 {
            let (sc0, mn0) = scaleMinK4(sb, pair &* 2)
            let (sc1, mn1) = scaleMinK4(sb, pair &* 2 &+ 1)
            let d1 = d * Float(sc0), m1 = dmin * Float(mn0)
            let d2 = d * Float(sc1), m2 = dmin * Float(mn1)
            let q = qb.advanced(by: pair &* 32)
            let xp = x.advanced(by: blk &* 256 &+ pair &* 64)
            var s1: Float = 0.0, s2: Float = 0.0, sx1: Float = 0.0, sx2: Float = 0.0
            for j in 0 ..< 32 {
                let p = q[j]
                s1 = s1.addingProduct(Float(p & 0x0F), xp[j])
                s2 = s2.addingProduct(Float(p >> 4), xp[32 &+ j])
                sx1 += xp[j]
                sx2 += xp[32 &+ j]
            }
            acc = acc.addingProduct(d1, s1) - m1 * sx1
            acc = acc.addingProduct(d2, s2) - m2 * sx2
        }
    }
    return acc
}

func dotMlx4G64(_ p: UnsafePointer<UInt8>, _ sc: UnsafePointer<UInt8>, _ bi: UnsafePointer<UInt8>, _ x: UnsafePointer<Float>, groups: Int) -> Float {
    var acc: Float = 0.0
    for g in 0 ..< groups {
        let scale = f16ToF32(sc[g &* 2], sc[g &* 2 &+ 1])
        let bias = f16ToF32(bi[g &* 2], bi[g &* 2 &+ 1])
        let pg = p.advanced(by: g &* 32)
        let xg = x.advanced(by: g &* 64)
        var s: Float = 0.0, sx: Float = 0.0
        for j in 0 ..< 32 {
            let b = pg[j]
            s = s.addingProduct(Float(b & 0x0F), xg[j &* 2])
            s = s.addingProduct(Float(b >> 4), xg[j &* 2 &+ 1])
            sx += xg[j &* 2] + xg[j &* 2 &+ 1]
        }
        acc = acc.addingProduct(scale, s) + bias * sx
    }
    return acc
}

func dotKivi4(_ kv: UnsafePointer<UInt8>, _ q: UnsafePointer<Float>, blocks: Int) -> Float {
    var acc: Float = 0.0
    for blk in 0 ..< blocks {
        let b = kv.advanced(by: blk &* 20)
        let scale = f16ToF32(b[0], b[1])
        let offset = f16ToF32(b[2], b[3])
        let qb = q.advanced(by: blk &* 32)
        var s: Float = 0.0, sq: Float = 0.0
        for j in 0 ..< 16 {
            let p = b[4 &+ j]
            s = s.addingProduct(Float(p & 0x0F), qb[j &* 2])
            s = s.addingProduct(Float(p >> 4), qb[j &* 2 &+ 1])
            sq += qb[j &* 2] + qb[j &* 2 &+ 1]
        }
        acc = acc.addingProduct(scale, s) + offset * sq
    }
    return acc
}

func benchQ4KMatVec() {
    let rows = 256, bpr = 4, cols = bpr * 256, total = rows * bpr
    var w = ContiguousArray<UInt8>(repeating: 0, count: total * 144)
    var x = ContiguousArray<Float>(repeating: 0, count: cols)
    var out = ContiguousArray<Float>(repeating: 0, count: rows)
    for b in 0 ..< total {
        w[b * 144] = 0x00; w[b * 144 + 1] = 0x34; w[b * 144 + 2] = 0x00; w[b * 144 + 3] = 0x30
        for s in 0 ..< 12 { w[b * 144 + 4 + s] = UInt8((b + s * 5) & 0x3F) }
        for j in 0 ..< 128 { w[b * 144 + 16 + j] = UInt8((b * 17 + j * 9) & 0xFF) }
    }
    for i in 0 ..< cols { x[i] = Float((i % 13) - 6) * 0.125 }
    let iters = 200
    w.withUnsafeBufferPointer { wb in
        x.withUnsafeMutableBufferPointer { xb in
            out.withUnsafeMutableBufferPointer { ob in
                let wp = wb.baseAddress!, xp = xb.baseAddress!, op = ob.baseAddress!
                for r in 0 ..< rows { op[r] = dotQ4K(wp.advanced(by: r * bpr * 144), xp, blocks: bpr) }
                let t0 = nowNs()
                var acc: Float = 0.0
                for it in 0 ..< iters {
                    xp[it & 255] += 0.0001
                    for r in 0 ..< rows { op[r] = dotQ4K(wp.advanced(by: r * bpr * 144), xp, blocks: bpr) }
                    acc += op[0] + op[rows - 1]
                }
                let dt = nowNs() &- t0
                print("q4_k_matvec \(dt) \(iters) \(Int64(acc * 10.0))")
            }
        }
    }
}

func benchMlx4MatVec() {
    let rows = 256, gpr = 16, cols = gpr * 64, total = rows * gpr
    var p = ContiguousArray<UInt8>(repeating: 0, count: total * 32)
    var sc = ContiguousArray<UInt8>(repeating: 0, count: total * 2)
    var bi = ContiguousArray<UInt8>(repeating: 0, count: total * 2)
    var x = ContiguousArray<Float>(repeating: 0, count: cols)
    var out = ContiguousArray<Float>(repeating: 0, count: rows)
    for g in 0 ..< total {
        sc[g * 2] = 0x00; sc[g * 2 + 1] = 0x34; bi[g * 2] = 0x00; bi[g * 2 + 1] = 0xB8
        for j in 0 ..< 32 { p[g * 32 + j] = UInt8((g * 19 + j * 7) & 0xFF) }
    }
    for i in 0 ..< cols { x[i] = Float((i % 11) - 5) * 0.125 }
    let iters = 200
    p.withUnsafeBufferPointer { pb in
        sc.withUnsafeBufferPointer { scb in
            bi.withUnsafeBufferPointer { bib in
                x.withUnsafeMutableBufferPointer { xb in
                    out.withUnsafeMutableBufferPointer { ob in
                        let pp = pb.baseAddress!, scp = scb.baseAddress!, bip = bib.baseAddress!, xp = xb.baseAddress!, op = ob.baseAddress!
                        for r in 0 ..< rows { op[r] = dotMlx4G64(pp.advanced(by: r * gpr * 32), scp.advanced(by: r * gpr * 2), bip.advanced(by: r * gpr * 2), xp, groups: gpr) }
                        let t0 = nowNs()
                        var acc: Float = 0.0
                        for it in 0 ..< iters {
                            xp[it & 255] += 0.0001
                            for r in 0 ..< rows { op[r] = dotMlx4G64(pp.advanced(by: r * gpr * 32), scp.advanced(by: r * gpr * 2), bip.advanced(by: r * gpr * 2), xp, groups: gpr) }
                            acc += op[0] + op[rows - 1]
                        }
                        let dt = nowNs() &- t0
                        print("mlx4_g64_matvec \(dt) \(iters) \(Int64(acc * 10.0))")
                    }
                }
            }
        }
    }
}

func benchKivi4Dot() {
    let blocks = 256, elems = blocks * 32
    var src = ContiguousArray<Float>(repeating: 0, count: elems)
    var q = ContiguousArray<Float>(repeating: 0, count: elems)
    var kv = ContiguousArray<UInt8>(repeating: 0, count: blocks * 20)
    for i in 0 ..< elems {
        src[i] = 40.0 + (Float(i % 16) - 7.5) * 0.1
        q[i] = Float((i % 7) - 3) * 0.25
    }
    for blk in 0 ..< blocks {
        var sum: Float = 0.0
        for i in 0 ..< 32 { sum += src[blk * 32 + i] }
        let mu = sum * 0.03125
        var lo = src[blk * 32] - mu, hi = lo
        for i in 1 ..< 32 {
            let c = src[blk * 32 + i] - mu
            if c < lo { lo = c }
            if c > hi { hi = c }
        }
        let off16 = Float16(mu + lo), sc16 = Float16((hi - lo) / 15.0)
        let scb = sc16.bitPattern, ofb = off16.bitPattern
        kv[blk * 20] = UInt8(scb & 0xFF); kv[blk * 20 + 1] = UInt8(scb >> 8)
        kv[blk * 20 + 2] = UInt8(ofb & 0xFF); kv[blk * 20 + 3] = UInt8(ofb >> 8)
        let offF = Float(off16), invSc = Float(sc16) > 0.0 ? (1.0 / Float(sc16)) : 0.0
        for j in 0 ..< 16 {
            let q0 = max(0, min(15, Int(((src[blk * 32 + j * 2] - offF) * invSc).rounded())))
            let q1 = max(0, min(15, Int(((src[blk * 32 + j * 2 + 1] - offF) * invSc).rounded())))
            kv[blk * 20 + 4 + j] = UInt8(q0 | (q1 << 4))
        }
    }
    let iters = 500
    kv.withUnsafeBufferPointer { kvb in
        q.withUnsafeMutableBufferPointer { qb in
            let _ = dotKivi4(kvb.baseAddress!, qb.baseAddress!, blocks: blocks)
            let t0 = nowNs()
            var acc: Float = 0.0
            for it in 0 ..< iters {
                qb[it & 255] += 0.0001
                acc += dotKivi4(kvb.baseAddress!, qb.baseAddress!, blocks: blocks)
            }
            let dt = nowNs() &- t0
            print("kivi4_kv_dot \(dt) \(iters) \(Int64(acc * 10.0))")
        }
    }
}

func benchDryPenalty() {
    let vocab = 4096, histLen = 512
    var logits = ContiguousArray<Float>(repeating: 2.0, count: vocab)
    var hist = ContiguousArray<UInt32>(repeating: 0, count: histLen)
    var zBuf = ContiguousArray<UInt32>(repeating: 0, count: histLen)
    for i in 0 ..< histLen { hist[i] = UInt32((i % 24) + 20) }
    let iters = 2000
    logits.withUnsafeMutableBufferPointer { lb in
        hist.withUnsafeBufferPointer { hb in
            zBuf.withUnsafeMutableBufferPointer { zb in
                let lp = lb.baseAddress!, hp = hb.baseAddress!, zp = zb.baseAddress!
                let t0 = nowNs()
                var acc: Float = 0.0
                for it in 0 ..< iters {
                    lp[20] = 2.0 + Float(it & 3) * 0.01
                    let last = histLen - 1
                    var left = 0, right = 0
                    zp[0] = 0
                    for k in 1 ..< histLen {
                        var z = 0
                        if k <= right {
                            let m = Int(zp[k &- left]), rem = right &- k &+ 1
                            z = m < rem ? m : rem
                        }
                        while k &+ z < histLen && hp[last &- z] == hp[last &- k &- z] { z &+= 1 }
                        zp[k] = UInt32(z)
                        if k &+ z > right &+ 1 { left = k; right = k &+ z &- 1 }
                    }
                    for k in 1 ..< histLen {
                        if zp[k] >= 2 {
                            let tid = Int(hp[histLen &- k])
                            if tid < vocab && tid != 10 && tid != 13 {
                                lp[tid] -= 0.8 * powf(1.75, Float(zp[k] &- 2))
                            }
                        }
                    }
                    acc += lp[20] + lp[24]
                }
                let dt = nowNs() &- t0
                print("dry_z_penalty \(dt) \(iters) \(Int64(acc * 10.0))")
            }
        }
    }
}

func benchMoeRouter() {
    let experts = 128, topK = 8
    var logits = ContiguousArray<Float>(repeating: 0, count: experts)
    var exps = ContiguousArray<Float>(repeating: 0, count: experts)
    var outE = ContiguousArray<UInt32>(repeating: 0, count: topK)
    var outW = ContiguousArray<Float>(repeating: 0, count: topK)
    for i in 0 ..< experts { logits[i] = (Float((i * 17) % 31) - 15.0) * 0.25 }
    let iters = 4000
    logits.withUnsafeMutableBufferPointer { lb in
        exps.withUnsafeMutableBufferPointer { eb in
            outE.withUnsafeMutableBufferPointer { oeb in
                outW.withUnsafeMutableBufferPointer { owb in
                    let lp = lb.baseAddress!, ep = eb.baseAddress!, oep = oeb.baseAddress!, owp = owb.baseAddress!
                    let t0 = nowNs()
                    var acc: Float = 0.0
                    var idSum: Int64 = 0
                    for it in 0 ..< iters {
                        lp[it & 127] += 0.001
                        var mx = lp[0]
                        for i in 1 ..< experts { if lp[i] > mx { mx = lp[i] } }
                        var tot: Float = 0.0
                        for i in 0 ..< experts { let v = expf(lp[i] - mx); ep[i] = v; tot += v }
                        let inv = 1.0 / tot
                        var filled = 0
                        for i in 0 ..< experts {
                            let p = ep[i] * inv
                            if filled == topK && p <= owp[topK - 1] { continue }
                            var pos = filled
                            while pos > 0 && owp[pos - 1] < p {
                                if pos < topK { oep[pos] = oep[pos - 1]; owp[pos] = owp[pos - 1] }
                                pos -= 1
                            }
                            if pos < topK { oep[pos] = UInt32(i); owp[pos] = p }
                            if filled < topK { filled += 1 }
                        }
                        var ts: Float = 0.0
                        for k in 0 ..< topK { ts += owp[k] }
                        for k in 0 ..< topK { owp[k] /= ts }
                        acc += owp[0] + owp[7]
                        idSum &+= Int64(oep[0])
                    }
                    let dt = nowNs() &- t0
                    print("moe_route_128_top8 \(dt) \(iters) \(idSum + Int64(acc * 100.0))")
                }
            }
        }
    }
}

func benchGatedDeltaNet() {
    let khC = 4, kd = 32, vhC = 8, vd = 32, cw = 4
    let kw = khC * kd, vw = vhC * vd, ch = 2 * kw + vw
    var proj = ContiguousArray<Float>(repeating: 0, count: ch)
    var taps = ContiguousArray<Float>(repeating: 0.25, count: cw * ch)
    var hist = ContiguousArray<Float>(repeating: 0, count: (cw - 1) * ch)
    var mixed = ContiguousArray<Float>(repeating: 0, count: ch)
    var state = ContiguousArray<Float>(repeating: 0, count: vhC * vd * kd)
    var rawOut = ContiguousArray<Float>(repeating: 0, count: vw)
    var gate = ContiguousArray<Float>(repeating: 0.75, count: vw)
    var gain = ContiguousArray<Float>(repeating: 1.0, count: vd)
    var out = ContiguousArray<Float>(repeating: 0, count: vw)
    var beta = ContiguousArray<Float>(repeating: 0.4, count: vhC)
    var alpha = ContiguousArray<Float>(repeating: -0.3, count: vhC)
    var bias = ContiguousArray<Float>(repeating: 0.1, count: vhC)
    var decay = ContiguousArray<Float>(repeating: -0.5, count: vhC)
    for i in 0 ..< ch { proj[i] = Float((i % 11) - 5) * 0.15 }
    let qScale: Float = 1.0 / sqrtf(Float(kd))
    let iters = 500

    let pp = proj.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let tp = taps.withUnsafeBufferPointer { $0.baseAddress! }
    let hp = hist.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let mp = mixed.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let sp = state.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let rp = rawOut.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let gp = gate.withUnsafeBufferPointer { $0.baseAddress! }
    let gnp = gain.withUnsafeBufferPointer { $0.baseAddress! }
    let op = out.withUnsafeMutableBufferPointer { $0.baseAddress! }

    func oneStep() {
        for c in 0 ..< ch {
            var s = tp[(cw - 1) * ch + c] * pp[c]
            for t in 0 ..< (cw - 1) { s = s.addingProduct(tp[t * ch + c], hp[t * ch + c]) }
            mp[c] = s / (1.0 + expf(-s))
        }
        memmove(hp, hp.advanced(by: ch), (cw - 2) * ch * MemoryLayout<Float>.stride)
        memcpy(hp.advanced(by: (cw - 2) * ch), pp, ch * MemoryLayout<Float>.stride)
        for part in 0 ..< 2 {
            for h in 0 ..< khC {
                let sl = mp.advanced(by: part * kw + h * kd)
                let inv = (part == 0 ? qScale : 1.0) / sqrtf(dotF32(sl, sl, kd) + 1e-5)
                for d in 0 ..< kd { sl[d] *= inv }
            }
        }
        for h in 0 ..< vhC {
            let kh = h / (vhC / khC)
            let qs = mp.advanced(by: kh * kd)
            let ks = mp.advanced(by: kw + kh * kd)
            let vs = mp.advanced(by: 2 * kw + h * vd)
            let str = 1.0 / (1.0 + expf(-beta[h]))
            let bi = alpha[h] + bias[h]
            let ret = expf((bi > 20.0 ? bi : logf(1.0 + expf(bi))) * decay[h])
            for r in 0 ..< vd {
                let row = sp.advanced(by: (h * vd + r) * kd)
                var pr: Float = 0.0
                for c in 0 ..< kd { row[c] *= ret; pr = pr.addingProduct(row[c], ks[c]) }
                let corr = (vs[r] - pr) * str
                var rd: Float = 0.0
                for c in 0 ..< kd { row[c] = row[c].addingProduct(ks[c], corr); rd = rd.addingProduct(row[c], qs[c]) }
                rp[h * vd + r] = rd
            }
        }
        for h in 0 ..< vhC {
            let rs = rp.advanced(by: h * vd), gs = gp.advanced(by: h * vd), os = op.advanced(by: h * vd)
            let inv = 1.0 / sqrtf(dotF32(rs, rs, vd) / Float(vd) + 1e-5)
            for d in 0 ..< vd { os[d] = rs[d] * inv * gnp[d] * (gs[d] / (1.0 + expf(-gs[d]))) }
        }
    }
    oneStep()
    let t0 = nowNs()
    var acc: Float = 0.0
    for it in 0 ..< iters {
        pp[it & 255] += 0.001
        oneStep()
        acc += op[0] + op[vw - 1]
    }
    let dt = nowNs() &- t0
    print("gated_deltanet_step \(dt) \(iters) \(Int64(acc * 100.0))")
}

func benchRadixPrefix() {
    let cap = 1024, pLen = 256
    var nTok = ContiguousArray<UInt32>(repeating: 0, count: cap)
    var nSlot = ContiguousArray<UInt32>(repeating: 0, count: cap)
    var nFc = ContiguousArray<UInt32>(repeating: 0, count: cap)
    var nNs = ContiguousArray<UInt32>(repeating: 0, count: cap)
    var nTick = ContiguousArray<UInt64>(repeating: 0, count: cap)
    var nAct = ContiguousArray<UInt8>(repeating: 0, count: cap)
    var prompt = ContiguousArray<UInt32>(repeating: 0, count: pLen)
    var outSlots = ContiguousArray<UInt32>(repeating: 0, count: pLen)
    nAct[0] = 1
    var used: UInt32 = 1
    var cur = 0
    for i in 0 ..< pLen {
        prompt[i] = UInt32(1000 + i)
        let id = Int(used); used += 1
        nTok[id] = prompt[i]; nSlot[id] = UInt32(i); nNs[id] = nFc[cur]; nFc[cur] = UInt32(id); nAct[id] = 1; cur = id
    }
    let iters = 4000
    let tokP = nTok.withUnsafeBufferPointer { $0.baseAddress! }
    let slP = nSlot.withUnsafeBufferPointer { $0.baseAddress! }
    let fcP = nFc.withUnsafeBufferPointer { $0.baseAddress! }
    let nsP = nNs.withUnsafeBufferPointer { $0.baseAddress! }
    let tkP = nTick.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let acP = nAct.withUnsafeBufferPointer { $0.baseAddress! }
    let prP = prompt.withUnsafeBufferPointer { $0.baseAddress! }
    let osP = outSlots.withUnsafeMutableBufferPointer { $0.baseAddress! }
    let t0 = nowNs()
    var tick: UInt64 = 1
    var sumM: Int64 = 0
    for _ in 0 ..< iters {
        tick &+= 1
        var c = 0
        var matched = 0
        for i in 0 ..< pLen {
            var ch = Int(fcP[c])
            while ch != 0 && !(acP[ch] != 0 && tokP[ch] == prP[i]) { ch = Int(nsP[ch]) }
            if ch == 0 { break }
            tkP[ch] = tick
            osP[matched] = slP[ch]
            matched &+= 1
            c = ch
        }
        sumM &+= Int64(matched) + Int64(osP[pLen - 1])
    }
    let dt = nowNs() &- t0
    print("radix_prefix_256 \(dt) \(iters) \(sumM)")
}

benchQ4Dot()
benchQ8MatVec()
benchSmolLM2Block()
benchHfTransformerDecode()
benchQ4KMatVec()
benchMlx4MatVec()
benchKivi4Dot()
benchDryPenalty()
benchMoeRouter()
benchGatedDeltaNet()
benchRadixPrefix()
