/// Negative soundness fixture: `OutputRawSpan.filled()` escaping via struct field write must be rejected.
proven mod fixtures.verify.reject.r199

use al.std.collections.output_span

pub struct ViewHolder {
    pub var sp: Span<u8>
}

pub fun escapeViaFieldAssign() -> ViewHolder {
    var a = OutputRawSpan(stack: 16)
    var w = ViewHolder(sp: b"safe")
    w.sp = a.filled()
    w
}
