/// Negative soundness fixture: `OutputRawSpan.filled()` escaping via ternary must be rejected.
proven mod fixtures.verify.reject.r193

use al.std.collections.output_span

pub fun escapeViaTernary(_ cond: bool) -> Span<u8> {
    var a = OutputRawSpan(stack: 16)
    var b = OutputRawSpan(stack: 16)
    cond ? a.filled() : b.filled()
}
