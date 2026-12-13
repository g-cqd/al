internal import AlProcess

/// Runs Apple Metal toolchain executables (`/usr/bin/xcrun`) through shared `AlProcess`
/// (`AemiProcess` + `swift-subprocess`).
enum XcrunProcess {
    static func run(_ args: [String], timeoutSeconds: Int = 60) throws(MetalEmitError) {
        let out = AlProcess.run(
            "/usr/bin/xcrun",
            args: args,
            timeoutSeconds: timeoutSeconds,
            captureStdout: false,
            captureStderr: true,
            limitBytes: 262_144
        )
        guard out.status == 0 else {
            throw MetalEmitError("xcrun \(args.first ?? "") failed (exit \(out.status)): \(out.stderr)")
        }
    }
}
