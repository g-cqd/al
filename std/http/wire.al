/// Opt-in low-level HTTP wire codec layer (`HTTP/0.9`, `HTTP/1.1`, `HTTP/2`, `HPACK`, `HTTP/3`, `QPACK`).
///
/// ```al
/// expect(HTTP3FrameType.data == 0 && HTTP3FrameType.headers == 1)
/// ```
proven mod al.std.http.wire

use al.std.http.h09
use al.std.http.h1.chunked
use al.std.http.h1.parser
use al.std.http.h1.serializer
use al.std.http.h2.h2_frames
use al.std.http.h2.h2_streams
use al.std.http.h2.hpack
use al.std.http.h3.h3
use al.std.http.h3.qpack
