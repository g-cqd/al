/// Flat binding table for the self-hosted AX-3 axiom evaluator: `[count, ctxStruct, (key, value)...]`.
///
/// A scalar binds `hash(name)`; a record (a `Self`-typed value) binds one entry per field under
/// `fieldKey(hash(name), hash(field))`. `env[1]` is the conforming struct whose fields and methods are in scope.
mod bootstrap.verify.axiom_env

use bootstrap.ast.arena
use bootstrap.lexer.token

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
        let n: usize = env[0] as usize
        let hu: u64 = h as u64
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
        let sNode: u32 = env[1] as u32
        if sNode == 0 {
            return false
        }
        let mOff: usize = AstArena.nodeA(ast, sNode) as usize
        let mCnt: usize = AstArena.nodeB(ast, sNode) as usize
        var tmp: Span<u64> = Span<u64>(stack: 1)
        var copied: bool = false
        for j in 0..mCnt {
            if mOff +% j >= extra.count {
                break
            }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.fieldDeclaration() {
                let fh: u32 = AxiomEnv.hashTok(src, tokens, ti: AstArena.nodeToken(ast, m))
                if AxiomEnv.lookup(env, h: AxiomEnv.fieldKey(v: from, f: fh), inout tmp) {
                    AxiomEnv.push(inout dst, h: AxiomEnv.fieldKey(v: to, f: fh), v: tmp[0])
                    copied = true
                }
            }
        }
        copied
    }
}
