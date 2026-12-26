/// Zero-allocation S-expression flat arena AST (`AemiLisp` port, `proven`, `no_alloc`, `no_recursion`).
///
/// Each node occupies 6 `u32` words (`24` bytes) inside a caller-supplied `Span<u32>` arena:
/// `[kindAndFlags, spanStart, spanEnd, firstChild, nextSibling, reserved]`.
/// Node ID `0` is the sentinel `none` (`1`-based node IDs for allocated nodes).
///
/// ```al
/// var nodes = Span<u32>(stack: 64)
/// var count = Span<usize>(stack: 1)
/// let id: u32 = SExprArena.alloc(&nodes, &count, kind: SExprKind.symbol, flags: 0, start: 0, end: 4)
/// expect(id == 1 && SExprArena.kind(nodes, id) == SExprKind.symbol)
/// ```
proven mod al.std.lisp.sexpr

/// S-expression AST node kind discriminants (1:1 parity with `AemiLisp.LispNode.Kind`).
pub struct SExprKind: Sendable {
    pub static let symbol: u32 = 1
    pub static let integer: u32 = 2
    pub static let floatVal: u32 = 3
    pub static let boolTrue: u32 = 4
    pub static let boolFalse: u32 = 5
    pub static let string: u32 = 6
    pub static let hashString: u32 = 7
    pub static let list: u32 = 8
    pub static let bracketList: u32 = 9
    pub static let vector: u32 = 10
    pub static let dottedList: u32 = 11
    pub static let quote: u32 = 12
    pub static let quasiquote: u32 = 13
    pub static let unquote: u32 = 14
    pub static let unquoteSplicing: u32 = 15
    pub static let character: u32 = 16

    /// Returns `true` iff `kind` is a compound container (`list`, `bracketList`, `vector`, `dottedList`, or quote wrapper).
    pub static fun isCompound(_ kind: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        kind >= 8 && kind <= 15
    }
}

/// Bitflags stored in the upper 24 bits of node word `0` (`kind | (flags << 8)`).
pub struct SExprFlag: Sendable {
    pub static let hasEscapes: u32 = 1
    pub static let isHex: u32 = 2
    pub static let isNegative: u32 = 4
    pub static let synthetic: u32 = 8
}

/// Zero-allocation flat arena operations over `Span<u32>` (`6` words per `1`-based node ID).
pub struct SExprArena: Sendable {
    pub static let stride: usize = 6
    pub static let none: u32 = 0

    /// Returns node capacity of `nodes`.
    pub static fun capacity(_ nodes: Span<u32>) -> usize
    spec { effects no_alloc, no_recursion } {
        nodes.count / 6
    }

    /// Allocates one node (`1`-based ID) into `nodes`, incrementing `count[0]`. Returns `0` on overflow.
    pub static fun alloc(
        nodes: inout Span<u32>,
        count: inout Span<usize>,
        kind: u32,
        flags: u32,
        start: u32,
        end: u32
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires count.count >= 1 && nodes.count <= 6_000_000 && start <= end
    } {
        let cap: usize = nodes.count / 6
        let cur: usize = count[0]
        guard cur < cap && cur < 0x0FFF_FFFF else { return 0 }
        let base: usize = cur * 6
        nodes[base] = (kind & 0xFF) | ((flags & 0x00FF_FFFF) << 8)
        nodes[base + 1] = start
        nodes[base + 2] = end
        nodes[base + 3] = 0
        nodes[base + 4] = 0
        nodes[base + 5] = 0
        count[0] = cur + 1
        (cur + 1) as u32
    }

    /// Returns `true` iff `id` is a valid allocated `1`-based node inside `nodes`.
    pub static fun isValid(_ nodes: Span<u32>, _ id: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        id >= 1 && ((id as usize) * 6) <= nodes.count
    }

    /// Returns node kind (`SExprKind.*`) or `0` if invalid.
    pub static fun kind(_ nodes: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        guard SExprArena.isValid(nodes, id) else { return 0 }
        nodes[((id as usize) - 1) * 6] & 0xFF
    }

    /// Returns node flags (`SExprFlag.*`) or `0` if invalid.
    pub static fun flags(_ nodes: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        guard SExprArena.isValid(nodes, id) else { return 0 }
        nodes[((id as usize) - 1) * 6] >> 8
    }

    /// Returns byte start offset of `id` in source text.
    pub static fun spanStart(_ nodes: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        guard SExprArena.isValid(nodes, id) else { return 0 }
        nodes[((id as usize) - 1) * 6 + 1]
    }

    /// Returns byte end offset of `id` in source text.
    pub static fun spanEnd(_ nodes: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        guard SExprArena.isValid(nodes, id) else { return 0 }
        nodes[((id as usize) - 1) * 6 + 2]
    }

    /// Returns `firstChild` node ID (`0` = none).
    pub static fun firstChild(_ nodes: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        guard SExprArena.isValid(nodes, id) else { return 0 }
        nodes[((id as usize) - 1) * 6 + 3]
    }

