/// `al.std.tools.bindgen_emit` — Zero-allocation C11 header (`.h`) and Swift 6 FFI bridge
/// emitter (`proven`, `no_alloc`, `no_recursion`) translating `al` ABI function signatures
/// (`u8..u64`, `i8..i64`, `f32`, `f64`, `bool`, `Span<u8>`, `void`) into exact C11 prototypes
/// and `@_silgen_name` Swift 6 bindings (Priority #2 `al bindgen` foundation).
///
/// ```al
/// let name: Span<u8> = "al_hash"
/// let params: Span<u8> = [BindgenType.u64Ty]
/// var out = Span<u8>(stack: 128)
/// ABIBindgenEmitter.emitCPrototype(name, nameLen: name.count, retType: BindgenType.u32Ty, params, paramCount: 1, &out) > 20
/// ```
proven mod al.std.tools.bindgen_emit

/// Canonical ABI primitive type codes supported by `ABIBindgenEmitter`.
pub struct BindgenType: Sendable {
    /// `void` (`0`).
    pub static let voidTy: u8 = 0
    /// `bool` (`1`).
    pub static let boolTy: u8 = 1
    /// `u8` / `uint8_t` / `UInt8` (`2`).
    pub static let u8Ty: u8 = 2
    /// `u32` / `uint32_t` / `UInt32` (`3`).
    pub static let u32Ty: u8 = 3
    /// `u64` / `uint64_t` / `UInt64` (`4`).
    pub static let u64Ty: u8 = 4
    /// `i32` / `int32_t` / `Int32` (`5`).
    pub static let i32Ty: u8 = 5
    /// `i64` / `int64_t` / `Int64` (`6`).
    pub static let i64Ty: u8 = 6
    /// `f32` / `float` / `Float` (`7`).
    pub static let f32Ty: u8 = 7
    /// `f64` / `double` / `Double` (`8`).
    pub static let f64Ty: u8 = 8
    /// `Span<u8>` / `al_span_u8` / `AlSpanU8` (`9`).
    pub static let spanU8Ty: u8 = 9
}

