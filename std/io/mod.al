/// Semantic umbrella module for `al.std.io` — exposes unified `stdio` (`FDStream`, `BufWriter`, `IO`),
/// linear `File`, `AtomicFile`, and POSIX constants.
proven mod al.std.io

use al.std.io.atomic_file
use al.std.io.file
use al.std.io.posix
use al.std.io.stdio
use al.std.io.stream
