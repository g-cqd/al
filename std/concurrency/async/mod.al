/// Semantic umbrella module for `al.std.concurrency.async` — non-blocking `PollValue`, `WaitInterest`,
/// `VirtualTestClock`, `AsyncRange` (`for await`), zero-alloc combinators (`chain`/`zip`/`merge`/`combineLatest`/
/// `adjacentPairs`/`chunkSums`/`compacted`), `AsyncDebounce`, `AsyncThrottle`, and bounded `AsyncChannelState`.
proven mod al.std.concurrency.async

use al.std.concurrency.async.combinators
use al.std.concurrency.async.core
use al.std.concurrency.async.time_channel
