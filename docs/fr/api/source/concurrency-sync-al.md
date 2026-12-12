# concurrency/sync.al · Source · al

> Syntax-highlighted source code for al.std.concurrency.sync (concurrency/sync.al) with line anchors and clickable API links.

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
3. concurrency/sync.al

SOURCE · al.std.concurrency.sync

## concurrency/sync.al

Hardware mutual exclusion ([`Mutex`](/fr/api/al-std-concurrency-sync/mutex)), counting OS semaphores ([`Semaphore`](/fr/api/al-std-concurrency-sync/semaphore)), cyclic barriers ([`Barrier`](/fr/api/al-std-concurrency-sync/barrier)), linear lock tokens ([`Lock`](/fr/api/al-std-concurrency-sync/lock), [`ReadLock`](/fr/api/al-std-concurrency-sync/readlock), [`WriteLock`](/fr/api/al-std-concurrency-sync/writelock), [`Permit`](/fr/api/al-std-concurrency-sync/permit)), and deterministic lock testing ([`LockSpy`](/fr/api/al-std-concurrency-sync/lockspy)).

[← Back to al.std.concurrency.sync API](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync) [View concurrency/sync.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al)

Jump to definition

[Lockable :9](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L9) [Lock :18](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L18) [ReadLock :24](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L24) [WriteLock :30](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L30) [Permit :36](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L36) [Mutex :42](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L42) [LockSpy :61](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L61) [Semaphore :98](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L98) [Barrier :126](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L126)

1.

/// Hardware mutual exclusion (`Mutex`), counting OS semaphores (`Semaphore`), cyclic barriers (`Barrier`),

2.

/// linear lock tokens (`Lock`, `ReadLock`, `WriteLock`, `Permit`), and deterministic lock testing (`LockSpy`).

3.

mod al.std.concurrency.sync

4.
5.

/// Direct POSIX scheduler yield syscall (`libSystem.B.dylib`, zero Swift bridge).

6.

native fun sched_yield() -> i32

7.
8.

/// Protocol seam for lock-rank deadlock prevention enforced by `FormalSAT` on every lock type.

9.

pub protocol Lockable {

10.

    fun can_acquire(held held_rank: u16, next next_rank: u16) -> bool

11.

    spec {

12.

        ensures result == (held_rank < next_rank)

13.

    }

14.

}

15.
16.

/// Linear exclusive lock handle (`Lock<T>`) returned by `Mutex<T>` (alongside `with_lock`).

17.

/// Statically guarantees unlock on every exit path and cannot be held across `await`.

18.

pub linear struct Lock<T> {

19.

    let lock_id: u32

20.

    let rank: u16

21.

}

22.
23.

/// Linear shared read lock handle (`ReadLock<T>`) returned by `RwLock<T>`.

24.

pub linear struct ReadLock<T> {

25.

    let lock_id: u32

26.

    let rank: u16

27.

}

28.
29.

/// Linear exclusive write lock handle (`WriteLock<T>`) returned by `RwLock<T>`.

30.

pub linear struct WriteLock<T> {

31.

    let lock_id: u32

32.

    let rank: u16

33.

}

34.
35.

/// Linear semaphore permit handle (`Permit`) — statically guarantees permit release.

36.

pub linear struct Permit {

37.

    let sem_id: u32

38.

}

39.
40.

/// Data-owning mutual exclusion lock (`Mutex<T>: Lockable`) backed directly by Darwin `os_unfair_lock`

41.

/// (`lock_word: u32` is ABI-identical to `os_unfair_lock_s`, zero-initialized = `OS_UNFAIR_LOCK_INIT`).

42.

pub struct Mutex<T>: Lockable {

43.

    var lock_word: u32

44.

    var value: T

45.
46.

    /// Creates an unlocked `Mutex<T>` owning `initial`.

47.

    pub fun create(_ initial: T) -> Mutex<T> {

48.

        Mutex<T>(lock_word: 0, value: initial)

49.

    }

50.
51.

    /// Strict lock-ordering deadlock prevention check (`held_rank < next_rank`).

52.

    pub fun can_acquire(held held_rank: u16, next next_rank: u16) -> bool

53.

    spec {

54.

        ensures result == (held_rank < next_rank)

55.

    } {

56.

        held_rank < next_rank

57.

    }

58.

}

59.
60.

/// Deterministic lock spy implementing [[Lockable]] to assert balanced lock/unlock counts in tests.

61.

pub struct LockSpy: Lockable {

62.

    var acquisitions: u32

63.

    var releases: u32

64.
65.

    /// Verifies strict lock-ordering rank (`held_rank < next_rank`) per [[Lockable]].

66.

    ///

67.

    /// @param held_rank Rank of the currently held lock.

68.

    /// @param next_rank Rank of the lock being acquired next.

69.

    /// @returns `true` iff `held_rank < next_rank`.

70.

    pub fun can_acquire(held held_rank: u16, next next_rank: u16) -> bool

71.

    spec {

72.

        ensures result == (held_rank < next_rank)

73.

    } {

74.

        held_rank < next_rank

75.

    }

76.
77.

    /// Creates a fresh zero-count [[LockSpy]] for deterministic unit tests.

78.

