/// Negative fixture #186: returning `local struct OutputRawSpan` directly escapes its stack frame and must be rejected.
proven mod fixtures.verify.reject.output_span_local_return_escape

use al.std.collections.output_span

pub fun escapeLocal() -> OutputRawSpan {
    var raw = OutputRawSpan(stack: 32)
    let _ok: bool = raw.append(1)
    raw
}
