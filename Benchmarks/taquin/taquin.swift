import Darwin
import Foundation

protocol BoardWidth {
    static var width: Int { get }
    static var goal: UInt64 { get }
}

enum Width3: BoardWidth {
    @inline(__always) static var width: Int { 3 }
    @inline(__always) static var goal: UInt64 { 0x0000_0000_8765_4321 }
}

enum Width4: BoardWidth {
    @inline(__always) static var width: Int { 4 }
    @inline(__always) static var goal: UInt64 { 0x0FED_CBA9_8765_4321 }
}

enum SplitMix64 {
    @inline(__always)
    static func step(_ state: UInt64) -> UInt64 {
        state &+ 0x9E37_79B9_7F4A_7C15
    }

    @inline(__always)
    static func mix(_ state: UInt64) -> UInt64 {
        let z1 = (state ^ (state &>> 30)) &* 0xBF58_476D_1CE4_E5B9
        let z2 = (z1 ^ (z1 &>> 27)) &* 0x94D0_49BB_1331_11EB
        return z2 ^ (z2 &>> 31)
    }
}

enum Taquin<W: BoardWidth> {
    @inline(__always) static var width: Int { W.width }
    @inline(__always) static var length: Int { W.width &* W.width }

    @inline(__always)
    static func getTile(_ board: UInt64, at pos: Int) -> UInt8 {
        UInt8(truncatingIfNeeded: (board &>> UInt64(pos &* 4)) & 15)
    }

    @inline(__always)
    static func swapCells(_ board: UInt64, _ a: Int, _ b: Int) -> UInt64 {
        let sa = UInt64(a &* 4)
        let sb = UInt64(b &* 4)
        let diff = ((board &>> sa) & 15) ^ ((board &>> sb) & 15)
        return board ^ (diff &<< sa) ^ (diff &<< sb)
    }

    @inline(__always)
    static func slideBlank(_ board: UInt64, blank: Int, next: Int) -> UInt64 {
        let sb = UInt64(blank &* 4)
        let sn = UInt64(next &* 4)
        let tile = (board &>> sn) & 15
        return (board ^ (tile &<< sn)) | (tile &<< sb)
    }

    @inline(__always)
    static func findBlank(_ board: UInt64) -> Int {
        for i in 0 ..< length where getTile(board, at: i) == 0 {
            return i
        }
        return 0
    }

    @inline(__always)
    static func absDiff(_ a: UInt32, _ b: UInt32) -> UInt32 {
        a >= b ? (a &- b) : (b &- a)
    }

    @inline(__always)
    static func tileManhattan(_ tile: UInt8, at pos: Int) -> UInt32 {
        if tile == 0 { return 0 }
        let target = UInt32(tile) &- 1
        let w = UInt32(width)
        let p = UInt32(pos)
        return absDiff(p % w, target % w) &+ absDiff(p / w, target / w)
    }

    static func manhattan(_ board: UInt64) -> UInt32 {
        var total: UInt32 = 0
        for pos in 0 ..< length {
            total &+= tileManhattan(getTile(board, at: pos), at: pos)
        }
        return total
    }

    @inline(__always)
    static func rowConflict(_ board: UInt64, row r: Int) -> UInt32 {
        let base = r &* width
        let lo = UInt8(base &+ 1)
        let hi = UInt8(base &+ width)
        var c: UInt32 = 0
        for i in 0 ..< width {
            let t1 = getTile(board, at: base &+ i)
            if t1 >= lo && t1 <= hi {
                var j = i &+ 1
                while j < width {
                    let t2 = getTile(board, at: base &+ j)
                    if t2 >= lo && t2 <= hi && t1 > t2 { c &+= 2 }
                    j &+= 1
                }
            }
        }
        return c
    }

