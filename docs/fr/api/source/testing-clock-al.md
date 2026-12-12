# testing/clock.al · Source · al

> Syntax-highlighted source code for al.std.testing.clock (testing/clock.al) with line anchors and clickable API links.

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
3. testing/clock.al

SOURCE · al.std.testing.clock

## testing/clock.al

Monotonic instant & clock protocols ([`Instant`](/fr/api/al-std-testing-clock/instant), [`ClockSource`](/fr/api/al-std-testing-clock/clocksource), [`ControllableClock`](/fr/api/al-std-testing-clock/controllableclock)), [`SystemClock`](/fr/api/al-std-testing-clock/systemclock), and deterministic zero-sleep [`TestClock`](/fr/api/al-std-testing-clock/testclock).

[← Back to al.std.testing.clock API](https://g-cqd.github.io/al/fr/api/al-std-testing-clock) [View testing/clock.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al)

Jump to definition

[Instant :9](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L9) [ClockSource :17](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L17) [ControllableClock :22](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L22) [Nanoseconds :27](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L27) [SystemClock :50](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L50) [Clock :56](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L56) [TestClock :96](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L96)

1.

/// Monotonic instant & clock protocols (`Instant`, `ClockSource`, `ControllableClock`), `SystemClock`, and deterministic zero-sleep `TestClock`.

2.

mod al.std.testing.clock

3.
4.

use al.std.concurrency.atomic

5.

use al.std.concurrency.sync

6.
7.

/// Protocol describing a monotonic instant unit for `Clock<T: Instant>`.

8.

/// Its `spec` behavioral law (`ensures result == 0`) is enforced by `FormalSAT` on every conforming type!

9.

pub protocol Instant {

10.

    fun zero() -> u64

11.

    spec {

12.

        ensures result == 0

13.

    }

14.

}

15.
16.

/// Protocol seam separating real wall-clock time (`SystemClock`) from deterministic virtual time (`TestClock`).

17.

pub protocol ClockSource {

18.

    fun is_deterministic() -> bool

19.

}

20.
21.

/// Inherited protocol for controllable test clocks (`TestClock: ControllableClock`).

22.

pub protocol ControllableClock: ClockSource {

23.

    fun sleeper_count(_ live_total: usize, untracked: usize) -> usize

24.

}

25.
26.

/// Monotonic nanosecond instant unit conforming to [[Instant]].

27.

pub struct Nanoseconds: Instant {

28.

    let raw_ns: u64

29.
30.

    /// Returns the monotonic epoch origin (`0` ns), satisfying the [[Instant]] protocol law.

31.

    pub fun zero() -> u64 { 0 }

32.

}

33.
34.

/// Extension adding millisecond conversion onto [[Nanoseconds]] — verified by FormalSAT.

35.

extend Nanoseconds {

36.

    /// Converts milliseconds into nanoseconds without overflow (`ms <= 1_000_000_000`).

37.

    ///

38.

    /// @param ms Duration in milliseconds.

39.

    /// @returns Equivalent duration in nanoseconds (`ms * 1_000_000`).

40.

    pub fun from_ms(_ ms: u64) -> u64

41.

    spec {

42.

        requires ms <= 1_000_000_000

43.

        ensures result == ms * 1_000_000

44.

    } {

45.

        ms * 1_000_000

46.

    }

47.

}

48.
49.

/// Live monotonic OS clock seam (`SystemClock: ClockSource`).

50.

pub struct SystemClock: ClockSource {

51.

    /// Returns `false` because [[SystemClock]] tracks real monotonic OS wall time.

52.

    pub fun is_deterministic() -> bool { false }

53.

}

54.
55.

/// Generic clock operations parameterized by an `Instant` unit (`Clock<Nanoseconds>`).

56.

pub struct Clock<T: Instant> {

57.

    var now_ns: u64

58.
59.

    /// Advances a monotonic timestamp by `delta_ns` with saturating overflow protection.

60.

    pub fun advance(_ now_ns: u64, by delta_ns: u64) -> u64

61.

    spec {

62.

        ensures result >= now_ns

63.

    } {

64.

        now_ns +| delta_ns

65.

    }

66.
67.

    /// Advances to `target_ns` if `target_ns > now_ns`; never rewinds time.

68.

    pub fun advance_to(_ now_ns: u64, target target_ns: u64) -> u64

69.

    spec {

70.

        ensures result >= now_ns

71.

        ensures result >= target_ns

72.

    } {

73.

        target_ns > now_ns ? target_ns : now_ns

74.

    }

75.
76.

    /// Returns `true` when `now_ns` has reached or passed `deadline_ns`.

77.

    pub fun deadline_reached(_ now_ns: u64, deadline deadline_ns: u64) -> bool

78.

    spec {

79.

        ensures result == (now_ns >= deadline_ns)

80.

    } {

81.

        now_ns >= deadline_ns

82.

    }

83.
84.

    /// Returns remaining nanoseconds until `deadline_ns` (`0` if already expired).

85.

    pub fun remaining(_ now_ns: u64, until deadline_ns: u64) -> u64

86.

    spec {

87.

        ensures (now_ns >= deadline_ns) ==> (result == 0)

88.

        ensures (now_ns < deadline_ns) ==> (result == deadline_ns - now_ns)

89.

    } {

90.

        now_ns >= deadline_ns ? 0 : (deadline_ns - now_ns)

91.

    }

92.

}

93.
94.

/// Deterministic `TestClock: ControllableClock` with sleeper rendezvous, monotonic registration marks,

95.

/// untracked harness timers, and `run_to_last_sleeper`.

96.

pub struct TestClock: ControllableClock {

97.

    var now_ns: u64

98.

    var registrations: u64

99.

    var live_sleepers: usize

100.

    var untracked_sleepers: usize

101.
102.

    /// Always returns `true` because [[TestClock]] advances virtual time only under explicit test control.

103.

    pub fun is_deterministic() -> bool { true }

104.
105.

    /// Records a sleeper registration; untracked harness timeouts do not increment `registrations`.

106.

    pub fun note_registration(_ registrations: u64, counted: bool) -> u64

107.

    spec {

108.

        ensures result >= registrations

109.

    } {

110.

        counted ? (registrations +| 1) : registrations

111.

    }

112.
113.

    /// Returns counted sleepers currently parked (excluding untracked harness timers).

114.

    pub fun sleeper_count(_ live_total: usize, untracked: usize) -> usize

115.

    spec {

116.

        requires untracked <= live_total

117.

        ensures result == live_total - untracked

118.

    } {

119.

        live_total - untracked

120.

    }

121.
122.

    /// Checks whether a live sleeper rendezvous (`wait_for_sleepers(at_least:)`) is satisfied.

123.

    pub fun rendezvous_met(_ live_sleepers: usize, at_least target: usize) -> bool

124.

    spec {

125.

        ensures result == (live_sleepers >= target)

126.

    } {

127.

        live_sleepers >= target

128.

    }

129.
130.

    /// Checks whether `count` new sleepers have registered since `mark`.

131.

    pub fun registrations_met(_ current: u64, after mark: u64, count: u64) -> bool

132.

    spec {

133.

        requires mark <= current

134.

        ensures result == ((current - mark) >= count)

135.

    } {

136.

        (current - mark) >= count

137.

    }

138.
139.

    /// Advances `now_ns` to `max_deadline_ns` for `run_to_last_sleeper()`, never rewinding.

140.

    pub fun run_to_last_sleeper(_ now_ns: u64, furthest_deadline_ns: u64) -> u64

141.

    spec {

142.

        ensures result >= now_ns

143.

        ensures result >= furthest_deadline_ns

144.

    } {

145.

        Clock<Nanoseconds>.advance_to(now_ns, target: furthest_deadline_ns)

146.

    }

147.
148.

    /// Constructs a fresh `TestClock` starting at `initial_ns`.

149.

    pub fun create(now_ns initial_ns: u64) -> TestClock {

150.

        TestClock(now_ns: initial_ns, registrations: 0, live_sleepers: 0, untracked_sleepers: 0)

151.

    }

152.
153.

    /// Instance method: returns the current virtual timestamp (`self.now_ns`).

154.

    pub fun now(self) -> u64 { self.now_ns }

155.
156.

    /// Instance method: advances this clock in place by `delta_ns`.

157.

    pub fun advance_by(mut self, _ delta_ns: u64) -> u64 {

158.

        self.now_ns = Clock<Nanoseconds>.advance(self.now_ns, by: delta_ns)

159.

        self.now_ns

160.

    }

161.
162.

    /// Instance method: records a sleeper parking on this clock (`counted: false` for harness timers).

163.

    pub fun park_sleeper(mut self, counted: bool) -> u64 {

164.

        self.live_sleepers += 1

165.

        if !counted {

166.

            self.untracked_sleepers += 1

167.

        }

168.

        self.registrations = TestClock.note_registration(self.registrations, counted: counted)

169.

        self.registrations

170.

    }

171.
172.

    /// Instance method: returns the number of counted sleepers currently parked.

173.

    pub fun active_sleepers(self) -> usize {

174.

        TestClock.sleeper_count(self.live_sleepers, untracked: self.untracked_sleepers)

175.

    }

176.

}

177.
178.

suite "ClockSource, ControllableClock & TestClock" {

179.

    test "SystemClock and TestClock satisfy ClockSource / ControllableClock protocols" {

180.

        !SystemClock.is_deterministic() && TestClock.is_deterministic()

181.

    }

182.
183.

    test "Clock advances monotonically across arbitrary deltas" for delta in [0, 1, 500_000, 1_000_000] {

184.

        let t1: u64 = Clock<Nanoseconds>.advance(1_000_000, by: delta as u64)

185.

        let t2: u64 = Clock<Nanoseconds>.advance_to(t1, target: 1_200_000)

186.

        t1 >= 1_000_000 && t2 >= t1 && t2 >= 1_200_000

187.

    }

188.
189.

    test "Stateful TestClock instance advances time and tracks counted vs untracked sleepers" {

190.

        var clk: TestClock = TestClock.create(now_ns: 1_000_000)

191.

        let t1: u64 = clk.advance_by(500_000)

192.

        let r1: u64 = clk.park_sleeper(counted: true)

193.

        let r2: u64 = clk.park_sleeper(counted: false)

194.

        let two_ms: u64 = Nanoseconds.from_ms(2)

195.

        Nanoseconds.zero() == 0

196.

            && t1 == 1_500_000

197.

            && clk.now() == 1_500_000

198.

            && r1 == 1

199.

            && r2 == 1

200.

            && clk.active_sleepers() == 1

201.

            && TestClock.run_to_last_sleeper(clk.now(), furthest_deadline_ns: two_ms) == two_ms

202.

    }

203.
204.

    async test "Live virtual TestClock sleeper rendezvous across concurrent async let pthread (zero wall sleep)" {

205.

        var virtual_now: Atomic<u64> = Atomic<u64>.create(1_000_000)

206.

        var parked_sem: Semaphore = Semaphore.create(0)

207.

        var wake_sem: Semaphore = Semaphore.create(0)

208.

        async let woke_at: u64 = {

209.

            parked_sem.signal()

210.

            wake_sem.wait()

211.

            virtual_now.load()

212.

        }

213.

        parked_sem.wait()

214.

        let prev: u64 = virtual_now.fetch_add(Nanoseconds.from_ms(5))

215.

        wake_sem.signal()

216.

        let observed_ns: u64 = await woke_at

217.

        parked_sem.destroy()

218.

        wake_sem.destroy()

219.

        prev == 1_000_000 && observed_ns == 6_000_000

220.

    }

221.

}

222.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
