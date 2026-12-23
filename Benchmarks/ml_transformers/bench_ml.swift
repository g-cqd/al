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

benchQ4Dot()
benchQ8MatVec()
benchSmolLM2Block()
benchHfTransformerDecode()
