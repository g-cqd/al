/// Single compiled x86-64 + 256-bit AVX2 function.
public struct X64Function: Sendable, Equatable {
    public let name: String
    public let bytes: [UInt8]
    public let disassemblyLines: [String]
    public let usesAvx2: Bool
    public let usesLfence: Bool

    public init(name: String, bytes: [UInt8], disassemblyLines: [String], usesAvx2: Bool, usesLfence: Bool) {
        self.name = name
        self.bytes = bytes
        self.disassemblyLines = disassemblyLines
        self.usesAvx2 = usesAvx2
        self.usesLfence = usesLfence
    }

    public func formatDisassembly() -> String {
        let header = "; \(name) (\(bytes.count) bytes, avx2=\(usesAvx2), lfence=\(usesLfence))"
        return ([header] + disassemblyLines).joined(separator: "\n")
    }
}

/// Complete x86-64 + AVX2 compiled module.
public struct X64Module: Sendable, Equatable {
    public let moduleName: String
    public let functions: [X64Function]

    public init(moduleName: String, functions: [X64Function]) {
        self.moduleName = moduleName
        self.functions = functions
    }

    public func function(named name: String) -> X64Function? {
        functions.first { $0.name == name }
    }

    public func formatDisassembly() -> String {
        functions.map { $0.formatDisassembly() }.joined(separator: "\n\n")
    }
}