/// Zero-allocation C11 & Swift 6 FFI declaration generator (`proven`, `no_alloc`, `no_recursion`).
pub struct ABIBindgenEmitter: Sendable {
    /// Appends one byte into `out`, marking `st[1] = 1` on capacity overflow.
    private static fun putB(out: inout Span<u8>, st: inout Span<usize>, _ b: u8)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2
    } {
        if st[1] != 0 || st[0] >= out.count {
            st[1] = 1
            return
        }
        let p: usize = st[0]
        out[p] = b
        st[0] = p +% 1
    }

    /// Appends `src[0..len)` into `out`.
    private static fun putRaw(out: inout Span<u8>, st: inout Span<usize>, _ src: Span<u8>, len: usize)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2 && len <= src.count && len <= 1024
    } {
        for i in 0..len {
            ABIBindgenEmitter.putB(&out, &st, src[i])
        }
    }

    /// Writes the C11 ABI type name for `tyCode` into `out`.
    private static fun putCType(out: inout Span<u8>, st: inout Span<usize>, _ tyCode: u8)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2
    } {
        switch tyCode {
            case 0 { ABIBindgenEmitter.putRaw(&out, &st, "void", len: 4) }
            case 1 { ABIBindgenEmitter.putRaw(&out, &st, "bool", len: 4) }
            case 2 { ABIBindgenEmitter.putRaw(&out, &st, "uint8_t", len: 7) }
            case 3 { ABIBindgenEmitter.putRaw(&out, &st, "uint32_t", len: 8) }
            case 4 { ABIBindgenEmitter.putRaw(&out, &st, "uint64_t", len: 8) }
            case 5 { ABIBindgenEmitter.putRaw(&out, &st, "int32_t", len: 7) }
            case 6 { ABIBindgenEmitter.putRaw(&out, &st, "int64_t", len: 7) }
            case 7 { ABIBindgenEmitter.putRaw(&out, &st, "float", len: 5) }
            case 8 { ABIBindgenEmitter.putRaw(&out, &st, "double", len: 6) }
            case 9 { ABIBindgenEmitter.putRaw(&out, &st, "al_span_u8", len: 10) }
            default { ABIBindgenEmitter.putRaw(&out, &st, "uint64_t", len: 8) }
        }
    }

    /// Writes the Swift 6 ABI type name for `tyCode` into `out`.
    private static fun putSwiftType(out: inout Span<u8>, st: inout Span<usize>, _ tyCode: u8)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2
    } {
        switch tyCode {
            case 0 { ABIBindgenEmitter.putRaw(&out, &st, "Void", len: 4) }
            case 1 { ABIBindgenEmitter.putRaw(&out, &st, "Bool", len: 4) }
            case 2 { ABIBindgenEmitter.putRaw(&out, &st, "UInt8", len: 5) }
            case 3 { ABIBindgenEmitter.putRaw(&out, &st, "UInt32", len: 6) }
            case 4 { ABIBindgenEmitter.putRaw(&out, &st, "UInt64", len: 6) }
            case 5 { ABIBindgenEmitter.putRaw(&out, &st, "Int32", len: 5) }
            case 6 { ABIBindgenEmitter.putRaw(&out, &st, "Int64", len: 5) }
            case 7 { ABIBindgenEmitter.putRaw(&out, &st, "Float", len: 5) }
            case 8 { ABIBindgenEmitter.putRaw(&out, &st, "Double", len: 6) }
            case 9 { ABIBindgenEmitter.putRaw(&out, &st, "AlSpanU8", len: 8) }
            default { ABIBindgenEmitter.putRaw(&out, &st, "UInt64", len: 6) }
        }
    }

    /// Emits a C11 prototype `<ret> <fnName>(<p0> a0, ...);\n` into `out` and returns bytes written (`0` on overflow).
    pub static fun emitCPrototype(
        _ fnName: Span<u8>,
        nameLen: usize,
        retType: u8,
        _ paramTypes: Span<u8>,
        paramCount: usize,
        out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nameLen <= fnName.count && nameLen <= 128 && paramCount <= paramTypes.count && paramCount <= 8
        ensures result <= out.count
    } {
        var st = Span<usize>(stack: 2)
        st[0] = 0
        st[1] = 0
        ABIBindgenEmitter.putCType(&out, &st, retType)
        ABIBindgenEmitter.putB(&out, &st, ' ')
        ABIBindgenEmitter.putRaw(&out, &st, fnName, len: nameLen)
        ABIBindgenEmitter.putB(&out, &st, '(')
        if paramCount == 0 {
            ABIBindgenEmitter.putRaw(&out, &st, "void", len: 4)
        } else {
            for i in 0..paramCount {
                if i > 0 {
                    ABIBindgenEmitter.putRaw(&out, &st, ", ", len: 2)
                }
                ABIBindgenEmitter.putCType(&out, &st, paramTypes[i])
                ABIBindgenEmitter.putRaw(&out, &st, " a", len: 2)
                ABIBindgenEmitter.putB(&out, &st, ('0' as u8) +% (i as u8))
            }
        }
        ABIBindgenEmitter.putRaw(&out, &st, ");\n", len: 3)
        st[1] == 0 && st[0] <= out.count ? st[0] : 0
    }

    /// Emits a Swift 6 `@_silgen_name("<fnName>") public func <fnName>(_ a0: <T0>, ...) -> <Ret>\n` declaration.
    pub static fun emitSwiftBridge(
        _ fnName: Span<u8>,
        nameLen: usize,
        retType: u8,
        _ paramTypes: Span<u8>,
        paramCount: usize,
        out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nameLen <= fnName.count && nameLen <= 128 && paramCount <= paramTypes.count && paramCount <= 8
        ensures result <= out.count
    } {
        var st = Span<usize>(stack: 2)
        st[0] = 0
        st[1] = 0
        let attrPre: Span<u8> = #"@_silgen_name(""#
        let attrMid: Span<u8> = #"")"#
        let pubFn: Span<u8> = "public func "
        ABIBindgenEmitter.putRaw(&out, &st, attrPre, len: attrPre.count)
        ABIBindgenEmitter.putRaw(&out, &st, fnName, len: nameLen)
        ABIBindgenEmitter.putRaw(&out, &st, attrMid, len: attrMid.count)
        ABIBindgenEmitter.putB(&out, &st, '\n')
        ABIBindgenEmitter.putRaw(&out, &st, pubFn, len: pubFn.count)
        ABIBindgenEmitter.putRaw(&out, &st, fnName, len: nameLen)
        ABIBindgenEmitter.putB(&out, &st, '(')
        for i in 0..paramCount {
            if i > 0 {
                ABIBindgenEmitter.putRaw(&out, &st, ", ", len: 2)
            }
            ABIBindgenEmitter.putRaw(&out, &st, "_ a", len: 3)
            ABIBindgenEmitter.putB(&out, &st, ('0' as u8) +% (i as u8))
            ABIBindgenEmitter.putRaw(&out, &st, ": ", len: 2)
            ABIBindgenEmitter.putSwiftType(&out, &st, paramTypes[i])
        }
        ABIBindgenEmitter.putRaw(&out, &st, ") -> ", len: 5)
        ABIBindgenEmitter.putSwiftType(&out, &st, retType)
        ABIBindgenEmitter.putB(&out, &st, '\n')
        st[1] == 0 && st[0] <= out.count ? st[0] : 0
    }
}

suite "al.std.tools.bindgen_emit — C11 & Swift 6 FFI Bridge Emitter" {
    test "emits exact C11 header prototype and Swift 6 @_silgen_name bridge declaration" {
        let name: Span<u8> = "al_sha256_hash"
        let params: Span<u8> = [BindgenType.spanU8Ty, BindgenType.u64Ty]
        var cOut = Span<u8>(stack: 128)
        let cLen: usize = ABIBindgenEmitter.emitCPrototype(name, nameLen: name.count, retType: BindgenType.u32Ty, params, paramCount: 2, &cOut)
        let cExp: Span<u8> = "uint32_t al_sha256_hash(al_span_u8 a0, uint64_t a1);\n"
        expect(cLen == cExp.count)
        var cSame: bool = true
        for i in 0..cExp.count {
            if cOut[i] != cExp[i] {
                cSame = false
            }
        }
        expect(cSame)

        var swOut = Span<u8>(stack: 256)
        let swLen: usize = ABIBindgenEmitter.emitSwiftBridge(name, nameLen: name.count, retType: BindgenType.u32Ty, params, paramCount: 2, &swOut)
        let swExp: Span<u8> = "@_silgen_name(\"al_sha256_hash\")\npublic func al_sha256_hash(_ a0: AlSpanU8, _ a1: UInt64) -> UInt32\n"
        expect(swLen == swExp.count)
    }
}
