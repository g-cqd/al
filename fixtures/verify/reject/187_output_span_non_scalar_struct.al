/// Negative fixture #187: `OutputSpan<AggregateStruct>(stack: N)` must be rejected cleanly during check/verify (never crash LLVMVerifyModule).
proven mod fixtures.verify.reject.output_span_non_scalar_struct

use al.std.collections.output_span

pub struct Pair {
    pub let a: u64
    pub let b: u64
}

pub fun badOutputSpan() -> usize {
    var os = OutputSpan<Pair>(stack: 4)
    os.count
}