    ///

79.

    /// @returns Balanced [[LockSpy]] with `0` acquisitions and `0` releases.

80.

    pub fun create() -> LockSpy {

81.

        LockSpy(acquisitions: 0, releases: 0)

82.

    }

83.
84.

    /// Records a lock acquisition on this spy.

85.

    pub fun lock(mut self) { self.acquisitions += 1 }

86.
87.

    /// Records a lock release on this spy.

88.

    pub fun unlock(mut self) { self.releases += 1 }

89.
90.

    /// Returns `true` when every recorded `lock()` has been matched by an `unlock()`.

91.

    ///

92.

    /// @returns `true` iff `acquisitions == releases`.

93.

    pub fun is_balanced(self) -> bool { self.acquisitions == self.releases }

94.

}

95.
96.

/// Bounded counting semaphore (`Semaphore`) backed directly by Darwin `dispatch_semaphore`

97.

/// (`libSystem.B.dylib`, zero Swift runtime!) with FormalSAT-proven permit invariants.

98.

pub struct Semaphore {

99.

    let handle: u64

100.

    let capacity: u32

101.
102.

    /// Acquires one permit when `available > 0`; never underflows.

103.

    pub fun try_acquire(_ available: u32, capacity: u32) -> u32

104.

    spec {

105.

        requires available <= capacity

106.

        ensures result <= capacity

107.

        ensures available == 0 ==> result == 0

108.

        ensures available > 0 ==> result == available - 1

109.

    } {

110.

        available == 0 ? 0 : (available - 1)

111.

    }

112.
113.

    /// Releases one permit up to `capacity`; never overflows.

114.

    pub fun release(_ available: u32, capacity: u32) -> u32

115.

    spec {

116.

        requires available <= capacity

117.

        ensures result <= capacity

118.

        ensures available < capacity ==> result == available + 1

119.

        ensures available == capacity ==> result == capacity

120.

    } {

121.

        available < capacity ? (available + 1) : capacity

122.

    }

123.

}

124.
125.

/// Cyclic synchronization barrier (`Barrier`) for multi-thread phase rendezvous.

126.

pub struct Barrier {

127.

    let parties: u32

128.
129.

    /// Records one arriving thread, wrapping to `0` when all `parties` have arrived.

130.

    pub fun arrive(_ arrived: u32, parties: u32) -> u32

131.

    spec {

132.

        requires parties >= 1

133.

        requires arrived < parties

134.

        ensures result < parties

135.

    } {

136.

        let next: u32 = arrived + 1

137.

        next == parties ? 0 : next

138.

    }

139.
140.

    /// Cooperative OS thread yield directly via POSIX `sched_yield(2)`.

141.

    pub fun yield_now() -> i32 {

142.

        sched_yield()

143.

    }

144.

}

145.
146.

suite "Lockable, Mutex, LockSpy, Semaphore & Barrier" {

147.

    test "Mutex and LockSpy satisfy Lockable protocol and balanced acquisition tracking" {

148.

        var spy: LockSpy = LockSpy.create()

149.

        spy.lock()

150.

        let held_unbalanced: bool = !spy.is_balanced()

151.

        spy.unlock()

152.

        Mutex<u32>.can_acquire(held: 1, next: 2)

153.

            && !LockSpy.can_acquire(held: 2, next: 1)

154.

            && held_unbalanced

155.

            && spy.is_balanced()

156.

            && spy.acquisitions == 1

157.

    }

158.
159.

    test "Hardware Mutex<u64> acquires Darwin os_unfair_lock and runs inline with_lock closure" {

160.

        var m: Mutex<u64> = Mutex<u64>.create(40)

161.

        let after: u64 = m.with_lock { val in

162.

            val += 2

163.

            val

164.

        }

165.

        let read_back: u64 = m.with_lock { val in val }

166.

        after == 42 && read_back == 42

167.

    }

168.
169.

    test "Semaphore permits remain within [0, capacity]" for avail in [0, 1, 3, 4] {

170.

        let after_acq: u32 = Semaphore.try_acquire(avail as u32, capacity: 4)

171.

        let after_rel: u32 = Semaphore.release(avail as u32, capacity: 4)

172.

        after_acq <= 4 && after_rel <= 4

173.

    }

174.
175.

    test "OS Semaphore executes live Darwin dispatch_semaphore wait/try_wait/signal/destroy" {

176.

        var sem: Semaphore = Semaphore.create(initial: 2, capacity: 2)

177.

        let p1: bool = sem.try_wait()

178.

        let p2: bool = sem.try_wait()

179.

        let empty: bool = !sem.try_wait()

180.

        let _ = sem.signal()

181.

        let w: i64 = sem.wait()

182.

        // Restore count back to initial value (2) before dispatch_release!

183.

        let _ = sem.signal()

184.

        let _ = sem.signal()

185.

        sem.destroy()

186.

        p1 && p2 && empty && w == 0

187.

    }

188.
189.

    test "Barrier cycles cleanly and native sched_yield succeeds" {

190.

        Barrier.arrive(2, parties: 3) == 0 && Barrier.arrive(1, parties: 3) == 2 && Barrier.yield_now() == 0

191.

    }

192.

}

193.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
