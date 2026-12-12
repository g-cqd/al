# crypto/constant_time.al · Source · al

> Syntax-highlighted source code for al.std.crypto.constant_time (crypto/constant_time.al) with line anchors and clickable API links.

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
3. crypto/constant_time.al

SOURCE · al.std.crypto.constant_time

## crypto/constant_time.al

Hardware timing-safety primitives ([`ConstantTime`](/fr/api/al-std-crypto-constant_time/constanttime)): ARMv8.4 `PSTATE.DIT`, non-eliminable volatile `wipe`, optimization barriers, and constant-time equality.

[← Back to al.std.crypto.constant_time API](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time) [View crypto/constant_time.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al)

Jump to definition

[ConstantTime :10](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L10)

1.

/// Hardware timing-safety primitives (`ConstantTime`): ARMv8.4 `PSTATE.DIT`, non-eliminable volatile `wipe`, optimization barriers, and constant-time equality.

2.

mod al.std.crypto.constant_time

3.
4.

/// Hardware timing-safety & constant-time primitives for Apple Silicon (ARMv8.4 `PSTATE.DIT` + `CSDB`)

5.

/// and LLVM non-eliminable secret zeroization.

6.

///

7.

/// Functions marked `effects constant_time` automatically enable Apple's `timingsafe_enable_if_supported()`

8.

/// (`PSTATE.DIT` bit 24) on entry, emit an ARM64 `csdb` speculative barrier, and restore `PSTATE.DIT`

9.

/// before every return.

10.

pub struct ConstantTime {

11.

    /// Constant-time byte-slice comparison whose runtime depends ONLY on `a.len` (never on content).

12.

    /// Runs under hardware `PSTATE.DIT` with a compiler optimization barrier on every byte and ARM64 `CSDB`.

13.

    pub fun equal(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool

14.

    spec {

15.

        effects constant_time

16.

        requires a.len == b.len

17.

    } {

18.

        var diff: secret u32 = 0

19.

        for i in 0..a.len {

20.

            diff = ConstantTime.barrier(diff | ((a[i] ^ b[i]) as secret u32))

21.

        }

22.

        (1 & ((diff -% 1) >> 8)) == 1

23.

    }

24.
25.

    /// Plain-span constant-time comparison wrapper for verified tags.

26.

    pub fun equal_bytes(_ a: Span<u8>, _ b: Span<u8>) -> bool

27.

    spec {

28.

        effects constant_time

29.

        requires a.len == b.len

30.

    } {

31.

        var diff: u32 = 0

32.

        for i in 0..a.len {

33.

            diff = ConstantTime.barrier(diff | ((a[i] ^ b[i]) as u32))

34.

        }

35.

        (1 & ((diff -% 1) >> 8)) == 1

36.

    }

37.
38.

    /// Helper verifying hardware `PSTATE.DIT` is active inside any `effects constant_time` function!

39.

    pub fun check_dit_active() -> bool

40.

    spec {

41.

        effects constant_time

42.

    } {

43.

        ConstantTime.is_dit_enabled()

44.

    }

45.

}

46.
47.

suite "Hardware Timing-Safety (PSTATE.DIT, CSDB, Volatile Wipe & ConstantTime.equal)" {

48.

    test "effects constant_time enables hardware ARMv8.4 PSTATE.DIT and restores cleanly on return" {

49.

        let inside_dit: bool = ConstantTime.check_dit_active()

50.

        let tok: u64 = ConstantTime.begin_timing_safe()

51.

        let manual_dit: bool = ConstantTime.is_dit_enabled()

52.

        ConstantTime.end_timing_safe(tok)

53.

        inside_dit && manual_dit

54.

    }

55.
56.

    test "ConstantTime.equal_bytes detects single-bit differences and ConstantTime.wipe zeroes memory" {

57.

        var a: Span<u8> = StackBuf.alloc(32)

58.

        var b: Span<u8> = StackBuf.alloc(32)

59.

        for i in 0..32 {

60.

            a[i] = (i as u8) ^ 0xA5

61.

            b[i] = (i as u8) ^ 0xA5

62.

        }

63.

        let eq1: bool = ConstantTime.equal_bytes(a, b)

64.

        b[31] = b[31] ^ 1

65.

        let eq2: bool = ConstantTime.equal_bytes(a, b)

66.
67.

        ConstantTime.wipe(mut a)

68.

        ConstantTime.wipe(mut b)

69.

        var wiped: bool = true

70.

        for i in 0..32 {

71.

            if a[i] != 0 || b[i] != 0 { wiped = false }

72.

        }

73.

        eq1 && !eq2 && wiped

74.

    }

75.

}

76.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
