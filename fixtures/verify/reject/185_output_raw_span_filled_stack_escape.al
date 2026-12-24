/// Negative fixture #185: returning `OutputRawSpan(stack: 32).filled()` escapes a stack-backed view and must be rejected.
proven mod fixtures.verify.reject.output_raw_span_filled_stack_escape

use al.std.collections.output_span

pub fun escapeFilled() -> Span<u8> {
    var raw = OutputRawSpan(stack: 32)
    let _ok: bool = raw.append(0x5A)
    return raw.filled()
}
