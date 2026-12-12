public import AlEmitArm64
internal import AlEmitObject
internal import Foundation

public struct LinkError: Error, Sendable, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

/// Native object linker & static archive driver for `al`.
///
/// Links direct Mach-O `.o` object files emitted by ``MachOObjectEmitter`` (or LLVM `.ll` objects)
/// into static `.a` libraries (ready for SwiftPM / C / Rust consumers) or standalone executables.
public enum LinkerDriver {
    /// Emits a Mach-O arm64 `.o` and packages it into a static library archive (`.a`) using `ar`.
    public static func buildStaticLibrary(
        _ module: Arm64Module,
        outputArchivePath: String
    ) throws(LinkError) {
        let tmpObj = outputArchivePath + ".tmp.o"
        defer { try? FileManager.default.removeItem(atPath: tmpObj) }

        do {
            try Data(MachOObjectEmitter.emit(module)).write(to: URL(fileURLWithPath: tmpObj))
        } catch {
            throw LinkError("failed writing object file: \(error)")
        }

        let (status, output) = runTool("/usr/bin/ar", ["rcs", outputArchivePath, tmpObj])
        guard status == 0 else {
            throw LinkError("ar failed (exit \(status)): \(output)")
        }
    }

    /// Links one or more `.o` / `.a` / `.ll` inputs into a standalone native executable via `clang`/`ld`.
    public static func linkExecutable(
        inputs: [String],
        outputPath: String,
        optimization: String = "-O3"
    ) throws(LinkError) {
        let (status, output) = runTool("/usr/bin/clang", [optimization] + inputs + ["-o", outputPath])
        guard status == 0 else {
            throw LinkError("linker failed (exit \(status)): \(output)")
        }
    }

    private static func runTool(_ path: String, _ args: [String]) -> (Int32, String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return (proc.terminationStatus, String(decoding: data, as: UTF8.self))
        } catch {
            return (1, String(describing: error))
        }
    }
}
