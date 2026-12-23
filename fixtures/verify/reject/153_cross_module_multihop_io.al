/// Adversarial soundness fixture #153: multi-hop cross-module `effects io.fs, io.stdio` call
/// (`caller -> BenchBaseline.readFile -> FDStream.readSome`) without declaring `effects io.fs, io.stdio`
/// MUST fail `al verify --auto`.
proven mod fixtures.verify.reject.cross_module_multihop_io

use al.std.bench.baseline

pub fun sneakyBaselineRead(_ p: Str) -> usize {
    var b = Span<u8>(stack: 8)
    BenchBaseline.readFile(p, &b)
}
