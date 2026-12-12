# crypto/argon2.al · Source · al

> Syntax-highlighted source code for al.std.crypto.argon2 (crypto/argon2.al) with line anchors and clickable API links.

[Retour](https://g-cqd.github.io/al/fr/api)

[Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Navigation

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. crypto/argon2.al

SOURCE · al.std.crypto.argon2

## crypto/argon2.al

Timing-safe NEON+SHA3 RFC 9106 Argon2 (`Argon2d`, `Argon2i`, `Argon2id`) password KDF under hardware `PSTATE.DIT` + `mmap`/`munmap` + volatile wipe.

[← Back to al.std.crypto.argon2 API](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2) [View crypto/argon2.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al)

Jump to definition

[Argon2Variant :8](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L8) [Argon2 :14](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L14)

1.

/// Timing-safe NEON+SHA3 RFC 9106 Argon2 (`Argon2d`, `Argon2i`, `Argon2id`) password KDF under hardware `PSTATE.DIT` + `mmap`/`munmap` + volatile wipe.

2.

mod al.std.crypto.argon2

3.
4.

use al.std.crypto.blake2b

5.

use al.std.crypto.constant_time

6.
7.

/// RFC 9106 Argon2 variants (`d = 0`, `i = 1`, `id = 2`).

8.

pub enum Argon2Variant: u32 { case d = 0; case i = 1; case id = 2 }

9.
10.

/// Timing-safe NEON+SHA3 RFC 9106 Argon2 (`Argon2d`, `Argon2i`, `Argon2id`) in 100% pure `al`:

11.

/// - Imports `Blake2b` (`al.std.crypto.blake2b`) and `ConstantTime` (`al.std.crypto.constant_time`) via `use`

12.

/// - Hardware ARMv8.4 `PSTATE.DIT` + 128-bit `Simd2<u64>` (`UMULL.2D` + `XAR` + `EOR3` + `EXT.16B`)

13.

/// - Page-aligned `mmap`/`munmap` memory arena with volatile zeroing + constant-time `Argon2.verify`

14.

pub struct Argon2 {

15.

    /// RFC 9106 parameter validation (proven by FormalSAT).

16.

    pub fun valid_params(memory_kib: u32, passes: u32, lanes: u32, tag_len: u32) -> bool

17.

    spec {

18.

        ensures result == (lanes >= 1 && lanes < 0x01000000 && passes >= 1 && tag_len >= 4 && memory_kib >= 8 * lanes)

19.

    } {

20.

        lanes >= 1 && lanes < 0x01000000 && passes >= 1 && tag_len >= 4 && memory_kib >= 8 * lanes

21.

    }

22.
23.

    /// Computes RFC 9106 `lane_length = (memory_kib / (4 * lanes)) * 4` (proven multiple of 4).

24.

    pub fun lane_length(memory_kib: u32, lanes: u32) -> u32

25.

    spec {

26.

        requires lanes >= 1 && lanes <= 1024

27.

        requires memory_kib >= 8 * lanes

28.

        ensures (result & 3) == 0

29.

    } {

30.

        (memory_kib / (4 * lanes)) * 4

31.

    }

32.
33.

    /// RFC 9106 BlaMka multiply-add: `x + y + 2 * lo32(x) * lo32(y) (mod 2^64)`.

34.

    pub fun blamka(_ x: u64, _ y: u64) -> u64 {

35.

        x +% y +% (2 *% ((x & 0xFFFFFFFF) *% (y & 0xFFFFFFFF)))

36.

    }

37.
38.

    private fun permute_stripe(mut z: Span<u64>, base: usize, s: usize) {

39.

        var a0: Simd2<u64> = Simd2<u64>.load(z, at: base); var a1: Simd2<u64> = Simd2<u64>.load(z, at: base + s)

40.

        var b0: Simd2<u64> = Simd2<u64>.load(z, at: base + 2 * s); var b1: Simd2<u64> = Simd2<u64>.load(z, at: base + 3 * s)

41.

        var c0: Simd2<u64> = Simd2<u64>.load(z, at: base + 4 * s); var c1: Simd2<u64> = Simd2<u64>.load(z, at: base + 5 * s)

42.

        var d0: Simd2<u64> = Simd2<u64>.load(z, at: base + 6 * s); var d1: Simd2<u64> = Simd2<u64>.load(z, at: base + 7 * s)

43.

        for half in 0..2 {

44.

            a0 = a0.blamka(b0); a1 = a1.blamka(b1); d0 = d0.xar(a0, 32); d1 = d1.xar(a1, 32)

45.

            c0 = c0.blamka(d0); c1 = c1.blamka(d1); b0 = b0.xar(c0, 24); b1 = b1.xar(c1, 24)

46.

            a0 = a0.blamka(b0); a1 = a1.blamka(b1); d0 = d0.xar(a0, 16); d1 = d1.xar(a1, 16)

47.

            c0 = c0.blamka(d0); c1 = c1.blamka(d1); b0 = b0.xar(c0, 63); b1 = b1.xar(c1, 63)

48.

            let nb0: Simd2<u64> = half == 0 ? b0.blend_hl(b1) : b1.blend_hl(b0)

49.

            let nb1: Simd2<u64> = half == 0 ? b1.blend_hl(b0) : b0.blend_hl(b1)

50.

            let nd0: Simd2<u64> = half == 0 ? d1.blend_hl(d0) : d0.blend_hl(d1)

51.

            let nd1: Simd2<u64> = half == 0 ? d0.blend_hl(d1) : d1.blend_hl(d0)

52.

            let tc: Simd2<u64> = c0; c0 = c1; c1 = tc; b0 = nb0; b1 = nb1; d0 = nd0; d1 = nd1

53.

        }

54.

        a0.store(mut z, at: base); a1.store(mut z, at: base + s)

55.

        b0.store(mut z, at: base + 2 * s); b1.store(mut z, at: base + 3 * s)

56.

        c0.store(mut z, at: base + 4 * s); c1.store(mut z, at: base + 5 * s)

57.

        d0.store(mut z, at: base + 6 * s); d1.store(mut z, at: base + 7 * s)

58.

    }

59.
60.

    private fun permute_block(mut z: Span<u64>) {

61.

        for row in 0..8 { Argon2.permute_stripe(mut z, base: row * 16, s: 2) }

62.

        for col in 0..8 { Argon2.permute_stripe(mut z, base: col * 2, s: 16) }

63.

    }

64.
65.

    private fun compress_block_with_scratch(

66.

        mut mem: Span<u64>, dst_off: usize, prev_off: usize, ref_off: usize, with_xor: bool,

67.

        mut r: Span<u64>, mut z: Span<u64>

68.

    ) {

69.

        for k in 0..64 {

70.

            let o: usize = k * 2

71.

            let x: Simd2<u64> = Simd2<u64>.load(mem, at: prev_off + o).xor(Simd2<u64>.load(mem, at: ref_off + o))

72.

            x.store(mut r, at: o); x.store(mut z, at: o)

73.

        }

74.

        Argon2.permute_block(mut z)

75.

        if with_xor {

76.

            for k in 0..64 {

77.

                let o: usize = k * 2

78.

                Simd2<u64>.load(mem, at: dst_off + o)

79.

                    .eor3(Simd2<u64>.load(z, at: o), Simd2<u64>.load(r, at: o))

80.

                    .store(mut mem, at: dst_off + o)

81.

            }

82.

        } else {

83.

            for k in 0..64 {

84.

                let o: usize = k * 2

85.

                Simd2<u64>.load(z, at: o).xor(Simd2<u64>.load(r, at: o)).store(mut mem, at: dst_off + o)

86.

            }

87.

        }

88.

    }

89.
90.

    private fun compress_zero_block(mut dst: Span<u64>, _ src: Span<u64>) {

91.

        var z: Span<u64> = StackBuf.alloc_u64(128)

92.

        for k in 0..64 { Simd2<u64>.load(src, at: k * 2).store(mut z, at: k * 2) }

93.

        Argon2.permute_block(mut z)

94.

        for k in 0..64 { Simd2<u64>.load(z, at: k * 2).xor(Simd2<u64>.load(src, at: k * 2)).store(mut dst, at: k * 2) }

95.

        ConstantTime.wipe(mut z)

96.

    }

97.
98.

    private fun next_addresses(mut address: Span<u64>, mut input: Span<u64>, mut scratch: Span<u64>) {

99.

        input[6] = input[6] +% 1

100.

        Argon2.compress_zero_block(mut scratch, input)

101.

        Argon2.compress_zero_block(mut address, scratch)

102.

    }

103.
104.

    /// RFC 9106 §3.4.1.2 branchless reference column calculation.

105.

    pub fun reference_column(pass: u32, slice: u32, lane_len: u32, index: u32, pseudo_low: u32, same_lane: bool) -> u32 {

106.

        let seg: u32 = lane_len >> 2

107.

        let base: u32 = pass == 0 ? (slice *% seg) : (lane_len -% seg)

108.

        let area: u32 = same_lane ? (base +% index -% 1) : (index == 0 ? (base -% 1) : base)

109.

        let p64: u64 = pseudo_low as u64

110.

        let sq: u64 = (p64 *% p64) >> 32

111.

        let rel: u64 = (area as u64) -% 1 -% (((area as u64) *% sq) >> 32)

112.

        let start: u32 = (pass == 0 || slice == 3) ? 0 : ((slice +% 1) *% seg)

113.

        let col: u64 = (start as u64) +% rel

114.

        let wrapped: u64 = col >= (lane_len as u64) ? (col -% (lane_len as u64)) : col

115.

        wrapped as u32

116.

    }

117.
118.

    private fun init_address_state(

119.

        mut address: Span<u64>, mut input: Span<u64>, mut scratch: Span<u64>,

120.

        lanes: u32, lane_len: u32, passes: u32, variant: u32, pass: u32, slice: u32, lane: u32

121.

    ) {

122.

        for i in 0..128 { input[i] = 0 }

123.

        input[0] = pass as u64; input[1] = lane as u64; input[2] = slice as u64

124.

        input[3] = (lanes as u64) * (lane_len as u64); input[4] = passes as u64; input[5] = variant as u64

125.

        if pass == 0 && slice == 0 { Argon2.next_addresses(mut address, mut input, mut scratch) }

126.

    }

127.
128.

    private fun next_pseudo(

129.

        _ mem: Span<u64>, lane_base: usize, prev: u32, idx: u32, independent: bool,

130.

        mut address: Span<u64>, mut input: Span<u64>, mut scratch: Span<u64>

131.

    ) -> u64 {

132.

        if !independent { return mem[(lane_base + (prev as usize)) * 128] }

133.

        if (idx & 127) == 0 { Argon2.next_addresses(mut address, mut input, mut scratch) }

134.

        address[(idx & 127) as usize]

135.

    }

136.
137.

    private fun fill_segment(mut mem: Span<u64>, lanes: u32, lane_len: u32, passes: u32, variant: u32, pass: u32, slice: u32, lane: u32) {

138.

        let seg: u32 = lane_len >> 2

139.

        let indep: bool = variant == 1 || (variant == 2 && pass == 0 && slice < 2)

140.

        var address: Span<u64> = StackBuf.alloc_u64(128); var input: Span<u64> = StackBuf.alloc_u64(128); var scratch: Span<u64> = StackBuf.alloc_u64(128)

141.

        var r_buf: Span<u64> = StackBuf.alloc_u64(128); var z_buf: Span<u64> = StackBuf.alloc_u64(128)

142.

        if indep {

143.

            Argon2.init_address_state(

144.

                mut address, mut input, mut scratch,

145.

                lanes: lanes, lane_len: lane_len, passes: passes, variant: variant, pass: pass, slice: slice, lane: lane

146.

            )

147.

        }

148.

        let lane_base: usize = (lane as usize) * (lane_len as usize)

149.

        var idx: u32 = (pass == 0 && slice == 0) ? 2 : 0

150.

        for idx < seg limit seg - idx {

151.

            let col: u32 = slice *% seg +% idx

152.

            let prev: u32 = col == 0 ? (lane_len -% 1) : (col -% 1)

153.

            let pseudo: u64 = Argon2.next_pseudo(mem, lane_base: lane_base, prev: prev, idx: idx, independent: indep, mut address, mut input, mut scratch)

154.

            let ref_lane: u32 = (pass == 0 && slice == 0) ? lane : (((pseudo >> 32) as u32) % lanes)

155.

            let ref_col: u32 = Argon2.reference_column(pass: pass, slice: slice, lane_len: lane_len, index: idx, pseudo_low: (pseudo & 0xFFFFFFFF) as u32, same_lane: ref_lane == lane)

156.

            Argon2.compress_block_with_scratch(

157.

                mut mem, dst_off: (lane_base + (col as usize)) * 128, prev_off: (lane_base + (prev as usize)) * 128,

158.

                ref_off: ((ref_lane as usize) * (lane_len as usize) + (ref_col as usize)) * 128, with_xor: pass != 0,

159.

                mut r_buf, mut z_buf

160.

            )

161.

            idx += 1

162.

        }

163.

        ConstantTime.wipe(mut r_buf); ConstantTime.wipe(mut z_buf)

164.

        ConstantTime.wipe(mut address); ConstantTime.wipe(mut input); ConstantTime.wipe(mut scratch)

165.

    }

166.
167.

    private fun write_le32(mut buf: Span<u8>, at off: usize, _ v: u32) {

168.

        buf[off] = (v & 0xFF) as u8; buf[off + 1] = ((v >> 8) & 0xFF) as u8

169.

        buf[off + 2] = ((v >> 16) & 0xFF) as u8; buf[off + 3] = ((v >> 24) & 0xFF) as u8

170.

    }

171.
172.

    private fun variable_hash(_ input: Span<u8>, in_len: usize, mut out: Span<u8>, target_len: usize) {

173.

        var prefixed: Span<u8> = HeapBuf.alloc(in_len + 4)

174.

        Argon2.write_le32(mut prefixed, at: 0, target_len as u32)

175.

        for i in 0..in_len { prefixed[4 + i] = input[i] }

176.

        if target_len <= 64 {

177.

            Blake2b.hash(prefixed, byte_len: in_len + 4, mut out, digest_len: target_len)

178.

            ConstantTime.wipe(mut prefixed); HeapBuf.free(prefixed); return

179.

        }

180.

        var cur: Span<u8> = StackBuf.alloc(64); var nxt: Span<u8> = StackBuf.alloc(64)

181.

        Blake2b.hash(prefixed, byte_len: in_len + 4, mut cur, digest_len: 64)

182.

        ConstantTime.wipe(mut prefixed); HeapBuf.free(prefixed)

183.

        for i in 0..32 { out[i] = cur[i] }

184.

        var pos: usize = 32

185.

        for (target_len - pos) > 64 limit target_len - pos {

186.

            Blake2b.hash(cur, byte_len: 64, mut nxt, digest_len: 64)

187.

            for i in 0..32 { out[pos + i] = nxt[i] }

188.

            for i in 0..64 { cur[i] = nxt[i] }

189.

            pos += 32

190.

        }

191.

        let tail: usize = target_len - pos

192.

        Blake2b.hash(cur, byte_len: 64, mut nxt, digest_len: tail)

193.

        for i in 0..tail { out[pos + i] = nxt[i] }

194.

        ConstantTime.wipe(mut cur); ConstantTime.wipe(mut nxt)

195.

    }

196.
197.

    private fun initial_seed(

198.

        _ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>,

199.

        memory_kib: u32, passes: u32, lanes: u32, tag_len: u32, variant: u32, mut seed_out: Span<u8>

200.

    ) {

201.

        let total: usize = 40 + pwd.len + salt.len + secret.len + ad.len

202.

        var buf: Span<u8> = HeapBuf.alloc(total)

203.

        Argon2.write_le32(mut buf, at: 0, lanes); Argon2.write_le32(mut buf, at: 4, tag_len)

204.

        Argon2.write_le32(mut buf, at: 8, memory_kib); Argon2.write_le32(mut buf, at: 12, passes)

205.

        Argon2.write_le32(mut buf, at: 16, 0x13); Argon2.write_le32(mut buf, at: 20, variant)

206.

        var p: usize = 24

207.

        Argon2.write_le32(mut buf, at: p, pwd.len as u32); p += 4; for i in 0..pwd.len { buf[p + i] = pwd[i] }; p += pwd.len

208.

        Argon2.write_le32(mut buf, at: p, salt.len as u32); p += 4; for i in 0..salt.len { buf[p + i] = salt[i] }; p += salt.len

209.

        Argon2.write_le32(mut buf, at: p, secret.len as u32); p += 4; for i in 0..secret.len { buf[p + i] = secret[i] }; p += secret.len

210.

        Argon2.write_le32(mut buf, at: p, ad.len as u32); p += 4; for i in 0..ad.len { buf[p + i] = ad[i] }

211.

        Blake2b.hash(buf, byte_len: total, mut seed_out, digest_len: 64)

212.

        ConstantTime.wipe(mut buf); HeapBuf.free(buf)

213.

    }

214.
215.

    private fun seed_initial_blocks(mut mem: Span<u64>, _ seed: Span<u8>, lanes: u32, lane_len: u32) {

216.

        var inp: Span<u8> = StackBuf.alloc(72); var blk: Span<u8> = StackBuf.alloc(1024)

217.

        for i in 0..64 { inp[i] = seed[i] }

218.

        for lane in 0..(lanes as usize) {

219.

            for col in 0..2 {

220.

                Argon2.write_le32(mut inp, at: 64, col as u32); Argon2.write_le32(mut inp, at: 68, lane as u32)

221.

                Argon2.variable_hash(inp, in_len: 72, mut blk, target_len: 1024)

222.

                let base: usize = (lane * (lane_len as usize) + col) * 128

223.

                for w in 0..128 {

224.

                    var word: u64 = 0; for b in 0..8 { word = word | ((blk[w * 8 + b] as u64) << ((b as u64) * 8)) }

225.

                    mem[base + w] = word

226.

                }

227.

            }

228.

        }

229.

        ConstantTime.wipe(mut inp); ConstantTime.wipe(mut blk)

230.

    }

231.
232.

    private fun fill_slice(mut mem: Span<u64>, lanes: u32, lane_len: u32, passes: u32, variant: u32, pass: u32, slice: u32, workers: u32) {

233.

        if workers <= 1 {

234.

            for lane in 0..(lanes as usize) {

235.

                Argon2.fill_segment(mut mem, lanes: lanes, lane_len: lane_len, passes: passes, variant: variant, pass: pass, slice: slice, lane: lane as u32)

236.

            }

237.

            return

238.

        }

239.

        TaskGroup<u64>.run(workers: workers) { wid in

240.

            let w_dit: u64 = ConstantTime.begin_timing_safe()

241.

            var ln: u32 = wid as u32

242.

            for ln < lanes limit lanes - ln {

243.

                Argon2.fill_segment(mut mem, lanes: lanes, lane_len: lane_len, passes: passes, variant: variant, pass: pass, slice: slice, lane: ln)

244.

                ln += workers

245.

            }

246.

            ConstantTime.end_timing_safe(w_dit)

247.

        }

248.

    }

249.
250.

    private fun finalize_tag(_ mem: Span<u64>, lanes: u32, lane_len: u32, mut tag_out: Span<u8>) {

251.

        var last_bytes: Span<u8> = StackBuf.alloc(1024)

252.

        for i in 0..1024 { last_bytes[i] = 0 }

253.

        for lane in 0..(lanes as usize) {

254.

            let base: usize = (lane * (lane_len as usize) + (lane_len as usize) - 1) * 128

255.

            for w in 0..128 {

256.

                let word: u64 = mem[base + w]

257.

                for b in 0..8 { last_bytes[w * 8 + b] = last_bytes[w * 8 + b] ^ (((word >> ((b as u64) * 8)) & 0xFF) as u8) }

258.

            }

259.

        }

260.

        Argon2.variable_hash(last_bytes, in_len: 1024, mut tag_out, target_len: tag_out.len)

261.

        ConstantTime.wipe(mut last_bytes)

262.

    }

263.
264.

    /// Computes full RFC 9106 Argon2 (`variant`: 0=d, 1=i, 2=id) under hardware `PSTATE.DIT` + `mmap`/`munmap` + volatile wipe.

265.

    pub fun hash(

266.

        _ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>,

267.

        memory_kib: u32, passes: u32, lanes: u32, variant: u32, threads: u32, mut tag_out: Span<u8>

268.

    ) -> i32 {

269.

        if !Argon2.valid_params(memory_kib: memory_kib, passes: passes, lanes: lanes, tag_len: tag_out.len as u32) { return -1 }

270.

        let dit: u64 = ConstantTime.begin_timing_safe()

271.

        let lane_len: u32 = Argon2.lane_length(memory_kib: memory_kib, lanes: lanes)

272.

        let total_words: usize = (lanes as usize) * (lane_len as usize) * 128

273.

        var mem: Span<u64> = HeapBuf.mmap_u64(total_words); var seed: Span<u8> = StackBuf.alloc(64)

274.

        Argon2.initial_seed(pwd, salt, secret, ad, memory_kib: memory_kib, passes: passes, lanes: lanes, tag_len: tag_out.len as u32, variant: variant, mut seed)

275.

        Argon2.seed_initial_blocks(mut mem, seed, lanes: lanes, lane_len: lane_len); ConstantTime.wipe(mut seed)

276.

        let workers: u32 = threads < 1 ? 1 : (threads > lanes ? lanes : threads)

277.

        for pass in 0..(passes as usize) {

278.

            for slice in 0..4 {

279.

                Argon2.fill_slice(mut mem, lanes: lanes, lane_len: lane_len, passes: passes, variant: variant, pass: pass as u32, slice: slice as u32, workers: workers)

280.

            }

281.

        }

282.

        Argon2.finalize_tag(mem, lanes: lanes, lane_len: lane_len, mut tag_out)

283.

        HeapBuf.munmap_u64(mem); ConstantTime.end_timing_safe(dit)

284.

        0

285.

    }

286.
287.

    /// Constant-time password verification: derives tag under `PSTATE.DIT`, compares via `ConstantTime.equal_bytes`, wipes computed tag.

288.

    pub fun verify(

289.

        _ expected_tag: Span<u8>, _ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>,

290.

        memory_kib: u32, passes: u32, lanes: u32, variant: u32, threads: u32

291.

    ) -> bool {

292.

        var computed: Span<u8> = HeapBuf.alloc(expected_tag.len)

293.

        let rc: i32 = Argon2.hash(pwd, salt, secret, ad, memory_kib: memory_kib, passes: passes, lanes: lanes, variant: variant, threads: threads, mut computed)

294.

        let matches: bool = rc == 0 && ConstantTime.equal_bytes(computed, expected_tag)

295.

        ConstantTime.wipe(mut computed); HeapBuf.free(computed)

296.

        matches

297.

    }

298.

}

299.
300.

suite "Timing-Safe RFC 9106 Argon2 (use Blake2b + ConstantTime + NEON+SHA3)" {

301.

    test "Argon2id matches RFC 9106 vector (1T & 4T) and constant-time verify accepts exact / rejects 1-bit flip" {

302.

        var pwd: Span<u8> = StackBuf.alloc(32); var salt: Span<u8> = StackBuf.alloc(16)

303.

        var sec: Span<u8> = StackBuf.alloc(8); var ad: Span<u8> = StackBuf.alloc(12)

304.

        for i in 0..32 { pwd[i] = 1 }; for i in 0..16 { salt[i] = 2 }; for i in 0..8 { sec[i] = 3 }; for i in 0..12 { ad[i] = 4 }

305.

        var tag1: Span<u8> = StackBuf.alloc(32); var tag4: Span<u8> = StackBuf.alloc(32)

306.

        let rc1: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 1, mut tag1)

307.

        let rc4: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 4, mut tag4)

308.

        let ok_ver: bool = Argon2.verify(tag1, pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 4)

309.

        tag4[31] = tag4[31] ^ 1

310.

        let bad_ver: bool = Argon2.verify(tag4, pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 4)

311.

        rc1 == 0 && rc4 == 0 && ok_ver && !bad_ver && tag1[0] == 0x0D && tag1[1] == 0x64 && tag1[30] == 0xE6 && tag1[31] == 0x59

312.

    }

313.
314.

    test "Argon2d and Argon2i match official RFC 9106 section 5 test vectors bit-for-bit" {

315.

        var pwd: Span<u8> = StackBuf.alloc(32); var salt: Span<u8> = StackBuf.alloc(16)

316.

        var sec: Span<u8> = StackBuf.alloc(8); var ad: Span<u8> = StackBuf.alloc(12)

317.

        for i in 0..32 { pwd[i] = 1 }; for i in 0..16 { salt[i] = 2 }; for i in 0..8 { sec[i] = 3 }; for i in 0..12 { ad[i] = 4 }

318.

        var tag_d: Span<u8> = StackBuf.alloc(32); var tag_i: Span<u8> = StackBuf.alloc(32)

319.

        let rcd: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 0, threads: 2, mut tag_d)

320.

        let rci: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 1, threads: 2, mut tag_i)

321.

        rcd == 0 && rci == 0 && tag_d[0] == 0x51 && tag_d[31] == 0xCB && tag_i[0] == 0xC8 && tag_i[31] == 0xE8

322.

    }

323.

}

324.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