    /// Returns `nextSibling` node ID (`0` = none).
    pub static fun nextSibling(_ nodes: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        guard SExprArena.isValid(nodes, id) else { return 0 }
        nodes[((id as usize) - 1) * 6 + 4]
    }

    /// Updates `spanEnd` of `id`.
    pub static fun setSpanEnd(nodes: inout Span<u32>, _ id: u32, end: u32)
    spec { effects no_alloc, no_recursion } {
        guard SExprArena.isValid(nodes, id) else { return }
        nodes[((id as usize) - 1) * 6 + 2] = end
    }

    /// Updates `kind` of `id` while preserving flags.
    pub static fun setKind(nodes: inout Span<u32>, _ id: u32, kind: u32)
    spec { effects no_alloc, no_recursion } {
        guard SExprArena.isValid(nodes, id) else { return }
        let base: usize = ((id as usize) - 1) * 6
        nodes[base] = (nodes[base] & 0xFFFF_FF00) | (kind & 0xFF)
    }

    /// Sets `firstChild` of `parent` to `child`.
    pub static fun setFirstChild(nodes: inout Span<u32>, parent: u32, child: u32)
    spec { effects no_alloc, no_recursion } {
        guard SExprArena.isValid(nodes, parent) else { return }
        nodes[((parent as usize) - 1) * 6 + 3] = child
    }

    /// Sets `nextSibling` of `prev` to `next`.
    pub static fun setNextSibling(nodes: inout Span<u32>, prev: u32, next: u32)
    spec { effects no_alloc, no_recursion } {
        guard SExprArena.isValid(nodes, prev) else { return }
        nodes[((prev as usize) - 1) * 6 + 4] = next
    }

    /// Counts direct children of `parent` (bounded to `65_536` steps).
    pub static fun childCount(_ nodes: Span<u32>, _ parent: u32) -> usize
    spec { effects no_alloc, no_recursion } {
        var cur: u32 = SExprArena.firstChild(nodes, parent)
        var n: usize = 0
        for _ in 0..65_536 {
            if cur == 0 { break }
            n += 1
            cur = SExprArena.nextSibling(nodes, cur)
        }
        n
    }

    /// Returns the `index`-th direct child of `parent` (`0` if out of range).
    pub static fun childAt(_ nodes: Span<u32>, _ parent: u32, index: usize) -> u32
    spec { effects no_alloc, no_recursion; requires index <= 65_535 } {
        var cur: u32 = SExprArena.firstChild(nodes, parent)
        for i in 0..65_536 {
            if cur == 0 || i == index { return cur }
            cur = SExprArena.nextSibling(nodes, cur)
        }
        0
    }

    /// Returns `true` iff `src[start..end)` equals ASCII literal `lit`.
    pub static fun spanEquals(_ src: Span<u8>, start: usize, end: usize, _ lit: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires start <= end && end <= src.count } {
        guard (end - start) == lit.count else { return false }
        for i in 0..lit.count {
            if src[start + i] != lit[i] { return false }
        }
        true
    }

    /// Validates that `bytes[0..len)` contains NO NUL (`0x00`) or ASCII control characters (`< 0x20` or `0x7F`),
    /// closing SBPL/Lisp control-byte injection vectors (`SH-C16`).
    pub static fun isSafeSbplText(_ bytes: Span<u8>, length len: usize) -> bool
    spec { effects no_alloc, no_recursion; requires len <= bytes.count && len <= 1_000_000 } {
        for i in 0..len {
            let b: u8 = bytes[i]
            if b < 0x20 || b == 0x7F { return false }
        }
        true
    }
}

test "SExprArena allocates packed nodes, links sibling chains, and validates SBPL-safe text" {
    var nodes = Span<u32>(stack: 60)
    var count = Span<usize>(stack: 1)
    let listId: u32 = SExprArena.alloc(&nodes, &count, kind: SExprKind.list, flags: 0, start: 0, end: 12)
    let c0: u32 = SExprArena.alloc(&nodes, &count, kind: SExprKind.symbol, flags: 0, start: 1, end: 6)
    let c1: u32 = SExprArena.alloc(&nodes, &count, kind: SExprKind.integer, flags: 0, start: 7, end: 11)
    SExprArena.setFirstChild(&nodes, parent: listId, child: c0)
    SExprArena.setNextSibling(&nodes, prev: c0, next: c1)
    expect(count[0] == 3 && SExprArena.childCount(nodes, listId) == 2)
    expect(SExprArena.childAt(nodes, listId, index: 0) == c0 && SExprArena.childAt(nodes, listId, index: 1) == c1)
    expect(SExprArena.isSafeSbplText(b"/private/tmp/al", length: 15))
    var bad = Span<u8>(stack: 4)
    bad[0] = 'a'
    bad[1] = '\n'
    bad[2] = 'b'
    expect(!SExprArena.isSafeSbplText(bad, length: 3))
}
