/// Reject #262: `OutputRawSpan(stack: 64).filled()` returns a stack-backed `Span<u8>` that MUST NOT escape its frame (`CH-10-1`).
proven mod fixtures.verify.reject.stack_output_filled_escape

use al.std.collections.output_span

pub fun bad() -> Span<u8> {
    var out = OutputRawSpan(stack: 64)
    let _ok: bool = out.append(0x41)
    out.filled()
}
