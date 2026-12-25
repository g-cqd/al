proven mod test.reject_229

fun parenDeref(_ p: *u8) -> u8
spec { effects no_alloc } {
    unsafe { *(p) }
}
