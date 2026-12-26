/// Reject #261: Stack-backed `Array<u8>(inline: scratch)` view MUST NOT escape its defining frame (`CH-10-1`).
proven mod fixtures.verify.reject.stack_auto_two_arg_escape

use al.std.collections.array

pub fun bad() -> Span<u8> {
    var scratch = Span<u8>(stack: 128)
    var buf = Array<u8>(inline: scratch)
    let view: Span<u8> = buf.asSpan()
    buf.release()
    view
}
