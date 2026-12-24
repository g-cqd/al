/// Negative soundness fixture: `OutputRawSpan.filled()` escaping via conditional `var` reassignment must be rejected.
proven mod fixtures.verify.reject.r195

use al.std.collections.output_span

pub fun escapeViaVarReassign(_ cond: bool) -> Span<u8> {
    var a = OutputRawSpan(stack: 16)
    var saved: Span<u8> = b"safe"
    if cond {
        saved = a.filled()
    }
    saved
}
