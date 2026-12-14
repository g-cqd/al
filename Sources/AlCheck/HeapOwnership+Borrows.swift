internal import AlParse

/// Borrows: locals that may refer into an owned heap buffer (a slice of it, a local struct holding a slice, a
/// ternary or block yielding either). Using a borrow after its buffer may be freed is a use after free.
extension HeapOwnership {
    /// Members that read a span's metadata, not its memory: they do not borrow.
    static let metadataMembers: Set<String> = ["count", "len", "isEmpty"]

    /// Owned buffers `expr` may refer into, directly or through other borrows.
    func derivedOwners(_ expr: Expr) -> Set<String> {
        switch expr {
            case .ident(let n):
                return isTracked(n) ? [n] : borrows[n] ?? []
            case .slice(let base, _, _, _):
                return derivedOwners(base)
            case .member(let base, let field):
                return Self.metadataMembers.contains(field) ? [] : derivedOwners(base)
            case .ifExpr(_, let thenB, let elseB):
                return blockOwners(thenB).union(elseB.map(blockOwners) ?? [])
            case .switchExpr(_, let arms):
                return arms.reduce(into: []) { $0.formUnion(blockOwners($1.body)) }
            case .block(let b):
                return blockOwners(b)
            case .mutExpr(let inner), .moveExpr(let inner), .cast(let inner, _), .tryExpr(let inner),
                .awaitExpr(let inner):
                return derivedOwners(inner)
            case .call(.ident(let callee), _, let args) where callee.first?.isUppercase == true:
                // A struct constructor (`View(s: buf[0..4])`) holds whatever its arguments refer into.
                return args.reduce(into: []) { $0.formUnion(derivedOwners($1.value)) }
            case .contextualInit(let args):
                return args.reduce(into: []) { $0.formUnion(derivedOwners($1.value)) }
            default:
                return []
        }
    }

    private func blockOwners(_ b: BlockExpr) -> Set<String> {
        b.trailingExpr.map(derivedOwners) ?? []
    }

    /// A new binding's borrows; the previous entry of that name is restored when the scope ends.
    mutating func recordBorrows(binding name: String, value: Expr, extra: Set<String> = []) {
        let owners = derivedOwners(value).union(extra)
        if !scopes.isEmpty, !scopes[scopes.count - 1].savedBorrows.contains(where: { $0.name == name }) {
            scopes[scopes.count - 1].savedBorrows.append((name, borrows[name]))
        }
        borrows[name] = owners.isEmpty ? nil : owners
    }

    /// An assignment adds borrows and never removes them: an earlier one may still hold on another path.
    mutating func addBorrows(assigning target: String, value: Expr, extra: Set<String> = []) {
        let owners = derivedOwners(value).union(extra)
        guard !owners.isEmpty else { return }
        borrows[target, default: []].formUnion(owners)
    }

    /// The first owner of `name`'s borrows that may already be freed.
    func freedOwner(borrowedBy name: String) -> String? {
        guard let owners = borrows[name] else { return nil }
        return owners.sorted()
            .first { owner in
                guard isTracked(owner), let state = status[owner] else { return false }
                return !AlCheckContracts.heapStateAllowsUse(Self.statusMask(for: state))
            }
    }

    mutating func restoreBorrows(of scope: Scope) {
        for saved in scope.savedBorrows.reversed() { borrows[saved.name] = saved.previous }
    }
}
