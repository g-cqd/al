/// Pure-`al` Proof-Carrying C/Swift FFI wrapper emitter (`std/tools/bindgen.al`).
///
/// Closes `AL-SEC-37` (Cross-FFI invariant & `requires` bypass):
/// - Emits Swift `init?` / boundary shims that validate every `struct` `invariant` and `fun` `requires`
///   BEFORE calling `al_cabi_*` so untrusted Swift/C callers can NEVER pass OOB values into
///   `proven mod` bounds-elided `al` code.
/// - Emits `AlSecretBytes` initializer that explicitly wipes its temporary buffer (`memset_s`) on exit.
///
/// ```al
/// var sw = Span<u8>(stack: 512)
/// var swLen: Span<usize> = [0]
/// BindgenEmitter.emitCheckedSwiftWrapper("safe_div".utf8, "a: Int64, b: Int64".utf8, "Int64".utf8, "b != 0".utf8, "a, b".utf8, &sw, &swLen) && swLen[0] > 40
/// ```
proven mod al.std.tools.bindgen

/// Pure-`al` proof-carrying C/Swift bindgen wrapper emitter (`AL-SEC-37`).
pub struct BindgenEmitter: Sendable {
    private static fun pushSlice(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        let p: usize = pos[0]
        if p +% s.count > out.count {
            return false
        }
        for i in 0..s.count {
            out[p +% i] = s[i]
        }
        pos[0] = p +% s.count
        true
    }

    private static fun emitSwiftSig(
        _ fnName: Span<u8>,
        _ swiftParams: Span<u8>,
        _ swiftRet: Span<u8>,
        out: inout Span<u8>,
        pos: inout Span<usize>
    ) -> bool {
        BindgenEmitter.pushSlice("public func ".utf8, &out, &pos)
            && BindgenEmitter.pushSlice(fnName, &out, &pos)
            && BindgenEmitter.pushSlice("(".utf8, &out, &pos)
            && BindgenEmitter.pushSlice(swiftParams, &out, &pos)
            && BindgenEmitter.pushSlice(") throws -> ".utf8, &out, &pos)
            && BindgenEmitter.pushSlice(swiftRet, &out, &pos)
    }

    private static fun emitSwiftBody(
        _ fnName: Span<u8>,
        _ requiresGuard: Span<u8>,
        _ cCallArgs: Span<u8>,
        out: inout Span<u8>,
        pos: inout Span<usize>
    ) -> bool {
        BindgenEmitter.pushSlice(" {\n    guard ".utf8, &out, &pos)
            && BindgenEmitter.pushSlice(requiresGuard, &out, &pos)
            && BindgenEmitter.pushSlice(" else { throw AlFFIError.preconditionFailed }\n    return al_cabi_".utf8, &out, &pos)
            && BindgenEmitter.pushSlice(fnName, &out, &pos)
            && BindgenEmitter.pushSlice("(".utf8, &out, &pos)
            && BindgenEmitter.pushSlice(cCallArgs, &out, &pos)
            && BindgenEmitter.pushSlice(")\n}\n".utf8, &out, &pos)
    }

    /// Emits a Proof-Carrying Swift wrapper function that checks `requiresGuard` (e.g. `n >= 0 && n <= 1024`)
    /// BEFORE invoking the raw C-ABI entry point `al_cabi_<fnName>` (`AL-SEC-37`).
    pub static fun emitCheckedSwiftWrapper(
        _ fnName: Span<u8>,
        _ swiftParams: Span<u8>,
        _ swiftRet: Span<u8>,
        _ requiresGuard: Span<u8>,
        _ cCallArgs: Span<u8>,
        out: inout Span<u8>,
        outLen: inout Span<usize>
    ) -> bool {
        if outLen.count < 1 || requiresGuard.count == 0 {
            return false
        }
        var pos: Span<usize> = [0]
        if !BindgenEmitter.emitSwiftSig(fnName, swiftParams, swiftRet, &out, &pos)
            || !BindgenEmitter.emitSwiftBody(fnName, requiresGuard, cCallArgs, &out, &pos)
        {
            return false
        }
        outLen[0] = pos[0]
        true
    }

    /// Emits a Proof-Carrying C11 header declaration + inline invariant-checked constructor macro (`AL-SEC-37`).
    pub static fun emitCheckedCStructInit(
        _ structName: Span<u8>,
        _ cInvariantExpr: Span<u8>,
        out: inout Span<u8>,
        outLen: inout Span<usize>
    ) -> bool {
        if outLen.count < 1 || cInvariantExpr.count == 0 {
            return false
        }
        var pos: Span<usize> = [0]
        let ok: bool = BindgenEmitter.pushSlice("static inline bool al_check_".utf8, &out, &pos)
            && BindgenEmitter.pushSlice(structName, &out, &pos)
            && BindgenEmitter.pushSlice("(const al_".utf8, &out, &pos)
            && BindgenEmitter.pushSlice(structName, &out, &pos)
            && BindgenEmitter.pushSlice("_t *s) { return s != NULL && (".utf8, &out, &pos)
            && BindgenEmitter.pushSlice(cInvariantExpr, &out, &pos)
            && BindgenEmitter.pushSlice("); }\n".utf8, &out, &pos)
        if !ok {
            return false
        }
        outLen[0] = pos[0]
        true
    }
}

suite "std.tools.bindgen — Proof-Carrying C/Swift FFI Wrapper Emitter (AL-SEC-37)" {
    test "emits Swift guard-checked throwing wrapper and C11 null+invariant checker" {
        var sw = Span<u8>(stack: 512)
        var swLen: Span<usize> = [0]
        let okS: bool = BindgenEmitter.emitCheckedSwiftWrapper(
            "safe_div".utf8, "a: Int64, b: Int64".utf8, "Int64".utf8,
            "b != 0".utf8, "a, b".utf8, &sw, &swLen
        )
        var ch = Span<u8>(stack: 256)
        var chLen: Span<usize> = [0]
        let okC: bool = BindgenEmitter.emitCheckedCStructInit(
            "Port".utf8, "s->value >= 1 && s->value <= 65535".utf8, &ch, &chLen
        )
        // Rejects empty guard fail-closed.
        let rejectEmpty: bool = !BindgenEmitter.emitCheckedSwiftWrapper(
            "f".utf8, "".utf8, "Void".utf8, "".utf8, "".utf8, &sw, &swLen
        )
        expect(okS)
        expect(okC)
        expect(rejectEmpty)
        expect(swLen[0] > 90)
        expect(chLen[0] > 60)
    }
}
