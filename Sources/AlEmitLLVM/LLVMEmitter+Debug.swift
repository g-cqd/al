internal import Foundation

/// Emits LLVM DWARF debug metadata (`!DICompileUnit`, `!DIFile`, `!DISubprogram`, `!DILocation`,
/// `!llvm.dbg.cu`, `!llvm.module.flags`) when compiling with `--debug` so `lldb` and Apple
/// Instruments display `.al` source filenames and function symbols natively.
extension LLVMEmitter {
    struct DebugMetadataBuilder {
        struct SubprogramEntry {
            let spID: Int
            let locID: Int
            let name: String
            let line: Int
        }

        let sourceFilename: String
        let directory: String
        var subprograms: [SubprogramEntry] = []
        private var nextID: Int = 10

        init(sourcePath: String) {
            let url = URL(fileURLWithPath: sourcePath)
            self.sourceFilename = url.lastPathComponent
            self.directory = url.deletingLastPathComponent().path
        }

        mutating func registerSubprogram(name: String, line: Int) -> (spID: Int, locID: Int) {
            let spID = nextID
            let locID = nextID + 1
            nextID += 2
            subprograms.append(SubprogramEntry(spID: spID, locID: locID, name: name, line: max(1, line)))
            return (spID, locID)
        }

        func emitTrailer() -> String {
            let safeFile = sourceFilename.replacing("\"", with: "\\\"")
            let safeDir = directory.replacing("\"", with: "\\\"")
            var out = """
                !llvm.dbg.cu = !{!0}
                !llvm.module.flags = !{!3, !4}
                !0 = distinct !DICompileUnit(language: DW_LANG_C99, file: !1, producer: "al-0", isOptimized: false, runtimeVersion: 0, emissionKind: LineTablesOnly)
                !1 = !DIFile(filename: "\(safeFile)", directory: "\(safeDir)")
                !2 = !DISubroutineType(types: !{})
                !3 = !{i32 7, !"Dwarf Version", i32 4}
                !4 = !{i32 2, !"Debug Info Version", i32 3}

                """
            for sp in subprograms {
                let safeName = sp.name.replacing("\"", with: "\\\"")
                out +=
                    "!\(sp.spID) = distinct !DISubprogram(name: \"\(safeName)\", scope: !1, file: !1, line: \(sp.line), type: !2, scopeLine: \(sp.line), spFlags: DISPFlagDefinition, unit: !0)\n"
                out += "!\(sp.locID) = !DILocation(line: \(sp.line), column: 1, scope: !\(sp.spID))\n"
            }
            return out
        }
    }
}