    @inline(__always)
    static func colConflict(_ board: UInt64, col: Int) -> UInt32 {
        let w8 = UInt8(width)
        let col8 = UInt8(col)
        var c: UInt32 = 0
        for i in 0 ..< width {
            let t1 = getTile(board, at: i &* width &+ col)
            if t1 != 0 && ((t1 &- 1) % w8) == col8 {
                var j = i &+ 1
                while j < width {
                    let t2 = getTile(board, at: j &* width &+ col)
                    if t2 != 0 && ((t2 &- 1) % w8) == col8 && t1 > t2 { c &+= 2 }
                    j &+= 1
                }
            }
        }
        return c
    }

    static func linearConflict(_ board: UInt64) -> UInt32 {
        var total: UInt32 = 0
        for idx in 0 ..< width {
            total &+= rowConflict(board, row: idx)
            total &+= colConflict(board, col: idx)
        }
        return total
    }

    @inline(__always)
    static func inversions(_ board: UInt64) -> UInt32 {
        var inv: UInt32 = 0
        for i in 0 ..< length {
            let a = getTile(board, at: i)
            if a != 0 {
                var j = i &+ 1
                while j < length {
                    let b = getTile(board, at: j)
                    if b != 0 && a > b { inv &+= 1 }
                    j &+= 1
                }
            }
        }
        return inv
    }

    @inline(__always)
    static func isSolvable(_ board: UInt64) -> Bool {
        let inv = inversions(board)
        if (width & 1) == 1 { return (inv & 1) == 0 }
        let blank = findBlank(board)
        let rowFromBottom = width &- (blank / width)
        return ((rowFromBottom & 1) == 1) == ((inv & 1) == 0)
    }

    @inline(__always)
    static func stepBlank(_ blank: Int, dir: UInt8) -> Int {
        let x = blank % width
        let y = blank / width
        if dir == 0 { return x > 0 ? (blank &- 1) : 99 }
        if dir == 1 { return (x &+ 1) < width ? (blank &+ 1) : 99 }
        if dir == 2 { return y > 0 ? (blank &- width) : 99 }
        return (y &+ 1) < width ? (blank &+ width) : 99
    }

    @inline(__always)
    static func nextLinearConflict(
        _ board: UInt64,
        _ nextBoard: UInt64,
        blank: Int,
        next: Int,
        dir: UInt8,
        lc: UInt32
    ) -> UInt32 {
        if dir < 2 {
            let c1 = blank % width
            let c2 = next % width
            let oldC = colConflict(board, col: c1) &+ colConflict(board, col: c2)
            let newC = colConflict(nextBoard, col: c1) &+ colConflict(nextBoard, col: c2)
            return (lc &- oldC) &+ newC
        }
        let r1 = blank / width
        let r2 = next / width
        let oldR = rowConflict(board, row: r1) &+ rowConflict(board, row: r2)
        let newR = rowConflict(nextBoard, row: r1) &+ rowConflict(nextBoard, row: r2)
        return (lc &- oldR) &+ newR
    }

    static func generateBatch(seed: UInt64, out: UnsafeMutableBufferPointer<UInt64>) -> UInt64 {
        var st = seed
        var checksum: UInt64 = 0
        for idx in 0 ..< out.count {
            var board = W.goal
            while true {
                board = W.goal
                var rem = length &- 1
                while rem > 0 {
                    st = SplitMix64.step(st)
                    let j = Int(SplitMix64.mix(st) % UInt64(rem &+ 1))
                    board = swapCells(board, rem, j)
                    rem &-= 1
                }
                if isSolvable(board) { break }
            }
            out[idx] = board
            checksum ^= board
        }
        return checksum
    }

    static func verifySolution(_ start: UInt64, moves: UnsafeBufferPointer<UInt8>, moveLen: Int) -> Bool {
        var board = start
        var blank = findBlank(board)
        for i in 0 ..< moveLen {
            let next = stepBlank(blank, dir: moves[i])
            if next >= length { return false }
            board = slideBlank(board, blank: blank, next: next)
            blank = next
        }
        return board == W.goal
    }
}

enum TaquinSolver<W: BoardWidth> {
    static var inf: UInt32 { 0x7FFF_FFFF }

