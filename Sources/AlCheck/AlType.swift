/// Resolved semantic type in `al-0`.
public indirect enum AlType: Sendable, Equatable, Hashable {
    case void
    case bool
    case u8, u16, u32, u64, usize, u128
    case i32, i64, i128
    case f32, f64
    case span(AlType)
    case simd(lanes: Int, elem: AlType)
    case secret(AlType)
    case untrusted(AlType)
    case linear(String)
    case structType(String)
    case enumType(String)
    case fnType(params: [AlType], returnType: AlType)

    public var isSecret: Bool {
        switch self {
            case .secret: return true
            case .untrusted(let inner): return inner.isSecret
            default: return false
        }
    }

    public var isUntrusted: Bool {
        switch self {
            case .untrusted: return true
            case .secret(let inner): return inner.isUntrusted
            default: return false
        }
    }

    public var isLinear: Bool {
        if case .linear = self { return true }
        return false
    }

    /// Two-bit IFC security mask (`bit 0 = secret`, `bit 1 = untrusted`) proven by `AlCheckContracts`.
    public var securityMask: UInt8 {
        AlCheckContracts.encodeSecurityMask(isSecret: isSecret, isUntrusted: isUntrusted)
    }

    /// Non-interference security flow check `self ⊑ target` proven by `AlCheckContracts.securityCanFlowTo`.
    public func canFlowSecurity(to target: AlType) -> Bool {
        AlCheckContracts.securityCanFlowTo(source: securityMask, target: target.securityMask)
    }

    /// Strips the integrity taint qualifier (`untrusted`) while preserving confidentiality (`secret`).
    public var unwrappedUntrusted: AlType {
        switch self {
            case .untrusted(let inner): return inner.unwrappedUntrusted
            case .secret(let inner): return .secret(inner.unwrappedUntrusted)
            default: return self
        }
    }

    public var unwrappedSecret: AlType {
        switch self {
            case .secret(let inner), .untrusted(let inner): return inner.unwrappedSecret
            default: return self
        }
    }

    public var isSignedInt: Bool {
        switch unwrappedSecret {
            case .i32, .i64, .i128: return true
            default: return false
        }
    }

    public var isUnsignedInt: Bool {
        switch unwrappedSecret {
            case .u8, .u16, .u32, .u64, .usize, .u128: return true
            default: return false
        }
    }

    public var isInt: Bool { isSignedInt || isUnsignedInt }

    /// Returns `true` iff every value of `self` is exactly representable in `target`
    /// without truncation, sign flip, or precision loss (`u8 -> u16/u32/u64/usize/i32/i64`, `f32 -> f64`).
    public func canLosslesslyWiden(to target: AlType) -> Bool {
        let s = unwrappedSecret
        let t = target.unwrappedSecret
        if s == t { return true }
        if s == .f32 && t == .f64 { return true }
        guard let sw = s.portableBitWidth, let tw = t.portableBitWidth, s.isInt, t.isInt else { return false }
        if s.isSignedInt == t.isSignedInt { return sw <= tw }
        if !s.isSignedInt && t.isSignedInt { return sw < tw }
        return false
    }

    /// Active target pointer / `usize` bit width (`64` on 64-bit targets, `32` on `--target wasm32`).
    @TaskLocal public static var activePointerBits: Int = 64

    /// Target-aware ABI bit width for formal verification (`usize` matches 32-bit on `wasm32`, 64-bit on arm64/x86_64).
    public var portableBitWidth: Int? {
        switch unwrappedSecret {
            case .u8: return 8
            case .u16: return 16
            case .u32, .i32: return 32
            case .u64, .i64: return 64
            case .usize: return AlType.activePointerBits
            case .u128, .i128: return 128
            default: return nil
        }
    }
}
