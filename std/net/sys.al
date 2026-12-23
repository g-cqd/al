/// Opt-in low-level POSIX socket/reactor bindings (`al.std.net.sys`).
///
/// ```al
/// expect(POSIXNet.afInet == 2 && Reactor.eventAdd == 1)
/// ```
proven mod al.std.net.sys

use al.std.net.posix
use al.std.net.reactor
