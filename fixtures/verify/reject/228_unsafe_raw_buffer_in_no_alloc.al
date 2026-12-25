proven mod test.reject_228

fun rawBufBypass(_ addr: u64) -> u8
spec { effects no_alloc } {
    unsafe { UnsafeRawBuffer.loadU8(addr, at: 0) }
}
