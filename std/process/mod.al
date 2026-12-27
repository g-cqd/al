/// `al.std.process` — Safe, shell-injection-free, multithread-safe POSIX subprocess execution.
///
/// Key invariants:
/// - **Zero shell injection by construction:** structured `argv` via `posix_spawn(2)`, never `/bin/sh -c` unless explicitly requested.
/// - **Zero `fork()` in multithreaded hosts:** strictly `posix_spawn` + `posix_spawn_file_actions` + `POSIX_SPAWN_SETPGROUP`.
/// - **Zero pipe deadlock:** simultaneous non-blocking `poll(2)` draining of `stdout` and `stderr` with hard byte caps.
/// - **Process-group timeout teardown:** kills the entire child PGID (`-pid`) on deadline (`SIGTERM` -> grace -> `SIGKILL`).
proven mod al.std.process

pub use al.std.process.args
pub use al.std.process.types
pub use al.std.process.posix
pub use al.std.process.process
pub use al.std.process.command
pub use al.std.process.pipeline
