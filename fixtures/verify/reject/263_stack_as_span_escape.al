/// Reject #263: `.asSpan()` view projected from a stack-backed `OutputRawSpan` MUST NOT escape its frame (`CH-10-1`).
proven mod fixtures.verify.reject.stack_as_span_escape

use al.std.collections.output_span

pub fun bad() -> Span<u8> {
    var out = OutputRawSpan(stack: 64)
    let _ok: bool = out.append(0x42)
    out.asSpan()
}
