// Default: prints "<file>\t<ok|err>" per path (AemiJSON.parse, strict).
// Bench:   jsonverdict -b N file  -> prints one "ns" per iteration (parse only, best-effort fresh buffer each time).
import AemiJSON
import Foundation

var args = Array(CommandLine.arguments.dropFirst())
if args.first == "-b", args.count == 3, let n = Int(args[1]) {
    let bytes = [UInt8](FileManager.default.contents(atPath: args[2]) ?? Data())
    let clock = ContinuousClock()
    for _ in 0 ..< n {
        let t = clock.measure { _ = try? AemiJSON.parse(bytes) }
        print(t.components.attoseconds / 1_000_000_000 + t.components.seconds * 1_000_000_000)
    }
    exit(0)
}
for path in args {
    let bytes = [UInt8](FileManager.default.contents(atPath: path) ?? Data())
    let ok = (try? AemiJSON.parse(bytes)) != nil
    print("\((path as NSString).lastPathComponent)\t\(ok ? "ok" : "err")")
}