    static func idaDfs(
        _ board: UInt64,
        blank: Int,
        md: UInt32,
        lc: UInt32,
        g: UInt32,
        bound: UInt32,
        lastDir: UInt8,
        pathOut: UnsafeMutablePointer<UInt8>,
        nodes: inout UInt64,
        foundDepth: inout UInt64
    ) -> UInt32 {
        nodes &+= 1
        let f = g &+ md &+ lc
        if f > bound { return f }
        if md == 0 {
            foundDepth = UInt64(g)
            return 0
        }
        var minOver = inf
        for d: UInt8 in 0 ..< 4 {
            if lastDir < 4 && d == (lastDir ^ 1) { continue }
            let next = Taquin<W>.stepBlank(blank, dir: d)
            if next >= Taquin<W>.length { continue }
            let tile = Taquin<W>.getTile(board, at: next)
            let nextBoard = Taquin<W>.slideBlank(board, blank: blank, next: next)
            let nextMd = (md &- Taquin<W>.tileManhattan(tile, at: next)) &+ Taquin<W>.tileManhattan(tile, at: blank)
            let nextLc = Taquin<W>.nextLinearConflict(board, nextBoard, blank: blank, next: next, dir: d, lc: lc)
            let t = idaDfs(
                nextBoard,
                blank: next,
                md: nextMd,
                lc: nextLc,
                g: g &+ 1,
                bound: bound,
                lastDir: d,
                pathOut: pathOut,
                nodes: &nodes,
                foundDepth: &foundDepth
            )
            if t == 0 {
                pathOut[Int(g)] = d
                return 0
            }
            if t < minOver { minOver = t }
        }
        return minOver
    }

    static func solve(_ board: UInt64, pathOut: UnsafeMutablePointer<UInt8>, nodes: inout UInt64) -> UInt32 {
        let md = Taquin<W>.manhattan(board)
        let lc = Taquin<W>.linearConflict(board)
        var foundDepth: UInt64 = 0
        if md == 0 { return 0 }
        let blank = Taquin<W>.findBlank(board)
        var bound = md &+ lc
        while true {
            let t = idaDfs(
                board,
                blank: blank,
                md: md,
                lc: lc,
                g: 0,
                bound: bound,
                lastDir: 4,
                pathOut: pathOut,
                nodes: &nodes,
                foundDepth: &foundDepth
            )
            if t == 0 { return UInt32(foundDepth) }
            if t >= inf { return inf }
            bound = t
        }
    }
}

func nowSeconds() -> Double {
    var ts = timespec()
    clock_gettime(CLOCK_MONOTONIC_RAW, &ts)
    return Double(ts.tv_sec) + Double(ts.tv_nsec) * 1e-9
}

func scramble4x4(seed: UInt64, steps: Int) -> UInt64 {
    var board = Width4.goal
    var blank = 15
    var lastDir: UInt8 = 4
    var st = seed
    for _ in 0 ..< steps {
        var nexts = [0, 0, 0, 0]
        var dirs: [UInt8] = [0, 0, 0, 0]
        var count = 0
        for d: UInt8 in 0 ..< 4 {
            if lastDir < 4 && d == (lastDir ^ 1) { continue }
            let nxt = Taquin<Width4>.stepBlank(blank, dir: d)
            if nxt < 16 {
                nexts[count] = nxt
                dirs[count] = d
                count += 1
            }
        }
        st = SplitMix64.step(st)
        let pick = Int(SplitMix64.mix(st) % UInt64(count))
        board = Taquin<Width4>.slideBlank(board, blank: blank, next: nexts[pick])
        blank = nexts[pick]
        lastDir = dirs[pick]
    }
    return board
}

