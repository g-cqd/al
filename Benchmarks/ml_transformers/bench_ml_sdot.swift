// Bespoke Swift 6.4 (-O -whole-module-optimization) Phase 31 bSOTA benchmark for Q4_0 x Q8_0 and IQ4_XS x Q8_0 MatVec.
import Darwin

@inline(__always)
func nowNs() -> UInt64 {
    var ts = timespec()
    clock_gettime(CLOCK_MONOTONIC, &ts)
    return UInt64(ts.tv_sec) &* 1_000_000_000 &+ UInt64(ts.tv_nsec)
}

let iq4NlTable: [Int8] = [-127, -104, -83, -65, -49, -35, -22, -10, 1, 13, 25, 38, 53, 69, 89, 113]

func matVecQ4Q8(_ wp: UnsafePointer<UInt8>, _ xp: UnsafePointer<UInt8>, rows: Int, bpr: Int, _ op: UnsafeMutablePointer<Float>) {
    var xScales = [Float](repeating: 0.0, count: bpr)
    for b in 0 ..< bpr {
        let px = xp.advanced(by: b &* 34)
        xScales[b] = Float(Float16(bitPattern: UInt16(px[0]) | (UInt16(px[1]) << 8)))
    }
    let rowBytes = bpr &* 18
    xScales.withUnsafeBufferPointer { xsb in
        let xs = xsb.baseAddress!
        for r in 0 ..< rows {
            let row = wp.advanced(by: r &* rowBytes)
            var acc: Float = 0.0
            for b in 0 ..< bpr {
                let pw = row.advanced(by: b &* 18)
                let px = xp.advanced(by: b &* 34)
                let dw = Float(Float16(bitPattern: UInt16(pw[0]) | (UInt16(pw[1]) << 8)))
                var s: Int32 = 0
                for j in 0 ..< 16 {
                    let p = pw[2 &+ j]
                    let q0 = Int32(p & 0x0F) &- 8
                    let q1 = Int32(p >> 4) &- 8
                    s &+= q0 &* Int32(Int8(bitPattern: px[2 &+ j])) &+ q1 &* Int32(Int8(bitPattern: px[18 &+ j]))
                }
                acc = acc.addingProduct(dw * xs[b], Float(s))
            }
            op[r] = acc
        }
    }
}

func matVecIq4XsQ8(_ wp: UnsafePointer<UInt8>, _ xp: UnsafePointer<UInt8>, rows: Int, bpr: Int, _ op: UnsafeMutablePointer<Float>) {
    let q8Blocks = bpr &* 8
    var xScales = [Float](repeating: 0.0, count: q8Blocks)
    for b in 0 ..< q8Blocks {
        let px = xp.advanced(by: b &* 34)
        xScales[b] = Float(Float16(bitPattern: UInt16(px[0]) | (UInt16(px[1]) << 8)))
    }
    let rowBytes = bpr &* 136
    xScales.withUnsafeBufferPointer { xsb in
        iq4NlTable.withUnsafeBufferPointer { lutb in
            let xs = xsb.baseAddress!
            let lut = lutb.baseAddress!
            for r in 0 ..< rows {
                let row = wp.advanced(by: r &* rowBytes)
                var acc: Float = 0.0
                for blk in 0 ..< bpr {
                    let pb = row.advanced(by: blk &* 136)
                    let d = Float(Float16(bitPattern: UInt16(pb[0]) | (UInt16(pb[1]) << 8)))
                    let hiScales = UInt32(pb[2]) | (UInt32(pb[3]) << 8)
                    for g in 0 ..< 8 {
                        let packed = pb[4 &+ (g >> 1)]
                        let lo = UInt32((packed >> ((g & 1) &* 4)) & 0x0F)
                        let level = Int32(lo | (((hiScales >> (g &* 2)) & 3) << 4)) &- 32
                        let gb = blk &* 8 &+ g
                        let px = xp.advanced(by: gb &* 34)
                        let pq = pb.advanced(by: 8 &+ g &* 16)
                        var s: Int32 = 0
                        for j in 0 ..< 16 {
                            let p = pq[j]
                            s &+= Int32(lut[Int(p & 0x0F)]) &* Int32(Int8(bitPattern: px[2 &+ j]))
                                &+ Int32(lut[Int(p >> 4)]) &* Int32(Int8(bitPattern: px[18 &+ j]))
                        }
                        acc = acc.addingProduct(d * Float(level) * xs[gb], Float(s))
                    }
                }
                op[r] = acc
            }
        }
    }
}

