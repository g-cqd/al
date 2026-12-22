/// Dedicated Compiler Static Analysis Suite (`CfgAnalysis` dominators + `DeadCodeKernel` reachability) (`proven`).
proven mod compiler.tests.t_analyze_suite

use compiler.analyze.cfg
use compiler.analyze.deadcode

test "CfgAnalysis computes exact Cooper-Harvey-Kennedy immediate dominators on a diamond CFG" {
    // Diamond CFG: 0 -> {1, 2}, 1 -> 3, 2 -> 3
    let predOffs: Span<u32> = [0, 0, 1, 2, 4]
    let predCols: Span<u32> = [0, 0, 1, 2]
    let rpo: Span<u32> = [0, 1, 2, 3]
    let rpoPos: Span<u32> = [0, 1, 2, 3]
    var idom = Span<u32>(stack: 4)
    let iters: u32 = CfgAnalysis.computeImmediateDominators(blockCount: 4, predOffs, predCols, rpo, rpoPos, &idom)
    expect(iters >= 1 && idom[0] == 0 && idom[1] == 0 && idom[2] == 0 && idom[3] == 0)
}

test "DeadCodeKernel partitions reachable vs dead nodes accurately across call graph edges" {
    // 4 nodes: 0 -> 1, 2 -> 3; rootFlags = [1, 0, 0, 0] => {0, 1} live (status 1), {2, 3} dead (status 0)
    let rowOffs: Span<u32> = [0, 1, 1, 2, 2]
    let colIdx: Span<u32> = [1, 3]
    let rootFlags: Span<u8> = [1, 0, 0, 0]
    var status = Span<u8>(stack: 4)
    var queue = Span<u32>(stack: 4)
    let dead: usize = DeadCodeKernel.leveledReachability(n: 4, rowOffs, colIdx, rootFlags, &queue, &status)
    expect(dead == 2 && status[0] == 2 && status[1] == 2 && status[2] == 0 && status[3] == 0)
}
