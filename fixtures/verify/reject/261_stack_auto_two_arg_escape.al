/// Reject #261: Multi-arg `AutoByteBuffer(auto: 64, scratch: scratch, maxHeapBytes: 4096)` view MUST NOT escape its frame (`CH-10-1`).
proven mod fixtures.verify.reject.stack_auto_two_arg_escape

use al.std.collections.output_span

pub fun bad() -> Span<u8> {
    var scratch = Span<u8>(stack: 128)
    var buf = AutoByteBuffer(auto: 64, scratch: scratch, maxHeapBytes: 4096)
    let view: Span<u8> = buf.asSpan()
    buf.release()
    view
}
