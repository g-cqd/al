proven mod test.reject_231

fun danger(_ p: *u8) -> u8
spec { effects unsafe } {
    unsafe { *p }
}

fun caller(_ p: *u8) -> u8
spec { effects no_alloc } {
    danger(p)
}
