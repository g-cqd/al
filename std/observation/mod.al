/// Semantic umbrella module for `al.std.observation` — exposes reactive `Signal` tracking,
/// `ReadMask`, `UndoHistory`, and zero-alloc `MetricCounter`/`MetricGauge`/`MetricHistogram`.
proven mod al.std.observation

use al.std.observation.metrics
use al.std.observation.signal
use al.std.observation.undo_history