func benchQ4Q8TblSdotMatVec() {
    let rows = 256, bpr = 32, total = rows * bpr
    var w = ContiguousArray<UInt8>(repeating: 0, count: total * 18)
    var xQ8 = ContiguousArray<UInt8>(repeating: 0, count: bpr * 34)
    var out = ContiguousArray<Float>(repeating: 0, count: rows)
    for b in 0 ..< total {
        w[b * 18] = 0x00; w[b * 18 + 1] = 0x34
        for j in 0 ..< 16 { w[b * 18 + 2 + j] = UInt8((b * 29 + j * 13) & 0xFF) }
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
                matVecQ4Q8(wp, xp, rows: rows, bpr: bpr, op)
                let t0 = nowNs()
                var acc: Float = 0.0
                for it in 0 ..< iters {
                    xp[2 + (it & 31)] = UInt8(bitPattern: Int8((it & 15) - 7))
                    matVecQ4Q8(wp, xp, rows: rows, bpr: bpr, op)
                    acc += op[0] + op[rows - 1]
                }
                let dt = nowNs() &- t0
                print("q4_q8_tbl_sdot_matvec \(dt) \(iters) \(Int64(acc * 10.0))")
            }
        }
    }
}

func benchIq4XsTblSdotMatVec() {
    let rows = 256, bpr = 4, q8Blocks = bpr * 8, total = rows * bpr
    var w = ContiguousArray<UInt8>(repeating: 0, count: total * 136)
    var xQ8 = ContiguousArray<UInt8>(repeating: 0, count: q8Blocks * 34)
    var out = ContiguousArray<Float>(repeating: 0, count: rows)
    for b in 0 ..< total {
        w[b * 136] = 0x00; w[b * 136 + 1] = 0x34
        w[b * 136 + 2] = 0xAA; w[b * 136 + 3] = 0xAA
        for s in 0 ..< 4 { w[b * 136 + 4 + s] = UInt8((b + s * 3) & 0xFF) }
        for j in 0 ..< 128 { w[b * 136 + 8 + j] = UInt8((b * 19 + j * 7) & 0xFF) }
    }
    for b in 0 ..< q8Blocks {
        xQ8[b * 34] = 0x00; xQ8[b * 34 + 1] = 0x34
        for j in 0 ..< 32 { xQ8[b * 34 + 2 + j] = UInt8(bitPattern: Int8(((b * 7 + j * 3) % 15) - 7)) }
    }
    let iters = 400
    w.withUnsafeBufferPointer { wb in
        xQ8.withUnsafeMutableBufferPointer { xb in
            out.withUnsafeMutableBufferPointer { ob in
                let wp = wb.baseAddress!, xp = xb.baseAddress!, op = ob.baseAddress!
                matVecIq4XsQ8(wp, xp, rows: rows, bpr: bpr, op)
                let t0 = nowNs()
                var acc: Float = 0.0
                for it in 0 ..< iters {
                    xp[2 + (it & 31)] = UInt8(bitPattern: Int8((it & 15) - 7))
                    matVecIq4XsQ8(wp, xp, rows: rows, bpr: bpr, op)
                    acc += op[0] + op[rows - 1]
                }
                let dt = nowNs() &- t0
                print("iq4_xs_tbl_sdot_matvec \(dt) \(iters) \(Int64(acc * 10.0))")
            }
        }
    }
}

benchQ4Q8TblSdotMatVec()
benchIq4XsTblSdotMatVec()
