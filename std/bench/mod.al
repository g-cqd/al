/// Semantic umbrella module for `al.std.bench` — scientific benchmarking primitives:
/// monotonic clocks & cluster pinning (`clock`), OS/HW PMU & energy telemetry (`counters`),
/// allocation tracking & `jemalloc` probing (`alloc_tracker`), distribution-free bootstrap
/// statistics & paired A/B comparisons (`stats`, `stats_compare`), HDR histograms (`hdr_histogram`),
/// auto-batching runner (`runner`), subprocess runner (`cmd_runner`), `oha`-style HTTP load
/// driver (`http_load`), ANSI/JSON/Markdown/HDR reporters (`report`, `charts`), CI baseline
/// regression gates (`baseline`), and C-ABI facade (`capi`).
proven mod al.std.bench

use al.std.bench.alloc_tracker
use al.std.bench.baseline
use al.std.bench.capi
use al.std.bench.charts
use al.std.bench.cli_format
use al.std.bench.cli_interleaved
use al.std.bench.clock
use al.std.bench.cmd_runner
use al.std.bench.counters
use al.std.bench.hdr_histogram
use al.std.bench.http_load
use al.std.bench.process_watch
use al.std.bench.report
use al.std.bench.runner
use al.std.bench.stats
use al.std.bench.stats_compare
