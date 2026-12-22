/// Flat binding table for the self-hosted AX-3 axiom evaluator: `[count, ctxStruct, (key, value)...]`.
///
/// A scalar binds `hash(name)`; a record (a `Self`-typed value) binds one entry per field under
/// `fieldKey(hash(name), hash(field))`. `env[1]` is the conforming struct whose fields and methods are in scope.
proven mod compiler.verify.axiom_env

use compiler.ast.arena
use compiler.lexer.token

/// Binding-table primitives shared by `AxiomVerifier` and `ProtocolAxiomVerifier` (AX-3).
pub struct AxiomEnv {
    /// FNV-1a hash of token `ti`.
    pub static fun hashTok(_ src: Span<u8>, _ tokens: Span<u64>, ti: u32) -> u32 {
        if (ti as usize) >= tokens.count {
            return 0
        }
        let t: u64 = tokens[ti as usize]
        let off: usize = tokenOffset(t)
        let len: usize = tokenLength(t)
        var h: u32 = 2166136261
        for i in 0..len {
            if off +% i < src.count {
                h = (h ^ (src[off +% i] as u32)) *% 16777619
            }
        }
        h
    }

    /// Key of field `f` of record variable `v`.
    pub static fun fieldKey(v: u32, f: u32) -> u32 {
        ((v *% 0x0100_0193) ^ (f >> 1) ^ 0x9E37_79B9) | 0x8000_0000
    }

    pub static fun lookup(_ env: Span<u64>, h: u32, out: inout Span<u64>) -> bool {
        let n = env[0] as usize
        let hu = h as u64
        for i in 0..n {
            let b: usize = 2 +% (i *% 2)
            if b +% 1 < env.count && env[b] == hu {
                out[0] = env[b +% 1]
                return true
            }
        }
        false
    }

    pub static fun push(env: inout Span<u64>, h: u32, v: u64) {
        let slot: usize = 2 +% ((env[0] as usize) *% 2)
        if slot +% 1 < env.count {
            env[slot] = h as u64
            env[slot +% 1] = v
            env[0] = env[0] +% 1
        }
    }

    /// Copies every field of record `from` (in `env`) to record `to` (in `dst`), using the fields of the
    /// context struct `env[1]`. Returns `false` when `from` is not a bound record.
    pub static fun copyRecord(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        from: u32, to: u32, _ env: Span<u64>, dst: inout Span<u64>
    ) -> bool {
        let sNode = env[1] as u32
        if sNode == 0 {
            return false
        }
        let mOff = AstArena.nodeA(ast, sNode) as usize
        let mCnt = AstArena.nodeB(ast, sNode) as usize
        var tmp = Span<u64>(stack: 1)
        var copied = false
        for j in 0..mCnt {
            if mOff +% j >= extra.count {
                break
            }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.fieldDeclaration() {
                let fh: u32 = AxiomEnv.hashTok(src, tokens, ti: AstArena.nodeToken(ast, m))
                if AxiomEnv.lookup(env, h: AxiomEnv.fieldKey(v: from, f: fh), &tmp) {
                    AxiomEnv.push(&dst, h: AxiomEnv.fieldKey(v: to, f: fh), v: tmp[0])
                    copied = true
                }
            }
        }
        copied
    }
}

test "AxiomEnv pushes/looks up bindings and creates high-bit-tagged distinct field keys" {
    var env = Span<u64>(stack: 16)
    env[0] = 0
    env[1] = 0
    AxiomEnv.push(&env, h: 101, v: 42)
    AxiomEnv.push(&env, h: 202, v: 99)
    var out = Span<u64>(stack: 1)
    expect(AxiomEnv.lookup(env, h: 101, &out) && out[0] == 42)
    expect(AxiomEnv.lookup(env, h: 202, &out) && out[0] == 99)
    expect(!AxiomEnv.lookup(env, h: 303, &out))
    let fk1: u32 = AxiomEnv.fieldKey(v: 10, f: 1)
    let fk2: u32 = AxiomEnv.fieldKey(v: 10, f: 2)
    expect((fk1 & 0x8000_0000) != 0 && fk1 != fk2)
}