func runBench() {
    let runs = 7
    let genN = 100_000
    let solve3N = 2_000
    let solve4N = 12

    var boards = [UInt64](repeating: 0, count: genN)
    var solve3 = [UInt64](repeating: 0, count: solve3N)
    var solve4 = [UInt64](repeating: 0, count: solve4N)
    var path = [UInt8](repeating: 0, count: 128)

    var tGen3 = [Double](repeating: 0, count: runs)
    var chkGen3: UInt64 = 0
    boards.withUnsafeMutableBufferPointer { buf in
        for r in 0 ..< runs {
            let t0 = nowSeconds()
            chkGen3 = Taquin<Width3>.generateBatch(seed: 0x1234_5678_9ABC_DEF0, out: buf)
            tGen3[r] = nowSeconds() - t0
        }
    }
    tGen3.sort()

    var tGen4 = [Double](repeating: 0, count: runs)
    var chkGen4: UInt64 = 0
    boards.withUnsafeMutableBufferPointer { buf in
        for r in 0 ..< runs {
            let t0 = nowSeconds()
            chkGen4 = Taquin<Width4>.generateBatch(seed: 0xFEDC_BA98_7654_3210, out: buf)
            tGen4[r] = nowSeconds() - t0
        }
    }
    tGen4.sort()

    solve3.withUnsafeMutableBufferPointer { buf in
        _ = Taquin<Width3>.generateBatch(seed: 0xCAFE_BABE_0000_0003, out: buf)
    }
    for i in 0 ..< solve4N {
        solve4[i] = scramble4x4(seed: 0xDEAD_0000_0000_0000 &+ UInt64(i + 1) &* 7919, steps: 34 + (i % 5) * 2)
    }

    var tS3 = [Double](repeating: 0, count: runs)
    var moves3Sum: UInt64 = 0
    var nodes3Sum: UInt64 = 0
    path.withUnsafeMutableBufferPointer { pbuf in
        guard let ptr = pbuf.baseAddress else { return }
        for r in 0 ..< runs {
            moves3Sum = 0
            nodes3Sum = 0
            let t0 = nowSeconds()
            for i in 0 ..< solve3N {
                var nodes: UInt64 = 0
                let d = TaquinSolver<Width3>.solve(solve3[i], pathOut: ptr, nodes: &nodes)
                moves3Sum &+= UInt64(d)
                nodes3Sum &+= nodes
                let ok = Taquin<Width3>.verifySolution(solve3[i], moves: UnsafeBufferPointer(pbuf), moveLen: Int(d))
                if r == 0 && !ok { fatalError("swift 3x3 verify FAILED on board \(i)") }
            }
            tS3[r] = nowSeconds() - t0
        }
    }
    tS3.sort()

    var tS4 = [Double](repeating: 0, count: runs)
    var moves4Sum: UInt64 = 0
    var nodes4Sum: UInt64 = 0
    path.withUnsafeMutableBufferPointer { pbuf in
        guard let ptr = pbuf.baseAddress else { return }
        for r in 0 ..< runs {
            moves4Sum = 0
            nodes4Sum = 0
            let t0 = nowSeconds()
            for i in 0 ..< solve4N {
                var nodes: UInt64 = 0
                let d = TaquinSolver<Width4>.solve(solve4[i], pathOut: ptr, nodes: &nodes)
                moves4Sum &+= UInt64(d)
                nodes4Sum &+= nodes
                let ok = Taquin<Width4>.verifySolution(solve4[i], moves: UnsafeBufferPointer(pbuf), moveLen: Int(d))
                if r == 0 && !ok { fatalError("swift 4x4 verify FAILED on board \(i)") }
            }
            tS4[r] = nowSeconds() - t0
        }
    }
    tS4.sort()

    print("LANG=swift")
    print(String(format: "GEN3_MS=%.3f GEN3_CHK=%016llx", tGen3[runs / 2] * 1000.0, chkGen3))
    print(String(format: "GEN4_MS=%.3f GEN4_CHK=%016llx", tGen4[runs / 2] * 1000.0, chkGen4))
    let s3Ms = tS3[runs / 2] * 1000.0
    let s4Ms = tS4[runs / 2] * 1000.0
    print(String(format: "SOLVE3_MS=%.3f SOLVE3_MOVES=%llu SOLVE3_NODES=%llu", s3Ms, moves3Sum, nodes3Sum))
    print(String(format: "SOLVE4_MS=%.3f SOLVE4_MOVES=%llu SOLVE4_NODES=%llu", s4Ms, moves4Sum, nodes4Sum))
}

runBench()
