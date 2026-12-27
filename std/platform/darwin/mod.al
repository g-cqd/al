/// Darwin privileged IPC, kernel peer code-signing authentication, and `SMAppService` umbrella
/// (`al.std.platform.darwin`).
///
/// Re-exports `peer_auth` (`AuditToken`, `PeerAuth`), `xpc` (`DarwinGlobalBlock`, `XpcDict`, `XpcConnection`),
/// and `sm_service` (`SMStatus`, `SMService`). Compiles cleanly with zero Darwin externs on Linux and WebAssembly.
///
/// ```al
/// expect(PeerAuth.requiredHardenedMask == 0x0001_2300)
/// expect(SMStatus.fromRawStatus(0) == SMStatus.notRegistered)
/// ```
proven mod al.std.platform.darwin

use al.std.platform.darwin.peer_auth
use al.std.platform.darwin.sm_service
use al.std.platform.darwin.sysinfo
use al.std.platform.darwin.xpc
