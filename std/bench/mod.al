/// Semantic umbrella module for `al.std.bench` — scientific benchmarking primitives:
/// monotonic clocks & cluster pinning (`clock`), OS/HW PMU & energy telemetry (`counters`),
/// allocation tracking & `jemalloc` probing (`alloc_tracker`), distribution-free bootstrap
/// statistics & paired A/B comparisons (`stats`, `stats_compare`), HDR histograms (`hdr_histogram`),
/// auto-batching runner (`runner`), and ANSI/JSON/sparkline reporters (`report`).
mod al.std.bench

use al.std.bench.alloc_tracker
use al.std.bench.clock
use al.std.bench.counters
use al.std.bench.hdr_histogram
use al.std.bench.report
use al.std.bench.runner
use al.std.bench.stats
use al.std.bench.stats_compare
