internal import AlParse

extension Checker {
    /// `x.name(...)` where `name` is a computed property of `x`'s type (and no method of that name exists) is an error,
    /// not a silent call to nothing. Returns the property's type to keep later diagnostics quiet.
    static func rejectPropertyCall(
        _ receiverType: AlType?,
        _ name: String,
        ctx: inout FunctionContext
    ) -> AlType? {
        guard let receiverType else { return nil }
        let owner: String
        if let structOwner = structTypeName(receiverType) {
            owner = structOwner
        } else if case .enumType(let enumOwner) = receiverType.unwrappedSecret {
            owner = enumOwner
        } else {
            return nil
        }
        guard ctx.fnSigs["\(owner).\(name)"] == nil else { return nil }
        let getter = ctx.fnSigs["\(owner).__get_\(name)"]
        guard getter != nil || ctx.fnSigs["\(owner).__set_\(name)"] != nil else { return nil }
        ctx.error("'\(name)' is a property of '\(owner)', not a method: write '.\(name)' without '()'")
        return getter?.returnType ?? .void
    }
}
