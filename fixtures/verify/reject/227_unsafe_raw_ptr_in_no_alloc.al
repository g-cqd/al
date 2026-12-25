proven mod test.reject_227

fun rawPtrBypass(_ s: Span<u8>) -> u8
spec { effects no_alloc } {
    let p: *u8 = s.rawPtr
    unsafe { *p }
}
