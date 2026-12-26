/// Reject #245: Transitive `io.fs` capability call inside `effects no_alloc` (missing `io.fs` capability).
proven mod fixtures.verify.reject.effect_transitive_io_fs_in_no_alloc

fun writeFileStep() -> u32
spec { effects io.fs } {
    1
}

fun midFs() -> u32
spec { effects io.fs } {
    writeFileStep()
}

pub fun bad() -> u32
spec { effects no_alloc, no_recursion } {
    midFs()
}
