/// Formally verified unified linter & style checker for `.al` files (`proven`, zero alloc, zero recursion).
proven mod al.compiler.lint.style_linter_scan

use compiler.lint.format_helpers
use compiler.lint.format_helpers_emit
use compiler.lint.style_directives

/// `al` unified style & static linter (`AlStyleLinter`), driven by shared `cfg[0..16)`.
/// Codes: `1=line_length 2=file_length 3=fn_len 4=type_len 5=cc 6=nest 7=trail_ws 8=newline 9=blanks 10=semi 11=void 12=imports 13=indent 14=comma 15=todo 16=reason`.
pub struct AlStyleScan {
    pub static fun matchWord3(_ src: Span<u8>, at lo: usize, to hi: usize, _ b0: u8, _ b1: u8, _ b2: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        if hi - lo < 3 || src[lo] != b0 || src[lo + 1] != b1 || src[lo + 2] != b2 {
            return false
        }
        lo + 3 == hi || !FormatHelpers.isWordByte(src[lo + 3])
    }
    pub static fun matchWord4(_ src: Span<u8>, at lo: usize, to hi: usize, _ b0: u8, _ b1: u8, _ b2: u8, _ b3: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        if hi - lo < 4 || src[lo] != b0 || src[lo + 1] != b1 || src[lo + 2] != b2 || src[lo + 3] != b3 {
            return false
        }
        lo + 4 == hi || !FormatHelpers.isWordByte(src[lo + 4])
    }
    pub static fun isStructAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        if i + 6 > hi {
            return false
        }
        let ok: bool = src[i] == 115 && src[i + 1] == 116 && src[i + 2] == 114 && src[i + 3] == 117 && src[i + 4] == 99 && src[i + 5] == 116
        ok && (i + 6 == hi || !FormatHelpers.isWordByte(src[i + 6]))
    }
    pub static fun isActorAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        if i + 5 > hi {
            return false
        }
        let ok: bool = src[i] == 97 && src[i + 1] == 99 && src[i + 2] == 116 && src[i + 3] == 111 && src[i + 4] == 114
        ok && (i + 5 == hi || !FormatHelpers.isWordByte(src[i + 5]))
    }
    pub static fun isTypeKwAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        AlStyleScan.matchWord4(src, at: i, to: hi, 101, 110, 117, 109) || AlStyleScan.isStructAt(src, at: i, to: hi) || AlStyleScan.isActorAt(src, at: i, to: hi)
    }

    pub static fun hasFunOrType(_ src: Span<u8>, from lo: usize, to hi: usize, checkType: bool) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        var i: usize = lo
        while i < hi invariant i >= lo && i <= hi limit hi - i {
            let nxt: usize = FormatHelpers.scanNonCodeAt(src, at: i, to: hi)
            if nxt > i {
                i = nxt
            }
            else {
                let prevOk: bool = i == lo || !FormatHelpers.isWordByte(src[i - 1])
                let hit: bool = prevOk && (checkType ? AlStyleScan.isTypeKwAt(src, at: i, to: hi) : AlStyleScan.matchWord3(src, at: i, to: hi, 102, 117, 110))
                if hit {
                    return true
                }
                i += 1
            }
        }
        false
    }

    pub static fun isDecisionWordAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        let isIf: bool = i + 2 <= hi && src[i] == 105 && src[i + 1] == 102 && (i + 2 == hi || !FormatHelpers.isWordByte(src[i + 2]))
        if isIf {
            return true
        }
        if AlStyleScan.matchWord3(src, at: i, to: hi, 102, 111, 114) {
            return true
        }
        AlStyleScan.matchWord4(src, at: i, to: hi, 99, 97, 115, 101)
    }

    pub static fun isLogicalOpAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i < hi && hi <= src.count
    } {
        if i + 1 >= hi {
            return false
        }
        (src[i] == 38 && src[i + 1] == 38) || (src[i] == 124 && src[i + 1] == 124)
    }

    pub static fun countDecisionPoints(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
        ensures result <= hi - lo
    } {
        var pts: usize = 0
        var i: usize = lo
        while i < hi invariant i >= lo && i <= hi && pts <= i - lo limit hi - i {
            let nxt: usize = FormatHelpers.scanNonCodeAt(src, at: i, to: hi)
            if nxt > i {
                i = nxt
            }
            else if src[i] == 63 {
                pts += 1
                i += 1
            } else if AlStyleScan.isLogicalOpAt(src, at: i, to: hi) {
                pts += 1
                i += 2
            } else {
                let prevOk: bool = i == lo || !FormatHelpers.isWordByte(src[i - 1])
                if prevOk && AlStyleScan.isDecisionWordAt(src, at: i, to: hi) {
                    pts += 1
                }
                i += 1
            }
        }
        pts
    }

    pub static fun lineHasRedundantVoid(_ src: Span<u8>, from lo: usize, to hi: usize, startParenDepth: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        var i: usize = lo
        while i < hi invariant i >= lo && i <= hi limit hi - i {
            let nxt: usize = FormatHelpers.scanNonCodeAt(src, at: i, to: hi)
            if nxt > i {
                i = nxt
            }
            else if FormatEmit.isReturnVoidAt(src, from: lo, at: i, to: hi, startParenDepth: startParenDepth) {
                return true
            }
            else {
                i += 1
            }
        }
        false
    }

    pub static fun isTodoAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        i + 4 <= hi && src[i] == 84 && src[i + 1] == 79 && src[i + 2] == 68 && src[i + 3] == 79
    }
    pub static fun isFixmeAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        i + 5 <= hi && src[i] == 70 && src[i + 1] == 73 && src[i + 2] == 88 && src[i + 3] == 77 && src[i + 4] == 69
    }
    pub static fun lineHasTodoComment(_ src: Span<u8>, from cmtAt: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && cmtAt <= hi && hi <= src.count
    } {
        var i: usize = cmtAt
        while i + 4 <= hi invariant i >= cmtAt && i <= hi limit hi - i {
            if AlStyleScan.isTodoAt(src, at: i, to: hi) || AlStyleScan.isFixmeAt(src, at: i, to: hi) {
                return true
            }
            i += 1
        }
        false
    }

    pub static fun applyParenDepthByte(_ c: u8, st: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 21
    } {
        if c == 40 || c == 91 {
            if st[20] < 64 {
                st[20] = st[20] + 1
            }
        }
        else if (c == 41 || c == 93) && st[20] > 0 {
            st[20] = st[20] - 1
        }
    }

    pub static fun applyDepthByte(_ c: u8, st: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 21
    } {
        if c == 123 {
            if st[0] < 64 {
                st[0] = st[0] + 1
            }
            if st[2] != 0 && st[0] > st[6] {
                st[6] = st[0]
            }
        } else if c == 125 && st[0] > 0 {
            st[0] = st[0] - 1
        }
        else {
            AlStyleScan.applyParenDepthByte(c, &st)
        }
    }

    pub static fun updateBraceDepth(_ src: Span<u8>, from lo: usize, to hi: usize, st: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && st.count >= 21
    } {
        var i: usize = lo
        while i < hi invariant i >= lo && i <= hi limit hi - i {
            let nxt: usize = FormatHelpers.scanNonCodeAt(src, at: i, to: hi)
            if nxt > i {
                i = nxt
            }
            else {
                AlStyleScan.applyDepthByte(src[i], &st)
                i += 1
            }
        }
    }
}

test "AlStyleScan tracks nested brace & paren depth while ignoring string literals" {
    var st = Span<usize>(stack: 21)
    let code: Span<u8> = "if (a) { let s = \"}}}\"; f(1, [2]) }"
    AlStyleScan.updateBraceDepth(code, from: 0, to: code.count, &st)
    expect(st[0] == 0 && st[20] == 0)
    let openLine: Span<u8> = "fun foo(a: u64 {"
    AlStyleScan.updateBraceDepth(openLine, from: 0, to: openLine.count, &st)
    expect(st[0] == 1 && st[20] == 1)
}
