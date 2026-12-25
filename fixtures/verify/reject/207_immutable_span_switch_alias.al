// Reject: aliasing an immutable `Span` into a mutable `var` `Span` via a `switch` expression
// must be caught by `OwnershipStack` via unified `AstExprWalk.valueFlowChildren`.
mod fixtures.verify.reject.immutable_span_switch_alias

pub fun mutateViaSwitch(_ src: Span<u8>, pick: bool) -> u8 {
    var scratch = Span<u8>(stack: 4)
    var alias: Span<u8> = switch pick {
        case true { src }
        default { scratch }
    }
    alias[0] = 42
    alias[0]
}
