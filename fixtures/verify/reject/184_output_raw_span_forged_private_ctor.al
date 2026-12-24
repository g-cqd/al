/// Negative fixture #184: forged memberwise construction of `OutputRawSpan` with `private` fields from outside its module must be rejected.
proven mod fixtures.verify.reject.output_raw_span_forged_private_ctor

use al.std.collections.output_span

pub fun forge() -> usize {
    let forged = OutputRawSpan(dataPtr: 0x1000, totalCapacity: 64, writtenCount: 64)
    forged.filled().count
}
