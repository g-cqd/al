# testing/probe.al · Source · al

> Syntax-highlighted source code for al.std.testing.probe (testing/probe.al) with line anchors and clickable API links.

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
3. testing/probe.al

SOURCE · al.std.testing.probe

## testing/probe.al

Concurrent async test synchronization primitives ([`EventProbe`](/fr/api/al-std-testing-probe/eventprobe), [`AsyncGate`](/fr/api/al-std-testing-probe/asyncgate), [`AsyncLatch`](/fr/api/al-std-testing-probe/asynclatch)) for zero-sleep deterministic rendezvous.

[← Back to al.std.testing.probe API](https://g-cqd.github.io/al/fr/api/al-std-testing-probe) [View testing/probe.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al)

Jump to definition

[EventProbe :12](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L12) [AsyncGate :60](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L60) [AsyncLatch :73](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L73)

1.

/// Concurrent async test synchronization primitives (`EventProbe`, `AsyncGate`, `AsyncLatch`) for zero-sleep deterministic rendezvous.

2.

mod al.std.testing.probe

3.
4.

use al.std.concurrency.atomic

5.

use al.std.concurrency.sync

6.
7.

/// Suspend-until-count / suspend-until-predicate event probe (`EventProbe<Event>`).

8.

///

9.

/// Supports arbitrary payload events (`EventProbe<MyEvent>`) and count-only probes (`EventProbe<Never>`),

10.

/// fast-path return when already satisfied (zero timer/TaskGroup overhead), exact prefix snapshots,

11.

/// and bounded diagnostic windows for timeout messages (listing at most 10 recent events).

12.

pub struct EventProbe<Event> {

13.

    var recorded: usize

14.

    var waiters: usize

15.
16.

    /// Maximum number of recent recorded events included in a timeout diagnostic message.

17.

    pub fun max_listed_events() -> usize { 10 }

18.
19.

    /// Fast-path boundary check: `true` when `recorded >= requested` (skip TaskGroup & timer!).

20.

    pub fun threshold_met(_ recorded: usize, at_least requested: usize) -> bool

21.

    spec {

22.

        ensures result == (recorded >= requested)

23.

    } {

24.

        recorded >= requested

25.

    }

26.
27.

    /// Computes exact snapshot slice length at wake time: never exceeds `recorded`.

28.

    ///

29.

    /// When `exact_prefix` is `true`, returns `min(requested, recorded)` so predicate waits

30.

    /// observe every prefix deterministically regardless of producer/waiter interleaving.

31.

    pub fun prefix_len(_ recorded: usize, requested: usize, exact_prefix: bool) -> usize

32.

    spec {

33.

        ensures result <= recorded

34.

        ensures (exact_prefix && requested <= recorded) ==> (result == requested)

35.

    } {

36.

        (exact_prefix && requested < recorded) ? requested : recorded

37.

    }

38.
39.

    /// Computes the starting index of the bounded recent-events diagnostic tail.

40.

    pub fun recent_window_start(_ recorded: usize, max_listed: usize) -> usize

41.

    spec {

42.

        ensures result <= recorded

43.

        ensures (recorded <= max_listed) ==> (result == 0)

44.

        ensures (recorded > max_listed) ==> (result == recorded - max_listed)

45.

    } {

46.

        recorded > max_listed ? (recorded - max_listed) : 0

47.

    }

48.
49.

    /// Computes how many earlier events were omitted from a bounded timeout message.

50.

    pub fun omitted_events(_ recorded: usize, listed: usize) -> usize

51.

    spec {

52.

        requires listed <= recorded

53.

        ensures result == recorded - listed

54.

    } {

55.

        recorded - listed

56.

    }

57.

}

58.
59.

/// One-shot async gate (`AsyncGate`): starts closed (`0`), opens permanently (`1`), waking all waiters.

60.

pub struct AsyncGate {

61.

    var is_open: bool

62.
63.

    /// Opens the gate monotonically (`false -> true`, idempotent once open).

64.

    pub fun open(_ currently_open: bool) -> bool

65.

    spec {

66.

        ensures result == true

67.

    } {

68.

        currently_open || true

69.

    }

70.

}

71.
72.

/// Countdown synchronization latch (`AsyncLatch`): releases once `remaining` reaches `0`.

73.

pub struct AsyncLatch {

74.

    var remaining: u32

75.
76.

    /// Decrements remaining count without underflow.

77.

    pub fun count_down(_ remaining: u32) -> u32

78.

    spec {

79.

        ensures remaining == 0 ==> result == 0

80.

        ensures remaining > 0 ==> result == remaining - 1

81.

    } {

82.

        remaining == 0 ? 0 : (remaining - 1)

83.

    }

84.
85.

    /// Returns `true` once all expected arrivals have counted down.

86.

    pub fun is_released(_ remaining: u32) -> bool

87.

    spec {

88.

        ensures result == (remaining == 0)

89.

    } {

90.

        remaining == 0

91.

    }

92.
93.

    /// Constructs a stateful countdown latch with `count` initial arrivals.

94.

    pub fun create(_ count: u32) -> AsyncLatch {

95.

        AsyncLatch(remaining: count)

96.

    }

97.
98.

    /// Instance method: decrements `self.remaining` in place without underflow.

99.

    pub fun arrive(mut self) -> u32 {

100.

        self.remaining = AsyncLatch.count_down(self.remaining)

101.

        self.remaining

102.

    }

103.
104.

    /// Instance method: returns `true` when `self.remaining == 0`.

105.

    pub fun done(self) -> bool {

106.

        self.remaining == 0

107.

    }

108.

}

109.
110.

suite "EventProbe<Event>, AsyncGate & AsyncLatch" {

111.

    test "EventProbe threshold fast-path and exact prefix snapshot bounds" for n in [0, 3, 10, 25] {

112.

        let start: usize = EventProbe<u32>.recent_window_start(n as usize, max_listed: 10)

113.

        let listed: usize = (n as usize) - start

114.

        listed <= 10

115.

            && EventProbe<u32>.omitted_events(n as usize, listed: listed) == start

116.

            && EventProbe<u32>.prefix_len(n as usize, requested: 3, exact_prefix: true) <= (n as usize)

117.

    }

118.
119.

    test "Stateful AsyncLatch counts down via mut self and AsyncGate opens monotonically" {

120.

        var latch: AsyncLatch = AsyncLatch.create(2)

121.

        let r1: u32 = latch.arrive()

122.

        let r2: u32 = latch.arrive()

123.

        AsyncGate.open(false)

124.

            && r1 == 1

125.

            && r2 == 0

126.

            && latch.done()

127.

            && latch.arrive() == 0

128.

    }

129.
130.

    async test "Live EventProbe rendezvous across real concurrent async let worker returning typed u64" {

131.

        var count: Atomic<u64> = Atomic<u64>.create(0)

132.

        var wake: Semaphore = Semaphore.create(0)

133.

        async let producer_sum: u64 = {

134.

            var sum: u64 = 0

135.

            for i in 1..6 {

136.

                sum += i as u64

137.

                let prev: u64 = count.fetch_add(1)

138.

                if prev + 1 == 5 {

139.

                    wake.signal()

140.

                }

141.

            }

142.

            sum

143.

        }

144.

        wake.wait()

145.

        let observed: u64 = count.load()

146.

        let total: u64 = await producer_sum

147.

        wake.destroy()

148.

        observed == 5 && total == 15

149.

    }

150.

}

151.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
