/// Resolved semantic type in `al-0`.
public indirect enum AlType: Sendable, Equatable, Hashable {
    case void
    case bool
    case u8, u16, u32, u64, usize
    case i32, i64
    case f32, f64
    case span(AlType)
    case simd(lanes: Int, elem: AlType)
    case secret(AlType)
    case linear(String)
    case structType(String)
    case enumType(String)
    case fnType(params: [AlType], returnType: AlType)

    public var isSecret: Bool {
        if case .secret = self { return true }
        return false
    }

    public var isLinear: Bool {
        if case .linear = self { return true }
        return false
    }

    public var unwrappedSecret: AlType {
        if case .secret(let inner) = self { return inner }
        return self
    }

    public var isSignedInt: Bool {
        switch unwrappedSecret {
            case .i32, .i64: return true
            default: return false
        }
    }

    public var isUnsignedInt: Bool {
        switch unwrappedSecret {
            case .u8, .u16, .u32, .u64, .usize: return true
            default: return false
        }
    }

    public var isInt: Bool { isSignedInt || isUnsignedInt }

    /// Portable bit width for verification (`usize` is verified at 32-bit so `wasm32` never overflows).
    public var portableBitWidth: Int? {
        switch unwrappedSecret {
            case .u8: return 8
            case .u16: return 16
            case .u32, .i32, .usize: return 32
            case .u64, .i64: return 64
            default: return nil
        }
    }
}
