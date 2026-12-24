/// Negative soundness fixture: `OutputRawSpan.filled()` escaping inside a returned struct must be rejected.
proven mod fixtures.verify.reject.r194

use al.std.collections.output_span

pub struct ViewWrap {
    pub let sp: Span<u8>
}

pub fun escapeViaStruct() -> ViewWrap {
    var a = OutputRawSpan(stack: 16)
    ViewWrap(sp: a.filled())
}
